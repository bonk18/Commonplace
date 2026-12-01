import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_app/screens/plans_screen.dart';
import 'package:notification_app/screens/plan_detail_screen.dart';
import 'package:notification_app/screens/plan_timeline_screen.dart';
import 'package:notification_app/services/app_database.dart';
import 'package:notification_app/services/plan_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late AppDatabase manager;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noti-plan-ui-');
    manager = AppDatabase(
      pathOverride: '${dir.path}/app.db',
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });

  testWidgets(
    'manual plan shows the task path and quick add saves to its phase',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = PlanStore(manager: manager);
      final id = (await tester.runAsync(() => store.createPlan('Writing')))!;
      final phaseId = (await tester.runAsync(
        () => store.detail(id),
      ))!['phases']!.single['uuid'];
      await tester.pumpWidget(
        MaterialApp(
          home: PlanDetailScreen(planId: id, store: store),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(
        find.text('Each track contains phases. Tasks go inside a phase.'),
        findsOneWidget,
      );
      expect(find.text('Track · 0 / 0 tasks'), findsOneWidget);
      expect(find.text('Phase · 0 / 0 tasks'), findsNothing);
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.text('Phase · 0 / 0 tasks'), findsOneWidget);
      expect(find.text('Add task to phase'), findsNothing);
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Add task to phase'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add task'));
      await tester.pumpAndSettle();
      expect(find.text('Add task to Tasks'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'Draft outline');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      expect(find.text('Draft outline'), findsOneWidget);
      expect(
        (await tester.runAsync(
          () => store.detail(id),
        ))!['tasks']!.single['phase_uuid'],
        phaseId,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => manager.close());
    },
  );

  testWidgets('quick add chooses a track and creates its first phase', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Writing')))!;
    final trackId = (await tester.runAsync(
      () => store.add('plan_tracks', id, 'Research'),
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add task'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a track'), findsOneWidget);
    await tester.tap(find.text('Research').last);
    await tester.pumpAndSettle();
    expect(find.text('Add task to Research'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'Find sources');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    final detail = (await tester.runAsync(() => store.detail(id)))!;
    final phase = detail['phases']!.singleWhere(
      (p) => p['track_uuid'] == trackId,
    );
    expect(phase['title'], 'Tasks');
    expect(detail['tasks']!.single['phase_uuid'], phase['uuid']);
    expect(find.text('Find sources'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('new task date is optional and labeled Finish by', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(
      () => store.createPlan('Deadline test'),
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add task'));
    await tester.pumpAndSettle();
    expect(find.text('Finish by: Not set'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'Submit draft');
    await tester.tap(find.text('Finish by: Not set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final today = DateTime.now();
    final date =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    expect(find.text('Finish by: $date'), findsOneWidget);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    final savedTask = (await tester.runAsync(
      () => store.detail(id),
    ))!['tasks']!.single;
    expect(savedTask['title'], 'Submit draft');
    expect(savedTask['target_date'], date);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('timeline follows track and phase order and shows dates', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Roadmap')))!;
    final phase =
        (await tester.runAsync(
              () => store.detail(id),
            ))!['phases']!.single['uuid']
            as String;
    await tester.runAsync(() => store.add('plan_tasks', phase, 'Undated step'));
    await tester.runAsync(
      () => store.add(
        'plan_tasks',
        phase,
        'Dated step',
        targetDate: '2026-12-18',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    final timeline = find.byTooltip('View timeline');
    final edit = find.byTooltip('Edit plan');
    expect(
      tester.getTopLeft(timeline).dx,
      lessThan(tester.getTopLeft(edit).dx),
    );
    await tester.tap(timeline);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    expect(find.byType(PlanTimelineScreen), findsOneWidget);
    expect(find.text('Finish by: 2026-12-18'), findsOneWidget);
    final trackText = tester.widget<Text>(find.text('General'));
    final phaseText = tester.widget<Text>(find.text('Tasks'));
    expect(trackText.style?.color, const Color(0xFF64B5F6));
    expect(trackText.style?.fontSize, 18);
    expect(phaseText.style?.color, isNot(const Color(0xFF64B5F6)));
    expect(phaseText.style?.fontSize, 18);
    expect(
      tester.getTopLeft(find.text('General')).dy,
      lessThan(tester.getTopLeft(find.text('Tasks')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Tasks')).dy,
      lessThan(tester.getTopLeft(find.text('Undated step')).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('completion bars are green on dashboard and detail', (
    tester,
  ) async {
    final store = PlanStore(manager: manager);
    await tester.runAsync(() => store.createPlan('Green bar'));
    await tester.pumpWidget(MaterialApp(home: PlansScreen(store: store)));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .color,
      const Color(0xFF4CAF50),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .backgroundColor,
      const Color(0xFF4B5258),
    );
    await tester.tap(find.text('Green bar'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .color,
      const Color(0xFF4CAF50),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .backgroundColor,
      const Color(0xFF4B5258),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('create plan dialog cancel and save dismiss without errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PlansScreen(store: PlanStore(manager: manager)),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.tap(find.text('Create plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      await tester.runAsync(
        () async => (await manager.database).query('plans'),
      ),
      isEmpty,
    );

    await tester.tap(find.text('Create plan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'New plan');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 20 && find.byType(PlanDetailScreen).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(PlanDetailScreen), findsOneWidget);
    expect(
      (await tester.runAsync(
        () async => (await manager.database).query('plans'),
      ))!.length,
      1,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('detail edit and resource dialogs dismiss safely', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Original')))!;
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    await tester.tap(find.byTooltip('Edit plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Edit plan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Renamed');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      (await tester.runAsync(() => store.detail(id)))!['plans']!.first['title'],
      'Renamed',
    );
    await tester.tap(find.text('Add plan resource'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('milestone creation and in-place resource editing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Launch')))!;
    await tester.runAsync(
      () => store.addResource(
        'plan',
        id,
        'Old link',
        type: 'website',
        url: 'https://example.com/old',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Add milestone'));
    await tester.tap(find.text('Add milestone'));
    await tester.pumpAndSettle();
    expect(find.text('Target date: Not set'), findsOneWidget);
    expect(find.text('Milestone title'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'Beta release');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(
      (await tester.runAsync(
        () => store.detail(id),
      ))!['milestones']!.single['title'],
      'Beta release',
    );
    await tester.ensureVisible(find.byTooltip('Edit resource'));
    await tester.tap(find.byTooltip('Edit resource'));
    await tester.pumpAndSettle();
    expect(find.text('Edit resource'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'New link',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'URL (optional)'),
      'https://example.com/new',
    );
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final resource = (await tester.runAsync(
      () => store.detail(id),
    ))!['resources']!.single;
    expect(resource['title'], 'New link');
    expect(resource['url'], 'https://example.com/new');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('track and phase menus reorder siblings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Order')))!;
    final firstTrack =
        (await tester.runAsync(
              () => store.detail(id),
            ))!['tracks']!.single['uuid']
            as String;
    await tester.runAsync(() => store.add('plan_tracks', id, 'Second track'));
    await tester.runAsync(
      () => store.add('plan_phases', firstTrack, 'Second phase'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Options for Second track'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(
        () => store.detail(id),
      ))!['tracks']!.first['title'],
      'Second track',
    );
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Options for Second phase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    final phases = (await tester.runAsync(() => store.detail(id)))!['phases']!;
    expect(
      phases.where((p) => p['track_uuid'] == firstTrack).first['title'],
      'Second phase',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('manual task completion updates detail progress', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = PlanStore(manager: manager);
    final id = (await tester.runAsync(() => store.createPlan('Manual plan')))!;
    final before = (await tester.runAsync(() => store.detail(id)))!;
    await tester.runAsync(
      () => store.add(
        'plan_tasks',
        before['phases']!.single['uuid'] as String,
        'First task',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlanDetailScreen(planId: id, store: store),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('0 / 1 tasks · 0.0%'), findsOneWidget);
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('First task'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(
      (await tester.runAsync(() => store.progress(id)))!['plan']!['completed'],
      1,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });

  testWidgets('import preview, cancellation, validation error and confirmation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PlansScreen(store: PlanStore(manager: manager)),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(
      find.text(
        'No plans yet. Create one manually or import a formatted plan.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Import plan'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Copy formatting prompt'), findsOneWidget);
    final json = File('docs/examples/simple_plan_v1.json').readAsStringSync();
    await tester.enterText(find.byType(TextField).last, '{broken');
    await tester.ensureVisible(find.text('Validate and preview'));
    await tester.tap(find.text('Validate and preview'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Copy correction prompt'), findsOneWidget);
    expect(find.text('{broken'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, json);
    await tester.ensureVisible(find.text('Validate and preview'));
    await tester.tap(find.text('Validate and preview'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('Prepare for a local 5K'), findsOneWidget);
    expect(
      await tester.runAsync(
        () async => (await manager.database).query('plans'),
      ),
      isEmpty,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('confirmPlanImport')));
    await tester.tap(find.byKey(const ValueKey('confirmPlanImport')));
    await tester.pumpAndSettle();
    expect(find.text('Import this plan?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(
        () async => (await manager.database).query('plans'),
      ),
      isEmpty,
    );
    // Import's transactional commit and persistence are covered by plan_store_test.dart.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => manager.close());
  });
}
