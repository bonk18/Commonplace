import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/models/habit.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/backup_service.dart';
import 'package:notification_app/services/habit_database.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:notification_app/services/todo_sections.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late AppDatabase source;
  late AppDatabase target;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-backup-test-');
    source = AppDatabase(
      pathOverride: '${dir.path}/source.db',
      factory: databaseFactoryFfi,
      clock: () => DateTime(2026, 11, 29),
    );
    target = AppDatabase(
      pathOverride: '${dir.path}/target.db',
      factory: databaseFactoryFfi,
      clock: () => DateTime(2026, 11, 29),
    );
  });
  tearDown(() async {
    await source.close();
    await target.close();
    await dir.delete(recursive: true);
  });

  Map<String, dynamic> file(List<int> zip, String name) =>
      jsonDecode(
            utf8.decode(
              ZipDecoder().decodeBytes(zip).findFile(name)!.content
                  as List<int>,
            ),
          )
          as Map<String, dynamic>;
  List<dynamic> rows(List<int> zip, String name) =>
      jsonDecode(
            utf8.decode(
              ZipDecoder().decodeBytes(zip).findFile(name)!.content
                  as List<int>,
            ),
          )
          as List<dynamic>;
  List<int> change(List<int> zip, String name, Object newContent) {
    final input = ZipDecoder().decodeBytes(zip);
    final output = Archive();
    for (final entry in input) {
      final bytes = entry.name == name
          ? utf8.encode(jsonEncode(newContent))
          : entry.content as List<int>;
      output.addFile(ArchiveFile(entry.name, bytes.length, bytes));
    }
    return ZipEncoder().encode(output)!;
  }

  test(
    'v3 keeps event fields; old v1 archives import without reminders',
    () async {
      await TodoDatabase(manager: source).insertTask(
        TodoItem(
          title: 'Remind me',
          description: 'Call',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2027, 1, 2),
          reminderTime: '09:30',
          recurrenceRule: 'yearly',
          location: 'Home',
          eventStartTime: '10:00',
          reminderOffsets: const [0, 60],
        ),
      );
      final series =
          (await (await source.database).query('todo_items')).single['id']
              as int;
      await TodoDatabase(
        manager: source,
      ).deleteOccurrence(series, DateTime(2028, 1, 2));
      final zip = await BackupService(manager: source).export();
      expect(file(zip, 'manifest.json')['format_version'], 7);
      expect(rows(zip, 'calendar_overrides.json'), hasLength(1));
      expect(rows(zip, 'calendar.json').single['reminder_time'], '09:30');
      expect(rows(zip, 'calendar.json').single['recurrence_rule'], 'yearly');
      expect(rows(zip, 'calendar.json').single['event_start_time'], '10:00');
      expect(rows(zip, 'calendar.json').single['reminder_offsets'], '[0,60]');
      await BackupService(manager: target).restore(zip);
      expect(
        await TodoDatabase(
          manager: target,
        ).getTasksForDate(DateTime(2028, 1, 2)),
        isEmpty,
      );
      expect(
        (await TodoDatabase(
          manager: target,
        ).getTasksForDate(DateTime(2027, 1, 2))).single.reminderTime,
        '09:30',
      );

      final oldManifest = file(zip, 'manifest.json')
        ..['format_version'] = 1
        ..['categories'] = (file(zip, 'manifest.json')['categories'] as List)
            .where(
              (name) =>
                  name != 'calendar_overrides.json' &&
                  !name.toString().startsWith('plan'),
            )
            .toList();
      (oldManifest['counts'] as Map).remove('calendar_overrides.json');
      for (final name in BackupService.files.where(
        (name) => name.startsWith('plan'),
      )) {
        (oldManifest['counts'] as Map).remove(name);
      }
      final oldCalendar = rows(zip, 'calendar.json')
        ..single.remove('reminder_time')
        ..single.remove('reminder_offsets')
        ..single.remove('recurrence_rule')
        ..single.remove('recurrence_until')
        ..single.remove('location')
        ..single.remove('event_start_time')
        ..single.remove('event_end_time');
      final withOldRows = change(
        change(zip, 'calendar.json', oldCalendar),
        'manifest.json',
        oldManifest,
      );
      final oldArchive = Archive();
      for (final file in ZipDecoder().decodeBytes(withOldRows)) {
        if (file.name != 'calendar_overrides.json' &&
            !file.name.startsWith('plan')) {
          oldArchive.addFile(file);
        }
      }
      final oldZip = ZipEncoder().encode(oldArchive)!;
      await BackupService(manager: target).restore(oldZip);
      expect(
        (await TodoDatabase(
          manager: target,
        ).getTasksForDate(DateTime(2027, 1, 2))).single.reminderTime,
        isNull,
      );
      expect(
        (await TodoDatabase(
          manager: target,
        ).getTasksForDate(DateTime(2027, 1, 2))).single.recurrenceRule,
        'none',
      );
    },
  );

  test(
    'snapshot eligibility, portable relationships, nonmutation and replacement',
    () async {
      final todos = TodoDatabase(manager: source);
      final sections = TodoSections(manager: source);
      final habits = HabitDatabase(manager: source);
      final sectionId = await sections.create('Work');
      final past = await todos.insertTask(
        TodoItem(
          title: 'Past To-Do',
          description: 'Done',
          isCompleted: true,
          scheduledDate: DateTime(2026, 11, 28),
        ),
      );
      await sections.assignTask(past, sectionId);
      final skip = await todos.insertTask(
        TodoItem(
          title: 'Yesterday',
          description: 'Old',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 11, 28),
          expiresOn: DateTime(2026, 12, 1),
        ),
      );
      await todos.insertTask(
        TodoItem(
          title: 'Today',
          description: 'Now',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 11, 29),
          expiresOn: DateTime(2026, 12, 1),
        ),
      );
      await todos.insertTask(
        TodoItem(
          title: 'Future',
          description: 'Later',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 12, 4),
          expiresOn: DateTime(2027, 1, 1),
        ),
      );
      await todos.insertTask(
        TodoItem(
          title: 'Permanent',
          description: 'Kept',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 11, 20),
          isPermanent: true,
        ),
      );
      final habitId = await habits.createHabit(
        'Walk',
        HabitFrequency.custom,
        2,
      );
      await habits.setStatus(
        habitId,
        DateTime(2026, 11, 23),
        HabitDayStatus.skipped,
      );
      await habits.setUserName('Rex');
      await habits.setSundayStart(true);
      final sourceDb = await source.database;
      await sourceDb.execute(
        'CREATE TABLE notifications (id INTEGER PRIMARY KEY, content TEXT)',
      );
      await sourceDb.insert('notifications', {'content': 'private'});
      final before = await sourceDb.query('todo_items');
      final now = DateTime(2026, 11, 29, 23, 59, 59);
      final zip = await BackupService(manager: source).export(now: now);
      expect((await sourceDb.query('todo_items')).length, before.length);
      expect((await sourceDb.query('deletion_tombstones')), isEmpty);
      expect(file(zip, 'manifest.json')['export_local_date'], '2026-11-29');
      expect(rows(zip, 'todos.json'), hasLength(1));
      expect(
        rows(zip, 'calendar.json').map((e) => e['title']),
        containsAll(['Today', 'Future', 'Permanent']),
      );
      expect(
        rows(zip, 'calendar.json').map((e) => e['title']),
        contains('Yesterday'),
      );
      expect(rows(zip, 'todos.json').single['is_completed'], 1);
      expect(
        rows(zip, 'todos.json').single['section_uuid'],
        rows(zip, 'todo_sections.json').single['uuid'],
      );
      expect(
        rows(zip, 'todos.json').single['uuid'],
        (await sourceDb.query(
          'todo_items',
          where: 'id = ?',
          whereArgs: [past],
        )).single['uuid'],
      );
      expect(zip.length, lessThan(BackupService.maxArchiveBytes));
      expect(
        rows(zip, 'habit_entries.json').single['habit_uuid'],
        rows(zip, 'habits.json').single['uuid'],
      );

      final targetDb = await target.database;
      await targetDb.execute(
        'CREATE TABLE notifications (id INTEGER PRIMARY KEY, content TEXT)',
      );
      await targetDb.insert('notifications', {'content': 'retain'});
      final other = TodoDatabase(manager: target);
      await other.insertTask(
        const TodoItem(title: 'Replaced', description: 'Old data'),
      );
      await BackupService(manager: target).restore(zip, now: now);
      expect((await targetDb.query('todo_items')).length, 5);
      expect((await other.getTasks()).single.isCompleted, isTrue);
      expect(
        (await TodoSections(
          manager: target,
        ).getGroupedTasks()).last.items.single.title,
        'Past To-Do',
      );
      expect(await HabitDatabase(manager: target).getUserName(), 'Rex');
      expect(await HabitDatabase(manager: target).isSundayStart(), isTrue);
      expect(
        (await targetDb.query('habit_entries')).single['status'],
        'skipped',
      );
      expect(
        (await targetDb.query('notifications')).single['content'],
        'retain',
      );
      expect(await targetDb.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await BackupService(manager: target).restore(zip, now: now);
      expect(await targetDb.query('todo_items'), hasLength(5));
      expect(await targetDb.query('habit_entries'), hasLength(1));
      expect(
        (await targetDb.query(
          'deletion_tombstones',
          where: "entity_type = 'todo_item'",
        )).single['entity_uuid'],
        isNotNull,
      );
      expect(
        (await sourceDb.query(
          'todo_items',
          where: 'id = ?',
          whereArgs: [skip],
        )),
        hasLength(1),
      );
    },
  );

  test(
    'invalid archives, version, relationships, dates and rollback',
    () async {
      final todos = TodoDatabase(manager: source);
      await todos.insertTask(
        const TodoItem(title: 'Keep', description: 'Keep'),
      );
      final zip = await BackupService(
        manager: source,
      ).export(now: DateTime(2026, 11, 29));
      final other = TodoDatabase(manager: target);
      await other.insertTask(
        const TodoItem(title: 'Existing', description: 'Unchanged'),
      );
      final service = BackupService(manager: target);
      await expectLater(service.restore([1, 2, 3]), throwsFormatException);
      final corrupted = List<int>.of(zip)..[50] = zip[50] ^ 0xff;
      await expectLater(service.restore(corrupted), throwsFormatException);
      final manifest = file(zip, 'manifest.json')..['format_version'] = 999;
      await expectLater(
        service.restore(change(zip, 'manifest.json', manifest)),
        throwsFormatException,
      );
      final tasks = rows(zip, 'todos.json')
        ..first['section_uuid'] = AppDatabase.uuid.v4();
      await expectLater(
        service.restore(change(zip, 'todos.json', tasks)),
        throwsFormatException,
      );
      tasks.first['section_uuid'] = null;
      tasks.first['scheduled_date'] = '2026-02-30';
      await expectLater(
        service.restore(change(zip, 'todos.json', tasks)),
        throwsFormatException,
      );
      tasks.first['scheduled_date'] = null;
      tasks.add(Map<String, dynamic>.from(tasks.first));
      final duplicate = change(zip, 'todos.json', tasks);
      final counts = file(duplicate, 'manifest.json');
      (counts['counts'] as Map<String, dynamic>)['todos.json'] = 2;
      await expectLater(
        service.restore(change(duplicate, 'manifest.json', counts)),
        throwsFormatException,
      );
      expect((await other.getTasks()).single.title, 'Existing');
    },
  );

  test(
    'SQLite failure during replacement rolls back all supported data',
    () async {
      await TodoDatabase(
        manager: source,
      ).insertTask(const TodoItem(title: 'Imported', description: 'Value'));
      final zip = await BackupService(
        manager: source,
      ).export(now: DateTime(2026, 11, 29));
      final existing = TodoDatabase(manager: target);
      await existing.insertTask(
        const TodoItem(title: 'Existing', description: 'Value'),
      );
      final db = await target.database;
      await db.execute(
        "CREATE TRIGGER reject_restored_item BEFORE INSERT ON todo_items BEGIN SELECT RAISE(ABORT, 'test failure'); END",
      );
      await expectLater(
        BackupService(manager: target).restore(zip),
        throwsA(isA<Exception>()),
      );
      expect((await db.query('todo_items')).single['title'], 'Existing');
      expect(await db.query('deletion_tombstones'), isEmpty);
    },
  );

  test(
    'old backup keeps one-time events through their year, then expires them',
    () async {
      final todos = TodoDatabase(manager: source);
      await todos.insertTask(
        TodoItem(
          title: 'Today',
          description: 'Event',
          sourceType: TaskSource.calendar,
          scheduledDate: DateTime(2026, 11, 29),
          expiresOn: DateTime(2026, 12, 1),
        ),
      );
      final zip = await BackupService(
        manager: source,
      ).export(now: DateTime(2026, 11, 29, 23, 59));
      expect(rows(zip, 'calendar.json'), hasLength(1));
      final oldRows = rows(zip, 'calendar.json')
        ..single['expires_on'] = '2026-12-01';
      final oldZip = change(zip, 'calendar.json', oldRows);
      await BackupService(
        manager: target,
      ).restore(oldZip, now: DateTime(2026, 12, 2, 0, 1));
      expect(
        (await (await target.database).query(
          'todo_items',
        )).single['expires_on'],
        '2027-01-01',
      );
      await BackupService(
        manager: target,
      ).restore(oldZip, now: DateTime(2027, 1, 1));
      expect(await (await target.database).query('todo_items'), isEmpty);
    },
  );
}
