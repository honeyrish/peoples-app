import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';

/// "Your month": promises kept, people contacted, reconnections and the weekly
/// streak. The card can be shared as an image; it contains no names.
class RecapScreen extends StatefulWidget {
  const RecapScreen({super.key});

  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> {
  final _cardKey = GlobalKey();
  late final Future<MonthlyRecap> _future = _load();

  Future<MonthlyRecap> _load() async => monthlyRecap(
        now: DateTime.now(),
        commitments: await const CommitmentRepository().byStatus(CommitmentStatus.all),
        conversations: await const ConversationRepository().all(),
        events: await const FollowUpEventRepository().all(),
      );

  Future<void> _share() async {
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${Directory.systemTemp.path}/my_month.png');
      await file.writeAsBytes(png!.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: 'My month in People\'s App',
      ));
    } catch (e) {
      if (mounted) showSnack(context, 'Could not share: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your month'), actions: [
        IconButton(tooltip: 'Share as image', icon: const Icon(Icons.share), onPressed: _share),
      ]),
      body: FutureBuilder<MonthlyRecap>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final r = snap.data!;
          return ListView(padding: const EdgeInsets.all(16), children: [
            RepaintBoundary(key: _cardKey, child: _RecapCard(r)),
            const SizedBox(height: 16),
            Text(_encouragement(r), textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge),
          ]);
        },
      ),
    );
  }

  static String _encouragement(MonthlyRecap r) {
    if (r.promisesDue > 0 && r.promisesKeptOnTime == r.promisesDue) {
      return 'Every promise due this month was kept on time. Impressive!';
    }
    if (r.weekStreak >= 4) return '${r.weekStreak} weeks in a row of staying in touch. Keep it going!';
    if (r.reconnected > 0) return 'You reconnected with ${r.reconnected} people. That matters.';
    if (r.peopleContacted == 0) return 'A quick message to someone today starts your streak.';
    return 'Nice work staying in touch this month.';
  }
}

class _RecapCard extends StatelessWidget {
  final MonthlyRecap r;
  const _RecapCard(this.r);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget stat(IconData icon, String value, String label) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Icon(icon, color: scheme.onPrimaryContainer),
              const SizedBox(height: 6),
              Text(value, style: text.headlineMedium?.copyWith(
                  color: scheme.onPrimaryContainer, fontWeight: FontWeight.bold)),
              Text(label, textAlign: TextAlign.center,
                  style: text.labelMedium?.copyWith(color: scheme.onPrimaryContainer)),
            ]),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(children: [
        Text(DateFormat.yMMMM().format(r.month),
            style: text.titleLarge?.copyWith(color: scheme.onPrimaryContainer)),
        const SizedBox(height: 4),
        Text('My month in People\'s App',
            style: text.bodySmall?.copyWith(color: scheme.onPrimaryContainer)),
        const SizedBox(height: 12),
        Row(children: [
          stat(Icons.task_alt, '${r.promisesKept}', 'promises\nkept'),
          stat(Icons.schedule, r.promisesDue == 0 ? '-' : '${r.promisesKeptOnTime}/${r.promisesDue}',
              'kept on\ntime'),
          stat(Icons.local_fire_department, '${r.weekStreak}', 'week\nstreak'),
        ]),
        Row(children: [
          stat(Icons.people_alt_outlined, '${r.peopleContacted}', 'people\ncontacted'),
          stat(Icons.forum_outlined, '${r.conversations}', 'conversations\nnoted'),
          stat(Icons.favorite_outline, '${r.reconnected}', 'people\nreconnected'),
        ]),
      ]),
    );
  }
}
