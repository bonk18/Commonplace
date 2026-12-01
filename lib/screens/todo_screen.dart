import 'package:material_ui/material_ui.dart';

import '../models/todo_item.dart';
import '../models/todo_section.dart';
import '../services/todo_database.dart';
import '../services/todo_sections.dart';
import '../widgets/app_shell.dart';
import '../widgets/todo_task_dialog.dart';

class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key, this.todoDatabase, this.sections});

  final TodoDatabase? todoDatabase;
  final TodoSections? sections;

  static const routeName = '/todo';

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> with WidgetsBindingObserver {
  late final TodoDatabase _todoDatabase =
      widget.todoDatabase ?? TodoDatabase.instance;
  late final TodoSections _todoSections = widget.sections ?? TodoSections();
  final List<TodoItem> _tasks = <TodoItem>[];
  final List<TodoSection> _sections = <TodoSection>[];
  final Set<int> _collapsedSections = <int>{};
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTasks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadTasks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadTasks() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final tasks = await _todoDatabase.getTasks();
      final sections = await _todoSections.getSections();
      if (!mounted) {
        return;
      }

      setState(() {
        _tasks
          ..clear()
          ..addAll(tasks);
        _sections
          ..clear()
          ..addAll(sections);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load tasks.';
      });
    }
  }

  Future<void> _showTaskDialog({TodoItem? task}) async {
    final saved = await showTodoTaskDialog(
      context,
      task: task,
      initialSections: _sections,
      onSave: (updatedTask) async {
        if (task == null) {
          await _todoDatabase.insertTask(updatedTask);
        } else {
          await _todoDatabase.updateTask(updatedTask);
        }
      },
    );
    if (saved == true) await _loadTasks();
  }

  Future<void> _toggleTaskCompletion(TodoItem task, bool? value) async {
    await _todoDatabase.updateTask(task.copyWith(isCompleted: value ?? false));
    await _loadTasks();
  }

  Future<void> _deleteTask(TodoItem task) async {
    if (task.id == null) {
      return;
    }

    await _todoDatabase.deleteTask(task.id!);
    await _loadTasks();
  }

  @override
  Widget build(BuildContext context) {
    final completedCount = _tasks.where((task) => task.isCompleted).length;
    final pendingCount = _tasks.length - completedCount;
    final pendingTasks = _tasks.where((task) => !task.isCompleted).toList();
    final entries = <Object>[
      if (pendingTasks.any((task) => task.sectionId == null)) 'No section',
      if (!_collapsedSections.contains(0))
        ...pendingTasks.where((task) => task.sectionId == null),
      for (final section in _sections) ...[
        section,
        if (!_collapsedSections.contains(section.id))
          ...pendingTasks.where((task) => task.sectionId == section.id),
      ],
    ];

    return AppShell(
      title: 'Todo',
      selectedIndex: 3,
      onCreateTodo: () => _showTaskDialog(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _errorMessage!,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _loadTasks,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$pendingCount pending · $completedCount completed',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: entries.isEmpty
                      ? Center(
                          child: Text(
                            _tasks.isEmpty
                                ? 'No tasks yet. Use the center + to add one.'
                                : 'All caught up',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          itemCount: entries.length,
                          separatorBuilder: (_, index) => SizedBox(
                            height: entries[index + 1] is TodoItem ? 4 : 24,
                          ),
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            if (entry is TodoSection || entry is String) {
                              final sectionId = entry is TodoSection
                                  ? entry.id
                                  : 0;
                              final collapsed = _collapsedSections.contains(
                                sectionId,
                              );
                              final sectionCount = pendingTasks
                                  .where(
                                    (task) =>
                                        task.sectionId ==
                                        (sectionId == 0 ? null : sectionId),
                                  )
                                  .length;
                              return Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(() {
                                    if (collapsed) {
                                      _collapsedSections.remove(sectionId);
                                    } else {
                                      _collapsedSections.add(sectionId);
                                    }
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      8,
                                      4,
                                      8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  entry is TodoSection
                                                      ? entry.name
                                                      : entry as String,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                        fontSize: 20,
                                                        color: Theme.of(
                                                          context,
                                                        ).colorScheme.primary,
                                                      ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '$sectionCount',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          collapsed
                                              ? Icons.keyboard_arrow_down
                                              : Icons.keyboard_arrow_up,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }
                            final task = entry as TodoItem;
                            final scheduledDay = task.scheduledDate;
                            final now = DateTime.now();
                            final overdue =
                                scheduledDay != null &&
                                DateTime(
                                  scheduledDay.year,
                                  scheduledDay.month,
                                  scheduledDay.day,
                                ).isBefore(
                                  DateTime(now.year, now.month, now.day),
                                );
                            final titleStyle = Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontSize: 17,
                                  decoration: task.isCompleted
                                      ? TextDecoration.lineThrough
                                      : TextDecoration.none,
                                  color: task.isCompleted
                                      ? Theme.of(context).colorScheme.outline
                                      : null,
                                );
                            return Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x660F1215),
                                    offset: Offset(5, 5),
                                    blurRadius: 10,
                                  ),
                                  BoxShadow(
                                    color: Color(0x1A53595F),
                                    offset: Offset(-5, -5),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Checkbox(
                                      visualDensity: VisualDensity.compact,
                                      shape: const CircleBorder(),
                                      value: task.isCompleted,
                                      onChanged: (value) =>
                                          _toggleTaskCompletion(task, value),
                                    ),
                                    Expanded(
                                      child: InkWell(
                                        onTap: () =>
                                            _showTaskDialog(task: task),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      task.title,
                                                      style: titleStyle,
                                                    ),
                                                  ),
                                                  if (task.isCalendarEntry)
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 4,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .secondaryContainer,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              999,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        'C',
                                                        style: Theme.of(
                                                          context,
                                                        ).textTheme.labelMedium,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              if (scheduledDay != null) ...[
                                                const SizedBox(height: 4),
                                                Row(
                                                  children: [
                                                    Icon(
                                                      Icons.event_outlined,
                                                      size: 14,
                                                      color: overdue
                                                          ? Theme.of(context)
                                                                .colorScheme
                                                                .secondary
                                                          : Theme.of(context)
                                                                .colorScheme
                                                                .onSurfaceVariant,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Flexible(
                                                      child: Text(
                                                        '${_formatDate(scheduledDay)}${task.reminderTime == null ? '' : ' · ${TimeOfDay(hour: int.parse(task.reminderTime!.substring(0, 2)), minute: int.parse(task.reminderTime!.substring(3, 5))).format(context)}'}',
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .bodySmall
                                                            ?.copyWith(
                                                              color: overdue
                                                                  ? Theme.of(
                                                                          context,
                                                                        )
                                                                        .colorScheme
                                                                        .secondary
                                                                  : Theme.of(
                                                                          context,
                                                                        )
                                                                        .colorScheme
                                                                        .onSurfaceVariant,
                                                            ),
                                                      ),
                                                    ),
                                                    if (task.recurrenceRule !=
                                                        'none') ...[
                                                      const SizedBox(width: 4),
                                                      Icon(
                                                        Icons.repeat,
                                                        size: 14,
                                                        color: overdue
                                                            ? Theme.of(context)
                                                                  .colorScheme
                                                                  .secondary
                                                            : Theme.of(context)
                                                                  .colorScheme
                                                                  .onSurfaceVariant,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      tooltip: 'Task options',
                                      child: const SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: Padding(
                                            padding: EdgeInsets.only(right: 8),
                                            child: Icon(
                                              Icons.more_vert,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ),
                                      onSelected: (value) {
                                        if (value == 'edit') {
                                          _showTaskDialog(task: task);
                                        } else if (value == 'delete') {
                                          _deleteTask(task);
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.edit_outlined,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                              ),
                                              const SizedBox(width: 12),
                                              Text(
                                                'Edit',
                                                style: TextStyle(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.delete_outline,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.secondary,
                                              ),
                                              const SizedBox(width: 12),
                                              Text(
                                                'Delete',
                                                style: TextStyle(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.secondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  String _formatDate(DateTime date) {
    const monthLabels = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${date.day} ${monthLabels[date.month - 1]}${date.year == DateTime.now().year ? '' : ' ${date.year}'}';
  }
}
