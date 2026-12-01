import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';
import 'reminder_service.dart';

void validateOffsets(Object? value) {
  if (value is! String) throw const FormatException('Invalid reminder offsets');
  final decoded = jsonDecode(value);
  if (decoded is! List ||
      decoded.length > 5 ||
      decoded.any((v) => v is! int || v < 0 || v > 10080) ||
      decoded.toSet().length != decoded.length) {
    throw const FormatException('Invalid reminder offsets');
  }
}

void checkOverride(Map<String, Object?> row, Set<String> keys) {
  final key = '${row['series_uuid']}|${row['occurrence_date']}';
  if (!keys.add(key) ||
      row['occurrence_date'] is! String ||
      !RegExp(
        r'^\d{4}-\d{2}-\d{2}$',
      ).hasMatch(row['occurrence_date'] as String) ||
      DateTime.tryParse(row['occurrence_date'] as String) == null ||
      ![0, 1].contains(row['is_deleted'])) {
    throw const FormatException('Invalid occurrence override');
  }
  if (row['is_deleted'] == 0 &&
      (row['title'] is! String ||
          (row['title'] as String).trim().isEmpty ||
          row['description'] is! String ||
          (row['description'] as String).trim().isEmpty)) {
    throw const FormatException('Invalid occurrence edit');
  }
  for (final field in ['location', 'event_start_time', 'event_end_time']) {
    if (row[field] != null && row[field] is! String) {
      throw const FormatException('Invalid occurrence field');
    }
  }
  if (row['reminder_offsets'] != null) validateOffsets(row['reminder_offsets']);
}

/// Portable, versioned data snapshot. UI/file pickers are deliberately separate.
class BackupService {
  BackupService({AppDatabase? manager})
    : _manager = manager ?? AppDatabase.instance;
  final AppDatabase _manager;
  static const formatVersion = 7;
  static const maxArchiveBytes = 20 * 1024 * 1024;
  static const maxExpandedBytes = 50 * 1024 * 1024;
  static const files = [
    'manifest.json',
    'todos.json',
    'calendar.json',
    'calendar_overrides.json',
    'todo_sections.json',
    'habits.json',
    'habit_entries.json',
    'settings.json',
    'plans.json',
    'plan_tracks.json',
    'plan_phases.json',
    'plan_tasks.json',
    'plan_milestones.json',
    'plan_resources.json',
  ];
  static const planTables = [
    'plans',
    'plan_tracks',
    'plan_phases',
    'plan_tasks',
    'plan_milestones',
    'plan_resources',
  ];
  static const planTypes = [
    'plan',
    'plan_track',
    'plan_phase',
    'plan_task',
    'plan_milestone',
    'plan_resource',
  ];
  static const _settings = ['week_start', 'user_name', 'panel_opacity'];

