import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_app/models/todo_item.dart';
import 'package:notification_app/screens/todo_screen.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:notification_app/services/todo_sections.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets(
    'compact To-Do sections show blue names, counts and dated cards',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('noti-todo-layout-'),
      ))!;
      final manager = AppDatabase(
        pathOverride: '${dir.path}/app.db',
        factory: databaseFactoryFfi,
      );
      final tasks = TodoDatabase(manager: manager);
      final sections = TodoSections(manager: manager);
      final sectionId = (await tester.runAsync(
        () => sections.create('Study'),
      ))!;
      await tester.runAsync(
        () => tasks.insertTask(
          TodoItem(
            title: 'Review loops',
            description: 'Practice questions',
            sectionId: sectionId,
          ),
        ),
      );
      await tester.runAsync(
        () => tasks.insertTask(
          TodoItem(
            title: 'Finish notes',
            description: 'Keep this detail',
            sectionId: sectionId,
            scheduledDate: DateTime(2020, 1, 1),
          ),
        ),
      );
      await tester.runAsync(
        () => tasks.insertTask(
          const TodoItem(title: 'General task', description: 'One more item'),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF06B6D4),
              secondary: Color(0xFFF43F5E),
              surface: Color(0xFF292D32),
            ),
          ),
          home: TodoScreen(todoDatabase: tasks, sections: sections),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(find.text('3 pending · 0 completed'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Study')).style!.color,
        const Color(0xFF06B6D4),
      );
      expect(find.text('2'), findsOneWidget);
      final countGap =
          tester.getTopLeft(find.text('2')).dx -
          tester.getTopRight(find.text('Study')).dx;
      expect(countGap, inInclusiveRange(6, 20));
      for (var index = 0; index < 2; index++) {
        expect(
          800 -
              tester
                  .getTopRight(find.byIcon(Icons.keyboard_arrow_up).at(index))
                  .dx,
          inInclusiveRange(16, 28),
        );
      }
      expect(find.text('Review loops'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Finish notes')).dy -
            tester.getTopLeft(find.text('Review loops')).dy,
        lessThan(90),
      );
      expect(find.text('Practice questions'), findsNothing);
      expect(find.text('1 Jan 2020'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('1 Jan 2020')).style!.color,
        const Color(0xFFF43F5E),
      );
      expect(find.byTooltip('Task options'), findsNWidgets(3));
      final menu = find.byTooltip('Task options').at(1);
      final card = find
          .ancestor(of: menu, matching: find.byType(Container))
          .first;
      expect(
        tester.getRect(card).right -
            tester
                .getCenter(
                  find.descendant(
                    of: menu,
                    matching: find.byIcon(Icons.more_vert),
                  ),
                )
                .dx,
        lessThanOrEqualTo(26),
      );
      await tester.tap(find.text('Study'));
      await tester.pump();
      expect(find.text('Review loops'), findsNothing);
      expect(find.text('General task'), findsOneWidget);
      await tester.tap(find.text('Study'));
      await tester.pump();
      expect(find.text('Review loops'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => manager.close());
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );
}
