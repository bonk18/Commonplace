import 'package:material_ui/material_ui.dart';

import '../models/habit.dart';
import '../services/habit_database.dart';
import '../widgets/app_shell.dart';

class NewHabitScreen extends StatefulWidget {
  const NewHabitScreen({super.key});
  static const routeName = '/habits/new';
  @override
  State<NewHabitScreen> createState() => _NewHabitScreenState();
}

class _NewHabitScreenState extends State<NewHabitScreen> {
  final _name = TextEditingController();
  HabitFrequency _frequency = HabitFrequency.daily;
  final _days = TextEditingController(text: '2');
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    final value = int.tryParse(_days.text) ?? 2;
    setState(() => _saving = true);
    await HabitDatabase.instance.createHabit(
      _name.text.trim(),
      _frequency,
      _frequency == HabitFrequency.custom ? value.clamp(1, 365) : 1,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppShell(
      title: 'New habit',
      selectedIndex: 1,
      allowBack: true,
      actions: [
        IconButton(
          onPressed: _saving ? null : _save,
          tooltip: 'Save habit',
          icon: const Icon(Icons.check),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Section(
            number: '01',
            title: 'Name of the habit',
            child: TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'e.g. Morning walk',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Section(
            number: '02',
            title: 'Frequency',
            child: Column(
              children: [
                DropdownButtonFormField<HabitFrequency>(
                  initialValue: _frequency,
                  borderRadius: BorderRadius.circular(16),
                  dropdownColor: const Color(0xFF30353B),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'Repeat',
                    labelStyle: TextStyle(color: theme.colorScheme.primary),
                    floatingLabelStyle: TextStyle(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  items: [
                    for (final frequency in HabitFrequency.values)
                      DropdownMenuItem(
                        value: frequency,
                        child: Text(switch (frequency) {
                          HabitFrequency.daily => 'Daily',
                          HabitFrequency.weekly => 'Weekly',
                          HabitFrequency.monthly => 'Monthly',
                          HabitFrequency.custom => 'Custom number of days',
                        }),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _frequency = value);
                  },
                ),
                if (_frequency == HabitFrequency.custom)
                  TextField(
                    controller: _days,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Repeat every (days)',
                      border: OutlineInputBorder(),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _Section(
            number: '03',
            title: 'Completion percentage',
            child: Text(
              'Your completion rate is based on completed and incomplete check-ins. Skipped days do not affect it. The selected frequency sets the habit’s schedule.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Create habit'),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.number,
    required this.title,
    required this.child,
  });
  final String number;
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                number,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Text(title, style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
