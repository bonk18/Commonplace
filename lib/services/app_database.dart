import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// One connection, schema owner and migration path for local application data.
/// Tests may supply an isolated path/factory; production uses getDatabasesPath().
class AppDatabase {
  AppDatabase({this.pathOverride, this.factory, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  static final instance = AppDatabase();
  static const schemaVersion = 10;
  static const uuid = Uuid();
  final String? pathOverride;
  final DatabaseFactory? factory;
  final DateTime Function() _clock;
  Future<Database>? _opening;

  Future<Database> get database =>
      _opening ??= _open().catchError((Object error) {
        _opening = null;
        throw error;
      });

  Future<Database> _open() async {
    final file =
        pathOverride ?? path.join(await getDatabasesPath(), 'todo_items.db');
    return (factory ?? databaseFactory).openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createLegacyTodo(db);
          await _upgradeTo4(db);
          await _upgradeTo5(db);
          await _upgradeTo6(db);
          await _upgradeTo7(db);
          await _upgradeTo8(db);
          await _upgradeTo9(db, _clock());
          await _upgradeTo10(db);
          // Existing installations have no tour flag and are never interrupted.
          await db.insert('app_settings', {
            'setting_key': 'onboarding_pending',
            'setting_value': '1',
          });
        },
        onUpgrade: (db, old, _) async {
          if (old < 2) {
            await db.execute(
              'ALTER TABLE todo_items ADD COLUMN is_completed INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (old < 3) {
            await db.execute(
              "ALTER TABLE todo_items ADD COLUMN source_type TEXT NOT NULL DEFAULT 'todo'",
            );
            await db.execute(
              'ALTER TABLE todo_items ADD COLUMN scheduled_date TEXT',
            );
            await db.execute(
              'ALTER TABLE todo_items ADD COLUMN is_permanent INTEGER NOT NULL DEFAULT 0',
            );
            await db.execute(
              'ALTER TABLE todo_items ADD COLUMN expires_on TEXT',
            );
          }
          if (old < 4) await _upgradeTo4(db);
          if (old < 5) await _upgradeTo5(db);
          if (old < 6) await _upgradeTo6(db);
          if (old < 7) await _upgradeTo7(db);
          if (old < 8) await _upgradeTo8(db);
          if (old < 9) await _upgradeTo9(db, _clock());
          if (old < 10) await _upgradeTo10(db);
        },
      ),
    );
  }

  static Future<void> _upgradeTo10(DatabaseExecutor db) async {
    // Normalize still-present one-time entries; past deletions cannot be undone.
    await db.execute(
      '''UPDATE todo_items
      SET expires_on = printf('%04d-01-01', CAST(substr(scheduled_date, 1, 4) AS INTEGER) + 1)
      WHERE source_type = 'calendar' AND is_permanent = 0 AND recurrence_rule = 'none' ''',
    );
    await db.execute(
      '''UPDATE todo_items SET expires_on = NULL
      WHERE source_type = 'calendar' AND (is_permanent = 1 OR recurrence_rule != 'none')''',
    );
  }

  static Future<void> _upgradeTo9(DatabaseExecutor db, DateTime now) async {
    await db.execute('ALTER TABLE todo_items ADD COLUMN completed_at TEXT');
    // The actual completion date is unknown for legacy To-Dos. Treat the
    // upgrade month as their completion month rather than deleting on upgrade.
    await db.update('todo_items', {
      'completed_at': now.toUtc().toIso8601String(),
    }, where: "source_type = 'todo' AND is_completed = 1");
    await db.execute(
      'CREATE INDEX todo_completed_at ON todo_items(source_type, is_completed, completed_at)',
    );
  }

