import 'person.dart' show parseDate;

/// Where a record came from.
class RecordSource {
  static const manual = 'manual';
  static const ai = 'ai';
}

class Conversation {
  final int? id;
  final int personId;
  final DateTime conversationDate;
  final String rawNote;
  final String? title;
  final String? summary;
  final String source;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Conversation({
    this.id,
    required this.personId,
    required this.conversationDate,
    required this.rawNote,
    this.title,
    this.summary,
    this.source = RecordSource.manual,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'conversation_date': conversationDate.toIso8601String(),
        'raw_note': rawNote,
        'title': title,
        'summary': summary,
        'source': source,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Conversation.fromMap(Map<String, Object?> m) => Conversation(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        conversationDate: DateTime.parse(m['conversation_date'] as String),
        rawNote: m['raw_note'] as String,
        title: m['title'] as String?,
        summary: m['summary'] as String?,
        source: (m['source'] as String?) ?? RecordSource.manual,
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
      );
}

class Memory {
  final int? id;
  final int personId;
  final int? conversationId;
  final String content;
  final String? category;
  final int importance; // 0 = normal, 1 = important
  final String source;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Populated by joined queries (e.g. search); not stored.
  final String? personName;

  const Memory({
    this.id,
    required this.personId,
    this.conversationId,
    required this.content,
    this.category,
    this.importance = 0,
    this.source = RecordSource.manual,
    required this.createdAt,
    required this.updatedAt,
    this.personName,
  });

  bool get isImportant => importance > 0;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'conversation_id': conversationId,
        'content': content,
        'memory_category': category,
        'importance': importance,
        'source': source,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Memory.fromMap(Map<String, Object?> m) => Memory(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        conversationId: m['conversation_id'] as int?,
        content: m['content'] as String,
        category: m['memory_category'] as String?,
        importance: (m['importance'] as int?) ?? 0,
        source: (m['source'] as String?) ?? RecordSource.manual,
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
        personName: m['person_name'] as String?,
      );
}

class CommitmentStatus {
  static const pending = 'pending';
  static const completed = 'completed';
  static const snoozed = 'snoozed';
  static const cancelled = 'cancelled';
  static const all = [pending, completed, snoozed, cancelled];
}

class Commitment {
  final int? id;
  final int personId;
  final int? conversationId;
  final String description;
  final DateTime? dueDate;
  final String status;
  final String? priority;
  final String? notes;

  /// When to remind; null means at the due time (or the default reminder
  /// time for date-only promises).
  final DateTime? remindAt;
  final String source;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Populated by joined queries; not stored.
  final String? personName;

  Commitment({
    this.id,
    required this.personId,
    this.conversationId,
    required this.description,
    this.dueDate,
    this.status = CommitmentStatus.pending,
    this.priority,
    this.notes,
    this.remindAt,
    this.source = RecordSource.manual,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.personName,
  }) : assert(CommitmentStatus.all.contains(status));

  bool get isOpen =>
      status == CommitmentStatus.pending || status == CommitmentStatus.snoozed;

  /// True when the due date has no time of day (stored as midnight).
  bool get isDateOnly =>
      dueDate != null && dueDate!.hour == 0 && dueDate!.minute == 0 && dueDate!.second == 0;

  /// The moment the promise becomes late: the due time, or for date-only
  /// promises the end of the due day.
  DateTime? get deadline {
    final d = dueDate;
    if (d == null) return null;
    return isDateOnly ? DateTime(d.year, d.month, d.day + 1) : d;
  }

  bool isOverdue(DateTime now) => isOpen && deadline != null && !now.isBefore(deadline!);

  /// New due date when snoozing by one day: one day after the due date, or
  /// after now if that is later. Date-only promises stay date-only.
  DateTime snoozedDueDate(DateTime now) {
    final d = dueDate;
    if (d == null || isDateOnly) {
      final today = DateTime(now.year, now.month, now.day);
      final base = (d != null && d.isAfter(today)) ? d : today;
      return DateTime(base.year, base.month, base.day + 1);
    }
    final base = d.isAfter(now) ? d : now;
    return base.add(const Duration(days: 1));
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'conversation_id': conversationId,
        'description': description,
        'due_date': dueDate?.toIso8601String(),
        'status': status,
        'priority': priority,
        'notes': notes,
        'remind_at': remindAt?.toIso8601String(),
        'source': source,
        'completed_at': completedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Commitment.fromMap(Map<String, Object?> m) => Commitment(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        conversationId: m['conversation_id'] as int?,
        description: m['description'] as String,
        dueDate: parseDate(m['due_date']),
        status: m['status'] as String,
        priority: m['priority'] as String?,
        notes: m['notes'] as String?,
        remindAt: parseDate(m['remind_at']),
        source: (m['source'] as String?) ?? RecordSource.manual,
        completedAt: parseDate(m['completed_at']),
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
        personName: m['person_name'] as String?,
      );
}

const commitmentPriorities = ['low', 'medium', 'high'];

/// A logged follow-up action (e.g. "marked contacted"), shown on the timeline.
class FollowUpEvent {
  static const contacted = 'contacted';
  static const snoozed = 'snoozed';
  static const rescheduled = 'rescheduled';

  final int? id;
  final int personId;
  final DateTime occurredAt;
  final String kind;
  final String? note;
  final DateTime createdAt;

  const FollowUpEvent({
    this.id,
    required this.personId,
    required this.occurredAt,
    required this.kind,
    this.note,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'occurred_at': occurredAt.toIso8601String(),
        'kind': kind,
        'note': note,
        'created_at': createdAt.toIso8601String(),
      };

  factory FollowUpEvent.fromMap(Map<String, Object?> m) => FollowUpEvent(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        occurredAt: DateTime.parse(m['occurred_at'] as String),
        kind: m['kind'] as String,
        note: m['note'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}

const importantDateTypes = [
  'birthday',
  'anniversary',
  'interview',
  'exam',
  'competition',
  'meeting',
  'deadline',
  'milestone',
  'travel',
  'health',
  'moving',
  'other',
];

/// Event types worth a "how did it go?" check-in the day after.
const checkInEventTypes = {'interview', 'exam', 'competition', 'travel', 'health', 'moving'};

class ImportantDate {
  final int? id;
  final int personId;
  final String title;
  final DateTime date;
  final String? eventType;
  final String? notes;
  final bool recurring;

  /// Days before the date to send a heads-up; null uses the Settings default.
  final int? remindDaysBefore;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ImportantDate({
    this.id,
    required this.personId,
    required this.title,
    required this.date,
    this.eventType,
    this.notes,
    this.recurring = false,
    this.remindDaysBefore,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'title': title,
        'date': date.toIso8601String(),
        'event_type': eventType,
        'notes': notes,
        'recurring': recurring ? 1 : 0,
        'remind_days_before': remindDaysBefore,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory ImportantDate.fromMap(Map<String, Object?> m) => ImportantDate(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        title: m['title'] as String,
        date: DateTime.parse(m['date'] as String),
        eventType: m['event_type'] as String?,
        notes: m['notes'] as String?,
        recurring: (m['recurring'] as int? ?? 0) == 1,
        remindDaysBefore: m['remind_days_before'] as int?,
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
      );
}

/// "Who knows whom": [otherPersonId] is [personId]'s [label] (e.g. Priya is
/// Rahul's sister). Shown on both people's profiles.
class PersonLink {
  final int? id;
  final int personId;
  final int otherPersonId;
  final String label;
  final DateTime createdAt;

  const PersonLink({
    this.id,
    required this.personId,
    required this.otherPersonId,
    required this.label,
    required this.createdAt,
  });

  /// The person on the other side of this link, seen from [selfId].
  int otherOf(int selfId) => selfId == personId ? otherPersonId : personId;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'other_person_id': otherPersonId,
        'label': label,
        'created_at': createdAt.toIso8601String(),
      };

  factory PersonLink.fromMap(Map<String, Object?> m) => PersonLink(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        otherPersonId: m['other_person_id'] as int,
        label: m['label'] as String,
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}

const linkLabels = [
  'Friend', 'Sister', 'Brother', 'Partner', 'Parent', 'Child', 'Cousin',
  'Colleague', 'Manager', 'Classmate', 'Roommate', 'Introduced by',
];

/// A note saved while offline (or before the AI could process it). The
/// device-only queue: never part of a backup.
class PendingNote {
  static const waiting = 'waiting';
  static const ready = 'ready';
  static const failed = 'failed';

  final int? id;
  final int personId;
  final String? title;
  final String rawNote;
  final DateTime conversationDate;

  /// A voice recording still to transcribe (deleted once transcribed).
  final String? audioPath;
  final String status;

  /// The backend's extraction response, once processed.
  final String? resultJson;
  final String? error;
  final DateTime createdAt;

  const PendingNote({
    this.id,
    required this.personId,
    this.title,
    required this.rawNote,
    required this.conversationDate,
    this.audioPath,
    this.status = waiting,
    this.resultJson,
    this.error,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'person_id': personId,
        'title': title,
        'raw_note': rawNote,
        'conversation_date': conversationDate.toIso8601String(),
        'audio_path': audioPath,
        'status': status,
        'result_json': resultJson,
        'error': error,
        'created_at': createdAt.toIso8601String(),
      };

  factory PendingNote.fromMap(Map<String, Object?> m) => PendingNote(
        id: m['id'] as int?,
        personId: m['person_id'] as int,
        title: m['title'] as String?,
        rawNote: m['raw_note'] as String,
        conversationDate: DateTime.parse(m['conversation_date'] as String),
        audioPath: m['audio_path'] as String?,
        status: m['status'] as String,
        resultJson: m['result_json'] as String?,
        error: m['error'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}
