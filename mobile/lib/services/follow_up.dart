import 'availability.dart';

/// Pure scheduling logic for follow-ups (no Flutter / DB dependencies, so it is
/// unit-testable).
class FollowUpScheduler {
  static const defaultHour = 10;

  /// Next follow-up = last contact (or now) + frequency, then moved forward to
  /// the first day that is both a preferred day (if any are set) and inside the
  /// user's [availability], at the preferred time of day clamped into the
  /// availability window.
  ///
  /// Returns null when the person has no contact frequency set.
  static DateTime? next({
    required DateTime? lastContact,
    required int? frequencyDays,
    List<int> preferredDays = const [],
    String? preferredTime,
    Availability availability = Availability.always,
    required DateTime now,
  }) {
    if (frequencyDays == null || frequencyDays <= 0) return null;
    final base = lastContact ?? now;
    final start = DateTime(base.year, base.month, base.day + frequencyDays);

    final preferred = preferredDays.where((d) => d >= 1 && d <= 7).toSet();
    final (h, m) = parseTime(preferredTime) ?? (defaultHour, 0);
    final minutes = availability.clampMinutes(h * 60 + m);

    // Two weeks is always enough to find a matching weekday. If preferred days
    // and available days never overlap, fall back to availability alone.
    for (final requirePreferred in [true, false]) {
      for (var i = 0; i < 14; i++) {
        final day = DateTime(start.year, start.month, start.day + i);
        if (requirePreferred && preferred.isNotEmpty && !preferred.contains(day.weekday)) {
          continue;
        }
        if (!availability.allowsDay(day.weekday)) continue;
        return day.add(Duration(minutes: minutes));
      }
    }
    return start.add(Duration(minutes: minutes));
  }

  /// Parses "HH:mm" (24h). Returns null if malformed.
  static (int, int)? parseTime(String? value) {
    if (value == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return (h, min);
  }

  static String formatTime(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}
