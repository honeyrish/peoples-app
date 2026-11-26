import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import 'person_profile_screen.dart';

enum _Filter { pending, overdue, upcoming, snoozed, completed }

class PromisesScreen extends StatefulWidget {
  const PromisesScreen({super.key});

  @override
  State<PromisesScreen> createState() => _PromisesScreenState();
}

class _PromisesScreenState extends State<PromisesScreen> with RefreshOnDataChange {
  _Filter _filter = _Filter.pending;
  late Future<List<Commitment>> _future;

  @override
  void reload() => setState(() { _future = _load(); });

  Future<List<Commitment>> _load() async {
    const repo = CommitmentRepository();
    final now = DateTime.now();
    switch (_filter) {
      case _Filter.pending:
        return repo.open();
      case _Filter.overdue:
        return (await repo.open()).where((c) => c.isOverdue(now)).toList();
      case _Filter.upcoming:
        return (await repo.open())
            .where((c) => c.dueDate != null && !c.dueDate!.isBefore(now))
            .toList();
      case _Filter.snoozed:
        return repo.byStatus([CommitmentStatus.snoozed]);
      case _Filter.completed:
        return (await repo.byStatus([CommitmentStatus.completed])).reversed.toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Promises')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add promise',
        child: const Icon(Icons.add_task),
        onPressed: () => showAddCommitmentDialog(context, null),
      ),
      body: Column(children: [
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              for (final f in _Filter.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(f.name[0].toUpperCase() + f.name.substring(1)),
                    selected: _filter == f,
                    onSelected: (_) {
                      _filter = f;
                      reload();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Commitment>>(
            future: _future,
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final items = snap.data!;
              if (items.isEmpty) return const Center(child: EmptyHint('Nothing here.'));
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: items.length,
                itemBuilder: (context, i) => CommitmentTile(
                  items[i],
                  onOpenPerson: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => PersonProfileScreen(personId: items[i].personId)),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