  static Future<void> _upgradeTo8(DatabaseExecutor db) async {
    // v4's tombstone CHECK was closed; rebuild it transactionally to admit Plans.
    await db.execute('''CREATE TABLE deletion_tombstones_v8 (
      entity_type TEXT NOT NULL CHECK(entity_type IN (
        'todo_item','todo_section','habit','habit_entry',
        'plan','plan_track','plan_phase','plan_task','plan_milestone','plan_resource')),
      entity_uuid TEXT NOT NULL, deleted_at TEXT NOT NULL,
      PRIMARY KEY(entity_type, entity_uuid)
    )''');
    await db.execute(
      'INSERT INTO deletion_tombstones_v8 SELECT * FROM deletion_tombstones',
    );
    await db.execute('DROP TABLE deletion_tombstones');
    await db.execute(
      'ALTER TABLE deletion_tombstones_v8 RENAME TO deletion_tombstones',
    );
    await db.execute(
      'CREATE INDEX tombstones_deleted ON deletion_tombstones(deleted_at)',
    );
    await db.execute('''CREATE TABLE plans (
      uuid TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
      start_date TEXT, target_date TEXT, display_order INTEGER NOT NULL DEFAULT 0,
      archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1)),
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute('''CREATE TABLE plan_tracks (
      uuid TEXT PRIMARY KEY NOT NULL, plan_uuid TEXT NOT NULL REFERENCES plans(uuid) ON DELETE CASCADE,
      title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', display_order INTEGER NOT NULL,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute(
      'CREATE INDEX plan_tracks_parent ON plan_tracks(plan_uuid, display_order)',
    );
    await db.execute('''CREATE TABLE plan_phases (
      uuid TEXT PRIMARY KEY NOT NULL, track_uuid TEXT NOT NULL REFERENCES plan_tracks(uuid) ON DELETE CASCADE,
      title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', start_date TEXT, target_date TEXT,
      display_order INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute(
      'CREATE INDEX plan_phases_parent ON plan_phases(track_uuid, display_order)',
    );
    await db.execute('''CREATE TABLE plan_tasks (
      uuid TEXT PRIMARY KEY NOT NULL, phase_uuid TEXT NOT NULL REFERENCES plan_phases(uuid) ON DELETE CASCADE,
      title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', completed INTEGER NOT NULL DEFAULT 0 CHECK(completed IN (0,1)),
      completed_at TEXT, estimated_hours REAL, target_date TEXT, display_order INTEGER NOT NULL,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute(
      'CREATE INDEX plan_tasks_parent ON plan_tasks(phase_uuid, display_order)',
    );
    await db.execute('''CREATE TABLE plan_milestones (
      uuid TEXT PRIMARY KEY NOT NULL, plan_uuid TEXT NOT NULL REFERENCES plans(uuid) ON DELETE CASCADE,
      title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', target_date TEXT,
      completed INTEGER NOT NULL DEFAULT 0 CHECK(completed IN (0,1)), completed_at TEXT,
      display_order INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute(
      'CREATE INDEX plan_milestones_parent ON plan_milestones(plan_uuid, display_order)',
    );
    await db.execute('''CREATE TABLE plan_resources (
      uuid TEXT PRIMARY KEY NOT NULL,
      plan_uuid TEXT REFERENCES plans(uuid) ON DELETE CASCADE,
      track_uuid TEXT REFERENCES plan_tracks(uuid) ON DELETE CASCADE,
      phase_uuid TEXT REFERENCES plan_phases(uuid) ON DELETE CASCADE,
      task_uuid TEXT REFERENCES plan_tasks(uuid) ON DELETE CASCADE,
      title TEXT NOT NULL, type TEXT NOT NULL CHECK(type IN ('website','youtube','github','book','course','text')),
      url TEXT, notes TEXT NOT NULL DEFAULT '', display_order INTEGER NOT NULL,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
      CHECK ((plan_uuid IS NOT NULL) + (track_uuid IS NOT NULL) +
             (phase_uuid IS NOT NULL) + (task_uuid IS NOT NULL) = 1)
    )''');
    for (final field in [
      'plan_uuid',
      'track_uuid',
      'phase_uuid',
      'task_uuid',
    ]) {
      await db.execute(
        'CREATE INDEX plan_resources_$field ON plan_resources($field, display_order)',
      );
    }
  }

  static Future<void> _upgradeTo7(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE calendar_occurrence_overrides (
      series_id INTEGER NOT NULL REFERENCES todo_items(id) ON DELETE CASCADE,
      occurrence_date TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0,1)),
      title TEXT, description TEXT, location TEXT,
      event_start_time TEXT, event_end_time TEXT,
      reminder_offsets TEXT,
      PRIMARY KEY(series_id, occurrence_date)
    )''');
    await db.execute(
      "ALTER TABLE todo_items ADD COLUMN reminder_offsets TEXT NOT NULL DEFAULT '[]'",
    );
  }

  static Future<void> _upgradeTo6(DatabaseExecutor db) async {
    await db.execute(
      'ALTER TABLE todo_items ADD COLUMN recurrence_rule TEXT NOT NULL DEFAULT \'none\' CHECK (recurrence_rule IN (\'none\',\'daily\',\'weekly\',\'monthly\',\'yearly\'))',
    );
    await db.execute('ALTER TABLE todo_items ADD COLUMN recurrence_until TEXT');
    await db.execute('ALTER TABLE todo_items ADD COLUMN location TEXT');
    await db.execute('ALTER TABLE todo_items ADD COLUMN event_start_time TEXT');
    await db.execute('ALTER TABLE todo_items ADD COLUMN event_end_time TEXT');
  }

  static Future<void> _upgradeTo5(DatabaseExecutor db) async {
    await db.execute('''ALTER TABLE todo_items ADD COLUMN reminder_time TEXT
      CHECK (reminder_time IS NULL OR (scheduled_date IS NOT NULL AND
        length(reminder_time) = 5 AND reminder_time GLOB '[0-2][0-9]:[0-5][0-9]' AND
        substr(reminder_time, 1, 2) <= '23'))''');
  }

  static Future<void> _createLegacyTodo(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE todo_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL,
      description TEXT NOT NULL, is_completed INTEGER NOT NULL DEFAULT 0,
      source_type TEXT NOT NULL DEFAULT 'todo', scheduled_date TEXT,
      is_permanent INTEGER NOT NULL DEFAULT 0, expires_on TEXT
    )''');
  }

  static Future<void> _upgradeTo4(DatabaseExecutor db) async {
    // sqflite wraps onCreate/onUpgrade in a transaction. Legacy habit tables were
    // created at runtime, not via onCreate; both states are supported here.
    final fallback = DateTime.now().toUtc().toIso8601String();
    await db.execute('''CREATE TABLE IF NOT EXISTS habits (
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
      frequency TEXT NOT NULL, frequency_value INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL
    )''');
    await db.execute('''CREATE TABLE IF NOT EXISTS habit_entries (
      habit_id INTEGER NOT NULL, entry_date TEXT NOT NULL, status TEXT NOT NULL,
      PRIMARY KEY(habit_id, entry_date),
      FOREIGN KEY(habit_id) REFERENCES habits(id) ON DELETE CASCADE
    )''');
    await db.execute(
      'CREATE TABLE IF NOT EXISTS app_settings (setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL)',
    );
    await db.execute('''CREATE TABLE todo_sections (
      id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL CHECK(length(trim(name)) > 0),
      display_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL
    )''');
    await db.execute('''CREATE TABLE deletion_tombstones (
      entity_type TEXT NOT NULL CHECK(entity_type IN ('todo_item','todo_section','habit','habit_entry')),
      entity_uuid TEXT NOT NULL, deleted_at TEXT NOT NULL,
      PRIMARY KEY(entity_type, entity_uuid)
    )''');

    // NOT NULL with a temporary default supports ALTER TABLE on populated v1-v3
    // databases; every legacy row is backfilled before creating unique indexes.
    for (final table in ['todo_items', 'habits', 'habit_entries']) {
      await db.execute(
        "ALTER TABLE $table ADD COLUMN uuid TEXT NOT NULL DEFAULT ''",
      );
      if (table != 'habits') {
        await db.execute(
          "ALTER TABLE $table ADD COLUMN created_at TEXT NOT NULL DEFAULT ''",
        );
      }
      await db.execute(
        "ALTER TABLE $table ADD COLUMN updated_at TEXT NOT NULL DEFAULT ''",
      );
      final rows = await db.query(
        table,
        columns: table == 'habit_entries'
            ? ['habit_id', 'entry_date']
            : ['id', if (table == 'habits') 'created_at'],
      );
      for (final row in rows) {
        final where = table == 'habit_entries'
            ? 'habit_id = ? AND entry_date = ?'
            : 'id = ?';
        final args = table == 'habit_entries'
            ? [row['habit_id'], row['entry_date']]
            : [row['id']];
        final created = table == 'habits'
            ? DateTime.parse(
                row['created_at'] as String,
              ).toUtc().toIso8601String()
            : fallback;
        await db.update(
          table,
          {'uuid': uuid.v4(), 'created_at': created, 'updated_at': fallback},
          where: where,
          whereArgs: args,
        );
      }
      await db.execute('CREATE UNIQUE INDEX ${table}_uuid_uq ON $table(uuid)');
    }
    await db.execute(
      'ALTER TABLE todo_items ADD COLUMN section_id INTEGER REFERENCES todo_sections(id) ON DELETE SET NULL',
    );
    await db.execute(
      'CREATE INDEX todo_source_complete ON todo_items(source_type, is_completed)',
    );
    await db.execute('CREATE INDEX todo_date ON todo_items(scheduled_date)');
    await db.execute('CREATE INDEX todo_expiry ON todo_items(expires_on)');
    await db.execute('CREATE INDEX todo_section ON todo_items(section_id)');
    await db.execute(
      'CREATE INDEX habit_entries_date ON habit_entries(entry_date)',
    );
    await db.execute(
      'CREATE INDEX tombstones_deleted ON deletion_tombstones(deleted_at)',
    );
    // Legacy rows have been backfilled. New writes must supply stable identity
    // and UTC metadata rather than relying on ALTER TABLE's empty defaults.
    for (final table in ['todo_items', 'habits', 'habit_entries']) {
      for (final operation in ['INSERT', 'UPDATE']) {
        final suffix = operation.toLowerCase();
        await db.execute('''CREATE TRIGGER ${table}_${suffix}_valid
          BEFORE $operation ON $table BEGIN
          SELECT CASE WHEN NEW.uuid = '' OR NEW.created_at = '' OR NEW.updated_at = ''
            THEN RAISE(ABORT, 'Missing identity or timestamp') END;
        END''');
      }
    }
    for (final operation in ['INSERT', 'UPDATE']) {
      await db.execute('''CREATE TRIGGER todo_${operation.toLowerCase()}_valid
        BEFORE $operation ON todo_items BEGIN
        SELECT CASE WHEN NEW.source_type NOT IN ('todo','calendar') OR
          NEW.is_completed NOT IN (0,1) OR NEW.is_permanent NOT IN (0,1) OR
          (NEW.source_type = 'calendar' AND (NEW.scheduled_date IS NULL OR NEW.section_id IS NOT NULL))
          THEN RAISE(ABORT, 'Invalid task') END;
      END''');
      await db.execute('''CREATE TRIGGER habit_${operation.toLowerCase()}_valid
        BEFORE $operation ON habits BEGIN
        SELECT CASE WHEN NEW.frequency NOT IN ('daily','weekly','monthly','custom') OR
          NEW.frequency_value < 1 OR (NEW.frequency = 'custom' AND NEW.frequency_value > 365)
          THEN RAISE(ABORT, 'Invalid frequency') END;
      END''');
      await db.execute('''CREATE TRIGGER entry_${operation.toLowerCase()}_valid
        BEFORE $operation ON habit_entries BEGIN
        SELECT CASE WHEN NEW.status NOT IN ('complete','incomplete','skipped')
          THEN RAISE(ABORT, 'Invalid status') END;
      END''');
    }
    final violations = await db.rawQuery('PRAGMA foreign_key_check');
    if (violations.isNotEmpty) {
      throw StateError(
        'Existing database has invalid foreign keys: $violations',
      );
    }
    final invalidTasks = await db.rawQuery(
      "SELECT id FROM todo_items WHERE source_type NOT IN ('todo','calendar') OR is_completed NOT IN (0,1) OR is_permanent NOT IN (0,1) OR (source_type = 'calendar' AND scheduled_date IS NULL)",
    );
    final invalidHabits = await db.rawQuery(
      "SELECT id FROM habits WHERE frequency NOT IN ('daily','weekly','monthly','custom') OR frequency_value < 1",
    );
    final invalidEntries = await db.rawQuery(
      "SELECT habit_id, entry_date FROM habit_entries WHERE status NOT IN ('complete','incomplete','skipped')",
    );
    if (invalidTasks.isNotEmpty ||
        invalidHabits.isNotEmpty ||
        invalidEntries.isNotEmpty) {
      throw StateError(
        'Legacy data needs manual repair before upgrade: tasks=$invalidTasks habits=$invalidHabits entries=$invalidEntries',
      );
    }
  }

  static String utcNow() => DateTime.now().toUtc().toIso8601String();
  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static Future<void> tombstone(
    DatabaseExecutor db,
    String type,
    String id, [
    String? time,
  ]) async {
    await db.insert('deletion_tombstones', {
      'entity_type': type,
      'entity_uuid': id,
      'deleted_at': time ?? utcNow(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The local first of this month, as a UTC instant for timestamp comparisons.
  String completionCutoff([DateTime? now]) {
    final local = (now ?? _clock()).toLocal();
    return DateTime(local.year, local.month, 1).toUtc().toIso8601String();
  }

  /// Called by normal To-Do/Calendar operations, never by backup export.
  /// Offline cleanup runs on the next app operation after month rollover.
  Future<void> expireCalendarEntries(Database db) async {
    final yearStart = dateKey(DateTime(_clock().year, 1, 1));
    final cutoff = completionCutoff();
    await db.transaction((txn) async {
      final expired = await txn.query(
        'todo_items',
        columns: ['id', 'uuid'],
        where:
            "(source_type = 'calendar' AND is_permanent = 0 AND recurrence_rule = 'none' AND scheduled_date < ?) OR (source_type = 'todo' AND is_completed = 1 AND completed_at IS NOT NULL AND completed_at < ?)",
        whereArgs: [yearStart, cutoff],
      );
      for (final row in expired) {
        await tombstone(txn, 'todo_item', row['uuid'] as String);
        await txn.delete('todo_items', where: 'id = ?', whereArgs: [row['id']]);
      }
    });
  }

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }
}
