import 'dart:async';
import 'dart:io';

import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/controllers/interval_run_controller.dart';
import 'package:activity_timer/controllers/interval_timer_controller.dart';
import 'package:activity_timer/controllers/settings_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
import 'package:activity_timer/screens/edit_interval_timer_screen.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/brew_session_service.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/interval_session_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/ui_messenger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:timezone/timezone.dart' as tz;

// Gene - Dec, 21, 2026: regression tests covering alert, notification, lifecycle, and flow fixes
class _TrackingCuePlayer implements CuePlayer, PromptCuePlayer {
  int alarms = 0;
  int completions = 0;
  int starts = 0;
  int ticks = 0;
  int halfway = 0;
  int pourEnds = 0;
  bool disposed = false;

  @override
  Future<void> playAlarm(AlarmSound sound) async => alarms++;

  @override
  Future<void> playCompletion() async => completions++;

  @override
  Future<void> playStart() async => starts++;

  @override
  Future<void> playCountdownTick() async => ticks++;

  @override
  Future<void> playHalfwayWarning() async => halfway++;

  @override
  Future<void> playPourWindowEnd() async => pourEnds++;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _DelayedPermissionScheduler implements AlarmScheduler {
  _DelayedPermissionScheduler({Completer<bool>? permissionCompleter})
    : permissionCompleter = permissionCompleter ?? Completer<bool>();

  final Completer<bool> permissionCompleter;
  int scheduleCalls = 0;
  int cancelCalls = 0;
  List<ScheduledAlarm> lastScheduled = const [];

  @override
  Future<bool> ensurePermission() => permissionCompleter.future;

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

class _ImmediateScheduler implements AlarmScheduler {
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
  bool notificationsEnabled = true;
  bool exactEnabled = false;
  int exactRequests = 0;
  int notificationRequests = 0;

  @override
  Future<bool?> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool?> canScheduleExactNotifications() async => exactEnabled;

  @override
  Future<bool?> requestExactAlarmsPermission() async {
    exactRequests++;
    return exactEnabled;
  }

  @override
  Future<bool?> requestNotificationsPermission() async {
    notificationRequests++;
    return notificationsEnabled;
  }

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DatabaseService db;
  var openedNotificationSettings = 0;
  var canUseFullScreenIntent = true;

  setUpAll(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (message) async =>
          const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.genexis.activitytimer/platform'),
      (call) async {
        switch (call.method) {
          case 'getLocalTimezone':
            return 'UTC';
          case 'openNotificationSettings':
            openedNotificationSettings++;
            return true;
          case 'canUseFullScreenIntent':
            return canUseFullScreenIntent;
          case 'openFullScreenIntentSettings':
            return true;
          case 'vibrate':
            return true;
          case 'hasBundledSound':
            return true;
          case 'deactivateAudioSession':
            return true;
        }
        return null;
      },
    );

    tempDir = await Directory.systemTemp.createTemp('alert_and_flow_fixes');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    db = DatabaseService();
    await db.init();
    await AppSettings().loadSettings();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  setUp(() {
    openedNotificationSettings = 0;
    canUseFullScreenIntent = true;
    setUpLocator();
    UiMessenger().recorder = <String>[];
  });

  tearDown(() async {
    ActivitySessionService().clear();
    IntervalSessionService().clear();
    BrewSessionService().clear();
    LocalNotificationAlarmScheduler.resetForTesting();
    debugDefaultTargetPlatformOverride = null;
    UiMessenger().recorder = null;
    await resetLocator();
  });

  test(
    'attached run screen keeps completed controller alive for Snooze and Restart',
    () async {
      var now = DateTime(2026, 12, 21, 9, 0, 0);
      final cue = _TrackingCuePlayer();
      final seq = TimerSequence(
        id: 'attached-zombie-check',
        name: 'Sprint',
        preparationSeconds: 0,
        timers: [
          ActivityTimer(
            name: 'Work',
            durationInSeconds: 10,
            phase: IntervalPhase.work,
          ),
        ],
      );
      final service = ActivitySessionService();
      service.attachScreen();
      final ctrl = service.obtain(
        seq,
        cuePlayer: cue,
        scheduler: _ImmediateScheduler(),
        clock: () => now,
      );

      now = now.add(const Duration(seconds: 15));
      final synced = await service.syncOrRestore(clock: () => now);
      expect(synced, same(ctrl));
      expect(ctrl.isCompleted.value, isTrue);
      expect(service.active.value, same(ctrl));
      expect(cue.disposed, isFalse);

      ctrl.snooze(const Duration(minutes: 1));
      expect(ctrl.isCompleted.value, isFalse);
      expect(ctrl.isRunning.value, isTrue);

      ctrl.reset();
      expect(ctrl.isCompleted.value, isFalse);
      ctrl.start();
      now = now.add(const Duration(seconds: 15));
      ctrl.syncWithClock();
      expect(ctrl.isCompleted.value, isTrue);
      service.detachScreen();
      service.releaseIfIdle();
      expect(service.active.value, isNull);
    },
  );

  test(
    'Android inactive does not flush AlarmManager; hidden/paused flushes; resume flags missed cue',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      var now = DateTime(2026, 12, 21, 10, 0, 0);
      final plugin = _FakePlugin(android: _FakeAndroidPlugin());
      LocalNotificationAlarmScheduler.setAppInForeground(true, plugin: plugin);

      final scheduler = LocalNotificationAlarmScheduler(
        plugin: plugin,
        idBase: LocalNotificationAlarmScheduler.activityIdBase,
        clock: () => now,
      );
      await scheduler.schedule([
        ScheduledAlarm(
          id: 1,
          at: now.add(const Duration(seconds: 10)),
          title: 'Due soon',
          body: 'Now',
          isCompletion: true,
        ),
      ]);
      // Still foregrounded: nothing scheduled in OS yet.
      expect(plugin.zonedScheduleCalls, 0);

      // Background flush queues the alarm.
      await LocalNotificationAlarmScheduler.onAppBackgrounded(plugin: plugin);
      expect(plugin.zonedScheduleCalls, 1);

      // Resume right after deadline before OS alarm fired: flagged for missed cue.
      now = now.add(const Duration(seconds: 9));
      await LocalNotificationAlarmScheduler.onAppForegrounded(plugin: plugin);
      expect(
        LocalNotificationAlarmScheduler.consumeUnfiredCancelledOnResume(
          LocalNotificationAlarmScheduler.activityIdBase,
          plugin: plugin,
        ),
        isTrue,
      );
    },
  );

  test(
    'Android scheduler caps at 64 and reserves final slot for completion alarm',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final now = DateTime(2026, 12, 21, 10, 0, 0);
      final plugin = _FakePlugin(android: _FakeAndroidPlugin());
      final scheduler = LocalNotificationAlarmScheduler(
        plugin: plugin,
        idBase: LocalNotificationAlarmScheduler.intervalIdBase,
        clock: () => now,
      );
      final alarms = List.generate(
        80,
        (i) => ScheduledAlarm(
          id: i,
          at: now.add(Duration(minutes: i + 1)),
          title: 'Long',
          body: 'Alarm $i',
          isCompletion: i == 79,
        ),
      );
      await scheduler.schedule(alarms);

      expect(
        plugin.pending.length,
        LocalNotificationAlarmScheduler.maxPendingAndroid,
      );
      expect(
        plugin.pending.containsKey(
          LocalNotificationAlarmScheduler.intervalIdBase + 79,
        ),
        isTrue,
      );
    },
  );

