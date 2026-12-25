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
