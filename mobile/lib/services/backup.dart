import 'dart:convert';

/// Versioned JSON backup of the user's data. Pure Dart (no database or
/// Flutter), so it is unit-tested; the repository does the reading/writing.
///
/// Not included: the reminder table (rebuilt from the data after import) and
/// secrets such as the backend app token.
class BackupFormat {
  static const app = 'peoples_app';
  static const version = 1;

  /// Tables in insertion order (parents before children) and their columns.
  /// Keep in sync with AppDatabase.schema + migrations (a test checks this).
  static const tables = <String, List<String>>{
    'person': [
      'id', 'name', 'phone', 'email', 'category', 'profile_image_path', 'how_met', 'notes',
      'contact_frequency_days', 'preferred_days', 'preferred_time', 'last_contacted_at',
      'next_follow_up_at', 'created_at', 'updated_at',
    ],
    'conversation': [
      'id', 'person_id', 'conversation_date', 'raw_note', 'summary', 'source', 'created_at',
      'updated_at', 'title',
    ],
    'memory': [
      'id', 'person_id', 'conversation_id', 'content', 'memory_category', 'importance', 'source',
      'created_at', 'updated_at',
    ],
    'commitment': [
      'id', 'person_id', 'conversation_id', 'description', 'due_date', 'status', 'priority',
      'source', 'completed_at', 'created_at', 'updated_at', 'notes', 'remind_at',
    ],
    'important_date': [
      'id', 'person_id', 'title', 'date', 'event_type', 'notes', 'recurring', 'created_at',
      'updated_at', 'remind_days_before',
    ],
    'follow_up_event': ['id', 'person_id', 'occurred_at', 'kind', 'note', 'created_at'],
    'person_link': ['id', 'person_id', 'other_person_id', 'label', 'created_at'],
    'app_setting': ['key', 'value'],
  };

  /// Columns that must be present and non-null in every row.
  static const required = <String, List<String>>{
    'person': ['id', 'name', 'created_at', 'updated_at'],
    'conversation': ['id', 'person_id', 'conversation_date', 'raw_note', 'created_at', 'updated_at'],
    'memory': ['id', 'person_id', 'content', 'created_at', 'updated_at'],
    'commitment': ['id', 'person_id', 'description', 'status', 'created_at', 'updated_at'],
    'important_date': ['id', 'person_id', 'title', 'date', 'created_at', 'updated_at'],
    'follow_up_event': ['id', 'person_id', 'occurred_at', 'kind', 'created_at'],
    'person_link': ['id', 'person_id', 'other_person_id', 'label', 'created_at'],
    'app_setting': ['key'],
  };

  /// Settings never written to (or read from) a backup file.
  /// (App lock is device-specific: restoring it onto a phone without a screen
  /// lock would be confusing, so it is never part of a backup.)
  static const secretSettings = {
    'app_token',
    'notification_permission_asked',
    'app_lock_enabled',
    'app_lock_grace_seconds',
  };
}

class BackupException implements Exception {
  final String message;
  BackupException(this.message);
  @override
  String toString() => message;
}

/// Decoded, validated backup contents.
class BackupData {
  final DateTime? exportedAt;
  final Map<String, List<Map<String, Object?>>> tables;
  BackupData(this.exportedAt, this.tables);

  int count(String table) => tables[table]?.length ?? 0;
}

String encodeBackup(Map<String, List<Map<String, Object?>>> tables, DateTime now) {
  final out = <String, Object?>{};
  for (final entry in BackupFormat.tables.entries) {
    final cols = entry.value;
    var rows = tables[entry.key] ?? const [];
    if (entry.key == 'app_setting') {
      rows = [for (final r in rows) if (!BackupFormat.secretSettings.contains(r['key'])) r];
    }
    out[entry.key] = [
      for (final r in rows) {for (final c in cols) if (r.containsKey(c)) c: r[c]},
    ];
  }
  return const JsonEncoder.withIndent(' ').convert({
    'app': BackupFormat.app,
    'format': BackupFormat.version,
    'exported_at': now.toIso8601String(),
    'tables': out,
  });
}

/// Parses and validates a backup. Throws [BackupException] with a message
/// suitable for the user when the file is not a usable People's App backup.
BackupData decodeBackup(String text) {
  Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException {
    throw BackupException('This file is not valid JSON.');
  }
  if (root is! Map<String, Object?> || root['app'] != BackupFormat.app) {
    throw BackupException("This is not a People's App backup file.");
  }
  final format = root['format'];
  if (format is! int || format > BackupFormat.version) {
    throw BackupException('This backup was made by a newer version of the app. Update the app first.');
  }
  final rawTables = root['tables'];
  if (rawTables is! Map<String, Object?>) {
    throw BackupException('The backup has no data section.');
  }

  final tables = <String, List<Map<String, Object?>>>{};
  for (final entry in BackupFormat.tables.entries) {
    final name = entry.key;
    final allowed = entry.value.toSet();
    final raw = rawTables[name] ?? const [];
    if (raw is! List) throw BackupException('"$name" is not a list.');
    final rows = <Map<String, Object?>>[];
    for (var i = 0; i < raw.length; i++) {
      final row = raw[i];
      if (row is! Map<String, Object?>) throw BackupException('$name #${i + 1} is not an object.');
      final unknown = row.keys.where((k) => !allowed.contains(k)).toList();
      if (unknown.isNotEmpty) {
        throw BackupException('$name #${i + 1} has unknown fields: ${unknown.join(', ')}.');
      }
      for (final col in BackupFormat.required[name]!) {
        if (row[col] == null) throw BackupException('$name #${i + 1} is missing "$col".');
      }
      for (final v in row.values) {
        if (v != null && v is! String && v is! num && v is! bool) {
          throw BackupException('$name #${i + 1} contains a nested value.');
        }
      }
      rows.add({for (final e in row.entries) e.key: e.value is bool ? ((e.value as bool) ? 1 : 0) : e.value});
    }
    tables[name] = rows;
  }

  // Every record must belong to a person in the file, and links to
  // conversations must point at conversations in the file.
  final personIds = {for (final p in tables['person']!) p['id']};
  final convIds = {for (final c in tables['conversation']!) c['id']};
  if (personIds.length != tables['person']!.length) {
    throw BackupException('The backup contains duplicate people.');
  }
  for (final name in ['conversation', 'memory', 'commitment', 'important_date', 'follow_up_event']) {
    for (final row in tables[name]!) {
      if (!personIds.contains(row['person_id'])) {
        throw BackupException('A $name refers to a person who is not in the backup.');
      }
      final conv = row['conversation_id'];
      if (conv != null && !convIds.contains(conv)) {
        throw BackupException('A $name refers to a conversation that is not in the backup.');
      }
    }
  }
  for (final row in tables['person_link']!) {
    if (!personIds.contains(row['person_id']) || !personIds.contains(row['other_person_id'])) {
      throw BackupException('A connection refers to a person who is not in the backup.');
    }
  }
  return BackupData(DateTime.tryParse('${root['exported_at']}'), tables);
}
