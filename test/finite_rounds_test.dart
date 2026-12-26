import 'dart:io';

import 'package:activity_timer/controllers/activity_list_controller.dart';
import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/screens/activity_list_screen.dart';
import 'package:activity_timer/screens/timer_list_screen.dart';
import 'package:activity_timer/screens/timer_screen.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/voice_coach.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _RecordingCue implements CuePlayer {
  int alarms = 0;
  int completions = 0;
  int starts = 0;

  @override
  Future<void> playAlarm(AlarmSound sound) async => alarms++;

  @override
  Future<void> playCompletion() async => completions++;

  @override
  Future<void> playStart() async => starts++;

  @override
  Future<void> dispose() async {}
}

class _RecordingScheduler implements AlarmScheduler {
  List<ScheduledAlarm> scheduled = const [];

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {
    scheduled = alarms;
  }

  @override
  Future<void> cancelAll() async {}
}

class _RecordingVoice implements VoiceCoach {
  final List<String> spoken = [];

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

TimerSequence _twoStepSequence({
  int targetRounds = 3,
  bool defaultLoopEnabled = false,
  int preparationSeconds = 0,
}) => TimerSequence(
  name: 'Circuit',
  preparationSeconds: preparationSeconds,
  defaultLoopEnabled: defaultLoopEnabled,
  targetRounds: targetRounds,
  timers: [
    ActivityTimer(
      name: 'Work',
      durationInSeconds: 10,
      phase: IntervalPhase.work,
    ),
    ActivityTimer(
      name: 'Rest',
      durationInSeconds: 5,
      phase: IntervalPhase.rest,
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    tempDir = await Directory.systemTemp.createTemp('finite_rounds_test');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(AppSettingsDataAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(ActivityTimerAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(TimerSequenceAdapter());
    }
    if (!Hive.isAdapterRegistered(6)) {
      Hive.registerAdapter(SessionHistoryAdapter());
    }
    if (!Hive.isAdapterRegistered(7)) {
      Hive.registerAdapter(IntervalPhaseAdapter());
    }
  });

  tearDown(() async {
    await AppSettings().setVoiceCoachingEnabled(false);
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('TimerSequence finite rounds model', () {
    test('preserves backwards compatibility and computes total duration', () {
      final single = _twoStepSequence(targetRounds: 1);
      expect(single.effectiveRounds, 1);
      expect(single.hasFiniteRounds, isFalse);
      expect(single.totalDurationWithRounds, 15);

      final finite = _twoStepSequence(targetRounds: 4);
      expect(finite.effectiveRounds, 4);
      expect(finite.hasFiniteRounds, isTrue);
      expect(finite.totalDurationWithRounds, 60);

      // Infinite loop overrides finite rounds display.
      final infinite = _twoStepSequence(
        targetRounds: 4,
        defaultLoopEnabled: true,
      );
      expect(infinite.hasFiniteRounds, isFalse);
      expect(infinite.totalDurationWithRounds, 15);

      // JSON round-trip and missing field fallback.
      final decoded = TimerSequence.fromJson(finite.toJson());
      expect(decoded.targetRounds, 4);
      final legacy = TimerSequence.fromJson({
        'name': 'Legacy',
        'timers': [
          {'name': 'Step', 'durationInSeconds': 10},
        ],
      });
      expect(legacy.targetRounds, 1);
    });
  });

  group('ActivityRunController finite rounds engine', () {
    testWidgets(
      'completes cleanly on final round and announces round rollover via voice',
      (tester) async {
        await AppSettings().setVoiceCoachingEnabled(true);
        var now = DateTime(2026, 12, 26, 9, 0);
        final cues = _RecordingCue();
        final voice = _RecordingVoice();
        final logged = <SessionHistory>[];

        final controller = ActivityRunController(
          sequence: _twoStepSequence(targetRounds: 3),
          cuePlayer: cues,
          scheduler: _RecordingScheduler(),
          voiceCoach: voice,
          clock: () => now,
          historyLogger: (h) async => logged.add(h),
          sequenceSaver: (_) async {},
          sessionSaver: (_) async {},
          sessionClearer: () async {},
        );
        controller.onInit();
        expect(controller.targetRounds.value, 3);
        expect(controller.isFiniteRounds, isTrue);

        Future<void> advance(Duration d) async {
          const step = Duration(milliseconds: 100);
          var left = d;
          while (left > Duration.zero) {
            final chunk = left > step ? step : left;
            now = now.add(chunk);
            await tester.pump(chunk);
            left -= chunk;
          }
        }

        controller.start();
        // Round 1 (15s) -> enters Round 2 step 0.
        await advance(const Duration(seconds: 15, milliseconds: 400));
        expect(controller.loopCount.value, 1);
        expect(controller.currentIndex.value, 0);
        expect(voice.spoken, contains('Round 2 of 3, Work'));

        // Round 2 + Round 3 (30s more) -> completes cleanly.
        await advance(const Duration(seconds: 30, milliseconds: 400));
        expect(controller.isCompleted.value, isTrue);
        expect(controller.loopCount.value, 2);
        expect(cues.completions, 1);
        expect(logged, hasLength(1));

        controller.onClose();
      },
    );

    test('multi-round overshoot lands in exact round and clamps completion', () {
      final now = DateTime(2026, 12, 26, 9, 0);
      final controller = ActivityRunController(
        sequence: _twoStepSequence(targetRounds: 3),
        cuePlayer: _RecordingCue(),
        scheduler: _RecordingScheduler(),
        voiceCoach: _RecordingVoice(),
        clock: () => now,
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      controller.onInit();

      // Advance past step 0 (10s) with 18s overshoot -> skips Rest (5s) + Work (10s), lands 3s into Round 2 Rest (2s left).
      controller.advance(overshootMs: 18000, playCue: false);
      expect(controller.isCompleted.value, isFalse);
      expect(controller.loopCount.value, 1);
      expect(controller.currentIndex.value, 1);
      expect(controller.remainingMs.value, 2000);

      // Huge overshoot past remaining rounds -> completes cleanly instead of looping forever.
      controller.advance(overshootMs: 60000, playCue: false);
      expect(controller.isCompleted.value, isTrue);

      controller.onClose();
    });

    test(
      'skipToNext wraps across finite rounds and completes at final step',
      () {
        final controller = ActivityRunController(
          sequence: _twoStepSequence(targetRounds: 2),
          cuePlayer: _RecordingCue(),
          scheduler: _RecordingScheduler(),
          voiceCoach: _RecordingVoice(),
          historyLogger: (_) async {},
          sequenceSaver: (_) async {},
          sessionSaver: (_) async {},
          sessionClearer: () async {},
        );
        controller.onInit();

        controller.skipToNext(); // Round 1 step 1 (Rest)
        expect(controller.currentIndex.value, 1);
        expect(controller.loopCount.value, 0);

        controller.skipToNext(); // Round 2 step 0 (Work)
        expect(controller.currentIndex.value, 0);
        expect(controller.loopCount.value, 1);

        controller.skipToNext(); // Round 2 step 1 (Rest)
        expect(controller.currentIndex.value, 1);
        expect(controller.loopCount.value, 1);

        controller.skipToNext(); // Complete!
        expect(controller.isCompleted.value, isTrue);

        controller.onClose();
      },
    );

    test('pendingAlarms schedules across finite rounds and caps at 60', () {
      final now = DateTime(2026, 12, 26, 9, 0);
      final controller = ActivityRunController(
        sequence: _twoStepSequence(targetRounds: 3, preparationSeconds: 5),
        cuePlayer: _RecordingCue(),
        scheduler: _RecordingScheduler(),
        voiceCoach: _RecordingVoice(),
        clock: () => now,
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      controller.onInit();

      final alarms = controller.pendingAlarms();
      // 1 prep alarm + 3 rounds * 2 steps = 7 alarms.
      expect(alarms, hasLength(7));
      expect(alarms.last.isCompletion, isTrue);
      expect(alarms.where((a) => a.isCompletion), hasLength(1));
      expect(alarms[2].body, contains('Round 2 of 3'));
      controller.onClose();

      final hugeController = ActivityRunController(
        sequence: _twoStepSequence(targetRounds: 50),
        cuePlayer: _RecordingCue(),
        scheduler: _RecordingScheduler(),
        voiceCoach: _RecordingVoice(),
        clock: () => now,
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      hugeController.onInit();
      final cappedAlarms = hugeController.pendingAlarms();
      expect(
        cappedAlarms.length,
        LocalNotificationAlarmScheduler.maxPendingPerSession,
      );
      expect(cappedAlarms.last.isCompletion, isTrue);
      hugeController.onClose();
    });

    test('restoreFromSnapshot preserves targetRounds', () {
      final controller = ActivityRunController(
        sequence: _twoStepSequence(targetRounds: 1),
        cuePlayer: _RecordingCue(),
        scheduler: _RecordingScheduler(),
        voiceCoach: _RecordingVoice(),
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      controller.onInit();
      controller.restoreFromSnapshot(
        initialIndex: 1,
        wasPreparing: false,
        wasRunning: false,
        savedRemainingMs: 4000,
        deadlineMs: null,
        savedLoopEnabled: false,
        savedLoopCount: 2,
        savedTargetRounds: 5,
      );
      expect(controller.targetRounds.value, 5);
      expect(controller.isFiniteRounds, isTrue);
      expect(controller.loopCount.value, 2);
      controller.onClose();
    });
  });

  group('Finite rounds UI', () {
    testWidgets(
      'TimerListScreen rounds sheet updates sequence and ActivityListScreen / TimerScreen show badges',
      (tester) async {
        final db = DatabaseService();
        late TimerSequence seq;
        await tester.runAsync(() async {
          await db.init();
          seq = _twoStepSequence(targetRounds: 1);
          await db.createActivitySequence(seq);
        });

        setUpLocator();
        await tester.runAsync(() async {
          await locator<ActivityListController>().loadSequences();
        });

        await tester.pumpWidget(
          MaterialApp(home: TimerListScreen(sequence: seq)),
        );
        await tester.pump();

        expect(find.byKey(const Key('timer-list-rounds-chip')), findsOneWidget);
        await tester.tap(find.byKey(const Key('timer-list-rounds-chip')));
        await tester.pumpAndSettle();

        expect(find.text('Routine Rounds'), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(find.text('4x'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(seq.targetRounds, 4);
        expect(seq.defaultLoopEnabled, isFalse);

        // ActivityListScreen card reflects 4x badge.
        await tester.runAsync(() async {
          await locator<ActivityListController>().loadSequences();
        });
        await tester.pumpWidget(const MaterialApp(home: ActivityListScreen()));
        await tester.pump();
        expect(find.text('4x'), findsOneWidget);

        // TimerScreen shows Round 1 of 4 and next round preview on last step.
        final runController = ActivityRunController(
          sequence: seq,
          cuePlayer: _RecordingCue(),
          scheduler: _RecordingScheduler(),
          voiceCoach: _RecordingVoice(),
          historyLogger: (_) async {},
          sequenceSaver: (_) async {},
          sessionSaver: (_) async {},
          sessionClearer: () async {},
        );
        runController.onInit();

        await tester.pumpWidget(
          MaterialApp(
            home: TimerScreen(sequence: seq, controller: runController),
          ),
        );
        await tester.pump();
        expect(find.text('Round 1 of 4'), findsOneWidget);

        // Skip to final step of Round 1 -> preview shows Round 2.
        runController.skipToNext();
        await tester.pump();
        expect(find.textContaining('Round 2'), findsOneWidget);

        runController.onClose();
      },
    );
  });
}
