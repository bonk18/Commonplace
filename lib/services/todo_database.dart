import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/todo_item.dart';
import 'app_database.dart';
import 'reminder_service.dart';

class TodoDatabase {
  TodoDatabase({AppDatabase? manager})
    : _manager = manager ?? AppDatabase.instance;
  static final instance = TodoDatabase();
  final AppDatabase _manager;
  Future<Database> get database => _manager.database;

  Future<List<TodoItem>> getTasks() async {
    final db = await database;
    await _manager.expireCalendarEntries(db);
    final rows = await db.query(
      'todo_items',
      where: 'source_type = ?',
      whereArgs: [TaskSource.todo.name],
      orderBy:
          'is_completed ASC, scheduled_date IS NULL ASC, scheduled_date ASC, id DESC',
    );
    return rows.map(TodoItem.fromMap).toList();
  }

  Future<List<TodoItem>> getTasksForDate(DateTime date) async {
    final db = await database;
    await _manager.expireCalendarEntries(db);
    final key = AppDatabase.dateKey(date);
    final rows = await db.query(
      'todo_items',
      where:
          '(scheduled_date = ? AND (recurrence_rule = ? OR recurrence_rule IS NULL)) OR (source_type = ? AND recurrence_rule != ? AND scheduled_date <= ?)',
      whereArgs: [key, 'none', 'calendar', 'none', key],
      orderBy: 'is_completed ASC, id DESC',
    );
    final day = DateTime(date.year, date.month, date.day);
    final overrides = {
      for (final row in await db.query(
        'calendar_occurrence_overrides',
        where: 'occurrence_date = ?',
        whereArgs: [key],
      ))
        row['series_id'] as int: row,
    };
    final tasks = <TodoItem>[];
    for (final row in rows) {
      final task = TodoItem.fromMap(row);
      if (task.recurrenceRule == 'none' || task.recurrenceRule.isEmpty) {
        if (task.scheduledDate != null &&
            AppDatabase.dateKey(task.scheduledDate!) == key) {
          tasks.add(task);
        }
      } else if (task.sourceType == TaskSource.calendar &&
          _occursOn(task, day)) {
        final override = overrides[task.id];
        if (override?['is_deleted'] == 1) continue;
        if (override == null) {
          tasks.add(task.copyWith(occurrenceDate: day));
        } else {
          tasks.add(
            TodoItem.fromMap({
              ...task.toMap(),
              'occurrence_date': key,
              for (final field in [
                'title',
                'description',
                'location',
                'event_start_time',
                'event_end_time',
              ])
                field: override[field],
              'reminder_offsets':
                  override['reminder_offsets'] ??
                  task.toMap()['reminder_offsets'],
            }),
          );
        }
      }
    }
    return tasks;
  }

