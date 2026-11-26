import 'package:material_ui/material_ui.dart';

import '../app.dart' show Tabs;
import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/notifications.dart';
import '../services/reminder_planner.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import 'add_conversation_screen.dart';
import 'person_form_screen.dart';
import 'person_profile_screen.dart';

class _Dashboard {
  final List<Commitment> overdue;
  final List<Commitment> upcoming;
  final List<Person> followUps;
  final List<(ImportantDate, DateTime, String)> dates;
  final List<Person> recent;
  final List<Map<String, Object?>> reminders;
  _Dashboard(
      this.overdue, this.upcoming, this.followUps, this.dates, this.recent, this.reminders);
}

class HomeScreen extends StatefulWidget {
  final ValueChanged<int> onOpenTab;
  const HomeScreen({super.key, required this.onOpenTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RefreshOnDataChange {
  late Future<_Dashboard> _future;

  @override
  void reload() => setState(() { _future = _load(); });

  // Reminders are rescheduled shortly after data changes; refresh then too.
  @override
  void initState() {
    super.initState();
    remindersChanged.addListener(_onRemindersChanged);
  }

  void _onRemindersChanged() {
    if (mounted) reload();
  }

  @override
  void dispose() {
    remindersChanged.removeListener(_onRemindersChanged);
    super.dispose();
  }

  Future<_Dashboard> _load() async {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final weekAhead = now.add(const Duration(days: 7));
    final open = await const CommitmentRepository().open();
    return _Dashboard(
      open.where((c) => c.isOverdue(now)).toList(),
      open
          .where((c) => !c.isOverdue(now) && (c.dueDate == null || c.dueDate!.isBefore(weekAhead)))
          .take(8)
          .toList(),
      await const PeopleRepository().dueForFollowUp(endOfToday),
      await const ImportantDateRepository().upcoming(now, days: 14),
      await const PeopleRepository().recentlyAdded(),
      await const ReminderRepository().upcoming(now, limit: 3),
    );
  }

  static IconData _reminderIcon(Object? type) => switch (type) {
        ReminderType.followUp => Icons.call_made,
        ReminderType.commitment => Icons.task_alt,
        ReminderType.importantDate => Icons.event,
        _ => Icons.notifications_none,
      };

  void _openPerson(int id) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_greeting())),
      body: FutureBuilder<_Dashboard>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Could not load: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _quickActions(),
              _summaryChips(d),
              if (d.overdue.isNotEmpty) ...[
                const SectionHeader('Overdue promises'),
                for (final c in d.overdue)
                  CommitmentTile(c, onOpenPerson: () => _openPerson(c.personId)),
              ],
              SectionHeader("Today's follow-ups",
                  trailing: TextButton(
                      onPressed: () => widget.onOpenTab(Tabs.people), child: const Text('All people'))),
              if (d.followUps.isEmpty) const EmptyHint('Nobody needs a follow-up today.'),
              for (final p in d.followUps)
                ListTile(
                  leading: PersonAvatar(p),
                  title: Text(p.name),
                  subtitle: Text('Follow up ${relativeDay(p.nextFollowUpAt!)}'),
                  onTap: () => _openPerson(p.id!),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'Snooze 1 day',
                      icon: const Icon(Icons.snooze),
                      onPressed: () => const PeopleRepository().rescheduleFollowUp(
                          p, DateTime.now().add(const Duration(days: 1)),
                          snooze: true),
                    ),
                    IconButton(
                      tooltip: 'Mark contacted',
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: () =>
                          const PeopleRepository().markContacted(p, DateTime.now()),
                    ),
                  ]),
                ),
              SectionHeader('Upcoming promises',
                  trailing: TextButton(
                      onPressed: () => widget.onOpenTab(Tabs.promises), child: const Text('All'))),
              if (d.upcoming.isEmpty) const EmptyHint('No pending promises this week.'),
              for (final c in d.upcoming)
                CommitmentTile(c, onOpenPerson: () => _openPerson(c.personId)),
              if (d.dates.isNotEmpty) ...[
                const SectionHeader('Upcoming important dates'),
                for (final (date, next, name) in d.dates)
                  ListTile(
                    leading: const Icon(Icons.event),
                    title: Text(date.title),
                    subtitle: Text('$name · ${relativeDay(next)}'),
                    onTap: () => _openPerson(date.personId),
                  ),
              ],
              if (d.reminders.isNotEmpty) ...[
                const SectionHeader('Next reminders'),
                for (final r in d.reminders)
                  ListTile(
                    dense: true,
                    leading: Icon(_reminderIcon(r['reminder_type'])),
                    title: Text(r['title'] as String),
                    subtitle: Text(formatDateTime(DateTime.parse(r['scheduled_at'] as String))),
                    onTap: r['person_id'] == null
                        ? null
                        : () => _openPerson(r['person_id'] as int),
                  ),
              ],
              if (d.recent.isNotEmpty) ...[
                const SectionHeader('Recently added'),
                SizedBox(
                  height: 96,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      for (final p in d.recent)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _openPerson(p.id!),
                          child: SizedBox(
                            width: 84,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                PersonAvatar(p, radius: 26),
                                const SizedBox(height: 6),
                                Text(p.name.split(' ').first, overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _summaryChips(_Dashboard d) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, children: [
          Chip(label: Text('${d.followUps.length} follow-ups')),
          Chip(label: Text('${d.upcoming.length + d.overdue.length} open promises')),
          if (d.overdue.isNotEmpty) Chip(label: Text('${d.overdue.length} overdue')),
        ]),
      );

  Widget _quickActions() {
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(children: [
                Icon(icon),
                const SizedBox(height: 4),
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ]),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(children: [
        action(Icons.person_add_alt, 'Add person', () async {
          final id = await Navigator.push<int>(
              context, MaterialPageRoute(builder: (_) => const PersonFormScreen()));
          if (id != null) _openPerson(id);
        }),
        action(Icons.edit_note, 'Add note', () async {
          final p = await pickPerson(context);
          if (p != null && mounted) {
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => AddConversationScreen(person: p)));
          }
        }),
        action(Icons.add_task, 'Add promise', () async {
          final p = await pickPerson(context);
          if (p != null && mounted) await showAddCommitmentDialog(context, p);
        }),
        action(Icons.search, 'Search', () => widget.onOpenTab(Tabs.search)),
      ]),
    );
  }
}
