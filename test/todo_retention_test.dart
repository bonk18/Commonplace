import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/backup_service.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late AppDatabase manager;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-retention-');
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
    'completion month controls deletion; due dates, edits and pending tasks do not',
    () async {
      final today = DateTime.now();
      var clock = today;
      manager = AppDatabase(
        pathOverride: '${dir.path}/app.db',
        factory: databaseFactoryFfi,
        clock: () => clock,
      );
      final todos = TodoDatabase(manager: manager);
      final overdue = await todos.insertTask(
        TodoItem(
          title: 'Overdue',
          description: 'Keep pending',
          scheduledDate: DateTime(2020, 7, 15),
        ),
      );
      final completedId = await todos.insertTask(
        TodoItem(
          title: 'Finished late',
          description: 'Completed this month',
          scheduledDate: DateTime(2020, 7, 15),
        ),
      );
      final eventId = await todos.insertTask(
        TodoItem(
          title: 'Kept event',
          description: 'Calendar only',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2020, 7, 15),
          isPermanent: true,
        ),
      );
      var task = (await todos.getTasks()).singleWhere(
        (t) => t.id == completedId,
      );
      await todos.updateTask(task.copyWith(isCompleted: true));
      task = (await todos.getTasks()).singleWhere((t) => t.id == completedId);
      final completion = task.completedAt;
      expect(completion, isNotNull);
      expect(completion!.toLocal().month, today.month);
      await todos.updateTask(task.copyWith(title: 'Edited after completion'));
      task = (await todos.getTasks()).singleWhere((t) => t.id == completedId);
      expect(task.completedAt, completion);
      expect(task.updatedAt, isNotNull);
      clock = DateTime(today.year, today.month + 1, 1);
      expect((await todos.getTasks()).map((t) => t.id), [overdue]);
      expect(
        (await todos.getTasksForDate(
          DateTime(2020, 7, 15),
        )).map((t) => t.id).toSet(),
        {overdue, eventId},
      );
      final db = await manager.database;
      expect(
        await db.query(
          'deletion_tombstones',
          where: 'entity_type = ?',
          whereArgs: ['todo_item'],
        ),
        hasLength(1),
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'unchecking clears completion date, rechecking sets a new one',
    () async {
      final todos = TodoDatabase(manager: manager);
      final id = await todos.insertTask(
        const TodoItem(title: 'Retry', description: 'Again', isCompleted: true),
      );
      var task = (await todos.getTasks()).single;
      expect(task.completedAt, isNotNull);
      await todos.updateTask(task.copyWith(isCompleted: false));
      task = (await todos.getTasks()).single;
      expect(task.completedAt, isNull);
      await todos.updateTask(task.copyWith(isCompleted: true));
      expect((await todos.getTasks()).single.completedAt, isNotNull);
      expect((await todos.getTasks()).single.id, id);
    },
  );

  test(
    'v8 migration assigns current completion month without dropping rows',
    () async {
      final db = await databaseFactoryFfi.openDatabase(
        '${dir.path}/app.db',
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, _) async {
            await db.execute('''CREATE TABLE todo_items (
          id INTEGER PRIMARY KEY, uuid TEXT NOT NULL, title TEXT NOT NULL,
          description TEXT NOT NULL, source_type TEXT NOT NULL,
          is_completed INTEGER NOT NULL, expires_on TEXT, scheduled_date TEXT,
          is_permanent INTEGER NOT NULL DEFAULT 0,
          recurrence_rule TEXT NOT NULL DEFAULT 'none'
        )''');
            await db.insert('todo_items', {
              'id': 1,
              'uuid': AppDatabase.uuid.v4(),
              'title': 'Old done',
              'description': 'Keep for this month',
              'source_type': 'todo',
              'is_completed': 1,
            });
            await db.insert('todo_items', {
              'id': 2,
              'uuid': AppDatabase.uuid.v4(),
              'title': 'Old pending',
              'description': 'Keep',
              'source_type': 'todo',
              'is_completed': 0,
            });
          },
        ),
      );
      await db.close();
      final migrated = await manager.database;
      expect(
        (await migrated.rawQuery('PRAGMA user_version')).single.values.single,
        10,
      );
      final rows = await migrated.query('todo_items', orderBy: 'id');
      expect(rows, hasLength(2));
      expect(
        DateTime.parse(rows.first['completed_at'] as String).toLocal().month,
        DateTime.now().month,
      );
      expect(rows.last['completed_at'], isNull);
    },
  );

  test(
    'backup retains completion dates, skips expired To-Dos on restore, and accepts v5',
    () async {
      final todos = TodoDatabase(manager: manager);
      final id = await todos.insertTask(
        const TodoItem(
          title: 'Completed',
          description: 'Month based',
          isCompleted: true,
        ),
      );
      await todos.insertTask(
        TodoItem(
          title: 'Pending overdue',
          description: 'Keep',
          scheduledDate: DateTime(2020, 7, 15),
        ),
      );
      final now = DateTime.now();
      final previous = DateTime(
        now.year,
        now.month - 1,
        15,
      ).toUtc().toIso8601String();
      final db = await manager.database;
      await db.update(
        'todo_items',
        {'completed_at': previous},
        where: 'id = ?',
        whereArgs: [id],
      );
      final backup = BackupService(manager: manager);
      // Export never mutates live data, but does not reintroduce expired To-Dos.
      final fresh = await backup.export(now: now);
      expect((await db.query('todo_items')), hasLength(2));
      final files = ZipDecoder().decodeBytes(fresh);
      final exported =
          jsonDecode(
                utf8.decode(files.findFile('todos.json')!.content as List<int>),
              )
              as List;
      expect(exported.map((r) => r['title']), ['Pending overdue']);

      // An archive made last month can still be imported safely this month.
      final lastMonth = DateTime(now.year, now.month - 1, 20);
      final oldBackup = await backup.export(now: lastMonth);
      final incoming = ZipDecoder().decodeBytes(oldBackup);
      final oldRows =
          jsonDecode(
                utf8.decode(
                  incoming.findFile('todos.json')!.content as List<int>,
                ),
              )
              as List;
      expect(
        oldRows.singleWhere(
          (row) => row['title'] == 'Completed',
        )['completed_at'],
        previous,
      );
      final target = AppDatabase(
        pathOverride: '${dir.path}/restored.db',
        factory: databaseFactoryFfi,
      );
      try {
        await BackupService(manager: target).restore(oldBackup, now: lastMonth);
        expect(
          (await (await target.database).query(
            'todo_items',
            where: 'is_completed = 1',
          )).single['completed_at'],
          previous,
        );
        await BackupService(manager: target).restore(oldBackup, now: now);
        expect(
          (await TodoDatabase(manager: target).getTasks()).map((t) => t.title),
          ['Pending overdue'],
        );
        final invalidRows =
            jsonDecode(
                  utf8.decode(
                    incoming.findFile('todos.json')!.content as List<int>,
                  ),
                )
                as List;
        (invalidRows.firstWhere((row) => row['title'] == 'Completed')
                as Map)['completed_at'] =
            'not-a-date';
        final invalid = Archive();
        for (final file in incoming) {
          final bytes = file.name == 'todos.json'
              ? utf8.encode(jsonEncode(invalidRows))
              : file.content as List<int>;
          invalid.addFile(ArchiveFile(file.name, bytes.length, bytes));
        }
        await expectLater(
          BackupService(
            manager: target,
          ).restore(ZipEncoder().encode(invalid)!, now: now),
          throwsFormatException,
        );
        expect(
          (await (await target.database).query('todo_items')),
          hasLength(1),
        );
        final output = Archive();
        for (final file in incoming) {
          Object content = jsonDecode(utf8.decode(file.content as List<int>));
          if (file.name == 'manifest.json') {
            (content as Map)['format_version'] = 5;
          }
          if (file.name == 'todos.json' || file.name == 'calendar.json') {
            for (final row in content as List) {
              (row as Map).remove('completed_at');
            }
          }
          final bytes = utf8.encode(jsonEncode(content));
          output.addFile(ArchiveFile(file.name, bytes.length, bytes));
        }
        await BackupService(
          manager: target,
        ).restore(ZipEncoder().encode(output)!, now: now);
        final restored = await TodoDatabase(manager: target).getTasks();
        expect(restored, hasLength(2));
        expect(
          restored
              .singleWhere((t) => t.isCompleted)
              .completedAt!
              .toLocal()
              .month,
          now.month,
        );
        expect(
          restored.singleWhere((t) => !t.isCompleted).scheduledDate,
          DateTime(2020, 7, 15),
        );
      } finally {
        await target.close();
      }
    },
  );
}
