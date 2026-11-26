import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import 'person_profile_screen.dart';

/// All memories across people (or one person's), searchable and editable.
class MemoriesScreen extends StatefulWidget {
  /// When set, only this person's memories are shown.
  final int? personId;
  final String? personName;
  const MemoriesScreen({super.key, this.personId, this.personName});

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> with RefreshOnDataChange {
  final _debounce = Debouncer();

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  String _query = '';
  bool _importantOnly = false;
  late Future<List<Memory>> _future;

  @override
  void reload() => setState(() { _future = _load(); });

  Future<List<Memory>> _load() async {
    final all = await const MemoryRepository()
        .search(_query, importantOnly: _importantOnly, limit: 1000);
    return widget.personId == null
        ? all
        : all.where((m) => m.personId == widget.personId).toList();
  }

  Future<void> _edit(Memory m) async {
    final person = await const PeopleRepository().get(m.personId);
    if (person != null && mounted) await showAddMemoryDialog(context, person, existing: m);
  }

  Future<void> _showSource(Memory m) async {
    final conv = await const ConversationRepository().get(m.conversationId!);
    if (!mounted) return;
    if (conv == null) {
      showSnack(context, 'The source conversation was deleted.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note from ${formatDate(conv.conversationDate)}'),
        content: SingleChildScrollView(child: Text(conv.rawNote)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scoped = widget.personId != null;
    return Scaffold(
      appBar: AppBar(title: Text(scoped ? 'Memories · ${widget.personName ?? ''}' : 'Memories')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add memory',
        child: const Icon(Icons.add),
        onPressed: () async {
          final person = scoped
              ? await const PeopleRepository().get(widget.personId!)
              : await pickPerson(context);
          if (person != null && context.mounted) await showAddMemoryDialog(context, person);
        },
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SearchBar(
            hintText: scoped ? 'Search memories' : 'Search memories or names',
            leading: const Icon(Icons.search),
            onChanged: (v) => _debounce(() {
              if (!mounted) return;
              _query = v;
              reload();
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              avatar: const Icon(Icons.star, size: 18),
              label: const Text('Important only'),
              selected: _importantOnly,
              onSelected: (v) {
                _importantOnly = v;
                reload();
              },
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Memory>>(
            future: _future,
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final items = snap.data!;
              if (items.isEmpty) return const Center(child: EmptyHint('No memories found.'));
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final m = items[i];
                  return ListTile(
                    leading: IconButton(
                      tooltip: m.isImportant ? 'Unmark important' : 'Mark important',
                      icon: Icon(m.isImportant ? Icons.star : Icons.star_border),
                      onPressed: () => const MemoryRepository().setImportant(m, !m.isImportant),
                    ),
                    title: Text(m.content),
                    subtitle: Text([
                      if (!scoped && m.personName != null) m.personName!,
                      if (m.category != null) m.category!,
                      formatDate(m.createdAt),
                      if (m.source == RecordSource.ai) 'AI-assisted',
                    ].join(' · ')),
                    onTap: () => _edit(m),
                    trailing: PopupMenuButton<String>(
                      onSelected: (a) async {
                        switch (a) {
                          case 'edit':
                            await _edit(m);
                          case 'person':
                            Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => PersonProfileScreen(personId: m.personId)));
                          case 'source':
                            await _showSource(m);
                          case 'delete':
                            if (await confirm(context, 'Delete memory?', m.content)) {
                              await const MemoryRepository().delete(m.id!);
                            }
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        if (!scoped) const PopupMenuItem(value: 'person', child: Text('Open person')),
                        if (m.conversationId != null)
                          const PopupMenuItem(value: 'source', child: Text('View source note')),
                        const PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
