import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_app/screens/settings_screen.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/backup_files.dart';
import 'package:notification_app/services/backup_service.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeBackupFiles extends BackupFiles {
  Uint8List? selection;
  Uint8List? saved;
  String? savedName;
  @override
  Future<Uint8List?> pick() async => selection;

  @override
  Future<bool> save(Uint8List bytes, String fileName) async {
    saved = bytes;
    savedName = fileName;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late AppDatabase source;
  late AppDatabase target;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-backup-ui-');
    source = AppDatabase(
      pathOverride: '${dir.path}/source.db',
      factory: databaseFactoryFfi,
    );
    target = AppDatabase(
      pathOverride: '${dir.path}/target.db',
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await source.close();
    await target.close();
    await dir.delete(recursive: true);
  });

  testWidgets('export sends a portable snapshot to the file saver', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Noti',
      packageName: 'com.example.notification_app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await tester.runAsync(
      () => TodoDatabase(manager: target).insertTask(
        const TodoItem(title: 'Exported task', description: 'Saved'),
      ),
    );
    final files = FakeBackupFiles();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          onDataRestored: () => fail('Export must not refresh app data'),
          backupService: BackupService(manager: target),
          backupFiles: files,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.tap(find.text('Backup & restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(
      files.savedName,
      matches(RegExp(r'^noti-\d{4}-\d{2}-\d{2}\.notibak$')),
    );
    expect(files.saved, isNotNull);
    await tester.runAsync(
      () => BackupService(manager: source).restore(files.saved!),
    );
    final rows = await tester.runAsync(
      () async => (await source.database).query('todo_items'),
    );
    expect(rows!.single['title'], 'Exported task');
  });

  testWidgets(
    'import requires confirmation and calls refresh only after restore',
    (tester) async {
      final bytes = await tester.runAsync(() async {
        await TodoDatabase(manager: source).insertTask(
          const TodoItem(title: 'Backup task', description: 'Saved'),
        );
        return Uint8List.fromList(
          await BackupService(manager: source).export(),
        );
      });
      final files = FakeBackupFiles()..selection = bytes;
      var refreshes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            onDataRestored: () => refreshes++,
            backupService: BackupService(manager: target),
            backupFiles: files,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.tap(find.text('Backup & restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Replace app data?'), findsOneWidget);
      expect(refreshes, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        await tester.runAsync(
          () async => (await target.database).query('todo_items'),
        ),
        isEmpty,
      );
      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Replace and import'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Import complete'), findsOneWidget);
      expect(refreshes, 0);
      await tester.tap(find.text('Return home'));
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      final restored = await tester.runAsync(
        () async => (await target.database).query('todo_items'),
      );
      expect(restored!.single['title'], 'Backup task');
    },
  );
}
