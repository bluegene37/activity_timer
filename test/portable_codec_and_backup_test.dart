// Gene - Dec, 26, 2026: unit tests for PortableCodec, deep-link encoding, and BackupService merge/replace restore
import 'dart:convert';
import 'dart:io';

import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_log_entry.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/services/backup_service.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/portable_codec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

TimerSequence _sampleRoutine({
  String id = 'seq-1',
  String name = 'HIIT Tabata',
  bool isFavorite = true,
}) => TimerSequence(
  id: id,
  name: name,
  description: '4 rounds',
  category: 'fitness',
  preparationSeconds: 5,
  targetRounds: 4,
  isFavorite: isFavorite,
  timers: [
    ActivityTimer(
      id: '$id-t1',
      name: 'Work',
      durationInSeconds: 20,
      phase: IntervalPhase.work,
    ),
    ActivityTimer(
      id: '$id-t2',
      name: 'Rest',
      durationInSeconds: 10,
      phase: IntervalPhase.rest,
    ),
  ],
);

BrewRecipe _sampleBrew({
  String id = 'brew-1',
  String name = 'V60 Ethiopia',
  bool isFavorite = true,
}) => BrewRecipe(
  id: id,
  name: name,
  method: BrewMethod.v60,
  doseGrams: 18,
  ratio: 16,
  isFavorite: isFavorite,
  notes: '24 clicks',
  steps: [
    BrewStep(name: 'Bloom', seconds: 45, pourToFraction: 0.2, pourSeconds: 10),
    BrewStep(
      name: 'Main Pour',
      seconds: 75,
      pourToFraction: 1.0,
      pourSeconds: 30,
    ),
    BrewStep(name: 'Drawdown', seconds: 50, kind: BrewStepKind.drawdown),
  ],
);

