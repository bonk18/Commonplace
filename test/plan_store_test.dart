import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/backup_service.dart';
import 'package:notification_app/services/plan_import.dart';
import 'package:notification_app/services/plan_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late AppDatabase manager;
  late PlanStore store;
  final parser = PlanImport(
    File('assets/plans/import_schema_v1.json').readAsStringSync(),
  );
  final sample = File('docs/examples/study_roadmap_v1.json').readAsStringSync();
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-plans-test-');
    manager = AppDatabase(
      pathOverride: '${dir.path}/source.db',
      factory: databaseFactoryFfi,
    );
    store = PlanStore(manager: manager);
  });
  tearDown(() async {
    await manager.close();
    await dir.delete(recursive: true);
  });

  test(
    'fresh v10 schema, imported hierarchy, progress, timestamps, cascade tombstones',
    () async {
      final id = await store.importJson(sample, parser);
      final db = await manager.database;
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        10,
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      final detail = await store.detail(id);
      expect(detail['tracks'], hasLength(2));
      expect(detail['phases'], hasLength(3));
      expect(detail['tasks'], hasLength(3));
      expect(detail['resources'], hasLength(4));
      expect((await store.listPlans()).single['total_tasks'], 3);
      expect((await store.progress(id))['plan'], {'completed': 0, 'total': 3});
      final task = detail['tasks']!.first;
      await store.setTaskCompleted(task['uuid'] as String, true);
      expect((await store.listPlans()).single['completed_tasks'], 1);
      final progress = await store.progress(id);
      expect(progress['plan'], {'completed': 1, 'total': 3});
      expect(progress[detail['tracks']!.first['uuid']], {
        'completed': 1,
        'total': 1,
      });
      expect(progress[detail['tracks']!.last['uuid']], {
        'completed': 0,
        'total': 2,
      });
      expect(progress[detail['phases']![1]['uuid']], {
        'completed': 0,
        'total': 0,
      });
      expect(
        (await db.query(
          'plan_tasks',
          where: 'uuid = ?',
          whereArgs: [task['uuid']],
        )).single['completed_at'],
        isNotNull,
      );
      await store.setTaskCompleted(task['uuid'] as String, false);
      expect((await store.listPlans()).single['completed_tasks'], 0);
      expect(
        (await db.query(
          'plan_tasks',
          where: 'uuid = ?',
          whereArgs: [task['uuid']],
        )).single['completed_at'],
        isNull,
      );
      await store.delete('plans', id);
      expect(await db.query('plan_tasks'), isEmpty);
      expect(await db.query('plan_resources'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.query(
          'deletion_tombstones',
          where: "entity_type = 'plan_task'",
        )).length,
        3,
      );
    },
  );

  test(
    'optional finish-by dates appear in calendar query without event copies',
    () async {
      final id = await store.createPlan('Reading');
      final phase =
          (await store.detail(id))['phases']!.single['uuid'] as String;
      final dated = await store.add(
        'plan_tasks',
        phase,
        'Finish chapter',
        targetDate: '2026-12-12',
      );
      await store.add('plan_tasks', phase, 'Undated');
      expect(await store.tasksDueBetween('2026-12-11', '2026-12-11'), isEmpty);
      final due = await store.tasksDueBetween('2026-12-01', '2026-12-31');
      expect(due, hasLength(1));
      expect(due.single['task_uuid'], dated);
      expect(due.single['plan_uuid'], id);
      expect(due.single['target_date'], '2026-12-12');
      expect(await (await manager.database).query('todo_items'), isEmpty);
      await store.update('plan_tasks', dated, {'target_date': null});
      expect(await store.tasksDueBetween('2026-12-01', '2026-12-31'), isEmpty);
      await expectLater(
        store.add('plan_tasks', phase, 'Bad date', targetDate: '2026-02-30'),
        throwsArgumentError,
      );
      expect((await store.detail(id))['tasks'], hasLength(2));
    },
  );

  test('plan and completion survive closing and reopening SQLite', () async {
    final id = await store.importJson(sample, parser);
    final task = (await store.detail(id))['tasks']!.first['uuid'] as String;
    await store.setTaskCompleted(task, true);
    await manager.close();
    manager = AppDatabase(
      pathOverride: '${dir.path}/source.db',
      factory: databaseFactoryFfi,
    );
    store = PlanStore(manager: manager);
    expect((await store.listPlans()).single['completed_tasks'], 1);
    expect((await store.detail(id))['tasks']!.first['uuid'], task);
  });

  test('database failure midway through import rolls back every row', () async {
    final db = await manager.database;
    await db.execute(
      "CREATE TRIGGER reject_plan_task BEFORE INSERT ON plan_tasks BEGIN SELECT RAISE(ABORT, 'simulated failure'); END",
    );
    await expectLater(
      store.importJson(sample, parser),
      throwsA(isA<Exception>()),
    );
    expect(await db.query('plans'), isEmpty);
    expect(await db.query('plan_tracks'), isEmpty);
    expect(await db.query('plan_resources'), isEmpty);
  });

  test(
    'manual plan defaults and duplicate import create independent UUIDs',
    () async {
      final id = await store.createPlan('My plan');
      final original = await store.detail(id);
      expect(original['tracks'], hasLength(1));
      expect(original['phases'], hasLength(1));
      expect((await store.progress(id))['plan'], {'completed': 0, 'total': 0});
      final task = await store.add(
        'plan_tasks',
        original['phases']!.single['uuid'] as String,
        'Write outline',
      );
      await store.setTaskCompleted(task, true);
      expect(
        (await store.listPlans()).firstWhere(
          (p) => p['uuid'] == id,
        )['completed_tasks'],
        1,
      );
      final a = await store.importJson(sample, parser);
      final b = await store.importJson(sample, parser);
      expect(a, isNot(b));
      expect(await store.listPlans(), hasLength(3));
    },
  );

  test(
    'plan backup restores ordering, relationships and completion; old backups remove plans',
    () async {
      final id = await store.importJson(sample, parser);
      final taskId = (await store.detail(id))['tasks']!.first['uuid'] as String;
      await store.setTaskCompleted(taskId, true);
      final archive = await BackupService(manager: manager).export();
      final restored = AppDatabase(
        pathOverride: '${dir.path}/restored.db',
        factory: databaseFactoryFfi,
      );
      try {
        await BackupService(manager: restored).restore(archive);
        final copied = PlanStore(manager: restored);
        expect((await copied.listPlans()).single['completed_tasks'], 1);
        final detail = await copied.detail(id);
        expect(detail['tracks']!.map((row) => row['title']).toList(), [
          'Mathematics',
          'Programming',
        ]);
        expect(detail['tasks']!.first['uuid'], taskId);
        expect(detail['resources'], hasLength(4));
        expect(
          await (await restored.database).rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
      } finally {
        await restored.close();
      }
    },
  );

  test(
    'invalid plan backup is rejected without changing existing data',
    () async {
      final id = await store.importJson(sample, parser);
      final bytes = await BackupService(manager: manager).export();
      final zip = Archive();
      for (final member in ZipDecoder().decodeBytes(bytes)) {
        final original = member.content as List<int>;
        final data = member.name == 'plan_tracks.json'
            ? (jsonDecode(utf8.decode(original)) as List)
            : null;
        if (data != null) {
          (data.first as Map)['plan_uuid'] = AppDatabase.uuid.v4();
        }
        final content = data == null ? original : utf8.encode(jsonEncode(data));
        zip.addFile(ArchiveFile(member.name, content.length, content));
      }
      await expectLater(
        BackupService(manager: manager).restore(ZipEncoder().encode(zip)!),
        throwsFormatException,
      );
      expect((await store.listPlans()).single['uuid'], id);
    },
  );

  test(
    'manual milestones and edited resources survive backup restore',
    () async {
      final id = await store.createPlan('Launch');
      final milestone = await store.add(
        'plan_milestones',
        id,
        'Beta',
        targetDate: '2027-03-15',
      );
      await store.setMilestoneCompleted(milestone, true);
      final resource = await store.addResource(
        'plan',
        id,
        'Docs',
        type: 'website',
        url: 'https://example.com/old',
        notes: 'Old notes',
      );
      await store.update('plan_resources', resource, {
        'title': 'Updated docs',
        'type': 'book',
        'url': 'https://example.com/new',
        'notes': 'Updated notes',
      });
      await expectLater(
        store.update('plan_resources', resource, {
          'url': 'javascript:alert(1)',
        }),
        throwsArgumentError,
      );
      final archive = await BackupService(manager: manager).export();
      final restored = AppDatabase(
        pathOverride: '${dir.path}/manual-restored.db',
        factory: databaseFactoryFfi,
      );
      try {
        await BackupService(manager: restored).restore(archive);
        final detail = await PlanStore(manager: restored).detail(id);
        expect(detail['milestones']!.single['uuid'], milestone);
        expect(detail['milestones']!.single['target_date'], '2027-03-15');
        expect(detail['milestones']!.single['completed'], 1);
        expect(detail['resources']!.single['uuid'], resource);
        expect(detail['resources']!.single['title'], 'Updated docs');
        expect(detail['resources']!.single['type'], 'book');
        expect(detail['resources']!.single['url'], 'https://example.com/new');
        expect(detail['resources']!.single['notes'], 'Updated notes');
        expect(
          await (await restored.database).rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
      } finally {
        await restored.close();
      }
    },
  );

  test(
    'track and phase moves only swap siblings and retain their children',
    () async {
      final id = await store.createPlan('Order');
      final general =
          (await store.detail(id))['tracks']!.single['uuid'] as String;
      final firstPhase =
          (await store.detail(id))['phases']!.single['uuid'] as String;
      final secondPhase = await store.add('plan_phases', general, 'Second');
      final other = await store.add('plan_tracks', id, 'Other');
      final otherPhase = await store.add('plan_phases', other, 'Other phase');
      final task = await store.add('plan_tasks', firstPhase, 'Keep me');
      await expectLater(
        store.movePhase(firstPhase, otherPhase),
        throwsArgumentError,
      );
      await store.movePhase(secondPhase, firstPhase);
      await store.moveTrack(other, general);
      final detail = await store.detail(id);
      expect(detail['tracks']!.map((r) => r['uuid']), [other, general]);
      expect(detail['phases']!.map((r) => r['uuid']), [
        otherPhase,
        secondPhase,
        firstPhase,
      ]);
      expect(detail['tasks']!.single['uuid'], task);
      expect(detail['tasks']!.single['phase_uuid'], firstPhase);
      final otherPlan = await store.createPlan('Separate');
      final foreign =
          (await store.detail(otherPlan))['tracks']!.single['uuid'] as String;
      await expectLater(store.moveTrack(general, foreign), throwsArgumentError);
      expect((await store.detail(id))['tracks']!.map((r) => r['uuid']), [
        other,
        general,
      ]);
      final restored = AppDatabase(
        pathOverride: '${dir.path}/reordered.db',
        factory: databaseFactoryFfi,
      );
      try {
        await BackupService(
          manager: restored,
        ).restore(await BackupService(manager: manager).export());
        final copied = await PlanStore(manager: restored).detail(id);
        expect(copied['tracks']!.map((r) => r['uuid']), [other, general]);
        expect(copied['phases']!.map((r) => r['uuid']), [
          otherPhase,
          secondPhase,
          firstPhase,
        ]);
      } finally {
        await restored.close();
      }
    },
  );

  test('legacy v4 replacement clears plans but retains tombstone', () async {
    final id = await store.importJson(sample, parser);
    final bytes = await BackupService(manager: manager).export();
    final zip = Archive();
    for (final member in ZipDecoder().decodeBytes(bytes)) {
      if (member.name.startsWith('plan')) continue;
      var content = member.content as List<int>;
      if (member.name == 'manifest.json') {
        final manifest = jsonDecode(utf8.decode(content)) as Map;
        manifest['format_version'] = 4;
        (manifest['categories'] as List).removeWhere(
          (name) => (name as String).startsWith('plan'),
        );
        (manifest['counts'] as Map).removeWhere(
          (name, _) => (name as String).startsWith('plan'),
        );
        content = utf8.encode(jsonEncode(manifest));
      }
      zip.addFile(ArchiveFile(member.name, content.length, content));
    }
    await BackupService(manager: manager).restore(ZipEncoder().encode(zip)!);
    expect(await store.listPlans(), isEmpty);
    expect(
      (await (await manager.database).query(
        'deletion_tombstones',
        where: 'entity_type = ? AND entity_uuid = ?',
        whereArgs: ['plan', id],
      )),
      hasLength(1),
    );
  });
}