  test(
    'post-ensurePermission guard avoids orphan alarms when paused or closed mid-prompt',
    () async {
      final completer = Completer<bool>();
      final scheduler = _DelayedPermissionScheduler(
        permissionCompleter: completer,
      );
      final ctrl = ActivityRunController(
        sequence: TimerSequence(
          name: 'Orphan Check',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(
              name: 'Step',
              durationInSeconds: 30,
              phase: IntervalPhase.work,
            ),
          ],
        ),
        cuePlayer: _TrackingCuePlayer(),
        scheduler: scheduler,
      )..onInit();

      ctrl.pause();
      completer.complete(true);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(scheduler.scheduleCalls, 0);
      expect(scheduler.cancelCalls, greaterThan(0));
      ctrl.onClose();
    },
  );

  test(
    'IntervalRunController.onClose clears isRunning and Brew restore closes finished controller',
    () async {
      final intervalCtrl = IntervalRunController(
        timer: IntervalTimer(
          name: 'Leak Check',
          startTime: DateTime.now().add(const Duration(minutes: 5)),
          endTime: DateTime.now().add(const Duration(minutes: 30)),
          intervalValue: 5,
          intervalType: IntervalType.minute,
        ),
        cuePlayer: _TrackingCuePlayer(),
        scheduler: _ImmediateScheduler(),
      )..onInit();
      expect(intervalCtrl.isRunning.value, isTrue);
      intervalCtrl.onClose();
      expect(intervalCtrl.isRunning.value, isFalse);

      final brewCue = _TrackingCuePlayer();
      final recipe = BrewRecipe(
        id: 'done-brew-restore',
        name: 'Done Brew',
        method: BrewMethod.v60,
        doseGrams: 15,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 10,
            pourToFraction: 1,
            pourSeconds: 5,
          ),
        ],
      );
      await db.saveActiveBrewSession({
        'recipeId': recipe.id,
        'recipeJson': recipe.toJson(),
        'stepIndex': 0,
        'elapsedInStepMs': 0,
        'carriedMs': 0,
        'stepStartedAtMs':
            DateTime.now()
                .subtract(const Duration(minutes: 5))
                .millisecondsSinceEpoch,
        'isRunning': true,
      });
      final restored = await BrewSessionService().restoreSessionIfActive(
        databaseService: db,
        cuePlayer: brewCue,
        scheduler: _ImmediateScheduler(),
      );
      expect(restored, isNull);
      expect(brewCue.disposed, isTrue);
    },
  );

  test(
    'recurring activeDays emits repeating OS triggers and rolls periodic windows forward',
    () async {
      final now = DateTime(2026, 12, 21, 8, 0); // Monday
      final dailyPoint = IntervalTimer(
        id: 'daily-pit',
        name: 'Daily Standup',
        startTime: DateTime(2026, 12, 21, 9, 0),
        endTime: DateTime(2026, 12, 21, 9, 0),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
        activeDays: const [1, 2, 3, 4, 5, 6, 7],
      );
      final dailyAlarms = IntervalRunController.buildPendingAlarmsForTimer(
        dailyPoint,
        now,
      );
      expect(dailyAlarms, hasLength(1));
      expect(
        dailyAlarms.single.matchDateTimeComponents,
        DateTimeComponents.time,
      );

      final weekdayPoint = IntervalTimer(
        id: 'weekday-pit',
        name: 'Weekday Meds',
        startTime: DateTime(2026, 12, 21, 9, 0),
        endTime: DateTime(2026, 12, 21, 9, 0),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
        activeDays: const [1, 3, 5],
      );
      final weekdayAlarms = IntervalRunController.buildPendingAlarmsForTimer(
        weekdayPoint,
        now,
      );
      expect(weekdayAlarms, hasLength(3));
      expect(
        weekdayAlarms.every(
          (a) =>
              a.matchDateTimeComponents == DateTimeComponents.dayOfWeekAndTime,
        ),
        isTrue,
      );

      var clockNow = DateTime(2026, 12, 21, 8, 0);
      final periodic = IntervalTimer(
        id: 'rec-periodic',
        name: 'Stretch',
        startTime: DateTime(2026, 12, 21, 8, 0),
        endTime: DateTime(2026, 12, 21, 8, 2),
        intervalValue: 1,
        intervalType: IntervalType.minute,
        activeDays: const [1, 2, 3, 4, 5],
        isActive: true,
      );
      final ctrl = IntervalRunController(
        timer: periodic,
        cuePlayer: _TrackingCuePlayer(),
        scheduler: _ImmediateScheduler(),
        clock: () => clockNow,
        historyLogger: (_) async {},
      )..onInit();
      clockNow = DateTime(2026, 12, 21, 8, 5);
      ctrl.syncWithClock();
      expect(ctrl.isCompleted.value, isFalse);
      expect(ctrl.isRunning.value, isTrue);
      expect(periodic.isActive, isTrue);
      expect(ctrl.allAlarmTimes.first.day, 22);
      ctrl.onClose();
    },
  );

  test(
    'multiple interval timers stay armed together with disjoint notification slots',
    () async {
      final t1 = IntervalTimer(
        id: 'arm-a',
        name: 'Alert A',
        startTime: DateTime(2026, 12, 21, 12, 0),
        endTime: DateTime(2026, 12, 21, 12, 0),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
      );
      final t2 = IntervalTimer(
        id: 'arm-b',
        name: 'Alert B',
        startTime: DateTime(2026, 12, 21, 15, 0),
        endTime: DateTime(2026, 12, 21, 15, 0),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
      );
      await db.createIntervalTimer(t1);
      await db.createIntervalTimer(t2);
      final listCtrl = locator<IntervalTimerController>();
      await listCtrl.loadIntervalTimers();

      await listCtrl.toggleTimerActive(t1, true);
      await listCtrl.toggleTimerActive(t2, true);

      expect(t1.isActive, isTrue);
      expect(t2.isActive, isTrue);
      expect(
        IntervalSessionService().slotBaseFor(t1.id),
        isNot(IntervalSessionService().slotBaseFor(t2.id)),
      );

      await db.deleteIntervalTimer(t1.id);
      await db.deleteIntervalTimer(t2.id);
    },
  );

  test(
    'mid-routine snooze keeps step index; quick timer skips routine save and snoozes after clear; addSeconds clamps',
    () async {
      final now = DateTime(2026, 12, 21, 10, 0, 0);
      var saveCalls = 0;
      final quickSeq = TimerSequence(
        id: 'quick-test-123',
        name: 'Pasta',
        preparationSeconds: 0,
        timers: [
          ActivityTimer(
            name: 'Boil',
            durationInSeconds: 10,
            phase: IntervalPhase.work,
          ),
          ActivityTimer(
            name: 'Simmer',
            durationInSeconds: 20,
            phase: IntervalPhase.work,
          ),
        ],
      );
      final ctrl = ActivityRunController(
        sequence: quickSeq,
        cuePlayer: _TrackingCuePlayer(),
        scheduler: _ImmediateScheduler(),
        clock: () => now,
        sequenceSaver: (_) async {
          saveCalls++;
        },
        historyLogger: (_) async {},
      )..onInit();

      // Mid-routine snooze stays on step 0 instead of jumping to step 1.
      ctrl.snooze(const Duration(minutes: 1));
      expect(ctrl.currentIndex.value, 0);
      expect(ctrl.remainingMs.value, 60000);

      // Quick Timer loop toggle does not persist to saved routines.
      ctrl.toggleLoop();
      await Future<void>.delayed(Duration.zero);
      expect(saveCalls, 0);

      // addSeconds(-15) when 10s remain clamps to 1s instead of no-oping.
      ctrl.snooze(const Duration(seconds: 10));
      ctrl.addSeconds(-15);
      expect(ctrl.remainingMs.value, 1000);
      ctrl.onClose();

      // Quick Timer cold-start snooze recovery via persisted completed sequence.
      await db.saveLastCompletedActivitySequence(quickSeq.toJson());
      final recovered = await ActivitySessionService().snoozeActiveOrRestored(
        const Duration(minutes: 5),
        sequenceId: quickSeq.id,
        databaseService: db,
        cuePlayer: _TrackingCuePlayer(),
        scheduler: _ImmediateScheduler(),
        clock: () => now,
      );
      expect(recovered, isNotNull);
      expect(recovered!.sequence.id, quickSeq.id);
    },
  );

  test(
    'interval cold-start snooze schedules once without shifting to tomorrow, and overnight window joins yesterday',
    () async {
      final now = DateTime(2026, 12, 21, 1, 0);
      final overnight = IntervalTimer(
        id: 'overnight-1',
        name: 'Night Check',
        startTime: DateTime(2026, 12, 20, 22, 0),
        endTime: DateTime(2026, 12, 21, 6, 0),
        intervalValue: 2,
        intervalType: IntervalType.hour,
      );
      final nightCtrl = IntervalRunController(
        timer: overnight,
        cuePlayer: _TrackingCuePlayer(),
        scheduler: _ImmediateScheduler(),
        clock: () => now,
        historyLogger: (_) async {},
      )..onInit();
      expect(nightCtrl.nextAlarmTime.value, DateTime(2026, 12, 21, 2, 0));
      nightCtrl.onClose();

      final snoozeScheduler = _ImmediateScheduler();
      final oneTime = IntervalTimer(
        id: 'snooze-only-1',
        name: 'Reminder',
        startTime: DateTime(2026, 12, 20, 9, 0),
        endTime: DateTime(2026, 12, 20, 9, 0),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
        activeDays: const [],
      );
      await db.createIntervalTimer(oneTime);
      final snoozed = await IntervalSessionService().snoozeActiveOrRestored(
        const Duration(minutes: 5),
        timerId: oneTime.id,
        databaseService: db,
        cuePlayer: _TrackingCuePlayer(),
        scheduler: snoozeScheduler,
        clock: () => now,
      );
      await Future<void>.delayed(Duration.zero);
      expect(snoozed, isNotNull);
      expect(snoozeScheduler.scheduleCalls, 1);
      expect(snoozeScheduler.lastScheduled, hasLength(1));
      expect(
        snoozeScheduler.lastScheduled.single.at,
        now.add(const Duration(minutes: 5)),
      );
      expect(snoozeScheduler.lastScheduled.single.isCompletion, isTrue);
      await db.deleteIntervalTimer(oneTime.id);
    },
  );

  testWidgets(
    'Brew logs history, plays pour-end cue, plays one cue on catch-up, and BrewRunScreen shows complete actions',
    (tester) async {
      var now = DateTime(2026, 12, 21, 8, 0, 0);
      final cue = _TrackingCuePlayer();
      final logged = <SessionHistory>[];
      final recipe = BrewRecipe(
        id: 'brew-fix-1',
        name: 'Morning V60',
        method: BrewMethod.v60,
        doseGrams: 20,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 30,
            pourToFraction: 0.25,
            pourSeconds: 10,
          ),
          BrewStep(
            name: 'Pour 2',
            seconds: 30,
            pourToFraction: 1,
            pourSeconds: 15,
          ),
          BrewStep(name: 'Drawdown', seconds: 20, kind: BrewStepKind.drawdown),
        ],
      );
      final ctrl = BrewRunController(
        recipe: recipe,
        cuePlayer: cue,
        scheduler: _ImmediateScheduler(),
        clock: () => now,
        historyLogger: (h) async => logged.add(h),
      );
      await tester.pumpWidget(
        MaterialApp(home: BrewRunScreen(recipe: recipe, controller: ctrl)),
      );
      await tester.pump();
      await tester.tap(find.text('Start'));
      await tester.pump();

      // Pour window closing plays soft cue.
      now = now.add(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue.pourEnds, 1);

      // Multi-step jump past Pour 2 start and Drawdown start plays only 1 alarm cue.
      final liveAlarms = ctrl.pendingAlarms();
      expect(liveAlarms.first.at.difference(now).inSeconds, closeTo(19, 1));
      now = now.add(const Duration(seconds: 55));
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue.alarms, 1);

      // Finishing logs brew history and renders completion actions + mute + exit.
      now = now.add(const Duration(seconds: 25));
      await tester.pump(const Duration(milliseconds: 250));
      expect(logged, hasLength(1));
      expect(logged.single.sessionType, 'brew');
      expect(find.text('Brew complete'), findsOneWidget);
      expect(find.text('Brew Again'), findsOneWidget);
      expect(find.text('Back to Brews'), findsOneWidget);
      expect(find.byTooltip('Mute sound'), findsOneWidget);
      expect(find.byTooltip('End brew'), findsOneWidget);
      ctrl.onClose();
    },
  );

  testWidgets(
    'EditIntervalTimerScreen allows overnight end time with (+1 day) label',
    (tester) async {
      final timer = IntervalTimer(
        id: 'edit-overnight-1',
        name: 'Night Shift',
        startTime: DateTime(2026, 12, 21, 22, 0),
        endTime: DateTime(2026, 12, 22, 2, 0),
        intervalValue: 60,
        intervalType: IntervalType.minute,
      );
      await tester.pumpWidget(
        MaterialApp(home: EditIntervalTimerScreen(timer: timer, isNew: false)),
      );
      await tester.pump();
      expect(find.text('2:00 AM (+1 day)'), findsOneWidget);
    },
  );

  test(
    'SettingsController requests exact alarms only when notifications are already allowed',
    () async {
      final android =
          _FakeAndroidPlugin()
            ..notificationsEnabled = true
            ..exactEnabled = false;
      final plugin = _FakePlugin(android: android);
      LocalNotificationAlarmScheduler.resetForTesting(plugin: plugin);
      final settingsCtrl = SettingsController();
      settingsCtrl
          .notificationStatus
          .value = const NotificationPermissionStatus(
        notificationsEnabled: true,
        exactAlarmsEnabled: false,
      );
      // Verify tap does not jump to system notification settings.
      await settingsCtrl.handleNotificationAccessTap();
      expect(openedNotificationSettings, 0);
    },
  );

  test(
    'static iOS and Android platform configs include required alert entries',
    () {
      final entitlements =
          File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(
        entitlements,
        contains('com.apple.developer.usernotifications.time-sensitive'),
      );

      final pbxproj =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(
        pbxproj,
        contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'),
      );

      final appDelegate =
          File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('deactivateAudioSession'));
      expect(appDelegate, contains('hasBundledSound'));

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:showWhenLocked="true"'));
      expect(manifest, contains('android:turnScreenOn="true"'));
      expect(
        RegExp(
          r'^\s*<uses-permission[^>]*USE_EXACT_ALARM',
          multiLine: true,
        ).hasMatch(manifest),
        isFalse,
      );
    },
  );
}