  /// Caller supplies the device's local instant at the beginning of export.
  Future<List<int>> export({DateTime? now, String? appVersion}) async {
    final instant = now ?? DateTime.now();
    final today = AppDatabase.dateKey(instant);
    final yearStart = AppDatabase.dateKey(DateTime(instant.year, 1, 1));
    final cutoff = _manager.completionCutoff(instant);
    final db = await _manager.database;
    final snapshot = await db.transaction((txn) async {
      final todos = await txn.query(
        'todo_items',
        where:
            "source_type = 'todo' AND (is_completed = 0 OR completed_at IS NULL OR completed_at >= ?)",
        whereArgs: [cutoff],
      );
      final events = await txn.query(
        'todo_items',
        where:
            "source_type = 'calendar' AND (is_permanent = 1 OR recurrence_rule != 'none' OR scheduled_date >= ?)",
        whereArgs: [yearStart],
      );
      final overrides = await txn.query('calendar_occurrence_overrides');
      final sections = await txn.query('todo_sections');
      final habits = await txn.query('habits');
      final entries = await txn.query('habit_entries');
      final planData = <String, List<Map<String, Object?>>>{
        for (final table in planTables) '$table.json': await txn.query(table),
      };
      final settings = await txn.query(
        'app_settings',
        where: 'setting_key IN (?, ?, ?)',
        whereArgs: _settings,
      );
      final sectionUuids = {for (final s in sections) s['id']: s['uuid']};
      final habitUuids = {for (final h in habits) h['id']: h['uuid']};
      List<Map<String, Object?>> tasks(List<Map<String, Object?>> rows) => [
        for (final row in rows)
          {
            for (final key in [
              'uuid',
              'title',
              'description',
              'is_completed',
              'completed_at',
              'source_type',
              'scheduled_date',
              'reminder_time',
              'reminder_offsets',
              'recurrence_rule',
              'recurrence_until',
              'location',
              'event_start_time',
              'event_end_time',
              'is_permanent',
              'expires_on',
              'created_at',
              'updated_at',
            ])
              key: row[key],
            'section_uuid': row['section_id'] == null
                ? null
                : sectionUuids[row['section_id']],
          },
      ];
      return <String, List<Map<String, Object?>>>{
        'todos.json': tasks(todos),
        'calendar.json': tasks(events),
        'calendar_overrides.json': [
          for (final row in overrides)
            if (events.any((event) => event['id'] == row['series_id']))
              {
                'series_uuid': events.firstWhere(
                  (event) => event['id'] == row['series_id'],
                )['uuid'],
                for (final key in [
                  'occurrence_date',
                  'is_deleted',
                  'title',
                  'description',
                  'location',
                  'event_start_time',
                  'event_end_time',
                  'reminder_offsets',
                ])
                  key: row[key],
              },
        ],
        'todo_sections.json': [
          for (final s in sections)
            {
              for (final key in [
                'uuid',
                'name',
                'display_order',
                'created_at',
                'updated_at',
              ])
                key: s[key],
            },
        ],
        'habits.json': [
          for (final h in habits)
            {
              for (final key in [
                'uuid',
                'name',
                'frequency',
                'frequency_value',
                'created_at',
                'updated_at',
              ])
                key: h[key],
            },
        ],
        'habit_entries.json': [
          for (final e in entries)
            {
              for (final key in [
                'uuid',
                'entry_date',
                'status',
                'created_at',
                'updated_at',
              ])
                key: e[key],
              'habit_uuid': habitUuids[e['habit_id']],
            },
        ],
        'settings.json': [
          for (final s in settings)
            {
              'setting_key': s['setting_key'],
              'setting_value': s['setting_value'],
            },
        ],
        ...planData,
      };
    });
    final manifest = <String, Object?>{
      'format_version': formatVersion,
      'application_version': appVersion ?? 'unknown',
      'exported_at': instant.toUtc().toIso8601String(),
      'export_local_date': today,
      'database_schema_version': AppDatabase.schemaVersion,
      'categories': snapshot.keys.toList(),
      'counts': {
        for (final entry in snapshot.entries) entry.key: entry.value.length,
      },
    };
    final archive = Archive()..addFile(_file('manifest.json', manifest));
    for (final entry in snapshot.entries) {
      archive.addFile(_file(entry.key, entry.value));
    }
    final bytes = ZipEncoder().encode(archive)!;
    if (bytes.length > maxArchiveBytes) {
      throw const FormatException('Backup exceeds 20 MB');
    }
    return bytes;
  }

  static ArchiveFile _file(String name, Object data) {
    final bytes = utf8.encode(jsonEncode(data));
    return ArchiveFile(name, bytes.length, bytes);
  }

