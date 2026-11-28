import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import '../services/year_review.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'person_profile_screen.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "Your year with your people". The top card can be shared as an image;
/// it has totals only, no names.
class YearReviewScreen extends StatefulWidget {
  const YearReviewScreen({super.key});

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

class _YearReviewScreenState extends State<YearReviewScreen> {
  final _cardKey = GlobalKey();
  // In January, last year is the one worth looking back on.
  late int _year = DateTime.now().month == 1 ? DateTime.now().year - 1 : DateTime.now().year;
  late Future<YearReview> _future = _load();

  Future<YearReview> _load() async => buildYearReview(
        year: _year,
        people: await const PeopleRepository().list(),
        conversations: await const ConversationRepository().all(),
        events: await const FollowUpEventRepository().all(),
        commitments: await const CommitmentRepository().byStatus(CommitmentStatus.all),
        memories: await const MemoryRepository().search('', limit: 100000),
      );

  void _setYear(int y) => setState(() {
        _year = y;
        _future = _load();
      });

  Future<void> _share() async {
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${Directory.systemTemp.path}/my_year_$_year.png');
      await file.writeAsBytes(png!.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: 'My $_year with my people',
      ));
    } catch (e) {
      if (mounted) showSnack(context, 'Could not share: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().year;
    return Scaffold(
      appBar: AppBar(title: const Text('Your year'), actions: [
        IconButton(tooltip: 'Share as image', icon: const Icon(Icons.ios_share_rounded), onPressed: _share),
      ]),
      body: FutureBuilder<YearReview>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final r = snap.data!;
          return ListView(padding: const EdgeInsets.only(bottom: 28), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: now - 1, label: Text('${now - 1}')),
                  ButtonSegment(value: now, label: Text('$now')),
                ],
                selected: {_year},
                onSelectionChanged: (s) => _setYear(s.first),
              ),
            ),
            RepaintBoundary(key: _cardKey, child: _YearCard(r)),
            if (r.isEmpty)
              const EmptyState(
                icon: Icons.auto_awesome_rounded,
                title: 'Nothing here yet',
                message: 'Notes, check-ins and promises from this year will show up here.',
              )
            else ...[
              const SectionTitle('Through the year', subtitle: 'Conversations and check-ins per month'),
              Panel(child: SizedBox(height: 170, child: _MonthChart(r.perMonth))),
              if (r.topPeople.isNotEmpty) ...[
                const SectionTitle('Closest this year', subtitle: 'Who you were in touch with most'),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    for (final (i, (p, n)) in r.topPeople.indexed)
                      ListTile(
                        leading: Stack(clipBehavior: Clip.none, children: [
                          PersonAvatar(p),
                          Positioned(
                            right: -4,
                            bottom: -4,
                            child: CircleAvatar(
                              radius: 10,
                              backgroundColor: Theme.of(context).colorScheme.primary,
                              child: Text('${i + 1}',
                                  style: const TextStyle(fontSize: 11, color: Colors.white)),
                            ),
                          ),
                        ]),
                        title: Text(p.name),
                        trailing: Text('$n ${n == 1 ? 'time' : 'times'}'),
                        onTap: () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: p.id!))),
                      ),
                  ]),
                ),
              ],
              if (r.reconnected.isNotEmpty) ...[
                const SectionTitle('Reconnected', subtitle: 'Back in touch after two months or more'),
                Panel(
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final p in r.reconnected)
                      ActionChip(
                        avatar: PersonAvatar(p, radius: 12),
                        label: Text(p.name),
                        onPressed: () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: p.id!))),
                      ),
                  ]),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: Text(_closing(r),
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              ),
            ],
          ]);
        },
      ),
    );
  }

  static String _closing(YearReview r) {
    final month = r.busiestMonth;
    if (r.longestStreakWeeks >= 8) {
      return '${r.longestStreakWeeks} weeks in a row of staying in touch. That\'s real consistency.';
    }
    if (r.promisesMade > 0 && r.promisesKept == r.promisesMade) {
      return 'You kept every promise you made this year.';
    }
    if (month != null) return '${_monthNames[month]} was your most connected month.';
    return 'Here\'s to an even more connected year ahead.';
  }
}

class _YearCard extends StatelessWidget {
  final YearReview r;
  const _YearCard(this.r);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stat(String value, String label) => Expanded(
          child: Column(children: [
            Text(value,
                style: theme.textTheme.headlineMedium
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
          ]),
        );
    final kept = r.promisesMade == 0 ? '-' : '${(100 * r.promisesKept / r.promisesMade).round()}%';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 22),
      decoration: BoxDecoration(
        gradient: brandGradient(theme.colorScheme),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(children: [
        const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 30),
        const SizedBox(height: 8),
        Text('My ${r.year} with my people',
            style: theme.textTheme.titleLarge?.copyWith(color: Colors.white)),
        const SizedBox(height: 22),
        Row(children: [
          stat('${r.interactions}', r.interactions == 1 ? 'time in\ntouch' : 'times in\ntouch'),
          stat('${r.peopleInTouch}', r.peopleInTouch == 1 ? 'person\nI talked to' : 'people\nI talked to'),
          stat('${r.newPeople}', r.newPeople == 1 ? 'new\nperson' : 'new\npeople'),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          stat(kept, 'promises\nkept'),
          stat('${r.longestStreakWeeks}', 'longest week\nstreak'),
          stat('${r.reconnected.length}',
              r.reconnected.length == 1 ? 'person\nreconnected' : 'people\nreconnected'),
        ]),
        const SizedBox(height: 18),
        Text("People's App", style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70)),
      ]),
    );
  }
}

class _MonthChart extends StatelessWidget {
  final List<int> perMonth;
  const _MonthChart(this.perMonth);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final max = perMonth.fold<int>(0, (a, b) => a > b ? a : b);
    return BarChart(BarChartData(
      maxY: (max < 4 ? 4 : max + 1).toDouble(),
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipItem: (group, _, rod, _) =>
              BarTooltipItem('${_monthNames[group.x].substring(0, 3)}: ${rod.toY.toInt()}',
                  TextStyle(color: scheme.onInverseSurface)),
          getTooltipColor: (_) => scheme.inverseSurface,
        ),
      ),
      titlesData: FlTitlesData(
        leftTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        topTitles: const AxisTitles(),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, _) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_monthNames[v.toInt()][0], style: Theme.of(context).textTheme.labelSmall),
            ),
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < 12; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: perMonth[i].toDouble(),
              width: 14,
              color: scheme.primary,
              borderRadius: BorderRadius.circular(6),
            ),
          ]),
      ],
    ));
  }
}
