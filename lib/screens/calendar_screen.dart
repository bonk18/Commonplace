import 'package:material_ui/material_ui.dart';

import '../models/todo_item.dart';
import '../services/todo_database.dart';
import '../services/app_database.dart';
import '../services/plan_store.dart';
import 'plan_detail_screen.dart';
import '../services/reminder_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/todo_task_dialog.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, this.todoDatabase, this.planStore});

  final TodoDatabase? todoDatabase;
  final PlanStore? planStore;

  static const routeName = '/calendar';

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with WidgetsBindingObserver {
  static const List<String> _weekdayLabels = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
  static const List<String> _monthLabels = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  late final TodoDatabase _todoDatabase =
      widget.todoDatabase ?? TodoDatabase.instance;
  late final PlanStore _planStore = widget.planStore ?? PlanStore();
  late DateTime _currentMonth;
  late DateTime _selectedDate;
  List<TodoItem> _selectedDateTasks = <TodoItem>[];
  List<Map<String, Object?>> _selectedPlanTasks = [];
  List<Map<String, Object?>> _agendaPlanTasks = [];
  Set<String> _planDueDates = {};
  List<TodoItem> _searchResults = <TodoItem>[];
  List<(DateTime, TodoItem)> _agendaItems = <(DateTime, TodoItem)>[];
  String _viewMode = 'month';
  final _searchController = TextEditingController();
  bool _searchMode = false;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = DateTime.now();
    _currentMonth = DateTime(now.year, now.month);
    _selectedDate = DateTime(now.year, now.month, now.day);
    _loadSelectedDateTasks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadSelectedDateTasks();
      if (_viewMode == 'agenda') _loadAgenda();
    }
  }

  Future<void> _loadSelectedDateTasks() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final selected = _selectedDate;
      final tasks = await _todoDatabase.getTasksForDate(selected);
      final visibleDates = await _planStore.tasksDueBetween(
        AppDatabase.dateKey(
          DateTime(_currentMonth.year, _currentMonth.month, -5),
        ),
        AppDatabase.dateKey(
          DateTime(_currentMonth.year, _currentMonth.month + 1, 7),
        ),
      );
      if (!mounted || !_isSameDate(selected, _selectedDate)) return;

      setState(() {
        _selectedDateTasks = tasks;
        _selectedPlanTasks = visibleDates
            .where((row) => row['target_date'] == AppDatabase.dateKey(selected))
            .toList();
        _planDueDates = visibleDates
            .map((row) => row['target_date'] as String)
            .toSet();
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load calendar tasks.';
      });
    }
  }

  Future<void> _searchCalendar(String query) async {
    final results = query.trim().isEmpty
        ? <TodoItem>[]
        : await _todoDatabase.searchCalendar(query);
    if (mounted) setState(() => _searchResults = results);
  }

  Future<bool?> _occurrenceScope(String action) => showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('$action repeating event'),
      content: const Text(
        'Apply this change only to the selected date, or to the entire series?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('This occurrence'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Entire series'),
        ),
      ],
    ),
  );

  Future<void> _showTaskDialog({TodoItem? task}) async {
    bool onlyThis = false;
    if (task?.occurrenceDate != null) {
      final scope = await _occurrenceScope('Edit');
      if (scope == null || !mounted) return;
      onlyThis = scope;
    }
    final titleController = TextEditingController(text: task?.title ?? '');
    final descriptionController = TextEditingController(
      text: task?.description ?? '',
    );
    final locationController = TextEditingController(
      text: task?.location ?? '',
    );
    final formKey = GlobalKey<FormState>();
    bool isPermanent = task?.isPermanent ?? false;
    bool isAllDay = task?.eventStartTime == null;
    var recurrenceRule = task?.recurrenceRule ?? 'none';
    TimeOfDay? eventStart = _parseTime(task?.eventStartTime);
    TimeOfDay? eventEnd = _parseTime(task?.eventEndTime);
    final selectedOffsets = task?.reminderOffsets.toSet() ?? <int>{};
    final existingTime = task?.reminderTime;
    TimeOfDay? reminderTime = existingTime == null
        ? null
        : TimeOfDay(
            hour: int.parse(existingTime.substring(0, 2)),
            minute: int.parse(existingTime.substring(3, 5)),
          );

    String reminderLabel(int offset) {
      if (offset == 0) {
        return reminderTime == null ? 'At event start' : 'At reminder time';
      }
      if (offset == 10) return '10 minutes before';
      if (offset == 60) return '1 hour before';
      if (offset == 1440) return '1 day before';
      final base = reminderTime ?? eventStart;
      if (base == null) return '$offset minutes before';
      final baseMinutes = base.hour * 60 + base.minute;
      final minutes = (baseMinutes - offset) % 1440;
      return 'Custom: ${TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context)}${offset > baseMinutes ? ' (earlier day)' : ''}';
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Text(
                task == null ? 'Add Calendar Task' : 'Edit Calendar Task',
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Date: ${_formatLongDate(_selectedDate)}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter a title';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: locationController,
                        decoration: const InputDecoration(
                          labelText: 'Location (optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('All-day'),
                        value: isAllDay,
                        onChanged: (value) => setDialogState(() {
                          isAllDay = value;
                          if (value && reminderTime == null) {
                            selectedOffsets.clear();
                          }
                        }),
                      ),
                      if (!isAllDay) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextButton.icon(
                                onPressed: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: eventStart ?? TimeOfDay.now(),
                                  );
                                  if (picked != null) {
                                    setDialogState(() {
                                      eventStart = picked;
                                      eventEnd ??= TimeOfDay(
                                        hour: (picked.hour + 1) % 24,
                                        minute: picked.minute,
                                      );
                                    });
                                  }
                                },
                                icon: const Icon(Icons.schedule),
                                label: Text(
                                  eventStart == null
                                      ? 'Start time'
                                      : eventStart!.format(context),
                                ),
                              ),
                            ),
                            Expanded(
                              child: TextButton.icon(
                                onPressed: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: eventEnd ?? TimeOfDay.now(),
                                  );
                                  if (picked != null) {
                                    setDialogState(() => eventEnd = picked);
                                  }
                                },
                                icon: const Icon(Icons.timelapse),
                                label: Text(
                                  eventEnd == null
                                      ? 'End time'
                                      : eventEnd!.format(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!onlyThis)
                        DropdownButtonFormField<String>(
                          borderRadius: BorderRadius.circular(16),
                          dropdownColor: Theme.of(context).colorScheme.surface,
                          initialValue: recurrenceRule,
                          decoration: const InputDecoration(
                            labelText: 'Repeat',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'none',
                              child: Text('Does not repeat'),
                            ),
                            DropdownMenuItem(
                              value: 'daily',
                              child: Text('Daily'),
                            ),
                            DropdownMenuItem(
                              value: 'weekly',
                              child: Text('Weekly'),
                            ),
                            DropdownMenuItem(
                              value: 'monthly',
                              child: Text('Monthly'),
                            ),
                            DropdownMenuItem(
                              value: 'yearly',
                              child: Text('Annually'),
                            ),
                          ],
                          onChanged: (value) => setDialogState(
                            () => recurrenceRule = value ?? 'none',
                          ),
                        ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descriptionController,
                        minLines: 3,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter a description';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: reminderTime ?? TimeOfDay.now(),
                                );
                                if (picked != null && dialogContext.mounted) {
                                  setDialogState(() {
                                    if (reminderTime == null &&
                                        selectedOffsets.isNotEmpty) {
                                      selectedOffsets.add(0);
                                    }
                                    reminderTime = picked;
                                  });
                                }
                              },
                              icon: const Icon(Icons.notifications_outlined),
                              label: Text(
                                reminderTime == null
                                    ? 'Add reminder time'
                                    : 'Remind at ${reminderTime!.format(context)}',
                              ),
                            ),
                          ),
                          if (reminderTime != null &&
                              selectedOffsets.isNotEmpty)
                            IconButton(
                              tooltip: 'Remove reminder time',
                              onPressed: () => setDialogState(() {
                                reminderTime = null;
                                if (isAllDay || eventStart == null) {
                                  selectedOffsets.clear();
                                }
                              }),
                              icon: const Icon(Icons.close),
                            ),
                        ],
                      ),
                      if (reminderTime != null ||
                          (!isAllDay && eventStart != null)) ...[
                        if (reminderTime != null && selectedOffsets.isEmpty)
                          Row(
                            children: [
                              const Expanded(child: Text('At reminder time')),
                              IconButton(
                                tooltip: 'Remove reminder',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setDialogState(() => reminderTime = null),
                              ),
                            ],
                          ),
                        for (final minutes
                            in (selectedOffsets.toList()..sort()))
                          Row(
                            children: [
                              Expanded(child: Text(reminderLabel(minutes))),
                              IconButton(
                                tooltip: 'Remove reminder',
                                icon: const Icon(Icons.close),
                                onPressed: () => setDialogState(() {
                                  selectedOffsets.remove(minutes);
                                  if (selectedOffsets.isEmpty) {
                                    reminderTime = null;
                                  }
                                }),
                              ),
                            ],
                          ),
                        if (selectedOffsets.length < 5)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              icon: const Icon(Icons.add),
                              label: const Text('Add reminder'),
                              onPressed: () async {
                                final choice = await showDialog<int>(
                                  context: dialogContext,
                                  builder: (pickerContext) => SimpleDialog(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    title: const Text('Add reminder'),
                                    children: [
                                      for (final (minutes, label) in [
                                        (-1, 'Custom'),
                                        (10, '10 minutes before'),
                                        (60, '1 hour before'),
                                        (1440, '1 day before'),
                                      ])
                                        if (minutes == -1 ||
                                            !selectedOffsets.contains(minutes))
                                          SimpleDialogOption(
                                            onPressed: () => Navigator.pop(
                                              pickerContext,
                                              minutes,
                                            ),
                                            child: Text(label),
                                          ),
                                    ],
                                  ),
                                );
                                if (choice == null || !dialogContext.mounted) {
                                  return;
                                }
                                if (choice == -1) {
                                  final base = reminderTime ?? eventStart;
                                  final picked = await showTimePicker(
                                    context: dialogContext,
                                    initialTime: base ?? TimeOfDay.now(),
                                  );
                                  if (picked == null ||
                                      !dialogContext.mounted ||
                                      base == null) {
                                    return;
                                  }
                                  final difference =
                                      base.hour * 60 +
                                      base.minute -
                                      picked.hour * 60 -
                                      picked.minute;
                                  setDialogState(() {
                                    if (reminderTime != null &&
                                        selectedOffsets.isEmpty) {
                                      selectedOffsets.add(0);
                                    }
                                    if (difference >= 0) {
                                      selectedOffsets.add(difference);
                                    } else {
                                      final shifted = selectedOffsets
                                          .map((offset) => offset - difference)
                                          .toList();
                                      selectedOffsets
                                        ..clear()
                                        ..addAll(shifted)
                                        ..add(0);
                                      reminderTime = picked;
                                    }
                                  });
                                } else {
                                  setDialogState(() {
                                    if (reminderTime != null &&
                                        selectedOffsets.isEmpty) {
                                      selectedOffsets.add(0);
                                    }
                                    selectedOffsets.add(choice);
                                  });
                                }
                              },
                            ),
                          ),
                      ],
                      if (reminderTime != null || selectedOffsets.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Requires notification and exact-alarm access on Android.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      CheckboxListTile(
                        value: isPermanent,
                        onChanged: (value) {
                          setDialogState(() {
                            isPermanent = value ?? false;
                          });
                        },
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Keep entry after its date'),
                        subtitle: const Text('This does not repeat the entry'),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) {
                      return;
                    }

                    final normalizedDate =
                        task?.recurrenceRule != null &&
                            task!.recurrenceRule != 'none'
                        ? task.scheduledDate!
                        : DateTime(
                            _selectedDate.year,
                            _selectedDate.month,
                            _selectedDate.day,
                          );
                    final sourceType = task?.sourceType ?? TaskSource.calendar;
                    final baseTime =
                        reminderTime ?? (isAllDay ? null : eventStart);
                    if (recurrenceRule == 'none' &&
                        baseTime != null &&
                        (reminderTime != null || selectedOffsets.isNotEmpty) &&
                        !ReminderService.hasFutureAlarm(
                          normalizedDate,
                          _formatTime(baseTime),
                          selectedOffsets,
                        )) {
                      await showDialog<void>(
                        context: dialogContext,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          title: const Text('Reminder not scheduled'),
                          content: const Text(
                            'The selected reminder is in the past. Choose a future date or time.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('OK'),
                            ),
                          ],
                        ),
                      );
                      return;
                    }
                    if ((reminderTime != null || selectedOffsets.isNotEmpty) &&
                        !await ReminderService.instance.requestPermission()) {
                      if (!dialogContext.mounted) return;
                      await showDialog<void>(
                        context: dialogContext,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          title: const Text('Reminder not scheduled'),
                          content: const Text(
                            'Enable notifications and Alarms & reminders in Android settings, then try saving again.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('OK'),
                            ),
                          ],
                        ),
                      );
                      return;
                    }
                    final updatedTask = TodoItem(
                      id: task?.id,
                      title: titleController.text.trim(),
                      description: descriptionController.text.trim(),
                      isCompleted: task?.isCompleted ?? false,
                      sourceType: sourceType,
                      scheduledDate: normalizedDate,
                      sectionId: task?.sectionId,
                      reminderTime: reminderTime == null
                          ? null
                          : '${reminderTime!.hour.toString().padLeft(2, '0')}:${reminderTime!.minute.toString().padLeft(2, '0')}',
                      recurrenceRule: recurrenceRule,
                      recurrenceUntil: task?.recurrenceUntil,
                      reminderOffsets: selectedOffsets.toList()..sort(),
                      location: locationController.text.trim().isEmpty
                          ? null
                          : locationController.text.trim(),
                      eventStartTime: isAllDay || eventStart == null
                          ? null
                          : _formatTime(eventStart!),
                      eventEndTime: isAllDay || eventEnd == null
                          ? null
                          : _formatTime(eventEnd!),
                      isPermanent:
                          sourceType == TaskSource.calendar && isPermanent,
                      expiresOn:
                          sourceType != TaskSource.calendar ||
                              isPermanent ||
                              recurrenceRule != 'none'
                          ? null
                          : DateTime(normalizedDate.year + 1, 1, 1),
                    );

                    try {
                      if (task == null) {
                        await _todoDatabase.insertTask(updatedTask);
                      } else if (onlyThis) {
                        await _todoDatabase.saveOccurrence(
                          updatedTask,
                          task.occurrenceDate!,
                        );
                      } else {
                        await _todoDatabase.updateTask(updatedTask);
                      }
                    } catch (_) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not save entry. Please try again.',
                            ),
                          ),
                        );
                      }
                      return;
                    }

                    if (!dialogContext.mounted) {
                      return;
                    }

                    Navigator.pop(dialogContext, true);
                  },
                  child: Text(task == null ? 'Add' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );

    titleController.dispose();
    descriptionController.dispose();
    locationController.dispose();

    if (saved == true) {
      await _loadSelectedDateTasks();
      if (_viewMode == 'agenda') await _loadAgenda();
    }
  }

  TimeOfDay? _parseTime(String? value) => value == null
      ? null
      : TimeOfDay(
          hour: int.parse(value.substring(0, 2)),
          minute: int.parse(value.substring(3, 5)),
        );

  String _formatTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _toggleTaskCompletion(TodoItem task, bool? value) async {
    await _todoDatabase.updateTask(task.copyWith(isCompleted: value ?? false));
    await _loadSelectedDateTasks();
  }

  Future<void> _deleteTask(TodoItem task) async {
    if (task.id == null) return;
    if (task.occurrenceDate != null) {
      final scope = await _occurrenceScope('Delete');
      if (scope == null || !mounted) return;
      if (scope) {
        await _todoDatabase.deleteOccurrence(task.id!, task.occurrenceDate!);
        await _loadSelectedDateTasks();
        if (_viewMode == 'agenda') await _loadAgenda();
        return;
      }
    }
    await _todoDatabase.deleteTask(task.id!);
    await _loadSelectedDateTasks();
  }

  List<DateTime?> _buildCalendarCells() {
    if (_viewMode == 'day') return [_selectedDate];
    if (_viewMode == 'week') {
      final monday = _selectedDate.subtract(
        Duration(days: _selectedDate.weekday - 1),
      );
      return List.generate(
        7,
        (index) => DateTime(monday.year, monday.month, monday.day + index),
      );
    }
    final firstDay = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final leadingDays = firstDay.weekday - 1;
    final daysInMonth = DateTime(
      _currentMonth.year,
      _currentMonth.month + 1,
      0,
    ).day;
    final cellCount = ((leadingDays + daysInMonth + 6) ~/ 7) * 7;
    return List<DateTime?>.generate(
      cellCount,
      (index) => DateTime(
        _currentMonth.year,
        _currentMonth.month,
        index - leadingDays + 1,
      ),
    );
  }

  bool _isSameDate(DateTime left, DateTime right) {
    return left.year == right.year &&
        left.month == right.month &&
        left.day == right.day;
  }

  String _formatLongDate(DateTime date) {
    return '${_monthLabels[date.month - 1]} ${date.day}, ${date.year}';
  }

  Future<void> _loadAgenda() async {
    final start = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );
    final items = <(DateTime, TodoItem)>[];
    for (var offset = 0; offset < 30; offset++) {
      final date = start.add(Duration(days: offset));
      for (final task in await _todoDatabase.getTasksForDate(date)) {
        items.add((date, task));
      }
    }
    final plans = await _planStore.tasksDueBetween(
      AppDatabase.dateKey(start),
      AppDatabase.dateKey(start.add(const Duration(days: 29))),
    );
    if (mounted && _isSameDate(start, _selectedDate)) {
      setState(() {
        _agendaItems = items;
        _agendaPlanTasks = plans;
      });
    }
  }

  void _setViewMode(String mode) {
    setState(() => _viewMode = mode);
    if (mode == 'agenda') _loadAgenda();
  }

  void _changeMonth(int amount) {
    late DateTime selected;
    switch (_viewMode) {
      case 'week':
        selected = _selectedDate.add(Duration(days: 7 * amount));
        break;
      case 'day':
        selected = _selectedDate.add(Duration(days: amount));
        break;
      case 'agenda':
        selected = _selectedDate.add(Duration(days: 30 * amount));
        break;
      default:
        selected = DateTime(
          _currentMonth.year,
          _currentMonth.month + amount,
          1,
        );
    }
    setState(() {
      _selectedDate = selected;
      _currentMonth = DateTime(selected.year, selected.month);
    });
    _loadSelectedDateTasks();
    if (_viewMode == 'agenda') _loadAgenda();
  }

  Widget _planTaskTile(Map<String, Object?> row) => Card(
    child: ListTile(
      leading: Icon(
        row['completed'] == 1
            ? Icons.check_circle_outline
            : Icons.route_outlined,
        color: const Color(0xFF4CAF50),
      ),
      title: Text(row['task_title'] as String),
      subtitle: Text(
        'Plan: ${row['plan_title']} · ${row['track_title']} / ${row['phase_title']}\n'
        'Finish by: ${row['target_date']}',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PlanDetailScreen(
              planId: row['plan_uuid'] as String,
              store: _planStore,
            ),
          ),
        );
        if (mounted) {
          await _loadSelectedDateTasks();
          if (_viewMode == 'agenda') await _loadAgenda();
        }
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final calendarCells = _buildCalendarCells();
    final viewPlanTasks = _searchMode
        ? <Map<String, Object?>>[]
        : _viewMode == 'agenda'
        ? _agendaPlanTasks
        : _selectedPlanTasks;
    final viewTasks = _searchMode
        ? _searchResults
        : _viewMode == 'agenda'
        ? _agendaItems.map((item) => item.$2).toList()
        : _selectedDateTasks;
    final entries =
        <({DateTime? date, TodoItem? task, Map<String, Object?>? plan})>[
          for (var index = 0; index < viewTasks.length; index++)
            (
              date: _searchMode
                  ? viewTasks[index].scheduledDate
                  : _viewMode == 'agenda'
                  ? _agendaItems[index].$1
                  : null,
              task: viewTasks[index],
              plan: null,
            ),
          for (final plan in viewPlanTasks)
            (
              date: DateTime.parse(plan['target_date'] as String),
              task: null,
              plan: plan,
            ),
        ];
    if (!_searchMode && _viewMode == 'agenda') {
      entries.sort((a, b) => a.date!.compareTo(b.date!));
    }
    final theme = Theme.of(context);

    return AppShell(
      title: 'Calendar',
      selectedIndex: 4,
      showAppBar: false,
      onCreateTodo: () async {
        final saved = await showTodoTaskDialog(
          context,
          initialDate: _selectedDate,
          onSave: _todoDatabase.insertTask,
        );
        if (saved == true && mounted) {
          await _loadSelectedDateTasks();
          if (_viewMode == 'agenda') await _loadAgenda();
        }
      },
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _searchMode
                        ? TextField(
                            controller: _searchController,
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText: 'Search events',
                              border: InputBorder.none,
                            ),
                            onChanged: _searchCalendar,
                          )
                        : Text(
                            'Calendar',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                  IconButton(
                    tooltip: _searchMode ? 'Close search' : 'Search events',
                    onPressed: () => setState(() {
                      _searchMode = !_searchMode;
                      _searchController.clear();
                      _searchResults.clear();
                    }),
                    icon: Icon(_searchMode ? Icons.close : Icons.search),
                  ),
                  DropdownButton<String>(
                    borderRadius: BorderRadius.circular(16),
                    dropdownColor: theme.colorScheme.surface,
                    value: _viewMode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'month', child: Text('Month')),
                      DropdownMenuItem(value: 'week', child: Text('Week')),
                      DropdownMenuItem(value: 'day', child: Text('Day')),
                      DropdownMenuItem(value: 'agenda', child: Text('Agenda')),
                    ],
                    onChanged: (value) {
                      if (value != null) _setViewMode(value);
                    },
                  ),
                  _MonthControl(
                    label: _viewMode == 'month'
                        ? '${_monthLabels[_currentMonth.month - 1].substring(0, 3)} ${_currentMonth.year}'
                        : _formatLongDate(_selectedDate),
                    onPrevious: () => _changeMonth(-1),
                    onNext: () => _changeMonth(1),
                  ),
                ],
              ),
            ),
            if (!_searchMode && _viewMode != 'agenda')
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x660F1215),
                        offset: Offset(6, 6),
                        blurRadius: 12,
                      ),
                      BoxShadow(
                        color: Color(0x1A53595F),
                        offset: Offset(-6, -6),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: _weekdayLabels
                            .map(
                              (label) => Expanded(
                                child: Center(
                                  child: Text(
                                    label[0],
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: calendarCells.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              mainAxisSpacing: 4,
                              crossAxisSpacing: 4,
                              childAspectRatio: 1.25,
                            ),
                        itemBuilder: (context, index) {
                          final day = calendarCells[index];
                          if (day == null) return const SizedBox.shrink();
                          final selected = _isSameDate(day, _selectedDate);
                          final isToday = _isSameDate(day, today);
                          return InkWell(
                            onTap: () {
                              setState(() {
                                _selectedDate = day;
                                if (day.month != _currentMonth.month ||
                                    day.year != _currentMonth.year) {
                                  _currentMonth = DateTime(day.year, day.month);
                                }
                              });
                              _loadSelectedDateTasks();
                              if (_viewMode == 'agenda') _loadAgenda();
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xFF30353B)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: selected
                                    ? Border.all(
                                        color: theme.colorScheme.primary,
                                        width: 1,
                                      )
                                    : null,
                                boxShadow: selected
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x660F1215),
                                          offset: Offset(3, 3),
                                          blurRadius: 6,
                                        ),
                                        BoxShadow(
                                          color: Color(0x1A53595F),
                                          offset: Offset(-3, -3),
                                          blurRadius: 6,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${day.day}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: day.month == _currentMonth.month
                                          ? theme.colorScheme.onSurface
                                          : theme.colorScheme.onSurfaceVariant
                                                .withValues(alpha: 0.45),
                                      fontWeight: selected || isToday
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SizedBox(
                                    height: 6,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (isToday)
                                          const CircleAvatar(
                                            radius: 3,
                                            backgroundColor: Color(0xFF06B6D4),
                                          ),
                                        if (isToday &&
                                            _planDueDates.contains(
                                              AppDatabase.dateKey(day),
                                            ))
                                          const SizedBox(width: 4),
                                        if (_planDueDates.contains(
                                          AppDatabase.dateKey(day),
                                        ))
                                          const CircleAvatar(
                                            radius: 3,
                                            backgroundColor: Color(0xFF4CAF50),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                  ? Center(
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodyMedium,
                      ),
                    )
                  : entries.isEmpty
                  ? Center(
                      child: Text(
                        _searchMode
                            ? 'No matching events'
                            : _viewMode == 'agenda'
                            ? 'No upcoming items'
                            : '',
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        if (entry.plan != null) {
                          return _planTaskTile(entry.plan!);
                        }
                        final task = entry.task!;
                        final eventDate = entry.date;
                        return Container(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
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
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Checkbox(
                                  shape: const CircleBorder(),
                                  value: task.isCompleted,
                                  onChanged: (value) =>
                                      _toggleTaskCompletion(task, value),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          task.title,
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                decoration: task.isCompleted
                                                    ? TextDecoration.lineThrough
                                                    : TextDecoration.none,
                                                color: task.isCompleted
                                                    ? theme.colorScheme.outline
                                                    : null,
                                              ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          [
                                            if (task.eventStartTime != null)
                                              '${TimeOfDay(hour: int.parse(task.eventStartTime!.substring(0, 2)), minute: int.parse(task.eventStartTime!.substring(3, 5))).format(context)}${task.eventEndTime == null ? '' : '–${TimeOfDay(hour: int.parse(task.eventEndTime!.substring(0, 2)), minute: int.parse(task.eventEndTime!.substring(3, 5))).format(context)}'}',
                                            if (task.location?.isNotEmpty ==
                                                true)
                                              task.location!,
                                            task.reminderTime == null
                                                ? task.description
                                                : '${task.description} · Reminder ${TimeOfDay(hour: int.parse(task.reminderTime!.substring(0, 2)), minute: int.parse(task.reminderTime!.substring(3, 5))).format(context)}',
                                            if (eventDate != null)
                                              _formatLongDate(eventDate),
                                            if (task.recurrenceRule != 'none')
                                              'Repeats ${task.recurrenceRule}',
                                          ].join(' · '),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                decoration: task.isCompleted
                                                    ? TextDecoration.lineThrough
                                                    : TextDecoration.none,
                                                color: task.isCompleted
                                                    ? theme.colorScheme.outline
                                                    : null,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PopupMenuButton<String>(
                                  tooltip: 'Event options',
                                  icon: const Icon(Icons.more_vert),
                                  color: theme.colorScheme.surface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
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
      ),
    );
  }
}

class _MonthControl extends StatelessWidget {
  const _MonthControl({
    required this.label,
    required this.onPrevious,
    required this.onNext,
  });
  final String label;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x660F1215),
            offset: Offset(3, 3),
            blurRadius: 6,
          ),
          BoxShadow(
            color: Color(0x1A53595F),
            offset: Offset(-3, -3),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left),
            visualDensity: VisualDensity.compact,
          ),
          Text(label, style: theme.textTheme.labelMedium),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
