// Gene - Dec, 26, 2026: responsive 320x568 @ 2.0x UI tests for ShareItemSheet, ImportItemSheet, StatsBottomSheet, Settings Backup, and all 3 list screens
import 'dart:io';

import 'package:activity_timer/components/share_import_sheets.dart';
import 'package:activity_timer/components/stats_bottom_sheet.dart';
import 'package:activity_timer/controllers/activity_list_controller.dart';
import 'package:activity_timer/controllers/brew_controller.dart';
import 'package:activity_timer/controllers/interval_timer_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/brew_log_entry.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/screens/activity_list_screen.dart';
import 'package:activity_timer/screens/brew_list_screen.dart';
import 'package:activity_timer/screens/interval_timer_list_screen.dart';
import 'package:activity_timer/screens/settings_screen.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/portable_codec.dart';
import 'package:activity_timer/theme/brew_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Widget _compactApp(Widget home) => MediaQuery(
  data: const MediaQueryData(
    size: Size(320, 568),
    textScaler: TextScaler.linear(2.0),
  ),
  child: MaterialApp(
    key: UniqueKey(),
    theme: BrewTheme.themeFor(Brightness.light),
    home: home,
  ),
);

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
    tempDir = await Directory.systemTemp.createTemp('m3_responsive_test_');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    await AppSettings().loadSettings();
    await DatabaseService().init();
  });

  setUp(() async {
    await DatabaseService().clearAllUserData();
    await resetLocator();
    setUpLocator();
  });

  tearDownAll(() async {
    await resetLocator();
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'ShareItemSheet, ImportItemSheet, and StatsBottomSheet render with 0 overflows at 320x568 @ 2.0x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final brew = BrewRecipe(
        name: 'Kasuya 4:6 Ethiopia Natural',
        method: BrewMethod.v60,
        doseGrams: 18,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 45,
            pourToFraction: 0.2,
            pourSeconds: 10,
          ),
          BrewStep(
            name: 'Main',
            seconds: 90,
            pourToFraction: 1.0,
            pourSeconds: 30,
          ),
        ],
      );

      await tester.runAsync(() async {
        final db = DatabaseService();
        await db.logSessionHistory(
          SessionHistory(
            title: 'HIIT',
            totalDurationInSeconds: 600,
            sessionType: 'activity',
            category: 'fitness',
          ),
        );
        await db.logSessionHistory(
          SessionHistory(
            title: brew.name,
            totalDurationInSeconds: 180,
            sessionType: 'brew',
          ),
        );
        await db.saveBrewLog(
          BrewLogEntry(
            recipeId: brew.id,
            recipeName: brew.name,
            method: brew.method,
            doseGrams: 18,
            ratio: 16,
            waterGrams: 288,
            actualSeconds: 180,
            targetSeconds: 180,
            rating: 5,
            tasteDirection: BrewTasteDirection.balanced,
          ),
        );
      });

      // 1. ShareItemSheet with QR code
      await tester.pumpWidget(
        _compactApp(
          Scaffold(body: ShareItemSheet(item: PortableItem.brew(brew))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('share-item-qr')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. ImportItemSheet
      await tester.pumpWidget(
        _compactApp(const Scaffold(body: ImportItemSheet())),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('import-pick-file-btn')), findsOneWidget);
      expect(find.byKey(const Key('import-paste-field')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. StatsBottomSheet
      await tester.pumpWidget(
        _compactApp(const Scaffold(body: StatsBottomSheet())),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Stats & History'), findsOneWidget);
      final brewFilter = find.byKey(const Key('stats-filter-brew'));
      await tester.scrollUntilVisible(brewFilter, 200);
      expect(brewFilter, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'All 3 list screens and Settings Backup section render with 0 overflows at 320x568 @ 2.0x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final db = DatabaseService();
        await db.createActivitySequence(
          TimerSequence(
            id: 'seq-ui',
            name: 'Morning HIIT Circuit',
            category: 'fitness',
            isFavorite: true,
            timers: [
              ActivityTimer(
                name: 'Sprint',
                durationInSeconds: 30,
                phase: IntervalPhase.work,
              ),
            ],
          ),
        );
        await db.createBrewRecipe(
          BrewRecipe(
            id: 'brew-ui',
            name: 'Daily V60 Pour-Over',
            method: BrewMethod.v60,
            doseGrams: 18,
            ratio: 16,
            isFavorite: true,
            steps: [
              BrewStep(
                name: 'Bloom',
                seconds: 45,
                pourToFraction: 0.2,
                pourSeconds: 10,
              ),
              BrewStep(
                name: 'Main',
                seconds: 90,
                pourToFraction: 1.0,
                pourSeconds: 30,
              ),
            ],
          ),
        );
        await db.createIntervalTimer(
          IntervalTimer(
            id: 'int-ui',
            name: 'Hourly Posture & Water',
            startTime: DateTime(2026, 12, 26, 9),
            endTime: DateTime(2026, 12, 26, 17),
            intervalValue: 60,
            intervalType: IntervalType.minute,
            isFavorite: true,
          ),
        );
        await locator<ActivityListController>().loadSequences();
        await locator<BrewController>().loadRecipes();
        await locator<IntervalTimerController>().loadIntervalTimers();
      });

      await tester.pumpWidget(_compactApp(const ActivityListScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('activities-import-btn')), findsOneWidget);
      expect(find.byKey(const Key('activity-favorite-seq-ui')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_compactApp(const BrewListScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('brew-import-btn')), findsOneWidget);
      expect(find.byKey(const Key('brew-search-field')), findsOneWidget);
      final brewFav = find.byKey(const Key('brew-favorite-brew-ui'));
      await tester.scrollUntilVisible(
        brewFav,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(brewFav, findsOneWidget);
      final brewShare = find.byKey(const Key('brew-share-brew-ui'));
      await tester.scrollUntilVisible(
        brewShare,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(brewShare, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_compactApp(const IntervalTimerListScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('intervals-import-btn')), findsOneWidget);
      expect(find.byKey(const Key('intervals-search-field')), findsOneWidget);
      final intFav = find.byKey(const Key('interval-favorite-int-ui'));
      await tester.scrollUntilVisible(
        intFav,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(intFav, findsOneWidget);
      final intShare = find.byKey(const Key('interval-share-int-ui'));
      await tester.scrollUntilVisible(
        intShare,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(intShare, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_compactApp(const SettingsScreen()));
      await tester.pumpAndSettle();
      final backupTile = find.byKey(const Key('settings-export-backup'));
      await tester.scrollUntilVisible(backupTile, 200);
      expect(backupTile, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
