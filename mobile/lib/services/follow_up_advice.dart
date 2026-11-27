import '../models/person.dart';
import '../models/records.dart';
import 'assistant_context.dart';
import 'availability.dart';
import 'follow_up.dart';

/// Builds the request for an AI follow-up suggestion about one person, and
/// turns the suggested day into a concrete time the user is available.
/// Pure Dart so it is unit-tested.

const _maxConversations = 10;
const _maxMemories = 40;
const _maxText = 500;

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

String _clip(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= _maxText ? t : '${t.substring(0, _maxText - 1)}…';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _hm(int minutes) => FollowUpScheduler.formatTime(minutes ~/ 60, minutes % 60);

/// "Sat, Sun 10:00-20:00", or null when there are no restrictions.
String? describeAvailability(Availability a) {
  if (a == Availability.always) return null;
  final days = a.days.isEmpty
      ? 'Every day'
      : (a.days.toList()..sort()).map((d) => _weekdays[d - 1]).join(', ');
  return '$days ${_hm(a.startMinutes)}-${_hm(a.endMinutes == 1440 ? 1439 : a.endMinutes)}';
}

/// Next occurrence of an important date on or after [today] (yearly ones
/// roll over), or null if a one-off date has passed.
DateTime? nextOccurrence(ImportantDate d, DateTime today) {
  final base = DateTime(d.date.year, d.date.month, d.date.day);
  if (!d.recurring) return base.isBefore(today) ? null : base;
  var next = DateTime(today.year, base.month, base.day);
  if (next.isBefore(today)) next = DateTime(today.year + 1, base.month, base.day);
  return next;
}

class FollowUpRequest {
  final Map<String, Object?> payload;
  final List<AssistantRecord> records;
  FollowUpRequest(this.payload, this.records);
}

/// What the AI sees: the person's schedule and the records most useful for a
/// check-in. Completed or cancelled promises and past one-off dates are left
/// out; only the latest conversations and memories are sent.
FollowUpRequest buildFollowUpRequest({
  required Person person,
  required DateTime now,
  Availability availability = Availability.always,
  List<Memory> memories = const [],
  List<Commitment> commitments = const [],
  List<Conversation> conversations = const [],
  List<ImportantDate> importantDates = const [],
}) {
  final today = DateTime(now.year, now.month, now.day);
  final records = <AssistantRecord>[];

  final sortedMemories = [...memories]
    ..sort((a, b) {
      if (a.isImportant != b.isImportant) return a.isImportant ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
  for (final m in sortedMemories.take(_maxMemories)) {
    records.add(AssistantRecord(
      ref: 'm${m.id}',
      kind: 'memory',
      text: _clip([m.content, if (m.isImportant) '[important]'].join(' ')),
      date: _day(m.createdAt),
    ));
  }

  for (final c in commitments) {
    if (!c.isOpen) continue;
    final due = c.dueDate;
    records.add(AssistantRecord(
      ref: 'c${c.id}',
      kind: 'promise',
      text: _clip([
        c.description,
        ' (you promised this; ${c.status}',
        if (due != null) ', due ${_day(due)}',
        if (c.isOverdue(now)) ', OVERDUE',
        ')',
      ].join()),
      date: due == null ? null : _day(due),
      commitmentId: c.id,
    ));
  }

  final recent = [...conversations]..sort((a, b) => b.conversationDate.compareTo(a.conversationDate));
  for (final v in recent.take(_maxConversations)) {
    records.add(AssistantRecord(
      ref: 'v${v.id}',
      kind: 'conversation',
      text: _clip(v.summary ?? v.rawNote),
      date: _day(v.conversationDate),
    ));
  }

  for (final d in importantDates) {
    final next = nextOccurrence(d, today);
    if (next == null) continue;
    records.add(AssistantRecord(
      ref: 'd${d.id}',
      kind: 'date',
      text: _clip([
        d.title,
        if (d.eventType != null) '(${d.eventType}${d.recurring ? ', every year' : ''})',
      ].join(' ')),
      date: _day(next),
    ));
  }

  final payload = <String, Object?>{
    'today': _day(today),
    'person': {
      'name': person.name,
      if (person.category != null) 'category': person.category,
      if (person.contactFrequencyDays != null) 'contact_frequency_days': person.contactFrequencyDays,
      if (person.lastContactedAt != null) 'last_contacted': _day(person.lastContactedAt!),
      if (person.nextFollowUpAt != null) 'next_follow_up': _day(person.nextFollowUpAt!),
      if (describeAvailability(availability) != null)
        'availability': describeAvailability(availability),
    },
    'records': [for (final r in records) r.toJson()],
  };
  return FollowUpRequest(payload, records);
}

/// The suggested [day] (or the next day the user is available) at the
/// person's preferred time (or 10:00) clamped into the availability window,
/// and never earlier than [now].
DateTime scheduleSuggestedDay(DateTime day, Person person, Availability availability, DateTime now) {
  final (h, m) = FollowUpScheduler.parseTime(person.preferredTime) ??
      (FollowUpScheduler.defaultHour, 0);
  final minutes = availability.clampMinutes(h * 60 + m);
  var d = DateTime(day.year, day.month, day.day);
  for (var i = 0; i < 7 && !availability.allowsDay(d.weekday); i++) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  final t = d.add(Duration(minutes: minutes));
  if (!t.isBefore(now)) return t;
  return availability.adjust(now.add(const Duration(minutes: 30)));
}
