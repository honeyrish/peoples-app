import '../data/repositories.dart';
import '../models/records.dart';

/// Notification buttons that act without opening the app ("Mark done",
/// "Tonight", "Tomorrow"…). Shared by the in-app handler and the background
/// handler, so a tap does the same thing whether or not the app is running.
class QuickActions {
  static const done = 'done';
  static const contacted = 'contacted';

  /// Tomorrow (kept as 'snooze' so notifications scheduled by older versions
  /// still work).
  static const tomorrow = 'snooze';
  static const hour = 'snooze_hour';
  static const tonight = 'snooze_tonight';

  static const all = {done, contacted, tomorrow, hour, tonight};
}

/// Evening reminder time for "Tonight".
const tonightHour = 19;

/// The second snooze button depends on when the reminder fires: "Tonight"
/// during the day, "1 hour" in the evening.
(String id, String label) laterSnoozeFor(DateTime firesAt) =>
    firesAt.hour < tonightHour - 2 ? (QuickActions.tonight, 'Tonight') : (QuickActions.hour, '1 hour');

/// When a snooze should ring again.
DateTime snoozeTarget(String action, DateTime now) {
  if (action == QuickActions.tonight) {
    final tonight = DateTime(now.year, now.month, now.day, tonightHour);
    if (tonight.isAfter(now.add(const Duration(minutes: 30)))) return tonight;
  }
  return now.add(const Duration(hours: 1));
}

/// Applies a quick action to the record in [payload]. Returns a short
/// confirmation, or null when [action] isn't a quick action (or the record is
/// gone).
Future<String?> applyQuickAction(String? payload, String? action, DateTime now) async {
  if (action == null || !QuickActions.all.contains(action) || payload == null) return null;
  final i = payload.indexOf(':');
  if (i < 0) return null;
  final kind = payload.substring(0, i);
  final id = int.tryParse(payload.substring(i + 1));
  if (id == null) return null;

  if (kind == 'commitment') {
    const repo = CommitmentRepository();
    final c = await repo.get(id);
    if (c == null) return null;
    switch (action) {
      case QuickActions.done:
        await repo.setStatus(c, CommitmentStatus.completed);
        return 'Marked "${c.description}" as done.';
      case QuickActions.tomorrow:
        await repo.reschedule(c, c.snoozedDueDate(now), snooze: true);
        return 'Snoozed until tomorrow.';
      case QuickActions.hour:
      case QuickActions.tonight:
        final at = snoozeTarget(action, now);
        await repo.setRemindAt(c, at);
        return action == QuickActions.tonight ? 'Reminding you tonight.' : 'Reminding you in an hour.';
    }
    return null;
  }

  if (kind == 'person') {
    const repo = PeopleRepository();
    final p = await repo.get(id);
    if (p == null) return null;
    switch (action) {
      case QuickActions.contacted:
        await repo.markContacted(p, now);
        return 'Marked ${p.name} as contacted.';
      case QuickActions.tomorrow:
        await repo.snoozeFollowUp(p, now);
        return 'Follow-up moved to tomorrow.';
      case QuickActions.hour:
      case QuickActions.tonight:
        await repo.rescheduleFollowUp(p, snoozeTarget(action, now), snooze: true);
        return action == QuickActions.tonight ? 'Reminding you tonight.' : 'Reminding you in an hour.';
    }
  }
  return null;
}
