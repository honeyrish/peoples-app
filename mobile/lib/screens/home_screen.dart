import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart' show Tabs, openPendingNote;
import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/call_history.dart';
import '../services/insights_local.dart';
import '../services/notifications.dart';
import '../services/offline_queue.dart';
import '../services/reminder_planner.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import '../widgets/ui.dart';
import 'add_conversation_screen.dart';
import 'briefing_screen.dart';
import 'import_contacts_screen.dart';
import 'person_form_screen.dart';
import 'person_profile_screen.dart';
import 'recap_screen.dart';
import 'year_review_screen.dart';

class _Dashboard {
  final List<Commitment> overdue;
  final List<Commitment> upcoming;
  final List<Person> followUps;
  final List<(ImportantDate, DateTime, String)> dates;
  final List<Person> recent;
  final List<Map<String, Object?>> reminders;
  final List<(Person, Health)> attention;
  final List<MatchedCall> calls;
  final int peopleCount;
  final List<(PendingNote, Person)> pending;
  _Dashboard(
    this.overdue,
    this.upcoming,
    this.followUps,
    this.dates,
    this.recent,
    this.reminders,
    this.attention,
    this.calls,
    this.peopleCount,
    this.pending,
  );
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
  void reload() => setState(() {
    _future = _load();
  });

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
    final people = await const PeopleRepository().list();
    final overduePeople = {
      for (final c in open)
        if (c.isOverdue(now)) c.personId,
    };
    final attention = [
      for (final p in people)
        (
          p,
          relationshipHealth(
            p,
            now,
            hasOverduePromise: overduePeople.contains(p.id),
          ),
        ),
    ].where((e) => e.$2.level == HealthLevel.attention).take(8).toList();
    return _Dashboard(
      open.where((c) => c.isOverdue(now)).toList(),
      open
          .where(
            (c) =>
                !c.isOverdue(now) &&
                (c.dueDate == null || c.dueDate!.isBefore(weekAhead)),
          )
          .take(6)
          .toList(),
      await const PeopleRepository().dueForFollowUp(endOfToday),
      await const ImportantDateRepository().upcoming(now, days: 14),
      await const PeopleRepository().recentlyAdded(),
      await const ReminderRepository().upcoming(now, limit: 3),
      attention,
      await CallHistory.recent(days: 2),
      people.length,
      [
        for (final n in await const PendingNoteRepository().all())
          if (people.where((p) => p.id == n.personId).firstOrNull case final p?) (n, p),
      ],
    );
  }

  static IconData _reminderIcon(Object? type) => switch (type) {
    ReminderType.followUp => Icons.call_made_rounded,
    ReminderType.commitment => Icons.task_alt_rounded,
    ReminderType.importantDate => Icons.cake_outlined,
    _ => Icons.notifications_none_rounded,
  };

  void _openPerson(int id) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)),
  );

  void _push(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Future<void> _addPerson() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const PersonFormScreen()),
    );
    if (id != null) _openPerson(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<_Dashboard>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Could not load: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data!;
          return RefreshIndicator(
            onRefresh: () async => reload(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _hero(d),
                const SizedBox(height: 8),
                _quickActions(),
                if (d.peopleCount == 0) _gettingStarted() else ..._sections(d),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---- Hero --------------------------------------------------------------

  Widget _hero(_Dashboard d) {
    final theme = Theme.of(context);
    final today = DateFormat('EEEE, d MMMM').format(DateTime.now());
    final dueCount = d.followUps.length + d.overdue.length;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Container(
        decoration: BoxDecoration(
          gradient: brandGradient(theme.colorScheme),
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(32),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            today.toUpperCase(),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.8),
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _greeting(),
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filled(
                      tooltip: 'Search',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                      ),
                      icon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => widget.onOpenTab(Tabs.search),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  d.peopleCount == 0
                      ? 'Let\'s set up the people who matter to you.'
                      : dueCount == 0
                      ? 'You\'re all caught up today. Nice.'
                      : '$dueCount ${dueCount == 1 ? 'thing needs' : 'things need'} your attention today.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        onGradient: true,
                        icon: Icons.call_made_rounded,
                        value: '${d.followUps.length}',
                        label: 'Follow-ups',
                        onTap: () => widget.onOpenTab(Tabs.people),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        onGradient: true,
                        icon: Icons.task_alt_rounded,
                        value: '${d.upcoming.length + d.overdue.length}',
                        label: 'Promises',
                        onTap: () => widget.onOpenTab(Tabs.promises),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        onGradient: true,
                        icon: Icons.favorite_border_rounded,
                        value: '${d.attention.length}',
                        label: 'Drifting',
                        onTap: () => widget.onOpenTab(Tabs.people),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _push(const BriefingScreen()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wb_sunny_rounded,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Open today\'s briefing',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: const Color(0xFF1F2933),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: theme.colorScheme.primary,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Quick actions -------------------------------------------------------

  Widget _quickActions() {
    final scheme = Theme.of(context).colorScheme;
    Widget action(
      IconData icon,
      String label,
      Color color,
      VoidCallback onTap,
    ) => Expanded(
      child: Panel(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        onTap: onTap,
        child: Column(
          children: [
            IconBadge(icon, color: color, size: 42),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          action(
            Icons.person_add_alt_1_rounded,
            'Person',
            scheme.primary,
            _addPerson,
          ),
          action(
            Icons.edit_note_rounded,
            'Note',
            const Color(0xFF7A5AF8),
            () async {
              final p = await pickPerson(context);
              if (p != null && mounted) _push(AddConversationScreen(person: p));
            },
          ),
          action(
            Icons.add_task_rounded,
            'Promise',
            const Color(0xFFE07A2E),
            () async {
              final p = await pickPerson(context);
              if (p != null && mounted) {
                await showAddCommitmentDialog(context, p);
              }
            },
          ),
          action(
            Icons.insights_rounded,
            'My month',
            const Color(0xFF2E9E5B),
            () => _push(const RecapScreen()),
          ),
        ],
      ),
    );
  }

  // ---- Empty first run -------------------------------------------------------

  Widget _gettingStarted() => Panel(
    margin: const EdgeInsets.fromLTRB(16, 18, 16, 6),
    child: EmptyState(
      icon: Icons.diversity_3_rounded,
      title: 'Start with a few people',
      message:
          'Add someone you want to stay close to, or bring people in from your contacts. '
          'Then write a quick note after you talk, and the app remembers the details.',
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add a person'),
            onPressed: _addPerson,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.contacts_outlined),
            label: const Text('From contacts'),
            onPressed: () => _push(const ImportContactsScreen()),
          ),
        ],
      ),
    ),
  );

  // ---- Sections --------------------------------------------------------------

  List<Widget> _sections(_Dashboard d) {
    final scheme = Theme.of(context).colorScheme;
    const red = Color(0xFFD64545);
    return [
      if (d.pending.isNotEmpty) ...[
        const SectionTitle(
          'Notes waiting',
          subtitle: 'Saved while offline. The AI goes through them once you\'re connected',
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final (n, p) in d.pending) _pendingTile(n, p),
            ],
          ),
        ),
      ],
      if (d.overdue.isNotEmpty) ...[
        const SectionTitle(
          'Overdue promises',
          subtitle: 'Worth sorting out first',
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          color: red.withValues(alpha: 0.06),
          child: Column(
            children: [
              for (final c in d.overdue)
                CommitmentTile(c, onOpenPerson: () => _openPerson(c.personId)),
            ],
          ),
        ),
      ],
      if (d.calls.isNotEmpty) ...[
        const SectionTitle(
          'Recent calls',
          subtitle: 'Capture what you talked about',
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final c in d.calls)
                ListTile(
                  leading: PersonAvatar(c.person),
                  title: Text('Talked to ${c.person.name}'),
                  subtitle: Text(
                    '${relativeDay(c.when)} · ${c.duration.inMinutes} min',
                  ),
                  onTap: () => _openPerson(c.person.id!),
                  trailing: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () =>
                        _push(AddConversationScreen(person: c.person)),
                    child: const Text('Add note'),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (d.attention.isNotEmpty) ...[
        const SectionTitle(
          'Needs attention',
          subtitle: 'You haven\'t been in touch for a while',
        ),
        SizedBox(
          height: 128,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final (p, h) in d.attention)
                Panel(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  padding: const EdgeInsets.all(12),
                  onTap: () => _openPerson(p.id!),
                  child: SizedBox(
                    width: 84,
                    child: Column(
                      children: [
                        PersonAvatar(p, radius: 24, health: h),
                        const SizedBox(height: 8),
                        Text(
                          p.name.split(' ').first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Text(
                          p.lastContactedAt == null
                              ? 'Not yet'
                              : relativeDay(p.lastContactedAt!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      SectionTitle(
        "Today's follow-ups",
        trailing: TextButton(
          onPressed: () => widget.onOpenTab(Tabs.people),
          child: const Text('All people'),
        ),
      ),
      Panel(
        padding: EdgeInsets.symmetric(vertical: d.followUps.isEmpty ? 14 : 6),
        child: d.followUps.isEmpty
            ? Row(
                children: [
                  const SizedBox(width: 2),
                  IconBadge(
                    Icons.check_rounded,
                    color: scheme.primary,
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Nobody needs a follow-up today.'),
                  ),
                ],
              )
            : Column(
                children: [
                  for (final p in d.followUps)
                    ListTile(
                      leading: PersonAvatar(p),
                      title: Text(p.name),
                      subtitle: Text(
                        'Follow up ${relativeDay(p.nextFollowUpAt!)}',
                      ),
                      onTap: () => _openPerson(p.id!),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Snooze 1 day',
                            icon: const Icon(Icons.snooze_rounded),
                            onPressed: () => const PeopleRepository()
                                .snoozeFollowUp(p, DateTime.now()),
                          ),
                          IconButton.filledTonal(
                            tooltip: 'Mark contacted',
                            icon: const Icon(Icons.check_rounded),
                            onPressed: () => const PeopleRepository()
                                .markContacted(p, DateTime.now()),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
      SectionTitle(
        'Upcoming promises',
        trailing: TextButton(
          onPressed: () => widget.onOpenTab(Tabs.promises),
          child: const Text('All'),
        ),
      ),
      Panel(
        padding: EdgeInsets.symmetric(vertical: d.upcoming.isEmpty ? 14 : 6),
        child: d.upcoming.isEmpty
            ? Row(
                children: [
                  const SizedBox(width: 2),
                  IconBadge(
                    Icons.task_alt_rounded,
                    color: scheme.primary,
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('No promises due this week.')),
                ],
              )
            : Column(
                children: [
                  for (final c in d.upcoming)
                    CommitmentTile(
                      c,
                      onOpenPerson: () => _openPerson(c.personId),
                    ),
                ],
              ),
      ),
      if (d.dates.isNotEmpty) ...[
        const SectionTitle('Coming up'),
        SizedBox(
          height: 112,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final (date, next, name) in d.dates)
                Panel(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  padding: const EdgeInsets.all(14),
                  onTap: () => _openPerson(date.personId),
                  child: SizedBox(
                    width: 150,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconBadge(
                              date.eventType == 'birthday'
                                  ? Icons.cake_outlined
                                  : Icons.event_rounded,
                              color: const Color(0xFFE07A2E),
                              size: 30,
                            ),
                            const Spacer(),
                            Pill(
                              relativeDay(next),
                              color: const Color(0xFFE07A2E),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Text(
                          date.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (d.reminders.isNotEmpty) ...[
        const SectionTitle('Next reminders'),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final r in d.reminders)
                ListTile(
                  leading: IconBadge(
                    _reminderIcon(r['reminder_type']),
                    size: 36,
                  ),
                  title: Text(r['title'] as String),
                  subtitle: Text(
                    formatDateTime(DateTime.parse(r['scheduled_at'] as String)),
                  ),
                  onTap: r['person_id'] == null
                      ? null
                      : () => _openPerson(r['person_id'] as int),
                ),
            ],
          ),
        ),
      ],
      if (d.recent.isNotEmpty) ...[
        const SectionTitle('Recently added'),
        SizedBox(
          height: 104,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final p in d.recent)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openPerson(p.id!),
                  child: SizedBox(
                    width: 84,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PersonAvatar(p, radius: 28),
                        const SizedBox(height: 8),
                        Text(
                          p.name.split(' ').first,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      Panel(
        gradient: brandGradient(scheme),
        onTap: () => _push(const YearReviewScreen()),
        child: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your ${DateTime.now().month == 1 ? DateTime.now().year - 1 : DateTime.now().year} with your people',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Colors.white),
                  ),
                  Text(
                    'Who you were closest to, promises kept, your longest streak',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  Widget _pendingTile(PendingNote n, Person p) {
    final (icon, status) = switch (n.status) {
      PendingNote.ready => (Icons.mark_email_unread_rounded, 'Ready to review'),
      PendingNote.failed => (Icons.error_outline_rounded, n.error ?? 'The AI couldn\'t process it'),
      _ => (
          n.audioPath != null ? Icons.mic_rounded : Icons.cloud_off_rounded,
          n.audioPath != null ? 'Voice note · waiting for connection' : 'Waiting for connection',
        ),
    };
    return ListTile(
      leading: PersonAvatar(p),
      title: Text('Note about ${p.name}'),
      subtitle: Text('$status · ${relativeDay(n.createdAt)}'),
      trailing: n.status == PendingNote.ready
          ? FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => openPendingNote(n.id!),
              child: const Text('Review'),
            )
          : PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'retry') {
                  await const PendingNoteRepository()
                      .update(n.id!, {'status': PendingNote.waiting, 'error': null});
                  await OfflineQueue.instance.process();
                } else if (v == 'manual') {
                  if (n.rawNote.trim().isNotEmpty) {
                    final now = DateTime.now();
                    await const ConversationRepository().saveConfirmed(
                      person: p,
                      conversation: Conversation(
                        personId: p.id!,
                        conversationDate: n.conversationDate,
                        rawNote: n.rawNote,
                        title: n.title,
                        createdAt: now,
                        updatedAt: now,
                      ),
                    );
                  }
                  await OfflineQueue.discard(n);
                } else if (v == 'discard') {
                  if (await confirm(context, 'Discard this note?', 'It hasn\'t been saved yet.')) {
                    await OfflineQueue.discard(n);
                  }
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'retry', child: Text('Try again now')),
                if (n.rawNote.trim().isNotEmpty)
                  const PopupMenuItem(value: 'manual', child: Text('Save without AI')),
                const PopupMenuItem(value: 'discard', child: Text('Discard')),
              ],
            ),
      onTap: n.status == PendingNote.ready ? () => openPendingNote(n.id!) : null,
    );
  }
}
