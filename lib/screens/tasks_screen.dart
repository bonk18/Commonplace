import 'package:material_ui/material_ui.dart';

import 'placeholder_screen.dart';

class TasksScreen extends StatelessWidget {
  const TasksScreen({super.key});

  static const routeName = '/tasks';

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      title: 'Tasks',
      message:
          'Tasks page placeholder. Prioritized notifications will appear here later.',
    );
  }
}
