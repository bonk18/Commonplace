import 'package:material_ui/material_ui.dart';

import '../services/todo_database.dart';
import 'todo_task_dialog.dart';

Future<void> showCreateTodoDialog(BuildContext context) async {
  await showTodoTaskDialog(
    context,
    onSave: (task) async {
      await TodoDatabase.instance.insertTask(task);
    },
  );
}
