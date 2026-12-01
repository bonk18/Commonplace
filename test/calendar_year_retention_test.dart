import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late AppDatabase manager;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-calendar-year-');
    manager = AppDatabase(
      pathOverride: '${dir.path}/app.db',
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await manager.close();
    await dir.delete(recursive: true);
  });

  test(
    'one-time 2026 entries remain through December and expire on 1 January 2027',
    () async {
      var clock = DateTime(2026, 12, 31);
      manager = AppDatabase(
        pathOverride: '${dir.path}/app.db',
        factory: databaseFactoryFfi,
        clock: () => clock,
      );
      final todos = TodoDatabase(manager: manager);
      Future<int> event(
        String title,
        DateTime date, {
        bool keep = false,
        String repeat = 'none',
      }) => todos.insertTask(
        TodoItem(
          title: title,
          description: 'Event',
          sourceType: TaskSource.calendar,
          scheduledDate: date,
          isPermanent: keep,
          recurrenceRule: repeat,
        ),
      );
      final jan = await event('January 2026', DateTime(2026, 1, 3));
      final dec = await event('December 2026', DateTime(2026, 12, 31));
      final next = await event('January 2027', DateTime(2027, 1, 2));
      final kept = await event('Kept 2025', DateTime(2025, 7, 15), keep: true);
      final recurring = await event(
        'Annual 2020',
        DateTime(2020, 1, 2),
        repeat: 'yearly',
      );
      final db = await manager.database;
      expect(
        (await db.query(
          'todo_items',
          where: 'id = ?',
          whereArgs: [jan],
        )).single['expires_on'],
        '2027-01-01',
      );
      expect(
        (await db.query(
          'todo_items',
          where: 'id = ?',
          whereArgs: [dec],
        )).single['expires_on'],
        '2027-01-01',
      );
      expect(
        (await db.query(
          'todo_items',
          where: 'id = ?',
          whereArgs: [next],
        )).single['expires_on'],
        '2028-01-01',
      );
      await todos.getTasks();
      expect(await db.query('todo_items'), hasLength(5));
      clock = DateTime(2027, 1, 1);
      await todos.getTasks();
      expect((await db.query('todo_items')).map((r) => r['id']).toSet(), {
        next,
        kept,
        recurring,
      });
      expect(
        (await db.query(
          'deletion_tombstones',
          where: "entity_type = 'todo_item'",
        )),
        hasLength(2),
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'v9 upgrade re-dates existing one-time events without deleting them',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await db.execute('''CREATE TABLE todo_items (
          id INTEGER PRIMARY KEY, source_type TEXT NOT NULL,
          scheduled_date TEXT, is_permanent INTEGER NOT NULL,
          recurrence_rule TEXT NOT NULL, expires_on TEXT
        )''');
            for (final row in [
              {
                'id': 1,
                'source_type': 'calendar',
                'scheduled_date': '2026-11-20',
                'is_permanent': 0,
                'recurrence_rule': 'none',
                'expires_on': '2026-12-01',
              },
              {
                'id': 2,
                'source_type': 'calendar',
                'scheduled_date': '2025-07-15',
                'is_permanent': 1,
                'recurrence_rule': 'none',
                'expires_on': null,
              },
              {
                'id': 3,
                'source_type': 'calendar',
                'scheduled_date': '2020-01-02',
                'is_permanent': 0,
                'recurrence_rule': 'yearly',
                'expires_on': null,
              },
            ]) {
              await db.insert('todo_items', row);
            }
          },
        ),
      );
      await old.close();
      final db = await manager.database;
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        10,
      );
      final rows = await db.query('todo_items', orderBy: 'id');
      expect(rows, hasLength(3));
      expect(rows.first['expires_on'], '2027-01-01');
      expect(rows[1]['expires_on'], isNull);
      expect(rows[2]['expires_on'], isNull);
    },
  );
}