  /// Validate the entire archive before touching the database. Replace only the
  /// allowlisted entities; other tables (including future notifications) survive.
  Future<void> restore(List<int> bytes, {DateTime? now}) async {
    final data = _parse(bytes);
    final restoredAt = now ?? DateTime.now();
    final yearStart = AppDatabase.dateKey(DateTime(restoredAt.year, 1, 1));
    final cutoff = _manager.completionCutoff(restoredAt);
    final sections = data['todo_sections.json']!;
    final todos = data['todos.json']!;
    // Older archives have no completion timestamp. Preserve their completed
    // To-Dos for the restore month rather than guessing their history.
    for (final row in todos) {
      if (row['is_completed'] == 1 && !row.containsKey('completed_at')) {
        row['completed_at'] = restoredAt.toUtc().toIso8601String();
      }
    }
    bool keepTodo(Map<String, Object?> row) =>
        row['is_completed'] == 0 ||
        (row['completed_at'] as String).compareTo(cutoff) >= 0;
    final calendar = data['calendar.json']!;
    bool keepCalendar(Map<String, Object?> row) =>
        row['is_permanent'] == 1 ||
        (row['recurrence_rule'] != null && row['recurrence_rule'] != 'none') ||
        (row['scheduled_date'] as String).compareTo(yearStart) >= 0;
    String? eventExpiry(Map<String, Object?> row) {
      if (row['source_type'] != 'calendar' ||
          row['is_permanent'] == 1 ||
          (row['recurrence_rule'] != null &&
              row['recurrence_rule'] != 'none')) {
        return null;
      }
      final year = DateTime.parse(row['scheduled_date'] as String).year;
      return AppDatabase.dateKey(DateTime(year + 1, 1, 1));
    }

    final overrides =
        data['calendar_overrides.json'] ?? <Map<String, Object?>>[];
    final habits = data['habits.json']!;
    final entries = data['habit_entries.json']!;
    final settings = data['settings.json']!;
    final plansData = {
      for (final table in planTables)
        table: data['$table.json'] ?? <Map<String, Object?>>[],
    };
    final sectionIds = {for (final row in sections) row['uuid'] as String};
    final habitIds = {for (final row in habits) row['uuid'] as String};
    final calendarIds = {for (final row in calendar) row['uuid'] as String};
    final overrideKeys = <String>{};
    for (final row in overrides) {
      if (!calendarIds.contains(row['series_uuid'])) {
        throw const FormatException('Unknown calendar series');
      }
      checkOverride(row, overrideKeys);
    }
    final allUuids = <String>{};
    void checkUuid(Object? value) {
      if (value is! String ||
          !Uuid.isValidUUID(fromString: value) ||
          !allUuids.add(value)) {
        throw const FormatException('Duplicate or invalid entity UUID');
      }
    }

    void checkTime(Object? value) {
      if (value is! String ||
          !value.endsWith('Z') ||
          DateTime.tryParse(value)?.toUtc().toIso8601String() != value) {
        throw const FormatException('Invalid UTC timestamp');
      }
    }

    void dates(Map<String, Object?> row) {
      checkTime(row['created_at']);
      checkTime(row['updated_at']);
    }

    void checkDate(Object? value) {
      if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
        throw const FormatException('Invalid date');
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null || AppDatabase.dateKey(parsed) != value) {
        throw const FormatException('Invalid date');
      }
    }

