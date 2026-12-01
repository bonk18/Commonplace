import 'package:sqflite/sqflite.dart';

import '../models/habit.dart';
import 'app_database.dart';

class HabitDatabase {
  HabitDatabase({AppDatabase? manager})
    : _manager = manager ?? AppDatabase.instance;
  static final instance = HabitDatabase();
  final AppDatabase _manager;
  Future<Database> get database => _manager.database;

  Future<List<Habit>> getHabits() async {
    final rows = await (await database).query('habits', orderBy: 'id ASC');
    return rows.map(Habit.fromMap).toList();
  }

  Future<int> createHabit(
    String name,
    HabitFrequency frequency,
    int value,
  ) async {
    if (name.trim().isEmpty ||
        value < 1 ||
        (frequency == HabitFrequency.custom && value > 365)) {
      throw ArgumentError('Invalid habit name or frequency');
    }
    final now = AppDatabase.utcNow();
    return (await database).insert('habits', {
      'uuid': AppDatabase.uuid.v4(),
      'name': name.trim(),
      'frequency': frequency.name,
      'frequency_value': frequency == HabitFrequency.custom ? value : 1,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> deleteHabit(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'habits',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      final entries = await txn.query(
        'habit_entries',
        columns: ['uuid'],
        where: 'habit_id = ?',
        whereArgs: [id],
      );
      for (final entry in entries) {
        await AppDatabase.tombstone(
          txn,
          'habit_entry',
          entry['uuid'] as String,
        );
      }
      await AppDatabase.tombstone(txn, 'habit', rows.first['uuid'] as String);
      await txn.delete(
        'habits',
        where: 'id = ?',
        whereArgs: [id],
      ); // FK cascade removes entries
    });
  }

  Future<HabitDayStatus?> getStatus(int id, DateTime date) async {
    final rows = await (await database).query(
      'habit_entries',
      where: 'habit_id = ? AND entry_date = ?',
      whereArgs: [id, AppDatabase.dateKey(date)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return HabitDayStatus.values.byName(rows.first['status'] as String);
  }

  Future<Map<int, Map<DateTime, HabitDayStatus?>>> getWeekStatuses(
    DateTime start,
  ) async {
    final rows = await (await database).query(
      'habit_entries',
      columns: ['habit_id', 'entry_date', 'status'],
      where: 'entry_date >= ? AND entry_date < ?',
      whereArgs: [
        AppDatabase.dateKey(start),
        AppDatabase.dateKey(DateTime(start.year, start.month, start.day + 7)),
      ],
    );
    final statuses = <int, Map<DateTime, HabitDayStatus?>>{};
    for (final row in rows) {
      statuses.putIfAbsent(row['habit_id'] as int, () => {})[DateTime.parse(
        row['entry_date'] as String,
      )] = HabitDayStatus.values.byName(
        row['status'] as String,
      );
    }
    return statuses;
  }

  Future<void> setStatus(int id, DateTime date, HabitDayStatus status) async {
    final db = await database;
    final key = AppDatabase.dateKey(date);
    await db.transaction((txn) async {
      final rows = await txn.query(
        'habit_entries',
        where: 'habit_id = ? AND entry_date = ?',
        whereArgs: [id, key],
        limit: 1,
      );
      final now = AppDatabase.utcNow();
      if (rows.isEmpty) {
        await txn.insert('habit_entries', {
          'habit_id': id,
          'entry_date': key,
          'status': status.name,
          'uuid': AppDatabase.uuid.v4(),
          'created_at': now,
          'updated_at': now,
        });
      } else if (rows.first['status'] != status.name) {
        await txn.update(
          'habit_entries',
          {'status': status.name, 'updated_at': now},
          where: 'habit_id = ? AND entry_date = ?',
          whereArgs: [id, key],
        );
      }
    });
  }

  Future<double> completionRate(int id) async {
    final db = await database;
    final habitRows = await db.query(
      'habits',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (habitRows.isEmpty) return 0;
    final habit = Habit.fromMap(habitRows.first);
    final now = DateTime.now();
    final elapsedDays =
        DateTime(
          now.year,
          now.month,
          now.day,
        ).difference(habit.createdAt.toLocal()).inDays +
        1;
    final target = switch (habit.frequency) {
      HabitFrequency.daily => elapsedDays,
      HabitFrequency.weekly => (elapsedDays / 7).ceil(),
      HabitFrequency.monthly =>
        (now.year - habit.createdAt.toLocal().year) * 12 +
            now.month -
            habit.createdAt.toLocal().month +
            1,
      HabitFrequency.custom => (elapsedDays / habit.frequencyValue).ceil(),
    };
    final rows = await db.rawQuery(
      "SELECT status, COUNT(*) AS count FROM habit_entries WHERE habit_id = ? AND entry_date <= ? AND status != 'skipped' GROUP BY status",
      [id, AppDatabase.dateKey(now)],
    );
    var complete = 0;
    var incomplete = 0;
    for (final row in rows) {
      if (row['status'] == HabitDayStatus.complete.name) {
        complete = row['count'] as int;
      }
      if (row['status'] == HabitDayStatus.incomplete.name) {
        incomplete = row['count'] as int;
      }
    }
    final denominator = target > complete + incomplete
        ? target
        : complete + incomplete;
    return denominator <= 0
        ? 0
        : (complete * 100 / denominator).clamp(0, 100).toDouble();
  }

  Future<Map<DateTime, HabitDayStatus>> getEntries(
    int id,
    DateTime from,
    DateTime to,
  ) async {
    final rows = await (await database).query(
      'habit_entries',
      where: 'habit_id = ? AND entry_date >= ? AND entry_date <= ?',
      whereArgs: [id, AppDatabase.dateKey(from), AppDatabase.dateKey(to)],
    );
    return {
      for (final row in rows)
        DateTime.parse(row['entry_date'] as String): HabitDayStatus.values
            .byName(row['status'] as String),
    };
  }

  Future<bool> isSundayStart() async =>
      (await _setting('week_start')) == 'sunday';
  Future<void> setSundayStart(bool value) =>
      _setSetting('week_start', value ? 'sunday' : 'monday');
  Future<String> getUserName() async => await _setting('user_name') ?? 'Atlas';
  Future<void> setUserName(String name) async {
    if (name.trim().isEmpty) throw ArgumentError('Name cannot be empty');
    await _setSetting('user_name', name.trim());
  }

  Future<String?> _setting(String key) async {
    final rows = await (await database).query(
      'app_settings',
      where: 'setting_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['setting_value'] as String;
  }

  Future<void> _setSetting(String key, String value) async {
    await (await database).insert('app_settings', {
      'setting_key': key,
      'setting_value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
