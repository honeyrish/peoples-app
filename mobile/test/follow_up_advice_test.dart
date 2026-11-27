import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/availability.dart';
import 'package:peoples_app/services/follow_up_advice.dart';

void main() {
  final now = DateTime(2026, 11, 27, 14); // Friday
  final priya = Person(
      id: 2,
      name: 'Priya',
      category: 'Friend',
      contactFrequencyDays: 14,
      preferredTime: '18:30',
      lastContactedAt: DateTime(2026, 11, 20, 13),
      createdAt: now,
      updatedAt: now);
  const weekends = Availability(days: {6, 7}, startMinutes: 10 * 60, endMinutes: 20 * 60);

  test('sends schedule and only the records useful for a check-in', () {
    final req = buildFollowUpRequest(
      person: priya,
      now: now,
      availability: weekends,
      memories: [
        Memory(id: 1, personId: 2, content: 'Likes  chess', createdAt: DateTime(2026, 1, 1),
            updatedAt: now),
        Memory(id: 4, personId: 2, content: 'Preparing for GATE', importance: 1,
            createdAt: DateTime(2025, 1, 1), updatedAt: now),
      ],
      commitments: [
        Commitment(id: 3, personId: 2, description: 'Send DBMS notes',
            dueDate: DateTime(2026, 11, 25), createdAt: now, updatedAt: now),
        Commitment(id: 5, personId: 2, description: 'Old done thing',
            status: CommitmentStatus.completed, createdAt: now, updatedAt: now),
      ],
      importantDates: [
        ImportantDate(id: 2, personId: 2, title: 'GATE exam', date: DateTime(2027, 1, 12),
            eventType: 'exam', createdAt: now, updatedAt: now),
        ImportantDate(id: 6, personId: 2, title: 'Birthday', date: DateTime(2001, 3, 14),
            eventType: 'birthday', recurring: true, createdAt: now, updatedAt: now),
        ImportantDate(id: 7, personId: 2, title: 'Past interview', date: DateTime(2026, 10, 1),
            createdAt: now, updatedAt: now),
      ],
    );
    final p = req.payload;
    expect(p['today'], '2026-11-27');
    expect(p['person'], {
      'name': 'Priya',
      'category': 'Friend',
      'contact_frequency_days': 14,
      'last_contacted': '2026-11-20',
      'availability': 'Sat, Sun 10:00-20:00',
    });
    final byRef = {for (final r in req.records) r.ref: r};
    // Important memories first; completed promises and past one-off dates dropped.
    expect(byRef.keys, ['m4', 'm1', 'c3', 'd2', 'd6']);
    expect(byRef['m1']!.text, 'Likes chess');
    expect(byRef['c3']!.text, contains('OVERDUE'));
    expect(byRef['d6']!.date, '2027-03-14'); // next birthday, not the birth year
  });

  test('suggested day lands at the preferred time inside availability', () {
    // Wednesday suggestion with weekend-only availability → Saturday 18:30.
    expect(scheduleSuggestedDay(DateTime(2026, 12, 2), priya, weekends, now),
        DateTime(2026, 12, 5, 18, 30));
    // No restrictions: same day at the preferred time.
    expect(scheduleSuggestedDay(DateTime(2026, 12, 2), priya, Availability.always, now),
        DateTime(2026, 12, 2, 18, 30));
    // Today, after the preferred time has passed → shortly from now.
    final late = DateTime(2026, 11, 27, 19);
    expect(scheduleSuggestedDay(DateTime(2026, 11, 27), priya, Availability.always, late),
        DateTime(2026, 11, 27, 19, 30));
  });

  test('availability description', () {
    expect(describeAvailability(Availability.always), isNull);
    expect(describeAvailability(const Availability()), 'Every day 09:00-21:00');
  });
}
