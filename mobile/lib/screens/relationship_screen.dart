import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/insights_local.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

/// How your relationship with one person has developed: health over the last
/// 90 days, interactions per week, and a few honest numbers.
class RelationshipScreen extends StatefulWidget {
  final Person person;
  const RelationshipScreen({super.key, required this.person});

  @override
  State<RelationshipScreen> createState() => _RelationshipScreenState();
}

class _Data {
  final RelationshipStory story;
  final Health health;
  final int promisesKept;
  final int promisesTotal;
  final int memories;
  const _Data(this.story, this.health, this.promisesKept, this.promisesTotal, this.memories);
}

class _RelationshipScreenState extends State<RelationshipScreen> {
  late final Future<_Data> _future = _load();

  Future<_Data> _load() async {
    final p = widget.person;
    final id = p.id!;
    final now = DateTime.now();
    final conversations = await const ConversationRepository().forPerson(id);
    final events = await const FollowUpEventRepository().forPerson(id);
    final commitments = await const CommitmentRepository().forPerson(id);
    final touches = [
      for (final c in conversations) c.conversationDate,
      for (final e in events)
        if (e.kind == FollowUpEvent.contacted) e.occurredAt,
      ?p.lastContactedAt,
    ];
    final story = relationshipStory(
        interactions: touches, now: now, frequencyDays: p.contactFrequencyDays);
    final relevant = commitments.where((c) => c.status != CommitmentStatus.cancelled).toList();
    return _Data(
      story,
      relationshipHealth(p, now, hasOverduePromise: commitments.any((c) => c.isOverdue(now))),
      relevant.where((c) => c.status == CommitmentStatus.completed).length,
      relevant.length,
      (await const MemoryRepository().forPerson(id)).length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    return Scaffold(
      appBar: AppBar(title: Text('You & ${p.name.split(' ').first}')),
      body: FutureBuilder<_Data>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            _scoreCard(d),
            SectionTitle('Relationship health',
                subtitle: d.story.interactions < 3
                    ? 'Last 90 days · fills in as you add notes and check-ins'
                    : 'Last 90 days'),
            Panel(
              padding: const EdgeInsets.fromLTRB(8, 20, 18, 8),
              child: SizedBox(height: 200, child: _healthChart(d.story)),
            ),
            const SectionTitle('Time together', subtitle: 'Conversations and check-ins per week'),
            Panel(
              padding: const EdgeInsets.fromLTRB(8, 20, 18, 8),
              child: SizedBox(height: 170, child: _weeklyChart(d.story)),
            ),
            const SectionTitle('By the numbers'),
            _numbers(d),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Text(
                'Health compares the days since you were last in touch with how often you want '
                'to be (${p.contactFrequencyDays == null ? 'monthly by default' : 'every ${p.contactFrequencyDays} days'}). '
                'It\'s calculated on your phone from your notes and check-ins.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _scoreCard(_Data d) {
    final theme = Theme.of(context);
    final h = d.health;
    final color = healthColor(h.level, theme.colorScheme);
    final trend = _trend(d.story);
    return Panel(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        SizedBox(
          width: 92,
          height: 92,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: (h.score ?? 0) / 100,
                strokeWidth: 9,
                strokeCap: StrokeCap.round,
                backgroundColor: color.withValues(alpha: 0.15),
                color: color,
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text(h.score == null ? '–' : '${h.score}',
                  style: theme.textTheme.headlineMedium?.copyWith(color: color)),
              Text('of 100', style: theme.textTheme.labelMedium),
            ]),
          ]),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(h.label, color: color),
            const SizedBox(height: 8),
            Text(_headline(h), style: theme.textTheme.titleMedium),
            if (trend != null) ...[
              const SizedBox(height: 6),
              Row(children: [
                Icon(trend >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                    size: 18, color: trend >= 0 ? const Color(0xFF2E9E5B) : const Color(0xFFD64545)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    trend == 0
                        ? 'Steady over the last 30 days'
                        : '${trend > 0 ? 'Up' : 'Down'} ${trend.abs()} points in 30 days',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }

  String _headline(Health h) => switch (h.level) {
        HealthLevel.good => 'You two are in a good rhythm.',
        HealthLevel.fading => 'It\'s been a little while. A quick message would help.',
        HealthLevel.attention => 'Time to reconnect. Even a short hello counts.',
        HealthLevel.unknown => 'Add a note after you talk to start the story.',
      };

  /// Change in score over the last 30 days, or null without enough history.
  int? _trend(RelationshipStory s) {
    final scores = s.scores;
    if (scores.length < 31) return null;
    final then = scores[scores.length - 31].$2;
    final now = scores.last.$2;
    if (then == null || now == null) return null;
    return now - then;
  }

  Widget _healthChart(RelationshipStory s) {
    final scheme = Theme.of(context).colorScheme;
    final spots = [
      for (var i = 0; i < s.scores.length; i++)
        s.scores[i].$2 == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), s.scores[i].$2!.toDouble()),
    ];
    if (spots.every((sp) => sp == FlSpot.nullSpot)) {
      return const Center(child: Text('No conversations or check-ins in the last 90 days yet.'));
    }
    // With little history, mark the points so a short line is still visible.
    final few = s.interactions < 3;
    final labelStyle = Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    return LineChart(LineChartData(
      minY: 0,
      maxY: 100,
      minX: 0,
      maxX: (s.scores.length - 1).toDouble(),
      gridData: FlGridData(
        drawVerticalLine: false,
        horizontalInterval: 25,
        getDrawingHorizontalLine: (_) =>
            FlLine(color: scheme.outlineVariant.withValues(alpha: 0.4), strokeWidth: 1, dashArray: [4, 4]),
      ),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 50,
            reservedSize: 34,
            getTitlesWidget: (v, _) => Text(v.toInt().toString(), style: labelStyle),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 30,
            reservedSize: 26,
            getTitlesWidget: (v, _) {
              final i = v.toInt();
              // Skip labels that would be cut off at the right edge.
              if (i < 0 || i >= s.scores.length - 12) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(DateFormat('d MMM').format(s.scores[i].$1), style: labelStyle),
              );
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => scheme.inverseSurface,
          getTooltipItems: (items) => [
            for (final it in items)
              LineTooltipItem(
                '${DateFormat('d MMM').format(s.scores[it.x.toInt()].$1)}\n${it.y.toInt()}',
                TextStyle(color: scheme.onInverseSurface, fontWeight: FontWeight.w600),
              ),
          ],
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          curveSmoothness: 0.25,
          preventCurveOverShooting: true,
          barWidth: 3,
          color: scheme.primary,
          dotData: FlDotData(
            show: few,
            checkToShowDot: (spot, _) =>
                spot.x.toInt() == s.scores.length - 1 || spot.y == 100,
          ),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [scheme.primary.withValues(alpha: 0.28), scheme.primary.withValues(alpha: 0.0)],
            ),
          ),
        ),
      ],
    ));
  }

  Widget _weeklyChart(RelationshipStory s) {
    final scheme = Theme.of(context).colorScheme;
    final maxY = s.weekly.fold<int>(0, (m, v) => v > m ? v : m);
    final labelStyle = Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    final now = DateTime.now();
    final thisMonday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    return BarChart(BarChartData(
      maxY: (maxY < 3 ? 3 : maxY + 1).toDouble(),
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 34,
            interval: 1,
            getTitlesWidget: (v, _) => v % 1 == 0 && v > 0
                ? Text(v.toInt().toString(), style: labelStyle)
                : const SizedBox.shrink(),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 26,
            getTitlesWidget: (v, _) {
              final i = v.toInt();
              if (i % 3 != 2) return const SizedBox.shrink();
              final weekStart = DateTime(thisMonday.year, thisMonday.month,
                  thisMonday.day - 7 * (s.weekly.length - 1 - i));
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(i == s.weekly.length - 1 ? 'This wk' : DateFormat('d MMM').format(weekStart),
                    style: labelStyle),
              );
            },
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < s.weekly.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: s.weekly[i].toDouble(),
              width: 14,
              borderRadius: BorderRadius.circular(6),
              gradient: s.weekly[i] == 0 ? null : brandGradient(scheme),
              color: s.weekly[i] == 0 ? scheme.outlineVariant.withValues(alpha: 0.4) : null,
              backDrawRodData: BackgroundBarChartRodData(
                show: true,
                toY: (maxY < 3 ? 3 : maxY + 1).toDouble(),
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
              ),
            ),
          ]),
      ],
    ));
  }

  Widget _numbers(_Data d) {
    final s = d.story;
    String days(num? v) => v == null ? '–' : '${v.round()} ${v.round() == 1 ? 'day' : 'days'}';
    final tiles = [
      (Icons.forum_outlined, '${s.interactions}', 'Times in touch'),
      (Icons.timelapse_rounded, days(s.averageGapDays), 'Usual gap'),
      (Icons.hourglass_bottom_rounded, days(s.longestGapDays), 'Longest gap'),
      (Icons.task_alt_rounded, d.promisesTotal == 0 ? '–' : '${d.promisesKept}/${d.promisesTotal}',
          'Promises kept'),
      (Icons.lightbulb_outline_rounded, '${d.memories}', 'Things you know'),
      (Icons.calendar_month_rounded,
          s.firstInteraction == null ? '–' : DateFormat('MMM yyyy').format(s.firstInteraction!),
          'In touch since'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          for (final (icon, value, label) in tiles)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45)),
              ),
              child: StatTile(icon: icon, value: value, label: label),
            ),
        ],
      ),
    );
  }
}

/// The small sheet you get by tapping the health ring: score, meaning, and a
/// way into the full story.
Future<void> showRelationshipSheet(BuildContext context, Person person, Health health) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final color = healthColor(health.level, theme.colorScheme);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            PersonAvatar(person, radius: 34, health: health),
            const SizedBox(height: 12),
            Text(person.name, style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Pill(health.score == null ? health.label : '${health.label} · ${health.score}/100',
                color: color),
            const SizedBox(height: 14),
            Text(
              switch (health.level) {
                HealthLevel.good => 'You\'ve been in touch about as often as you wanted to.',
                HealthLevel.fading =>
                  'It\'s been a bit longer than you\'d like, or a promise is overdue.',
                HealthLevel.attention => 'It\'s been a long time. Reaching out would help.',
                HealthLevel.unknown => 'Recently added. Add a note after you talk to start tracking.',
              },
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.show_chart_rounded),
                label: const Text('Show more'),
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => RelationshipScreen(person: person)));
                },
              ),
            ),
          ]),
        ),
      );
    },
  );
}
