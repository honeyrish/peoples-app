import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';
import 'import_contacts_screen.dart';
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
            tooltip: 'Import from contacts',
            icon: const Icon(Icons.contacts_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ImportContactsScreen())),
          ),
          PopupMenuButton<bool>(
            icon: const Icon(Icons.sort),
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
        icon: const Icon(Icons.person_add_alt),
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
              hintText: 'Search by name',
              leading: const Icon(Icons.search),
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
                  return Center(
                    child: EmptyHint(_query.isEmpty && _category == null
                        ? 'No people yet. Tap "Add person" to start.'
                        : 'No matches.'),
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
                    return ListTile(
                      leading: PersonAvatar(p, health: health),
                      title: Text(p.name),
                      subtitle: Text([health.label, ...details].join(' · ')),
                      trailing: due
                          ? Icon(Icons.notifications_active,
                              color: Theme.of(context).colorScheme.tertiary,
                              semanticLabel: 'Follow-up due')
                          : null,
                      onTap: () => _open(p.id!),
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