    for (final row in sections) {
      checkUuid(row['uuid']);
      dates(row);
      if (row['name'] is! String ||
          (row['name'] as String).trim().isEmpty ||
          row['display_order'] is! int) {
        throw const FormatException('Invalid section');
      }
    }
    for (final row in [...todos, ...calendar]) {
      checkUuid(row['uuid']);
      dates(row);
      if (row['title'] is! String ||
          (row['title'] as String).trim().isEmpty ||
          row['description'] is! String ||
          (row['description'] as String).trim().isEmpty ||
          ![0, 1].contains(row['is_completed']) ||
          ![0, 1].contains(row['is_permanent'])) {
        throw const FormatException('Invalid task');
      }
      if (row['completed_at'] != null) checkTime(row['completed_at']);
      if (row['source_type'] == 'todo' &&
          ((row['is_completed'] == 1) != (row['completed_at'] != null))) {
        throw const FormatException('Invalid To-Do completion date');
      }
      if (row['scheduled_date'] != null) checkDate(row['scheduled_date']);
      if (row['reminder_offsets'] != null) {
        validateOffsets(row['reminder_offsets']);
      }
      if (row['reminder_time'] != null &&
          (row['scheduled_date'] == null ||
              row['reminder_time'] is! String ||
              !RegExp(
                r'^([01][0-9]|2[0-3]):[0-5][0-9]$',
              ).hasMatch(row['reminder_time'] as String))) {
        throw const FormatException('Invalid reminder time');
      }
      if (row['expires_on'] != null) checkDate(row['expires_on']);
      if (row['recurrence_until'] != null) checkDate(row['recurrence_until']);
      if (row['recurrence_rule'] != null &&
          ![
            'none',
            'daily',
            'weekly',
            'monthly',
            'yearly',
          ].contains(row['recurrence_rule'])) {
        throw const FormatException('Invalid recurrence rule');
      }
      for (final field in ['event_start_time', 'event_end_time']) {
        if (row[field] != null &&
            (row[field] is! String ||
                !RegExp(
                  r'^([01][0-9]|2[0-3]):[0-5][0-9]$',
                ).hasMatch(row[field] as String))) {
          throw const FormatException('Invalid event time');
        }
      }
      if (row['event_end_time'] != null && row['event_start_time'] == null) {
        throw const FormatException('An event end time requires a start time');
      }
      if (row['source_type'] == 'todo' &&
          row['recurrence_rule'] != null &&
          row['recurrence_rule'] != 'none') {
        throw const FormatException('To-Dos cannot recur');
      }
      if (row['source_type'] == 'todo') {
        if (!todos.contains(row) ||
            row['is_permanent'] != 0 ||
            row['expires_on'] != null ||
            (row['section_uuid'] != null &&
                !sectionIds.contains(row['section_uuid']))) {
          throw const FormatException('Invalid To-Do relationship');
        }
      } else if (row['source_type'] == 'calendar') {
        if (!calendar.contains(row) ||
            row['scheduled_date'] == null ||
            row['section_uuid'] != null) {
          throw const FormatException('Invalid Calendar event');
        }
      } else {
        throw const FormatException('Invalid task source');
      }
    }
    for (final row in habits) {
      checkUuid(row['uuid']);
      dates(row);
      if (row['name'] is! String ||
          (row['name'] as String).trim().isEmpty ||
          ![
            'daily',
            'weekly',
            'monthly',
            'custom',
          ].contains(row['frequency']) ||
          row['frequency_value'] is! int ||
          (row['frequency_value'] as int) < 1 ||
          (row['frequency'] == 'custom' &&
              (row['frequency_value'] as int) > 365)) {
        throw const FormatException('Invalid habit');
      }
    }
    final checkins = <String>{};
    for (final row in entries) {
      checkUuid(row['uuid']);
      dates(row);
      checkDate(row['entry_date']);
      if (!habitIds.contains(row['habit_uuid']) ||
          !['complete', 'incomplete', 'skipped'].contains(row['status']) ||
          !checkins.add('${row['habit_uuid']}|${row['entry_date']}')) {
        throw const FormatException('Invalid habit entry or relationship');
      }
    }
    _validatePlans(plansData, allUuids);
    final settingKeys = <String>{};
    for (final row in settings) {
      if (row['setting_key'] is! String ||
          !_settings.contains(row['setting_key']) ||
          !settingKeys.add(row['setting_key'] as String) ||
          row['setting_value'] is! String ||
          (row['setting_key'] == 'week_start' &&
              !['monday', 'sunday'].contains(row['setting_value'])) ||
          (row['setting_key'] == 'user_name' &&
              (row['setting_value'] as String).trim().isEmpty) ||
          (row['setting_key'] == 'panel_opacity' &&
              !RegExp(
                r'^(100|[1-9]?[0-9])$',
              ).hasMatch(row['setting_value'] as String))) {
        throw const FormatException('Invalid setting');
      }
    }
    final db = await _manager.database;
    await db.transaction((txn) async {
      // Snapshot replacement is not synchronization. Tombstones for locally
      // removed records remain; imported live UUIDs clear conflicting tombstones.
      for (final (table, type) in [
        ('todo_items', 'todo_item'),
        ('todo_sections', 'todo_section'),
        ('habit_entries', 'habit_entry'),
        ('habits', 'habit'),
      ]) {
        final old = await txn.query(table, columns: ['uuid']);
        final incoming = switch (table) {
          'todo_items' => {
            ...todos.where(keepTodo).map((r) => r['uuid']),
            ...calendar.where(keepCalendar).map((r) => r['uuid']),
          },
          'todo_sections' => sections.map((r) => r['uuid']).toSet(),
          'habit_entries' => entries.map((r) => r['uuid']).toSet(),
          _ => habits.map((r) => r['uuid']).toSet(),
        };
        for (final row in old) {
          if (!incoming.contains(row['uuid'])) {
            await AppDatabase.tombstone(txn, type, row['uuid'] as String);
          }
        }
      }
      for (var i = 0; i < planTables.length; i++) {
        final table = planTables[i];
        final incoming = {for (final row in plansData[table]!) row['uuid']};
        for (final row in await txn.query(table, columns: ['uuid'])) {
          if (!incoming.contains(row['uuid'])) {
            await AppDatabase.tombstone(
              txn,
              planTypes[i],
              row['uuid'] as String,
            );
          }
        }
      }
      // Cascades remove dependents; all imported relations are inserted parent-first.
      await txn.delete('plans');
      for (final table in planTables.skip(1)) {
        await txn.delete(table);
      }
      await txn.delete('calendar_occurrence_overrides');
      await txn.delete('habit_entries');
      await txn.delete('habits');
      await txn.delete('todo_items');
      await txn.delete('todo_sections');
      for (final row in sections) {
        await txn.insert('todo_sections', row);
      }
      final sectionMap = {
        for (final r in await txn.query('todo_sections')) r['uuid']: r['id'],
      };
      for (final row in [...todos, ...calendar]) {
        if (row['source_type'] == 'todo' && !keepTodo(row)) continue;
        if (row['source_type'] == 'calendar' && !keepCalendar(row)) continue;
        await txn.insert('todo_items', {
          for (final key in [
            'uuid',
            'title',
            'description',
            'is_completed',
            'completed_at',
            'source_type',
            'scheduled_date',
            'reminder_time',
            'reminder_offsets',
            'recurrence_rule',
            'recurrence_until',
            'location',
            'event_start_time',
            'event_end_time',
            'is_permanent',
            'expires_on',
            'created_at',
            'updated_at',
          ])
            key: row[key],
          'expires_on': eventExpiry(row),
          'section_id': row['section_uuid'] == null
              ? null
              : sectionMap[row['section_uuid']],
          'recurrence_rule': row['recurrence_rule'] ?? 'none',
          'reminder_offsets': row['reminder_offsets'] ?? '[]',
        });
      }
      final seriesIds = {
        for (final row in await txn.query(
          'todo_items',
          columns: ['id', 'uuid'],
        ))
          row['uuid']: row['id'],
      };
      for (final row in overrides) {
        await txn.insert('calendar_occurrence_overrides', {
          for (final key in [
            'occurrence_date',
            'is_deleted',
            'title',
            'description',
            'location',
            'event_start_time',
            'event_end_time',
          ])
            key: row[key],
          'series_id': seriesIds[row['series_uuid']],
          'reminder_offsets': row['reminder_offsets'],
        });
      }
      for (final row in habits) {
        await txn.insert('habits', row);
      }
      final habitMap = {
        for (final r in await txn.query('habits')) r['uuid']: r['id'],
      };
      for (final row in entries) {
        await txn.insert('habit_entries', {
          for (final key in [
            'uuid',
            'entry_date',
            'status',
            'created_at',
            'updated_at',
          ])
            key: row[key],
          'habit_id': habitMap[row['habit_uuid']],
        });
      }
      for (final key in _settings) {
        await txn.delete(
          'app_settings',
          where: 'setting_key = ?',
          whereArgs: [key],
        );
      }
      for (final row in settings) {
        await txn.insert('app_settings', row);
      }
      for (final table in planTables) {
        for (final row in plansData[table]!) {
          await txn.insert(table, row);
        }
      }
      for (var i = 0; i < planTables.length; i++) {
        for (final row in plansData[planTables[i]]!) {
          await txn.delete(
            'deletion_tombstones',
            where: 'entity_type = ? AND entity_uuid = ?',
            whereArgs: [planTypes[i], row['uuid']],
          );
        }
      }
      for (final (type, rows) in [
        (
          'todo_item',
          [...todos.where(keepTodo), ...calendar.where(keepCalendar)],
        ),
        ('todo_section', sections),
        ('habit', habits),
        ('habit_entry', entries),
      ]) {
        for (final row in rows) {
          await txn.delete(
            'deletion_tombstones',
            where: 'entity_type = ? AND entity_uuid = ?',
            whereArgs: [type, row['uuid']],
          );
        }
      }
    });
    if (identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
  }

