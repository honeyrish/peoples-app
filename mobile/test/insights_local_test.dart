import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/insights_local.dart';

void main() {
  final now = DateTime(2026, 11, 28, 10); // Saturday
  Person person({int? freq, DateTime? last, DateTime? created}) => Person(
      id: 1,
      name: 'Priya',
      contactFrequencyDays: freq,
      lastContactedAt: last,
      createdAt: created ?? DateTime(2026, 1, 1),
      updatedAt: now);

  test('health levels follow days since contact vs frequency', () {
    expect(relationshipHealth(person(freq: 14, last: DateTime(2026, 11, 25)), now).level,
        HealthLevel.good);
    expect(relationshipHealth(person(freq: 14, last: DateTime(2026, 11, 10)), now).level,
        HealthLevel.fading); // 18 days of 14
    expect(relationshipHealth(person(freq: 14, last: DateTime(2026, 10, 1)), now).level,
        HealthLevel.attention);
    // No frequency set: judged against a month.
    expect(relationshipHealth(person(last: DateTime(2026, 11, 10)), now).level, HealthLevel.good);
  });

  test('new people get a grace period; long-ignored ones need attention', () {
    expect(relationshipHealth(person(freq: 14, created: DateTime(2026, 11, 25)), now).level,
        HealthLevel.unknown);
    final h = relationshipHealth(person(freq: 14, created: DateTime(2026, 9, 1)), now);
    expect((h.level, h.score, h.label), (HealthLevel.attention, 0, 'Never contacted'));
  });

  test('an overdue promise caps health at fading', () {
    final h = relationshipHealth(person(freq: 14, last: DateTime(2026, 11, 27)), now,
        hasOverduePromise: true);
    expect((h.level, h.label), (HealthLevel.fading, 'Promise overdue'));
  });

  test('scores fall as contact lapses', () {
    int score(DateTime last) => relationshipHealth(person(freq: 10, last: last), now).score!;
    expect(score(DateTime(2026, 11, 27)), 100);
    expect(score(DateTime(2026, 11, 18)), greaterThan(score(DateTime(2026, 11, 8))));
    expect(score(DateTime(2026, 1, 1)), 0);
  });

  test('week streak counts consecutive weeks back from now', () {
    final days = [
      DateTime(2026, 11, 26), // this week
      DateTime(2026, 11, 17), // last week
      DateTime(2026, 11, 10), // two weeks ago
      DateTime(2026, 10, 20), // after a gap
    ];
    expect(weekStreak(days, now), 3);
    // An empty current week does not break the streak.
    expect(weekStreak(days.skip(1), now), 2);
    expect(weekStreak(const [], now), 0);
  });

  test('monthly recap counts promises, contacts and reconnections', () {
    Commitment c(int id, String status, DateTime? due, DateTime? done) => Commitment(
        id: id,
        personId: 1,
        description: 'p$id',
        status: status,
        dueDate: due,
        completedAt: done,
        createdAt: now,
        updatedAt: now);
    Conversation v(int pid, DateTime d) =>
        Conversation(personId: pid, conversationDate: d, rawNote: 'n', createdAt: d, updatedAt: d);
    final r = monthlyRecap(
      now: now,
      commitments: [
        c(1, CommitmentStatus.completed, DateTime(2026, 11, 10), DateTime(2026, 11, 9)), // on time
        c(2, CommitmentStatus.completed, DateTime(2026, 11, 5), DateTime(2026, 11, 8)), // late
        c(3, CommitmentStatus.pending, DateTime(2026, 11, 30), null),
        c(4, CommitmentStatus.completed, null, DateTime(2026, 10, 1)), // last month
      ],
      conversations: [
        v(1, DateTime(2026, 9, 1)),
        v(1, DateTime(2026, 11, 20)),
        v(2, DateTime(2026, 11, 21)),
      ],
      events: [
        FollowUpEvent(
            personId: 3,
            occurredAt: DateTime(2026, 11, 2),
            kind: FollowUpEvent.contacted,
            createdAt: now),
        FollowUpEvent(
            personId: 3,
            occurredAt: DateTime(2026, 11, 3),
            kind: FollowUpEvent.snoozed,
            createdAt: now),
      ],
    );
    expect(r.promisesKept, 2);
    expect(r.promisesDue, 2); // the Nov 30 one is still upcoming
    expect(r.promisesKeptOnTime, 1);
    expect(r.peopleContacted, 3);
    expect(r.conversations, 2);
    expect(r.reconnected, 1); // person 1: Sep 1 -> Nov 20
  });

  test('relationship story: daily scores, weekly counts and gaps', () {
    final story = relationshipStory(
      interactions: [
        DateTime(2026, 11, 1, 18),
        DateTime(2026, 11, 1, 20), // same day counts once
        DateTime(2026, 11, 11),
        DateTime(2026, 11, 26),
      ],
      now: now,
      frequencyDays: 10,
      days: 30,
      weeks: 4,
    );
    // Before the first interaction there's no score.
    expect(story.scores.first, (DateTime(2026, 10, 30), null));
    // On a contact day the score is full; it decays as days pass.
    expect(story.scores.firstWhere((s) => s.$1 == DateTime(2026, 11, 11)).$2, 100);
    expect(story.scores.firstWhere((s) => s.$1 == DateTime(2026, 11, 25)).$2, 55); // 14 of 10 days
    expect(story.scores.last, (DateTime(2026, 11, 28), 100)); // 2 days after contact
    expect(story.weekly, [0, 1, 0, 1]); // Nov 11 and Nov 26; Nov 1 is 5 weeks back
    expect(story.interactions, 3);
    expect(story.averageGapDays, 12.5);
    expect(story.longestGapDays, 15);
    expect(story.firstInteraction, DateTime(2026, 11, 1));
  });

  test('healthScore curve', () {
    expect(healthScore(0, 10), 100);
    expect(healthScore(5, 10), 100);
    expect(healthScore(10, 10), 75);
    expect(healthScore(25, 10), 0);
  });
}
