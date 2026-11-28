import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Bumped after every write so screens can refresh.
final dataChanged = ValueNotifier<int>(0);
void notifyDataChanged() => dataChanged.value++;

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get db async => _db ??= await _open();

  /// migrations[i] upgrades schema version i+1 -> i+2. Never edit a shipped
  /// migration; append a new one instead.
  static const migrations = <List<String>>[
    // v1 -> v2
    [
      'ALTER TABLE commitment ADD COLUMN notes TEXT',
      '''
      CREATE TABLE follow_up_event (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
        occurred_at TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('contacted', 'snoozed', 'rescheduled')),
        note TEXT,
        created_at TEXT NOT NULL
      )''',
      'CREATE INDEX idx_follow_up_event_person ON follow_up_event(person_id, occurred_at)',
    ],
    // v2 -> v3
    [
      // Optional conversation title.
      'ALTER TABLE conversation ADD COLUMN title TEXT',
      // A promise's own reminder time (otherwise: at the due time).
      'ALTER TABLE commitment ADD COLUMN remind_at TEXT',
      // Per-date reminder lead time in days (otherwise: the Settings default).
      'ALTER TABLE important_date ADD COLUMN remind_days_before INTEGER',
    ],
    // v3 -> v4
    [
      // Who knows whom.
      '''
      CREATE TABLE person_link (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
        other_person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
        label TEXT NOT NULL,
        created_at TEXT NOT NULL
      )''',
      'CREATE INDEX idx_person_link_person ON person_link(person_id)',
      'CREATE INDEX idx_person_link_other ON person_link(other_person_id)',
      // Notes waiting for the AI (offline, or not yet reviewed).
      '''
      CREATE TABLE pending_note (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
        title TEXT,
        raw_note TEXT NOT NULL,
        conversation_date TEXT NOT NULL,
        audio_path TEXT,
        status TEXT NOT NULL DEFAULT 'waiting',
        result_json TEXT,
        error TEXT,
        created_at TEXT NOT NULL
      )''',
    ],
  ];

  static int get version => 1 + migrations.length;

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'peoples_app.db');
    return openDatabase(
      path,
      version: version,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        final batch = db.batch();
        for (final sql in [...schema, ...migrations.expand((m) => m)]) {
          batch.execute(sql);
        }
        await batch.commit(noResult: true);
      },
      onUpgrade: (db, from, to) async {
        final batch = db.batch();
        for (var v = from; v < to; v++) {
          for (final sql in migrations[v - 1]) {
            batch.execute(sql);
          }
        }
        await batch.commit(noResult: true);
      },
    );
  }

  /// Version-1 schema. Later changes live in [migrations].
  static const schema = [
    '''
    CREATE TABLE person (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL CHECK (length(trim(name)) > 0),
      phone TEXT,
      email TEXT,
      category TEXT,
      profile_image_path TEXT,
      how_met TEXT,
      notes TEXT,
      contact_frequency_days INTEGER CHECK (contact_frequency_days IS NULL OR contact_frequency_days > 0),
      preferred_days TEXT,
      preferred_time TEXT,
      last_contacted_at TEXT,
      next_follow_up_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_person_name ON person(name COLLATE NOCASE)',
    'CREATE INDEX idx_person_follow_up ON person(next_follow_up_at)',
    '''
    CREATE TABLE conversation (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
      conversation_date TEXT NOT NULL,
      raw_note TEXT NOT NULL,
      summary TEXT,
      source TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_conversation_person ON conversation(person_id, conversation_date)',
    '''
    CREATE TABLE memory (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
      conversation_id INTEGER REFERENCES conversation(id) ON DELETE SET NULL,
      content TEXT NOT NULL,
      memory_category TEXT,
      importance INTEGER NOT NULL DEFAULT 0,
      source TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_memory_person ON memory(person_id)',
    '''
    CREATE TABLE commitment (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
      conversation_id INTEGER REFERENCES conversation(id) ON DELETE SET NULL,
      description TEXT NOT NULL,
      due_date TEXT,
      status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'completed', 'snoozed', 'cancelled')),
      priority TEXT,
      source TEXT,
      completed_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_commitment_status_due ON commitment(status, due_date)',
    'CREATE INDEX idx_commitment_person ON commitment(person_id)',
    '''
    CREATE TABLE important_date (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person_id INTEGER NOT NULL REFERENCES person(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      date TEXT NOT NULL,
      event_type TEXT,
      notes TEXT,
      recurring INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_important_date_person ON important_date(person_id)',
    '''
    CREATE TABLE reminder (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      person_id INTEGER REFERENCES person(id) ON DELETE CASCADE,
      commitment_id INTEGER REFERENCES commitment(id) ON DELETE CASCADE,
      important_date_id INTEGER REFERENCES important_date(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      description TEXT,
      scheduled_at TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'scheduled'
        CHECK (status IN ('scheduled', 'completed', 'snoozed', 'cancelled')),
      reminder_type TEXT NOT NULL
        CHECK (reminder_type IN ('follow_up', 'commitment', 'important_date', 'custom')),
      notification_identifier TEXT UNIQUE,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_reminder_scheduled ON reminder(status, scheduled_at)',
    '''
    CREATE TABLE app_setting (
      key TEXT PRIMARY KEY,
      value TEXT
    )''',
  ];
}
