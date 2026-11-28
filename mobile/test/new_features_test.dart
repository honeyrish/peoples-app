import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/models/records.dart';
import 'package:peoples_app/services/calendar_meetings.dart';
import 'package:peoples_app/services/chat_import.dart';
import 'package:peoples_app/services/fuzzy.dart';
import 'package:peoples_app/services/notification_actions.dart';
import 'package:peoples_app/services/reminder_planner.dart';
import 'package:peoples_app/services/year_review.dart';

Person person(int id, String name, {String? phone, String? email, DateTime? created}) => Person(
      id: id,
      name: name,
      phone: phone,
      email: email,
      createdAt: created ?? DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  final now = DateTime(2026, 11, 26, 12); // Thursday noon

  group('forgiving name search', () {
    final people = [person(1, 'Rahul Sharma'), person(2, 'Priya Verma'), person(3, 'Raghav Iyer')];

    test('finds misspellings, honorifics and partial names', () {
      expect(fuzzyFilterPeople('rahool', people).map((p) => p.id), [1]);
      expect(fuzzyFilterPeople('Rahul bhai', people).map((p) => p.id), [1]);
      expect(fuzzyFilterPeople('priya di', people).map((p) => p.id), [2]);
      expect(fuzzyFilterPeople('sharma', people).map((p) => p.id), [1]);
      expect(fuzzyFilterPeople('ra', people).map((p) => p.id).toSet(), {1, 3});
    });

    test('does not match unrelated names', () {
      expect(fuzzyFilterPeople('amit', people), isEmpty);
      expect(fuzzyFilterPeople('priya sharma', people), isEmpty);
    });

    test('empty query keeps everyone in order', () {
      expect(fuzzyFilterPeople('  ', people).map((p) => p.id), [1, 2, 3]);
    });
  });

  group('duplicate warning', () {
    final people = [person(1, 'Rahul Sharma', phone: '+91 98765 43210'), person(2, 'Priya')];

    test('same phone number, different formatting', () {
      expect(findDuplicates('R. S.', '098765-43210', people).map((p) => p.id), [1]);
    });
    test('same name apart from spelling or a missing surname', () {
      expect(findDuplicates('Rahool Sharma', null, people).map((p) => p.id), [1]);
      expect(findDuplicates('Rahul', null, people).map((p) => p.id), [1]);
      expect(findDuplicates('Priya Verma', null, people).map((p) => p.id), [2]);
    });
    test('strict mode (contact import) skips the missing-surname rule', () {
      expect(findDuplicates('Rahul', null, people, strict: true), isEmpty);
    });
    test('different people are not flagged', () {
      expect(findDuplicates('Rahul Verma', null, people), isEmpty);
      expect(findDuplicates('Amit', null, people), isEmpty);
    });
  });

  group('WhatsApp chat import', () {
    test('parses an Android export with multi-line messages and media lines', () {
      const text = '12/11/2026, 9:41 pm - Messages and calls are end-to-end encrypted.\n'
          '12/11/2026, 9:42 pm - Rahul Sharma: Hey! Interview is on Friday\n'
          'wish me luck\n'
          '12/11/2026, 9:43 pm - Me: All the best!\n'
          '13/11/2026, 8:05 am - Rahul Sharma: <Media omitted>\n'
          '13/11/2026, 8:06 am - Me: Will send you the notes tomorrow';
      final chat = parseWhatsAppChat(text)!;
      expect(chat.messages.length, 3);
      expect(chat.messages.first.text, 'Hey! Interview is on Friday\nwish me luck');
      expect(chat.messages.first.when, DateTime(2026, 11, 12, 21, 42));
      expect(chat.lastDate, DateTime(2026, 11, 13, 8, 6));
      expect(chat.participants.toSet(), {'Rahul Sharma', 'Me'});
      expect(chat.toNote(), contains('13 Nov, Me: Will send you the notes tomorrow'));
    });

    test('parses an iPhone export with month-first dates', () {
      const text = '[11/25/26, 9:41:05 PM] Priya: see you at 6\n'
          '[11/25/26, 9:42:00 PM] Me: ok!';
      final chat = parseWhatsAppChat(text)!;
      expect(chat.messages.first.when, DateTime(2026, 11, 25, 21, 41));
    });

    test('plain text is not a chat', () {
      expect(parseWhatsAppChat('Met Rahul today, he starts a new job Monday.'), isNull);
    });

    test('cuts long chats from the oldest end', () {
      final lines = [
        for (var i = 0; i < 200; i++) '01/11/2026, 10:${(i % 60).toString().padLeft(2, '0')} am - Rahul: message $i',
      ];
      final note = parseWhatsAppChat(lines.join('\n'))!.toNote(maxChars: 300);
      expect(note.length, lessThanOrEqualTo(300));
      expect(note, endsWith('message 199'));
    });

    test('name from the exported file', () {
      expect(chatNameFromFile('WhatsApp Chat with Rahul Sharma.txt'), 'Rahul Sharma');
      expect(chatNameFromFile('notes.txt'), isNull);
    });
  });

  group('new reminders', () {
    ImportantDate date(int id, String type, DateTime when, {bool recurring = false}) => ImportantDate(
          id: id,
          personId: 1,
          title: type == 'interview' ? 'Google interview' : 'Birthday',
          date: when,
          eventType: type,
          recurring: recurring,
          createdAt: now,
          updatedAt: now,
        );
    final people = [person(1, 'Priya Verma')];

    test('"How did it go?" the day after an interview', () {
      final rs = planReminders(
        now: now,
        prefs: const ReminderPrefs(),
        people: people,
        importantDates: [date(1, 'interview', DateTime(2026, 11, 27))],
      );
      final check = rs.singleWhere((r) => r.payload == 'checkin:1');
      expect(check.scheduledAt, DateTime(2026, 11, 28, 9));
      expect(check.body, 'Ask Priya how the interview went.');
      expect(checkInMessage(date(1, 'interview', now), 'Priya'), 'Hey Priya! How did the interview go?');
    });

    test('check-ins can be turned off and skip old events', () {
      final dates = [date(1, 'interview', DateTime(2026, 11, 27)), date(2, 'exam', DateTime(2026, 11, 1))];
      expect(
          planReminders(now: now, prefs: const ReminderPrefs(checkIns: false), people: people, importantDates: dates)
              .where((r) => r.payload.startsWith('checkin')),
          isEmpty);
      expect(
          planReminders(now: now, prefs: const ReminderPrefs(), people: people, importantDates: dates)
              .where((r) => r.payload == 'checkin:2'),
          isEmpty);
    });

    test('birthdays get a week-ahead gift reminder', () {
      final rs = planReminders(
        now: now,
        prefs: const ReminderPrefs(),
        people: people,
        importantDates: [date(3, 'birthday', DateTime(1998, 12, 10), recurring: true)],
      );
      final week = rs.singleWhere((r) => r.payload == 'gift:1');
      expect(week.scheduledAt, DateTime(2026, 12, 3, 9));
      expect(week.title, "Priya Verma's birthday is in a week");
      // The usual day-before and day-of reminders are still there.
      expect(rs.where((r) => r.importantDateId == 3).length, 3);
      expect(
          planReminders(
                  now: now,
                  prefs: const ReminderPrefs(weekAheadGifts: false),
                  people: people,
                  importantDates: [date(3, 'birthday', DateTime(1998, 12, 10), recurring: true)])
              .where((r) => r.payload.startsWith('gift')),
          isEmpty);
    });

    test('meetings get a brief 30 minutes before', () {
      final rs = planReminders(now: now, prefs: const ReminderPrefs(), meetings: [
        PlannedMeeting(
            personId: 1, personName: 'Priya Verma', title: 'Lunch', start: DateTime(2026, 11, 27, 13), brief: 'b'),
        PlannedMeeting(
            personId: 1, personName: 'Priya Verma', title: 'Past', start: DateTime(2026, 11, 20, 13), brief: 'b'),
      ]);
      expect(rs.length, 1);
      expect(rs.single.scheduledAt, DateTime(2026, 11, 27, 12, 30));
      expect(rs.single.title, 'Meeting Priya at 13:00');
      expect(rs.single.payload, 'meet:1');
    });

    test('a snoozed overdue promise reminds again at the snooze time', () {
      final rs = planReminders(now: now, prefs: const ReminderPrefs(), openCommitments: [
        Commitment(
            id: 9,
            personId: 1,
            description: 'Send notes',
            dueDate: DateTime(2026, 11, 25, 18),
            remindAt: DateTime(2026, 11, 26, 13),
            createdAt: now,
            updatedAt: now),
      ]);
      final again = rs.singleWhere((r) => r.scheduledAt == DateTime(2026, 11, 26, 13));
      expect(again.title, 'Still to do · was due Nov 25');
    });
  });

  group('snooze buttons', () {
    test('"Tonight" during the day, "1 hour" in the evening', () {
      expect(laterSnoozeFor(DateTime(2026, 11, 26, 9)).$2, 'Tonight');
      expect(laterSnoozeFor(DateTime(2026, 11, 26, 18)).$2, '1 hour');
    });
    test('snooze targets', () {
      expect(snoozeTarget(QuickActions.tonight, DateTime(2026, 11, 26, 10)), DateTime(2026, 11, 26, 19));
      // Too close to (or past) 7 pm: an hour instead.
      expect(snoozeTarget(QuickActions.tonight, DateTime(2026, 11, 26, 18, 45)), DateTime(2026, 11, 26, 19, 45));
      expect(snoozeTarget(QuickActions.hour, DateTime(2026, 11, 26, 10)), DateTime(2026, 11, 26, 11));
    });
  });

  group('calendar meetings', () {
    final people = [
      person(1, 'Rahul Sharma', email: 'rahul@example.com'),
      person(2, 'Priya Verma'),
      person(3, 'Amit Shah'),
      person(4, 'Amit Kumar'),
    ];
    test('matches by attendee email, full name or unique first name', () {
      final events = [
        CalendarEvent('Sync', DateTime(2026, 11, 27, 10), attendees: [('', 'RAHUL@example.com')]),
        CalendarEvent('Lunch with Priya', DateTime(2026, 11, 27, 13)),
        CalendarEvent('Call Amit', DateTime(2026, 11, 27, 15)), // two Amits: unclear
        CalendarEvent('Review with Amit Shah', DateTime(2026, 11, 27, 16)),
        CalendarEvent('Priya birthday', DateTime(2026, 11, 28), allDay: true),
      ];
      final m = matchEvents(events, people).map((e) => '${e.$1.title}:${e.$2.id}').toList();
      expect(m, ['Sync:1', 'Lunch with Priya:2', 'Review with Amit Shah:3']);
    });
    test('the brief says what you last talked about and promised', () {
      final brief = meetingBrief(
        person: people[1],
        last: Conversation(
            personId: 2,
            conversationDate: now,
            rawNote: 'x',
            title: 'Talked about her trip to Goa',
            createdAt: now,
            updatedAt: now),
        openPromises: [
          Commitment(personId: 2, description: 'Share the photos', createdAt: now, updatedAt: now),
        ],
      );
      expect(brief, 'Last time: Talked about her trip to Goa\nYou promised: Share the photos');
    });
  });

  group('year in review', () {
    test('counts, top people, streaks and reconnections', () {
      final people = [
        person(1, 'Rahul', created: DateTime(2025, 3, 1)),
        person(2, 'Priya', created: DateTime(2026, 2, 1)),
      ];
      Conversation conv(int pid, DateTime d) =>
          Conversation(personId: pid, conversationDate: d, rawNote: 'n', createdAt: d, updatedAt: d);
      final r = buildYearReview(
        year: 2026,
        people: people,
        conversations: [
          conv(1, DateTime(2025, 12, 1)),
          conv(1, DateTime(2026, 3, 2)), // 91 days later: reconnected
          conv(1, DateTime(2026, 3, 9)),
          conv(1, DateTime(2026, 3, 16)),
          conv(2, DateTime(2026, 5, 4)),
        ],
        events: [
          FollowUpEvent(personId: 2, occurredAt: DateTime(2026, 5, 6), kind: FollowUpEvent.contacted, createdAt: now),
          FollowUpEvent(personId: 2, occurredAt: DateTime(2026, 5, 7), kind: FollowUpEvent.snoozed, createdAt: now),
        ],
        commitments: [
          Commitment(personId: 1, description: 'a', status: CommitmentStatus.completed,
              createdAt: DateTime(2026, 4, 1), updatedAt: now),
          Commitment(personId: 1, description: 'b', createdAt: DateTime(2026, 4, 1), updatedAt: now),
        ],
      );
      expect(r.interactions, 5);
      expect(r.peopleInTouch, 2);
      expect(r.newPeople, 1);
      expect(r.topPeople.map((e) => (e.$1.name, e.$2)), [('Rahul', 3), ('Priya', 2)]);
      expect(r.longestStreakWeeks, 3);
      expect(r.reconnected.map((p) => p.name), ['Rahul']);
      expect(r.promisesMade, 2);
      expect(r.promisesKept, 1);
      expect(r.busiestMonth, 2); // March
    });
  });
}
