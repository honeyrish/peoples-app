import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../services/ai_api.dart';
import '../services/daily_briefing.dart';
import '../widgets/common.dart';
import 'person_profile_screen.dart';

/// Today's briefing: built on the phone; "Summarize with AI" rewrites it as a
/// short friendly summary (sends only these items).
class BriefingScreen extends StatefulWidget {
  const BriefingScreen({super.key});

  @override
  State<BriefingScreen> createState() => _BriefingScreenState();
}

class _BriefingScreenState extends State<BriefingScreen> {
  late Future<(List<BriefingItem>, Map<int?, String>)> _future = _load();
  (String, List<String>)? _ai;
  bool _aiBusy = false;
  String? _aiError;

  Future<(List<BriefingItem>, Map<int?, String>)> _load() async {
    final people = await const PeopleRepository().list();
    final items = buildBriefing(
      day: DateTime.now(),
      people: people,
      openCommitments: await const CommitmentRepository().open(),
      importantDates: await const ImportantDateRepository().all(),
    );
    return (items, {for (final p in people) p.id: p.name});
  }

  Future<void> _summarize(List<BriefingItem> items, Map<int?, String> names) async {
    setState(() {
      _aiBusy = true;
      _aiError = null;
    });
    try {
      final r = await AiApi().briefing(DateTime.now(), briefingRecords(items, names));
      if (mounted) setState(() => _ai = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _aiError = e.message);
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  static IconData _icon(BriefingKind k) => switch (k) {
        BriefingKind.overduePromise => Icons.warning_amber_rounded,
        BriefingKind.promiseDue => Icons.task_alt,
        BriefingKind.followUp => Icons.call_made,
        BriefingKind.date => Icons.event,
        BriefingKind.drifting => Icons.favorite_border,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Your day')),
      body: RefreshIndicator(
        onRefresh: () async => setState(() {
          _future = _load();
          _ai = null;
        }),
        child: FutureBuilder<(List<BriefingItem>, Map<int?, String>)>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final (items, names) = snap.data!;
            return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  items.isEmpty
                      ? 'Nothing needs you today. Enjoy it, or reach out to someone for no reason.'
                      : '${items.length} thing${items.length == 1 ? '' : 's'} for today',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _ai != null
                      ? Card(
                          color: theme.colorScheme.secondaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(_ai!.$1, style: theme.textTheme.titleSmall),
                              for (final l in _ai!.$2)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text('• $l'),
                                ),
                              const SizedBox(height: 6),
                              Text('AI summary of the items below', style: theme.textTheme.bodySmall),
                            ]),
                          ),
                        )
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          OutlinedButton.icon(
                            icon: _aiBusy
                                ? const SizedBox(
                                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.auto_awesome),
                            label: const Text('Summarize with AI'),
                            onPressed: _aiBusy ? null : () => _summarize(items, names),
                          ),
                          if (_aiError != null)
                            Text(_aiError!, style: TextStyle(color: theme.colorScheme.error)),
                        ]),
                ),
              const SizedBox(height: 8),
              for (final i in items)
                ListTile(
                  leading: Icon(_icon(i.kind)),
                  title: Text(i.text),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: i.personId))),
                ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: EmptyHint('You get this as a notification each morning. '
                    'Change the time in Settings.'),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
