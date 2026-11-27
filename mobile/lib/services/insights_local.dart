import '../models/person.dart';
import '../models/records.dart';

/// On-device insights (no AI): relationship health, monthly recap and streaks.
/// Pure Dart so they're unit-tested.

enum HealthLevel { good, fading, attention, unknown }

class Health {
  final HealthLevel level;

  /// 0-100, higher is healthier. Null when there's nothing to judge yet.
  final int? score;
  final String label;
  const Health(this.level, this.score, this.label);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// How in-touch you are with [p], from days since the last contact compared
/// with how often you want to be in touch (monthly if not set). An overdue
/// promise to them caps the level at "fading".
Health relationshipHealth(Person p, DateTime now, {bool hasOverduePromise = false}) {
  final freq = p.contactFrequencyDays ?? 30;
  final last = p.lastContactedAt;
  if (last == null) {
    // Newly added people get a grace period before they count as neglected.
    final age = _day(now).difference(_day(p.createdAt)).inDays;
    if (age < freq) return const Health(HealthLevel.unknown, null, 'New');
    return const Health(HealthLevel.attention, 0, 'Never contacted');
  }
  final days = _day(now).difference(_day(last)).inDays;
  final ratio = days / freq;
  final score = (100 - ((ratio - 0.5).clamp(0, 2) * 50)).round().clamp(0, 100);
  var level = ratio <= 1.0
      ? HealthLevel.good
      : ratio <= 1.5
          ? HealthLevel.fading
          : HealthLevel.attention;
  if (hasOverduePromise && level == HealthLevel.good) level = HealthLevel.fading;
  final label = switch (level) {
    HealthLevel.good => 'In touch',
    HealthLevel.fading => hasOverduePromise && ratio <= 1.0 ? 'Promise overdue' : 'Drifting',
    HealthLevel.attention => 'Needs attention',
    HealthLevel.unknown => 'New',
  };
  return Health(level, score, label);
}

class MonthlyRecap {
  final DateTime month;
  final int promisesKept; // completed this month
  final int promisesDue; // due this month so far (or already done)
  final int promisesKeptOnTime; // of those due, completed by the due day
  final int peopleContacted;
  final int conversations;
  final int reconnected; // contacted after a gap of 30+ days
  final int weekStreak;
  const MonthlyRecap({
    required this.month,
    required this.promisesKept,
    required this.promisesDue,
    required this.promisesKeptOnTime,
    required this.peopleContacted,
    required this.conversations,
    required this.reconnected,
    required this.weekStreak,
  });
}

/// Interactions are conversations and "contacted" follow-up events.
MonthlyRecap monthlyRecap({
  required DateTime now,
  required List<Commitment> commitments,
  required List<Conversation> conversations,
  required List<FollowUpEvent> events,
}) {
  final start = DateTime(now.year, now.month);
  final end = DateTime(now.year, now.month + 1);
  bool inMonth(DateTime? d) => d != null && !d.isBefore(start) && d.isBefore(end);

  final kept = commitments
      .where((c) => c.status == CommitmentStatus.completed && inMonth(c.completedAt))
      .length;
  // Promises due this month so far: future ones can't be late yet, unless
  // they're already done.
  final today = _day(now);
  final due = commitments
      .where((c) =>
          c.status != CommitmentStatus.cancelled &&
          inMonth(c.dueDate) &&
          (c.status == CommitmentStatus.completed || !_day(c.dueDate!).isAfter(today)))
      .toList();
  final onTime = due
      .where((c) =>
          c.status == CommitmentStatus.completed &&
          c.completedAt != null &&
          !_day(c.completedAt!).isAfter(_day(c.dueDate!)))
      .length;

  // (personId, when) for every interaction, oldest first.
  final touches = <(int, DateTime)>[
    for (final v in conversations) (v.personId, v.conversationDate),
    for (final e in events)
      if (e.kind == FollowUpEvent.contacted) (e.personId, e.occurredAt),
  ]..sort((a, b) => a.$2.compareTo(b.$2));

  final contacted = <int>{};
  final reconnected = <int>{};
  final lastSeen = <int, DateTime>{};
  for (final (pid, at) in touches) {
    final prev = lastSeen[pid];
    if (inMonth(at)) {
      contacted.add(pid);
      if (prev != null && _day(at).difference(_day(prev)).inDays >= 30) {
        reconnected.add(pid);
      }
    }
    lastSeen[pid] = at;
  }

  return MonthlyRecap(
    month: start,
    promisesKept: kept,
    promisesDue: due.length,
    promisesKeptOnTime: onTime,
    peopleContacted: contacted.length,
    conversations: conversations.where((v) => inMonth(v.conversationDate)).length,
    reconnected: reconnected.length,
    weekStreak: weekStreak(touches.map((t) => t.$2), now),
  );
}

/// Consecutive weeks (Monday to Sunday) with at least one interaction,
/// counting back from this week. An empty current week doesn't break it.
int weekStreak(Iterable<DateTime> interactions, DateTime now) {
  DateTime monday(DateTime d) => _day(d).subtract(Duration(days: d.weekday - 1));
  final weeks = {for (final d in interactions) monday(d)};
  var week = monday(now);
  if (!weeks.contains(week)) week = DateTime(week.year, week.month, week.day - 7);
  var streak = 0;
  while (weeks.contains(week)) {
    streak++;
    week = DateTime(week.year, week.month, week.day - 7);
  }
  return streak;
}
