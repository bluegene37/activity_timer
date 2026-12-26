import 'dart:io';

import 'package:activity_timer/components/brew_dial_in_sheet.dart';
import 'package:activity_timer/controllers/activity_run_controller.dart';
import 'package:activity_timer/controllers/app_controller.dart';
import 'package:activity_timer/controllers/brew_controller.dart';
import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_log_entry.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/screens/brew_list_screen.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
import 'package:activity_timer/screens/settings_screen.dart';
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
    tempDir = await Directory.systemTemp.createTemp('m1_responsive_test');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
  });

  tearDown(() async {
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets(
    'all Milestone 1 surfaces render with 0 overflow at 320x568 @ 2.0x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Widget wrap(Widget child) => MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2.0),
          ),
          child: child,
        ),
      );

      final db = DatabaseService();
      late BrewRecipe recipe;
      late TimerSequence seq;
      await tester.runAsync(() async {
        await db.init();
        recipe = BrewRecipe(
          name: 'Ethiopian V60',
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
              name: 'Main Pour',
              seconds: 60,
              pourToFraction: 1.0,
              pourSeconds: 30,
            ),
          ],
        );
        await db.createBrewRecipe(recipe);
        await db.saveBrewLog(
          BrewLogEntry(
            recipeId: recipe.id,
            recipeName: recipe.name,
            method: recipe.method,
            doseGrams: 18,
            ratio: 16,
            waterGrams: 288,
            actualSeconds: 102,
            targetSeconds: 105,
            grindSetting: '24 clicks',
            waterTempC: 93,
            beanName: 'Guji Natural',
            rating: 5,
            tasteDirection: BrewTasteDirection.balanced,
          ),
        );
        seq = TimerSequence(
          name: 'Tabata Circuit',
          preparationSeconds: 5,
          targetRounds: 8,
          timers: [
            ActivityTimer(
              name: 'Sprint',
              durationInSeconds: 20,
              phase: IntervalPhase.work,
            ),
            ActivityTimer(
              name: 'Rest',
              durationInSeconds: 10,
              phase: IntervalPhase.rest,
            ),
          ],
        );
        await db.createActivitySequence(seq);
      });

      setUpLocator();
      locator<AppController>().voiceCoachingEnabled.value = true;
      await tester.runAsync(() async {
        await locator<BrewController>().loadRecipes();
      });

      // 1. Settings with Voice Coaching expanded + Visual Pulse
      await tester.pumpWidget(wrap(const SettingsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. BrewRunScreen pre-start scaler + override chips + live pacer
      final brewRun = BrewRunController(
        recipe: recipe,
        cuePlayer: _NoopCue(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        historyLogger: (_) async {},
      );
      brewRun.setSessionDose(20);
      await tester.pumpWidget(
        wrap(BrewRunScreen(recipe: recipe, controller: brewRun)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      brewRun.start();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
      brewRun.onClose();

      // 3. BrewListScreen + Journal sheet + Dial-in sheet
      await tester.pumpWidget(wrap(const BrewListScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => showBrewDialInEntrySheet(
                          context: context,
                          recipe: recipe,
                          actualSeconds: 102,
                        ),
                    child: const Text('Open Dial-In'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Dial-In'));
      await tester.pumpAndSettle();
      expect(find.text('Log Tasting'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // 4. TimerListScreen + Routine Rounds sheet
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: TimerListScreen(sequence: seq),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('timer-list-rounds-chip')));
      await tester.pumpAndSettle();
      expect(find.text('Routine Rounds'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // 5. TimerScreen with finite rounds badge
      final actRun = ActivityRunController(
        sequence: seq,
        cuePlayer: _NoopCue(),
        scheduler: _NoopScheduler(),
        voiceCoach: _NoopVoice(),
        historyLogger: (_) async {},
        sequenceSaver: (_) async {},
        sessionSaver: (_) async {},
        sessionClearer: () async {},
      );
      actRun.onInit();
      actRun.skipToNext();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: TimerScreen(sequence: seq, controller: actRun),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Round 1 of 8'), findsOneWidget);
      expect(tester.takeException(), isNull);
      actRun.onClose();
    },
  );
}
