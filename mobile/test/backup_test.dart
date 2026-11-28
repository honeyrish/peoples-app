import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/data/database.dart';
import 'package:peoples_app/services/backup.dart';

Map<String, List<Map<String, Object?>>> sample() => {
      'person': [
        {'id': 1, 'name': 'Rahul Sharma', 'phone': '+91 98765', 'contact_frequency_days': 7,
         'preferred_days': '[6]', 'created_at': '2026-11-26T10:00:00.000',
         'updated_at': '2026-11-26T10:00:00.000'},
      ],
      'conversation': [
        {'id': 4, 'person_id': 1, 'conversation_date': '2026-11-26T18:00:00.000',
         'raw_note': 'Coffee; talked about "Kotlin" & interviews', 'summary': null,
         'source': 'ai', 'created_at': '2026-11-26T18:00:00.000',
         'updated_at': '2026-11-26T18:00:00.000'},
      ],
      'memory': [
        {'id': 9, 'person_id': 1, 'conversation_id': 4, 'content': 'Learning Kotlin',
         'importance': 1, 'created_at': 'x', 'updated_at': 'x'},
      ],
      'commitment': [
        {'id': 2, 'person_id': 1, 'description': 'Send notes', 'status': 'pending',
         'notes': 'by email', 'created_at': 'x', 'updated_at': 'x'},
      ],
      'important_date': [
        {'id': 3, 'person_id': 1, 'title': 'Interview', 'date': '2026-12-04T00:00:00.000',
         'recurring': 0, 'created_at': 'x', 'updated_at': 'x'},
      ],
      'follow_up_event': [
        {'id': 5, 'person_id': 1, 'occurred_at': 'x', 'kind': 'contacted', 'created_at': 'x'},
      ],
      'app_setting': [
        {'key': 'reminder_minutes', 'value': '510'},
        {'key': 'app_token', 'value': 'SECRET'},
        {'key': 'notification_permission_asked', 'value': 'true'},
      ],
    };

void main() {
  final now = DateTime(2026, 11, 27, 9);

  test('round-trips all tables without secrets', () {
    final text = encodeBackup(sample(), now);
    expect(text, isNot(contains('SECRET')));
    final back = decodeBackup(text);
    expect(back.exportedAt, now);
    expect(back.tables['person']!.single['name'], 'Rahul Sharma');
    expect(back.tables['conversation']!.single['raw_note'],
        'Coffee; talked about "Kotlin" & interviews');
    expect(back.tables['commitment']!.single['notes'], 'by email');
    expect(back.tables['app_setting']!.map((r) => r['key']), ['reminder_minutes']);
    expect(back.count('memory'), 1);
  });

  test('backup columns match the database schema (incl. migrations)', () {
    final ddl = [...AppDatabase.schema, ...AppDatabase.migrations.expand((m) => m)];
    final columns = <String, Set<String>>{};
    for (final sql in ddl) {
      final create = RegExp(r'CREATE TABLE (\w+) \((.*)\)', dotAll: true).firstMatch(sql);
      if (create != null) {
        columns[create.group(1)!] = {
          for (final line in create.group(2)!.split('\n'))
            if (RegExp(r'^\s*(\w+)\s+[A-Z]').firstMatch(line) case final m?) m.group(1)!,
        };
      }
      final alter = RegExp(r'ALTER TABLE (\w+) ADD COLUMN (\w+)').firstMatch(sql);
      if (alter != null) columns[alter.group(1)!]!.add(alter.group(2)!);
    }
    for (final entry in BackupFormat.tables.entries) {
      expect(entry.value.toSet(), columns[entry.key], reason: entry.key);
    }
    // Every user-data table is backed up; only reminders are rebuilt.
    expect(columns.keys.toSet().difference(BackupFormat.tables.keys.toSet()), {'reminder', 'pending_note'});
  });

  group('rejects unusable files with a clear message', () {
    String withTables(void Function(Map<String, List<Map<String, Object?>>>) edit) {
      final t = sample();
      edit(t);
      return encodeBackup(t, now);
    }

    void rejects(String text, String messagePart) => expect(
        () => decodeBackup(text),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains(messagePart))));

    test('not JSON / not ours / too new', () {
      rejects('hello', 'not valid JSON');
      rejects('{"app": "other"}', "not a People's App backup");
      rejects(jsonEncode({'app': 'peoples_app', 'format': 99, 'tables': {}}), 'newer version');
      rejects(jsonEncode({'app': 'peoples_app', 'format': 1}), 'no data section');
    });

    test('unknown fields, missing required fields, nested values', () {
      final base = jsonDecode(encodeBackup(sample(), now)) as Map<String, dynamic>;
      Map<String, dynamic> clone() => jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
      final unknown = clone()..['tables']['person'][0]['hacked'] = 1;
      rejects(jsonEncode(unknown), 'unknown fields: hacked');
      final missing = clone()..['tables']['memory'][0].remove('content');
      rejects(jsonEncode(missing), 'missing "content"');
      final nested = clone()..['tables']['person'][0]['notes'] = {'a': 1};
      rejects(jsonEncode(nested), 'nested value');
    });

    test('records must point at people and conversations in the file', () {
      rejects(withTables((t) => t['memory']![0] = {...t['memory']![0], 'person_id': 77}),
          'person who is not in the backup');
      rejects(withTables((t) => t['commitment']![0] = {...t['commitment']![0], 'conversation_id': 9}),
          'conversation that is not in the backup');
      rejects(withTables((t) => t['person']!.add({...t['person']![0]})), 'duplicate people');
    });
  });

  test('an empty backup is valid', () {
    final back = decodeBackup(encodeBackup({}, now));
    expect(back.count('person'), 0);
  });
}
