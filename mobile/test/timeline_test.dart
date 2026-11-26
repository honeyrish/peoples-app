import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/timeline.dart';

void main() {
  final now = DateTime(2026, 11, 26, 12);
  DateTime day(int m, int d) => DateTime(2026, m, d, 10);

  final conv = Conversation(
      id: 1,
      personId: 1,
      conversationDate: day(11, 20),
      rawNote: 'Met Rahul',
      summary: 'Coffee with Rahul',
      createdAt: day(11, 20),
      updatedAt: day(11, 20));

  test('folds conversation-linked records into the conversation entry', () {
    final entries = buildTimeline(
      now: now,
      conversations: [conv],
      memories: [
        Memory(id: 1, personId: 1, conversationId: 1, content: 'Learning Kotlin',
            createdAt: day(11, 20), updatedAt: day(11, 20)),
        Memory(id: 2, personId: 1, content: 'Likes chess',
            createdAt: day(11, 10), updatedAt: day(11, 10)),
      ],
      commitments: [
        Commitment(id: 1, personId: 1, conversationId: 1, description: 'Send resources',
            status: CommitmentStatus.completed, completedAt: day(11, 22),
            createdAt: day(11, 20), updatedAt: day(11, 22)),
        Commitment(id: 2, personId: 1, description: 'Cancelled thing',
            status: CommitmentStatus.cancelled, createdAt: day(11, 1), updatedAt: day(11, 1)),
      ],
    );

    expect(entries.map((e) => e.kind), [
      TimelineKind.promiseCompleted, // Nov 22
      TimelineKind.conversation, // Nov 20
      TimelineKind.memory, // Nov 10 (unlinked memory only)
    ]);
    expect(entries[1].detail, 'Saved 1 memory and 1 promise');
  });

  test('includes follow-up events and upcoming important dates only within horizon', () {
    final entries = buildTimeline(
      now: now,
      followUps: [
        FollowUpEvent(personId: 1, occurredAt: day(11, 25), kind: FollowUpEvent.contacted,
            createdAt: day(11, 25)),
      ],
      importantDates: [
        ImportantDate(personId: 1, title: 'Birthday', date: DateTime(1999, 12, 5),
            recurring: true, createdAt: now, updatedAt: now),
        ImportantDate(personId: 1, title: 'Far exam', date: DateTime(2027, 6, 1),
            createdAt: now, updatedAt: now),
        ImportantDate(personId: 1, title: 'Past interview', date: DateTime(2026, 10, 1),
            createdAt: now, updatedAt: now),
      ],
    );

    expect(entries.map((e) => e.title), ['Birthday', 'Got in touch', 'Past interview']);
    expect(entries.first.at, DateTime(2026, 12, 5));
    expect(entries.first.isUpcoming(now), isTrue);
  });
}
