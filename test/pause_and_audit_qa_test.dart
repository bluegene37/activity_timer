import 'dart:io';

import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/controllers/interval_run_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/navigation/main_navigation.dart';
import 'package:activity_timer/routes/app_pages.dart';
import 'package:activity_timer/screens/edit_interval_timer_screen.dart';
import 'package:activity_timer/screens/interval_timer_screen.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/brew_session_service.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/interval_session_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:timezone/timezone.dart' as tz;

// Gene - Dec, 23, 2026: QA regression tests for interval pause, multi-session audits, and paused layouts
class _FakeClock {
  _FakeClock(this.now);
  DateTime now;
  DateTime call() => now;
}

class _TrackingCuePlayer implements CuePlayer {
  final List<AlarmSound> played = [];
  int completedCount = 0;

  @override
  Future<void> playAlarm(AlarmSound sound) async => played.add(sound);

  @override
  Future<void> playCompletion() async => completedCount++;

  @override
  Future<void> playStart() async {}

  @override
  Future<void> dispose() async {}
}

class _SpyScheduler implements AlarmScheduler {
  int scheduleCalls = 0;
  int cancelCalls = 0;
  List<ScheduledAlarm> lastScheduled = const [];

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {
    scheduleCalls++;
    lastScheduled = List<ScheduledAlarm>.from(alarms);
  }

  @override
  Future<void> cancelAll() async {
    cancelCalls++;
  }
}

class _FakeAndroidPlugin extends AndroidFlutterLocalNotificationsPlugin {
  @override
  Future<bool?> areNotificationsEnabled() async => true;

  @override
  Future<bool?> canScheduleExactNotifications() async => true;

  @override
  Future<void> deleteNotificationChannel({required String channelId}) async {}

  @override
  Future<void> createNotificationChannel(
    AndroidNotificationChannel notificationChannel,
  ) async {}
}

class _FakePlugin implements FlutterLocalNotificationsPlugin {
  _FakePlugin({this.android});

