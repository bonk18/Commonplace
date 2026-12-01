import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_app/screens/calendar_screen.dart';
import 'package:notification_app/screens/plan_detail_screen.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/plan_store.dart';
import 'package:notification_app/services/todo_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('dated plan task appears in Calendar and opens its plan', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('noti-plan-calendar-'),
    ))!;
    final manager = AppDatabase(
      pathOverride: '${dir.path}/app.db',
      factory: databaseFactoryFfi,
    );
    final plans = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => plans.createPlan('Reading')))!;
    final phase =
        (await tester.runAsync(
              () => plans.detail(id),
            ))!['phases']!.single['uuid']
            as String;
    final today = AppDatabase.dateKey(DateTime.now());
    await tester.runAsync(
      () => plans.add('plan_tasks', phase, 'Finish chapter', targetDate: today),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CalendarScreen(
          todoDatabase: TodoDatabase(manager: manager),
          planStore: plans,
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('Finish chapter'), findsOneWidget);
    expect(find.textContaining('Finish by: $today'), findsOneWidget);
    await tester.tap(find.text('Finish chapter'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    expect(find.byType(PlanDetailScreen), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agenda').last);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.text('Finish chapter'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
    await tester.runAsync(() => dir.delete(recursive: true));
  });
}
