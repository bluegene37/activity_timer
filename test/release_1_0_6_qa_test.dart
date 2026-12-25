import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui show IsolateNameServer;

import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/controllers/interval_run_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/navigation/main_navigation.dart';
import 'package:activity_timer/screens/activity_list_screen.dart';
import 'package:activity_timer/screens/brew_list_screen.dart';
import 'package:activity_timer/screens/edit_interval_timer_screen.dart';
import 'package:activity_timer/screens/edit_timer_screen.dart';
import 'package:activity_timer/screens/settings_screen.dart';
import 'package:activity_timer/screens/timer_screen.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/brew_session_service.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/interval_session_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/theme/app_theme.dart';
import 'package:activity_timer/theme/brew_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// Gene - Dec, 25, 2026: import semantics for SemanticsAction.tap assertions
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:timezone/timezone.dart' as tz;

// Gene - Dec, 25, 2026: QA regression tests for 1.0.6+10 release fixes
class _FakeClock {
  _FakeClock(this.now);
  DateTime now;
  DateTime call() => now;
}

class _NoopCuePlayer implements CuePlayer, PromptCuePlayer {
  @override
  Future<void> playAlarm(AlarmSound sound) async {}

  @override
  Future<void> playCompletion() async {}

  @override
  Future<void> playStart() async {}

  @override
  Future<void> playCountdownTick() async {}

  @override
  Future<void> playHalfwayWarning() async {}

