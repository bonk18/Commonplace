import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/screens/calendar_screen.dart';
import 'package:notification_app/screens/todo_screen.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/plan_store.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:notification_app/services/todo_sections.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets(
    'dated To-Do appears in Calendar day and agenda; Calendar-only event stays out of To-Do',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('noti-todo-calendar-'),
      ))!;
      final manager = AppDatabase(
        pathOverride: '${dir.path}/app.db',
        factory: databaseFactoryFfi,
      );
      final todos = TodoDatabase(manager: manager);
      final today = DateTime.now();
      final date = DateTime(today.year, today.month, today.day);
      await tester.runAsync(
        () => todos.insertTask(
          TodoItem(
            title: 'Dated To-Do',
            description: 'From To-Do',
            scheduledDate: date,
          ),
        ),
      );
      await tester.runAsync(
        () => todos.insertTask(
          TodoItem(
            title: 'Calendar-only event',
            description: 'From Calendar',
            sourceType: TaskSource.calendar,
            scheduledDate: date,
            isPermanent: true,
          ),
        ),
      );
      expect(
        (await tester.runAsync(() => todos.getTasks()))!.map((t) => t.title),
        ['Dated To-Do'],
      );
      expect(
        (await tester.runAsync(
          () => todos.getTasksForDate(date),
        ))!.map((t) => t.title).toSet(),
        {'Dated To-Do', 'Calendar-only event'},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TodoScreen(
            todoDatabase: todos,
            sections: TodoSections(manager: manager),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(find.text('Dated To-Do'), findsOneWidget);
      expect(find.text('Calendar-only event'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: CalendarScreen(
            todoDatabase: todos,
            planStore: PlanStore(manager: manager),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(find.text('Dated To-Do'), findsOneWidget);
      expect(find.text('Calendar-only event'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agenda').last);
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump();
      expect(find.text('Dated To-Do'), findsOneWidget);
      expect(find.text('Calendar-only event'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => manager.close());
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );
}
