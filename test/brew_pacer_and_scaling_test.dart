import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/voice_coach.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoopCuePlayer implements CuePlayer, PromptCuePlayer {
  int completions = 0;

  @override
  Future<void> playAlarm(AlarmSound sound) async {}

  @override
  Future<void> playCompletion() async => completions++;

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

class _NoopScheduler implements AlarmScheduler {
  int cancelCalls = 0;
  List<ScheduledAlarm> lastScheduled = const [];

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {
    lastScheduled = alarms;
  }

  @override
  Future<void> cancelAll() async {
    cancelCalls++;
  }
}

class _NoopVoice implements VoiceCoach {
  @override
  Future<void> speak(String text) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

BrewRecipe _sampleRecipe() => BrewRecipe(
  name: 'V60 Daily',
  method: BrewMethod.v60,
  doseGrams: 20,
  ratio: 15, // 300g total
  steps: [
    BrewStep(
      name: 'Bloom',
      seconds: 30,
      pourToFraction: 0.2, // 60g
      pourSeconds: 10,
    ),
    BrewStep(
      name: 'Main Pour',
      seconds: 40,
      pourToFraction: 1.0, // 300g (+240g over 20s)
      pourSeconds: 20,
    ),
    BrewStep(name: 'Drawdown', seconds: 50, kind: BrewStepKind.drawdown),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
  });

  group('BrewRunController pour pacer & pre-brew scaling', () {
    testWidgets(
      'interpolates pacedTargetGrams and pourWindowProgress cleanly',
      (tester) async {
        var now = DateTime(2026, 12, 26, 9, 0);
        final controller = BrewRunController(
          recipe: _sampleRecipe(),
          cuePlayer: _NoopCuePlayer(),
          scheduler: _NoopScheduler(),
          voiceCoach: _NoopVoice(),
          clock: () => now,
          historyLogger: (_) async {},
        );

        expect(controller.previousTargetGrams, 0);
        expect(controller.pourWindowProgress, 0.0);
        expect(controller.pacedTargetGrams, 0);

        controller.start();
        // Halfway through 10s bloom pour -> 30g of 60g.
        now = now.add(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 5));
        expect(controller.pourWindowProgress, closeTo(0.5, 0.05));
        expect(controller.pacedTargetGrams, 30);

        // Past bloom pour window (15s) -> clamped at 1.0 and 60g.
        now = now.add(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 10));
        expect(controller.pourWindowProgress, 1.0);
        expect(controller.pacedTargetGrams, 60);

        // Move into Main Pour (at 30s) and halfway through its 20s pour (40s).
        now = now.add(const Duration(seconds: 25));
        await tester.pump(const Duration(seconds: 25));
        expect(controller.stepIndex.value, 1);
        expect(controller.previousTargetGrams, 60);
        expect(controller.pourWindowProgress, closeTo(0.5, 0.05));
        expect(controller.pacedTargetGrams, 180);

        // Move into Drawdown (at 70s) -> no pour pacer.
        now = now.add(const Duration(seconds: 35));
        await tester.pump(const Duration(seconds: 35));
        expect(controller.stepIndex.value, 2);
        expect(controller.pourWindowProgress, isNull);
        expect(controller.pacedTargetGrams, isNull);

        controller.onClose();
      },
    );

    test('pre-brew scaling rescales targets and locks once started', () async {
      final scheduler = _NoopScheduler();
      BrewRecipe? savedRecipe;
      final controller = BrewRunController(
        recipe: _sampleRecipe(),
        cuePlayer: _NoopCuePlayer(),
        scheduler: scheduler,
        voiceCoach: _NoopVoice(),
        historyLogger: (_) async {},
        recipeSaver: (updated) async {
          savedRecipe = updated;
        },
      );

      expect(controller.canScale, isTrue);
      expect(controller.currentTarget, 60);

      controller.setSessionDose(15);
      controller.setSessionRatio(16); // 240g total -> 20% bloom = 48g
      expect(controller.hasScalingOverride, isTrue);
      expect(controller.effectiveRecipe.totalWaterGrams, 240);
      expect(controller.currentTarget, 48);
      expect(controller.nextStepLabel, 'pour to 240g');

      // Locks once started.
      controller.start();
      expect(controller.canScale, isFalse);
      controller.setSessionDose(25);
      expect(controller.activeDoseGrams.value, 15);

      // Reset unlocks scaling while keeping current override intact.
      controller.reset();
      expect(controller.canScale, isTrue);
      expect(controller.activeDoseGrams.value, 15);

      // Save scaling permanently to recipe.
      await controller.saveScalingToRecipe();
      expect(savedRecipe?.doseGrams, 15);
      expect(savedRecipe?.ratio, 16);
      expect(controller.hasScalingOverride, isFalse);

      // Override again then reset scaling to defaults.
      controller.setSessionDose(18);
      expect(controller.hasScalingOverride, isTrue);
      controller.resetSessionScaling();
      expect(controller.hasScalingOverride, isFalse);
      expect(controller.activeDoseGrams.value, 15);

      controller.onClose();
    });

    test('restoreFromSnapshot preserves scaled dose and ratio overrides', () {
      final controller = BrewRunController(
        recipe: _sampleRecipe(),
        cuePlayer: _NoopCuePlayer(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        historyLogger: (_) async {},
      );

      controller.restoreFromSnapshot(
        initialStepIndex: 0,
        savedElapsedInStepMs: 5000,
        savedCarriedMs: 5000,
        stepStartedAtMs: null,
        wasRunning: false,
        savedActiveDoseGrams: 15,
        savedActiveRatio: 16,
      );

      expect(controller.activeDoseGrams.value, 15);
      expect(controller.activeRatio.value, 16);
      expect(controller.currentTarget, 48);
      controller.onClose();
    });

    testWidgets('finishEarly captures actual drawdown time and logs history', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 26, 9, 0);
      final logged = <SessionHistory>[];
      final cues = _NoopCuePlayer();
      final scheduler = _NoopScheduler();
      final controller = BrewRunController(
        recipe: _sampleRecipe(),
        cuePlayer: cues,
        scheduler: scheduler,
        voiceCoach: _NoopVoice(),
        clock: () => now,
        historyLogger: (h) async => logged.add(h),
      );

      // Calling finishEarly before final step is a no-op.
      controller.start();
      controller.finishEarly();
      expect(controller.isFinished.value, isFalse);

      // Advance into final step (Drawdown starts at 70s) and 12s into it (82s total).
      now = now.add(const Duration(seconds: 82));
      await tester.pump(const Duration(seconds: 82));
      expect(controller.isOnFinalStep, isTrue);

      controller.finishEarly();
      expect(controller.isFinished.value, isTrue);
      expect(controller.isRunning.value, isFalse);
      expect(controller.actualTotalSeconds.value, 82);
      expect(cues.completions, 1);
      expect(logged, hasLength(1));
      expect(logged.first.totalDurationInSeconds, 82);
      expect(logged.first.sessionType, 'brew');

      controller.onClose();
    });

    testWidgets(
      'BrewRunScreen renders pre-start scaler, live pacer, and Finish Drawdown',
      (tester) async {
        var now = DateTime(2026, 12, 26, 9, 0);
        final recipe = _sampleRecipe();
        final controller = BrewRunController(
          recipe: recipe,
          cuePlayer: _NoopCuePlayer(),
          scheduler: _NoopScheduler(),
          voiceCoach: _NoopVoice(),
          clock: () => now,
          historyLogger: (_) async {},
        );

        await tester.pumpWidget(
          MaterialApp(
            home: BrewRunScreen(recipe: recipe, controller: controller),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('brew-prestart-scaler')), findsOneWidget);
        expect(find.text('pour to 60g'), findsOneWidget);

        await tester.tap(find.byKey(const Key('brew-dose-increment')));
        await tester.pump();
        expect(controller.activeDoseGrams.value, 21);
        expect(find.text('pour to 63g'), findsOneWidget);

        // Start brew -> scaler hides, live pacer shows.
        await tester.tap(find.text('Start'));
        await tester.pump();
        expect(find.byKey(const Key('brew-prestart-scaler')), findsNothing);
        expect(find.byKey(const Key('brew-pour-pacer')), findsOneWidget);

        // Advance into final drawdown step -> Finish Drawdown button appears.
        now = now.add(const Duration(seconds: 80));
        await tester.pump(const Duration(seconds: 80));
        expect(find.text('Finish Drawdown'), findsOneWidget);

        await tester.tap(find.text('Finish Drawdown'));
        await tester.pump();
        expect(find.text('Brew complete'), findsOneWidget);
        expect(find.textContaining('actual'), findsOneWidget);

        controller.onClose();
      },
    );
  });
}
