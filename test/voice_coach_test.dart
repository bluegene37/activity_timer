import 'dart:io';

import 'package:activity_timer/components/visual_pulse_overlay.dart';
import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/controllers/app_controller.dart';
import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/controllers/interval_run_controller.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
import 'package:activity_timer/screens/interval_timer_screen.dart';
import 'package:activity_timer/screens/settings_screen.dart';
import 'package:activity_timer/screens/timer_screen.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/voice_coach.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _FakeVoiceCoach implements VoiceCoach {
  final List<String> spoken = [];
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
  }
}

class _FakeCuePlayer implements CuePlayer, PromptCuePlayer {
  final List<String> events = [];

  @override
  Future<void> playAlarm(AlarmSound sound) async => events.add('alarm');

  @override
  Future<void> playCompletion() async => events.add('complete');

  @override
  Future<void> playStart() async => events.add('start');

  @override
  Future<void> playCountdownTick() async => events.add('tick');

  @override
  Future<void> playHalfwayWarning() async => events.add('halfway');

  @override
  Future<void> playPourWindowEnd() async => events.add('pour_end');

  @override
  Future<void> dispose() async {}
}

class _FakeAlarmScheduler implements AlarmScheduler {
  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {}

  @override
  Future<void> cancelAll() async {}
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
    tempDir = await Directory.systemTemp.createTemp('voice_coach_test');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(AppSettingsDataAdapter());
    }
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.genexis.activitytimer/platform'),
          null,
        );
    await AppSettings().setVoiceCoachingEnabled(false);
    await AppSettings().setVoiceSpeechRate(0.5);
    await AppSettings().setVisualPulseEnabled(false);
    await AppSettings().setHalfwayWarningEnabled(false);
    await AppSettings().setCountdownBeepsEnabled(true);
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('VoicePhrases', () {
    test('formats spoken durations cleanly', () {
      expect(VoicePhrases.spokenDuration(1), '1 second');
      expect(VoicePhrases.spokenDuration(45), '45 seconds');
      expect(VoicePhrases.spokenDuration(60), '1 minute');
      expect(VoicePhrases.spokenDuration(90), '1 minute 30 seconds');
      expect(VoicePhrases.spokenDuration(120), '2 minutes');
      expect(VoicePhrases.spokenDuration(3665), '1 hour 1 minute 5 seconds');
    });

    test('formats activity, brew, and interval announcements', () {
      expect(
        VoicePhrases.activityStepStart(
          stepName: 'Burpees',
          durationSeconds: 45,
        ),
        'Burpees, 45 seconds',
      );
      expect(
        VoicePhrases.activityStepStart(
          stepName: 'Work',
          durationSeconds: 30,
          roundNumber: 2,
          totalRounds: 4,
        ),
        'Round 2 of 4, Work',
      );
      expect(
        VoicePhrases.activityStepStart(
          stepName: 'Work',
          durationSeconds: 30,
          roundNumber: 3,
        ),
        'Round 3, Work',
      );
      expect(VoicePhrases.activityComplete('HIIT'), 'HIIT complete');
      expect(
        VoicePhrases.brewStepStart(stepName: 'Bloom', targetGrams: 60),
        'Bloom, pour to 60 grams',
      );
      expect(VoicePhrases.brewStepStart(stepName: 'Drawdown'), 'Drawdown');
      expect(VoicePhrases.brewPourStop(), 'Stop pouring, wait');
      expect(VoicePhrases.brewComplete(), 'Brew complete');
      expect(VoicePhrases.intervalAlarm('Hydrate'), 'Hydrate');
      expect(VoicePhrases.intervalComplete('Hydrate'), 'Hydrate complete');
    });
  });

  group('PlatformVoiceCoach', () {
    test('invokes speak and stopSpeech over platform channel', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dev.genexis.activitytimer/platform'),
            (call) async {
              calls.add(call);
              return true;
            },
          );

      final coach = PlatformVoiceCoach(rateProvider: () => 0.62);
      await coach.speak('Bloom, pour to 60 grams');
      await coach.speak('   ');
      await coach.stop();

      expect(calls.length, 2);
      expect(calls[0].method, 'speak');
      expect(calls[0].arguments, {
        'text': 'Bloom, pour to 60 grams',
        'rate': 0.62,
      });
      expect(calls[1].method, 'stopSpeech');
    });

    test('swallows MissingPluginException cleanly', () async {
      final coach = PlatformVoiceCoach();
      await expectLater(coach.speak('Halfway'), completes);
      await expectLater(coach.stop(), completes);
    });
  });

  group('VisualPulseOverlay', () {
    testWidgets(
      'animates safely on pulse cues and respects disableAnimations',
      (tester) async {
        PulseCue? cue = const PulseCue(id: 1, kind: PulseKind.transition);

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder:
                  (context, setState) => VisualPulseOverlay(
                    pulseCue: cue,
                    color: Colors.orange,
                    enabled: true,
                    child: Scaffold(
                      body: TextButton(
                        onPressed:
                            () => setState(() {
                              cue = const PulseCue(
                                id: 2,
                                kind: PulseKind.countdown,
                              );
                            }),
                        child: const Text('Trigger'),
                      ),
                    ),
                  ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Trigger'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Trigger'), findsOneWidget);

        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: VisualPulseOverlay(
                pulseCue: PulseCue(id: 3, kind: PulseKind.completion),
                color: Colors.green,
                enabled: true,
                child: Scaffold(body: Text('Still')),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Still'), findsOneWidget);
      },
    );
  });

  group('SettingsScreen voice & pulse controls', () {
    testWidgets('toggles voice coaching, speech rate, test voice, and pulse', (
      tester,
    ) async {
      final spoken = <Map<Object?, Object?>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dev.genexis.activitytimer/platform'),
            (call) async {
              if (call.method == 'speak') {
                spoken.add(Map<Object?, Object?>.from(call.arguments as Map));
                return true;
              }
              return null;
            },
          );

      setUpLocator();
      final appController = locator<AppController>();

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      final voiceSwitch = find.byKey(const Key('settings-voice-coaching'));
      final pulseSwitch = find.byKey(const Key('settings-visual-pulse'));
      await tester.scrollUntilVisible(
        voiceSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(voiceSwitch, findsOneWidget);
      expect(find.text('Test Voice'), findsNothing);

      await tester.tap(voiceSwitch);
      await tester.pumpAndSettle();
      expect(appController.voiceCoachingEnabled.value, isTrue);
      expect(find.text('Test Voice'), findsOneWidget);
      expect(find.text('Slow'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Brisk'), findsOneWidget);

      await tester.tap(find.text('Brisk'));
      await tester.pumpAndSettle();
      expect(appController.voiceSpeechRate.value, 0.62);

      await tester.tap(find.text('Test Voice'));
      await tester.pumpAndSettle();
      expect(spoken, hasLength(1));
      expect(spoken.first['rate'], 0.62);

      await tester.scrollUntilVisible(
        pulseSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(pulseSwitch);
      await tester.pumpAndSettle();
      expect(appController.visualPulseEnabled.value, isTrue);
    });
  });

  group('Run controllers voice coaching and visual pulses', () {
    testWidgets(
      'ActivityRunController speaks steps, halfway, spoken 3-2-1, and cancels on pause',
      (tester) async {
        await AppSettings().setVoiceCoachingEnabled(true);
        await AppSettings().setCountdownBeepsEnabled(true);
        await AppSettings().setHalfwayWarningEnabled(true);
        final voice = _FakeVoiceCoach();
        final cues = _FakeCuePlayer();
        var now = DateTime(2026, 12, 26, 9, 0);
        final sequence = TimerSequence(
          name: 'HIIT',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(
              name: 'Sprint',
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

        final controller = ActivityRunController(
          sequence: sequence,
          cuePlayer: cues,
          scheduler: _FakeAlarmScheduler(),
          voiceCoach: voice,
          clock: () => now,
          historyLogger: (_) async {},
          sequenceSaver: (_) async {},
          sessionSaver: (_) async {},
          sessionClearer: () async {},
        );
        controller.onInit();
        controller.start();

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

        // Wait 300ms for initial step announcement after start.
        await advance(const Duration(milliseconds: 300));
        expect(voice.spoken, ['Sprint, 10 seconds']);
        expect(controller.pulseCue.value?.kind, PulseKind.transition);

        // Advance past 5.0s + 280ms chime delay -> halfway cue speaks "Halfway".
        await advance(const Duration(milliseconds: 5000));
        expect(voice.spoken, contains('Halfway'));

        // Advance through 3-2-1 (t=9.1s) -> spoken countdown replaces tick beeps.
        await advance(const Duration(milliseconds: 3800));
        expect(voice.spoken, containsAll(['3', '2', '1']));
        expect(cues.events.where((e) => e == 'tick'), isEmpty);

        // Cross step boundary into Rest (t=10.1s) -> chime fires, then speech after 280ms.
        await advance(const Duration(milliseconds: 1000));
        expect(controller.currentIndex.value, 1);
        expect(voice.spoken.last, isNot('Rest, 5 seconds'));
        await advance(const Duration(milliseconds: 300));
        expect(voice.spoken.last, 'Rest, 5 seconds');

        // Pause cancels speech.
        final stopsBefore = voice.stopCalls;
        controller.pause();
        expect(voice.stopCalls, greaterThan(stopsBefore));

        // Finish Rest -> completion announcement.
        controller.start();
        await advance(const Duration(seconds: 5, milliseconds: 400));
        expect(controller.isCompleted.value, isTrue);
        expect(voice.spoken.last, 'HIIT complete');
        expect(controller.pulseCue.value?.kind, PulseKind.completion);

        controller.onClose();
      },
    );

    testWidgets(
      'ActivityRunController cancels pending 280ms speech if paused immediately',
      (tester) async {
        await AppSettings().setVoiceCoachingEnabled(true);
        final voice = _FakeVoiceCoach();
        var now = DateTime(2026, 12, 26, 9, 0);
        final sequence = TimerSequence(
          name: 'Quick',
          preparationSeconds: 0,
          timers: [
            ActivityTimer(name: 'Step A', durationInSeconds: 5),
            ActivityTimer(name: 'Step B', durationInSeconds: 5),
          ],
        );

        final controller = ActivityRunController(
          sequence: sequence,
          cuePlayer: _FakeCuePlayer(),
          scheduler: _FakeAlarmScheduler(),
          voiceCoach: voice,
          clock: () => now,
          historyLogger: (_) async {},
          sequenceSaver: (_) async {},
          sessionSaver: (_) async {},
          sessionClearer: () async {},
        );
        controller.onInit();
        controller.start();
        now = now.add(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        controller.pause();
        now = now.add(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        expect(voice.spoken, isEmpty);
        controller.onClose();
      },
    );

    testWidgets(
      'BrewRunController speaks pour targets, pour stop, and brew complete',
      (tester) async {
        await AppSettings().setVoiceCoachingEnabled(true);
        final voice = _FakeVoiceCoach();
        final cues = _FakeCuePlayer();
        var now = DateTime(2026, 12, 26, 9, 0);
        final recipe = BrewRecipe(
          name: 'V60',
          method: BrewMethod.v60,
          doseGrams: 20,
          ratio: 15,
          steps: [
            BrewStep(
              name: 'Bloom',
              seconds: 10,
              pourToFraction: 0.2,
              pourSeconds: 4,
            ),
            BrewStep(
              name: 'Main Pour',
              seconds: 10,
              pourToFraction: 1.0,
              pourSeconds: 6,
            ),
          ],
        );

        final controller = BrewRunController(
          recipe: recipe,
          cuePlayer: cues,
          scheduler: _FakeAlarmScheduler(),
          voiceCoach: voice,
          clock: () => now,
          historyLogger: (_) async {},
        );

        Future<void> advance(Duration d) async {
          const step = Duration(milliseconds: 200);
          var left = d;
          while (left > Duration.zero) {
            final chunk = left > step ? step : left;
            now = now.add(chunk);
            await tester.pump(chunk);
            left -= chunk;
          }
        }

        controller.start();
        await advance(const Duration(milliseconds: 400));
        expect(voice.spoken, ['Bloom, pour to 60 grams']);

        // Cross pour window (4s).
        await advance(const Duration(seconds: 4, milliseconds: 200));
        expect(voice.spoken, contains('Stop pouring, wait'));

        // Cross into Main Pour (10s).
        await advance(const Duration(seconds: 6, milliseconds: 400));
        expect(voice.spoken, contains('Main Pour, pour to 300 grams'));

        // Finish brew (20s).
        await advance(const Duration(seconds: 10, milliseconds: 400));
        expect(controller.isFinished.value, isTrue);
        expect(voice.spoken.last, 'Brew complete');
        expect(controller.pulseCue.value?.kind, PulseKind.completion);

        controller.onClose();
      },
    );

    testWidgets('IntervalRunController speaks alarm name and completion', (
      tester,
    ) async {
      await AppSettings().setVoiceCoachingEnabled(true);
      final voice = _FakeVoiceCoach();
      final base = DateTime(2026, 12, 26, 9, 0);
      var now = base;
      final intervalTimer = IntervalTimer(
        name: 'Stand Up',
        startTime: base.add(const Duration(seconds: 5)),
        endTime: base.add(const Duration(seconds: 10)),
        intervalValue: 5,
        intervalType: IntervalType.second,
        activeDays: const [],
      );

      final controller = IntervalRunController(
        timer: intervalTimer,
        cuePlayer: _FakeCuePlayer(),
        scheduler: _FakeAlarmScheduler(),
        voiceCoach: voice,
        clock: () => now,
        historyLogger: (_) async {},
      );
      controller.onInit();

      Future<void> advance(Duration d) async {
        const step = Duration(milliseconds: 500);
        var left = d;
        while (left > Duration.zero) {
          final chunk = left > step ? step : left;
          now = now.add(chunk);
          await tester.pump(chunk);
          left -= chunk;
        }
      }

      await advance(const Duration(seconds: 5, milliseconds: 500));
      expect(voice.spoken, ['Stand Up']);
      expect(controller.pulseCue.value?.kind, PulseKind.transition);

      await advance(const Duration(seconds: 5, milliseconds: 500));
      expect(controller.isCompleted.value, isTrue);
      expect(voice.spoken.last, 'Stand Up complete');
      expect(controller.pulseCue.value?.kind, PulseKind.completion);

      controller.onClose();
    });

    testWidgets('Run screens expose voice coaching toggle button', (
      tester,
    ) async {
      setUpLocator();
      final voice = _FakeVoiceCoach();
      final sequence = TimerSequence(
        name: 'Routine',
        preparationSeconds: 0,
        timers: [ActivityTimer(name: 'Work', durationInSeconds: 30)],
      );
      final activityController = ActivityRunController(
        sequence: sequence,
        cuePlayer: _FakeCuePlayer(),
        scheduler: _FakeAlarmScheduler(),
        voiceCoach: voice,
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      activityController.onInit();

      await tester.pumpWidget(
        MaterialApp(
          home: TimerScreen(sequence: sequence, controller: activityController),
        ),
      );
      await tester.pump();
      expect(find.byTooltip('Enable voice coaching'), findsOneWidget);
      await tester.tap(find.byTooltip('Enable voice coaching'));
      await tester.pump();
      expect(activityController.isVoiceEnabled.value, isTrue);
      expect(find.byTooltip('Disable voice coaching'), findsOneWidget);
      activityController.onClose();

      final recipe = BrewRecipe(
        name: 'V60',
        method: BrewMethod.v60,
        doseGrams: 18,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 30,
            pourToFraction: 1.0,
            pourSeconds: 10,
          ),
        ],
      );
      final brewController = BrewRunController(
        recipe: recipe,
        cuePlayer: _FakeCuePlayer(),
        scheduler: _FakeAlarmScheduler(),
        voiceCoach: voice,
        historyLogger: (_) async {},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BrewRunScreen(recipe: recipe, controller: brewController),
        ),
      );
      await tester.pump();
      expect(find.byTooltip('Enable voice coaching'), findsOneWidget);
      await tester.tap(find.byTooltip('Enable voice coaching'));
      await tester.pump();
      expect(brewController.isVoiceEnabled.value, isTrue);
      brewController.onClose();

      final base = DateTime(2026, 12, 26, 9, 0);
      final intervalTimer = IntervalTimer(
        name: 'Hydrate',
        startTime: base.add(const Duration(minutes: 5)),
        endTime: base.add(const Duration(minutes: 30)),
        intervalValue: 5,
        intervalType: IntervalType.minute,
      );
      final intervalController = IntervalRunController(
        timer: intervalTimer,
        cuePlayer: _FakeCuePlayer(),
        scheduler: _FakeAlarmScheduler(),
        voiceCoach: voice,
        clock: () => base,
        historyLogger: (_) async {},
      );
      intervalController.onInit();

      await tester.pumpWidget(
        MaterialApp(
          home: IntervalTimerScreen(
            timer: intervalTimer,
            controller: intervalController,
          ),
        ),
      );
      await tester.pump();
      expect(find.byTooltip('Enable voice coaching'), findsOneWidget);
      await tester.tap(find.byTooltip('Enable voice coaching'));
      await tester.pump();
      expect(intervalController.isVoiceEnabled.value, isTrue);
      intervalController.onClose();
    });
  });
}
