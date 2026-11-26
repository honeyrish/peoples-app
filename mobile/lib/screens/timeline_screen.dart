import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/timeline.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import 'add_conversation_screen.dart';

class TimelineScreen extends StatefulWidget {
  final Person person;
  const TimelineScreen({super.key, required this.person});

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> with RefreshOnDataChange {
  late Future<List<TimelineEntry>> _future;

  @override
  void reload() => setState(() { _future = _load(); });

  Future<List<TimelineEntry>> _load() async {
    final id = widget.person.id!;
    return buildTimeline(
      now: DateTime.now(),
      conversations: await const ConversationRepository().forPerson(id),
      memories: await const MemoryRepository().forPerson(id),
      commitments: await const CommitmentRepository().forPerson(id),
      followUps: await const FollowUpEventRepository().forPerson(id),
      importantDates: await const ImportantDateRepository().forPerson(id),
    );
  }

  static IconData _icon(TimelineKind k) => switch (k) {
        TimelineKind.conversation => Icons.forum_outlined,
        TimelineKind.memory => Icons.lightbulb_outline,
        TimelineKind.promiseMade => Icons.handshake_outlined,
        TimelineKind.promiseCompleted => Icons.task_alt,
        TimelineKind.followUp => Icons.call_made,
        TimelineKind.importantDate => Icons.event,
      };

  static String _label(TimelineKind k) => switch (k) {
        TimelineKind.conversation => 'Conversation',
        TimelineKind.memory => 'Memory',
        TimelineKind.promiseMade => 'Promise made',
        TimelineKind.promiseCompleted => 'Promise kept',
        TimelineKind.followUp => 'Follow-up',
        TimelineKind.importantDate => 'Important date',
      };

  void _open(TimelineEntry e) {
    final r = e.record;
    if (r is Commitment) {
      openCommitment(context, r);
    } else if (r is Memory) {
      showAddMemoryDialog(context, widget.person, existing: r);
    } else if (r is ImportantDate) {
      showImportantDateDialog(context, widget.person.id!, existing: r);
    } else if (r is Conversation) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(formatDateTime(r.conversationDate)),
          content: SingleChildScrollView(child: Text(r.rawNote)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text('Timeline · ${widget.person.name}')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.edit_note),
        label: const Text('Add interaction'),
        onPressed: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => AddConversationScreen(person: widget.person))),
      ),
      body: FutureBuilder<List<TimelineEntry>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final entries = snap.data!;
          if (entries.isEmpty) {
            return const Center(child: EmptyHint('No history yet. Add a note to get started.'));
          }
          final children = <Widget>[];
          String? lastHeader;
          for (final e in entries) {
            final header =
                e.isUpcoming(now) ? 'Upcoming' : DateFormat.yMMMM().format(e.at);
            if (header != lastHeader) {
              children.add(SectionHeader(header));
              lastHeader = header;
            }
            children.add(ListTile(
              leading: CircleAvatar(
                backgroundColor: e.isUpcoming(now)
                    ? scheme.tertiaryContainer
                    : scheme.secondaryContainer,
                child: Icon(_icon(e.kind), size: 20),
              ),
              title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                _label(e.kind),
                relativeDay(e.at, now: now),
                if (e.detail != null) e.detail!,
              ].join(' · ')),
              onTap: () => _open(e),
            ));
          }
          return ListView(padding: const EdgeInsets.only(bottom: 88), children: children);
        },
      ),
    );
  }
}
