import '../models/records.dart';

enum TimelineKind {
  conversation,
  memory,
  promiseMade,
  promiseCompleted,
  followUp,
  importantDate,
}

class TimelineEntry {
  final DateTime at;
  final TimelineKind kind;
  final String title;
  final String? detail;

  /// The underlying record, so the UI can open it.
  final Object record;

  const TimelineEntry(this.at, this.kind, this.title, this.record, {this.detail});

  bool isUpcoming(DateTime now) => at.isAfter(now);
}

/// Merges a person's records into one chronological history (newest first).
///
/// - Memories and promises that came from a conversation are folded into that
///   conversation's entry instead of being listed twice.
/// - Important dates are included if they already happened (one-off) or occur
///   within [upcomingDays] (recurring dates contribute their next occurrence).
/// - Cancelled promises are left out.
List<TimelineEntry> buildTimeline({
  required DateTime now,
  List<Conversation> conversations = const [],
  List<Memory> memories = const [],
  List<Commitment> commitments = const [],
  List<FollowUpEvent> followUps = const [],
  List<ImportantDate> importantDates = const [],
  int upcomingDays = 30,
}) {
  final entries = <TimelineEntry>[];

  final memoriesByConv = <int, int>{};
  final promisesByConv = <int, int>{};
  for (final m in memories) {
    if (m.conversationId != null) {
      memoriesByConv.update(m.conversationId!, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  for (final c in commitments) {
    if (c.conversationId != null) {
      promisesByConv.update(c.conversationId!, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final convIds = {for (final c in conversations) c.id};

  for (final c in conversations) {
    final extras = [
      if ((memoriesByConv[c.id] ?? 0) > 0) _plural(memoriesByConv[c.id]!, 'memory', 'memories'),
      if ((promisesByConv[c.id] ?? 0) > 0) _plural(promisesByConv[c.id]!, 'promise', 'promises'),
    ];
    entries.add(TimelineEntry(
      c.conversationDate,
      TimelineKind.conversation,
      c.title ?? c.summary ?? c.rawNote,
      c,
      detail: extras.isEmpty ? null : 'Saved ${extras.join(' and ')}',
    ));
  }

  for (final m in memories) {
    if (m.conversationId != null && convIds.contains(m.conversationId)) continue;
    entries.add(TimelineEntry(m.createdAt, TimelineKind.memory, m.content, m,
        detail: m.category));
  }

  for (final c in commitments) {
    if (c.status == CommitmentStatus.cancelled) continue;
    final fromConversation = c.conversationId != null && convIds.contains(c.conversationId);
    if (!fromConversation) {
      entries.add(TimelineEntry(c.createdAt, TimelineKind.promiseMade, c.description, c));
    }
    if (c.status == CommitmentStatus.completed && c.completedAt != null) {
      entries.add(TimelineEntry(c.completedAt!, TimelineKind.promiseCompleted, c.description, c));
    }
  }

  for (final e in followUps) {
    entries.add(TimelineEntry(e.occurredAt, TimelineKind.followUp, _followUpTitle(e.kind), e,
        detail: e.note));
  }

  final today = DateTime(now.year, now.month, now.day);
  final horizon = today.add(Duration(days: upcomingDays));
  for (final d in importantDates) {
    final DateTime at;
    if (d.recurring) {
      var next = DateTime(today.year, d.date.month, d.date.day);
      if (next.isBefore(today)) next = DateTime(today.year + 1, d.date.month, d.date.day);
      if (next.isAfter(horizon)) continue;
      at = next;
    } else {
      if (d.date.isAfter(horizon)) continue;
      at = d.date;
    }
    entries.add(TimelineEntry(at, TimelineKind.importantDate, d.title, d, detail: d.eventType));
  }

  entries.sort((a, b) => b.at.compareTo(a.at));
  return entries;
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

String _followUpTitle(String kind) => switch (kind) {
      FollowUpEvent.contacted => 'Got in touch',
      FollowUpEvent.snoozed => 'Follow-up snoozed',
      FollowUpEvent.rescheduled => 'Follow-up rescheduled',
      _ => 'Follow-up',
    };
