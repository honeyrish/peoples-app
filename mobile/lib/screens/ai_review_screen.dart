import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/ai_api.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';

/// Lets the user edit, select and confirm AI suggestions. Nothing is written to
/// the database until "Save confirmed" is tapped. Pops `true` when saved.
class AiReviewScreen extends StatefulWidget {
  final Person person;
  final Conversation conversation;
  final ExtractionResult result;
  const AiReviewScreen(
      {super.key, required this.person, required this.conversation, required this.result});

  @override
  State<AiReviewScreen> createState() => _AiReviewScreenState();
}

class _AiReviewScreenState extends State<AiReviewScreen> {
  late final _summary = TextEditingController(text: widget.result.summary);
  bool _saving = false;

  ExtractionResult get r => widget.result;

  @override
  void dispose() {
    _summary.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final now = DateTime.now();
    final pid = widget.person.id!;
    final c = widget.conversation;
    await const ConversationRepository().saveConfirmed(
      person: widget.person,
      conversation: Conversation(
        personId: pid,
        conversationDate: c.conversationDate,
        rawNote: c.rawNote,
        title: c.title,
        summary: _summary.text.trim().isEmpty ? null : _summary.text.trim(),
        source: RecordSource.ai,
        createdAt: now,
        updatedAt: now,
      ),
      memories: [
        for (final m in r.memories)
          if (m.selected && m.content.trim().isNotEmpty)
            Memory(
              personId: pid,
              content: m.content.trim(),
              category: m.category,
              source: RecordSource.ai,
              createdAt: now,
              updatedAt: now,
            ),
      ],
      commitments: [
        for (final x in r.commitments)
          if (x.selected && x.description.trim().isNotEmpty)
            Commitment(
              personId: pid,
              description: x.description.trim(),
              dueDate: x.dueDate,
              source: RecordSource.ai,
              createdAt: now,
              updatedAt: now,
            ),
      ],
      importantDates: [
        for (final d in r.importantDates)
          if (d.selected && d.date != null && d.title.trim().isNotEmpty)
            ImportantDate(
              personId: pid,
              title: d.title.trim(),
              date: d.date!,
              eventType: d.eventType,
              recurring: d.eventType == 'birthday' || d.eventType == 'anniversary',
              createdAt: now,
              updatedAt: now,
            ),
      ],
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mismatch = r.personName != null &&
        r.matchedPersonId != widget.person.id &&
        r.personName!.toLowerCase() != widget.person.name.toLowerCase();
    return Scaffold(
      appBar: AppBar(title: const Text('Review suggestions')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context, false),
                child: const Text('Discard'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save confirmed'),
              ),
            ),
          ]),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your note', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(widget.conversation.rawNote),
              ]),
            ),
          ),
          if (mismatch)
            _banner(Icons.info_outline,
                'The note seems to be about "${r.personName}". It will be saved to ${widget.person.name}.'),
          for (final w in r.warnings) _banner(Icons.warning_amber, w),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _summary,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Summary', border: OutlineInputBorder()),
            ),
          ),
          const SectionHeader('Memories'),
          if (r.memories.isEmpty) const EmptyHint('None found.'),
          for (final m in r.memories)
            _editableRow(
              selected: m.selected,
              onSelected: (v) => setState(() => m.selected = v),
              initial: m.content,
              onChanged: (v) => m.content = v,
              caption: m.category,
            ),
          const SectionHeader('Promises'),
          if (r.commitments.isEmpty) const EmptyHint('None found.'),
          for (final c in r.commitments)
            _editableRow(
              selected: c.selected,
              onSelected: (v) => setState(() => c.selected = v),
              initial: c.description,
              onChanged: (v) => c.description = v,
              caption: c.dueDateText == null ? null : 'Said: "${c.dueDateText}"',
              date: c.dueDate,
              onDate: (d) => setState(() => c.dueDate = d),
            ),
          const SectionHeader('Important dates'),
          if (r.importantDates.isEmpty) const EmptyHint('None found.'),
          for (final d in r.importantDates)
            _editableRow(
              selected: d.selected,
              onSelected: d.date == null ? null : (v) => setState(() => d.selected = v),
              initial: d.title,
              onChanged: (v) => d.title = v,
              caption: [
                d.eventType,
                if (d.dateText != null) 'Said: "${d.dateText}"',
                if (d.date == null) 'Set a date to save',
              ].join(' · '),
              date: d.date,
              onDate: (picked) => setState(() {
                d.date = picked;
                d.selected = picked != null;
              }),
            ),
          if (r.followUpSuggestion != null) ...[
            const SectionHeader('AI suggestion'),
            ListTile(
              leading: const Icon(Icons.lightbulb_outline),
              title: Text(r.followUpSuggestion!),
              subtitle: const Text('Suggestion only — not saved.'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _banner(IconData icon, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.tertiary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );

  Widget _editableRow({
    required bool selected,
    required ValueChanged<bool>? onSelected,
    required String initial,
    required ValueChanged<String> onChanged,
    String? caption,
    DateTime? date,
    ValueChanged<DateTime?>? onDate,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Checkbox(
          value: selected,
          onChanged: onSelected == null ? null : (v) => onSelected(v ?? false),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFormField(
              initialValue: initial,
              onChanged: onChanged,
              enabled: onSelected != null || onDate != null,
              decoration: const InputDecoration(isDense: true),
            ),
            if (caption != null && caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(caption, style: Theme.of(context).textTheme.bodySmall),
              ),
            if (onDate != null)
              Wrap(spacing: 8, children: [
                ActionChip(
                  avatar: const Icon(Icons.event, size: 18),
                  label: Text(date == null ? 'No date' : formatDate(date)),
                  onPressed: () async {
                    final d = await pickDate(context, initial: date);
                    if (d != null) onDate(d);
                  },
                ),
                if (date != null)
                  ActionChip(label: const Text('Clear date'), onPressed: () => onDate(null)),
              ]),
          ]),
        ),
      ]),
    );
  }
}
