import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/assistant_context.dart';

void main() {
  final now = DateTime(2026, 11, 26, 12);
  final rahul = Person(
      id: 1,
      name: 'Rahul Sharma',
      category: 'Friend',
      lastContactedAt: DateTime(2026, 11, 16, 18),
      createdAt: now,
      updatedAt: now);
  final priya = Person(id: 2, name: 'Priya', createdAt: now, updatedAt: now);

  test('builds citable records for every kind', () {
    final records = buildAssistantRecords(
      question: 'What do I know about Rahul?',
      now: now,
      people: [rahul, priya],
      memories: [
        Memory(id: 4, personId: 1, content: 'Learning Kotlin', category: 'activity',
            importance: 1, createdAt: now, updatedAt: now),
      ],
      commitments: [
        Commitment(id: 7, personId: 2, description: 'Send DBMS notes',
            dueDate: DateTime(2026, 11, 20), createdAt: now, updatedAt: now),
      ],
      importantDates: [
        ImportantDate(id: 3, personId: 1, title: 'Birthday', date: DateTime(2000, 3, 14),
            eventType: 'birthday', recurring: true, createdAt: now, updatedAt: now),
      ],
    );
    final byRef = {for (final r in records) r.ref: r};
    expect(byRef.keys, ['p1', 'p2', 'm4', 'c7', 'd3']);
    expect(byRef['p1']!.text, 'Category: Friend. Last contacted 2026-11-16 (10 days ago).');
    expect(byRef['p2']!.text, 'Never contacted.');
    expect(byRef['m4']!.text, 'Learning Kotlin (activity) [important]');
    expect(byRef['m4']!.person, 'Rahul Sharma');
    expect(byRef['c7']!.text, 'Send DBMS notes (pending, due 2026-11-20, OVERDUE)');
    expect(byRef['c7']!.commitmentId, 7);
    expect(byRef['d3']!.toJson(), {
      'ref': 'd3',
      'kind': 'date',
      'person': 'Rahul Sharma',
      'text': 'Birthday (birthday, every year)',
      'date': '2000-03-14',
    });
  });

  test('when over the cap, keeps records about people named in the question', () {
    final memories = [
      for (var i = 0; i < 20; i++)
        Memory(id: i, personId: i.isEven ? 1 : 2, content: 'fact $i',
            createdAt: now, updatedAt: now),
    ];
    final records = buildAssistantRecords(
      question: 'What do I know about Priya?',
      now: now,
      people: [rahul, priya],
      memories: memories,
      maxRecords: 6,
    );
    expect(records, hasLength(6));
    // All of Priya's records outrank Rahul's; original order is preserved.
    expect(records.every((r) => r.personId == 2), isTrue);
    expect(records.first.ref, 'p2');
  });

  test('keyword overlap ranks matching memories first', () {
    final records = buildAssistantRecords(
      question: 'Who is learning Kotlin?',
      now: now,
      people: [rahul, priya],
      memories: [
        Memory(id: 1, personId: 2, content: 'Likes chess', createdAt: now, updatedAt: now),
        Memory(id: 2, personId: 1, content: 'Learning Kotlin', createdAt: now, updatedAt: now),
      ],
      maxRecords: 1,
    );
    expect(records.single.ref, 'm2');
  });

  test('long text is clipped', () {
    final records = buildAssistantRecords(
      question: 'x',
      now: now,
      memories: [
        Memory(id: 1, personId: 9, content: 'a' * 2000, createdAt: now, updatedAt: now),
      ],
    );
    expect(records.single.text.length, 600);
  });
}