IntervalTimer _sampleInterval({
  String id = 'int-1',
  String name = 'Hydrate',
  bool isFavorite = true,
}) => IntervalTimer(
  id: id,
  name: name,
  startTime: DateTime(2026, 12, 26, 9, 0),
  endTime: DateTime(2026, 12, 26, 17, 0),
  intervalValue: 60,
  intervalType: IntervalType.minute,
  isActive: false,
  isFavorite: isFavorite,
  activeDays: const [1, 2, 3, 4, 5],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PortableCodec', () {
    test('round-trips routine, brew, and interval share envelopes', () {
      final routine = _sampleRoutine();
      final brew = _sampleBrew();
      final interval = _sampleInterval();

      final decodedRoutine = PortableCodec.decodeSharedItem(
        PortableCodec.encodeSharedItem(PortableItem.routine(routine)),
      );
      expect(decodedRoutine.kind, PortableItemKind.routine);
      expect(decodedRoutine.routine!.name, 'HIIT Tabata');
      expect(decodedRoutine.routine!.targetRounds, 4);
      expect(decodedRoutine.routine!.timers, hasLength(2));

      final decodedBrew = PortableCodec.decodeSharedItem(
        PortableCodec.encodeSharedItem(PortableItem.brew(brew)),
      );
      expect(decodedBrew.kind, PortableItemKind.brew);
      expect(decodedBrew.brew!.name, 'V60 Ethiopia');
      expect(decodedBrew.brew!.totalWaterGrams, 288);

      final decodedInterval = PortableCodec.decodeSharedItem(
        PortableCodec.encodeSharedItem(PortableItem.interval(interval)),
      );
      expect(decodedInterval.kind, PortableItemKind.interval);
      expect(decodedInterval.interval!.name, 'Hydrate');
      expect(decodedInterval.interval!.activeDays, [1, 2, 3, 4, 5]);
    });

    test('round-trips gzipped activitytimer://import deep links', () {
      final link = PortableCodec.encodeDeepLink(
        PortableItem.brew(_sampleBrew()),
      );
      expect(link.startsWith('activitytimer://import?d='), isTrue);

      final decodedFromUrl = PortableCodec.decodeSharedItem(link);
      expect(decodedFromUrl.kind, PortableItemKind.brew);
      expect(decodedFromUrl.brew!.name, 'V60 Ethiopia');

      final rawToken = Uri.parse(link).queryParameters['d']!;
      final decodedFromToken = PortableCodec.decodeDeepLinkPayload(rawToken);
      expect(decodedFromToken.kind, PortableItemKind.brew);
      expect(decodedFromToken.brew!.steps, hasLength(3));
    });

    test('accepts legacy v1.0.x raw TimerSequence JSON without envelope', () {
      final legacyJson = jsonEncode(_sampleRoutine().toJson());
      final decoded = PortableCodec.decodeSharedItem(legacyJson);
      expect(decoded.kind, PortableItemKind.routine);
      expect(decoded.routine!.name, 'HIIT Tabata');
    });

    test(
      'rejects invalid durations, empty steps, and future schema versions',
      () {
        expect(
          () => PortableCodec.decodeSharedItem('not json'),
          throwsA(isA<PortableFormatException>()),
        );

        final futureSchema = jsonEncode({
          'schemaVersion': 99,
          'app': 'activity_timer',
          'kind': 'routine',
          'item': _sampleRoutine().toJson(),
        });
        expect(
          () => PortableCodec.decodeSharedItem(futureSchema),
          throwsA(isA<PortableFormatException>()),
        );

        final badRoutine = _sampleRoutine();
        badRoutine.timers.first.durationInSeconds = 0;
        expect(
          () => PortableCodec.decodeSharedItem(
            PortableCodec.encodeSharedItem(PortableItem.routine(badRoutine)),
          ),
          throwsA(isA<PortableFormatException>()),
        );

        final badBrew = _sampleBrew();
        badBrew.doseGrams = -5;
        expect(
          () => PortableCodec.decodeSharedItem(
            PortableCodec.encodeSharedItem(PortableItem.brew(badBrew)),
          ),
          throwsA(isA<PortableFormatException>()),
        );

        // Oversized decompressed gzip bomb is rejected safely
        final hugeBytes = List<int>.filled(300 * 1024, 65);
        final bombToken = base64UrlEncode(gzip.encode(hugeBytes));
        expect(
          () => PortableCodec.decodeDeepLinkPayload(bombToken),
          throwsA(isA<PortableFormatException>()),
        );
      },
    );
  });

  group('BackupService', () {
    late Directory hiveDir;

    setUp(() async {
      hiveDir = await Directory.systemTemp.createTemp('portable_backup_test_');
      Hive.init(hiveDir.path);
      Hive.registerAdapters();
      await AppSettings().loadSettings();
      await DatabaseService().init();
    });

    tearDown(() async {
      await Hive.close();
      if (hiveDir.existsSync()) {
        await hiveDir.delete(recursive: true);
      }
    });

    test(
      'exports all 6 datasets cleanly and restores via merge and replace',
      () async {
        final db = DatabaseService();
        final backupService = BackupService(databaseService: db);

        await db.createActivitySequence(_sampleRoutine(id: 'seq-a', name: 'A'));
        await db.createBrewRecipe(_sampleBrew(id: 'brew-a', name: 'Brew A'));
        await db.saveBrewLog(
          BrewLogEntry(
            id: 'log-a',
            recipeId: 'brew-a',
            recipeName: 'Brew A',
            method: BrewMethod.v60,
            doseGrams: 18,
            ratio: 16,
            waterGrams: 288,
            actualSeconds: 170,
            targetSeconds: 170,
            rating: 5,
            tasteDirection: BrewTasteDirection.balanced,
          ),
        );
        await db.createIntervalTimer(
          _sampleInterval(id: 'int-a', name: 'Int A'),
        );
        await db.logSessionHistory(
          SessionHistory(
            id: 'hist-a',
            title: 'A',
            totalDurationInSeconds: 120,
            sessionType: 'activity',
            category: 'fitness',
          ),
        );
        await AppSettings().setThemeMode(ThemeMode.dark);
        await AppSettings().setDefaultAlarmSound(AlarmSound.chime);
        await AppSettings().setVoiceCoachingEnabled(true);

        final rawBackup = await backupService.exportBackupJson();
        // Zero-secrets sanity check
        expect(rawBackup.toLowerCase(), isNot(contains('password')));
        expect(rawBackup.toLowerCase(), isNot(contains('token')));

        final bundle = backupService.parseBackup(rawBackup);
        expect(bundle.sequences, hasLength(1));
        expect(bundle.brewRecipes, hasLength(1));
        expect(bundle.brewLogs, hasLength(1));
        expect(bundle.intervalTimers, hasLength(1));
        expect(bundle.sessionHistory, hasLength(1));
        expect(bundle.settings, isNotNull);

        // Add extra local item and mutate settings, then test MERGE restore
        await db.createActivitySequence(
          _sampleRoutine(id: 'seq-local', name: 'Local Only'),
        );
        await AppSettings().setThemeMode(ThemeMode.light);

        final mergeSummary = await backupService.restoreBackup(
          bundle,
          mode: RestoreMode.merge,
          restoreSettings: false,
          syncAlarms: false,
        );
        expect(mergeSummary.sequencesRestored, 0); // seq-a already existed
        expect(await db.getAllActivitySequences(), hasLength(2));
        expect(AppSettings().themeMode, ThemeMode.light);

        // Now test REPLACE restore with settings enabled
        final replaceSummary = await backupService.restoreBackup(
          bundle,
          mode: RestoreMode.replace,
          restoreSettings: true,
          syncAlarms: false,
        );
        expect(replaceSummary.sequencesRestored, 1);
        expect(replaceSummary.brewRecipesRestored, 1);
        expect(replaceSummary.brewLogsRestored, 1);
        expect(replaceSummary.intervalTimersRestored, 1);
        expect(replaceSummary.historyRestored, 1);

        final afterReplaceSeqs = await db.getAllActivitySequences();
        expect(afterReplaceSeqs.map((s) => s.id), ['seq-a']);
        expect(afterReplaceSeqs.first.isFavorite, isTrue);
        expect(AppSettings().themeMode, ThemeMode.dark);
        expect(AppSettings().defaultAlarmSound, AlarmSound.chime);
        expect(AppSettings().voiceCoachingEnabled, isTrue);
      },
    );
  });
}
