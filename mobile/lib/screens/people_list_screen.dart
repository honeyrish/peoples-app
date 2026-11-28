import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'import_contacts_screen.dart';
import 'network_screen.dart';
import 'person_form_screen.dart';
import 'person_profile_screen.dart';

class PeopleListScreen extends StatefulWidget {
  const PeopleListScreen({super.key});

  @override
  State<PeopleListScreen> createState() => _PeopleListScreenState();
}

class _PeopleListScreenState extends State<PeopleListScreen> with RefreshOnDataChange {
  final _debounce = Debouncer();

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  String _query = '';
  String? _category;
  bool _sortByFollowUp = false;
  late Future<List<Person>> _future;
  List<String> _categories = personCategories;
  Set<int> _overdue = const {};

  @override
  void reload() {
    setState(() {
      _future = const PeopleRepository()
          .list(query: _query, category: _category, sortByFollowUp: _sortByFollowUp);
    });
    final now = DateTime.now();
    const CommitmentRepository().open().then((open) {
      if (mounted) {
        setState(() => _overdue = {for (final c in open) if (c.isOverdue(now)) c.personId});
      }
    });
    // Include custom categories people actually use.
    const PeopleRepository().categories().then((c) {
      if (mounted) setState(() => _categories = c);
    });
  }

  void _open(int id) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('People'),
        actions: [
          IconButton(
            tooltip: 'Who knows whom',
            icon: const Icon(Icons.hub_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const NetworkScreen())),
          ),
          IconButton(
            tooltip: 'Import from contacts',
            icon: const Icon(Icons.contacts_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ImportContactsScreen())),
          ),
          PopupMenuButton<bool>(
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sortByFollowUp,
            onSelected: (v) {
              _sortByFollowUp = v;
              reload();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: false, child: Text('Sort by name')),
              PopupMenuItem(value: true, child: Text('Sort by next follow-up')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add person'),
        onPressed: () async {
          final id = await Navigator.push<int>(
              context, MaterialPageRoute(builder: (_) => const PersonFormScreen()));
          if (id != null) _open(id);
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SearchBar(
              hintText: 'Search people',
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                  Theme.of(context).colorScheme.surfaceContainerLowest),
              side: WidgetStatePropertyAll(BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5))),
              shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              leading: const Icon(Icons.search_rounded),
              onChanged: (v) => _debounce(() {
                if (!mounted) return;
                _query = v;
                reload();
              }),
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final c in [null, ..._categories])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FilterChip(
                      label: Text(c ?? 'All'),
                      selected: _category == c,
                      onSelected: (_) {
                        _category = c;
                        reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Person>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final people = snap.data!;
                if (people.isEmpty) {
                  final searching = _query.isNotEmpty || _category != null;
                  return Center(
                    child: SingleChildScrollView(
                      child: EmptyState(
                        icon: searching ? Icons.search_off_rounded : Icons.diversity_3_rounded,
                        title: searching ? 'No matches' : 'No people yet',
                        message: searching
                            ? 'Try another name or category.'
                            : 'Add someone you want to stay close to, or import them from your contacts.',
                        action: searching
                            ? null
                            : OutlinedButton.icon(
                                icon: const Icon(Icons.contacts_outlined),
                                label: const Text('Import from contacts'),
                                onPressed: () => Navigator.push(context,
                                    MaterialPageRoute(builder: (_) => const ImportContactsScreen())),
                              ),
                      ),
                    ),
                  );
                }
                final now = DateTime.now();
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: people.length,
                  itemBuilder: (context, i) {
                    final p = people[i];
                    final due = p.nextFollowUpAt != null && !p.nextFollowUpAt!.isAfter(now);
                    final details = [
                      if (p.category != null) p.category!,
                      if (p.lastContactedAt != null) 'Last: ${relativeDay(p.lastContactedAt!)}',
                      if (p.nextFollowUpAt != null) 'Next: ${relativeDay(p.nextFollowUpAt!)}',
                    ];
                    final health =
                        relationshipHealth(p, now, hasOverduePromise: _overdue.contains(p.id));
                    final theme = Theme.of(context);
                    return Panel(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () => _open(p.id!),
                      child: Row(children: [
                        PersonAvatar(p, health: health, radius: 24),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.name, style: theme.textTheme.titleSmall?.copyWith(fontSize: 15)),
                            const SizedBox(height: 2),
                            Text(details.isEmpty ? 'Tap to add details' : details.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall),
                            const SizedBox(height: 6),
                            Pill(health.label, color: healthColor(health.level, theme.colorScheme)),
                          ]),
                        ),
                        if (due)
                          Tooltip(
                            message: 'Follow-up due',
                            child: IconBadge(Icons.notifications_active_rounded,
                                color: theme.colorScheme.tertiary, size: 34),
                          )
                        else
                          Icon(Icons.chevron_right_rounded, color: theme.colorScheme.outline),
                      ]),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
