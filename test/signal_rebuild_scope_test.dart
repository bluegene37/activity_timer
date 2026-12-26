// Gene - Dec, 26, 2026: verify high-frequency clock ticks do not rebuild outer Scaffold, AppBar, or controls on run screens
import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/controllers/interval_run_controller.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
import 'package:activity_timer/screens/interval_timer_screen.dart';
import 'package:activity_timer/screens/timer_screen.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/voice_coach.dart';
import 'package:activity_timer/theme/brew_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoopCue implements CuePlayer {
  @override
  Future<void> playAlarm(AlarmSound sound) async {}
  @override
  Future<void> playCompletion() async {}
  @override
  Future<void> playStart() async {}
  @override
  Future<void> dispose() async {}
}

class _NoopScheduler implements AlarmScheduler {
  @override
  Future<bool> ensurePermission() async => true;
  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {}
  @override
  Future<void> cancelAll() async {}
}

class _NoopVoice implements VoiceCoach {
  @override
  Future<void> speak(String text) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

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

  testWidgets(
    'TimerScreen intermediate 100ms ticks do not rebuild AppBar or transport controls',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 12, 26, 10, 0, 0);
      final seq = TimerSequence(
        name: 'HIIT',
        preparationSeconds: 0,
        timers: [
          ActivityTimer(
            name: 'Sprint',
            durationInSeconds: 30,
            phase: IntervalPhase.work,
          ),
        ],
      );
      final controller = ActivityRunController(
        sequence: seq,
        cuePlayer: _NoopCue(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        clock: () => now,
        historyLogger: (_) async {},
      )..onInit();

      await tester.pumpWidget(
        MaterialApp(home: TimerScreen(sequence: seq, controller: controller)),
      );
      await tester.pump();
      expect(find.text('0:30'), findsOneWidget);

      final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
      final fabBefore = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton),
      );

      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Live clock updated smoothly without rebuilding AppBar or Play/Pause FAB
      expect(find.text('0:29'), findsOneWidget);
      expect(
        identical(appBarBefore, tester.widget<AppBar>(find.byType(AppBar))),
        isTrue,
      );
      expect(
        identical(
          fabBefore,
          tester.widget<FloatingActionButton>(
            find.byType(FloatingActionButton),
          ),
        ),
        isTrue,
      );

      controller.onClose();
    },
  );

  testWidgets(
    'BrewRunScreen intermediate 100ms ticks do not rebuild Start/Pause button',
    (tester) async {
      var now = DateTime(2026, 12, 26, 10, 0, 0);
      final recipe = BrewRecipe(
        name: 'V60',
        method: BrewMethod.v60,
        doseGrams: 18,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 45,
            pourToFraction: 0.2,
            pourSeconds: 15,
          ),
          BrewStep(
            name: 'Main',
            seconds: 90,
            pourToFraction: 1.0,
            pourSeconds: 30,
          ),
        ],
      );
      final controller = BrewRunController(
        recipe: recipe,
        cuePlayer: _NoopCue(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        clock: () => now,
        historyLogger: (_) async {},
      );
      controller.start();

      await tester.pumpWidget(
        MaterialApp(
          theme: BrewTheme.themeFor(Brightness.light),
          home: BrewRunScreen(recipe: recipe, controller: controller),
        ),
      );
      await tester.pump();
      expect(find.text('0:45'), findsOneWidget);

      final pauseBtnBefore = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );

      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('0:43'), findsOneWidget);
      expect(
        identical(
          pauseBtnBefore,
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)),
        ),
        isTrue,
      );

      controller.onClose();
    },
  );

  testWidgets(
    'IntervalTimerScreen 1s ticks do not rebuild AppBar or transport FAB',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 12, 26, 10, 5, 0);
      final timer = IntervalTimer(
        name: 'Hourly Check',
        startTime: DateTime(2026, 12, 26, 9, 0),
        endTime: DateTime(2026, 12, 26, 17, 0),
        intervalValue: 30,
        intervalType: IntervalType.minute,
      );
      final controller = IntervalRunController(
        timer: timer,
        cuePlayer: _NoopCue(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        clock: () => now,
        historyLogger: (_) async {},
      )..onInit();

      await tester.pumpWidget(
        MaterialApp(
          home: IntervalTimerScreen(timer: timer, controller: controller),
        ),
      );
      await tester.pump();
      expect(find.text('25:00'), findsOneWidget);

      final appBarBefore = tester.widget<AppBar>(find.byType(AppBar));
      final fabBefore = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton),
      );

      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }

      expect(find.text('24:57'), findsOneWidget);
      expect(
        identical(appBarBefore, tester.widget<AppBar>(find.byType(AppBar))),
        isTrue,
      );
      expect(
        identical(
          fabBefore,
          tester.widget<FloatingActionButton>(
            find.byType(FloatingActionButton),
          ),
        ),
        isTrue,
      );

      controller.onClose();
    },
  );
}
