import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'plan_import.dart';

/// Plan mutations share AppDatabase; imported content is inserted atomically.
class PlanStore {
  PlanStore({AppDatabase? manager})
    : _manager = manager ?? AppDatabase.instance;
  final AppDatabase _manager;
  Future<Database> get _db => _manager.database;

  Future<String> createPlan(String title, {String description = ''}) async {
    if (title.trim().isEmpty) throw ArgumentError('Plan title is required');
    final db = await _db;
    final id = AppDatabase.uuid.v4();
    final time = AppDatabase.utcNow();
    await db.transaction((txn) async {
      await txn.insert('plans', {
        'uuid': id,
        'title': title.trim(),
        'description': description,
        'created_at': time,
        'updated_at': time,
      });
      final track = AppDatabase.uuid.v4();
      await txn.insert('plan_tracks', {
        'uuid': track,
        'plan_uuid': id,
        'title': 'General',
        'description': '',
        'display_order': 0,
        'created_at': time,
        'updated_at': time,
      });
      await txn.insert('plan_phases', {
        'uuid': AppDatabase.uuid.v4(),
        'track_uuid': track,
        'title': 'Tasks',
        'description': '',
        'display_order': 0,
        'created_at': time,
        'updated_at': time,
      });
    });
    return id;
  }

  Future<String> importJson(String input, PlanImport importer) async {
    // Parse and validate large LLM responses off the UI isolate.
    final data = await compute(validatePlanPayload, [
      importer.schemaText,
      input,
    ]);
    final db = await _db;
    final time = AppDatabase.utcNow();
    final planId = AppDatabase.uuid.v4();
    Future<void> resources(
      Transaction txn,
      List? rows,
      String parent,
      String id,
    ) async {
      for (var i = 0; i < (rows?.length ?? 0); i++) {
        final r = rows![i] as Map;
        await txn.insert('plan_resources', {
          'uuid': AppDatabase.uuid.v4(),
          '${parent}_uuid': id,
          'title': r['title'],
          'type': r['type'],
          'url': r['url'],
          'notes': r['notes'] ?? '',
          'display_order': i,
          'created_at': time,
          'updated_at': time,
        });
      }
    }

    await db.transaction((txn) async {
      await txn.insert('plans', {
        'uuid': planId,
        'title': data['title'],
        'description': data['description'] ?? '',
        'start_date': data['start_date'],
        'target_date': data['target_date'],
        'created_at': time,
        'updated_at': time,
      });
      await resources(txn, data['resources'] as List?, 'plan', planId);
      final tracks = data['tracks'] as List;
      for (var t = 0; t < tracks.length; t++) {
        final track = tracks[t] as Map;
        final trackId = AppDatabase.uuid.v4();
        await txn.insert('plan_tracks', {
          'uuid': trackId,
          'plan_uuid': planId,
          'title': track['title'],
          'description': track['description'] ?? '',
          'display_order': t,
          'created_at': time,
          'updated_at': time,
        });
        await resources(txn, track['resources'] as List?, 'track', trackId);
        final phases = track['phases'] as List;
        for (var p = 0; p < phases.length; p++) {
          final phase = phases[p] as Map;
          final phaseId = AppDatabase.uuid.v4();
          await txn.insert('plan_phases', {
            'uuid': phaseId,
            'track_uuid': trackId,
            'title': phase['title'],
            'description': phase['description'] ?? '',
            'start_date': phase['start_date'],
            'target_date': phase['target_date'],
            'display_order': p,
            'created_at': time,
            'updated_at': time,
          });
          await resources(txn, phase['resources'] as List?, 'phase', phaseId);
          final tasks = phase['tasks'] as List;
          for (var a = 0; a < tasks.length; a++) {
            final task = tasks[a] as Map;
            final taskId = AppDatabase.uuid.v4();
            final completed = task['completed'] == true;
            await txn.insert('plan_tasks', {
              'uuid': taskId,
              'phase_uuid': phaseId,
              'title': task['title'],
              'description': task['description'] ?? '',
              'completed': completed ? 1 : 0,
              'completed_at': completed ? time : null,
              'estimated_hours': task['estimated_hours'],
              'target_date': task['target_date'],
              'display_order': a,
              'created_at': time,
              'updated_at': time,
            });
            await resources(txn, task['resources'] as List?, 'task', taskId);
          }
        }
      }
      final milestones = data['milestones'] as List? ?? [];
      for (var i = 0; i < milestones.length; i++) {
        final m = milestones[i] as Map;
        final completed = m['completed'] == true;
        await txn.insert('plan_milestones', {
          'uuid': AppDatabase.uuid.v4(),
          'plan_uuid': planId,
          'title': m['title'],
          'description': m['description'] ?? '',
          'target_date': m['target_date'],
          'completed': completed ? 1 : 0,
          'completed_at': completed ? time : null,
          'display_order': i,
          'created_at': time,
          'updated_at': time,
        });
      }
    });
    return planId;
  }

