import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'screens/calendar_screen.dart';
import 'screens/home_screen.dart';
import 'screens/habit_stats_screen.dart';
import 'screens/habit_tracker_screen.dart';
import 'screens/new_habit_screen.dart';
import 'screens/plans_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/todo_screen.dart';
import 'services/app_database.dart';
import 'services/appearance_settings.dart';
import 'services/first_run_tour.dart';
import 'services/reminder_service.dart';
import 'widgets/wallpaper_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  runApp(const NotificationManagerApp());
}

class NotificationManagerApp extends StatefulWidget {
  const NotificationManagerApp({super.key});

  @override
  State<NotificationManagerApp> createState() => _NotificationManagerAppState();
}

class _NotificationManagerAppState extends State<NotificationManagerApp>
    with WidgetsBindingObserver {
  int _dataGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadAppearance());
    unawaited(_loadTour());
    unawaited(_refreshLocalData());
  }

  Future<void> _loadAppearance() async {
    try {
      await AppearanceSettings.instance.load();
    } catch (error) {
      debugPrint('Could not load appearance: $error');
    }
  }

  Future<void> _loadTour() async {
    try {
      await FirstRunTour.instance.load();
    } catch (error) {
      debugPrint('Could not load first-run tour: $error');
    }
  }

  Future<void> _refreshLocalData() async {
    try {
      final manager = AppDatabase.instance;
      await manager.expireCalendarEntries(await manager.database);
      await ReminderService.instance.reconcile();
    } catch (error) {
      debugPrint('Could not refresh local data: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshLocalData());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onDataRestored() {
    unawaited(_loadAppearance());
    setState(() => _dataGeneration++);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppearanceSettings.instance.opacityPercent,
      builder: (context, percent, _) => MaterialApp(
        key: ValueKey(_dataGeneration),
        title: 'Commonplace',
        themeAnimationDuration: Duration.zero,
        builder: (context, navigator) =>
            WallpaperBackground(child: navigator ?? const SizedBox.shrink()),
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF292D32),
          iconTheme: const IconThemeData(opacity: 0.85),
          colorScheme: ColorScheme.dark(
            primary: const Color(0xFF06B6D4),
            secondary: const Color(0xFFF43F5E),
            surface: const Color(0xFF292D32).withValues(alpha: percent / 100),
            surfaceContainerHighest: const Color(
              0xFF30353B,
            ).withValues(alpha: percent / 100),
            onSurface: const Color(0xFFE1E5E9),
            onSurfaceVariant: const Color(0xFF91A0B5),
            outline: const Color(0xFF59616B),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF292D32),
            foregroundColor: Color(0xFFE1E5E9),
            elevation: 0,
            iconTheme: IconThemeData(opacity: 0.85),
            centerTitle: true,
          ),
          cardTheme: CardThemeData(
            color: const Color(0xFF292D32).withValues(alpha: percent / 100),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          useMaterial3: true,
        ),
        initialRoute: HomeScreen.routeName,
        onGenerateRoute: (settings) {
          final pages = <String, WidgetBuilder>{
            HomeScreen.routeName: (_) => const HomeScreen(),
            TasksScreen.routeName: (_) => const TasksScreen(),
            HabitTrackerScreen.routeName: (_) => const HabitTrackerScreen(),
            NewHabitScreen.routeName: (_) => const NewHabitScreen(),
            HabitStatsScreen.routeName: (context) => HabitStatsScreen(
              habitId: ModalRoute.of(context)!.settings.arguments as int,
            ),
            TodoScreen.routeName: (_) => const TodoScreen(),
            CalendarScreen.routeName: (_) => const CalendarScreen(),
            PlansScreen.routeName: (_) => const PlansScreen(),
            SettingsScreen.routeName: (_) =>
                SettingsScreen(onDataRestored: _onDataRestored),
          };
          final page = pages[settings.name];
          if (page == null) return null;
          return _AppPageRoute(settings, page);
        },
      ),
    );
  }
}

class _AppPageRoute extends PageRouteBuilder<dynamic> {
  _AppPageRoute(RouteSettings settings, WidgetBuilder page)
    : super(
        settings: settings,
        transitionDuration: const Duration(milliseconds: 190),
        reverseTransitionDuration: const Duration(milliseconds: 160),
        pageBuilder: (context, _, _) => page(context),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(
              opacity: ReverseAnimation(
                CurvedAnimation(
                  parent: secondaryAnimation,
                  curve: Curves.easeOutCubic,
                ),
              ),
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
                child: child,
              ),
            ),
      );

  // Don't fade the screen underneath a dialog; only crossfade full pages.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is _AppPageRoute;
}
