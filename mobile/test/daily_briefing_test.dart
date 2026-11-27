import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/daily_briefing.dart';

void main() {
  final day = DateTime(2026, 11, 28);
  final old = DateTime(2026, 1, 1);
  Person p(int id, String name, {DateTime? next, DateTime? last, int? freq}) => Person(
      id: id,
      name: name,
      nextFollowUpAt: next,
      lastContactedAt: last,
      contactFrequencyDays: freq,
      createdAt: old,
      updatedAt: old);

  test('orders overdue promises, due promises, follow-ups, dates, then drifting people', () {
    final items = buildBriefing(
      day: day,
      people: [
        p(1, 'Priya', last: DateTime(2026, 11, 27)),
        p(2, 'Rahul', next: DateTime(2026, 11, 28, 10), last: DateTime(2026, 11, 20)),
        p(3, 'Ananya', last: DateTime(2026, 9, 1), freq: 14),
        p(4, 'Kiran', last: DateTime(2026, 11, 25)),
      ],
      openCommitments: [
        Commitment(id: 7, personId: 1, description: 'Send DBMS notes',
            dueDate: DateTime(2026, 11, 29), createdAt: old, updatedAt: old),
        Commitment(id: 8, personId: 2, description: 'Return book',
            dueDate: DateTime(2026, 11, 20), createdAt: old, updatedAt: old),
        Commitment(id: 9, personId: 1, description: 'Later thing',
            dueDate: DateTime(2026, 12, 20), createdAt: old, updatedAt: old),
      ],
      importantDates: [
        ImportantDate(id: 3, personId: 4, title: 'Birthday', date: DateTime(2001, 11, 30),
            recurring: true, createdAt: old, updatedAt: old),
        ImportantDate(id: 4, personId: 4, title: 'Exam', date: DateTime(2027, 1, 10),
            createdAt: old, updatedAt: old),
      ],
    );
    expect(items.map((i) => i.text).toList(), [
      'Promise to Rahul: Return book (overdue)',
      'Promise to Priya: Send DBMS notes (due tomorrow)',
      'Check in with Rahul',
      "Kiran's birthday is in 2 days",
      "You haven't spoken to Ananya in 88 days",
    ]);
  });

  test('notification text summarises the top items', () {
    expect(briefingNotification(const []), isNull);
    final items = [
      for (var i = 0; i < 5; i++) BriefingItem(BriefingKind.followUp, 'Item $i', i, 'p$i'),
    ];
    final (title, body) = briefingNotification(items)!;
    expect(title, 'Your day: 5 things');
    expect(body, 'Item 0 · Item 1 · Item 2 (+2 more)');
  });

  test('AI records have unique refs', () {
    final items = [
      const BriefingItem(BriefingKind.followUp, 'Check in with Rahul', 2, 'p2'),
      const BriefingItem(BriefingKind.drifting, 'Duplicate', 2, 'p2'),
      const BriefingItem(BriefingKind.promiseDue, 'Send notes', 1, 'c7', commitmentId: 7),
    ];
    final records = briefingRecords(items, {1: 'Priya', 2: 'Rahul'});
    expect(records.map((r) => (r.ref, r.kind, r.person)).toList(),
        [('p2', 'person', 'Rahul'), ('c7', 'promise', 'Priya')]);
  });
}