  Future<List<Map<String, Object?>>> listPlans() async =>
      (await _db).rawQuery('''
    SELECT p.*, COUNT(t.uuid) AS total_tasks,
      COALESCE(SUM(t.completed), 0) AS completed_tasks
    FROM plans p LEFT JOIN plan_tracks tr ON tr.plan_uuid = p.uuid
      LEFT JOIN plan_phases ph ON ph.track_uuid = tr.uuid
      LEFT JOIN plan_tasks t ON t.phase_uuid = ph.uuid
    GROUP BY p.uuid ORDER BY p.display_order, p.created_at
  ''');

  /// Plan deadlines stay in Plans. Calendar reads these rows without creating events.
  Future<List<Map<String, Object?>>> tasksDueBetween(
    String first,
    String last,
  ) async => (await _db).rawQuery(
    '''
    SELECT t.uuid AS task_uuid, t.title AS task_title, t.target_date,
      t.completed, p.uuid AS plan_uuid, p.title AS plan_title,
      tr.title AS track_title, ph.title AS phase_title
    FROM plan_tasks t
    JOIN plan_phases ph ON t.phase_uuid = ph.uuid
    JOIN plan_tracks tr ON ph.track_uuid = tr.uuid
    JOIN plans p ON tr.plan_uuid = p.uuid
    WHERE t.target_date BETWEEN ? AND ?
    ORDER BY t.target_date, p.display_order, tr.display_order,
      ph.display_order, t.display_order
  ''',
    [first, last],
  );

  Future<Map<String, List<Map<String, Object?>>>> detail(String planId) async {
    final db = await _db;
    final plans = await db.query(
      'plans',
      where: 'uuid = ?',
      whereArgs: [planId],
    );
    if (plans.isEmpty) throw StateError('Plan not found');
    final tracks = await db.query(
      'plan_tracks',
      where: 'plan_uuid = ?',
      whereArgs: [planId],
      orderBy: 'display_order',
    );
    final phases = await db.rawQuery(
      'SELECT ph.* FROM plan_phases ph JOIN plan_tracks tr ON ph.track_uuid = tr.uuid WHERE tr.plan_uuid = ? ORDER BY tr.display_order, ph.display_order',
      [planId],
    );
    final tasks = await db.rawQuery(
      'SELECT t.* FROM plan_tasks t JOIN plan_phases ph ON t.phase_uuid = ph.uuid JOIN plan_tracks tr ON ph.track_uuid = tr.uuid WHERE tr.plan_uuid = ? ORDER BY tr.display_order, ph.display_order, t.display_order',
      [planId],
    );
    final milestones = await db.query(
      'plan_milestones',
      where: 'plan_uuid = ?',
      whereArgs: [planId],
      orderBy: 'display_order',
    );
    final resources = await db.rawQuery(
      '''SELECT r.* FROM plan_resources r
      LEFT JOIN plan_tracks tr ON r.track_uuid = tr.uuid
      LEFT JOIN plan_phases ph ON r.phase_uuid = ph.uuid
      LEFT JOIN plan_tracks ptr ON ph.track_uuid = ptr.uuid
      LEFT JOIN plan_tasks t ON r.task_uuid = t.uuid
      LEFT JOIN plan_phases tph ON t.phase_uuid = tph.uuid
      LEFT JOIN plan_tracks ttr ON tph.track_uuid = ttr.uuid
      WHERE r.plan_uuid = ? OR tr.plan_uuid = ? OR ptr.plan_uuid = ? OR ttr.plan_uuid = ?
      ORDER BY r.display_order''',
      [planId, planId, planId, planId],
    );
    return {
      'plans': plans,
      'tracks': tracks,
      'phases': phases,
      'tasks': tasks,
      'milestones': milestones,
      'resources': resources,
    };
  }

