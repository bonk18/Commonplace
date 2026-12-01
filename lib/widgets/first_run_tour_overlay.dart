import 'package:material_ui/material_ui.dart';

import '../screens/home_screen.dart';
import '../screens/habit_tracker_screen.dart';
import '../screens/todo_screen.dart';
import '../screens/calendar_screen.dart';
import '../screens/plans_screen.dart';
import '../services/first_run_tour.dart';

class FirstRunTourOverlay extends StatelessWidget {
  const FirstRunTourOverlay({super.key, required this.step});

  final int step;

  static const routes = [
    HomeScreen.routeName,
    HabitTrackerScreen.routeName,
    TodoScreen.routeName,
    CalendarScreen.routeName,
    PlansScreen.routeName,
  ];
  static const titles = [
    'Welcome to Commonplace',
    'Habits',
    'Todo',
    'Calendar',
    'Plans',
  ];
  static const descriptions = [
    'Your space for the things you do and the things you are building. Everything here works offline. The + button creates a task or calendar entry.',
    'Keep routines in view, mark your days, and watch your progress grow.',
    'Collect your next actions in sections. Dated todos also appear in Calendar; Plans never add todos automatically.',
    'See events, dated todos and plan tasks together. You can set local reminders for your own dated entries.',
    'Break bigger goals into tracks, phases, tasks and milestones. Build a plan here or import one; it stays separate from Todo.',
  ];

  Future<void> _finish(BuildContext context) async {
    await FirstRunTour.instance.finish();
    if (context.mounted &&
        ModalRoute.of(context)?.settings.name != HomeScreen.routeName) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        HomeScreen.routeName,
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        const Positioned.fill(
          child: ModalBarrier(color: Color(0x99000000), dismissible: false),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 136,
          child: Material(
            color: const Color(0xFF252A30),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${step + 1} of ${routes.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(titles[step], style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(descriptions[step], style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => _finish(context),
                        child: const Text('Skip tour'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          if (step == routes.length - 1) {
                            _finish(context);
                          } else {
                            FirstRunTour.instance.step.value = step + 1;
                            Navigator.pushReplacementNamed(
                              context,
                              routes[step + 1],
                            );
                          }
                        },
                        child: Text(
                          step == routes.length - 1 ? 'Finish' : 'Next',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