  static void _validatePlans(
    Map<String, List<Map<String, Object?>>> data,
    Set<String> allUuids,
  ) {
    final ids = <String, Set<String>>{};
    const fields = <String, Set<String>>{
      'plans': {
        'uuid',
        'title',
        'description',
        'start_date',
        'target_date',
        'display_order',
        'archived',
        'created_at',
        'updated_at',
      },
      'plan_tracks': {
        'uuid',
        'plan_uuid',
        'title',
        'description',
        'display_order',
        'created_at',
        'updated_at',
      },
      'plan_phases': {
        'uuid',
        'track_uuid',
        'title',
        'description',
        'start_date',
        'target_date',
        'display_order',
        'created_at',
        'updated_at',
      },
      'plan_tasks': {
        'uuid',
        'phase_uuid',
        'title',
        'description',
        'completed',
        'completed_at',
        'estimated_hours',
        'target_date',
        'display_order',
        'created_at',
        'updated_at',
      },
      'plan_milestones': {
        'uuid',
        'plan_uuid',
        'title',
        'description',
        'target_date',
        'completed',
        'completed_at',
        'display_order',
        'created_at',
        'updated_at',
      },
      'plan_resources': {
        'uuid',
        'plan_uuid',
        'track_uuid',
        'phase_uuid',
        'task_uuid',
        'title',
        'type',
        'url',
        'notes',
        'display_order',
        'created_at',
        'updated_at',
      },
    };
    bool validDate(Object? value) {
      if (value == null) return true;
      if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
        return false;
      }
      final date = DateTime.tryParse(value);
      return date != null && AppDatabase.dateKey(date) == value;
    }

