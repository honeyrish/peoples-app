import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../widgets/common.dart';
import 'assistant_panel.dart';
import 'memories_screen.dart';
import 'person_profile_screen.dart';

/// Keyword search over people and memories, plus "Ask AI" natural-language
/// questions answered from the user's records.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _query = '';
  bool _askMode = false;
  Future<(List<Person>, List<Memory>)>? _future;
  final _debounce = Debouncer();

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  void _search(String q) {
    setState(() {
      _query = q.trim();
      _future = _query.isEmpty
          ? null
          : Future.wait([
              const PeopleRepository().list(query: _query),
              const MemoryRepository().search(_query),
            ]).then((r) => (r[0] as List<Person>, r[1] as List<Memory>));
    });
  }

  void _open(int id) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                  value: false,
                  icon: Icon(Icons.search),
                  label: Text('Search')),
              ButtonSegment(
                  value: true,
                  icon: Icon(Icons.auto_awesome),
                  label: Text('Ask AI')),
            ],
            selected: {_askMode},
            onSelectionChanged: (s) => setState(() => _askMode = s.first),
          ),
        ),
        // Kept alive so an answer survives switching back and forth.
        Expanded(
          child: IndexedStack(index: _askMode ? 1 : 0, children: [
            _keywordSearch(),
            const AssistantPanel(),
          ]),
        ),
      ]),
    );
  }

  Widget _keywordSearch() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SearchBar(
          hintText: 'Try "Kotlin" or a name',
          leading: const Icon(Icons.search),
          onChanged: (v) => _debounce(() {
            if (mounted) _search(v);
          }),
        ),
      ),
      Expanded(
        child: _future == null
            ? ListView(children: [
                ListTile(
                  leading: const Icon(Icons.lightbulb_outline),
                  title: const Text('Browse all memories'),
                  subtitle: const Text(
                      'Edit, star and filter everything you remember'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const MemoriesScreen())),
                ),
                const EmptyHint('Or type above to search people and memories.'),
              ])
            : FutureBuilder<(List<Person>, List<Memory>)>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final (people, memories) = snap.data!;
                  if (people.isEmpty && memories.isEmpty) {
                    return Center(
                        child: EmptyHint('No results for "$_query".'));
                  }
                  return ListView(children: [
                    if (people.isNotEmpty) const SectionHeader('People'),
                    for (final p in people)
                      ListTile(
                        leading: PersonAvatar(p),
                        title: Text(p.name),
                        onTap: () => _open(p.id!),
                      ),
                    if (memories.isNotEmpty) const SectionHeader('Memories'),
                    for (final m in memories)
                      ListTile(
                        leading: const Icon(Icons.lightbulb_outline),
                        title: Text(m.content),
                        subtitle: Text(m.personName ?? ''),
                        onTap: () => _open(m.personId),
                      ),
                  ]);
                },
              ),
      ),
    ]);
  }
}
