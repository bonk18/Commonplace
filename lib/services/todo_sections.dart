import '../models/todo_section.dart';
import 'app_database.dart';
import 'todo_database.dart';

class TodoSections {
  TodoSections({AppDatabase? manager})
    : _manager = manager ?? AppDatabase.instance;
  final AppDatabase _manager;
  Future<List<TodoSection>> getSections() async {
    final rows = await (await _manager.database).query(
      'todo_sections',
      orderBy: 'display_order ASC, id ASC',
    );
    return rows.map(TodoSection.fromMap).toList();
  }

  Future<int> create(String name, {int? displayOrder}) async {
    if (name.trim().isEmpty) throw ArgumentError('Section name is required');
    final db = await _manager.database;
    final order =
        displayOrder ??
        ((await db.rawQuery(
              'SELECT COALESCE(MAX(display_order), -1) + 1 AS next FROM todo_sections',
            )).first['next']
            as int);
    final now = AppDatabase.utcNow();
    return db.insert('todo_sections', {
      'uuid': AppDatabase.uuid.v4(),
      'name': name.trim(),
      'display_order': order,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> rename(int id, String name) async {
    if (name.trim().isEmpty) throw ArgumentError('Section name is required');
    await (await _manager.database).update(
      'todo_sections',
      {'name': name.trim(), 'updated_at': AppDatabase.utcNow()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> reorder(List<int> ids) async {
    final db = await _manager.database;
    await db.transaction((txn) async {
      final rows = await txn.query('todo_sections', columns: ['id']);
      final existing = rows.map((row) => row['id'] as int).toSet();
      if (ids.length != existing.length ||
          ids.toSet().length != ids.length ||
          !ids.toSet().containsAll(existing)) {
        throw ArgumentError('Reorder must include each section exactly once');
      }
      final now = AppDatabase.utcNow();
      for (var i = 0; i < ids.length; i++) {
        await txn.update(
          'todo_sections',
          {'display_order': i, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [ids[i]],
        );
      }
    });
  }

  Future<void> assignTask(int taskId, int? sectionId) async {
    final db = await _manager.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'todo_items',
        columns: ['source_type', 'section_id'],
        where: 'id = ?',
        whereArgs: [taskId],
      );
      if (rows.isEmpty || rows.first['source_type'] != 'todo') {
        throw ArgumentError('Only To-Do items can have sections');
      }
      if (sectionId != null &&
          (await txn.query(
            'todo_sections',
            where: 'id = ?',
            whereArgs: [sectionId],
          )).isEmpty) {
        throw ArgumentError('Unknown section');
      }
      if (rows.first['section_id'] == sectionId) return;
      await txn.update(
        'todo_items',
        {'section_id': sectionId, 'updated_at': AppDatabase.utcNow()},
        where: 'id = ?',
        whereArgs: [taskId],
      );
    });
  }

  Future<void> delete(int id) async {
    final db = await _manager.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'todo_sections',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      await txn.update(
        'todo_items',
        {'section_id': null, 'updated_at': AppDatabase.utcNow()},
        where: 'section_id = ?',
        whereArgs: [id],
      );
      await AppDatabase.tombstone(
        txn,
        'todo_section',
        rows.first['uuid'] as String,
      );
      await txn.delete('todo_sections', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<TodoGroup>> getGroupedTasks() async {
    final sections = await getSections();
    final tasks = await TodoDatabase(manager: _manager).getTasks();
    return [
      TodoGroup(null, tasks.where((task) => task.sectionId == null).toList()),
      for (final section in sections)
        TodoGroup(
          section,
          tasks.where((task) => task.sectionId == section.id).toList(),
        ),
    ];
  }
}
