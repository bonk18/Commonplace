import 'package:material_ui/material_ui.dart';

import '../screens/calendar_screen.dart';
import '../screens/home_screen.dart';
import '../screens/plans_screen.dart';
import '../screens/habit_tracker_screen.dart';
import '../screens/todo_screen.dart';
import '../services/first_run_tour.dart';
import 'first_run_tour_overlay.dart';
import 'create_todo_dialog.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.selectedIndex = 0,
    this.showAppBar = true,
    this.allowBack = false,
    this.onCreateTodo,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final int selectedIndex;
  final bool showAppBar;
  final bool allowBack;
  final Future<void> Function()? onCreateTodo;

  static const _destinations = <String>[
    HomeScreen.routeName,
    HabitTrackerScreen.routeName,
    TodoScreen.routeName,
    TodoScreen.routeName,
    CalendarScreen.routeName,
    PlansScreen.routeName,
  ];
  static const _icons = <IconData>[
    Icons.home_outlined,
    Icons.track_changes_outlined,
    Icons.add,
    Icons.checklist_outlined,
    Icons.calendar_month_outlined,
    Icons.route_outlined,
  ];
  static const _labels = <String>[
    'Home',
    'Habits',
    'Create to-do item',
    'Todo',
    'Calendar',
    'Plans',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHome =
        ModalRoute.of(context)?.settings.name == HomeScreen.routeName;
    final canLeaveNormally = isHome || allowBack;
    void returnHome() => Navigator.pushNamedAndRemoveUntil(
      context,
      HomeScreen.routeName,
      (_) => false,
    );
    return PopScope<Object?>(
      canPop: canLeaveNormally,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && FirstRunTour.instance.step.value != null) {
          FirstRunTour.instance.finish().then((_) {
            if (context.mounted && !isHome) returnHome();
          });
          return;
        }
        if (!didPop && !canLeaveNormally) returnHome();
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: showAppBar
                ? AppBar(
                    backgroundColor: Colors.transparent,
                    automaticallyImplyLeading: false,
                    leading: isHome
                        ? null
                        : allowBack
                        ? (Navigator.canPop(context)
                              ? IconButton(
                                  onPressed: () => Navigator.pop(context),
                                  icon: const Icon(Icons.arrow_back),
                                )
                              : null)
                        : IconButton(
                            onPressed: returnHome,
                            icon: const Icon(Icons.arrow_back),
                          ),
                    title: Text(title),
                    actions: actions,
                  )
                : null,
            body: body,
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Builder(
                  builder: (context) {
                    final buttons = List.generate(_destinations.length, (
                      index,
                    ) {
                      final selected = index == selectedIndex;
                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            if (index == 2) {
                              final createTodo = onCreateTodo;
                              if (createTodo != null) {
                                createTodo();
                              } else {
                                showCreateTodoDialog(context);
                              }
                            } else if (!selected) {
                              Navigator.pushReplacementNamed(
                                context,
                                _destinations[index],
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: index == 2 ? 56 : 44,
                            height: index == 2 ? 56 : 44,
                            decoration: BoxDecoration(
                              color: index == 2
                                  ? theme.colorScheme.primary.withValues(
                                      alpha: theme.colorScheme.surface.a,
                                    )
                                  : theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(
                                index == 2 ? 28 : 16,
                              ),
                              boxShadow: index == 2
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: const Color(0x660F1215)
                                            .withValues(
                                              alpha:
                                                  0.4 *
                                                  theme.colorScheme.surface.a,
                                            ),
                                        offset: const Offset(4, 4),
                                        blurRadius: 8,
                                      ),
                                      BoxShadow(
                                        color: const Color(0x1A53595F)
                                            .withValues(
                                              alpha:
                                                  0.1 *
                                                  theme.colorScheme.surface.a,
                                            ),
                                        offset: const Offset(-4, -4),
                                        blurRadius: 8,
                                      ),
                                    ],
                            ),
                            child: Tooltip(
                              message: _labels[index],
                              child: Icon(
                                _icons[index],
                                size: index == 2 ? 20 : 18,
                                color: index == 2
                                    ? (theme.colorScheme.surface.a < 0.55
                                          ? theme.colorScheme.onSurface
                                          : theme.colorScheme.onPrimary)
                                    : selected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      );
                    });
                    return SizedBox(
                      height: 108,
                      child: Stack(
                        children: [
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final index in [0, 1, 3, 4, 5])
                                  buttons[index],
                              ],
                            ),
                          ),
                          Align(
                            alignment: Alignment.topCenter,
                            child: buttons[2],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          ValueListenableBuilder<int?>(
            valueListenable: FirstRunTour.instance.step,
            builder: (context, step, _) =>
                step != null &&
                    FirstRunTourOverlay.routes[step] ==
                        ModalRoute.of(context)?.settings.name
                ? FirstRunTourOverlay(step: step)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
