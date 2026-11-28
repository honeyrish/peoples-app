import '../models/person.dart';
import '../models/records.dart';
import 'availability.dart';

/// User preferences that shape reminders.
class ReminderPrefs {
  final bool enabled;

  /// Time of day (minutes after midnight) for reminders that only have a date
  /// (date-only promises, important dates).
  final int reminderMinutes;

  /// Extra reminder this many days before an important date (0 = day-of only).
  final int dateLeadDays;
  final Availability availability;

  /// Deliver at the exact minute (needs Android's "Alarms & reminders"
  /// permission). Off: Android may batch delivery a few minutes late.
  final bool exactTiming;

  /// A heads-up a week before birthdays and anniversaries (time for a gift).
  final bool weekAheadGifts;

  /// "How did it go?" the day after interviews, exams, trips and the like.
  final bool checkIns;

  const ReminderPrefs({
    this.enabled = true,
    this.reminderMinutes = 9 * 60,
    this.dateLeadDays = 1,
    this.availability = Availability.always,
    this.exactTiming = false,
    this.weekAheadGifts = true,
    this.checkIns = true,
  });

  ReminderPrefs copyWith({
    bool? enabled,
    int? reminderMinutes,
    int? dateLeadDays,
    Availability? availability,
    bool? exactTiming,
    bool? weekAheadGifts,
    bool? checkIns,
  }) =>
      ReminderPrefs(
        enabled: enabled ?? this.enabled,
        reminderMinutes: reminderMinutes ?? this.reminderMinutes,
        dateLeadDays: dateLeadDays ?? this.dateLeadDays,
        availability: availability ?? this.availability,
        exactTiming: exactTiming ?? this.exactTiming,
        weekAheadGifts: weekAheadGifts ?? this.weekAheadGifts,
        checkIns: checkIns ?? this.checkIns,
      );
}

class ReminderType {
  static const followUp = 'follow_up';
  static const commitment = 'commitment';
  static const importantDate = 'important_date';
  static const custom = 'custom';
}

/// Payload prefixes for reminders that open something special.
class ReminderPayload {
  /// "How did it go?" check-in after an important date: `checkin:<dateId>`.
  static const checkIn = 'checkin';

  /// Week-ahead birthday/anniversary heads-up: `gift:<personId>`.
  static const gift = 'gift';

  /// Calendar meeting with someone: `meet:<personId>`.
  static const meet = 'meet';
}

/// A calendar event with someone you track (see services/calendar_meetings.dart).
class PlannedMeeting {
  final int personId;
  final String personName;
  final String title;
  final DateTime start;

  /// What to remember, built from your notes about them.
  final String brief;
  const PlannedMeeting({
    required this.personId,
    required this.personName,
    required this.title,
    required this.start,
    required this.brief,
  });
}

/// A reminder that should exist. [key] identifies the *occurrence* (record id
/// plus target date), so editing a date produces a new key: the old
/// notification is cancelled and a new one scheduled, and an already-delivered
/// reminder is never re-sent.
class PlannedReminder {
  final String key;
  final String type;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final int? personId;
  final int? commitmentId;
  final int? importantDateId;

  /// Sent "as soon as possible" because its time already passed. Its key must
  /// not depend on that (moving) send time, or it would be re-sent every sync.
  final bool overdue;

  /// Overrides the default payload (see [ReminderPayload]).
  final String? customPayload;

  const PlannedReminder({
    required this.key,
    required this.type,
    required this.title,
    required this.body,
    required this.scheduledAt,
    this.personId,
    this.commitmentId,
    this.importantDateId,
    this.overdue = false,
    this.customPayload,
  });

  /// Tells the app what to open when the notification is tapped.
  String get payload =>
      customPayload ??
      (commitmentId != null ? 'commitment:$commitmentId' : 'person:${personId ?? 0}');

