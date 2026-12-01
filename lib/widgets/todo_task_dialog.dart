import 'package:material_ui/material_ui.dart';

import '../models/todo_item.dart';
import '../models/todo_section.dart';
import '../services/todo_sections.dart';
import '../services/reminder_service.dart';

Future<bool?> showTodoTaskDialog(
  BuildContext context, {
  TodoItem? task,
  DateTime? initialDate,
  bool calendarMode = false,
  List<TodoSection>? initialSections,
  required Future<void> Function(TodoItem task) onSave,
}) => showGeneralDialog<bool>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: Colors.black54,
  transitionDuration: const Duration(milliseconds: 190),
  pageBuilder: (context, _, _) => TodoTaskDialog(
    task: task,
    initialDate: initialDate,
    calendarMode: calendarMode,
    initialSections: initialSections,
    onSave: onSave,
  ),
  transitionBuilder: (context, animation, _, child) {
    final eased = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: eased,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(eased),
        child: child,
      ),
    );
  },
);

class TodoTaskDialog extends StatefulWidget {
  const TodoTaskDialog({
    super.key,
    this.task,
    this.initialDate,
    this.calendarMode = false,
    this.initialSections,
    required this.onSave,
  });

  final TodoItem? task;
  final DateTime? initialDate;
  final bool calendarMode;
  final List<TodoSection>? initialSections;
  final Future<void> Function(TodoItem task) onSave;

  @override
  State<TodoTaskDialog> createState() => _TodoTaskDialogState();
}

