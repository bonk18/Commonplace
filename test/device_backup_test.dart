import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final archivePath = Platform.environment['NOTI_TEST_DEVICE_BACKUP'];
  test('optional real phone export restores into isolated SQLite', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('noti-phone-restore-');
    final manager = AppDatabase(
      pathOverride: '${dir.path}/restore.db',
      factory: databaseFactoryFfi,
    );
    try {
      final bytes = await File(archivePath!).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final manifest =
          jsonDecode(
                utf8.decode(
                  archive.findFile('manifest.json')!.content as List<int>,
                ),
              )
              as Map<String, dynamic>;
      final counts = manifest['counts'] as Map<String, dynamic>;
      await BackupService(manager: manager).restore(bytes);
      final db = await manager.database;
      for (final (table, member) in [
        ('habits', 'habits.json'),
        ('habit_entries', 'habit_entries.json'),
        ('todo_sections', 'todo_sections.json'),
      ]) {
        expect((await db.query(table)).length, counts[member]);
      }
      expect(
        (await db.query('todo_items', where: "source_type = 'todo'")).length,
        counts['todos.json'],
      );
      expect(
        (await db.query(
          'todo_items',
          where: "source_type = 'calendar'",
        )).length,
        lessThanOrEqualTo(counts['calendar.json'] as int),
      );
      expect(
        (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await manager.close();
      await dir.delete(recursive: true);
    }
  }, skip: archivePath == null);
}
