import 'dart:io';

import 'package:activity_timer/controllers/brew_controller.dart';
import 'package:activity_timer/controllers/brew_run_controller.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_log_entry.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/screens/brew_list_screen.dart';
import 'package:activity_timer/screens/brew_run_screen.dart';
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    tempDir = await Directory.systemTemp.createTemp('brew_log_test');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(8)) {
      Hive.registerAdapter(BrewRecipeAdapter());
    }
    if (!Hive.isAdapterRegistered(9)) {
      Hive.registerAdapter(BrewStepAdapter());
    }
    if (!Hive.isAdapterRegistered(10)) {
      Hive.registerAdapter(BrewStepKindAdapter());
    }
    if (!Hive.isAdapterRegistered(11)) {
      Hive.registerAdapter(BrewMethodAdapter());
    }
    if (!Hive.isAdapterRegistered(12)) {
      Hive.registerAdapter(BrewLogEntryAdapter());
    }
    if (!Hive.isAdapterRegistered(13)) {
      Hive.registerAdapter(BrewTasteDirectionAdapter());
    }
  });

  tearDown(() async {
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('BrewLogEntry model & Hive persistence', () {
    test('taste directions expose display names and dial-in hints', () {
      for (final dir in BrewTasteDirection.values) {
        expect(dir.displayName, isNotEmpty);
        expect(dir.dialInHint, isNotEmpty);
      }
      expect(
        BrewTasteDirection.underExtracted.dialInHint.toLowerCase(),
        contains('finer'),
      );
      expect(
        BrewTasteDirection.overExtracted.dialInHint.toLowerCase(),
        contains('coarser'),
      );
    });

    test('BrewLogEntry serializes and deserializes through JSON', () {
      final entry = BrewLogEntry(
        recipeId: 'r1',
        recipeName: 'Hoffmann V60',
        method: BrewMethod.v60,
        brewedAt: DateTime(2026, 12, 26, 8, 30),
        doseGrams: 18,
        ratio: 16,
        waterGrams: 288,
        actualSeconds: 175,
        targetSeconds: 180,
        grindSetting: '24 clicks',
        waterTempC: 94.0,
        beanName: 'Ethiopia Guji',
        rating: 5,
        tasteDirection: BrewTasteDirection.balanced,
        notes: 'Sweet peach finish',
      );

      final roundTrip = BrewLogEntry.fromJson(entry.toJson());
      expect(roundTrip.id, entry.id);
      expect(roundTrip.recipeId, 'r1');
      expect(roundTrip.method, BrewMethod.v60);
      expect(roundTrip.doseGrams, 18);
      expect(roundTrip.waterGrams, 288);
      expect(roundTrip.actualSeconds, 175);
      expect(roundTrip.grindSetting, '24 clicks');
      expect(roundTrip.waterTempC, 94.0);
      expect(roundTrip.beanName, 'Ethiopia Guji');
      expect(roundTrip.rating, 5);
      expect(roundTrip.tasteDirection, BrewTasteDirection.balanced);
      expect(roundTrip.notes, 'Sweet peach finish');
    });

    test(
      'DatabaseService orders recipe logs newest-first and cascades on recipe delete',
      () async {
        final db = DatabaseService();
        await db.init();
        final recipe = BrewRecipe(
          name: 'Test V60',
          method: BrewMethod.v60,
          doseGrams: 18,
          ratio: 16,
          steps: [
            BrewStep(
              name: 'Bloom',
              seconds: 40,
              pourToFraction: 1.0,
              pourSeconds: 15,
            ),
          ],
        );
        await db.createBrewRecipe(recipe);

        final older = BrewLogEntry(
          recipeId: recipe.id,
          recipeName: recipe.name,
          method: recipe.method,
          brewedAt: DateTime(2026, 12, 25, 8, 0),
          doseGrams: 18,
          ratio: 16,
          waterGrams: 288,
          actualSeconds: 195,
          targetSeconds: 180,
          grindSetting: '22 clicks',
          rating: 3,
          tasteDirection: BrewTasteDirection.overExtracted,
        );
        final newer = BrewLogEntry(
          recipeId: recipe.id,
          recipeName: recipe.name,
          method: recipe.method,
          brewedAt: DateTime(2026, 12, 26, 8, 0),
          doseGrams: 18,
          ratio: 16,
          waterGrams: 288,
          actualSeconds: 178,
          targetSeconds: 180,
          grindSetting: '25 clicks',
          rating: 5,
          tasteDirection: BrewTasteDirection.balanced,
        );

        await db.saveBrewLog(older);
        await db.saveBrewLog(newer);

        final logs = await db.getBrewLogsForRecipe(recipe.id);
        expect(logs.map((e) => e.id).toList(), [newer.id, older.id]);
        expect((await db.getLatestBrewLogForRecipe(recipe.id))?.id, newer.id);

        await db.deleteBrewLog(older.id);
        expect((await db.getBrewLogsForRecipe(recipe.id)).length, 1);

        await db.deleteBrewRecipe(recipe.id);
        expect(await db.getBrewLogsForRecipe(recipe.id), isEmpty);
      },
    );
  });

  group('Brew dial-in UI', () {
    testWidgets(
      'completion view logs tasting and BrewListScreen shows last-brew badge and journal',
      (tester) async {
        final db = DatabaseService();
        late BrewRecipe recipe;
        await tester.runAsync(() async {
          await db.init();
          recipe = BrewRecipe(
            name: 'Morning V60',
            method: BrewMethod.v60,
            doseGrams: 18,
            ratio: 16,
            steps: [
              BrewStep(
                name: 'Pour',
                seconds: 10,
                pourToFraction: 1.0,
                pourSeconds: 5,
              ),
            ],
          );
          await db.createBrewRecipe(recipe);
        });

        setUpLocator();
        await tester.runAsync(() async {
          await locator<BrewController>().loadRecipes();
        });

        var now = DateTime(2026, 12, 26, 9, 0);
        final runController = BrewRunController(
          recipe: recipe,
          cuePlayer: _NoopCue(),
          scheduler: _NoopScheduler(),
          voiceCoach: _NoopVoice(),
          clock: () => now,
          historyLogger: (_) async {},
        );
        runController.start();
        now = now.add(const Duration(seconds: 12));
        await tester.pump(const Duration(seconds: 12));
        expect(runController.isFinished.value, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            home: BrewRunScreen(recipe: recipe, controller: runController),
          ),
        );
        await tester.pump();

        expect(find.text('Log Tasting & Dial-In'), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(find.text('Log Tasting & Dial-In'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.text('Log Tasting'), findsOneWidget);
        await tester.tap(find.text('Sour / Thin'));
        await tester.pump();
        expect(find.textContaining('finer'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('dial-in-grind-field')),
          '24 clicks',
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('dial-in-save-button')));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.text('Tasting Logged'), findsOneWidget);
        runController.onClose();

        await tester.pumpWidget(const MaterialApp(home: BrewListScreen()));
        await tester.pump();
        expect(find.textContaining('Sour / Thin'), findsOneWidget);
        expect(find.byTooltip('Brew journal'), findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Brew journal'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
        expect(find.text('Dial-In Journal'), findsOneWidget);
        expect(find.textContaining('24 clicks'), findsOneWidget);
      },
    );
  });
}
