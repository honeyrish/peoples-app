import 'dart:io';

import 'package:flutter/services.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import 'fuzzy.dart';
import 'reminder_planner.dart';

/// Meetings in your phone's calendar with people you track (Android, opt-in,
/// read-only). Events are read and matched on the phone; nothing is uploaded.

class CalendarEvent {
  final String title;
  final DateTime start;
  final bool allDay;
  final List<(String name, String email)> attendees;
  const CalendarEvent(this.title, this.start, {this.allDay = false, this.attendees = const []});
}

/// Which person (if any) each event is with: an attendee's email or name, or
/// their name in the event title ("Lunch with Rahul"). A first name alone
/// only counts when no one else you track shares it.
List<(CalendarEvent, Person)> matchEvents(List<CalendarEvent> events, List<Person> people) {
  final firstNameCount = <String, int>{};
  for (final p in people) {
    final t = nameTokens(p.name);
    if (t.isNotEmpty) firstNameCount[t.first] = (firstNameCount[t.first] ?? 0) + 1;
  }
  final out = <(CalendarEvent, Person)>[];
  for (final e in events) {
    if (e.allDay) continue;
    final titleWords = nameTokens(e.title).toSet();
    final titleText = ' ${nameTokens(e.title).join(' ')} ';
    for (final p in people) {
      final email = p.email?.trim().toLowerCase();
      final tokens = nameTokens(p.name);
      if (tokens.isEmpty) continue;
      final full = tokens.join(' ');
      final byAttendee = e.attendees.any((a) =>
          (email != null && email.isNotEmpty && a.$2.trim().toLowerCase() == email) ||
          (a.$1.trim().isNotEmpty && nameTokens(a.$1).join(' ') == full));
      final byFullName = tokens.length > 1 && titleText.contains(' $full ');
      final first = tokens.first;
      final byFirstName =
          first.length >= 3 && firstNameCount[first] == 1 && titleWords.contains(first);
      if (byAttendee || byFullName || byFirstName) out.add((e, p));
    }
  }
  return out;
}

/// The notification text: what you last talked about, what you promised and
/// something to remember.
String meetingBrief({
  required Person person,
  Conversation? last,
  List<Commitment> openPromises = const [],
  List<Memory> memories = const [],
}) {
  final parts = <String>[];
  if (last != null) {
    final about = last.title ?? last.summary ?? last.rawNote;
    final clipped = about.length > 110 ? '${about.substring(0, 107)}…' : about;
    parts.add('Last time: $clipped');
  }
  if (openPromises.isNotEmpty) {
    final c = openPromises.first;
    final more = openPromises.length > 1 ? ' (+${openPromises.length - 1} more)' : '';
    parts.add('You promised: ${c.description}$more');
  }
  final important = memories.where((m) => m.isImportant).toList();
  final remember = important.isNotEmpty ? important.first : (memories.isNotEmpty ? memories.first : null);
  if (remember != null) parts.add('Remember: ${remember.content}');
  if (parts.isEmpty) return 'Tap for a quick brief before you meet.';
  return parts.join('\n');
}

class CalendarMeetings {
  static const _channel = MethodChannel('peoples_app/calendar');
  static const _enabledKey = 'calendar_briefs_enabled';

  static bool get supported => Platform.isAndroid;

  static Future<bool> enabled() async =>
      supported && (await const SettingsRepository().get(_enabledKey)) == 'true';

  /// Turns the feature on (asking for calendar access) or off.
  static Future<bool> setEnabled(bool on) async {
    if (on) {
      final granted = await _channel.invokeMethod<bool>('requestPermission') ?? false;
      if (!granted) return false;
    }
    await const SettingsRepository().set(_enabledKey, on.toString());
    return true;
  }

  /// Events in the next [days] days. Empty when off or not permitted.
  static Future<List<CalendarEvent>> events(DateTime now, {int days = 7}) async {
    if (!await enabled()) return const [];
    try {
      if (await _channel.invokeMethod<bool>('hasPermission') != true) return const [];
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('events', {
            'fromMs': now.millisecondsSinceEpoch,
            'toMs': now.add(Duration(days: days)).millisecondsSinceEpoch,
          }) ??
          const [];
      return [
        for (final r in raw)
          CalendarEvent(
            (r['title'] as String?) ?? '',
            DateTime.fromMillisecondsSinceEpoch((r['begin'] as num).toInt()),
            allDay: r['allDay'] == true,
            attendees: [
              for (final a in (r['attendees'] as List? ?? const []))
                (((a as Map)['name'] as String?) ?? '', (a['email'] as String?) ?? ''),
            ],
          ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Upcoming meetings with people you track, with a brief for each.
  static Future<List<PlannedMeeting>> upcoming(
      List<Person> people, List<Commitment> open, DateTime now) async {
    final matches = matchEvents(await events(now), people);
    if (matches.isEmpty) return const [];
    final out = <PlannedMeeting>[];
    for (final (e, p) in matches.take(20)) {
      final convs = await const ConversationRepository().forPerson(p.id!);
      final memories = await const MemoryRepository().forPerson(p.id!);
      out.add(PlannedMeeting(
        personId: p.id!,
        personName: p.name,
        title: e.title,
        start: e.start,
        brief: meetingBrief(
          person: p,
          last: convs.isEmpty ? null : convs.first,
          openPromises: [for (final c in open) if (c.personId == p.id) c],
          memories: memories,
        ),
      ));
    }
    return out;
  }
}
