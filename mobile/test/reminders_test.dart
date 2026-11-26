import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/availability.dart';
import 'package:peoples_app/services/follow_up.dart';
import 'package:peoples_app/services/reminder_planner.dart';

void main() {
  final now = DateTime(2026, 11, 26, 12); // Thursday noon
  // Weekdays only, 18:00–21:00.
  const evenings = Availability(days: {1, 2, 3, 4, 5}, startMinutes: 18 * 60, endMinutes: 21 * 60);

  group('Availability', () {
    test('adjust keeps times inside the window', () {
      expect(evenings.adjust(DateTime(2026, 11, 26, 19)), DateTime(2026, 11, 26, 19));
    });
    test('adjust moves early times to window start the same day', () {
      expect(evenings.adjust(DateTime(2026, 11, 26, 8)), DateTime(2026, 11, 26, 18));
    });
    test('adjust skips past the end and unavailable days', () {
      // Fri 22:00 -> Sat/Sun not allowed -> Mon 18:00.
      expect(evenings.adjust(DateTime(2026, 11, 27, 22)), DateTime(2026, 11, 30, 18));
    });
    test('encode/decode round-trips and rejects junk', () {
      expect(Availability.decode(evenings.encode()), evenings);
      expect(Availability.decode('garbage'), Availability.always);
      expect(Availability.decode('|600|500'), Availability.always); // start >= end
    });
  });

  group('FollowUpScheduler with availability', () {
    test('clamps preferred time into the window and skips weekends', () {
      // +2 days = Sat Nov 28 -> next weekday Mon Nov 30; 10:00 clamped to 18:00.
      final next = FollowUpScheduler.next(
          lastContact: now, frequencyDays: 2, availability: evenings, now: now);
      expect(next, DateTime(2026, 11, 30, 18));
    });
    test('falls back to availability if preferred days never overlap', () {
      final next = FollowUpScheduler.next(
          lastContact: now,
          frequencyDays: 1,
          preferredDays: [6, 7], // weekend only, but user is weekdays only
          preferredTime: '19:00',
          availability: evenings,
          now: now);
      expect(next, DateTime(2026, 11, 27, 19));
    });
  });

  group('planReminders', () {
    Person person(int id, String name, {DateTime? next}) => Person(
        id: id, name: name, nextFollowUpAt: next, createdAt: now, updatedAt: now);

    test('plans follow-ups, promises and important dates with stable keys', () {
      final plan = planReminders(
        now: now,
        prefs: const ReminderPrefs(dateLeadDays: 1),
        people: [person(1, 'Rahul Sharma', next: DateTime(2026, 12, 3, 10))],
        openCommitments: [
          Commitment(id: 5, personId: 1, description: 'Send resources',
              dueDate: DateTime(2026, 11, 27), createdAt: now, updatedAt: now),
        ],
        importantDates: [
          ImportantDate(id: 9, personId: 1, title: 'Birthday', date: DateTime(2000, 12, 1),
              eventType: 'birthday', recurring: true, createdAt: now, updatedAt: now),
        ],
      );
      expect(plan.map((r) => (r.key, r.scheduledAt)), [
        ('commitment:5:2026-11-27T00:00:00.000', DateTime(2026, 11, 27, 9)),
        ('date:9:2026-12-01T00:00:00.000:before1', DateTime(2026, 11, 30, 9)),
        ('date:9:2026-12-01T00:00:00.000:day', DateTime(2026, 12, 1, 9)),
        ('followup:1:2026-12-03T10:00:00.000', DateTime(2026, 12, 3, 10)),
      ]);
      expect(plan.first.body, 'Send resources — for Rahul Sharma');
      expect(plan.first.payload, 'commitment:5');
      expect(plan.last.payload, 'person:1');
      expect(plan[2].body, 'Wish Rahul Sharma a happy birthday!');
    });

    test('overdue items remind once, soon, inside availability', () {
      final plan = planReminders(
        now: now,
        prefs: const ReminderPrefs(availability: evenings),
        people: [person(1, 'Priya', next: DateTime(2026, 11, 20, 10))],
      );
      expect(plan.single.title, 'Follow up with Priya');
      expect(plan.single.scheduledAt, DateTime(2026, 11, 26, 18));
    });

    test('nothing planned when disabled; completed promises ignored', () {
      expect(
          planReminders(now: now, prefs: const ReminderPrefs(enabled: false),
              people: [person(1, 'A', next: now.add(const Duration(days: 1)))]),
          isEmpty);
      expect(
          planReminders(now: now, prefs: const ReminderPrefs(), openCommitments: [
            Commitment(id: 1, personId: 1, description: 'x', dueDate: DateTime(2026, 12, 1),
                status: CommitmentStatus.completed, createdAt: now, updatedAt: now),
          ]),
          isEmpty);
    });
  });

  test('diffReminders schedules new keys and cancels obsolete ones', () {
    PlannedReminder p(String key) => PlannedReminder(
        key: key, type: ReminderType.custom, title: '', body: '', scheduledAt: now);
    final diff = diffReminders(
      [ExistingReminder(1, 'a', now), ExistingReminder(2, 'b', now)],
      [p('b'), p('c')],
    );
    expect(diff.toSchedule.map((r) => r.key), ['c']);
    expect(diff.toCancel.map((r) => r.id), [1]);
  });
}
