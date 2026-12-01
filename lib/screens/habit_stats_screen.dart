import 'package:material_ui/material_ui.dart';

import '../models/habit.dart';
import '../services/habit_database.dart';
import '../widgets/app_shell.dart';

class HabitStatsScreen extends StatefulWidget {
  const HabitStatsScreen({super.key, required this.habitId});
  static const routeName = '/habits/stats';
  final int habitId;
  @override
  State<HabitStatsScreen> createState() => _HabitStatsScreenState();
}

class _HabitStatsScreenState extends State<HabitStatsScreen> {
  final _database = HabitDatabase.instance;
  Habit? _habit;
  double _rate = 0;
  Map<DateTime, HabitDayStatus> _entries = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final habits = await _database.getHabits();
    final matching = habits.where((habit) => habit.id == widget.habitId);
    if (matching.isEmpty) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final habit = matching.first;
    final rate = await _database.completionRate(habit.id);
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - 364);
    final entries = await _database.getEntries(habit.id, from, now);
    if (!mounted) return;
    setState(() {
      _habit = habit;
      _rate = rate;
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _delete() async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete habit?'),
        content: Text('“${_habit!.name}” and its history will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete == true) {
      await _database.deleteHabit(widget.habitId);
      if (mounted) {
        Navigator.pop(context, true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading || _habit == null) {
      return AppShell(
        title: 'Stats',
        selectedIndex: 1,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final today = DateTime.now();
    final firstDay = DateTime(today.year, today.month, today.day - 364);
    final days = List.generate(
      365,
      (i) => DateTime(firstDay.year, firstDay.month, firstDay.day + i),
    );
    return AppShell(
      title: 'Stats',
      selectedIndex: 1,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            _habit!.name,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          _Panel(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_rate.round()}%',
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Completion rate',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 56,
                  height: 56,
                  child: CircularProgressIndicator(
                    value: _rate / 100,
                    strokeWidth: 5,
                    backgroundColor: const Color(0xFF3A4148),
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YEARLY ACTIVITY',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final day in days)
                      _ActivityCell(status: _entries[day]),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'Less',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                    for (final color in const [
                      Color(0xFF394047),
                      Color(0xFF226A58),
                      Color(0xFF35B97F),
                    ])
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    Text(
                      'More',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FREQUENCY',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _frequencyLabel(_habit!),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: _delete,
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.secondary,
            ),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete habit'),
          ),
        ],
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

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      boxShadow: const [
        BoxShadow(
          color: Color(0x660F1215),
          offset: Offset(4, 4),
          blurRadius: 8,
        ),
        BoxShadow(
          color: Color(0x1A53595F),
          offset: Offset(-4, -4),
          blurRadius: 8,
        ),
      ],
    ),
    child: child,
  );
}

class _ActivityCell extends StatelessWidget {
  const _ActivityCell({required this.status});
  final HabitDayStatus? status;
  @override
  Widget build(BuildContext context) {
    final color = status == HabitDayStatus.complete
        ? const Color(0xFF35B97F)
        : status == HabitDayStatus.incomplete
        ? const Color(0xFFF43F5E)
        : status == HabitDayStatus.skipped
        ? const Color(0xFFE7B94B)
        : const Color(0xFF394047);
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
