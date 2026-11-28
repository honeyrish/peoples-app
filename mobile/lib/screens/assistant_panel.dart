import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import '../services/ai_api.dart';
import '../services/assistant_context.dart';
import '../widgets/quick_dialogs.dart';
import 'person_profile_screen.dart';

const _examples = [
  'What do I know about Rahul?',
  'What did I promise Priya?',
  'Who is learning Kotlin?',
  'Who has an interview next week?',
  'Which promises are pending?',
  "Who haven't I contacted recently?",
];

class _Turn {
  final String question;
  final AskAnswer answer;
  final Map<String, AssistantRecord> records;
  _Turn(this.question, this.answer, this.records);
}

/// "Ask AI": natural-language questions answered only from the user's records.
/// Facts are shown with links to the records they came from; AI suggestions
/// are shown separately and labelled as such.
class AssistantPanel extends StatefulWidget {
  const AssistantPanel({super.key});

  @override
  State<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<AssistantPanel> {
  final _question = TextEditingController();
  final _turns = <_Turn>[]; // newest first, this session only
  bool _busy = false;
  String? _error;
  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final h = await const SettingsRepository().askHistory();
    if (mounted) setState(() => _history = h);
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _ask([String? preset]) async {
    final q = (preset ?? _question.text).trim();
    if (q.isEmpty || _busy) return;
    _question.text = q;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final records = buildAssistantRecords(
        question: q,
        now: now,
        people: await const PeopleRepository().list(),
        memories: await const MemoryRepository().search('', limit: 5000),
        commitments: await const CommitmentRepository().byStatus(CommitmentStatus.all),
        conversations: await const ConversationRepository().all(),
        importantDates: await const ImportantDateRepository().all(),
        links: await const PersonLinkRepository().all(),
      );
      if (records.isEmpty) {
        setState(() => _error = 'Add some people and notes first. There is nothing to search yet.');
        return;
      }
      final answer = await AiApi().ask(question: q, today: now, records: records);
      await const SettingsRepository().addAskHistory(q);
      _loadHistory();
      setState(() => _turns.insert(0, _Turn(q, answer, {for (final r in records) r.ref: r})));
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRef(AssistantRecord r) async {
    if (r.commitmentId != null) {
      final c = await const CommitmentRepository().get(r.commitmentId!);
      if (c != null && mounted) await openCommitment(context, c);
      return;
    }
    if (r.personId != null && mounted) {
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: r.personId!)));
    }
  }

  static String _refLabel(AssistantRecord r) {
    final who = r.person ?? '';
    return switch (r.kind) {
      'person' => who,
      'promise' => '$who · promise',
      'conversation' => '$who · note${r.date == null ? '' : ' ${r.date}'}',
      'date' => '$who · date',
      _ => '$who · ${r.kind}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        TextField(
          controller: _question,
          textInputAction: TextInputAction.search,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _ask(),
          maxLength: 500,
          decoration: InputDecoration(
            hintText: 'Ask about the people in your life',
            border: const OutlineInputBorder(),
            counterText: '',
            suffixIcon: IconButton(
              tooltip: 'Ask',
              icon: const Icon(Icons.auto_awesome),
              onPressed: _busy ? null : _ask,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 0, children: [
          for (final e in _examples)
            ActionChip(label: Text(e), onPressed: _busy ? null : () => _ask(e)),
        ]),
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(children: [
            Text('Recent questions', style: theme.textTheme.labelLarge),
            const Spacer(),
            TextButton(
              onPressed: () async {
                await const SettingsRepository().clearAskHistory();
                _loadHistory();
              },
              child: const Text('Clear'),
            ),
          ]),
          for (final h in _history.take(5))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history, size: 20),
              title: Text(h, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: _busy ? null : () => _ask(h),
            ),
        ],
        const SizedBox(height: 4),
        Text(
          'Asking sends the relevant records (names, memories, promises, notes, dates) '
          'to your backend for this one answer. Nothing is stored there.',
          style: theme.textTheme.bodySmall,
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null)
          Card(
            color: theme.colorScheme.errorContainer,
            margin: const EdgeInsets.only(top: 16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
            ),
          ),
        for (final t in _turns) _answerCard(t, theme),
      ],
    );
  }

  Widget _answerCard(_Turn t, ThemeData theme) {
    final a = t.answer;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.question, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Text(a.answer, style: theme.textTheme.bodyLarge),
          if (!a.grounded)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('No matching records found.', style: theme.textTheme.bodySmall),
            ),
          if (a.facts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(children: [
              const Icon(Icons.verified_outlined, size: 18),
              const SizedBox(width: 6),
              Text('From your records', style: theme.textTheme.titleSmall),
            ]),
            for (final f in a.facts)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('• ${f.text}'),
                  Wrap(spacing: 6, children: [
                    for (final ref in f.refs)
                      if (t.records[ref] case final r?)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.link, size: 16),
                          label: Text(_refLabel(r)),
                          onPressed: () => _openRef(r),
                        ),
                  ]),
                ]),
              ),
          ],
          if (a.suggestions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(children: [
              const Icon(Icons.lightbulb_outline, size: 18),
              const SizedBox(width: 6),
              Text('Suggestions', style: theme.textTheme.titleSmall),
              const SizedBox(width: 6),
              Text('AI-generated, not from your records', style: theme.textTheme.bodySmall),
            ]),
            for (final s in a.suggestions)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $s')),
          ],
          for (final w in a.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(w, style: theme.textTheme.bodySmall),
            ),
        ]),
      ),
    );
  }
}
