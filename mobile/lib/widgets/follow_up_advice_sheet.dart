import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/ai_api.dart';
import '../services/follow_up_advice.dart';
import 'common.dart';

/// Asks the AI when to reach out to [person] next and what to bring up.
/// Nothing changes until the user taps "Use this date".
Future<void> showFollowUpAdvice(BuildContext context, Person person) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AdviceSheet(person: person),
    );

class _AdviceSheet extends StatefulWidget {
  final Person person;
  const _AdviceSheet({required this.person});

  @override
  State<_AdviceSheet> createState() => _AdviceSheetState();
}

class _AdviceSheetState extends State<_AdviceSheet> {
  late Future<(FollowUpAdvice, DateTime?)> _future = _load();

  Future<(FollowUpAdvice, DateTime?)> _load() async {
    final p = widget.person;
    final id = p.id!;
    final now = DateTime.now();
    final availability = SettingsRepository.prefs.availability;
    final req = buildFollowUpRequest(
      person: p,
      now: now,
      availability: availability,
      memories: await const MemoryRepository().forPerson(id),
      commitments: await const CommitmentRepository().forPerson(id),
      conversations: await const ConversationRepository().forPerson(id),
      importantDates: await const ImportantDateRepository().forPerson(id),
    );
    final advice = await AiApi().suggestFollowUp(req.payload);
    final day = advice.suggestedDate;
    return (advice, day == null ? null : scheduleSuggestedDay(day, p, availability, now));
  }

  Future<void> _use(DateTime when) async {
    await const PeopleRepository().rescheduleFollowUp(widget.person, when);
    if (!mounted) return;
    Navigator.pop(context);
    showSnack(context, 'Next follow-up set for ${formatDateTime(when)}.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: FutureBuilder<(FollowUpAdvice, DateTime?)>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Looking at your notes…'),
                ]),
              );
            }
            if (snap.hasError) {
              final e = snap.error;
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(e is ApiException ? e.message : 'Something went wrong.',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => setState(() => _future = _load()),
                    child: const Text('Try again'),
                  ),
                ]),
              );
            }
            final (advice, suggested) = snap.data!;
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Text('Follow-up with ${widget.person.name}', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text('AI suggestion. Check it before using it.',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_available),
                  title: Text(suggested == null ? 'No date suggested' : formatDateTime(suggested)),
                  subtitle: Text(advice.reason),
                ),
                if (advice.talkingPoints.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Things to bring up (from your records)',
                      style: theme.textTheme.titleSmall),
                  for (final t in advice.talkingPoints)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.chat_bubble_outline, size: 20),
                      title: Text(t.text),
                    ),
                ],
                if (advice.message != null) ...[
                  const SizedBox(height: 8),
                  Text('Draft message (AI-written)', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Card(
                    child: ListTile(
                      title: Text(advice.message!),
                      trailing: IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: advice.message!));
                          if (context.mounted) showSnack(context, 'Message copied.');
                        },
                      ),
                    ),
                  ),
                ],
                for (final w in advice.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(w, style: theme.textTheme.bodySmall),
                  ),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                  const SizedBox(width: 8),
                  if (suggested != null)
                    FilledButton.icon(
                      icon: const Icon(Icons.check),
                      label: const Text('Use this date'),
                      onPressed: () => _use(suggested),
                    ),
                ]),
              ],
            );
          },
        ),
      ),
    );
  }
}