  final _FakeAndroidPlugin? android;
  final Map<int, DateTime> pending = <int, DateTime>{};
  int zonedScheduleCalls = 0;
  int cancelCalls = 0;

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    if (T == AndroidFlutterLocalNotificationsPlugin && android != null) {
      return android as T?;
    }
    return null;
  }

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<void> zonedSchedule({
    required int id,
    String? title,
    String? body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    zonedScheduleCalls++;
    pending[id] = scheduledDate.toUtc();
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelCalls++;
    pending.remove(id);
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    return [
      for (final id in pending.keys)
        PendingNotificationRequest(id, 't', 'b', 'p'),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

IntervalTimer _makePeriodicTimer({
  String id = 'pause-qa-timer',
  String name = 'Stretch',
  DateTime? start,
  DateTime? end,
  int intervalMinutes = 1,
}) {
  final s = start ?? DateTime(2026, 12, 23, 8, 0);
  final e = end ?? DateTime(2026, 12, 23, 8, 5);
  return IntervalTimer(
    id: id,
    name: name,
    startTime: s,
    endTime: e,
    intervalValue: intervalMinutes,
    intervalType: IntervalType.minute,
  );
}

TimerSequence _makeSequence({String id = 'pause-qa-seq'}) => TimerSequence(
  id: id,
  name: 'Focus Block',
  preparationSeconds: 0,
  timers: [
    ActivityTimer(
      id: 'step-1',
      name: 'Work',
      durationInSeconds: 60,
      phase: IntervalPhase.work,
    ),
    ActivityTimer(
      id: 'step-2',
      name: 'Rest',
      durationInSeconds: 30,
      phase: IntervalPhase.rest,
    ),
  ],
);

BrewRecipe _makeBrew({String id = 'pause-qa-brew', int firstSeconds = 60}) =>
    BrewRecipe(
      id: id,
      name: 'Morning V60',
      method: BrewMethod.v60,
      doseGrams: 15,
      ratio: 16,
      steps: [
        BrewStep(
          name: 'Bloom',
          seconds: firstSeconds,
          pourToFraction: 0.2,
          pourSeconds: 15,
        ),
        BrewStep(name: 'Drawdown', seconds: 45, kind: BrewStepKind.drawdown),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.genexis.activitytimer/platform'),
      (call) async {
        if (call.method == 'getLocalTimezone') return 'UTC';
        return true;
      },
    );
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (message) async =>
          const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );

    tempDir = await Directory.systemTemp.createTemp('pause_and_audit_qa_test');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    await DatabaseService().init();
    await AppSettings().loadSettings();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  tearDown(() async {
    IntervalSessionService().clear();
    ActivitySessionService().clear();
    BrewSessionService().clear();
    LocalNotificationAlarmScheduler.resetForTesting();
    debugDefaultTargetPlatformOverride = null;
    await resetLocator();
  });

  group('Interval Timer Wall-Clock Pause', () {
    testWidgets(
      'pause freezes countdown, progress, and UI while currentTime ticks past alarm boundaries without wrapping',
      (tester) async {
        tester.view.physicalSize = const Size(400, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 10));
        final cues = _TrackingCuePlayer();
        final scheduler = _SpyScheduler();
        final timer = _makePeriodicTimer();
        final ctrl = IntervalRunController(
          timer: timer,
          cuePlayer: cues,
          scheduler: scheduler,
          clock: clock.call,
          historyLogger: (_) async {},
        )..onInit();

        await tester.pumpWidget(
          MaterialApp(
            home: IntervalTimerScreen(timer: timer, controller: ctrl),
          ),
        );
        await tester.pump();

        expect(find.text('00:50'), findsOneWidget);
        expect(find.text('till next alarm'), findsOneWidget);
        expect(find.text('8:00:10 AM'), findsOneWidget);

        // Pause at 08:00:10.
        ctrl.toggle();
        await tester.pump();
        expect(ctrl.isRunning.value, isFalse);
        expect(ctrl.pausedAt.value, DateTime(2026, 12, 23, 8, 0, 10));
        final frozenProgress = ctrl.currentSegmentProgress;
        expect(find.text('Paused'), findsOneWidget);
        expect(find.text('alarms paused'), findsOneWidget);
        expect(find.text('till next alarm'), findsNothing);
        expect(find.text('00:50'), findsOneWidget);

        // Move clock 15s forward while paused: wall clock moves, countdown stays frozen.
        clock.now = DateTime(2026, 12, 23, 8, 0, 25);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('8:00:25 AM'), findsOneWidget);
        expect(ctrl.untilNextAlarm, const Duration(seconds: 50));
        expect(ctrl.currentSegmentProgress, frozenProgress);
        expect(find.text('00:50'), findsOneWidget);

        // Cross the first alarm boundary and jump over an hour: no negative wrap.
        clock.now = DateTime(2026, 12, 23, 8, 1, 5);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('8:01:05 AM'), findsOneWidget);
        expect(find.text('00:50'), findsOneWidget);
        expect(find.text('00:59'), findsNothing);
        expect(cues.played, isEmpty);

        clock.now = DateTime(2026, 12, 23, 9, 5, 30);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('9:05:30 AM'), findsOneWidget);
        expect(find.text('00:50'), findsOneWidget);
        expect(find.textContaining('-1:'), findsNothing);
        expect(find.text('59:59'), findsNothing);

        // Resume right after passing 08:01:05 (before 08:02): skips missed alarm silently.
        clock.now = DateTime(2026, 12, 23, 8, 1, 10);
        ctrl.toggle();
        await tester.pump();
        expect(ctrl.isRunning.value, isTrue);
        expect(ctrl.pausedAt.value, isNull);
        expect(ctrl.currentAlarmIndex.value, 2);
        expect(cues.played, isEmpty);
        expect(find.text('till next alarm'), findsOneWidget);
        expect(find.text('Paused'), findsNothing);
        expect(find.text('00:50'), findsOneWidget);

        ctrl.onClose();
      },
    );

    testWidgets(
      'skipToNext while paused resets pausedAt to now and snapshot preserves pausedAt',
      (tester) async {
        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 10));
        final ctrl = IntervalRunController(
          timer: _makePeriodicTimer(),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
          historyLogger: (_) async {},
        )..onInit();

        ctrl.toggle();
        expect(ctrl.pausedAt.value, DateTime(2026, 12, 23, 8, 0, 10));

        // Skip while paused at 08:00:20 -> next alarm is 08:02:00 (1m40s remaining).
        clock.now = DateTime(2026, 12, 23, 8, 0, 20);
        ctrl.skipToNext();
        expect(ctrl.currentAlarmIndex.value, 2);
        expect(ctrl.pausedAt.value, DateTime(2026, 12, 23, 8, 0, 20));
        expect(ctrl.untilNextAlarm, const Duration(minutes: 1, seconds: 40));

        // Advancing wall clock keeps the newly skipped alarm frozen.
        clock.now = DateTime(2026, 12, 23, 8, 0, 45);
        await tester.pump(const Duration(seconds: 1));
        expect(ctrl.untilNextAlarm, const Duration(minutes: 1, seconds: 40));

        // Snapshot round-trip preserves pausedAtMs.
        final snapshot = ctrl.toSnapshot();
        expect(
          snapshot['pausedAtMs'],
          DateTime(2026, 12, 23, 8, 0, 20).millisecondsSinceEpoch,
        );
        final restored = IntervalRunController(
          timer: _makePeriodicTimer(),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
          historyLogger: (_) async {},
        );
        restored.restoreFromSnapshot(snapshot);
        expect(restored.isRunning.value, isFalse);
        expect(restored.pausedAt.value, DateTime(2026, 12, 23, 8, 0, 20));
        expect(
          restored.untilNextAlarm,
          const Duration(minutes: 1, seconds: 40),
        );

        ctrl.onClose();
        restored.onClose();
      },
    );

    testWidgets(
      'syncWithClock after background suspend restarts wall-clock ticker while paused',
      (tester) async {
        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 10));
        final ctrl = IntervalRunController(
          timer: _makePeriodicTimer(),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
          historyLogger: (_) async {},
        )..onInit();

        ctrl.toggle();
        ctrl.suspendTickerForBackground();

        // Stopped ticker does not update currentTime until syncWithClock runs.
        clock.now = DateTime(2026, 12, 23, 8, 0, 30);
        await tester.pump(const Duration(seconds: 1));
        expect(ctrl.currentTime.value, DateTime(2026, 12, 23, 8, 0, 10));

        // syncWithClock refreshes currentTime and restarts _clockTicker.
        ctrl.syncWithClock();
        expect(ctrl.currentTime.value, DateTime(2026, 12, 23, 8, 0, 30));

        clock.now = DateTime(2026, 12, 23, 8, 0, 31);
        await tester.pump(const Duration(seconds: 1));
        expect(ctrl.currentTime.value, DateTime(2026, 12, 23, 8, 0, 31));
        expect(ctrl.untilNextAlarm, const Duration(seconds: 50));

        ctrl.onClose();
      },
    );

    testWidgets(
      'Interval floater displays Paused when paused and clock when resumed',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        setUpLocator();
        await tester.pumpWidget(
          MaterialApp.router(routerConfig: AppPages.createRouter()),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final now = DateTime.now();
        final timer = _makePeriodicTimer(
          name: 'Drink Water',
          start: now.subtract(const Duration(minutes: 1)),
          end: now.add(const Duration(minutes: 10)),
        );
        final ctrl = IntervalSessionService().obtain(
          timer,
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final floater = find.byKey(const Key('interval-floater'));
        expect(floater, findsOneWidget);
        expect(
          find.descendant(of: floater, matching: find.text('Paused')),
          findsNothing,
        );

        ctrl.toggle();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.descendant(of: floater, matching: find.text('Paused')),
          findsOneWidget,
        );

        ctrl.toggle();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.descendant(of: floater, matching: find.text('Paused')),
          findsNothing,
        );

        IntervalSessionService().clear();
      },
    );

    test(
      'refreshIfActive preserves paused state when editing a paused interval timer',
      () {
        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 10));
        final session = IntervalSessionService();
        final original = _makePeriodicTimer(
          id: 'edit-paused-int',
          name: 'Old Name',
        );
        final ctrl = session.obtain(
          original,
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        );
        ctrl.toggle();
        expect(ctrl.isRunning.value, isFalse);

        final updated = _makePeriodicTimer(
          id: 'edit-paused-int',
          name: 'New Name',
          intervalMinutes: 2,
        )..isActive = true;
        final refreshed = session.refreshIfActive(updated);
        expect(refreshed, isNotNull);
        expect(refreshed!.timer.name, 'New Name');
        expect(refreshed.isRunning.value, isFalse);
        expect(refreshed.pausedAt.value, DateTime(2026, 12, 23, 8, 0, 10));

        session.clear();
      },
    );
  });

  group('Audit Fixes: Activity, Multi-Interval, Android Slots, Overnight, Brew', () {
    test(
      'reopening or renaming a paused Activity Routine keeps remaining time; editing current step duration updates it',
      () {
        final clock = _FakeClock(DateTime(2026, 12, 23, 9, 0, 0));
        final seq = _makeSequence(id: 'act-pause-reopen');
        final session = ActivitySessionService();
        final ctrl = session.obtain(
          seq,
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        );

        // Run 40s out of 60s, then pause at 20s remaining.
        clock.now = DateTime(2026, 12, 23, 9, 0, 40);
        ctrl.pause();
        expect(ctrl.isRunning.value, isFalse);
        expect(ctrl.remainingMs.value, 20000);

        // Reopen minimized paused session via obtain().
        final reopened = session.obtain(seq);
        expect(reopened, same(ctrl));
        expect(reopened.remainingMs.value, 20000);

        // Rename without altering current step duration.
        final renamed = TimerSequence(
          id: seq.id,
          name: 'Renamed Focus',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(
              id: 'step-1',
              name: 'Work',
              durationInSeconds: 60,
              phase: IntervalPhase.work,
            ),
            ActivityTimer(
              id: 'step-2',
              name: 'Rest',
              durationInSeconds: 30,
              phase: IntervalPhase.rest,
            ),
          ],
        );
        session.refreshIfActive(renamed);
        expect(ctrl.sequence.name, 'Renamed Focus');
        expect(ctrl.remainingMs.value, 20000);

        // Shorten current step duration from 60s to 45s -> resets remaining to 45s.
        final editedStep = TimerSequence(
          id: seq.id,
          name: 'Renamed Focus',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(
              id: 'step-1',
              name: 'Work',
              durationInSeconds: 45,
              phase: IntervalPhase.work,
            ),
            ActivityTimer(
              id: 'step-2',
              name: 'Rest',
              durationInSeconds: 30,
              phase: IntervalPhase.rest,
            ),
          ],
        );
        session.refreshIfActive(editedStep);
        expect(ctrl.remainingMs.value, 45000);

        session.clear();
      },
    );

    test(
      'armTimer ignores a closed active controller and schedules the slot instead of cancelling it',
      () async {
        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 0));
        final session = IntervalSessionService();
        final timerA = _makePeriodicTimer(id: 'switch-a', name: 'Timer A');
        final schedA = _SpyScheduler();
        final ctrlA = session.obtain(
          timerA,
          cuePlayer: _TrackingCuePlayer(),
          scheduler: schedA,
          clock: clock.call,
        );

        // Simulate obtain()'s sequence: ctrlA is closed while active.value still points to it.
        ctrlA.onClose();
        expect(ctrlA.isClosed, isTrue);
        final spyReArm = _SpyScheduler();
        await session.armTimer(timerA, scheduler: spyReArm, clock: clock.call);
        expect(spyReArm.scheduleCalls, 1);
        expect(spyReArm.lastScheduled, isNotEmpty);

        session.clear();
      },
    );

    test(
      'Android schedules background-armed interval slots immediately and preserves sibling deferred slots on background flush',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final now = DateTime(2026, 12, 23, 10, 0, 0);
        final plugin = _FakePlugin(android: _FakeAndroidPlugin());
        LocalNotificationAlarmScheduler.setAppInForeground(
          true,
          plugin: plugin,
        );

        final baseA = IntervalSessionService().slotBaseFor('android-slot-a');
        final baseB = IntervalSessionService().slotBaseFor('android-slot-b');
        expect(baseA, isNot(baseB));

        // 1. deferWhileForeground: false schedules immediately even while app is open.
        final bgSched = LocalNotificationAlarmScheduler(
          plugin: plugin,
          idBase: baseA,
          slotSize: IntervalSessionService.slotSize,
          clock: () => now,
          deferWhileForeground: false,
        );
        await bgSched.schedule([
          ScheduledAlarm(
            id: 0,
            at: now.add(const Duration(minutes: 5)),
            title: 'Bg Armed',
            body: 'Ring now',
          ),
        ]);
        expect(plugin.pending.containsKey(baseA), isTrue);

        // 2. Two deferred interval slots flushed together keep both pending IDs intact.
        final deferredA = LocalNotificationAlarmScheduler(
          plugin: plugin,
          idBase: baseA,
          slotSize: IntervalSessionService.slotSize,
          clock: () => now,
        );
        final deferredB = LocalNotificationAlarmScheduler(
          plugin: plugin,
          idBase: baseB,
          slotSize: IntervalSessionService.slotSize,
          clock: () => now,
        );
        await deferredA.schedule([
          ScheduledAlarm(
            id: 1,
            at: now.add(const Duration(minutes: 10)),
            title: 'Deferred A',
            body: 'A',
          ),
        ]);
        await deferredB.schedule([
          ScheduledAlarm(
            id: 1,
            at: now.add(const Duration(minutes: 15)),
            title: 'Deferred B',
            body: 'B',
          ),
        ]);
        expect(plugin.pending.containsKey(baseA + 1), isFalse);
        expect(plugin.pending.containsKey(baseB + 1), isFalse);

        await LocalNotificationAlarmScheduler.onAppBackgrounded(plugin: plugin);
        expect(plugin.pending.containsKey(baseA + 1), isTrue);
        expect(plugin.pending.containsKey(baseB + 1), isTrue);
      },
    );

    testWidgets(
      'EditIntervalTimerScreen normalizes stretched overnight endTime and re-aligns on startTime change',
      (tester) async {
        tester.view.physicalSize = const Size(400, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Pass an overnight timer whose stored endTime drifted 2 days ahead.
        final timer = IntervalTimer(
          id: 'overnight-align',
          name: 'Night Check',
          startTime: DateTime(2026, 12, 23, 22, 0),
          endTime: DateTime(2026, 12, 25, 6, 0),
          intervalValue: 1,
          intervalType: IntervalType.hour,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: EditIntervalTimerScreen(timer: timer, isNew: false),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('6:00 AM (+1 day)'), findsOneWidget);
        expect(find.text('9 alarms will be triggered'), findsOneWidget);

        // Switch start time to 5:00 AM -> end time aligns to same-day 6:00 AM (2 alarms).
        await tester.tap(find.text('Start Time'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Switch to text input mode'));
        await tester.pumpAndSettle();
        final dialog = find.byType(TimePickerDialog);
        final fields = find.descendant(
          of: dialog,
          matching: find.byType(TextFormField),
        );
        await tester.enterText(fields.at(0), '5');
        await tester.enterText(fields.at(1), '00');
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('AM')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('OK')),
        );
        await tester.pumpAndSettle();

        expect(find.text('6:00 AM'), findsOneWidget);
        expect(find.text('6:00 AM (+1 day)'), findsNothing);
        expect(find.text('2 alarms will be triggered'), findsOneWidget);
      },
    );

    test(
      'refreshRecipe clamps paused Brew elapsedInStepMs when the current step is shortened',
      () {
        final clock = _FakeClock(DateTime(2026, 12, 23, 7, 0, 0));
        final ctrl = BrewRunController(
          recipe: _makeBrew(firstSeconds: 60),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        );
        ctrl.start();
        clock.now = DateTime(2026, 12, 23, 7, 0, 40);
        ctrl.pause();
        expect(ctrl.elapsedInStepMs.value, 40000);

        ctrl.refreshRecipe(_makeBrew(firstSeconds: 25));
        expect(ctrl.elapsedInStepMs.value, 25000);
        expect(ctrl.stepRemaining, Duration.zero);

        ctrl.onClose();
      },
    );
  });

  group('Paused UI Responsive Overflow QA Matrix', () {
    testWidgets(
      'paused IntervalTimerScreen and MainNavigation (3 paused floaters) render with 0 overflows',
      (tester) async {
        final viewports = <Size>[
          const Size(320, 568),
          const Size(375, 812),
          const Size(820, 1180),
        ];
        final scales = <double>[1.0, 1.5];
        final modes = <bool>[false, true];
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clock = _FakeClock(DateTime(2026, 12, 23, 8, 0, 10));
        final iTimer = _makePeriodicTimer(name: 'Very Long Hydration Reminder');
        final iCtrl = IntervalSessionService().obtain(
          iTimer,
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        )..toggle();

        final aCtrl = ActivitySessionService().obtain(
          _makeSequence(),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        )..pause();

        final bCtrl = BrewSessionService().obtain(
          _makeBrew(),
          cuePlayer: _TrackingCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: clock.call,
        );
        bCtrl.start();
        clock.now = DateTime(2026, 12, 23, 8, 0, 15);
        bCtrl.pause();

        setUpLocator();

        for (final vp in viewports) {
          tester.view.physicalSize = vp;
          tester.view.devicePixelRatio = 1.0;
          for (final dark in modes) {
            final theme =
                dark
                    ? AppTheme.getDarkTheme(const Color(0xFF4A6FFF))
                    : AppTheme.getLightTheme(const Color(0xFF4A6FFF));
            for (final scale in scales) {
              await tester.pumpWidget(
                MediaQuery(
                  data: MediaQueryData(
                    size: vp,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: MaterialApp(
                    theme: theme,
                    home: IntervalTimerScreen(timer: iTimer, controller: iCtrl),
                  ),
                ),
              );
              await tester.pump();
              expect(
                tester.takeException(),
                isNull,
                reason:
                    'IntervalTimerScreen overflow at $vp @ ${scale}x dark=$dark',
              );

              await tester.pumpWidget(
                MediaQuery(
                  data: MediaQueryData(
                    size: vp,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: MaterialApp(
                    theme: theme,
                    home: const MainNavigation(),
                  ),
                ),
              );
              await tester.pump(const Duration(milliseconds: 100));
              expect(
                tester.takeException(),
                isNull,
                reason: 'MainNavigation overflow at $vp @ ${scale}x dark=$dark',
              );
            }
          }
        }

        expect(aCtrl.isRunning.value, isFalse);
        expect(bCtrl.isRunning.value, isFalse);
        expect(iCtrl.isRunning.value, isFalse);
        IntervalSessionService().clear();
        ActivitySessionService().clear();
        BrewSessionService().clear();
      },
    );
  });
}