  Future<void> saveOccurrence(TodoItem item, DateTime date) async {
    if (item.id == null || item.recurrenceRule == 'none') {
      throw ArgumentError('Not a recurring occurrence');
    }
    final db = await database;
    await db.insert('calendar_occurrence_overrides', {
      'series_id': item.id,
      'occurrence_date': AppDatabase.dateKey(date),
      'is_deleted': 0,
      'title': item.title,
      'description': item.description,
      'location': item.location,
      'event_start_time': item.eventStartTime,
      'event_end_time': item.eventEndTime,
      'reminder_offsets': jsonEncode(item.reminderOffsets),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
  }

  Future<void> deleteOccurrence(int seriesId, DateTime date) async {
    final db = await database;
    await db.insert('calendar_occurrence_overrides', {
      'series_id': seriesId,
      'occurrence_date': AppDatabase.dateKey(date),
      'is_deleted': 1,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
  }

  Future<List<TodoItem>> searchCalendar(String query) async {
    final db = await database;
    final value = '%${query.trim()}%';
    final rows = await db.query(
      'todo_items',
      where:
          "source_type = 'calendar' AND (title LIKE ? OR description LIKE ? OR location LIKE ?)",
      whereArgs: [value, value, value],
      orderBy: 'scheduled_date ASC, id ASC',
      limit: 200,
    );
    return rows.map(TodoItem.fromMap).toList();
  }

  bool _occursOn(TodoItem task, DateTime day) {
    final start = task.scheduledDate;
    if (start == null ||
        day.isBefore(DateTime(start.year, start.month, start.day))) {
      return false;
    }
    final until = task.recurrenceUntil;
    if (until != null &&
        day.isAfter(DateTime(until.year, until.month, until.day))) {
      return false;
    }
    final days = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    return switch (task.recurrenceRule) {
      'daily' => true,
      'weekly' => days % 7 == 0,
      'monthly' => day.day == start.day,
      'yearly' => day.month == start.month && day.day == start.day,
      _ => false,
    };
  }

  Future<int> insertTask(TodoItem task) async {
    _validate(task);
    final db = await database;
    await _manager.expireCalendarEntries(db);
    final now = AppDatabase.utcNow();
    final id = await db.insert('todo_items', {
      ...task.toMap(),
      'expires_on': _calendarExpiry(task),
      'uuid': task.uuid ?? AppDatabase.uuid.v4(),
      'created_at': now,
      'updated_at': now,
      'completed_at': task.sourceType == TaskSource.todo && task.isCompleted
          ? now
          : null,
    });
    if (identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
    return id;
  }

  Future<int> updateTask(TodoItem task) async {
    if (task.id == null) throw ArgumentError('Task id is required');
    _validate(task);
    final db = await database;
    await _manager.expireCalendarEntries(db);
    final updated = await db.transaction((txn) async {
      final existing = await txn.query(
        'todo_items',
        where: 'id = ?',
        whereArgs: [task.id],
        limit: 1,
      );
      if (existing.isEmpty) return 0;
      final old = existing.first;
      final now = AppDatabase.utcNow();
      return txn.update(
        'todo_items',
        {
          ...task.toMap(),
          'expires_on': _calendarExpiry(task),
          'uuid': old['uuid'],
          'section_id': task.sourceType == TaskSource.todo
              ? task.sectionId
              : null,
          'created_at': old['created_at'],
          'updated_at': now,
          'completed_at': task.sourceType == TaskSource.todo && task.isCompleted
              ? old['source_type'] == 'todo' && old['is_completed'] == 1
                    ? old['completed_at'] ?? now
                    : now
              : null,
        },
        where: 'id = ?',
        whereArgs: [task.id],
      );
    });
    if (updated > 0 && identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
    return updated;
  }

  Future<int> deleteTask(int id) async {
    final db = await database;
    await _manager.expireCalendarEntries(db);
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query(
        'todo_items',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return 0;
      await AppDatabase.tombstone(
        txn,
        'todo_item',
        rows.first['uuid'] as String,
      );
      return txn.delete('todo_items', where: 'id = ?', whereArgs: [id]);
    });
    if (deleted > 0 && identical(_manager, AppDatabase.instance)) {
      await ReminderService.instance.reconcile();
    }
    return deleted;
  }

  String? _calendarExpiry(TodoItem task) {
    if (task.sourceType != TaskSource.calendar ||
        task.isPermanent ||
        task.recurrenceRule != 'none') {
      return null;
    }
    return AppDatabase.dateKey(DateTime(task.scheduledDate!.year + 1, 1, 1));
  }

  void _validate(TodoItem task) {
    if (task.title.trim().isEmpty || task.description.trim().isEmpty) {
      throw ArgumentError('Title and description are required');
    }
    if (task.reminderOffsets.length > 5 ||
        task.reminderOffsets.toSet().length != task.reminderOffsets.length ||
        task.reminderOffsets.any((offset) => offset < 0 || offset > 10080)) {
      throw ArgumentError('Invalid reminder offsets');
    }
    if (task.sourceType == TaskSource.todo && task.recurrenceRule != 'none') {
      throw ArgumentError('Only calendar entries can recur');
    }
    if (![
      'none',
      'daily',
      'weekly',
      'monthly',
      'yearly',
    ].contains(task.recurrenceRule)) {
      throw ArgumentError('Invalid recurrence rule');
    }
    if (task.eventEndTime != null && task.eventStartTime == null) {
      throw ArgumentError('An event end time requires a start time');
    }
    for (final time in [task.eventStartTime, task.eventEndTime]) {
      if (time != null &&
          !RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(time)) {
        throw ArgumentError('Invalid event time');
      }
    }
    if (task.reminderTime != null &&
        (task.scheduledDate == null ||
            !RegExp(
              r'^([01][0-9]|2[0-3]):[0-5][0-9]$',
            ).hasMatch(task.reminderTime!))) {
      throw ArgumentError('Reminders require a date and a valid local time');
    }
    if (task.sourceType == TaskSource.calendar && task.scheduledDate == null) {
      throw ArgumentError('Calendar events need a scheduled date');
    }
    if (task.sourceType == TaskSource.calendar && task.sectionId != null) {
      throw ArgumentError('Calendar events cannot belong to To-Do sections');
    }
  }
}
