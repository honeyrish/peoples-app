import '../models/person.dart';
import '../models/records.dart';

/// One record sent to the assistant, with a short [ref] the AI cites.
/// [personId] and [commitmentId] stay on the device so cited facts can link
/// back to the right screen.
class AssistantRecord {
  final String ref;
  final String kind;
  final String? person;
  final String text;
  final String? date;
  final int? personId;
  final int? commitmentId;

  const AssistantRecord({
    required this.ref,
    required this.kind,
    required this.text,
    this.person,
    this.date,
    this.personId,
    this.commitmentId,
  });

  Map<String, Object?> toJson() => {
        'ref': ref,
        'kind': kind,
        if (person != null) 'person': person,
        'text': text,
        if (date != null) 'date': date,
      };
}

const maxAssistantRecords = 300;
const _maxText = 600;
const _stopWords = {
  'the', 'and', 'who', 'what', 'when', 'where', 'which', 'did', 'does', 'have', 'has',
  'had', 'about', 'know', 'with', 'for', 'are', 'was', 'were', 'been', 'any', 'all',
  'that', 'this', 'there', 'their', 'them', 'they', 'how', 'show', 'tell', 'give', 'list',
  'recently', 'next', 'week', 'month', 'today', 'tomorrow', 'from', 'into', 'than',
};

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

String _clip(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= _maxText ? t : '${t.substring(0, _maxText - 1)}…';
}

/// Turns the user's data into compact, citable records for one question.
///
/// Everything is included when it fits in [maxRecords]; otherwise records are
/// ranked by relevance to the question (people mentioned by name first, then
/// keyword overlap, then open promises and upcoming dates) and the top ones kept.
List<AssistantRecord> buildAssistantRecords({
  required String question,
  required DateTime now,
  List<Person> people = const [],
  List<Memory> memories = const [],
  List<Commitment> commitments = const [],
  List<Conversation> conversations = const [],
  List<ImportantDate> importantDates = const [],
  List<PersonLink> links = const [],
  int maxRecords = maxAssistantRecords,
}) {
  final names = {for (final p in people) p.id: p.name};
  // "Who knows whom", told on both people's records.
  final knows = <int?, List<String>>{};
  for (final l in links) {
    final a = names[l.personId], b = names[l.otherPersonId];
    if (a == null || b == null) continue;
    final text = l.label.toLowerCase() == 'introduced by'
        ? '$a was introduced by $b'
        : "$b is $a's ${l.label.toLowerCase()}";
    (knows[l.personId] ??= []).add(text);
    (knows[l.otherPersonId] ??= []).add(text);
  }
  final today = DateTime(now.year, now.month, now.day);
  final all = <AssistantRecord>[];

  for (final p in people) {
    final parts = <String>[
      if (p.category != null) 'Category: ${p.category}.',
      p.lastContactedAt == null
          ? 'Never contacted.'
          : 'Last contacted ${_day(p.lastContactedAt!)} '
              '(${today.difference(DateTime(p.lastContactedAt!.year, p.lastContactedAt!.month, p.lastContactedAt!.day)).inDays} days ago).',
      if (p.nextFollowUpAt != null) 'Next follow-up ${_day(p.nextFollowUpAt!)}.',
      if (p.contactFrequencyDays != null) 'Wants contact every ${p.contactFrequencyDays} days.',
      if (p.howMet != null) 'Met: ${p.howMet}.',
      if (p.notes != null) 'Notes: ${p.notes}',
      if (knows[p.id] != null) 'Connections: ${knows[p.id]!.join('; ')}.',
    ];
    all.add(AssistantRecord(
      ref: 'p${p.id}',
      kind: 'person',
      person: p.name,
      text: _clip(parts.join(' ')),
      date: p.lastContactedAt == null ? null : _day(p.lastContactedAt!),
      personId: p.id,
    ));
  }

  for (final m in memories) {
    all.add(AssistantRecord(
      ref: 'm${m.id}',
      kind: 'memory',
      person: names[m.personId],
      text: _clip([
        m.content,
        if (m.category != null) '(${m.category})',
        if (m.isImportant) '[important]',
      ].join(' ')),
      date: _day(m.createdAt),
      personId: m.personId,
    ));
  }

  for (final c in commitments) {
    final due = c.dueDate;
    all.add(AssistantRecord(
      ref: 'c${c.id}',
      kind: 'promise',
      person: c.personName ?? names[c.personId],
      text: _clip([
        c.description,
        ' (${c.status}',
        if (due != null) ', due ${_day(due)}',
        if (c.isOverdue(now)) ', OVERDUE',
        if (c.completedAt != null) ', done ${_day(c.completedAt!)}',
        ')',
        if (c.notes != null) ' Notes: ${c.notes}',
      ].join()),
      date: due == null ? null : _day(due),
      personId: c.personId,
      commitmentId: c.id,
    ));
  }

  for (final v in conversations) {
    all.add(AssistantRecord(
      ref: 'v${v.id}',
      kind: 'conversation',
      person: names[v.personId],
      text: _clip(v.summary == null ? v.rawNote : '${v.summary} — ${v.rawNote}'),
      date: _day(v.conversationDate),
      personId: v.personId,
    ));
  }

  for (final d in importantDates) {
    all.add(AssistantRecord(
      ref: 'd${d.id}',
      kind: 'date',
      person: names[d.personId],
      text: _clip([
        d.title,
        if (d.eventType != null) '(${d.eventType}${d.recurring ? ', every year' : ''})',
        if (d.notes != null) d.notes!,
      ].join(' ')),
      date: _day(d.date),
      personId: d.personId,
    ));
  }

  if (all.length <= maxRecords) return all;

  final q = question.toLowerCase();
  final tokens = RegExp(r'[a-z0-9]+')
      .allMatches(q)
      .map((m) => m.group(0)!)
      .where((t) => t.length >= 3 && !_stopWords.contains(t))
      .toSet();
  final mentioned = <int>{
    for (final p in people)
      if (p.id != null &&
          (q.contains(p.name.toLowerCase()) ||
              q.contains(p.name.toLowerCase().split(' ').first)))
        p.id!,
  };

  double score(AssistantRecord r) {
    var s = 0.0;
    if (r.personId != null && mentioned.contains(r.personId)) s += 10;
    final hay = '${r.text} ${r.person ?? ''}'.toLowerCase();
    for (final t in tokens) {
      if (hay.contains(t)) s += 2;
    }
    if (r.kind == 'person') s += 1; // people are cheap and broadly useful
    if (r.kind == 'promise' && r.text.contains(' (pending')) s += 1;
    if (r.kind == 'date' && r.date != null && r.date!.compareTo(_day(today)) >= 0) s += 1;
    return s;
  }

  final indexed = [for (var i = 0; i < all.length; i++) (i, score(all[i]))];
  indexed.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1));
  final keep = indexed.take(maxRecords).map((e) => e.$1).toList()..sort();
  return [for (final i in keep) all[i]];
}
