import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/records.dart';

void main() {
  final created = DateTime(2026, 11, 20);
  Commitment promise(DateTime? due, {String status = CommitmentStatus.pending}) => Commitment(
      personId: 1, description: 'x', dueDate: due, status: status,
      createdAt: created, updatedAt: created);

  group('isOverdue', () {
    final dateOnly = promise(DateTime(2026, 11, 27));

    test('date-only promise is not overdue during its due day', () {
      expect(dateOnly.isOverdue(DateTime(2026, 11, 27, 0, 2)), isFalse);
      expect(dateOnly.isOverdue(DateTime(2026, 11, 27, 23, 59)), isFalse);
    });

    test('date-only promise is overdue once the day is over', () {
      expect(dateOnly.isOverdue(DateTime(2026, 11, 28)), isTrue);
    });

    test('timed promise is overdue right after its time', () {
      final timed = promise(DateTime(2026, 11, 27, 15, 30));
      expect(timed.isOverdue(DateTime(2026, 11, 27, 15, 29)), isFalse);
      expect(timed.isOverdue(DateTime(2026, 11, 27, 15, 30)), isTrue);
    });

    test('completed or undated promises are never overdue', () {
      final now = DateTime(2027);
      expect(promise(DateTime(2026, 1, 1), status: CommitmentStatus.completed).isOverdue(now),
          isFalse);
      expect(promise(null).isOverdue(now), isFalse);
    });
  });

  group('snoozedDueDate', () {
    final now = DateTime(2026, 11, 27, 0, 2);

    test('date-only stays date-only and moves to the next day', () {
      expect(promise(DateTime(2026, 11, 27)).snoozedDueDate(now), DateTime(2026, 11, 28));
      expect(promise(DateTime(2026, 11, 20)).snoozedDueDate(now), DateTime(2026, 11, 28));
      expect(promise(DateTime(2026, 12, 4)).snoozedDueDate(now), DateTime(2026, 12, 5));
      expect(promise(null).snoozedDueDate(now), DateTime(2026, 11, 28));
    });

    test('timed promise keeps its time when in the future', () {
      expect(promise(DateTime(2026, 11, 30, 15)).snoozedDueDate(now), DateTime(2026, 12, 1, 15));
    });

    test('overdue timed promise moves to this time tomorrow', () {
      expect(promise(DateTime(2026, 11, 26, 15)).snoozedDueDate(now), DateTime(2026, 11, 28, 0, 2));
    });
  });
}