  PlannedReminder _withContentKey() => PlannedReminder(
        key: '$key#${contentFingerprint(
            '$title\n$body\n${overdue ? 'overdue' : scheduledAt.toIso8601String()}')}',
        type: type,
        title: title,
        body: body,
        scheduledAt: scheduledAt,
        personId: personId,
        commitmentId: commitmentId,
        importantDateId: importantDateId,
        overdue: overdue,
        customPayload: customPayload,
      );
}

/// A reminder row already stored in the database.
class ExistingReminder {
  final int id;
  final String key;
  final DateTime scheduledAt;
  const ExistingReminder(this.id, this.key, this.scheduledAt);
}

class ReminderDiff {
  final List<PlannedReminder> toSchedule;
  final List<ExistingReminder> toCancel;
  const ReminderDiff(this.toSchedule, this.toCancel);
}

/// Maximum reminders kept scheduled at once (soonest first). Some Android
/// vendors cap alarms per app; iOS keeps only 64.
const maxScheduledReminders = 50;

List<PlannedReminder> planReminders({
  required DateTime now,
  required ReminderPrefs prefs,
  List<Person> people = const [],
  List<Commitment> openCommitments = const [],
  List<ImportantDate> importantDates = const [],
  List<PlannedMeeting> meetings = const [],
  int horizonDays = 60,
}) {
  if (!prefs.enabled) return const [];
  final names = {for (final p in people) p.id: p.name};
  final horizon = now.add(Duration(days: horizonDays));
  final soon = now.add(const Duration(minutes: 1));
  final avail = prefs.availability;
  final out = <PlannedReminder>[];

  DateTime atReminderTime(DateTime day) =>
      DateTime(day.year, day.month, day.day).add(Duration(minutes: prefs.reminderMinutes));

  // Follow-ups: at the scheduled follow-up time; overdue ones remind once, soon.
  for (final p in people) {
    final due = p.nextFollowUpAt;
    if (due == null || due.isAfter(horizon)) continue;
    final overdue = due.isBefore(now);
    out.add(PlannedReminder(
      key: 'followup:${p.id}:${due.toIso8601String()}',
      type: ReminderType.followUp,
      title: 'Follow up with ${p.name}',
      body: overdue
          ? 'This check-in is overdue. A quick message goes a long way.'
          : 'Time for your check-in with ${p.name.split(' ').first}.',
      scheduledAt: avail.adjust(overdue ? soon : due),
      overdue: overdue,
      personId: p.id,
    ));
  }

  // Promises with their own reminder time ("Remind me"): an extra reminder
  // then, also for promises with no due date.
  for (final c in openCommitments) {
    final at = c.remindAt;
    if (!c.isOpen || at == null || !at.isAfter(now) || at.isAfter(horizon)) continue;
    final due = c.dueDate;
    final dueAt = due == null ? null : (c.isDateOnly ? atReminderTime(due) : due);
    // While the due reminder is still ahead it covers anything later. Once it
    // has passed, a reminder time (e.g. "snooze 1 hour") still counts.
    if (dueAt != null && dueAt.isAfter(now) && !at.isBefore(dueAt)) continue;
    final who = c.personName ?? names[c.personId];
    final late = dueAt != null && !dueAt.isAfter(now);
    out.add(PlannedReminder(
      key: 'commitment:${c.id}:remind:${at.toIso8601String()}',
      type: ReminderType.commitment,
      title: due == null
          ? 'Reminder'
          : (late ? 'Still to do · was due ${_shortDay(due)}' : 'Reminder · due ${_shortDay(due)}'),
      body: who == null ? c.description : '${c.description} — for $who',
      scheduledAt: avail.adjust(at),
      personId: c.personId,
      commitmentId: c.id,
    ));
  }

  // Promises with a due date. Date-only ones remind at the reminder time.
  for (final c in openCommitments) {
    final due = c.dueDate;
    if (!c.isOpen || due == null) continue;
    final hasTime = due.hour != 0 || due.minute != 0;
    final at = hasTime ? due : atReminderTime(due);
    if (at.isAfter(horizon)) continue;
    final overdue = at.isBefore(now);
    final who = c.personName ?? names[c.personId];
    out.add(PlannedReminder(
      key: 'commitment:${c.id}:${due.toIso8601String()}',
      type: ReminderType.commitment,
      title: overdue ? 'Overdue promise' : 'Promise due',
      body: who == null ? c.description : '${c.description} — for $who',
      scheduledAt: avail.adjust(overdue ? soon : at),
      overdue: overdue,
      personId: c.personId,
      commitmentId: c.id,
    ));
  }

  // Important dates: day-of, plus an optional heads-up N days before.
  final today = DateTime(now.year, now.month, now.day);
  for (final d in importantDates) {
    final occ = _nextOccurrence(d, today);
    if (occ == null || occ.isAfter(horizon)) continue;
    final who = names[d.personId];
    final label = who == null ? d.title : '$who: ${d.title}';
    final dayOf = atReminderTime(occ);
    if (!dayOf.isBefore(now) || occ == today) {
      out.add(PlannedReminder(
        key: 'date:${d.id}:${occ.toIso8601String()}:day',
        type: ReminderType.importantDate,
        title: 'Today · $label',
        body: _dateBody(d, who),
        scheduledAt: avail.adjust(dayOf.isBefore(now) ? soon : dayOf),
        overdue: dayOf.isBefore(now),
        personId: d.personId,
        importantDateId: d.id,
      ));
    }
    final lead = d.remindDaysBefore ?? prefs.dateLeadDays;
    if (lead > 0) {
      final before = atReminderTime(occ.subtract(Duration(days: lead)));
      if (before.isAfter(now)) {
        final when = lead == 1 ? 'Tomorrow' : 'In $lead days';
        out.add(PlannedReminder(
          key: 'date:${d.id}:${occ.toIso8601String()}:before$lead',
          type: ReminderType.importantDate,
          title: '$when · $label',
          body: _dateBody(d, who),
          scheduledAt: avail.adjust(before),
          personId: d.personId,
          importantDateId: d.id,
        ));
      }
    }
    // A week ahead for birthdays and anniversaries: time to plan a gift.
    final giftish = d.eventType == 'birthday' || d.eventType == 'anniversary';
    if (prefs.weekAheadGifts && giftish && lead < 7) {
      final before = atReminderTime(occ.subtract(const Duration(days: 7)));
      if (before.isAfter(now)) {
        final what = d.eventType == 'birthday' ? 'birthday' : 'anniversary';
        out.add(PlannedReminder(
          key: 'date:${d.id}:${occ.toIso8601String()}:week',
          type: ReminderType.importantDate,
          title: who == null ? 'In a week · ${d.title}' : "$who's $what is in a week",
          body: 'Time to plan a gift or a message. Tap for ideas.',
          scheduledAt: avail.adjust(before),
          personId: d.personId,
          importantDateId: d.id,
          customPayload: '${ReminderPayload.gift}:${d.personId}',
        ));
      }
    }
  }

  // "How did it go?" the day after interviews, exams, trips, hospital visits.
  if (prefs.checkIns) {
    for (final d in importantDates) {
      if (!checkInEventTypes.contains(d.eventType)) continue;
      final day = DateTime(d.date.year, d.date.month, d.date.day);
      final at = atReminderTime(day.add(const Duration(days: 1)));
      // Only the next day (with a little grace when the app was closed).
      if (at.isAfter(horizon) || now.isAfter(at.add(const Duration(hours: 12)))) continue;
      final who = names[d.personId];
      if (who == null) continue;
      out.add(PlannedReminder(
        key: 'checkin:${d.id}:${day.toIso8601String()}',
        type: ReminderType.custom,
        title: 'How did it go?',
        body: 'Ask ${who.split(' ').first} ${checkInPhrase(d)}.',
        scheduledAt: avail.adjust(at.isBefore(now) ? soon : at),
        overdue: at.isBefore(now),
        personId: d.personId,
        importantDateId: d.id,
        customPayload: '${ReminderPayload.checkIn}:${d.id}',
      ));
    }
  }

  // Calendar meetings: a refresher 30 minutes before.
  for (final m in meetings) {
    if (!m.start.isAfter(now) || m.start.isAfter(horizon)) continue;
    var at = m.start.subtract(const Duration(minutes: 30));
    if (at.isBefore(soon)) at = soon;
    final hh = m.start.hour.toString().padLeft(2, '0');
    final mm = m.start.minute.toString().padLeft(2, '0');
    out.add(PlannedReminder(
      key: 'meet:${m.personId}:${m.start.toIso8601String()}',
      type: ReminderType.custom,
      title: 'Meeting ${m.personName.split(' ').first} at $hh:$mm',
      body: m.brief,
      scheduledAt: at,
      personId: m.personId,
      customPayload: '${ReminderPayload.meet}:${m.personId}',
    ));
  }

  // The key also fingerprints the wording and send time, so renaming a person,
  // promise or date, or changing the reminder time or availability window,
  // replaces the scheduled notification instead of leaving a stale one.
  final keyed = [for (final r in out) r._withContentKey()];
  keyed.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  return keyed.length > maxScheduledReminders ? keyed.sublist(0, maxScheduledReminders) : keyed;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _shortDay(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// 32-bit FNV-1a: small, stable across runs and Dart versions (unlike
/// String.hashCode), which matters because keys are persisted.
String contentFingerprint(String s) {
  var h = 0x811c9dc5;
  for (final unit in s.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Which planned reminders are new, and which existing ones are obsolete.
ReminderDiff diffReminders(List<ExistingReminder> existing, List<PlannedReminder> planned) {
  final existingKeys = {for (final e in existing) e.key};
  final plannedKeys = {for (final p in planned) p.key};
  return ReminderDiff(
    [for (final p in planned) if (!existingKeys.contains(p.key)) p],
    [for (final e in existing) if (!plannedKeys.contains(e.key)) e],
  );
}

DateTime? _nextOccurrence(ImportantDate d, DateTime today) {
  final base = DateTime(d.date.year, d.date.month, d.date.day);
  if (!d.recurring) return base.isBefore(today) ? null : base;
  var next = DateTime(today.year, base.month, base.day);
  if (next.isBefore(today)) next = DateTime(today.year + 1, base.month, base.day);
  return next;
}

/// "how the interview went", for check-in reminders.
String checkInPhrase(ImportantDate d) => switch (d.eventType) {
      'interview' => 'how the interview went',
      'exam' => 'how the exam went',
      'competition' => 'how the competition went',
      'travel' => 'how the trip was',
      'health' => "how they're feeling",
      'moving' => 'how the move went',
      _ => 'how "${d.title}" went',
    };

/// A friendly message to send for a check-in. You can edit it before sending.
String checkInMessage(ImportantDate d, String firstName) => switch (d.eventType) {
      'interview' => 'Hey $firstName! How did the interview go?',
      'exam' => 'Hey $firstName! How did the exam go?',
      'competition' => 'Hey $firstName! How did the competition go?',
      'travel' => "Hey $firstName! How was the trip? Hope you're back safe.",
      'health' => 'Hey $firstName, just checking in. How are you feeling now?',
      'moving' => 'Hey $firstName! How did the move go? Settling in okay?',
      _ => 'Hey $firstName! How did "${d.title}" go?',
    };

String _dateBody(ImportantDate d, String? who) {
  final type = d.eventType;
  if (type == 'birthday') return 'Wish ${who ?? 'them'} a happy birthday!';
  if (type == 'anniversary') return 'Send ${who ?? 'them'} your congratulations.';
  if (type == 'interview' || type == 'exam' || type == 'competition') {
    return 'Wish ${who ?? 'them'} luck — or check in on how it went.';
  }
  return d.notes ?? 'Coming up: ${d.title}';
}
