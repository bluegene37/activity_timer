import 'dart:io';

import 'package:activity_timer/controllers/timer_list_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/routes/app_pages.dart';
import 'package:activity_timer/routes/app_routes.dart';
import 'package:activity_timer/screens/edit_timer_screen.dart';
import 'package:activity_timer/screens/timer_list_screen.dart';
import 'package:activity_timer/screens/timer_screen.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/ui_messenger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'timer_list_reorder_custom_phase_test',
    );
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    await DatabaseService().init();

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
    messenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (message) async =>
          const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  setUp(setUpLocator);

  tearDown(() async {
    ActivitySessionService().clear();
    await resetLocator();
  });

  GoRouter timerListRouter(TimerSequence sequence) => GoRouter(
    navigatorKey: UiMessenger().navigatorKey,
    initialLocation: Routes.timerList,
    routes: [
      GoRoute(
        path: Routes.timerList,
        builder: (context, state) => TimerListScreen(sequence: sequence),
      ),
      ...AppPages.routes.where(
        (route) => route is GoRoute && route.path != Routes.timerList,
      ),
    ],
  );

  group('Duplicate timer regression & sanitization', () {
    test(
      'DatabaseService.addTimerToSequence does not duplicate an existing timer id',
      () async {
        final seq = TimerSequence(name: 'Custom', timers: []);
        await DatabaseService().createActivitySequence(seq);

        final step = ActivityTimer(
          name: 'Step 1',
          durationInSeconds: 30,
          phase: IntervalPhase.none,
        );
        await DatabaseService().addTimerToSequence(seq.id, step);
        await DatabaseService().addTimerToSequence(seq.id, step);

        final stored = await DatabaseService().getActivitySequence(seq.id);
        expect(stored!.timers, hasLength(1));
        expect(stored.timers.single.id, step.id);
      },
    );

    test(
      'sanitizeSequenceTimers removes exact duplicates and re-keys edited duplicates',
      () async {
        final sharedA = ActivityTimer(
          id: 'dup-a',
          name: 'Step A',
          durationInSeconds: 30,
          phase: IntervalPhase.work,
        );
        final sharedB = ActivityTimer(
          id: 'dup-b',
          name: 'Step B',
          durationInSeconds: 45,
          phase: IntervalPhase.rest,
        );
        final editedB = ActivityTimer(
          id: 'dup-b',
          name: 'Step B Edited',
          durationInSeconds: 60,
          phase: IntervalPhase.rest,
        );

        final seq = TimerSequence(
          name: 'Corrupted',
          timers: [sharedA, sharedA.copyWith(), sharedB, editedB],
        );
        await DatabaseService().createActivitySequence(seq);

        final controller = locator<TimerListController>();
        controller.load(seq);

        expect(controller.sequence.value.timers, hasLength(3));
        expect(
          controller.sequence.value.timers.map((t) => t.name).toList(),
          ['Step A', 'Step B', 'Step B Edited'],
        );
        final uniqueIds =
            controller.sequence.value.timers.map((t) => t.id).toSet();
        expect(uniqueIds, hasLength(3));
      },
    );

    testWidgets(
      'adding 3 empty phases via UI saves exactly 3 visible tiles and no duplicates',
      (tester) async {
        final seq = TimerSequence(name: 'My Routine', timers: []);
        await tester.runAsync(
          () => DatabaseService().createActivitySequence(seq),
        );

        await tester.pumpWidget(
          MaterialApp.router(routerConfig: timerListRouter(seq)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Add Phase'), findsOneWidget);
        expect(find.text('+ Work'), findsNothing);
        expect(find.text('+ Rest'), findsNothing);
        expect(find.text('+ Cool'), findsNothing);

        for (final label in const ['Stretch', 'Read', 'Meditate']) {
          await tester.ensureVisible(find.text('Add Phase'));
          // Start addTimer() in the real async zone so its Hive write after pop
          // does not bind Hive's internal write lock to FakeAsync.
          await tester.runAsync(() => tester.tap(find.text('Add Phase')));
          await tester.pumpAndSettle();

          // Opens as Add Timer with empty None phase and No Icon by default.
          expect(find.text('Add Timer'), findsOneWidget);
          expect(find.text('No Icon'), findsOneWidget);

          await tester.enterText(find.byType(TextField).first, label);
          await tester.runAsync(() async {
            await tester.tap(find.text('SAVE'));
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pumpAndSettle();
        }

        final stored = await tester.runAsync(
          () => DatabaseService().getActivitySequence(seq.id),
        );
        expect(stored!.timers, hasLength(3));
        expect(
          stored.timers.map((t) => t.name).toList(),
          ['Stretch', 'Read', 'Meditate'],
        );
        expect(
          stored.timers.every(
            (t) => t.phase == IntervalPhase.none && t.resolvedIcon == null,
          ),
          isTrue,
        );

        expect(find.text('3'), findsOneWidget);
        expect(find.text('3 items'), findsOneWidget);
        expect(find.text('Stretch'), findsOneWidget);
        expect(find.text('Read'), findsOneWidget);
        expect(find.text('Meditate'), findsOneWidget);
        // No forced phase pills on empty-phase steps.
        expect(find.text('WORK'), findsNothing);
        expect(find.text('NONE'), findsNothing);
      },
    );
  });

  group('Drag-and-drop reordering', () {
    test(
      'reorderTimers moves items accurately both downward and upward and persists',
      () async {
        final seq = TimerSequence(
          name: 'Order Test',
          timers: [
            ActivityTimer(
              name: 'First',
              durationInSeconds: 10,
              phase: IntervalPhase.none,
            ),
            ActivityTimer(
              name: 'Second',
              durationInSeconds: 20,
              phase: IntervalPhase.none,
            ),
            ActivityTimer(
              name: 'Third',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
            ),
          ],
        );
        await DatabaseService().createActivitySequence(seq);

        final controller = locator<TimerListController>()..load(seq);

        // Downward by 1 (matching Flutter onReorderItem adjusted index).
        await controller.reorderTimers(0, 1);
        expect(
          controller.sequence.value.timers.map((t) => t.name).toList(),
          ['Second', 'First', 'Third'],
        );

        // Downward to end.
        await controller.reorderTimers(0, 2);
        expect(
          controller.sequence.value.timers.map((t) => t.name).toList(),
          ['First', 'Third', 'Second'],
        );

        // Upward to start.
        await controller.reorderTimers(2, 0);
        expect(
          controller.sequence.value.timers.map((t) => t.name).toList(),
          ['Second', 'First', 'Third'],
        );

        final stored = await DatabaseService().getActivitySequence(seq.id);
        expect(
          stored!.timers.map((t) => t.name).toList(),
          ['Second', 'First', 'Third'],
        );
      },
    );

    testWidgets(
      'dragging a tile by its drag handle moves that exact tile',
      (tester) async {
        final seq = TimerSequence(
          name: 'Drag UI Test',
          timers: [
            ActivityTimer(
              name: 'Alpha',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
            ),
            ActivityTimer(
              name: 'Beta',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
            ),
            ActivityTimer(
              name: 'Gamma',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
            ),
          ],
        );
        await tester.runAsync(
          () => DatabaseService().createActivitySequence(seq),
        );

        await tester.pumpWidget(
          MaterialApp(home: TimerListScreen(sequence: seq)),
        );
        await tester.pumpAndSettle();

        final alphaHandle = find.byTooltip('Reorder Alpha');
        final betaHandle = find.byTooltip('Reorder Beta');
        final gammaHandle = find.byTooltip('Reorder Gamma');
        expect(alphaHandle, findsOneWidget);
        expect(gammaHandle, findsOneWidget);

        // Drag Alpha down past Beta and Gamma so it lands at the bottom.
        final start = tester.getCenter(alphaHandle);
        final mid = tester.getCenter(betaHandle);
        final pastGamma = tester.getCenter(gammaHandle) + const Offset(0, 90);

        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(mid);
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.moveTo(pastGamma);
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pumpAndSettle();
        // Flush the Hive write triggered when the drop animation completed.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );

        expect(
          locator<TimerListController>()
              .sequence
              .value
              .timers
              .map((t) => t.name)
              .toList(),
          ['Beta', 'Gamma', 'Alpha'],
        );
      },
    );
  });

  group('Custom phase & icon selection', () {
    test('IntervalPhase.none and iconName round-trip via JSON and Hive', () async {
      final timer = ActivityTimer(
        name: 'Morning Tea',
        durationInSeconds: 180,
        phase: IntervalPhase.none,
        iconName: 'coffee',
      );
      expect(timer.isNone, isTrue);
      expect(timer.resolvedIcon, Icons.coffee_outlined);
      expect(timer.resolvedIconLabel, 'Coffee');

      final fromJson = ActivityTimer.fromJson(timer.toJson());
      expect(fromJson.phase, IntervalPhase.none);
      expect(fromJson.iconName, 'coffee');
      expect(fromJson.resolvedIcon, Icons.coffee_outlined);

      final hiddenIconWork = ActivityTimer(
        name: 'Silent Work',
        durationInSeconds: 60,
        phase: IntervalPhase.work,
        iconName: TimerIcons.noneKey,
      );
      expect(hiddenIconWork.resolvedIcon, isNull);
      expect(hiddenIconWork.resolvedIconLabel, 'No Icon');

      final seq = TimerSequence(
        name: 'Custom Icons Routine',
        timers: [timer, hiddenIconWork],
      );
      await DatabaseService().createActivitySequence(seq);
      final stored = await DatabaseService().getActivitySequence(seq.id);
      expect(stored!.timers[0].phase, IntervalPhase.none);
      expect(stored.timers[0].iconName, 'coffee');
      expect(stored.timers[1].iconName, TimerIcons.noneKey);
    });

    testWidgets(
      'EditTimerScreen lets user pick custom icon or No Icon and returns updated timer',
      (tester) async {
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        ActivityTimer? saved;
        final initial = ActivityTimer(
          name: 'Brew Step',
          durationInSeconds: 60,
          phase: IntervalPhase.none,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed: () async {
                        saved = await Navigator.push<ActivityTimer>(
                          context,
                          MaterialPageRoute<ActivityTimer>(
                            builder:
                                (_) => EditTimerScreen(
                                  timer: initial,
                                  isNew: true,
                                ),
                          ),
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('No Icon'), findsOneWidget);
        await tester.tap(find.text('No Icon'));
        await tester.pumpAndSettle();

        expect(find.text('Select Icon'), findsOneWidget);
        final gridScrollable = find.descendant(
          of: find.byType(GridView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('Coffee'),
          120,
          scrollable: gridScrollable,
        );
        await tester.ensureVisible(find.text('Coffee'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Coffee'));
        await tester.pumpAndSettle();

        expect(find.text('Coffee'), findsOneWidget);
        await tester.tap(find.text('SAVE'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.phase, IntervalPhase.none);
        expect(saved!.iconName, 'coffee');
        expect(saved!.resolvedIcon, Icons.coffee_outlined);
      },
    );

    testWidgets(
      'TimerScreen renders empty phase without phase pill and shows custom icon when set',
      (tester) async {
        final seq = TimerSequence(
          name: 'Minimal Routine',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(
              name: 'Quiet Focus',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
            ),
            ActivityTimer(
              name: 'Tea Time',
              durationInSeconds: 30,
              phase: IntervalPhase.none,
              iconName: 'coffee',
            ),
          ],
        );

        await tester.pumpWidget(MaterialApp(home: TimerScreen(sequence: seq)));
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
        expect(find.text('Quiet Focus'), findsOneWidget);
        expect(find.text('WORK'), findsNothing);
        expect(find.text('NONE'), findsNothing);
        // Next step preview renders custom coffee icon.
        expect(find.byIcon(Icons.coffee_outlined), findsOneWidget);

        ActivitySessionService().clear();
      },
    );
  });
}
