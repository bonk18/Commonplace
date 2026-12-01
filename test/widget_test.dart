import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:notification_app/main.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/widgets/todo_task_dialog.dart';
import 'package:notification_app/screens/plans_screen.dart';
import 'package:notification_app/widgets/wallpaper_background.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('home screen shows navigation entries', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NotificationManagerApp());

    await tester.pumpAndSettle();

    expect(find.text('Hello, Atlas'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.text('Habit Tracker'), findsOneWidget);
    expect(find.byTooltip('Profile'), findsOneWidget);
  });

  testWidgets('one bundled wallpaper stays behind all app screens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    expect(WallpaperBackground.assets, [
      for (var number = 1; number <= 10; number++)
        'assets/wallpapers/$number.webp',
    ]);
    for (final asset in WallpaperBackground.assets) {
      expect((await rootBundle.load(asset)).lengthInBytes, greaterThan(0));
    }
    final chosen = WallpaperBackground.selectedAsset;
    expect(WallpaperBackground.assets, contains(chosen));
    await tester.pumpWidget(const NotificationManagerApp());
    final first = tester.widget<Image>(find.byType(Image).first);
    expect((first.image as AssetImage).assetName, chosen);
    final theme = Theme.of(tester.element(find.byType(WallpaperBackground)));
    expect(theme.colorScheme.surface.a, closeTo(0.85, 0.01));
    expect(theme.iconTheme.opacity, 0.85);
    await tester.tap(find.byTooltip('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final next = tester.widget<Image>(find.byType(Image).first);
    expect((next.image as AssetImage).assetName, chosen);
  });

  testWidgets('tapping tasks opens tasks placeholder', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NotificationManagerApp());

    await tester.ensureVisible(find.text('Tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Tasks page placeholder. Prioritized notifications will appear here later.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping to-do list opens todo page with add action', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NotificationManagerApp());

    await tester.scrollUntilVisible(
      find.text('To-Do List'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('To-Do List'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('To-Do List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('To-Do List'), findsAtLeastNWidgets(1));
    expect(find.byTooltip('Add Task'), findsNothing);
    expect(find.byTooltip('Create to-do item'), findsAtLeastNWidgets(1));
  });

  testWidgets('center create dialog closes without disposing live fields', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NotificationManagerApp());
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('New task'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('New task'), findsNothing);
    expect(find.text('Hello, Atlas'), findsOneWidget);
  });

  testWidgets('create dialog offers calendar event fields', (tester) async {
    await tester.pumpWidget(const NotificationManagerApp());
    await tester.tap(find.byTooltip('Create to-do item'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Calendar'), findsOneWidget);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('New calendar entry'), findsOneWidget);
    expect(find.text('Event name'), findsOneWidget);
    expect(find.text('Repeat'), findsOneWidget);
    expect(find.text('All-day'), findsOneWidget);
    expect(find.text('Location (optional)'), findsOneWidget);
    expect(
      tester.getSize(find.byType(DropdownButtonFormField<String>)).width,
      lessThanOrEqualTo(240),
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annually').last);
    await tester.pumpAndSettle();
    expect(find.text('Annually'), findsOneWidget);
  });

  testWidgets('dated task offers explicit additional reminder', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodoTaskDialog(
            task: TodoItem(
              title: 'Example',
              description: 'Details',
              scheduledDate: DateTime(2027, 1, 1),
              reminderTime: '11:50',
            ),
            onSave: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remind at 11:50 AM'), findsOneWidget);
    expect(find.byTooltip('Remove reminder'), findsOneWidget);
    expect(find.byTooltip('Add another reminder'), findsOneWidget);
  });

  testWidgets('calendar custom reminder opens time picker', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodoTaskDialog(
            task: TodoItem(
              title: 'Example',
              description: 'Details',
              sourceType: TaskSource.calendar,
              scheduledDate: DateTime(2027, 1, 1),
              reminderTime: '12:00',
            ),
            onSave: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Add reminder'));
    await tester.tap(find.text('Add reminder'));
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(find.text('At time'), findsNothing);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });

  testWidgets('Plans is reachable from the bottom navigation', (tester) async {
    await tester.pumpWidget(const NotificationManagerApp());
    await tester.tap(find.byTooltip('Plans'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Plans'), findsOneWidget);
    expect(find.byType(PlansScreen), findsOneWidget);
  });

  testWidgets('settings confirms the always-on dark theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const NotificationManagerApp());

    await tester.tap(find.byTooltip('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Dark theme'), findsOneWidget);
    expect(find.text('Always on'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Name shown on Home'), findsNothing);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Name shown on Home'), findsOneWidget);
    expect(find.text('Save name'), findsOneWidget);
  });
}
