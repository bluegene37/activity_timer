import 'dart:io';

import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/screens/interval_timer_list_screen.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/interval_session_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/ui_messenger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _SilentCuePlayer implements CuePlayer {
  @override
  Future<void> playAlarm(AlarmSound sound) async {}

  @override
  Future<void> playCompletion() async {}

  @override
  Future<void> playStart() async {}

  @override
  Future<void> dispose() async {}
}

IntervalTimer _makeActiveWindowTimer({
  required String id,
  required String name,
  int intervalMinutes = 5,
  DateTime? createdAt,
}) {
  final now = DateTime.now();
  return IntervalTimer(
    id: id,
    name: name,
    startTime: now.subtract(const Duration(minutes: 1)),
    endTime: now.add(const Duration(minutes: 30)),
    intervalValue: intervalMinutes,
    intervalType: IntervalType.minute,
    createdAt: createdAt ?? now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );

    tempDir = await Directory.systemTemp.createTemp('interval_timer_list_test');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    await DatabaseService().init();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  setUp(() {
    setUpLocator();
    UiMessenger().recorder = <String>[];
  });

  tearDown(() async {
    IntervalSessionService().clear();
    UiMessenger().recorder = null;
    await resetLocator();
  });

  testWidgets(
    'IntervalTimerListScreen shows Quick Presets button and opens searchable bottom sheet',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(home: IntervalTimerListScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Interval Timers'), findsOneWidget);
      expect(find.text('Quick Presets'), findsOneWidget);

      // Tap Quick Presets to open the bottom sheet
      await tester.tap(find.text('Quick Presets'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Modal sheet is visible with title and search
      expect(find.text('Interval Presets'), findsOneWidget);
      // Gene - Dec, 26, 2026: target the preset sheet search field explicitly now that IntervalTimerListScreen also has a list search bar
      // expect(find.byType(TextField), findsOneWidget);
      final presetSearch = find.byKey(const Key('interval-presets-search'));
      expect(presetSearch, findsOneWidget);
      expect(find.text('Hourly Boss Check-in'), findsOneWidget);
      expect(find.text('Stand & Hydrate Ping'), findsOneWidget);

      // Search for 'Hydrate'
      // await tester.enterText(find.byType(TextField), 'Hydrate');
      await tester.enterText(presetSearch, 'Hydrate');
      await tester.pump();

      expect(find.text('Stand & Hydrate Ping'), findsOneWidget);
      expect(find.text('Hourly Boss Check-in'), findsNothing);
    },
  );

  // Gene - Oct, 06, 2026: Added widget test verifying "Your Interval Timers" alongside "Quick Presets" and the shortened "Every 15 min" blue tag in the list.
  testWidgets(
    'IntervalTimerListScreen displays full title beside Quick Presets and shortened interval tag in list',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final timer = IntervalTimer(
        name: '15-Min Sprint Drills',
        startTime: DateTime(2026, 10, 6, 9, 0),
        endTime: DateTime(2026, 10, 6, 17, 0),
        intervalValue: 15,
        intervalType: IntervalType.minute,
      );
      await tester.runAsync(() => DatabaseService().createIntervalTimer(timer));
      addTearDown(
        () => tester.runAsync(
          () => DatabaseService().deleteIntervalTimer(timer.id),
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(home: IntervalTimerListScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify the section header displays full title and quick presets button without ellipsis
      expect(find.text('Your Interval Timers'), findsOneWidget);
      expect(find.text('Quick Presets'), findsOneWidget);

      // Verify the list displays the item with the shortened blue tag "Every 15 min"
      expect(find.text('15-Min Sprint Drills'), findsOneWidget);
      expect(find.text('Every 15 min'), findsOneWidget);
      expect(find.text('Every 15 minutes'), findsNothing);
    },
  );

  // Gene - Dec, 22, 2026: cover toggle removal, status badges, Stop button, and compact scaling
  testWidgets(
    'IntervalTimerListScreen removes the armed toggle switch and shows Start when idle',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final timer = _makeActiveWindowTimer(
        id: 'idle-timer-1',
        name: 'Idle Stretch',
      );
      await tester.runAsync(() => DatabaseService().createIntervalTimer(timer));
      addTearDown(
        () => tester.runAsync(
          () => DatabaseService().deleteIntervalTimer(timer.id),
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(home: IntervalTimerListScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(CupertinoSwitch), findsNothing);
      expect(
        find.byKey(Key('interval-armed-switch-${timer.id}')),
        findsNothing,
      );
      expect(
        find.byKey(Key('interval-start-button-${timer.id}')),
        findsOneWidget,
      );
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Stop'), findsNothing);
      expect(
        find.byKey(Key('interval-status-badge-${timer.id}')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'IntervalTimerListScreen shows Running and Paused badges with Open and Stop controls',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final timerA = _makeActiveWindowTimer(
        id: 'multi-timer-a',
        name: 'Timer A',
        createdAt: now.add(const Duration(seconds: 2)),
      );
      final timerB = _makeActiveWindowTimer(
        id: 'multi-timer-b',
        name: 'Timer B',
        createdAt: now.add(const Duration(seconds: 1)),
      );
      await tester.runAsync(() async {
        await DatabaseService().createIntervalTimer(timerA);
        await DatabaseService().createIntervalTimer(timerB);
      });
      addTearDown(
        () => tester.runAsync(() async {
          await DatabaseService().deleteIntervalTimer(timerA.id);
          await DatabaseService().deleteIntervalTimer(timerB.id);
        }),
      );

      await tester.pumpWidget(
        const MaterialApp(home: IntervalTimerListScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final session = IntervalSessionService();
      final ctrl = session.obtain(timerA, cuePlayer: _SilentCuePlayer());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final badgeA = find.byKey(Key('interval-status-badge-${timerA.id}'));
      expect(badgeA, findsOneWidget);
      expect(
        find.descendant(of: badgeA, matching: find.text('Running')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('interval-open-button-${timerA.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('interval-stop-button-${timerA.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('interval-start-button-${timerA.id}')),
        findsNothing,
      );

      expect(
        find.byKey(Key('interval-start-button-${timerB.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('interval-status-badge-${timerB.id}')),
        findsNothing,
      );
      expect(
        find.byKey(Key('interval-stop-button-${timerB.id}')),
        findsNothing,
      );

      ctrl.toggle();
      await tester.pump();
      expect(
        find.descendant(of: badgeA, matching: find.text('Paused')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(Key('interval-stop-button-${timerA.id}')),
      );
      await tester.tap(find.byKey(Key('interval-stop-button-${timerA.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(session.active.value, isNull);
      expect(timerA.isActive, isFalse);
      expect(badgeA, findsNothing);
      expect(
        find.byKey(Key('interval-start-button-${timerA.id}')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'stopping a background-armed timer leaves focused timer running and switching from paused disarms it',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final timerA = _makeActiveWindowTimer(
        id: 'bg-timer-a',
        name: 'Bg Timer A',
        createdAt: now.add(const Duration(seconds: 2)),
      );
      final timerB = _makeActiveWindowTimer(
        id: 'bg-timer-b',
        name: 'Bg Timer B',
        createdAt: now.add(const Duration(seconds: 1)),
      );
      await tester.runAsync(() async {
        await DatabaseService().createIntervalTimer(timerA);
        await DatabaseService().createIntervalTimer(timerB);
      });
      addTearDown(
        () => tester.runAsync(() async {
          await DatabaseService().deleteIntervalTimer(timerA.id);
          await DatabaseService().deleteIntervalTimer(timerB.id);
        }),
      );

      await tester.pumpWidget(
        const MaterialApp(home: IntervalTimerListScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final session = IntervalSessionService();
      session.obtain(timerA, cuePlayer: _SilentCuePlayer());
      await tester.pump();
      final ctrlB = session.obtain(timerB, cuePlayer: _SilentCuePlayer());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final badgeA = find.byKey(Key('interval-status-badge-${timerA.id}'));
      final badgeB = find.byKey(Key('interval-status-badge-${timerB.id}'));
      expect(
        find.descendant(of: badgeA, matching: find.text('Running')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: badgeB, matching: find.text('Running')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(Key('interval-stop-button-${timerA.id}')),
      );
      await tester.tap(find.byKey(Key('interval-stop-button-${timerA.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(Key('interval-start-button-${timerA.id}')),
        findsOneWidget,
      );
      expect(badgeA, findsNothing);
      expect(
        find.descendant(of: badgeB, matching: find.text('Running')),
        findsOneWidget,
      );
      expect(session.active.value, same(ctrlB));

      // Pause Timer B, then start Timer A: Timer B should be disarmed instead of staying Running.
      ctrlB.toggle();
      await tester.pump();
      expect(
        find.descendant(of: badgeB, matching: find.text('Paused')),
        findsOneWidget,
      );

      session.obtain(timerA, cuePlayer: _SilentCuePlayer());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerB.isActive, isFalse);
      expect(
        find.byKey(Key('interval-start-button-${timerB.id}')),
        findsOneWidget,
      );
      expect(badgeB, findsNothing);
      expect(
        find.descendant(of: badgeA, matching: find.text('Running')),
        findsOneWidget,
      );

      session.clear();
      await tester.pump();
    },
  );

  testWidgets(
    'IntervalTimerListScreen has no overflow at 320x568 with 2.0x textScale for active and idle cards',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final runningTimer = _makeActiveWindowTimer(
        id: 'overflow-timer-a',
        name: 'Hourly Check-in Reminder',
        createdAt: now.add(const Duration(seconds: 2)),
      );
      final idleTimer = _makeActiveWindowTimer(
        id: 'overflow-timer-b',
        name: 'Hydration Break Alert',
        createdAt: now.add(const Duration(seconds: 1)),
      );
      await tester.runAsync(() async {
        await DatabaseService().createIntervalTimer(runningTimer);
        await DatabaseService().createIntervalTimer(idleTimer);
      });
      addTearDown(
        () => tester.runAsync(() async {
          await DatabaseService().deleteIntervalTimer(runningTimer.id);
          await DatabaseService().deleteIntervalTimer(idleTimer.id);
        }),
      );

      IntervalSessionService().obtain(
        runningTimer,
        cuePlayer: _SilentCuePlayer(),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: IntervalTimerListScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(Key('interval-status-badge-${runningTimer.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('interval-start-button-${idleTimer.id}')),
        findsOneWidget,
      );

      IntervalSessionService().clear();
      await tester.pump();
    },
  );
}
