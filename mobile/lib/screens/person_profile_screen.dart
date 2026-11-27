import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';
import '../widgets/follow_up_advice_sheet.dart';
import '../widgets/person_ai_sheets.dart';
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
  _Profile(this.person, this.commitments, this.memories, this.conversations, this.dates);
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

  Future<_Profile?> _load() async {
    final id = widget.personId;
    final person = await const PeopleRepository().get(id);
    if (person == null) return null;
    return _Profile(
      person,
      await const CommitmentRepository().forPerson(id),
      await const MemoryRepository().forPerson(id),
      await const ConversationRepository().forPerson(id),
      await const ImportantDateRepository().forPerson(id),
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
    final digits = p.phone?.replaceAll(RegExp(r'[^\d+]'), '');
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.timeline),
            tooltip: 'Timeline',
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => TimelineScreen(person: p))),
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit',
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => PersonFormScreen(person: p))),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'delete') _delete(p);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete', child: Text('Delete person')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.edit_note),
        label: const Text('Add note'),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => AddConversationScreen(person: p))),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final now = DateTime.now();
            final health = relationshipHealth(p, now,
                hasOverduePromise: d.commitments.any((c) => c.isOverdue(now)));
            return Column(children: [
              Center(child: PersonAvatar(p, radius: 40, health: health)),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  health.score == null ? health.label : '${health.label} · ${health.score}/100',
                  style: TextStyle(
                      color: healthColor(health.level, Theme.of(context).colorScheme),
                      fontWeight: FontWeight.w600),
                ),
              ),
            ]);
          }),
          const SizedBox(height: 8),
          Center(child: Text(p.name, style: theme.textTheme.headlineSmall)),
          if (p.category != null) Center(child: Text(p.category!)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (digits != null && digits.isNotEmpty) ...[
                IconButton.filledTonal(
                    tooltip: 'Call',
                    icon: const Icon(Icons.call),
                    onPressed: () => _launch(Uri(scheme: 'tel', path: digits))),
                IconButton.filledTonal(
                    tooltip: 'Message',
                    icon: const Icon(Icons.sms),
                    onPressed: () => _launch(Uri(scheme: 'sms', path: digits))),
                IconButton.filledTonal(
                    tooltip: 'WhatsApp',
                    icon: const Icon(Icons.chat),
                    onPressed: () => _launch(
                        Uri.parse('https://wa.me/${digits.replaceAll('+', '')}'))),
              ],
              if (p.email != null)
                IconButton.filledTonal(
                    tooltip: 'Email',
                    icon: const Icon(Icons.email),
                    onPressed: () => _launch(Uri(scheme: 'mailto', path: p.email))),
            ],
          ),
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                _info(Icons.history, 'Last contacted',
                    p.lastContactedAt == null ? 'Never' : relativeDay(p.lastContactedAt!)),
                _info(Icons.event_repeat, 'Next follow-up',
                    p.nextFollowUpAt == null ? 'Not scheduled' : formatDateTime(p.nextFollowUpAt)),
                if (p.contactFrequencyDays != null)
                  _info(Icons.repeat, 'Frequency', 'Every ${p.contactFrequencyDays} days'),
                if (p.howMet != null) _info(Icons.handshake_outlined, 'How you met', p.howMet!),
                if (p.phone != null) _info(Icons.phone, 'Phone', p.phone!),
                if (p.email != null) _info(Icons.alternate_email, 'Email', p.email!),
                if (p.notes != null) _info(Icons.notes, 'Notes', p.notes!),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      if (p.nextFollowUpAt != null) ...[
                        TextButton(
                          onPressed: () =>
                              const PeopleRepository().snoozeFollowUp(p, DateTime.now()),
                          child: const Text('Snooze 1 day'),
                        ),
                        TextButton(
                          onPressed: () async {
                            final d = await pickDate(context, initial: p.nextFollowUpAt);
                            if (d == null) return;
                            final t = p.nextFollowUpAt!;
                            await const PeopleRepository().rescheduleFollowUp(
                                p, DateTime(d.year, d.month, d.day, t.hour, t.minute));
                          },
                          child: const Text('Reschedule'),
                        ),
                      ],
                      TextButton.icon(
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Suggest with AI'),
                        onPressed: () => showFollowUpAdvice(context, p),
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.check),
                        label: const Text('Mark contacted today'),
                        onPressed: () async {
                          await const PeopleRepository().markContacted(p, DateTime.now());
                          if (mounted) showSnack(context, 'Marked as contacted.');
                        },
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              ActionChip(
                avatar: const Icon(Icons.bolt, size: 18),
                label: const Text('Before you meet'),
                onPressed: () => showMeetBrief(context, p),
              ),
              ActionChip(
                avatar: const Icon(Icons.card_giftcard, size: 18),
                label: const Text('Gift & plan ideas'),
                onPressed: () => showGiftIdeas(context, p),
              ),
            ]),
          ),
          SectionHeader('Promises',
              trailing: IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add promise',
                  onPressed: () => showAddCommitmentDialog(context, p))),
          if (d.commitments.isEmpty) const EmptyHint('No promises yet.'),
          for (final c in d.commitments) CommitmentTile(c, showPerson: false),
          SectionHeader('Memories',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (d.memories.length > 5)
                  TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => MemoriesScreen(personId: p.id, personName: p.name))),
                    child: Text('All ${d.memories.length}'),
                  ),
                IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: 'Add memory',
                    onPressed: () => showAddMemoryDialog(context, p)),
              ])),
          if (d.memories.isEmpty) const EmptyHint('Nothing remembered yet.'),
          for (final m in d.memories.take(5))
            ListTile(
              onTap: () => showAddMemoryDialog(context, p, existing: m),
              leading: IconButton(
                tooltip: m.isImportant ? 'Unmark important' : 'Mark important',
                icon: Icon(m.isImportant ? Icons.star : Icons.star_border),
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
          SectionHeader('Important dates',
              trailing: IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add important date',
                  onPressed: () => showImportantDateDialog(context, p.id!))),
          if (d.dates.isEmpty) const EmptyHint('No birthdays, interviews or deadlines yet.'),
          for (final e in d.dates)
            ListTile(
              onTap: () => showImportantDateDialog(context, p.id!, existing: e),
              leading: const Icon(Icons.event),
              title: Text(e.title),
              subtitle: Text([
                formatDate(e.date),
                if (e.eventType != null) e.eventType!,
                if (e.recurring) 'yearly',
              ].join(' · ')),
            ),
          const SectionHeader('Conversations'),
          if (d.conversations.isEmpty) const EmptyHint('No conversations recorded.'),
          for (final c in d.conversations)
            ListTile(
              leading: const Icon(Icons.forum_outlined),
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
        ],
      ),
    );
  }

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
