import 'package:material_ui/material_ui.dart';

import '../models/habit.dart';
import '../services/habit_database.dart';
import '../widgets/app_shell.dart';
import 'habit_stats_screen.dart';
import 'new_habit_screen.dart';

class HabitTrackerScreen extends StatefulWidget {
  const HabitTrackerScreen({super.key});
  static const routeName = '/habits';

  @override
  State<HabitTrackerScreen> createState() => _HabitTrackerScreenState();
}

class _HabitTrackerScreenState extends State<HabitTrackerScreen> {
  final _database = HabitDatabase.instance;
  List<Habit> _habits = [];
  Map<int, Map<DateTime, HabitDayStatus?>> _statuses = {};
  bool _sundayStart = false;
  bool _loading = true;
  late DateTime _weekStart;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sunday = await _database.isSundayStart();
    final now = DateTime.now();
    final offset = sunday ? now.weekday % 7 : now.weekday - 1;
    final start = DateTime(now.year, now.month, now.day - offset);
    final habits = await _database.getHabits();
    final weekStatuses = await _database.getWeekStatuses(start);
    final statuses = {
      for (final habit in habits)
        habit.id: weekStatuses[habit.id] ?? <DateTime, HabitDayStatus?>{},
    };
    if (!mounted) return;
    setState(() {
      _sundayStart = sunday;
      _weekStart = start;
      _habits = habits;
      _statuses = statuses;
      _loading = false;
    });
  }

  List<DateTime> get _week => List.generate(
    7,
    (i) => DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i),
  );

  Future<void> _setDayStatus(
    Habit habit,
    DateTime date,
    HabitDayStatus status,
  ) async {
    await _database.setStatus(habit.id, date, status);
    if (!mounted) return;
    setState(() => _statuses[habit.id]![date] = status);
  }

  Future<void> _showDayMenu(
    Habit habit,
    DateTime date,
    BuildContext anchor,
  ) async {
    final box = anchor.findRenderObject() as RenderBox;
    final position = box.localToGlobal(Offset.zero);
    final selected = await showMenu<HabitDayStatus>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy + box.size.height,
        position.dx + box.size.width,
        0,
      ),
      color: const Color(0xFF30353B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 8,
      items: const [
        PopupMenuItem(
          value: HabitDayStatus.complete,
          child: _MenuStatus(
            icon: Icons.check,
            label: 'Complete',
            color: Color(0xFF35B97F),
          ),
        ),
        PopupMenuItem(
          value: HabitDayStatus.incomplete,
          child: _MenuStatus(
            icon: Icons.close,
            label: 'Incomplete',
            color: Color(0xFFF43F5E),
          ),
        ),
        PopupMenuItem(
          value: HabitDayStatus.skipped,
          child: _MenuStatus(
            icon: Icons.remove,
            label: 'Skip',
            color: Color(0xFFE7B94B),
          ),
        ),
      ],
    );
    if (selected != null) await _setDayStatus(habit, date, selected);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final labels = _sundayStart
        ? [...weekdayLabels.skip(6), ...weekdayLabels.take(6)]
        : weekdayLabels;
    return AppShell(
      title: 'Habits',
      selectedIndex: 1,
      actions: [
        IconButton(
          onPressed: () async {
            await Navigator.pushNamed(context, NewHabitScreen.routeName);
            _load();
          },
          tooltip: 'New habit',
          icon: const Icon(Icons.add),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _habits.isEmpty
          ? Center(
              child: Text('No habits yet', style: theme.textTheme.titleMedium),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                Text(
                  'This week',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_dateLabel(_weekStart)} – ${_dateLabel(_weekStart.add(const Duration(days: 6)))}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                for (final habit in _habits)
                  _HabitCard(
                    habit: habit,
                    week: _week,
                    labels: labels,
                    statuses: _statuses[habit.id] ?? {},
                    onTap: () => Navigator.pushNamed(
                      context,
                      HabitStatsScreen.routeName,
                      arguments: habit.id,
                    ),
                    onDayTap: (date, anchor) =>
                        _showDayMenu(habit, date, anchor),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    await Navigator.pushNamed(
                      context,
                      NewHabitScreen.routeName,
                    );
                    _load();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('New habit'),
                ),
              ],
            ),
    );
  }

  String _dateLabel(DateTime date) => '${date.month}/${date.day}';
}

class _HabitCard extends StatelessWidget {
  const _HabitCard({
    required this.habit,
    required this.week,
    required this.labels,
    required this.statuses,
    required this.onTap,
    required this.onDayTap,
  });
  final Habit habit;
  final List<DateTime> week;
  final List<String> labels;
  final Map<DateTime, HabitDayStatus?> statuses;
  final VoidCallback onTap;
  final void Function(DateTime, BuildContext) onDayTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        habit.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      _frequencyLabel(habit),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: List.generate(7, (index) {
                    final date = week[index];
                    return Expanded(
                      child: Builder(
                        builder: (anchor) {
                          final status = statuses[date];
                          final color = status == HabitDayStatus.complete
                              ? const Color(0xFF35B97F)
                              : status == HabitDayStatus.incomplete
                              ? const Color(0xFFF43F5E)
                              : status == HabitDayStatus.skipped
                              ? const Color(0xFFE7B94B)
                              : theme.colorScheme.onSurfaceVariant;
                          return InkWell(
                            onTap: () => onDayTap(date, anchor),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                children: [
                                  Text(
                                    labels[index],
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surface,
                                      shape: BoxShape.circle,
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x550F1215),
                                          offset: Offset(3, 3),
                                          blurRadius: 5,
                                        ),
                                        BoxShadow(
                                          color: Color(0x1853595F),
                                          offset: Offset(-3, -3),
                                          blurRadius: 5,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      status == HabitDayStatus.complete
                                          ? Icons.check
                                          : status == HabitDayStatus.incomplete
                                          ? Icons.close
                                          : status == HabitDayStatus.skipped
                                          ? Icons.remove
                                          : Icons.circle_outlined,
                                      size: status == null ? 12 : 18,
                                      color: color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _frequencyLabel(Habit habit) => switch (habit.frequency) {
    HabitFrequency.daily => 'Daily',
    HabitFrequency.weekly => 'Weekly',
    HabitFrequency.monthly => 'Monthly',
    HabitFrequency.custom => 'Every ${habit.frequencyValue} days',
  };
}

class _MenuStatus extends StatelessWidget {
  const _MenuStatus({
    required this.icon,
    required this.label,
    required this.color,
  });
  final IconData icon;
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(width: 12),
      Text(label),
    ],
  );
}
