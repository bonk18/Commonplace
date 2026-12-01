import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/models/habit.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/habit_database.dart';
import 'package:notification_app/services/reminder_service.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:notification_app/services/todo_sections.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late AppDatabase manager;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-db-test-');
    manager = AppDatabase(
      pathOverride: '${dir.path}/app.db',
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await manager.close();
    await dir.delete(recursive: true);
  });

  test('optional Android snapshot migrates only an isolated copy', () async {
    final snapshot = Platform.environment['NOTI_TEST_DEVICE_DB'];
    if (snapshot == null) return;
    final bytes = await File(snapshot).readAsBytes();
    final original = await databaseFactoryFfi.openDatabase(
      snapshot,
      options: OpenDatabaseOptions(readOnly: true),
    );
    final available = (await original.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    )).map((row) => row['name']).toSet();
    final tables = [
      'todo_items',
      'todo_sections',
      'habits',
      'habit_entries',
      'plans',
      'plan_tasks',
    ].where(available.contains).toList();
    final counts = {
      for (final table in tables)
        table: Sqflite.firstIntValue(
          await original.rawQuery('SELECT COUNT(*) FROM $table'),
        ),
    };
    await original.close();
    await File('${dir.path}/app.db').writeAsBytes(bytes);
    final db = await manager.database;
    for (final table in tables) {
      expect(
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')),
        counts[table],
      );
    }
    expect(
      (await db.query(
        'todo_items',
        where: "source_type = 'todo' AND is_completed = 1",
      )).every((row) => row['completed_at'] != null),
      isTrue,
    );
    expect((await db.rawQuery('PRAGMA user_version')).first.values.first, 10);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(
      (await db.query(
        'todo_items',
      )).every((row) => (row['uuid'] as String).isNotEmpty),
      isTrue,
    );
    expect(
      (await db.query(
        'habits',
      )).every((row) => (row['uuid'] as String).isNotEmpty),
      isTrue,
    );
    expect(await File(snapshot).readAsBytes(), bytes);
  });

  test(
    'fresh schema, no mock habits, foreign keys and repeated connection',
    () async {
      final db = await manager.database;
      expect(identical(db, await manager.database), isTrue);
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first, 10);
      expect((await db.rawQuery('PRAGMA foreign_keys')).first.values.first, 1);
      expect(await HabitDatabase(manager: manager).getHabits(), isEmpty);
      expect(await db.query('todo_items'), isEmpty);
      expect(
        () async => await db.insert('habit_entries', {
          'uuid': AppDatabase.uuid.v4(),
          'habit_id': 9999,
          'entry_date': '2026-11-29',
          'status': 'complete',
          'created_at': AppDatabase.utcNow(),
          'updated_at': AppDatabase.utcNow(),
        }),
        throwsA(isA<Exception>()),
      );
    },
  );

  test(
    'upgrades v3 in place, retaining todo, calendar, habits, entries and settings',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await db.execute(
              '''CREATE TABLE todo_items(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,description TEXT NOT NULL,is_completed INTEGER NOT NULL DEFAULT 0,source_type TEXT NOT NULL DEFAULT 'todo',scheduled_date TEXT,is_permanent INTEGER NOT NULL DEFAULT 0,expires_on TEXT)''',
            );
            await db.execute(
              'CREATE TABLE habits(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,frequency TEXT NOT NULL,frequency_value INTEGER NOT NULL DEFAULT 1,created_at TEXT NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE habit_entries(habit_id INTEGER NOT NULL,entry_date TEXT NOT NULL,status TEXT NOT NULL,PRIMARY KEY(habit_id,entry_date),FOREIGN KEY(habit_id) REFERENCES habits(id) ON DELETE CASCADE)',
            );
            await db.execute(
              'CREATE TABLE app_settings(setting_key TEXT PRIMARY KEY,setting_value TEXT NOT NULL)',
            );
            await db.insert('todo_items', {
              'id': 3,
              'title': 'Keep me',
              'description': 'Test',
              'is_completed': 1,
              'source_type': 'todo',
            });
            await db.insert('todo_items', {
              'id': 5,
              'title': 'Calendar',
              'description': 'Test',
              'source_type': 'calendar',
              'scheduled_date': '2026-11-29',
              'is_permanent': 1,
            });
            await db.insert('habits', {
              'id': 8,
              'name': 'Custom',
              'frequency': 'custom',
              'frequency_value': 2,
              'created_at': '2026-11-28',
            });
            await db.insert('habit_entries', {
              'habit_id': 8,
              'entry_date': '2026-11-29',
              'status': 'skipped',
            });
            await db.insert('app_settings', {
              'setting_key': 'user_name',
              'setting_value': 'Rex',
            });
          },
        ),
      );
      await old.close();
      final db = await manager.database;
      final todos = await db.query('todo_items', orderBy: 'id');
      expect(todos.map((r) => r['id']), [3, 5]);
      expect(todos.first['is_completed'], 1);
      expect(todos.first['section_id'], isNull);
      expect(todos.first['reminder_time'], isNull);
      expect(todos.first['uuid'], isNot(todos.last['uuid']));
      expect((todos.first['created_at'] as String).endsWith('Z'), isTrue);
      final migratedHabit = (await db.query('habits')).single;
      expect(
        AppDatabase.dateKey(
          DateTime.parse(migratedHabit['created_at'] as String).toLocal(),
        ),
        '2026-11-28',
      );
      expect((await db.query('habit_entries')).single['status'], 'skipped');
      expect(await HabitDatabase(manager: manager).getUserName(), 'Rex');
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.query('todo_sections'), isEmpty);
    },
  );

  test('v4 upgrade adds reminder and event fields without changing data', () async {
    final old = await databaseFactoryFfi.openDatabase(
      '${dir.path}/app.db',
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute(
            "CREATE TABLE todo_items(id INTEGER PRIMARY KEY, title TEXT NOT NULL, scheduled_date TEXT, source_type TEXT NOT NULL DEFAULT 'todo', is_completed INTEGER NOT NULL DEFAULT 0, is_permanent INTEGER NOT NULL DEFAULT 0, expires_on TEXT)",
          );
          await db.execute(
            'CREATE TABLE deletion_tombstones(entity_type TEXT NOT NULL, entity_uuid TEXT NOT NULL, deleted_at TEXT NOT NULL, PRIMARY KEY(entity_type, entity_uuid))',
          );
          await db.insert('todo_items', {
            'id': 7,
            'title': 'Keep',
            'scheduled_date': '2027-01-02',
          });
        },
      ),
    );
    await old.close();
    final db = await manager.database;
    expect((await db.rawQuery('PRAGMA user_version')).first.values.first, 10);
    expect((await db.query('todo_items')).single['id'], 7);
    expect((await db.query('todo_items')).single['reminder_time'], isNull);
    expect((await db.query('todo_items')).single['recurrence_rule'], 'none');
    await db.update('todo_items', {'reminder_time': '09:30'});
    expect((await db.query('todo_items')).single['reminder_time'], '09:30');
    await expectLater(
      db.update('todo_items', {'reminder_time': '25:00'}),
      throwsA(isA<Exception>()),
    );
  });

  test(
    'calendar recurrence expands yearly, weekly, and obeys its end date',
    () async {
      final todos = TodoDatabase(manager: manager);
      final birthday = await todos.insertTask(
        TodoItem(
          title: 'Birthday',
          description: 'Family',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2020, 5, 12),
          isPermanent: true,
          recurrenceRule: 'yearly',
          eventStartTime: '09:00',
          location: 'Home',
        ),
      );
      final weekly = await todos.insertTask(
        TodoItem(
          title: 'Weekly',
          description: 'Call',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 11, 29),
          recurrenceRule: 'weekly',
          recurrenceUntil: DateTime(2026, 12, 20),
        ),
      );
      expect(
        (await todos.getTasksForDate(
          DateTime(2027, 5, 12),
        )).map((t) => t.title),
        ['Birthday'],
      );
      expect(
        (await todos.getTasksForDate(
          DateTime(2026, 12, 6),
        )).map((t) => t.title),
        contains('Weekly'),
      );
      expect(
        (await todos.getTasksForDate(
          DateTime(2026, 12, 27),
        )).map((t) => t.title),
        isNot(contains('Weekly')),
      );
      expect(
        (await todos.getTasksForDate(DateTime(2027, 5, 12))).single.location,
        'Home',
      );
      await todos.deleteTask(birthday);
      await todos.deleteTask(weekly);
    },
  );

  test('one-time alarms require a future date and offset', () {
    final now = DateTime(2026, 11, 30, 0, 1);
    expect(
      ReminderService.hasFutureAlarm(DateTime(2026, 11, 29), '00:08', [
        0,
        5,
      ], now: now),
      isFalse,
    );
    expect(
      ReminderService.hasFutureAlarm(DateTime(2026, 11, 30), '00:08', [
        0,
        5,
      ], now: now),
      isTrue,
    );
    expect(
      ReminderService.hasFutureAlarm(DateTime(2026, 11, 30), '00:08', [
        10,
      ], now: now),
      isFalse,
    );
    expect(
      ReminderService.hasFutureAlarm(
        DateTime(2026, 11, 30),
        '00:08',
        [],
        now: now,
      ),
      isTrue,
    );
  });

  test(
    'single occurrence can be edited or skipped without altering its series',
    () async {
      final todos = TodoDatabase(manager: manager);
      await todos.insertTask(
        TodoItem(
          title: 'Original',
          description: 'Details',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2027, 1, 4),
          recurrenceRule: 'weekly',
          eventStartTime: '10:00',
          reminderOffsets: const [0, 60],
        ),
      );
      final date = DateTime(2027, 1, 11);
      final occurrence = (await todos.getTasksForDate(date)).single;
      await todos.saveOccurrence(
        occurrence.copyWith(title: 'Changed', reminderOffsets: [10]),
        date,
      );
      final changed = (await todos.getTasksForDate(date)).single;
      expect(changed.title, 'Changed');
      expect(changed.reminderOffsets, [10]);
      expect(
        (await todos.getTasksForDate(DateTime(2027, 1, 18))).single.title,
        'Original',
      );
      await todos.deleteOccurrence(occurrence.id!, date);
      expect(await todos.getTasksForDate(date), isEmpty);
      expect(
        (await todos.getTasksForDate(DateTime(2027, 1, 18))).single.title,
        'Original',
      );
    },
  );

  test('dated To-Do reminders can be saved, edited and cleared', () async {
    final todos = TodoDatabase(manager: manager);
    final id = await todos.insertTask(
      TodoItem(
        title: 'Call',
        description: 'A friend',
        scheduledDate: DateTime(2027, 1, 2),
        reminderTime: '09:30',
      ),
    );
    final original = (await todos.getTasks()).single;
    expect(original.id, id);
    expect(original.reminderTime, '09:30');
    await todos.updateTask(original.copyWith(reminderTime: '10:15'));
    expect((await todos.getTasks()).single.reminderTime, '10:15');
    await todos.updateTask(original.copyWith(clearReminderTime: true));
    expect((await todos.getTasks()).single.reminderTime, isNull);
    await expectLater(
      todos.insertTask(
        const TodoItem(
          title: 'Undated',
          description: 'Invalid',
          reminderTime: '12:00',
        ),
      ),
      throwsArgumentError,
    );
  });

  test(
    'inconsistent legacy data aborts migration without altering original',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE todo_items(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,description TEXT NOT NULL,is_completed INTEGER NOT NULL DEFAULT 0,source_type TEXT NOT NULL DEFAULT \'todo\',scheduled_date TEXT,is_permanent INTEGER NOT NULL DEFAULT 0,expires_on TEXT)',
            );
            await db.insert('todo_items', {
              'title': 'Keep',
              'description': 'Unexpected source',
              'source_type': 'unknown',
            });
          },
        ),
      );
      await old.close();
      await expectLater(manager.database, throwsA(isA<StateError>()));
      final unchanged = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(version: 3),
      );
      expect((await unchanged.query('todo_items')).single['title'], 'Keep');
      expect(
        (await unchanged.rawQuery('PRAGMA user_version')).first.values.first,
        3,
      );
      await unchanged.close();
    },
  );

  for (final version in [1, 2]) {
    test('upgrades v$version without runtime habit tables', () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(
          version: version,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE todo_items(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT NOT NULL${version == 2 ? ", is_completed INTEGER NOT NULL DEFAULT 0" : ""})',
            );
            await db.insert('todo_items', {
              'title': 'Legacy',
              'description': 'Preserved',
            });
          },
        ),
      );
      await old.close();
      final db = await manager.database;
      expect((await db.query('todo_items')).single['title'], 'Legacy');
      expect((await db.query('todo_items')).single['uuid'], isNotEmpty);
      expect((await db.query('todo_items')).single['is_completed'], 0);
      expect(await db.query('habits'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    });
  }

  test(
    'task sections, calendar visibility, stable uuid, timestamps and tombstones',
    () async {
      final todos = TodoDatabase(manager: manager);
      final sections = TodoSections(manager: manager);
      final a = await sections.create('Work');
      final b = await sections.create('Personal');
      await sections.rename(a, 'Office');
      await sections.reorder([b, a]);
      expect((await sections.getSections()).map((s) => s.name), [
        'Personal',
        'Office',
      ]);
      final id = await todos.insertTask(
        TodoItem(
          title: 'Dated',
          description: 'Task',
          scheduledDate: DateTime(2028, 3, 1),
          sectionId: a,
        ),
      );
      expect((await sections.getGroupedTasks()).last.items.single.sectionId, a);
      final original = (await todos.getTasks()).single;
      expect(
        (await todos.getTasksForDate(DateTime(2028, 3, 1))).single.uuid,
        original.uuid,
      );
      await todos.updateTask(original.copyWith(title: 'Edited', sectionId: b));
      final edited = (await todos.getTasks()).single;
      expect(edited.sectionId, b);
      expect(edited.uuid, original.uuid);
      expect(edited.createdAt, original.createdAt);
      expect(edited.updatedAt!.isBefore(original.updatedAt!), isFalse);
      await sections.assignTask(id, b);
      await sections.delete(b);
      expect((await todos.getTasks()).single.sectionId, isNull);
      await sections.assignTask(id, a);
      await sections.assignTask(id, null);
      final calendar = await todos.insertTask(
        TodoItem(
          title: 'Event',
          description: 'Only calendar',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2028, 3, 1),
          isPermanent: true,
        ),
      );
      expect((await todos.getTasks()).length, 1);
      expect((await todos.getTasksForDate(DateTime(2028, 3, 1))).length, 2);
      await expectLater(sections.assignTask(calendar, a), throwsArgumentError);
      await todos.deleteTask(calendar);
      await todos.deleteTask(id);
      final db = await manager.database;
      expect(
        await db.query(
          'deletion_tombstones',
          where: 'entity_type = ?',
          whereArgs: ['todo_item'],
        ),
        hasLength(2),
      );
      expect(
        await db.query(
          'deletion_tombstones',
          where: 'entity_type = ?',
          whereArgs: ['todo_section'],
        ),
        hasLength(1),
      );
    },
  );

  test(
    'habit entries retain uuid on edit; delete cascades with tombstones',
    () async {
      final habits = HabitDatabase(manager: manager);
      final id = await habits.createHabit('Walk', HabitFrequency.daily, 1);
      final date = DateTime(2026, 11, 29);
      await habits.setStatus(id, date, HabitDayStatus.complete);
      final db = await manager.database;
      final first = (await db.query('habit_entries')).single;
      await habits.setStatus(id, date, HabitDayStatus.incomplete);
      expect((await db.query('habit_entries')).single['uuid'], first['uuid']);
      expect(
        (await db.query('habit_entries')).single['created_at'],
        first['created_at'],
      );
      await habits.deleteHabit(id);
      expect(await db.query('habit_entries'), isEmpty);
      expect(await db.query('deletion_tombstones'), hasLength(2));
    },
  );
}
