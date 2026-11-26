/// When the user is available for follow-ups and reminders: a set of weekdays
/// and a daily time window. Pure Dart so it can be unit-tested.
class Availability {
  /// ISO weekdays (1 = Monday … 7 = Sunday). Empty means every day.
  final Set<int> days;

  /// Window start/end as minutes after midnight. `start < end`.
  final int startMinutes;
  final int endMinutes;

  const Availability({
    this.days = const {},
    this.startMinutes = 9 * 60,
    this.endMinutes = 21 * 60,
  }) : assert(startMinutes >= 0 && endMinutes <= 24 * 60 && startMinutes < endMinutes);

  /// No restrictions at all.
  static const always = Availability(startMinutes: 0, endMinutes: 24 * 60);

  bool allowsDay(int weekday) => days.isEmpty || days.contains(weekday);

  bool contains(DateTime t) {
    final m = t.hour * 60 + t.minute;
    return allowsDay(t.weekday) && m >= startMinutes && m < endMinutes;
  }

  /// Earliest moment at or after [t] that falls inside the window.
  DateTime adjust(DateTime t) {
    for (var i = 0; i < 8; i++) {
      final day = DateTime(t.year, t.month, t.day + i);
      if (!allowsDay(day.weekday)) continue;
      final windowStart = day.add(Duration(minutes: startMinutes));
      final windowEnd = day.add(Duration(minutes: endMinutes));
      if (i == 0) {
        if (t.isBefore(windowStart)) return windowStart;
        if (t.isBefore(windowEnd)) return t;
        continue;
      }
      return windowStart;
    }
    return t; // unreachable when at least one day is allowed
  }

  /// Clamps a time of day (minutes) into the window: too early or too late
  /// moves to the window start.
  int clampMinutes(int minutes) =>
      (minutes < startMinutes || minutes >= endMinutes) ? startMinutes : minutes;

  String encode() => '${(days.toList()..sort()).join(',')}|$startMinutes|$endMinutes';

  static Availability decode(String? raw) {
    if (raw == null || raw.isEmpty) return always;
    try {
      final parts = raw.split('|');
      final days = parts[0].isEmpty
          ? <int>{}
          : parts[0].split(',').map(int.parse).where((d) => d >= 1 && d <= 7).toSet();
      final start = int.parse(parts[1]);
      final end = int.parse(parts[2]);
      if (start < 0 || end > 24 * 60 || start >= end) return always;
      return Availability(days: days, startMinutes: start, endMinutes: end);
    } catch (_) {
      return always;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Availability &&
      other.startMinutes == startMinutes &&
      other.endMinutes == endMinutes &&
      other.days.length == days.length &&
      other.days.containsAll(days);

  @override
  int get hashCode => Object.hash(startMinutes, endMinutes, Object.hashAllUnordered(days));
}
