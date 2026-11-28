import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';
import '../widgets/connections.dart';
import '../widgets/follow_up_advice_sheet.dart';
import '../widgets/person_ai_sheets.dart';
import '../widgets/tips.dart';
import '../widgets/ui.dart';
import 'relationship_screen.dart';
import '../widgets/quick_dialogs.dart';
import 'add_conversation_screen.dart';
import 'memories_screen.dart';
import 'person_form_screen.dart';
import 'timeline_screen.dart';

class _Profile {
  final Person person;
  final List<Commitment> commitments;
  final List<Memory> memories;
  final List<Conversation> conversations;
  final List<ImportantDate> dates;

  /// Who they know, with everyone involved (for describing each link).
  final List<PersonLink> links;
  final Map<int?, Person> linked;
  _Profile(this.person, this.commitments, this.memories, this.conversations, this.dates,
      this.links, this.linked);
}

class PersonProfileScreen extends StatefulWidget {
  final int personId;
  const PersonProfileScreen({super.key, required this.personId});

  @override
  State<PersonProfileScreen> createState() => _PersonProfileScreenState();
}

class _PersonProfileScreenState extends State<PersonProfileScreen> with RefreshOnDataChange {
  late Future<_Profile?> _future;

  @override
  void reload() => setState(() { _future = _load(); });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTipOnce(context, Tip.profile));
  }

  Future<_Profile?> _load() async {
    final id = widget.personId;
    final person = await const PeopleRepository().get(id);
    if (person == null) return null;
    final links = await const PersonLinkRepository().forPerson(id);
    final linked = <int?, Person>{person.id: person};
    for (final l in links) {
      final other = await const PeopleRepository().get(l.otherOf(id));
      if (other != null) linked[other.id] = other;
    }
    return _Profile(
      person,
      await const CommitmentRepository().forPerson(id),
      await const MemoryRepository().forPerson(id),
      await const ConversationRepository().forPerson(id),
      await const ImportantDateRepository().forPerson(id),
      links,
      linked,
    );
  }

  Future<void> _launch(Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) showSnack(context, 'No app available for this action.');
  }

  Future<void> _delete(Person p) async {
    final ok = await confirm(context, 'Delete ${p.name}?',
        'This also deletes their conversations, memories, promises and dates. This cannot be undone.');
    if (!ok) return;
    await const PeopleRepository().delete(p.id!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Profile?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done && !snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final data = snap.data;
        if (data == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Person not found.')));
        }
        return _build(data);
      },
    );
  }

  Widget _build(_Profile d) {
    final p = d.person;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final digits = p.phone?.replaceAll(RegExp(r'[^\d+]'), '');
    final now = DateTime.now();
    final health =
        relationshipHealth(p, now, hasOverduePromise: d.commitments.any((c) => c.isOverdue(now)));
    final healthCol = healthColor(health.level, scheme);
    final openPromises = d.commitments.where((c) => c.isOpen).toList();
    final donePromises = d.commitments.where((c) => !c.isOpen).toList();

    Widget contactButton(IconData icon, String label, VoidCallback onTap) => Column(children: [
          Material(
            color: Colors.white.withValues(alpha: 0.18),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: label,
              icon: Icon(icon, color: Colors.white),
              onPressed: onTap,
            ),
          ),
          const SizedBox(height: 4),
          Text(label,
              style: theme.textTheme.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
        ]);

    Widget tool(IconData icon, String label, Color color, VoidCallback onTap) => Expanded(
          child: Panel(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            onTap: onTap,
            child: Column(children: [
              IconBadge(icon, color: color, size: 40),
              const SizedBox(height: 8),
              Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: theme.textTheme.labelMedium?.copyWith(height: 1.2)),
            ]),
          ),
        );

    Widget info(IconData icon, String label, String value) => Expanded(
          child: Row(children: [
            IconBadge(icon, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: theme.textTheme.bodySmall),
                Text(value, style: theme.textTheme.titleSmall, maxLines: 2),
              ]),
            ),
          ]),
        );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_rounded),
            tooltip: 'Edit',
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => PersonFormScreen(person: p))),
          ),
          PopupMenuButton<String>(
            iconColor: Colors.white,
            onSelected: (v) {
              if (v == 'delete') _delete(p);
              if (v == 'timeline') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => TimelineScreen(person: p)));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'timeline', child: Text('Timeline')),
              PopupMenuItem(value: 'delete', child: Text('Delete person')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.edit_note_rounded),
        label: const Text('Add note'),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => AddConversationScreen(person: p))),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 110),
        children: [
          // ---- Hero ----
          Container(
            decoration: BoxDecoration(
              gradient: brandGradient(scheme),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 48, 20, 22),
                child: Column(children: [
                  GestureDetector(
                    onTap: () => showRelationshipSheet(context, p, health),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                      child: PersonAvatar(p, radius: 46, health: health),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(p.name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(color: Colors.white)),
                  if (p.category != null || p.howMet != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [if (p.category != null) p.category!, if (p.howMet != null) p.howMet!]
                            .join(' · '),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => showRelationshipSheet(context, p, health),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.circle, size: 10, color: healthCol),
                          const SizedBox(width: 6),
                          Text(
                            health.score == null
                                ? health.label
                                : '${health.label} · ${health.score}/100',
                            style: theme.textTheme.labelLarge
                                ?.copyWith(color: const Color(0xFF1F2933)),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF1F2933)),
                        ]),
                      ),
                    ),
                  ),
                  if ((digits != null && digits.isNotEmpty) || p.email != null) ...[
                    const SizedBox(height: 18),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      if (digits != null && digits.isNotEmpty) ...[
                        contactButton(Icons.call_rounded, 'Call',
                            () => _launch(Uri(scheme: 'tel', path: digits))),
                        contactButton(Icons.sms_rounded, 'Message',
                            () => _launch(Uri(scheme: 'sms', path: digits))),
                        contactButton(Icons.chat_rounded, 'WhatsApp',
                            () => _launch(Uri.parse('https://wa.me/${digits.replaceAll('+', '')}'))),
                      ],
                      if (p.email != null)
                        contactButton(Icons.mail_rounded, 'Email',
                            () => _launch(Uri(scheme: 'mailto', path: p.email))),
                    ]),
                  ],
                ]),
              ),
            ),
          ),
          // ---- Follow-up ----
          const SectionTitle('Staying in touch'),
          Panel(
            child: Column(children: [
              Row(children: [
                info(Icons.history_rounded, 'Last contact',
                    p.lastContactedAt == null ? 'Not yet' : relativeDay(p.lastContactedAt!)),
                const SizedBox(width: 12),
                info(Icons.event_repeat_rounded, 'Next follow-up',
                    p.nextFollowUpAt == null ? 'Not scheduled' : relativeDay(p.nextFollowUpAt!)),
              ]),
              if (p.contactFrequencyDays != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pill('Every ${p.contactFrequencyDays} days', color: scheme.primary),
                ),
              ],
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Contacted today'),
                    onPressed: () async {
                      await const PeopleRepository().markContacted(p, DateTime.now());
                      if (mounted) showSnack(context, 'Marked as contacted.');
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Suggest with AI',
                  icon: const Icon(Icons.auto_awesome_rounded),
                  onPressed: () => showFollowUpAdvice(context, p),
                ),
                if (p.nextFollowUpAt != null)
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_horiz_rounded),
                    onSelected: (v) async {
                      if (v == 'snooze') {
                        await const PeopleRepository().snoozeFollowUp(p, DateTime.now());
                      } else {
                        final nd = await pickDate(context, initial: p.nextFollowUpAt);
                        if (nd == null) return;
                        final t = p.nextFollowUpAt!;
                        await const PeopleRepository().rescheduleFollowUp(
                            p, DateTime(nd.year, nd.month, nd.day, t.hour, t.minute));
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'snooze', child: Text('Snooze 1 day')),
                      PopupMenuItem(value: 'reschedule', child: Text('Reschedule…')),
                    ],
                  ),
              ]),
            ]),
          ),
          // ---- AI & insights ----
          const SectionTitle('Helpers'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              tool(Icons.bolt_rounded, 'Before\nyou meet', const Color(0xFF7A5AF8),
                  () => showMeetBrief(context, p)),
              tool(Icons.card_giftcard_rounded, 'Gift & plan\nideas', const Color(0xFFE07A2E),
                  () => showGiftIdeas(context, p)),
              tool(Icons.show_chart_rounded, 'Health\ngraph', const Color(0xFF2E9E5B),
                  () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => RelationshipScreen(person: p)))),
              tool(Icons.timeline_rounded, 'Full\ntimeline', scheme.primary,
                  () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => TimelineScreen(person: p)))),
            ]),
          ),
          // ---- Promises ----
          SectionTitle('Promises',
              subtitle: openPromises.isEmpty ? null : '${openPromises.length} open',
              trailing: IconButton.filledTonal(
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'Add promise',
                  onPressed: () => showAddCommitmentDialog(context, p))),
          Panel(
            padding: EdgeInsets.symmetric(vertical: d.commitments.isEmpty ? 14 : 6),
            child: d.commitments.isEmpty
                ? _emptyRow(Icons.task_alt_rounded, 'No promises yet.')
                : Column(children: [
                    for (final c in [...openPromises, ...donePromises.take(3)])
                      CommitmentTile(c, showPerson: false),
                  ]),
          ),
          // ---- Memories ----
          SectionTitle('Things to remember',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (d.memories.length > 5)
                  TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => MemoriesScreen(personId: p.id, personName: p.name))),
                    child: Text('All ${d.memories.length}'),
                  ),
                IconButton.filledTonal(
                    icon: const Icon(Icons.add_rounded),
                    tooltip: 'Add memory',
                    onPressed: () => showAddMemoryDialog(context, p)),
              ])),
          Panel(
            padding: EdgeInsets.symmetric(vertical: d.memories.isEmpty ? 14 : 6),
            child: d.memories.isEmpty
                ? _emptyRow(Icons.lightbulb_outline_rounded,
                    'Nothing yet. Notes you analyze with AI fill this in.')
                : Column(children: [
                    for (final m in d.memories.take(5))
                      ListTile(
                        onTap: () => showAddMemoryDialog(context, p, existing: m),
                        leading: IconButton(
                          tooltip: m.isImportant ? 'Unmark important' : 'Mark important',
                          icon: Icon(m.isImportant ? Icons.star_rounded : Icons.star_border_rounded,
                              color: m.isImportant ? const Color(0xFFE0A000) : null),
                          onPressed: () => const MemoryRepository().setImportant(m, !m.isImportant),
                        ),
                        title: Text(m.content),
                        subtitle: Text([
                          if (m.category != null) m.category!,
                          formatDate(m.createdAt),
                          if (m.source == RecordSource.ai) 'from AI note',
                        ].join(' · ')),
                        onLongPress: () async {
                          if (await confirm(context, 'Delete memory?', m.content)) {
                            await const MemoryRepository().delete(m.id!);
                          }
                        },
                      ),
                  ]),
          ),
          // ---- Dates ----
          SectionTitle('Important dates',
              trailing: IconButton.filledTonal(
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'Add important date',
                  onPressed: () => showImportantDateDialog(context, p.id!))),
          Panel(
            padding: EdgeInsets.symmetric(vertical: d.dates.isEmpty ? 14 : 6),
            child: d.dates.isEmpty
                ? _emptyRow(Icons.cake_outlined, 'No birthdays, interviews or deadlines yet.')
                : Column(children: [
                    for (final e in d.dates)
                      ListTile(
                        onTap: () => showImportantDateDialog(context, p.id!, existing: e),
                        leading: IconBadge(
                            e.eventType == 'birthday' ? Icons.cake_outlined : Icons.event_rounded,
                            color: const Color(0xFFE07A2E),
                            size: 36),
                        title: Text(e.title),
                        subtitle: Text([
                          formatDate(e.date),
                          if (e.eventType != null) e.eventType!,
                          if (e.recurring) 'yearly',
                        ].join(' · ')),
                      ),
                  ]),
          ),
          // ---- Who they know ----
          SectionTitle('Connections',
              subtitle: 'Family, friends and colleagues you both know',
              trailing: IconButton.filledTonal(
                  icon: const Icon(Icons.add_link_rounded),
                  tooltip: 'Add a connection',
                  onPressed: () => showAddConnection(context, p))),
          Panel(
            padding: EdgeInsets.symmetric(vertical: d.links.isEmpty ? 14 : 6),
            child: d.links.isEmpty
                ? _emptyRow(Icons.hub_outlined,
                    'Link people who know each other, like "Priya is Rahul\'s sister".')
                : Column(children: [
                    for (final l in d.links)
                      if (d.linked[l.otherOf(p.id!)] case final other?)
                        ListTile(
                          leading: PersonAvatar(other, radius: 18),
                          title: Text(other.name),
                          subtitle: Text(describeLink(l, d.linked)),
                          onTap: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: other.id!))),
                          trailing: IconButton(
                            tooltip: 'Remove connection',
                            icon: const Icon(Icons.link_off_rounded),
                            onPressed: () async {
                              final ok = await confirm(context, 'Remove this connection?',
                                  describeLink(l, d.linked));
                              if (ok) await const PersonLinkRepository().delete(l.id!);
                            },
                          ),
                        ),
                  ]),
          ),
          // ---- Conversations ----
          const SectionTitle('Conversations'),
          Panel(
            padding: EdgeInsets.symmetric(vertical: d.conversations.isEmpty ? 14 : 6),
            child: d.conversations.isEmpty
                ? _emptyRow(Icons.forum_outlined, 'No conversations yet. Tap "Add note" after you talk.')
                : Column(children: [
                    for (final c in d.conversations)
                      ListTile(
                        leading: const IconBadge(Icons.forum_outlined, color: Color(0xFF7A5AF8), size: 36),
                        title: Text(c.title ?? c.summary ?? c.rawNote,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(formatDateTime(c.conversationDate)),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(c.title ?? formatDateTime(c.conversationDate)),
                            content: SingleChildScrollView(child: Text(c.rawNote)),
                            actions: [
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _editConversation(c);
                                },
                                child: const Text('Edit'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  Navigator.pop(ctx);
                                  if (await confirm(context, 'Delete conversation?',
                                      'Memories and promises from it are kept.')) {
                                    await const ConversationRepository().delete(c.id!);
                                  }
                                },
                                child: const Text('Delete'),
                              ),
                              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                            ],
                          ),
                        ),
                      ),
                  ]),
          ),
          // ---- About ----
          if (p.phone != null || p.email != null || p.notes != null) ...[
            const SectionTitle('About'),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                if (p.phone != null) _info(Icons.phone_rounded, 'Phone', p.phone!),
                if (p.email != null) _info(Icons.alternate_email_rounded, 'Email', p.email!),
                if (p.notes != null) _info(Icons.notes_rounded, 'Notes', p.notes!),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyRow(IconData icon, String text) => Row(children: [
        const SizedBox(width: 2),
        IconBadge(icon, size: 36),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ]);

  Future<void> _editConversation(Conversation c) async {
    final note = TextEditingController(text: c.rawNote);
    final summary = TextEditingController(text: c.summary);
    final title = TextEditingController(text: c.title);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit conversation'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Title (optional)'),
            ),
            TextField(
              controller: summary,
              decoration: const InputDecoration(labelText: 'Summary (optional)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: note,
              minLines: 4,
              maxLines: 12,
              decoration: const InputDecoration(labelText: 'Note'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (note.text.trim().isNotEmpty) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final s = summary.text.trim();
      final t = title.text.trim();
      await const ConversationRepository().updateNote(c,
          note: note.text.trim(), summary: s.isEmpty ? null : s, title: t.isEmpty ? null : t);
    }
    title.dispose();
    note.dispose();
    summary.dispose();
  }

  Widget _info(IconData icon, String label, String value) => ListTile(
        dense: true,
        leading: Icon(icon),
        title: Text(label),
        subtitle: Text(value),
      );
}