    bool validUtc(Object? value) =>
        value is String &&
        value.endsWith('Z') &&
        DateTime.tryParse(value)?.toUtc().toIso8601String() == value;
    for (final table in planTables) {
      ids[table] = <String>{};
      for (final row in data[table]!) {
        final id = row['uuid'];
        if (id is! String ||
            !Uuid.isValidUUID(fromString: id) ||
            !allUuids.add(id) ||
            row.keys.length != fields[table]!.length ||
            !row.keys.toSet().containsAll(fields[table]!) ||
            row['title'] is! String ||
            (row['title'] as String).trim().isEmpty ||
            (row['title'] as String).length > 160 ||
            row['display_order'] is! int ||
            (row['display_order'] as int) < 0 ||
            !validUtc(row['created_at']) ||
            !validUtc(row['updated_at'])) {
          throw FormatException('Invalid $table backup record');
        }
        ids[table]!.add(id);
        for (final field in ['description', 'notes']) {
          if (row.containsKey(field) && row[field] is! String) {
            throw FormatException('Invalid $table $field');
          }
        }
        for (final field in ['start_date', 'target_date']) {
          if (row.containsKey(field) && !validDate(row[field])) {
            throw FormatException('Invalid $table $field');
          }
        }
        if (table == 'plans' && ![0, 1].contains(row['archived'])) {
          throw const FormatException('Invalid archive state');
        }
        if (table == 'plan_tasks' || table == 'plan_milestones') {
          if (![0, 1].contains(row['completed']) ||
              (row['completed_at'] != null && !validUtc(row['completed_at'])) ||
              (row['completed'] == 0 && row['completed_at'] != null)) {
            throw FormatException('Invalid $table completion');
          }
        }
        if (table == 'plan_tasks' &&
            row['estimated_hours'] != null &&
            (row['estimated_hours'] is! num ||
                !(row['estimated_hours'] as num).isFinite ||
                (row['estimated_hours'] as num) < 0 ||
                (row['estimated_hours'] as num) > 10000)) {
          throw const FormatException('Invalid estimated effort');
        }
        if (table == 'plan_resources' &&
            (![
                  'website',
                  'youtube',
                  'github',
                  'book',
                  'course',
                  'text',
                ].contains(row['type']) ||
                (row['url'] != null &&
                    (row['url'] is! String ||
                        !['http', 'https'].contains(
                          Uri.tryParse(row['url'] as String)?.scheme,
                        ) ||
                        Uri.tryParse(row['url'] as String)?.host.isEmpty !=
                            false)))) {
          throw const FormatException('Invalid plan resource');
        }
      }
    }
    for (final (table, parent, field) in [
      ('plan_tracks', 'plans', 'plan_uuid'),
      ('plan_phases', 'plan_tracks', 'track_uuid'),
      ('plan_tasks', 'plan_phases', 'phase_uuid'),
      ('plan_milestones', 'plans', 'plan_uuid'),
    ]) {
      for (final row in data[table]!) {
        if (!ids[parent]!.contains(row[field])) {
          throw FormatException('Invalid $table relationship');
        }
      }
    }
    for (final row in data['plan_resources']!) {
      var parents = 0;
      for (final (field, table) in [
        ('plan_uuid', 'plans'),
        ('track_uuid', 'plan_tracks'),
        ('phase_uuid', 'plan_phases'),
        ('task_uuid', 'plan_tasks'),
      ]) {
        if (row[field] != null) {
          if (!ids[table]!.contains(row[field])) {
            throw const FormatException('Invalid resource parent');
          }
          parents++;
        }
      }
      if (parents != 1) {
        throw const FormatException('Invalid resource ownership');
      }
    }
  }

  static Map<String, List<Map<String, Object?>>> _parse(List<int> bytes) {
    if (bytes.length > maxArchiveBytes) {
      throw const FormatException('Backup exceeds 20 MB');
    }
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      if (archive.length < files.length - 7 || archive.length > files.length) {
        throw const FormatException('Unexpected archive entries');
      }
      var total = 0;
      final names = <String>{};
      for (final file in archive) {
        if (!file.isFile ||
            !files.contains(file.name) ||
            !names.add(file.name) ||
            file.size < 0 ||
            file.size > maxExpandedBytes) {
          throw const FormatException('Invalid archive entry');
        }
        total += file.size;
        if (total > maxExpandedBytes) {
          throw const FormatException('Backup expands beyond 50 MB');
        }
      }
      // Only decompress after checking every advertised size and filename.
      // CRC verification rejects corrupt members before parsing JSON.
      final verified = ZipDecoder().decodeBytes(bytes, verify: true);
      final decoded = <String, Object?>{};
      for (final file in verified) {
        final content = file.content as List<int>;
        if (content.length != file.size) {
          throw const FormatException('Invalid entry size');
        }
        decoded[file.name] = jsonDecode(utf8.decode(content));
      }
      final manifest = decoded['manifest.json'];
      if (manifest is! Map ||
          ![
            1,
            2,
            3,
            4,
            5,
            6,
            formatVersion,
          ].contains(manifest['format_version'])) {
        throw const FormatException('Unsupported backup format version');
      }
      if (manifest['application_version'] is! String ||
          manifest['database_schema_version'] is! int ||
          manifest['exported_at'] is! String ||
          DateTime.tryParse(manifest['exported_at'] as String)?.isUtc != true ||
          manifest['export_local_date'] is! String ||
          !RegExp(
            r'^\d{4}-\d{2}-\d{2}$',
          ).hasMatch(manifest['export_local_date'] as String) ||
          DateTime.tryParse(manifest['export_local_date'] as String) == null ||
          AppDatabase.dateKey(
                DateTime.parse(manifest['export_local_date'] as String),
              ) !=
              manifest['export_local_date'] ||
          manifest['categories'] is! List ||
          manifest['counts'] is! Map) {
        throw const FormatException('Invalid manifest');
      }
      final version = manifest['format_version'] as int;
      if (version >= 6) {
        for (final name in ['todos.json', 'calendar.json']) {
          final rows = decoded[name];
          if (rows is! List ||
              rows.any(
                (row) => row is! Map || !row.containsKey('completed_at'),
              )) {
            throw const FormatException('Missing completion date');
          }
        }
      }
      final expected = files
          .where(
            (name) =>
                (version >= 5 || !name.startsWith('plan')) &&
                (version >= 4 || name != 'calendar_overrides.json'),
          )
          .toList();
      if (decoded.length != expected.length ||
          !decoded.keys.toSet().containsAll(expected)) {
        throw const FormatException('Missing backup file');
      }
      final counts = manifest['counts'] as Map;
      final categories = manifest['categories'] as List;
      if (categories.length != expected.length - 1 ||
          categories.toSet().length != categories.length ||
          !categories.toSet().containsAll(expected.skip(1))) {
        throw const FormatException('Invalid categories');
      }
      final result = <String, List<Map<String, Object?>>>{};
      for (final name in expected.skip(1)) {
        final list = decoded[name];
        if (list is! List ||
            counts[name] != list.length ||
            list.any((v) => v is! Map<String, dynamic>)) {
          throw const FormatException('Invalid backup records or counts');
        }
        result[name] = [
          for (final item in list) Map<String, Object?>.from(item as Map),
        ];
      }
      return result;
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Invalid or corrupted .notibak archive: $e');
    }
  }
}