  @override
  Future<void> playPourWindowEnd() async {}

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
  final List<int> cancelledIds = <int>[];
  int zonedScheduleCalls = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    if (T == AndroidFlutterLocalNotificationsPlugin) {
      return android as T?;
    }
    return null;
  }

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
    pending[id] = scheduledDate;
  }

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    return [
      for (final id in pending.keys)
        PendingNotificationRequest(id, 'title', 'body', 'payload'),
    ];
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelledIds.add(id);
    pending.remove(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

double _contrastRatio(Color a, Color b) {
  final lumA = a.computeLuminance();
  final lumB = b.computeLuminance();
  final lighter = lumA > lumB ? lumA : lumB;
  final darker = lumA > lumB ? lumB : lumA;
  return (lighter + 0.05) / (darker + 0.05);
}

TimerSequence _sampleRoutine({String id = 'qa-routine-1'}) => TimerSequence(
  id: id,
  name: 'QA Routine',
  preparationSeconds: 0,
  timers: [
    ActivityTimer(
      id: 'qa-step-1',
      name: 'Step 1',
      durationInSeconds: 30,
      phase: IntervalPhase.work,
    ),
    ActivityTimer(
      id: 'qa-step-2',
      name: 'Step 2',
      durationInSeconds: 15,
      phase: IntervalPhase.rest,
    ),
  ],
);

IntervalTimer _sampleInterval({
  String id = 'qa-interval-1',
  bool isPointInTime = false,
  List<int>? activeDays,
  DateTime? startTime,
  DateTime? endTime,
  int intervalValue = 1,
  IntervalType intervalType = IntervalType.hour,
}) {
  final start = startTime ?? DateTime(2026, 12, 25, 9, 0);
  final end =
      endTime ?? (isPointInTime ? start : DateTime(2026, 12, 25, 17, 0));
  return IntervalTimer(
    id: id,
    name: 'QA Interval',
    startTime: start,
    endTime: end,
    intervalValue: intervalValue,
    intervalType: intervalType,
    isPointInTime: isPointInTime,
    activeDays: activeDays ?? const [1, 2, 3, 4, 5, 6, 7],
  );
}

BrewRecipe _sampleBrew() => BrewRecipe(
  id: 'qa-brew-1',
  name: 'Morning V60',
  method: BrewMethod.v60,
  doseGrams: 18,
  ratio: 16,
  steps: [
    BrewStep(name: 'Bloom', seconds: 45, pourToFraction: 0.2, pourSeconds: 10),
    BrewStep(name: 'Pour', seconds: 60, pourToFraction: 1.0, pourSeconds: 30),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DatabaseService db;

  setUpAll(() async {
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
      MethodChannel('dev.fluttercommunity.plus/wakelock'),
      MethodChannel('dev.genexis.activitytimer/platform'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getLocalTimezone') return 'UTC';
            return null;
          });
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    tempDir = await Directory.systemTemp.createTemp('release_1_0_6_qa');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    db = DatabaseService();
    await db.init();
    await AppSettings().loadSettings();
  });

  setUp(() async {
    ActivitySessionService().clear();
    IntervalSessionService().clear();
    BrewSessionService().clear();
    await resetLocator();
    LocalNotificationAlarmScheduler.resetForTesting();
  });

  tearDown(() async {
    ActivitySessionService().clear();
    IntervalSessionService().clear();
    BrewSessionService().clear();
    await resetLocator();
    LocalNotificationAlarmScheduler.resetForTesting();
    debugDefaultTargetPlatformOverride = null;
  });

  tearDownAll(() async {
    await db.closeBoxes();
    await tempDir.delete(recursive: true);
  });

  group('Background notification action handoff and journal', () {
    test(
      'main isolate port handles snooze and dismiss on active controller',
      () async {
        final clock = _FakeClock(DateTime(2026, 12, 25, 10, 0));
        final scheduler = _SpyScheduler();
        final plugin = _FakePlugin(android: _FakeAndroidPlugin());
        final seq = _sampleRoutine(id: 'port-act-1');
        final ctrl = ActivitySessionService().obtain(
          seq,
          cuePlayer: _NoopCuePlayer(),
          scheduler: scheduler,
          clock: clock.call,
        );
        expect(ctrl.isRunning.value, isTrue);

        LocalNotificationAlarmScheduler.registerMainIsolateActionPort(
          plugin: plugin,
        );
        final sendPort = ui.IsolateNameServer.lookupPortByName(
          LocalNotificationAlarmScheduler.bgActionPortName,
        );
        expect(sendPort, isNotNull);

        final snoozeReply = ReceivePort();
        sendPort!.send(<String, Object?>{
          'payload': 'activity:${seq.id}',
          'actionId': LocalNotificationAlarmScheduler.snooze5mActionId,
          'notificationId': 9001,
          'replyPort': snoozeReply.sendPort,
        });
        expect(await snoozeReply.first, isTrue);
        snoozeReply.close();
        expect(ctrl.isCompleted.value, isFalse);
        expect(ctrl.isRunning.value, isTrue);
        expect(ctrl.remainingMsNow, closeTo(300000, 1000));

        final dismissReply = ReceivePort();
        sendPort.send(<String, Object?>{
          'payload': 'activity:${seq.id}',
          'actionId': LocalNotificationAlarmScheduler.dismissActionId,
          'notificationId': 9001,
          'replyPort': dismissReply.sendPort,
        });
        expect(await dismissReply.first, isTrue);
        dismissReply.close();
        expect(ActivitySessionService().active.value, isNull);
      },
    );

    test('journal write and drain replay pending snooze and delete file', () async {
      final journalDir = await Directory.systemTemp.createTemp('qa_journal');
      addTearDown(() async {
        if (journalDir.existsSync()) {
          await journalDir.delete(recursive: true);
        }
      });
      LocalNotificationAlarmScheduler.journalDirOverrideForTesting = journalDir;

      final clock = _FakeClock(DateTime(2026, 12, 25, 11, 0));
      final scheduler = _SpyScheduler();
      final seq = _sampleRoutine(id: 'journal-act-1');
      final ctrl = ActivitySessionService().obtain(
        seq,
        cuePlayer: _NoopCuePlayer(),
        scheduler: scheduler,
        clock: clock.call,
      );
      ctrl.pause();
      expect(ctrl.isRunning.value, isFalse);

      await LocalNotificationAlarmScheduler.writeBackgroundActionJournal(
        payload: 'activity:${seq.id}',
        actionId: LocalNotificationAlarmScheduler.snooze5mActionId,
        notificationId: 9002,
        timestamp: DateTime.now(),
      );
      final file = File('${journalDir.path}/bg_notification_action.json');
      expect(file.existsSync(), isTrue);

      final drained =
          await LocalNotificationAlarmScheduler.drainPendingBackgroundActionJournal();
      expect(drained, isTrue);
      expect(file.existsSync(), isFalse);
      expect(ctrl.isRunning.value, isTrue);
      expect(ctrl.remainingMsNow, closeTo(300000, 1000));

      // Second drain is a no-op once the file has been deleted.
      expect(
        await LocalNotificationAlarmScheduler.drainPendingBackgroundActionJournal(),
        isFalse,
      );
    });
  });

  group('Recurring interval snooze and background-armed slot safety', () {
    test(
      'recurring interval startSnoozeOnly keeps repeating triggers and stays armed',
      () async {
        final clock = _FakeClock(DateTime(2026, 12, 25, 9, 5));
        final scheduler = _SpyScheduler();
        final timer = _sampleInterval(
          id: 'rec-snooze-1',
          isPointInTime: true,
          startTime: DateTime(2026, 12, 25, 9, 0),
          activeDays: const [1, 2, 3, 4, 5, 6, 7],
        );
        final ctrl = IntervalRunController(
          timer: timer,
          cuePlayer: _NoopCuePlayer(),
          scheduler: scheduler,
          clock: clock.call,
          historyLogger: (_) async {},
        );
        ctrl.startSnoozeOnly(const Duration(minutes: 5));
        await Future<void>.delayed(Duration.zero);

        expect(scheduler.lastScheduled.length, greaterThanOrEqualTo(2));
        expect(
          scheduler.lastScheduled.any((a) => a.body == 'Snooze finished.'),
          isTrue,
        );
        expect(
          scheduler.lastScheduled.any(
            (a) => a.matchDateTimeComponents == DateTimeComponents.time,
          ),
          isTrue,
        );

        // Advance past snooze finish: recurring timer must remain active and roll to next day.
        clock.now = DateTime(2026, 12, 25, 9, 11);
        ctrl.syncWithClock();
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.isCompleted.value, isFalse);
        expect(ctrl.isRunning.value, isTrue);
        expect(timer.isActive, isTrue);
        expect(ctrl.nextAlarmTime.value, DateTime(2026, 12, 26, 9, 0));
        ctrl.onClose();
      },
    );

    test(
      'onAppForegrounded leaves deferWhileForeground=false interval slots intact',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final plugin = _FakePlugin(android: _FakeAndroidPlugin());
        final now = DateTime.now();
        final armedTimer = _sampleInterval(
          id: 'bg-armed-keep',
          isPointInTime: true,
          startTime: now.add(const Duration(hours: 2)),
        );
        final slotBase = IntervalSessionService().slotBaseFor(armedTimer.id);
        final bgScheduler = LocalNotificationAlarmScheduler(
          plugin: plugin,
          idBase: slotBase,
          slotSize: IntervalSessionService.slotSize,
          deferWhileForeground: false,
        );
        await bgScheduler.schedule([
          ScheduledAlarm(
            id: 0,
            at: now.add(const Duration(hours: 2)),
            title: armedTimer.name,
            body: 'Scheduled alert',
            payload: 'interval:${armedTimer.id}',
            matchDateTimeComponents: DateTimeComponents.time,
          ),
        ]);
        expect(plugin.pending.containsKey(slotBase), isTrue);

        LocalNotificationAlarmScheduler.setAppInForeground(
          false,
          plugin: plugin,
        );
        await LocalNotificationAlarmScheduler.onAppForegrounded(plugin: plugin);
        expect(plugin.pending.containsKey(slotBase), isTrue);
        expect(plugin.cancelledIds, isNot(contains(slotBase)));
      },
    );

    testWidgets(
      'IntervalTimer caps generated alarms at maxAlarmsPerWindow and editor blocks > 1440',
      (tester) async {
        final tooDense = _sampleInterval(
          id: 'dense-1',
          startTime: DateTime(2026, 12, 25, 9, 0),
          endTime: DateTime(2026, 12, 25, 17, 0),
          intervalValue: 1,
          intervalType: IntervalType.second,
        );
        expect(tooDense.estimatedAlarmCount, 28801);
        expect(
          tooDense.getAllAlarmTimes().length,
          IntervalTimer.maxAlarmsPerWindow,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: EditIntervalTimerScreen(timer: tooDense, isNew: true),
          ),
        );
        await tester.pumpAndSettle();

        final previewText = find.textContaining(
          'exceeds max ${IntervalTimer.maxAlarmsPerWindow}',
        );
        await tester.scrollUntilVisible(
          previewText,
          200,
          scrollable:
              find
                  .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
        );
        expect(previewText, findsOneWidget);

        await tester.tap(find.text('SAVE'));
        await tester.pump();
        expect(find.byType(EditIntervalTimerScreen), findsOneWidget);
        expect(find.textContaining('Too many alarms'), findsOneWidget);
      },
    );
  });

  group('Run screen, session service, preset sheet, and history icon fixes', () {
    test(
      'ActivitySessionService.refreshIfActive clears active session when all steps removed',
      () async {
        final seq = _sampleRoutine(id: 'empty-clear-1');
        final ctrl = ActivitySessionService().obtain(
          seq,
          cuePlayer: _NoopCuePlayer(),
          scheduler: _SpyScheduler(),
        );
        expect(ctrl.isRunning.value, isTrue);

        final emptied = seq.copyWith(timers: const []);
        ActivitySessionService().refreshIfActive(emptied);
        expect(ActivitySessionService().active.value, isNull);
      },
    );

    testWidgets('TimerScreen Restart Activity starts running right away', (
      tester,
    ) async {
      final clock = _FakeClock(DateTime(2026, 12, 25, 8, 0));
      final ctrl = ActivityRunController(
        sequence: _sampleRoutine(id: 'restart-1'),
        cuePlayer: _NoopCuePlayer(),
        scheduler: _SpyScheduler(),
        clock: clock.call,
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      )..onInit();
      addTearDown(ctrl.onClose);

      clock.now = DateTime(2026, 12, 25, 8, 1);
      ctrl.syncWithClock();
      expect(ctrl.isCompleted.value, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: TimerScreen(sequence: ctrl.sequence, controller: ctrl),
        ),
      );
      await tester.pump();

      final restartBtn = find.text('Restart Activity');
      await tester.ensureVisible(restartBtn);
      await tester.tap(restartBtn);
      await tester.pump();

      expect(ctrl.isCompleted.value, isFalse);
      expect(ctrl.isRunning.value, isTrue);
    });

    testWidgets(
      'Preset Library switches segments cleanly and Stats shows coffee icon for brews',
      (tester) async {
        setUpLocator();
        await tester.runAsync(() async {
          await db.clearSessionHistory();
          await db.logSessionHistory(
            SessionHistory(
              title: 'Morning Pour-Over',
              totalDurationInSeconds: 180,
              sessionType: 'brew',
              category: 'custom',
            ),
          );
        });
        addTearDown(() async {
          await db.clearSessionHistory();
        });

        await tester.pumpWidget(const MaterialApp(home: ActivityListScreen()));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Open Preset Library and switch across All / Fitness / Work segments.
        await tester.tap(find.text('Explore Presets'));
        await tester.pumpAndSettle();
        final presetSheet = find.byType(DraggableScrollableSheet);
        await tester.tap(
          find.descendant(of: presetSheet, matching: find.text('Fitness')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: presetSheet, matching: find.text('Work')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: presetSheet, matching: find.text('All')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Open Stats sheet and confirm coffee icon renders for brew history.
        await tester.tap(find.byTooltip('Session History & Stats'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.coffee), findsOneWidget);
        expect(find.text('Morning Pour-Over'), findsOneWidget);
      },
    );
  });

  group('WCAG contrast and accessibility guidelines', () {
    test('readableAccent hits >= 4.5:1 across all 12 palette colors', () {
      const palette = <Color>[
        AppTheme.iosOrange,
        AppTheme.iosBlue,
        AppTheme.iosGreen,
        AppTheme.iosMint,
        AppTheme.iosTeal,
        AppTheme.iosIndigo,
        AppTheme.iosPurple,
        AppTheme.iosPink,
        AppTheme.iosRed,
        AppTheme.iosYellow,
        Color(0xFF3333A3),
        Color(0xFF607D8B),
      ];
      for (final color in palette) {
        final lightFg = AppTheme.readableAccent(color, isDark: false);
        final darkFg = AppTheme.readableAccent(color, isDark: true);
        expect(
          _contrastRatio(lightFg, Colors.white),
          greaterThanOrEqualTo(4.5),
          reason: 'light contrast failed for $color -> $lightFg',
        );
        expect(
          _contrastRatio(darkFg, const Color(0xFF1C1C1E)),
          greaterThanOrEqualTo(4.5),
          reason: 'dark contrast failed for $color -> $darkFg',
        );
      }

      final darkBrew = BrewTheme.paletteFor(Brightness.dark);
      expect(
        _contrastRatio(darkBrew.lead, darkBrew.paperRaised),
        greaterThanOrEqualTo(4.5),
      );
    });

    // Gene - Dec, 25, 2026: verify production QA fixes QA-001, QA-002, QA-004, QA-005, QA-007, and QA-008
    test(
      'QA-002 & QA-007: interval index >= 50 schedules cleanly and >20-step sessions keep completion alarm',
      () async {
        final fakePlugin = _FakePlugin(android: _FakeAndroidPlugin());
        LocalNotificationAlarmScheduler.resetForTesting(plugin: fakePlugin);
        LocalNotificationAlarmScheduler.setAppInForeground(
          false,
          plugin: fakePlugin,
        );

        final longTimer = IntervalTimer(
          id: 'qa002-long-interval',
          name: 'Every 10m',
          startTime: DateTime(2026, 12, 25, 8, 0),
          endTime: DateTime(2026, 12, 25, 20, 0),
          intervalValue: 10,
          intervalType: IntervalType.minute,
          activeDays: const <int>[],
        );
        final lateClock = _FakeClock(DateTime(2026, 12, 25, 16, 25));
        final slotBase = IntervalSessionService().slotBaseFor(longTimer.id);
        final scheduler = LocalNotificationAlarmScheduler(
          plugin: fakePlugin,
          idBase: slotBase,
          slotSize: IntervalSessionService.slotSize,
          clock: lateClock.call,
          deferWhileForeground: false,
        );
        final intervalCtrl = IntervalRunController(
          timer: longTimer,
          cuePlayer: _NoopCuePlayer(),
          scheduler: scheduler,
          clock: lateClock.call,
          historyLogger: (_) async {},
        )..onInit();
        addTearDown(intervalCtrl.onClose);

        expect(intervalCtrl.currentAlarmIndex.value, greaterThanOrEqualTo(50));
        final intervalAlarms = intervalCtrl.pendingAlarms();
        expect(
          intervalAlarms.length,
          LocalNotificationAlarmScheduler.maxPendingPerSession,
        );
        expect(intervalAlarms.last.isCompletion, isTrue);
        expect(
          intervalAlarms.map((a) => a.id).toSet().length,
          intervalAlarms.length,
        );
        for (final alarm in intervalAlarms) {
          expect(
            alarm.id,
            inInclusiveRange(0, IntervalSessionService.slotSize - 1),
          );
        }

        await scheduler.schedule(intervalAlarms);
        expect(fakePlugin.pending.length, intervalAlarms.length);
        for (final id in fakePlugin.pending.keys) {
          expect(
            id,
            inInclusiveRange(
              slotBase,
              slotBase + IntervalSessionService.slotSize - 1,
            ),
          );
        }

        // 25-step non-looping activity routine keeps its final completion alarm in the 20-alarm window.
        final longRoutine = TimerSequence(
          id: 'qa007-25-steps',
          name: '25-Step HIIT',
          preparationSeconds: 0,
          timers: [
            for (var i = 0; i < 25; i++)
              ActivityTimer(
                name: 'Step ${i + 1}',
                durationInSeconds: 10,
                phase: i.isEven ? IntervalPhase.work : IntervalPhase.rest,
              ),
          ],
        );
        final actCtrl = ActivityRunController(
          sequence: longRoutine,
          cuePlayer: _NoopCuePlayer(),
          scheduler: _SpyScheduler(),
          clock: lateClock.call,
          historyLogger: (_) async {},
        )..onInit();
        addTearDown(actCtrl.onClose);

        final actAlarms = actCtrl.pendingAlarms();
        expect(
          actAlarms.length,
          LocalNotificationAlarmScheduler.maxPendingPerSession,
        );
        expect(actAlarms.last.isCompletion, isTrue);
        expect(actAlarms.last.body, 'Routine complete.');
        expect(
          actAlarms.last.at,
          lateClock.now.add(const Duration(seconds: 250)),
        );
      },
    );

    test(
      'QA-004: Hive-free interval snooze keeps recurring alarms and journal queues multiple actions',
      () async {
        final fakePlugin = _FakePlugin(android: _FakeAndroidPlugin());
        LocalNotificationAlarmScheduler.resetForTesting(plugin: fakePlugin);
        LocalNotificationAlarmScheduler.journalDirOverrideForTesting = tempDir;

        const timerId = 'qa004-recurring';
        final slotBase = IntervalSessionService().slotBaseFor(timerId);
        final tomorrow = DateTime.now().add(const Duration(days: 1));
        fakePlugin.pending[slotBase + 1] = tomorrow;
        fakePlugin.pending[slotBase + 2] = tomorrow.add(
          const Duration(days: 1),
        );

        await LocalNotificationAlarmScheduler.handleBackgroundActionWithoutHive(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            id: 999,
            payload: 'interval:$timerId',
            actionId: LocalNotificationAlarmScheduler.snooze5mActionId,
          ),
          plugin: fakePlugin,
        );

        // Snooze alarm was added at slotBase + 49 without cancelling recurring slots 1 & 2.
        expect(
          fakePlugin.pending.containsKey(
            slotBase + IntervalSessionService.slotSize - 1,
          ),
          isTrue,
        );
        expect(fakePlugin.pending.containsKey(slotBase + 1), isTrue);
        expect(fakePlugin.pending.containsKey(slotBase + 2), isTrue);

        // Drain the journal entry from above before testing multi-entry queueing.
        final journalFile = File('${tempDir.path}/bg_notification_action.json');
        if (journalFile.existsSync()) {
          journalFile.deleteSync();
        }

        final routine = _sampleRoutine(id: 'qa004-act');
        final brew = _sampleBrew();
        ActivitySessionService().obtain(
          routine,
          cuePlayer: _NoopCuePlayer(),
          scheduler: _SpyScheduler(),
        );
        final brewCtrl = BrewSessionService().obtain(
          brew,
          cuePlayer: _NoopCuePlayer(),
          scheduler: _SpyScheduler(),
        );
        brewCtrl.start();

        await LocalNotificationAlarmScheduler.writeBackgroundActionJournal(
          payload: 'activity:${routine.id}',
          actionId: LocalNotificationAlarmScheduler.dismissActionId,
        );
        await LocalNotificationAlarmScheduler.writeBackgroundActionJournal(
          payload: 'brew:${brew.id}',
          actionId: LocalNotificationAlarmScheduler.dismissActionId,
        );

        final drained =
            await LocalNotificationAlarmScheduler.drainPendingBackgroundActionJournal();
        expect(drained, isTrue);
        expect(ActivitySessionService().active.value, isNull);
        expect(BrewSessionService().active.value, isNull);
      },
    );

    test(
      'QA-005: multi-armed interval budget stays under iOS 64 and Android 500 OS caps',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          final perTimerIos = IntervalSessionService.perTimerNotificationBudget(
            4,
          );
          expect(perTimerIos * 4, lessThanOrEqualTo(44));
          expect(perTimerIos, 11);

          final fakePlugin = _FakePlugin();
          LocalNotificationAlarmScheduler.resetForTesting(plugin: fakePlugin);
          final now = DateTime(2026, 12, 25, 10, 0);
          final scheduler = LocalNotificationAlarmScheduler(
            plugin: fakePlugin,
            idBase: LocalNotificationAlarmScheduler.intervalIdBase,
            slotSize: IntervalSessionService.slotSize,
            clock: () => now,
            maxPending: perTimerIos,
          );
          final alarms = [
            for (var i = 0; i < 20; i++)
              ScheduledAlarm(
                id: i,
                at: now.add(Duration(minutes: i + 1)),
                title: 'Check-in',
                body: 'Alarm ${i + 1}',
              ),
          ];
          await scheduler.schedule(alarms);
          expect(fakePlugin.pending.length, perTimerIos);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final perTimerAndroid =
              IntervalSessionService.perTimerNotificationBudget(10);
          expect(perTimerAndroid * 10, lessThanOrEqualTo(360));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'QA-001 & QA-008: screen reader tap actions exist on tabs/swatches/weekdays and Modern brew lead passes contrast',
      (tester) async {
        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        setUpLocator();

        try {
          await tester.pumpWidget(const MaterialApp(home: MainNavigation()));
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }

          for (final label in const [
            'Activities, tab 1 of 4',
            'Brew, tab 2 of 4',
            'Intervals, tab 3 of 4',
            'Settings, tab 4 of 4',
          ]) {
            final node = tester.getSemantics(find.bySemanticsLabel(label));
            expect(
              node.getSemanticsData().hasAction(SemanticsAction.tap),
              isTrue,
              reason:
                  '$label must expose SemanticsAction.tap for screen readers',
            );
          }

          await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
          await tester.pump(const Duration(milliseconds: 100));
          // ColorSelector renders only in Modern theme, so switch from default Coffee first.
          await tester.tap(find.text('Modern'));
          await tester.pumpAndSettle();
          final swatchNode = tester.getSemantics(
            find.bySemanticsLabel('Orange accent color'),
          );
          expect(
            swatchNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: EditTimerScreen(
                timer: ActivityTimer(
                  name: 'Focus',
                  durationInSeconds: 60,
                  phase: IntervalPhase.none,
                ),
                isNew: true,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          await tester.tap(find.text('No Icon'));
          await tester.pumpAndSettle();
          final iconTileNode = tester.getSemantics(
            find.bySemanticsLabel(TimerIcons.all.first.label),
          );
          expect(
            iconTileNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          await tester.tap(find.text(TimerIcons.all.first.label));
          await tester.pumpAndSettle();

          await tester.pumpWidget(
            MaterialApp(
              home: EditIntervalTimerScreen(
                timer: _sampleInterval(id: 'qa001-weekdays'),
                isNew: false,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          await tester.scrollUntilVisible(
            find.byKey(const Key('weekday-chip-1')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.byKey(const Key('weekday-chip-1')));
          await tester.pump();
          final mondayNode = tester.getSemantics(
            find.bySemanticsLabel('Monday'),
          );
          expect(
            mondayNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          // Verify Modern BrewTheme.of(context).lead clears 4.5:1 even on bright yellow and dark deep indigo.
          late BrewPalette yellowLightPalette;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getLightTheme(AppTheme.iosYellow),
              home: Builder(
                builder: (context) {
                  yellowLightPalette = BrewTheme.of(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          expect(
            _contrastRatio(
              yellowLightPalette.lead,
              yellowLightPalette.paperRaised,
            ),
            greaterThanOrEqualTo(4.5),
          );

          late BrewPalette indigoDarkPalette;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getDarkTheme(const Color(0xFF3333A3)),
              home: Builder(
                builder: (context) {
                  indigoDarkPalette = BrewTheme.of(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          expect(
            _contrastRatio(
              indigoDarkPalette.lead,
              indigoDarkPalette.paperRaised,
            ),
            greaterThanOrEqualTo(4.5),
          );

          // Verify readableOnTint & destructiveColor clear 4.5:1 across light and dark modes.
          for (final color in const <Color>[
            AppTheme.iosOrange,
            AppTheme.iosBlue,
            AppTheme.iosGreen,
            AppTheme.iosMint,
            AppTheme.iosPink,
            AppTheme.iosYellow,
            Color(0xFF3333A3),
            Color(0xFF607D8B),
          ]) {
            final lightTint = Color.alphaBlend(
              color.withValues(alpha: 0.15),
              AppTheme.cardBackground(isDark: false),
            );
            final darkTint = Color.alphaBlend(
              color.withValues(alpha: 0.15),
              AppTheme.cardBackground(isDark: true),
            );
            expect(
              _contrastRatio(
                AppTheme.readableOnTint(color, isDark: false),
                lightTint,
              ),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              _contrastRatio(
                AppTheme.readableOnTint(color, isDark: true),
                darkTint,
              ),
              greaterThanOrEqualTo(4.5),
            );
          }
          expect(
            _contrastRatio(
              AppTheme.destructiveColor(isDark: false),
              Colors.white,
            ),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            _contrastRatio(
              AppTheme.destructiveColor(isDark: true),
              const Color(0xFF1C1C1E),
            ),
            greaterThanOrEqualTo(4.5),
          );
        } finally {
          await AppSettings().setThemeStyle(AppThemeStyle.coffee);
          handle.dispose();
        }
      },
    );

    testWidgets(
      'labeled and iOS tap target guidelines hold across shell, floaters, sheets, and editors',
      (tester) async {
        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        setUpLocator();

        try {
          ActivitySessionService().obtain(
            _sampleRoutine(id: 'a11y-act'),
            cuePlayer: _NoopCuePlayer(),
            scheduler: _SpyScheduler(),
          );
          IntervalSessionService().obtain(
            _sampleInterval(id: 'a11y-int'),
            cuePlayer: _NoopCuePlayer(),
            scheduler: _SpyScheduler(),
          );
          final brewCtrl = BrewSessionService().obtain(
            _sampleBrew(),
            cuePlayer: _NoopCuePlayer(),
            scheduler: _SpyScheduler(),
          );
          brewCtrl.start();

          await tester.pumpWidget(const MaterialApp(home: MainNavigation()));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }

          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

          await tester.pumpWidget(const MaterialApp(home: BrewListScreen()));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.tap(find.text('Brew Library'));
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();

          await tester.pumpWidget(
            MaterialApp(
              home: EditTimerScreen(
                timer: ActivityTimer(
                  name: 'Focus',
                  durationInSeconds: 60,
                  phase: IntervalPhase.none,
                ),
                isNew: true,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

          await tester.pumpWidget(
            MaterialApp(
              home: EditIntervalTimerScreen(
                timer: _sampleInterval(id: 'a11y-edit-int'),
                isNew: false,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

          await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
          await tester.pump(const Duration(milliseconds: 100));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        } finally {
          ActivitySessionService().clear();
          IntervalSessionService().clear();
          BrewSessionService().clear();
          handle.dispose();
        }
      },
    );
  });
}
