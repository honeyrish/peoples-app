import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/person.dart';
import '../models/records.dart';
import '../services/availability.dart';
import '../services/backup.dart';
import '../services/follow_up.dart';
import '../services/fuzzy.dart';
import '../services/reminder_planner.dart';
import 'database.dart';

Future<Database> get _db => AppDatabase.instance.db;

class PeopleRepository {
  const PeopleRepository();

  Future<List<Person>> list({
    String query = '',
    String? category,
    bool sortByFollowUp = false,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (category != null) {
      where.add('category = ?');
      args.add(category);
    }
    final rows = await (await _db).query(
      'person',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args,
      orderBy: sortByFollowUp
          ? 'next_follow_up_at IS NULL, next_follow_up_at, name COLLATE NOCASE'
          : 'name COLLATE NOCASE',
    );
    // Forgiving name search ("rahool", "Rahul bhai") happens in Dart.
    return fuzzyFilterPeople(query, rows.map(Person.fromMap).toList());
  }

  /// The built-in categories plus any custom ones in use, for pickers and filters.
  Future<List<String>> categories() async {
    final rows = await (await _db).rawQuery(
        'SELECT DISTINCT category FROM person WHERE category IS NOT NULL ORDER BY category COLLATE NOCASE');
    final custom = [
      for (final r in rows)
        if (!personCategories.contains(r['category'])) r['category'] as String,
    ];
    return [...personCategories, ...custom];
  }

  Future<Person?> get(int id) async {
    final rows = await (await _db).query('person', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Person.fromMap(rows.first);
  }

  Future<int> insert(Person p) async {
    final id = await (await _db).insert('person', p.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> update(Person p) async {
    await (await _db).update('person', p.toMap(), where: 'id = ?', whereArgs: [p.id]);
    notifyDataChanged();
  }

  /// Cascades to conversations, memories, commitments, dates and reminders.
  Future<void> delete(int id) async {
    await (await _db).delete('person', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }

  Future<List<Person>> dueForFollowUp(DateTime until) async {
    final rows = await (await _db).query(
      'person',
      where: 'next_follow_up_at IS NOT NULL AND next_follow_up_at <= ?',
      whereArgs: [until.toIso8601String()],
      orderBy: 'next_follow_up_at',
    );
    return rows.map(Person.fromMap).toList();
  }

  /// Re-applies scheduling preferences (e.g. after availability changes) to
  /// everyone with a contact frequency. Returns how many were updated.
  Future<int> recalculateAllFollowUps() async {
    final db = await _db;
    final people = (await db.query('person', where: 'contact_frequency_days IS NOT NULL'))
        .map(Person.fromMap);
    var n = 0;
    await db.transaction((txn) async {
      for (final p in people) {
        final next = FollowUpScheduler.next(
          lastContact: p.lastContactedAt,
          frequencyDays: p.contactFrequencyDays,
          preferredDays: p.preferredDays,
          preferredTime: p.preferredTime,
          availability: SettingsRepository.prefs.availability,
          now: DateTime.now(),
        );
        if (next != p.nextFollowUpAt) {
          await txn.update('person',
              p.copyWith(nextFollowUpAt: next, clearNextFollowUp: next == null).toMap(),
              where: 'id = ?', whereArgs: [p.id]);
          n++;
        }
      }
    });
    if (n > 0) notifyDataChanged();
    return n;
  }

  Future<List<Person>> recentlyAdded({int limit = 5}) async {
    final rows = await (await _db).query('person', orderBy: 'created_at DESC', limit: limit);
    return rows.map(Person.fromMap).toList();
  }

  /// Records a contact: updates last-contacted, recalculates the next
  /// follow-up and logs it to the follow-up history.
  Future<void> markContacted(Person p, DateTime when, {String? note}) =>
      _updateAndLog(withContact(p, when), FollowUpEvent.contacted, when, note);

  /// Snoozes a follow-up by a day: the day after its due date (or after today,
  /// if it is already due), at the person's preferred time (default 10:00),
  /// moved into the availability window.
  Future<void> snoozeFollowUp(Person p, DateTime now) =>
      rescheduleFollowUp(p, snoozedFollowUp(p, now), snooze: true);

  static DateTime snoozedFollowUp(Person p, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final due = p.nextFollowUpAt;
    final dueDay = due == null ? today : DateTime(due.year, due.month, due.day);
    final base = dueDay.isAfter(today) ? dueDay : today;
    final avail = SettingsRepository.prefs.availability;
    final (h, m) =
        FollowUpScheduler.parseTime(p.preferredTime) ?? (FollowUpScheduler.defaultHour, 0);
    final minutes = avail.clampMinutes(h * 60 + m);
    for (var i = 1; i <= 8; i++) {
      final day = DateTime(base.year, base.month, base.day + i);
      if (avail.allowsDay(day.weekday)) return day.add(Duration(minutes: minutes));
    }
    return DateTime(base.year, base.month, base.day + 1).add(Duration(minutes: minutes));
  }

  /// Pushes the next follow-up to [to] without recording a contact.
  Future<void> rescheduleFollowUp(Person p, DateTime to, {bool snooze = false}) =>
      _updateAndLog(
        p.copyWith(nextFollowUpAt: to),
        snooze ? FollowUpEvent.snoozed : FollowUpEvent.rescheduled,
        DateTime.now(),
        'Moved to ${to.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}',
      );

  Future<void> _updateAndLog(Person updated, String kind, DateTime when, String? note) async {
    await (await _db).transaction((txn) async {
      await txn.update('person', updated.toMap(), where: 'id = ?', whereArgs: [updated.id]);
      await txn.insert(
          'follow_up_event',
          FollowUpEvent(
            personId: updated.id!,
            occurredAt: when,
            kind: kind,
            note: note,
            createdAt: DateTime.now(),
          ).toMap());
    });
    notifyDataChanged();
  }

  /// Returns [p] with last contact set to [when] (if newer) and the next
  /// follow-up recalculated.
  static Person withContact(Person p, DateTime when) {
    final last = (p.lastContactedAt == null || when.isAfter(p.lastContactedAt!))
        ? when
        : p.lastContactedAt!;
    final next = FollowUpScheduler.next(
      lastContact: last,
      frequencyDays: p.contactFrequencyDays,
      preferredDays: p.preferredDays,
      preferredTime: p.preferredTime,
      availability: SettingsRepository.prefs.availability,
      now: DateTime.now(),
    );
    return p.copyWith(
      lastContactedAt: last,
      nextFollowUpAt: next,
      clearNextFollowUp: next == null,
    );
  }
}

class ConversationRepository {
  const ConversationRepository();

  Future<List<Conversation>> forPerson(int personId) async {
    final rows = await (await _db).query('conversation',
        where: 'person_id = ?', whereArgs: [personId], orderBy: 'conversation_date DESC');
    return rows.map(Conversation.fromMap).toList();
  }

  Future<List<Conversation>> all() async => (await (await _db)
          .query('conversation', orderBy: 'conversation_date DESC'))
      .map(Conversation.fromMap)
      .toList();

  Future<Conversation?> get(int id) async {
    final rows = await (await _db).query('conversation', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Conversation.fromMap(rows.first);
  }

  Future<void> updateNote(Conversation c,
      {required String note, String? summary, String? title}) async {
    await (await _db).update(
      'conversation',
      {
        'raw_note': note,
        'summary': summary,
        'title': title,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [c.id],
    );
    notifyDataChanged();
  }

  /// Memories and commitments from it are kept (their link is set to null).
  Future<void> delete(int id) async {
    await (await _db).delete('conversation', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }

  /// Saves a conversation and any user-confirmed records extracted from it in
  /// one transaction, linking each record to the conversation, and updates the
  /// person's last-contacted / next follow-up dates.
  Future<int> saveConfirmed({
    required Person person,
    required Conversation conversation,
    List<Memory> memories = const [],
    List<Commitment> commitments = const [],
    List<ImportantDate> importantDates = const [],
  }) async {
    final db = await _db;
    final id = await db.transaction((txn) async {
      final convId = await txn.insert('conversation', conversation.toMap());
      for (final m in memories) {
        await txn.insert('memory', {...m.toMap(), 'conversation_id': convId});
      }
      for (final c in commitments) {
        await txn.insert('commitment', {...c.toMap(), 'conversation_id': convId});
      }
      for (final d in importantDates) {
        await txn.insert('important_date', d.toMap());
      }
      final updated = PeopleRepository.withContact(person, conversation.conversationDate);
      await txn.update('person', updated.toMap(), where: 'id = ?', whereArgs: [person.id]);
      return convId;
    });
    notifyDataChanged();
    return id;
  }
}

class MemoryRepository {
  const MemoryRepository();

  Future<List<Memory>> forPerson(int personId) async {
    final rows = await (await _db).query('memory',
        where: 'person_id = ?',
        whereArgs: [personId],
        orderBy: 'importance DESC, created_at DESC');
    return rows.map(Memory.fromMap).toList();
  }

  /// Matches memory content, category or person name. Empty query = all.
  Future<List<Memory>> search(String query,
      {bool importantOnly = false, int limit = 200}) async {
    final q = '%${query.trim()}%';
    final rows = await (await _db).rawQuery('''
      SELECT m.*, p.name AS person_name FROM memory m
      JOIN person p ON p.id = m.person_id
      WHERE (m.content LIKE ? OR p.name LIKE ? OR IFNULL(m.memory_category, '') LIKE ?)
        ${importantOnly ? 'AND m.importance > 0' : ''}
      ORDER BY m.importance DESC, m.created_at DESC
      LIMIT ?''', [q, q, q, limit]);
    return rows.map(Memory.fromMap).toList();
  }

  Future<void> update(Memory m) async {
    await (await _db).update(
      'memory',
      {...m.toMap(), 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [m.id],
    );
    notifyDataChanged();
  }

  Future<int> insert(Memory m) async {
    final id = await (await _db).insert('memory', m.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> setImportant(Memory m, bool important) async {
    await (await _db).update(
        'memory',
        {'importance': important ? 1 : 0, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [m.id]);
    notifyDataChanged();
  }

  Future<void> delete(int id) async {
    await (await _db).delete('memory', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }
}

class CommitmentRepository {
  const CommitmentRepository();

  static const _select = '''
    SELECT c.*, p.name AS person_name FROM commitment c
    JOIN person p ON p.id = c.person_id''';
  static const _dueOrder = 'c.due_date IS NULL, c.due_date, c.created_at';

  Future<List<Commitment>> forPerson(int personId) async {
    final rows = await (await _db).rawQuery(
        '$_select WHERE c.person_id = ? ORDER BY c.status != \'pending\', $_dueOrder',
        [personId]);
    return rows.map(Commitment.fromMap).toList();
  }

  Future<List<Commitment>> byStatus(List<String> statuses) async {
    final marks = List.filled(statuses.length, '?').join(',');
    final rows = await (await _db)
        .rawQuery('$_select WHERE c.status IN ($marks) ORDER BY $_dueOrder', statuses);
    return rows.map(Commitment.fromMap).toList();
  }

  Future<List<Commitment>> open() =>
      byStatus([CommitmentStatus.pending, CommitmentStatus.snoozed]);

  Future<Commitment?> get(int id) async {
    final rows = await (await _db).rawQuery('$_select WHERE c.id = ?', [id]);
    return rows.isEmpty ? null : Commitment.fromMap(rows.first);
  }

  Future<int> insert(Commitment c) async {
    final id = await (await _db).insert('commitment', c.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> update(Commitment c) async {
    await (await _db).update(
      'commitment',
      {...c.toMap(), 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [c.id],
    );
    notifyDataChanged();
  }

  Future<void> setStatus(Commitment c, String status) async {
    assert(CommitmentStatus.all.contains(status));
    final now = DateTime.now();
    await (await _db).update(
      'commitment',
      {
        'status': status,
        'completed_at': status == CommitmentStatus.completed ? now.toIso8601String() : null,
        'updated_at': now.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [c.id],
    );
    notifyDataChanged();
  }

  /// Sets when to remind about [c] again, without moving its due date.
  Future<void> setRemindAt(Commitment c, DateTime at) async {
    await (await _db).update(
      'commitment',
      {'remind_at': at.toIso8601String(), 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [c.id],
    );
    notifyDataChanged();
  }

  Future<void> reschedule(Commitment c, DateTime due, {bool snooze = false}) async {
    await (await _db).update(
      'commitment',
      {
        'due_date': due.toIso8601String(),
        'status': snooze ? CommitmentStatus.snoozed : CommitmentStatus.pending,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [c.id],
    );
    notifyDataChanged();
  }

  Future<void> delete(int id) async {
    await (await _db).delete('commitment', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }
}

class ImportantDateRepository {
  const ImportantDateRepository();

  Future<List<ImportantDate>> forPerson(int personId) async {
    final rows = await (await _db).query('important_date',
        where: 'person_id = ?', whereArgs: [personId], orderBy: 'date');
    return rows.map(ImportantDate.fromMap).toList();
  }

  Future<List<ImportantDate>> all() async =>
      (await (await _db).query('important_date')).map(ImportantDate.fromMap).toList();

  Future<int> insert(ImportantDate d) async {
    final id = await (await _db).insert('important_date', d.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> update(ImportantDate d) async {
    await (await _db).update(
      'important_date',
      {...d.toMap(), 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [d.id],
    );
    notifyDataChanged();
  }

  Future<void> delete(int id) async {
    await (await _db).delete('important_date', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }

  /// Dates whose next occurrence falls within [days] from [now], soonest first.
  Future<List<(ImportantDate, DateTime, String)>> upcoming(DateTime now, {int days = 30}) async {
    final rows = await (await _db).rawQuery('''
      SELECT d.*, p.name AS person_name FROM important_date d
      JOIN person p ON p.id = d.person_id''');
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(Duration(days: days));
    final result = <(ImportantDate, DateTime, String)>[];
    for (final r in rows) {
      final d = ImportantDate.fromMap(r);
      final next = nextOccurrence(d, today);
      if (next != null && !next.isAfter(end)) {
        result.add((d, next, r['person_name'] as String));
      }
    }
    result.sort((a, b) => a.$2.compareTo(b.$2));
    return result;
  }

  static DateTime? nextOccurrence(ImportantDate d, DateTime today) {
    final base = DateTime(d.date.year, d.date.month, d.date.day);
    if (!d.recurring) return base.isBefore(today) ? null : base;
    var next = DateTime(today.year, base.month, base.day);
    if (next.isBefore(today)) next = DateTime(today.year + 1, base.month, base.day);
    return next;
  }
}

class FollowUpEventRepository {
  const FollowUpEventRepository();

  Future<List<FollowUpEvent>> forPerson(int personId) async {
    final rows = await (await _db).query('follow_up_event',
        where: 'person_id = ?', whereArgs: [personId], orderBy: 'occurred_at DESC');
    return rows.map(FollowUpEvent.fromMap).toList();
  }

  Future<List<FollowUpEvent>> all() async {
    final rows = await (await _db).query('follow_up_event', orderBy: 'occurred_at DESC');
    return rows.map(FollowUpEvent.fromMap).toList();
  }
}

/// Rows of the `reminder` table; each row id is also the OS notification id.
class ReminderRepository {
  const ReminderRepository();

  Future<List<ExistingReminder>> scheduled() async {
    final rows = await (await _db).query('reminder',
        columns: ['id', 'notification_identifier', 'scheduled_at'],
        where: "status = 'scheduled'");
    return [
      for (final r in rows)
        ExistingReminder(r['id'] as int, r['notification_identifier'] as String,
            DateTime.parse(r['scheduled_at'] as String)),
    ];
  }

  /// Upcoming reminders for display, soonest first.
  Future<List<Map<String, Object?>>> upcoming(DateTime now, {int limit = 5}) async =>
      (await _db).query('reminder',
          where: "status = 'scheduled' AND scheduled_at > ?",
          whereArgs: [now.toIso8601String()],
          orderBy: 'scheduled_at',
          limit: limit);

  Future<int> insert(PlannedReminder r) async {
    final now = DateTime.now().toIso8601String();
    return (await _db).insert(
      'reminder',
      {
        'person_id': r.personId,
        'commitment_id': r.commitmentId,
        'important_date_id': r.importantDateId,
        'title': r.title,
        'description': r.body,
        'scheduled_at': r.scheduledAt.toIso8601String(),
        'status': 'scheduled',
        'reminder_type': r.type,
        'notification_identifier': r.key,
        'created_at': now,
        'updated_at': now,
      },
      // A key that was cancelled earlier and is wanted again: replace the row.
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setStatus(List<int> ids, String status) async {
    if (ids.isEmpty) return;
    final marks = List.filled(ids.length, '?').join(',');
    await (await _db).rawUpdate(
        'UPDATE reminder SET status = ?, updated_at = ? WHERE id IN ($marks)',
        [status, DateTime.now().toIso8601String(), ...ids]);
  }

  /// Delivered or cancelled reminders older than [age] are no longer useful.
  Future<void> prune(DateTime now, {Duration age = const Duration(days: 30)}) async {
    await (await _db).delete('reminder',
        where: "status != 'scheduled' AND scheduled_at < ?",
        whereArgs: [now.subtract(age).toIso8601String()]);
  }
}

/// Who knows whom.
class PersonLinkRepository {
  const PersonLinkRepository();

  Future<List<PersonLink>> all() async =>
      (await (await _db).query('person_link', orderBy: 'created_at')).map(PersonLink.fromMap).toList();

  /// Links on either side of [personId].
  Future<List<PersonLink>> forPerson(int personId) async => (await (await _db).query('person_link',
          where: 'person_id = ? OR other_person_id = ?',
          whereArgs: [personId, personId],
          orderBy: 'created_at'))
      .map(PersonLink.fromMap)
      .toList();

  Future<int> insert(PersonLink l) async {
    final id = await (await _db).insert('person_link', l.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> delete(int id) async {
    await (await _db).delete('person_link', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }
}

/// Notes waiting for the AI (see services/offline_queue.dart).
class PendingNoteRepository {
  const PendingNoteRepository();

  Future<List<PendingNote>> all() async =>
      (await (await _db).query('pending_note', orderBy: 'created_at')).map(PendingNote.fromMap).toList();

  Future<int> insert(PendingNote n) async {
    final id = await (await _db).insert('pending_note', n.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> update(int id, Map<String, Object?> values) async {
    await (await _db).update('pending_note', values, where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }

  Future<void> delete(int id) async {
    await (await _db).delete('pending_note', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
  }
}

class SettingsRepository {
  const SettingsRepository();

  static const backendUrl = 'backend_url';
  static const appToken = 'app_token';
  /// Build-time defaults, e.g. `flutter build apk --dart-define=BACKEND_URL=https://...`.
  /// Settings can override both.
  static const defaultBackendUrl =
      String.fromEnvironment('BACKEND_URL', defaultValue: 'http://10.0.2.2:5000');
  static const defaultAppToken = String.fromEnvironment('APP_TOKEN');

  /// The token the app sends: the one saved in Settings, else the build default.
  Future<String> effectiveAppToken() async {
    final saved = (await get(appToken))?.trim() ?? '';
    return saved.isNotEmpty ? saved : defaultAppToken;
  }
  static const _notificationsEnabled = 'notifications_enabled';
  static const _reminderMinutes = 'reminder_minutes';
  static const _dateLeadDays = 'date_lead_days';
  static const _availability = 'availability';
  static const _exactTiming = 'exact_timing';
  static const _weekAheadGifts = 'week_ahead_gifts';
  static const _checkIns = 'check_ins';

  /// Cached copy of the reminder preferences; loaded at startup by [loadPrefs].
  static ReminderPrefs prefs = const ReminderPrefs();

  static const _briefingEnabled = 'briefing_enabled';
  static const _briefingMinutes = 'briefing_minutes';

  /// (enabled, minutes after midnight). Default: on, at 08:00.
  Future<(bool, int)> briefingSettings() async => (
        (await get(_briefingEnabled)) != 'false',
        int.tryParse(await get(_briefingMinutes) ?? '') ?? 8 * 60,
      );

  Future<void> setBriefing({bool? enabled, int? minutes}) async {
    if (enabled != null) await set(_briefingEnabled, enabled.toString());
    if (minutes != null) await set(_briefingMinutes, minutes.toString());
  }

  static const _askHistory = 'ask_history';

  /// Recent Ask AI questions, newest first (stored on the device only).
  Future<List<String>> askHistory() async {
    final raw = await get(_askHistory);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [for (final q in jsonDecode(raw) as List) q as String];
    } catch (_) {
      return const [];
    }
  }

  Future<void> addAskHistory(String question) async {
    final list = [question, ...(await askHistory()).where((q) => q != question)];
    await set(_askHistory, jsonEncode(list.take(10).toList()));
  }

  Future<void> clearAskHistory() => set(_askHistory, '');

  /// Contact frequency pre-filled for new people (null: no regular follow-up).
  static int? defaultFrequencyDays;
  static const _defaultFrequency = 'default_frequency_days';

  Future<void> setDefaultFrequency(int? days) async {
    defaultFrequencyDays = days;
    await set(_defaultFrequency, days?.toString() ?? '');
  }

  Future<ReminderPrefs> loadPrefs() async {
    defaultFrequencyDays = int.tryParse(await get(_defaultFrequency) ?? '');
    prefs = ReminderPrefs(
      enabled: (await get(_notificationsEnabled)) != 'false',
      reminderMinutes: int.tryParse(await get(_reminderMinutes) ?? '') ?? 9 * 60,
      dateLeadDays: int.tryParse(await get(_dateLeadDays) ?? '') ?? 1,
      availability: Availability.decode(await get(_availability)),
      exactTiming: (await get(_exactTiming)) == 'true',
      weekAheadGifts: (await get(_weekAheadGifts)) != 'false',
      checkIns: (await get(_checkIns)) != 'false',
    );
    return prefs;
  }

  Future<void> savePrefs(ReminderPrefs p) async {
    await set(_notificationsEnabled, p.enabled.toString());
    await set(_reminderMinutes, p.reminderMinutes.toString());
    await set(_dateLeadDays, p.dateLeadDays.toString());
    await set(_availability, p.availability.encode());
    await set(_exactTiming, p.exactTiming.toString());
    await set(_weekAheadGifts, p.weekAheadGifts.toString());
    await set(_checkIns, p.checkIns.toString());
    prefs = p;
  }

  Future<String?> get(String key) async {
    final rows = await (await _db).query('app_setting', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String? value) async {
    await (await _db).insert('app_setting', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// Export/import of all user data (see services/backup.dart for the format).
class BackupRepository {
  const BackupRepository();

  Future<String> exportJson(DateTime now) async {
    final db = await _db;
    final tables = <String, List<Map<String, Object?>>>{};
    for (final name in BackupFormat.tables.keys) {
      tables[name] = await db.query(name);
    }
    return encodeBackup(tables, now);
  }

  /// Replaces ALL current data with [backup], atomically: on any error the
  /// existing data is left untouched. Reminders are rebuilt afterwards.
  Future<void> replaceAll(BackupData backup) async {
    final db = await _db;
    await db.transaction((txn) async {
      // Children first, then parents (foreign keys are enforced).
      await txn.delete('reminder');
      for (final name in BackupFormat.tables.keys.toList().reversed) {
        if (name == 'app_setting') {
          // Keep secrets/device-only settings that are never in a backup.
          final keep = BackupFormat.secretSettings.map((_) => '?').join(',');
          await txn.delete('app_setting',
              where: 'key NOT IN ($keep)', whereArgs: BackupFormat.secretSettings.toList());
        } else {
          await txn.delete(name);
        }
      }
      for (final name in BackupFormat.tables.keys) {
        for (final row in backup.tables[name]!) {
          if (name == 'app_setting' && BackupFormat.secretSettings.contains(row['key'])) continue;
          await txn.insert(name, row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
      }
    });
    await const SettingsRepository().loadPrefs();
    notifyDataChanged();
  }

  /// Deletes every person and everything about them (settings are kept).
  Future<void> deleteAllData() async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('reminder');
      for (final name in BackupFormat.tables.keys.toList().reversed) {
        if (name != 'app_setting') await txn.delete(name);
      }
    });
    notifyDataChanged();
  }
}
