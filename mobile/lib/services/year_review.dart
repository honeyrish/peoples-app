import '../models/person.dart';
import '../models/records.dart';

/// "Your year with your people": a look back over one calendar year, built
/// on the phone from your notes and check-ins. Pure Dart, unit-tested.
class YearReview {
  final int year;
  final int interactions;
  final int peopleInTouch;
  final int newPeople;
  final List<(Person, int)> topPeople;
  final int promisesMade;
  final int promisesKept;
  final int memoriesSaved;

  /// Longest run of consecutive weeks with at least one conversation or check-in.
  final int longestStreakWeeks;

  /// People you got back in touch with after two months or more.
  final List<Person> reconnected;

  /// Interactions per month, January first.
  final List<int> perMonth;

  const YearReview({
    required this.year,
    required this.interactions,
    required this.peopleInTouch,
    required this.newPeople,
    required this.topPeople,
    required this.promisesMade,
    required this.promisesKept,
    required this.memoriesSaved,
    required this.longestStreakWeeks,
    required this.reconnected,
    required this.perMonth,
  });

  bool get isEmpty => interactions == 0 && newPeople == 0 && promisesMade == 0;

  /// Index of the busiest month, or null if there were no interactions.
  int? get busiestMonth {
    var best = -1, at = -1;
    for (var i = 0; i < 12; i++) {
      if (perMonth[i] > best) {
        best = perMonth[i];
        at = i;
      }
    }
    return best <= 0 ? null : at;
  }
}

/// Gap after which getting in touch again counts as reconnecting.
const reconnectGap = Duration(days: 60);

YearReview buildYearReview({
  required int year,
  required List<Person> people,
  List<Conversation> conversations = const [],
  List<FollowUpEvent> events = const [],
  List<Commitment> commitments = const [],
  List<Memory> memories = const [],
}) {
  bool inYear(DateTime d) => d.year == year;

  // Every interaction (conversations and "contacted" check-ins), all years,
  // so gaps across the new year are seen too.
  final byPerson = <int, List<DateTime>>{};
  void add(int personId, DateTime at) => (byPerson[personId] ??= []).add(at);
  for (final c in conversations) {
    add(c.personId, c.conversationDate);
  }
  for (final e in events) {
    if (e.kind == FollowUpEvent.contacted) add(e.personId, e.occurredAt);
  }

  final perMonth = List<int>.filled(12, 0);
  final counts = <int, int>{};
  final weeks = <int>{};
  final reconnected = <int>{};
  var total = 0;
  for (final entry in byPerson.entries) {
    final times = entry.value..sort();
    for (var i = 0; i < times.length; i++) {
      final t = times[i];
      if (!inYear(t)) continue;
      total++;
      perMonth[t.month - 1]++;
      counts[entry.key] = (counts[entry.key] ?? 0) + 1;
      weeks.add(_weekIndex(t));
      if (i > 0 && t.difference(times[i - 1]) >= reconnectGap) reconnected.add(entry.key);
    }
  }

  final byId = {for (final p in people) p.id: p};
  final top = [
    for (final e in counts.entries)
      if (byId[e.key] != null) (byId[e.key]!, e.value),
  ]..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.name.compareTo(b.$1.name));

  final made = commitments.where((c) => inYear(c.createdAt)).toList();
  final kept = made.where((c) => c.status == CommitmentStatus.completed).length;

  return YearReview(
    year: year,
    interactions: total,
    peopleInTouch: counts.length,
    newPeople: people.where((p) => inYear(p.createdAt)).length,
    topPeople: top.take(5).toList(),
    promisesMade: made.length,
    promisesKept: kept,
    memoriesSaved: memories.where((m) => inYear(m.createdAt)).length,
    longestStreakWeeks: _longestRun(weeks),
    reconnected: [for (final id in reconnected) ?byId[id]],
    perMonth: perMonth,
  );
}

/// Weeks since an epoch Monday, so consecutive weeks differ by one.
int _weekIndex(DateTime t) {
  final day = DateTime.utc(t.year, t.month, t.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  return monday.difference(DateTime.utc(2000, 1, 3)).inDays ~/ 7;
}

int _longestRun(Set<int> weeks) {
  var best = 0;
  for (final w in weeks) {
    if (weeks.contains(w - 1)) continue;
    var len = 1;
    while (weeks.contains(w + len)) {
      len++;
    }
    if (len > best) best = len;
  }
  return best;
}
