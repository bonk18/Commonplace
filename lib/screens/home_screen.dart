import 'package:material_ui/material_ui.dart';

import '../services/habit_database.dart';
import '../widgets/app_shell.dart';
import 'calendar_screen.dart';
import 'habit_tracker_screen.dart';
import 'plans_screen.dart';
import 'settings_screen.dart';
import 'todo_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  static const routeName = '/';

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _userName = 'Atlas';

  @override
  void initState() {
    super.initState();
    HabitDatabase.instance.getUserName().then((name) {
      if (mounted) setState(() => _userName = name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sections = <_HomeSection>[
      _HomeSection(
        'Habits',
        Icons.track_changes_outlined,
        'Build routines one day at a time',
        HabitTrackerScreen.routeName,
      ),
      _HomeSection(
        'Plans',
        Icons.route_outlined,
        'Tracks, milestones and progress',
        PlansScreen.routeName,
      ),
      _HomeSection(
        'Todo',
        Icons.checklist_outlined,
        'Personal action items',
        TodoScreen.routeName,
      ),
      _HomeSection(
        'Calendar',
        Icons.calendar_month_outlined,
        'Scheduled tasks and events',
        CalendarScreen.routeName,
      ),
    ];

    return AppShell(
      title: 'Commonplace',
      actions: [
        IconButton(
          onPressed: () =>
              Navigator.pushNamed(context, SettingsScreen.routeName),
          tooltip: 'Profile',
          icon: const Icon(Icons.person_outline),
        ),
      ],
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _weekday(DateTime.now()),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Hello, $_userName',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Your workspace',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final section = sections[index];
                  return _SectionCard(
                    section: section,
                    onTap: () => Navigator.pushNamed(context, section.route),
                  );
                }, childCount: sections.length),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _weekday(DateTime date) => const [
    'MONDAY',
    'TUESDAY',
    'WEDNESDAY',
    'THURSDAY',
    'FRIDAY',
    'SATURDAY',
    'SUNDAY',
  ][date.weekday - 1];
}

class _HomeSection {
  const _HomeSection(this.title, this.icon, this.subtitle, this.route);
  final String title;
  final IconData icon;
  final String subtitle;
  final String route;
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.section,
    required this.onTap,
    this.wide = false,
  });
  final _HomeSection section;
  final VoidCallback onTap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = Icon(section.icon, size: 22, color: theme.colorScheme.primary);
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          section.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          section.subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(
                  0x660F1215,
                ).withValues(alpha: 0.4 * theme.colorScheme.surface.a),
                offset: const Offset(5, 5),
                blurRadius: 10,
              ),
              BoxShadow(
                color: const Color(
                  0x1853595F,
                ).withValues(alpha: 0.09 * theme.colorScheme.surface.a),
                offset: const Offset(-5, -5),
                blurRadius: 10,
              ),
            ],
          ),
          child: wide
              ? Row(
                  children: [
                    icon,
                    const SizedBox(width: 16),
                    Expanded(child: labels),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [icon, labels],
                ),
        ),
      ),
    );
  }
}
