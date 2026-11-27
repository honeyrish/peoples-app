import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/ai_api.dart';
import '../services/follow_up_advice.dart';

/// The person's records in the shape the AI endpoints expect.
Future<Map<String, Object?>> personPayload(Person p) async {
  final id = p.id!;
  return buildFollowUpRequest(
    person: p,
    now: DateTime.now(),
    availability: SettingsRepository.prefs.availability,
    memories: await const MemoryRepository().forPerson(id),
    commitments: await const CommitmentRepository().forPerson(id),
    conversations: await const ConversationRepository().forPerson(id),
    importantDates: await const ImportantDateRepository().forPerson(id),
  ).payload;
}

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: child,
        ),
      ),
    );

/// Loading / error / content wrapper shared by the AI sheets.
class _AiFuture<T> extends StatefulWidget {
  final Future<T> Function() load;
  final String loadingText;
  final Widget Function(BuildContext, T) builder;
  const _AiFuture({required this.load, required this.loadingText, required this.builder});

  @override
  State<_AiFuture<T>> createState() => _AiFutureState<T>();
}

class _AiFutureState<T> extends State<_AiFuture<T>> {
  late Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(widget.loadingText),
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
                  onPressed: () => setState(() => _future = widget.load()),
                  child: const Text('Try again'),
                ),
              ]),
            );
          }
          return widget.builder(context, snap.data as T);
        },
      );
}

/// "Before you meet": a quick refresher on [person].
Future<void> showMeetBrief(BuildContext context, Person person) => _sheet(
      context,
      _AiFuture<MeetBrief>(
        load: () async => AiApi().brief(await personPayload(person)),
        loadingText: 'Getting you up to speed…',
        builder: (context, b) {
          final theme = Theme.of(context);
          return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
            Text('Before you meet ${person.name.split(' ').first}', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(b.summary, style: theme.textTheme.bodyLarge),
            if (b.facts.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Remember (from your records)', style: theme.textTheme.titleSmall),
              for (final f in b.facts)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.push_pin_outlined, size: 20),
                  title: Text(f.text),
                ),
            ],
            if (b.questions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Questions you could ask (AI suggestions)', style: theme.textTheme.titleSmall),
              for (final q in b.questions)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.help_outline, size: 20),
                  title: Text(q),
                ),
            ],
          ]);
        },
      ),
    );

/// Gift or plan ideas for [person], optionally for an [occasion].
Future<void> showGiftIdeas(BuildContext context, Person person) async {
  const occasions = ['Just because', 'Birthday', 'Congratulations', 'Thank you', 'Cheer up'];
  final occasion = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text("What's the occasion?"),
      children: [
        for (final o in occasions)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, o), child: Text(o)),
      ],
    ),
  );
  if (occasion == null || !context.mounted) return;
  await _sheet(
    context,
    _AiFuture<List<GiftIdea>>(
      load: () async => AiApi().ideas(await personPayload(person),
          occasion: occasion == 'Just because' ? null : occasion),
      loadingText: 'Thinking of ideas…',
      builder: (context, ideas) {
        final theme = Theme.of(context);
        return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          Text('Ideas for ${person.name.split(' ').first}', style: theme.textTheme.titleLarge),
          Text('$occasion · AI suggestions based on what you saved', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          if (ideas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Not enough saved about them yet. Add a few notes or memories first.'),
            ),
          for (final i in ideas)
            Card(
              child: ListTile(
                leading: const Icon(Icons.card_giftcard),
                title: Text(i.title),
                subtitle: Text(i.why),
              ),
            ),
        ]);
      },
    ),
  );
}
