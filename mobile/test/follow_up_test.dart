import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/data/repositories.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/follow_up.dart';

void main() {
  final now = DateTime(2026, 11, 26, 9); // Thursday

  group('FollowUpScheduler.next', () {
    test('null when no frequency', () {
      expect(FollowUpScheduler.next(lastContact: now, frequencyDays: null, now: now), isNull);
    });

    test('adds frequency to last contact at default time', () {
      final next = FollowUpScheduler.next(
          lastContact: DateTime(2026, 11, 20, 18), frequencyDays: 7, now: now);
      expect(next, DateTime(2026, 11, 27, 10));
    });

    test('uses now when never contacted', () {
      final next = FollowUpScheduler.next(lastContact: null, frequencyDays: 3, now: now);
      expect(next, DateTime(2026, 11, 29, 10));
    });

    test('moves forward to a preferred weekday and time', () {
      // +7 days = Thu Dec 3; preferred Saturday -> Sat Dec 5 at 18:30.
      final next = FollowUpScheduler.next(
          lastContact: now,
          frequencyDays: 7,
          preferredDays: [6],
          preferredTime: '18:30',
          now: now);
      expect(next, DateTime(2026, 12, 5, 18, 30));
    });

    test('ignores malformed time', () {
      expect(FollowUpScheduler.parseTime('25:00'), isNull);
      expect(FollowUpScheduler.parseTime('7:05'), (7, 5));
    });
  });

  group('ImportantDateRepository.nextOccurrence', () {
    ImportantDate date(DateTime d, {bool recurring = false}) => ImportantDate(
        personId: 1, title: 't', date: d, recurring: recurring, createdAt: now, updatedAt: now);
    final today = DateTime(2026, 11, 26);

    test('one-off past date has no next occurrence', () {
      expect(ImportantDateRepository.nextOccurrence(date(DateTime(2026, 1, 1)), today), isNull);
    });

    test('recurring birthday rolls to next year', () {
      expect(
          ImportantDateRepository.nextOccurrence(
              date(DateTime(2000, 3, 14), recurring: true), today),
          DateTime(2027, 3, 14));
    });
  });
}
