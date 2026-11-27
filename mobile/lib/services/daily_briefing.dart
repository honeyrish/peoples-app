import '../models/person.dart';
import '../models/records.dart';
import 'assistant_context.dart';
import 'follow_up_advice.dart' show nextOccurrence;
import 'insights_local.dart';

/// The morning briefing: what needs you on a given day. Built on the device
/// (pure Dart, unit-tested); the AI only rewrites it when you ask.

enum BriefingKind { overduePromise, promiseDue, followUp, date, drifting }

class BriefingItem {
  final BriefingKind kind;
  final String text;
  final int personId;
  final int? commitmentId;

  /// Short ref for the AI summary, e.g. "c4".
  final String ref;
  const BriefingItem(this.kind, this.text, this.personId, this.ref, {this.commitmentId});
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

String _when(DateTime date, DateTime day) {
  final diff = _d(date).difference(_d(day)).inDays;
  if (diff == 0) return 'today';
  if (diff == 1) return 'tomorrow';
  return 'in $diff days';
}

/// Items for [day], most urgent first.
List<BriefingItem> buildBriefing({
  required DateTime day,
  List<Person> people = const [],
  List<Commitment> openCommitments = const [],
  List<ImportantDate> importantDates = const [],
  int maxDrifting = 3,
}) {
  final names = {for (final p in people) p.id: p.name};
  final start = _d(day);
  final endOfDay = start.add(const Duration(days: 1));
  final out = <BriefingItem>[];

  for (final c in openCommitments) {
    final due = c.dueDate;
    if (!c.isOpen || due == null) continue;
    final who = names[c.personId] ?? c.personName ?? 'someone';
    if (_d(due).isBefore(start)) {
      out.add(BriefingItem(BriefingKind.overduePromise,
          'Promise to $who: ${c.description} (overdue)', c.personId, 'c${c.id}', commitmentId: c.id));
    } else if (_d(due).difference(start).inDays <= 1) {
      out.add(BriefingItem(BriefingKind.promiseDue,
          'Promise to $who: ${c.description} (due ${_when(due, day)})', c.personId, 'c${c.id}',
          commitmentId: c.id));
    }
  }

  for (final p in people) {
    final next = p.nextFollowUpAt;
    if (next != null && next.isBefore(endOfDay)) {
      out.add(BriefingItem(BriefingKind.followUp, 'Check in with ${p.name}', p.id!, 'p${p.id}'));
    }
  }

  for (final d in importantDates) {
    final occ = nextOccurrence(d, start);
    if (occ == null || occ.difference(start).inDays > 3) continue;
    final who = names[d.personId] ?? 'someone';
    out.add(BriefingItem(BriefingKind.date,
        "$who's ${d.title.toLowerCase()} is ${_when(occ, day)}", d.personId, 'd${d.id}'));
  }

  // Most urgent kinds first; stable within a kind.
  final ordered = <BriefingItem>[
    for (final k in BriefingKind.values) ...out.where((i) => i.kind == k),
  ];
  out
    ..clear()
    ..addAll(ordered);

  // People drifting away who aren't already mentioned.
  final mentioned = {for (final i in out) i.personId};
  final drifting = [
    for (final p in people)
      if (!mentioned.contains(p.id) &&
          relationshipHealth(p, day).level == HealthLevel.attention)
        p,
  ]..sort((a, b) => (a.lastContactedAt ?? DateTime(2000)).compareTo(b.lastContactedAt ?? DateTime(2000)));
  for (final p in drifting.take(maxDrifting)) {
    final last = p.lastContactedAt;
    out.add(BriefingItem(
        BriefingKind.drifting,
        last == null
            ? "You haven't been in touch with ${p.name} yet"
            : "You haven't spoken to ${p.name} in ${_d(day).difference(_d(last)).inDays} days",
        p.id!,
        'p${p.id}'));
  }
  return out;
}

/// Notification title and body for [items]; null when there's nothing to say.
(String, String)? briefingNotification(List<BriefingItem> items) {
  if (items.isEmpty) return null;
  final top = items.take(3).map((i) => i.text).join(' · ');
  final more = items.length > 3 ? ' (+${items.length - 3} more)' : '';
  final title = items.length == 1 ? 'Your day: 1 thing' : 'Your day: ${items.length} things';
  return (title, '$top$more');
}

/// Records for the AI summary; refs are unique per item.
List<AssistantRecord> briefingRecords(List<BriefingItem> items, Map<int?, String> names) {
  final seen = <String>{};
  return [
    for (final i in items)
      if (seen.add(i.ref))
        AssistantRecord(
          ref: i.ref,
          kind: switch (i.kind) {
            BriefingKind.overduePromise || BriefingKind.promiseDue => 'promise',
            BriefingKind.date => 'date',
            _ => 'person',
          },
          person: names[i.personId],
          text: i.text,
        ),
  ];
}