class _TodoTaskDialogState extends State<TodoTaskDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _sectionNameController;
  final _formKey = GlobalKey<FormState>();
  late DateTime? _dueDate;
  TimeOfDay? _reminderTime;
  final Set<int> _reminderOffsets = {};
  final _locationController = TextEditingController();
  TimeOfDay? _eventStart;
  TimeOfDay? _eventEnd;
  String _repeat = 'none';
  bool _allDay = true;
  bool _permanent = false;
  List<TodoSection>? _sections;
  int _selectedSectionId = 0; // 0 represents no section; SQLite ids start at 1.
  bool _sectionMode = false;
  bool _calendarMode = false;
  bool _sectionsFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.task?.title ?? '');
    _descriptionController = TextEditingController(
      text: widget.task?.description ?? '',
    );
    _sectionNameController = TextEditingController();
    _dueDate = widget.task?.scheduledDate ?? widget.initialDate;
    _calendarMode =
        widget.task?.sourceType == TaskSource.calendar || widget.calendarMode;
    _locationController.text = widget.task?.location ?? '';
    _eventStart = _parseTime(widget.task?.eventStartTime);
    _eventEnd = _parseTime(widget.task?.eventEndTime);
    _allDay = _eventStart == null;
    _repeat = widget.task?.recurrenceRule ?? 'none';
    _permanent = widget.task?.isPermanent ?? false;
    _reminderOffsets.addAll(widget.task?.reminderOffsets ?? const []);
    final time = widget.task?.reminderTime;
    if (time != null) {
      _reminderTime = TimeOfDay(
        hour: int.parse(time.substring(0, 2)),
        minute: int.parse(time.substring(3, 5)),
      );
    }
    _selectedSectionId = widget.task?.sectionId ?? 0;
    _sections = widget.initialSections;
    if (_sections == null) _loadSections();
  }

  Future<void> _loadSections() async {
    try {
      final sections = await TodoSections().getSections();
      if (mounted) {
        setState(() {
          _sections = sections;
          _sectionsFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _sectionsFailed = true);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _sectionNameController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  TimeOfDay? _parseTime(String? value) => value == null
      ? null
      : TimeOfDay(
          hour: int.parse(value.substring(0, 2)),
          minute: int.parse(value.substring(3, 5)),
        );

  String _timeKey(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  String _calendarReminderLabel(BuildContext context, int offset) {
    if (offset == 0) return 'At time';
    if (offset == 10) return '10 minutes before';
    if (offset == 60) return '1 hour before';
    if (offset == 1440) return '1 day before';
    final base = _reminderTime ?? _eventStart;
    if (base == null) return '$offset minutes before';
    final minutes = (_minutes(base) - offset) % 1440;
    return 'Custom: ${TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context)}${offset > _minutes(base) ? ' (earlier day)' : ''}';
  }

  String _taskReminderLabel(BuildContext context, int offset) {
    final base = _minutes(_reminderTime!);
    final minutes = (base - offset) % 1440;
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return 'Remind at ${time.format(context)}${offset > base ? ' (earlier day)' : ''}';
  }

  Future<void> _addTaskReminder() async {
    if (_reminderOffsets.length >= 5) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: _reminderTime ?? TimeOfDay.now(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (_reminderTime == null) {
        _reminderTime = picked;
        _reminderOffsets.add(0);
      } else {
        final base = _minutes(_reminderTime!);
        final selected = _minutes(picked);
        if (_reminderOffsets.isEmpty) _reminderOffsets.add(0);
        if (selected > base) {
          final shift = selected - base;
          final shifted = _reminderOffsets
              .map((offset) => offset + shift)
              .where((offset) => offset <= 10080)
              .toList();
          _reminderOffsets
            ..clear()
            ..addAll(shifted)
            ..add(0);
          _reminderTime = picked;
        } else {
          _reminderOffsets.add(base - selected);
        }
      }
    });
  }

  Future<void> _reminderWarning(String message) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Reminder not scheduled'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  Future<void> _save() async {
    if (_saving ||
        (!_sectionMode && !_calendarMode && _sections == null) ||
        !_formKey.currentState!.validate()) {
      return;
    }
    if (_calendarMode &&
        !_sectionMode &&
        (_dueDate == null || (!_allDay && _eventStart == null))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose an event date and start time.')),
      );
      return;
    }
    final baseTime =
        _reminderTime ?? (_calendarMode && !_allDay ? _eventStart : null);
    if (!_sectionMode &&
        _dueDate != null &&
        baseTime != null &&
        (_reminderTime != null || _reminderOffsets.isNotEmpty) &&
        (!_calendarMode || _repeat == 'none') &&
        !ReminderService.hasFutureAlarm(
          _dueDate!,
          _timeKey(baseTime),
          _reminderOffsets,
        )) {
      await _reminderWarning(
        'The selected reminder is in the past. Choose a future date or time.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (_sectionMode) {
        await TodoSections().create(_sectionNameController.text.trim());
      } else {
        if ((_reminderTime != null || _reminderOffsets.isNotEmpty) &&
            !await ReminderService.instance.requestPermission()) {
          if (!mounted) return;
          setState(() => _saving = false);
          await _reminderWarning(
            'Enable notifications and Alarms & reminders in Android settings, then try saving again.',
          );
          return;
        }
        await widget.onSave(
          TodoItem(
            id: widget.task?.id,
            uuid: widget.task?.uuid,
            title: _titleController.text.trim(),
            description: _descriptionController.text.trim(),
            isCompleted: widget.task?.isCompleted ?? false,
            sectionId: _calendarMode || _selectedSectionId == 0
                ? null
                : _selectedSectionId,
            sourceType: _calendarMode ? TaskSource.calendar : TaskSource.todo,
            scheduledDate: _dueDate,
            reminderTime: _reminderTime == null
                ? null
                : _timeKey(_reminderTime!),
            reminderOffsets: _reminderOffsets.toList()..sort(),
            location:
                _calendarMode && _locationController.text.trim().isNotEmpty
                ? _locationController.text.trim()
                : null,
            recurrenceRule: _calendarMode ? _repeat : 'none',
            recurrenceUntil: widget.task?.recurrenceUntil,
            eventStartTime: _calendarMode && !_allDay && _eventStart != null
                ? _timeKey(_eventStart!)
                : null,
            eventEndTime: _calendarMode && !_allDay && _eventEnd != null
                ? _timeKey(_eventEnd!)
                : null,
            isPermanent: _calendarMode && _permanent,
            expiresOn:
                !_calendarMode ||
                    _permanent ||
                    _repeat != 'none' ||
                    _dueDate == null
                ? null
                : DateTime(_dueDate!.year + 1, 1, 1),
          ),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  String _formatDate(DateTime date) => '${date.month}/${date.day}/${date.year}';

  InputDecoration _fieldDecoration(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: const Color(0xFF25292E),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFF343A41)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFF06B6D4)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF292D32),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x990F1215),
              offset: Offset(7, 7),
              blurRadius: 16,
            ),
            BoxShadow(
              color: Color(0x2453595F),
              offset: Offset(-5, -5),
              blurRadius: 12,
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.84,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.task != null
                                ? (_calendarMode
                                      ? 'Edit calendar entry'
                                      : 'Edit task')
                                : _sectionMode
                                ? 'New section'
                                : _calendarMode
                                ? 'New calendar entry'
                                : 'New task',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: _saving
                              ? null
                              : () => Navigator.pop(context, false),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    if (widget.task == null) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (value, label) in [
                            ('task', 'Task'),
                            ('section', 'Section'),
                            ('calendar', 'Calendar'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected:
                                  value ==
                                  (_sectionMode
                                      ? 'section'
                                      : _calendarMode
                                      ? 'calendar'
                                      : 'task'),
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(() {
                                      _sectionMode = value == 'section';
                                      _calendarMode = value == 'calendar';
                                      if (_calendarMode) {
                                        _dueDate ??= DateTime.now();
                                      } else if (_reminderTime == null) {
                                        _reminderOffsets.clear();
                                      }
                                    }),
                              showCheckmark: false,
                              shape: const StadiumBorder(),
                              selectedColor: theme.colorScheme.primary,
                              backgroundColor:
                                  theme.colorScheme.surfaceContainerHighest,
                              side: BorderSide(
                                color:
                                    value ==
                                        (_sectionMode
                                            ? 'section'
                                            : _calendarMode
                                            ? 'calendar'
                                            : 'task')
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outline,
                              ),
                              labelStyle: TextStyle(
                                color:
                                    value ==
                                        (_sectionMode
                                            ? 'section'
                                            : _calendarMode
                                            ? 'calendar'
                                            : 'task')
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.onSurface,
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (_sectionMode)
                      TextFormField(
                        key: const ValueKey('sectionName'),
                        controller: _sectionNameController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: _fieldDecoration('Section name'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a section name'
                            : null,
                      )
                    else ...[
                      TextFormField(
                        key: const ValueKey('taskTitle'),
                        controller: _titleController,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          _calendarMode ? 'Event name' : 'Task name',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _descriptionController,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 3,
                        maxLines: 5,
                        decoration: _fieldDecoration('Description'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a description'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      if (!_calendarMode && _sections != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 240),
                            child: DropdownButtonFormField<int>(
                              isExpanded: true,
                              selectedItemBuilder: (_) => [
                                const SizedBox(
                                  width: 130,
                                  child: Text('No section'),
                                ),
                                for (final section in _sections!)
                                  SizedBox(
                                    width: 130,
                                    child: Text(
                                      section.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              initialValue: _selectedSectionId,
                              decoration: _fieldDecoration(
                                'Section (optional)',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 0,
                                  child: Text('No section'),
                                ),
                                for (final section in _sections!)
                                  DropdownMenuItem(
                                    value: section.id,
                                    child: Text(
                                      section.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: _saving
                                  ? null
                                  : (value) => setState(
                                      () => _selectedSectionId = value ?? 0,
                                    ),
                            ),
                          ),
                        )
                      else if (!_calendarMode && _sectionsFailed)
                        TextButton(
                          onPressed: _loadSections,
                          child: const Text('Could not load sections. Retry'),
                        )
                      else if (!_calendarMode)
                        const SizedBox(
                          height: 56,
                          child: Center(child: LinearProgressIndicator()),
                        ),
                      if (_calendarMode) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _locationController,
                          decoration: _fieldDecoration('Location (optional)'),
                        ),
                        Material(
                          color: Colors.transparent,
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('All-day'),
                            value: _allDay,
                            onChanged: (value) => setState(() {
                              _allDay = value;
                              if (value && _reminderTime == null) {
                                _reminderOffsets.clear();
                              }
                            }),
                          ),
                        ),
                        if (!_allDay)
                          Row(
                            children: [
                              Expanded(
                                child: TextButton.icon(
                                  icon: const Icon(Icons.schedule),
                                  label: Text(
                                    _eventStart == null
                                        ? 'Start time'
                                        : _eventStart!.format(context),
                                  ),
                                  onPressed: () async {
                                    final picked = await showTimePicker(
                                      context: context,
                                      initialTime:
                                          _eventStart ?? TimeOfDay.now(),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _eventStart = picked;
                                        _eventEnd ??= TimeOfDay(
                                          hour: (picked.hour + 1) % 24,
                                          minute: picked.minute,
                                        );
                                      });
                                    }
                                  },
                                ),
                              ),
                              Expanded(
                                child: TextButton.icon(
                                  icon: const Icon(Icons.timelapse),
                                  label: Text(
                                    _eventEnd == null
                                        ? 'End time'
                                        : _eventEnd!.format(context),
                                  ),
                                  onPressed: () async {
                                    final picked = await showTimePicker(
                                      context: context,
                                      initialTime: _eventEnd ?? TimeOfDay.now(),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() => _eventEnd = picked);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 240),
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              selectedItemBuilder: (_) => [
                                for (final label in [
                                  'Does not repeat',
                                  'Daily',
                                  'Weekly',
                                  'Monthly',
                                  'Annually',
                                ])
                                  SizedBox(
                                    width: 130,
                                    child: Text(
                                      label,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              borderRadius: BorderRadius.circular(16),
                              dropdownColor: theme.colorScheme.surface,
                              initialValue: _repeat,
                              decoration: _fieldDecoration('Repeat'),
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
                              onChanged: (value) =>
                                  setState(() => _repeat = value ?? 'none'),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF292D32),
                          borderRadius: BorderRadius.circular(14),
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
                          children: [
                            Icon(
                              Icons.event_outlined,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextButton(
                                onPressed: _saving
                                    ? null
                                    : () async {
                                        final picked = await showDatePicker(
                                          context: context,
                                          initialDate:
                                              _dueDate ?? DateTime.now(),
                                          firstDate: DateTime(2000),
                                          lastDate: DateTime(2100),
                                          helpText: 'Set deadline',
                                        );
                                        if (picked != null && mounted) {
                                          setState(() => _dueDate = picked);
                                        }
                                      },
                                style: TextButton.styleFrom(
                                  alignment: Alignment.centerLeft,
                                ),
                                child: Text(
                                  _dueDate == null
                                      ? (_calendarMode
                                            ? 'Event date'
                                            : 'Add a deadline')
                                      : '${_calendarMode ? 'Date' : 'Due'} ${_formatDate(_dueDate!)}',
                                ),
                              ),
                            ),
                            if (_dueDate != null && !_calendarMode)
                              IconButton(
                                tooltip: 'Remove deadline',
                                onPressed: _saving
                                    ? null
                                    : () => setState(() {
                                        _dueDate = null;
                                        _reminderTime = null;
                                        _reminderOffsets.clear();
                                      }),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                          ],
                        ),
                      ),
                      if (_dueDate != null) ...[
                        const SizedBox(height: 12),
                        if (!_calendarMode) ...[
                          for (final offset
                              in (_reminderOffsets.isEmpty &&
                                        _reminderTime != null
                                    ? <int>[0]
                                    : _reminderOffsets.toList()
                                ..sort()))
                            Row(
                              children: [
                                Flexible(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(
                                      Icons.notifications_outlined,
                                      size: 17,
                                    ),
                                    label: Text(
                                      _taskReminderLabel(context, offset),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onPressed: _saving
                                        ? null
                                        : _addTaskReminder,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove reminder',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() {
                                          _reminderOffsets.remove(offset);
                                          if (_reminderOffsets.isEmpty) {
                                            _reminderTime = null;
                                          }
                                        }),
                                ),
                                if (offset ==
                                    (_reminderOffsets.isEmpty
                                        ? 0
                                        : _reminderOffsets.reduce(
                                            (a, b) => a < b ? a : b,
                                          )))
                                  IconButton(
                                    tooltip: 'Add another reminder',
                                    icon: const Icon(Icons.add, size: 20),
                                    onPressed:
                                        _saving || _reminderOffsets.length >= 5
                                        ? null
                                        : _addTaskReminder,
                                  ),
                              ],
                            ),
                          if (_reminderTime == null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                icon: const Icon(Icons.add_alert_outlined),
                                label: const Text('Add reminder'),
                                onPressed: _saving ? null : _addTaskReminder,
                              ),
                            ),
                        ] else ...[
                          if (_reminderTime != null)
                            TextButton.icon(
                              icon: const Icon(Icons.schedule),
                              label: Text(
                                'Reminder time: ${_reminderTime!.format(context)}',
                              ),
                              onPressed: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: _reminderTime!,
                                );
                                if (picked != null && mounted) {
                                  setState(() => _reminderTime = picked);
                                }
                              },
                            ),
                          if (_reminderTime == null && _allDay)
                            TextButton.icon(
                              icon: const Icon(Icons.schedule),
                              label: const Text('Set reminder time'),
                              onPressed: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: TimeOfDay.now(),
                                );
                                if (picked != null && mounted) {
                                  setState(() => _reminderTime = picked);
                                }
                              },
                            ),
                          for (final offset
                              in _reminderOffsets.toList()..sort())
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _calendarReminderLabel(context, offset),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove reminder',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(
                                    () => _reminderOffsets.remove(offset),
                                  ),
                                ),
                              ],
                            ),
                          if ((_reminderTime != null ||
                                  (!_allDay && _eventStart != null)) &&
                              _reminderOffsets.length < 5)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                icon: const Icon(Icons.add),
                                label: const Text('Add reminder'),
                                onPressed: () async {
                                  final choice = await showDialog<int>(
                                    context: context,
                                    builder: (ctx) => SimpleDialog(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      title: const Text('Add reminder'),
                                      children: [
                                        for (final (value, label) in [
                                          (-1, 'Custom'),
                                          (10, '10 minutes before'),
                                          (60, '1 hour before'),
                                          (1440, '1 day before'),
                                        ])
                                          if (value == -1 ||
                                              !_reminderOffsets.contains(value))
                                            SimpleDialogOption(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, value),
                                              child: Text(label),
                                            ),
                                      ],
                                    ),
                                  );
                                  if (choice == null || !context.mounted)
                                    return;
                                  if (choice == -1) {
                                    final base = _reminderTime ?? _eventStart;
                                    final picked = await showTimePicker(
                                      context: context,
                                      initialTime: base ?? TimeOfDay.now(),
                                    );
                                    if (picked == null ||
                                        !mounted ||
                                        base == null) {
                                      return;
                                    }
                                    final difference =
                                        _minutes(base) - _minutes(picked);
                                    setState(() {
                                      if (_reminderTime != null &&
                                          _reminderOffsets.isEmpty) {
                                        _reminderOffsets.add(0);
                                      }
                                      if (difference >= 0) {
                                        _reminderOffsets.add(difference);
                                      } else {
                                        final shifted = _reminderOffsets
                                            .map(
                                              (offset) => offset - difference,
                                            )
                                            .toList();
                                        _reminderOffsets
                                          ..clear()
                                          ..addAll(shifted)
                                          ..add(0);
                                        _reminderTime = picked;
                                      }
                                    });
                                  } else {
                                    setState(() {
                                      if (_reminderTime != null &&
                                          _reminderOffsets.isEmpty) {
                                        _reminderOffsets.add(0);
                                      }
                                      _reminderOffsets.add(choice);
                                    });
                                  }
                                },
                              ),
                            ),
                        ],
                      ],
                      if (_reminderTime != null || _reminderOffsets.isNotEmpty)
                        Text(
                          'Requires notification and exact-alarm access on Android.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (_calendarMode)
                        Material(
                          color: Colors.transparent,
                          child: CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Keep entry after its date'),
                            subtitle: const Text(
                              'This does not repeat the entry',
                            ),
                            value: _permanent,
                            onChanged: (value) =>
                                setState(() => _permanent = value ?? false),
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        _calendarMode
                            ? 'Calendar entries stay on this device'
                            : 'Dated tasks also appear in Calendar',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => Navigator.pop(context, false),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed:
                                _saving ||
                                    (!_sectionMode &&
                                        !_calendarMode &&
                                        _sections == null)
                                ? null
                                : _save,
                            child: Text(
                              _saving
                                  ? 'Saving'
                                  : _sectionMode
                                  ? 'Add section'
                                  : widget.task == null
                                  ? (_calendarMode ? 'Add event' : 'Add task')
                                  : 'Save task',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
