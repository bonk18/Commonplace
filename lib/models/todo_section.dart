import 'todo_item.dart';

class TodoSection {
  const TodoSection({
    required this.id,
    required this.uuid,
    required this.name,
    required this.displayOrder,
    required this.createdAt,
    required this.updatedAt,
  });
  final int id;
  final String uuid;
  final String name;
  final int displayOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory TodoSection.fromMap(Map<String, Object?> row) => TodoSection(
    id: row['id'] as int,
    uuid: row['uuid'] as String,
    name: row['name'] as String,
    displayOrder: row['display_order'] as int,
    createdAt: DateTime.parse(row['created_at'] as String),
    updatedAt: DateTime.parse(row['updated_at'] as String),
  );
}

class TodoGroup {
  const TodoGroup(this.section, this.items);
  final TodoSection? section; // null means uncategorized
  final List<TodoItem> items;
}