  /// One query for every phase, including empty phases; track and plan counts
  /// are sums of task counts rather than averages of percentages.
  Future<Map<String, Map<String, int>>> progress(String planId) async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT tr.uuid AS track_uuid, ph.uuid AS phase_uuid,
        COUNT(t.uuid) AS total, COALESCE(SUM(t.completed), 0) AS completed
      FROM plan_tracks tr LEFT JOIN plan_phases ph ON ph.track_uuid = tr.uuid
        LEFT JOIN plan_tasks t ON t.phase_uuid = ph.uuid
      WHERE tr.plan_uuid = ? GROUP BY tr.uuid, ph.uuid
    ''',
      [planId],
    );
    final result = <String, Map<String, int>>{
      'plan': {'completed': 0, 'total': 0},
    };
    for (final row in rows) {
      final track = row['track_uuid'] as String;
      final completed = row['completed'] as int;
      final total = row['total'] as int;
      final trackCounts = result.putIfAbsent(
        track,
        () => {'completed': 0, 'total': 0},
      );
      trackCounts['completed'] = trackCounts['completed']! + completed;
      trackCounts['total'] = trackCounts['total']! + total;
      if (row['phase_uuid'] is String) {
        result[row['phase_uuid'] as String] = {
          'completed': completed,
          'total': total,
        };
      }
      result['plan']!['completed'] = result['plan']!['completed']! + completed;
      result['plan']!['total'] = result['plan']!['total']! + total;
    }
    return result;
  }

  Future<void> moveTask(String id, String neighborId) =>
      _swapOrder('plan_tasks', id, neighborId);

  Future<void> moveTrack(String id, String neighborId) =>
      _swapOrder('plan_tracks', id, neighborId);

  Future<void> movePhase(String id, String neighborId) =>
      _swapOrder('plan_phases', id, neighborId);

  Future<void> _swapOrder(String table, String id, String neighborId) async {
    const parents = {
      'plan_tracks': 'plan_uuid',
      'plan_phases': 'track_uuid',
      'plan_tasks': 'phase_uuid',
    };
    final parent = parents[table]!;
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        table,
        columns: ['uuid', parent, 'display_order'],
        where: 'uuid IN (?, ?)',
        whereArgs: [id, neighborId],
      );
      if (rows.length != 2 || rows[0][parent] != rows[1][parent]) {
        throw ArgumentError('Items must have the same parent');
      }
      final now = AppDatabase.utcNow();
      await txn.update(
        table,
        {'display_order': rows[1]['display_order'], 'updated_at': now},
        where: 'uuid = ?',
        whereArgs: [rows[0]['uuid']],
      );
      await txn.update(
        table,
        {'display_order': rows[0]['display_order'], 'updated_at': now},
        where: 'uuid = ?',
        whereArgs: [rows[1]['uuid']],
      );
    });
  }

  Future<void> setMilestoneCompleted(String milestoneId, bool completed) async {
    final now = AppDatabase.utcNow();
    await (await _db).rawUpdate(
      '''UPDATE plan_milestones SET completed = ?, completed_at = ?, updated_at = ?
      WHERE uuid = ? AND completed != ?''',
      [
        completed ? 1 : 0,
        completed ? now : null,
        now,
        milestoneId,
        completed ? 1 : 0,
      ],
    );
  }

  Future<void> setTaskCompleted(String taskId, bool completed) async {
    final db = await _db;
    await db.transaction((txn) async {
      final now = AppDatabase.utcNow();
      final changed = await txn.rawUpdate(
        '''UPDATE plan_tasks SET completed = ?,
        completed_at = ?, updated_at = ? WHERE uuid = ? AND completed != ?''',
        [
          completed ? 1 : 0,
          completed ? now : null,
          now,
          taskId,
          completed ? 1 : 0,
        ],
      );
      if (changed == 0) return;
      await txn.rawUpdate(
        '''UPDATE plans SET updated_at = ? WHERE uuid = (
        SELECT tr.plan_uuid FROM plan_tasks t JOIN plan_phases ph ON t.phase_uuid = ph.uuid
        JOIN plan_tracks tr ON ph.track_uuid = tr.uuid WHERE t.uuid = ?)''',
        [now, taskId],
      );
    });
  }

  Future<void> update(
    String table,
    String id,
    Map<String, Object?> fields,
  ) async {
    const allowed = {
      'plans': {
        'title',
        'description',
        'start_date',
        'target_date',
        'archived',
        'display_order',
      },
      'plan_tracks': {'title', 'description', 'display_order'},
      'plan_phases': {
        'title',
        'description',
        'start_date',
        'target_date',
        'display_order',
      },
      'plan_tasks': {
        'title',
        'description',
        'estimated_hours',
        'target_date',
        'display_order',
      },
      'plan_milestones': {
        'title',
        'description',
        'target_date',
        'display_order',
      },
      'plan_resources': {'title', 'type', 'url', 'notes', 'display_order'},
    };
    if (!allowed.containsKey(table) ||
        fields.isEmpty ||
        !allowed[table]!.containsAll(fields.keys)) {
      throw ArgumentError('Invalid edit');
    }
    if (fields['title'] != null &&
        (fields['title'] is! String ||
            (fields['title'] as String).trim().isEmpty ||
            (fields['title'] as String).length > 160)) {
      throw ArgumentError('Invalid title');
    }
    if (fields['description'] != null &&
        (fields['description'] is! String ||
            (fields['description'] as String).length > 4000)) {
      throw ArgumentError('Invalid description');
    }
    for (final field in ['start_date', 'target_date']) {
      final value = fields[field];
      if (value != null &&
          (value is! String ||
              !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
              DateTime.tryParse(value) == null ||
              AppDatabase.dateKey(DateTime.parse(value)) != value)) {
        throw ArgumentError('Invalid $field');
      }
    }
    if (fields.containsKey('estimated_hours') &&
        fields['estimated_hours'] != null &&
        (fields['estimated_hours'] is! num ||
            !(fields['estimated_hours'] as num).isFinite ||
            (fields['estimated_hours'] as num) < 0 ||
            (fields['estimated_hours'] as num) > 10000)) {
      throw ArgumentError('Invalid estimated hours');
    }
    if (fields.containsKey('archived') &&
        ![0, 1].contains(fields['archived'])) {
      throw ArgumentError('Invalid archive state');
    }
    if (table == 'plan_resources') {
      if (fields['type'] != null &&
          ![
            'website',
            'youtube',
            'github',
            'book',
            'course',
            'text',
          ].contains(fields['type'])) {
        throw ArgumentError('Invalid resource type');
      }
      if (fields['notes'] != null &&
          (fields['notes'] is! String ||
              (fields['notes'] as String).length > 4000)) {
        throw ArgumentError('Invalid resource notes');
      }
      final url = fields['url'];
      if (url != null) {
        if (url is! String || url.length > 2048) {
          throw ArgumentError('Invalid resource URL');
        }
        final uri = Uri.tryParse(url);
        if (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty) {
          throw ArgumentError('Invalid resource URL');
        }
      }
    }
    final now = AppDatabase.utcNow();
    await (await _db).update(
      table,
      {...fields, 'updated_at': now},
      where: 'uuid = ?',
      whereArgs: [id],
    );
  }

  Future<String> add(
    String table,
    String parentId,
    String title, {
    String? targetDate,
  }) async {
    const parents = {
      'plan_tracks': 'plan_uuid',
      'plan_phases': 'track_uuid',
      'plan_tasks': 'phase_uuid',
      'plan_milestones': 'plan_uuid',
    };
    if (!parents.containsKey(table) ||
        title.trim().isEmpty ||
        title.trim().length > 160 ||
        (targetDate != null &&
            table != 'plan_tasks' &&
            table != 'plan_milestones')) {
      throw ArgumentError('Invalid plan item');
    }
    if (targetDate != null &&
        (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(targetDate) ||
            DateTime.tryParse(targetDate) == null ||
            AppDatabase.dateKey(DateTime.parse(targetDate)) != targetDate)) {
      throw ArgumentError('Invalid finish-by date');
    }
    final db = await _db;
    final now = AppDatabase.utcNow();
    final id = AppDatabase.uuid.v4();
    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(
        await txn.rawQuery(
          'SELECT COALESCE(MAX(display_order), -1) + 1 FROM $table WHERE ${parents[table]} = ?',
          [parentId],
        ),
      )!;
      await txn.insert(table, {
        'uuid': id,
        parents[table]!: parentId,
        'title': title.trim(),
        'description': '',
        'display_order': count,
        if (table == 'plan_tasks' || table == 'plan_milestones') ...{
          'completed': 0,
          'target_date': targetDate,
        },
        'created_at': now,
        'updated_at': now,
      });
    });
    return id;
  }

  Future<String> addResource(
    String owner,
    String parentId,
    String title, {
    String type = 'text',
    String? url,
    String notes = '',
  }) async {
    const owners = {
      'plan': 'plan_uuid',
      'track': 'track_uuid',
      'phase': 'phase_uuid',
      'task': 'task_uuid',
    };
    if (!owners.containsKey(owner) ||
        title.trim().isEmpty ||
        ![
          'website',
          'youtube',
          'github',
          'book',
          'course',
          'text',
        ].contains(type)) {
      throw ArgumentError('Invalid resource');
    }
    if (url != null) {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw ArgumentError('Invalid resource URL');
      }
    }
    final id = AppDatabase.uuid.v4();
    final now = AppDatabase.utcNow();
    final db = await _db;
    final count = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COALESCE(MAX(display_order), -1) + 1 FROM plan_resources WHERE ${owners[owner]} = ?',
        [parentId],
      ),
    )!;
    await db.insert('plan_resources', {
      'uuid': id,
      owners[owner]!: parentId,
      'title': title.trim(),
      'type': type,
      'url': url,
      'notes': notes,
      'display_order': count,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<void> delete(String table, String id) async {
    const types = {
      'plans': 'plan',
      'plan_tracks': 'plan_track',
      'plan_phases': 'plan_phase',
      'plan_tasks': 'plan_task',
      'plan_milestones': 'plan_milestone',
      'plan_resources': 'plan_resource',
    };
    if (!types.containsKey(table)) throw ArgumentError('Invalid plan table');
    final db = await _db;
    await db.transaction((txn) async {
      // Descendants are tombstoned before FK cascades delete them.
      final descendants = await _descendants(txn, table, id);
      for (final (kind, uuid) in descendants) {
        await AppDatabase.tombstone(txn, kind, uuid);
      }
      if (await txn.delete(table, where: 'uuid = ?', whereArgs: [id]) > 0) {
        await AppDatabase.tombstone(txn, types[table]!, id);
      }
    });
  }

  static Future<List<(String, String)>> _descendants(
    Transaction txn,
    String table,
    String id,
  ) async {
    final result = <(String, String)>[];
    Future<void> collect(
      String childTable,
      String parentColumn,
      String type,
      String parentId,
    ) async {
      final rows = await txn.query(
        childTable,
        columns: ['uuid'],
        where: '$parentColumn = ?',
        whereArgs: [parentId],
      );
      for (final row in rows) {
        final child = row['uuid'] as String;
        for (final resource in await txn.query(
          'plan_resources',
          columns: ['uuid'],
          where:
              '${type == 'plan'
                  ? 'plan'
                  : type == 'plan_track'
                  ? 'track'
                  : type == 'plan_phase'
                  ? 'phase'
                  : 'task'}_uuid = ?',
          whereArgs: [child],
        )) {
          result.add(('plan_resource', resource['uuid'] as String));
        }
        result.add((type, child));
        if (childTable == 'plan_tracks') {
          await collect('plan_phases', 'track_uuid', 'plan_phase', child);
        }
        if (childTable == 'plan_phases') {
          await collect('plan_tasks', 'phase_uuid', 'plan_task', child);
        }
      }
    }

    final own = {
      'plans': 'plan_uuid',
      'plan_tracks': 'track_uuid',
      'plan_phases': 'phase_uuid',
      'plan_tasks': 'task_uuid',
      'plan_milestones': '',
    };
    if (own[table] case final field?) {
      if (field.isNotEmpty) {
        for (final row in await txn.query(
          'plan_resources',
          columns: ['uuid'],
          where: '$field = ?',
          whereArgs: [id],
        )) {
          result.add(('plan_resource', row['uuid'] as String));
        }
      }
    }
    if (table == 'plans') {
      await collect('plan_tracks', 'plan_uuid', 'plan_track', id);
      await collect('plan_milestones', 'plan_uuid', 'plan_milestone', id);
    } else if (table == 'plan_tracks') {
      await collect('plan_phases', 'track_uuid', 'plan_phase', id);
    } else if (table == 'plan_phases') {
      await collect('plan_tasks', 'phase_uuid', 'plan_task', id);
    }
    return result;
  }
}
