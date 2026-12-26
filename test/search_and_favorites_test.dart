// Gene - Dec, 26, 2026: TDD tests for cross-tab favorites sorting, search/filter logic, and Quick Actions priority
import 'dart:io';

import 'package:activity_timer/controllers/activity_list_controller.dart';
import 'package:activity_timer/controllers/brew_controller.dart';
import 'package:activity_timer/controllers/interval_timer_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/live_surface_snapshot.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/live_surface_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _RecordingGateway implements LiveSurfaceGateway {
  final List<QuickActionCatalog> catalogs = [];

  @override
  Future<void> upsertLiveTimer(LiveSurfaceSnapshot snapshot) async {}

  @override
  Future<void> endLiveTimer() async {}

  @override
  Future<void> syncQuickActions(QuickActionCatalog catalog) async {
    catalogs.add(catalog);
  }

  @override
  Future<Map<String, dynamic>?> consumePendingLaunchAction() async => null;

  @override
  void setActionHandler(void Function(Map<String, dynamic> action)? handler) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('search_favorites_test_');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
    await DatabaseService().init();
  });

  setUp(() async {
    await DatabaseService().clearAllUserData();
  });

  tearDown(() async {
    LiveSurfaceCoordinator().dispose();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'ActivityListController pins favorites first and filters by favorites',
    () async {
      final db = DatabaseService();
      final a = TimerSequence(
        id: 'r-a',
        name: 'Alpha Stretch',
        category: 'fitness',
        timers: [
          ActivityTimer(
            name: 'S1',
            durationInSeconds: 30,
            phase: IntervalPhase.work,
          ),
        ],
      );
      final b = TimerSequence(
        id: 'r-b',
        name: 'Beta Sprint',
        category: 'fitness',
        timers: [
          ActivityTimer(
            name: 'S1',
            durationInSeconds: 30,
            phase: IntervalPhase.work,
          ),
        ],
      );
      await db.createActivitySequence(a);
      await db.createActivitySequence(b);

      final controller = ActivityListController();
      await controller.loadSequences();
      await controller.toggleFavorite(b);

      expect(controller.filteredSequences.first.id, 'r-b');
      expect(controller.filteredSequences.first.isFavorite, isTrue);

      controller.setCategory('favorites');
      expect(controller.filteredSequences.map((s) => s.id), ['r-b']);
    },
  );

  test(
    'BrewController supports search, method filter, favorites filter, and favorite-first sorting',
    () async {
      final db = DatabaseService();
      final v60 = BrewRecipe(
        id: 'b-v60',
        name: 'Morning V60',
        method: BrewMethod.v60,
        doseGrams: 18,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Pour',
            seconds: 120,
            pourToFraction: 1,
            pourSeconds: 40,
          ),
        ],
      );
      final chemex = BrewRecipe(
        id: 'b-chemex',
        name: 'Sunday Chemex',
        method: BrewMethod.chemex,
        doseGrams: 30,
        ratio: 16,
        steps: [
          BrewStep(
            name: 'Pour',
            seconds: 180,
            pourToFraction: 1,
            pourSeconds: 60,
          ),
        ],
      );
      await db.createBrewRecipe(v60);
      await db.createBrewRecipe(chemex);

      final controller = BrewController();
      await controller.loadRecipes();
      await controller.toggleFavorite(v60);

      expect(controller.filteredRecipes.first.id, 'b-v60');

      controller.setSearchQuery('chemex');
      expect(controller.filteredRecipes.map((r) => r.id), ['b-chemex']);

      controller.setSearchQuery('');
      controller.setFavoritesOnly(true);
      expect(controller.filteredRecipes.map((r) => r.id), ['b-v60']);

      controller.setFavoritesOnly(false);
      controller.setMethodFilter(BrewMethod.chemex);
      expect(controller.filteredRecipes.map((r) => r.id), ['b-chemex']);
    },
  );

  test(
    'IntervalTimerController supports search, filter chips, and favorite-first sorting',
    () async {
      final db = DatabaseService();
      final t1 = IntervalTimer(
        id: 'i-1',
        name: 'Stand Up',
        startTime: DateTime(2026, 12, 26, 9),
        endTime: DateTime(2026, 12, 26, 17),
        intervalValue: 45,
        intervalType: IntervalType.minute,
        isPointInTime: false,
      );
      final t2 = IntervalTimer(
        id: 'i-2',
        name: 'Daily Standup',
        startTime: DateTime(2026, 12, 26, 10),
        endTime: DateTime(2026, 12, 26, 10),
        intervalValue: 1,
        intervalType: IntervalType.hour,
        isPointInTime: true,
      );
      await db.createIntervalTimer(t1);
      await db.createIntervalTimer(t2);

      final controller = IntervalTimerController();
      await controller.loadIntervalTimers();
      await controller.toggleFavorite(t1);

      expect(controller.filteredTimers.first.id, 'i-1');

      controller.setFilter('fixed');
      expect(controller.filteredTimers.map((t) => t.id), ['i-2']);

      controller.setFilter('favorites');
      expect(controller.filteredTimers.map((t) => t.id), ['i-1']);

      controller.setFilter('all');
      controller.setSearchQuery('standup');
      expect(controller.filteredTimers.map((t) => t.id), ['i-2']);
    },
  );

  test(
    'LiveSurfaceCoordinator.syncQuickActions prefers favorited routine and brew first',
    () async {
      final gateway = _RecordingGateway();
      LiveSurfaceCoordinator().start(gateway: gateway);

      final routines = [
        TimerSequence(
          id: 'r1',
          name: 'First Unstarred',
          isFavorite: false,
          timers: [ActivityTimer(name: 'W', durationInSeconds: 30)],
        ),
        TimerSequence(
          id: 'r2',
          name: 'Starred Routine',
          isFavorite: true,
          timers: [ActivityTimer(name: 'W', durationInSeconds: 30)],
        ),
      ];
      final brews = [
        BrewRecipe(
          id: 'b1',
          name: 'First Brew',
          method: BrewMethod.v60,
          doseGrams: 18,
          ratio: 16,
          isFavorite: false,
          steps: [
            BrewStep(
              name: 'Pour',
              seconds: 60,
              pourToFraction: 1,
              pourSeconds: 20,
            ),
          ],
        ),
        BrewRecipe(
          id: 'b2',
          name: 'Starred Brew',
          method: BrewMethod.chemex,
          doseGrams: 24,
          ratio: 16,
          isFavorite: true,
          steps: [
            BrewStep(
              name: 'Pour',
              seconds: 60,
              pourToFraction: 1,
              pourSeconds: 20,
            ),
          ],
        ),
      ];

      await LiveSurfaceCoordinator().syncQuickActions(
        routines: routines,
        brews: brews,
      );

      expect(gateway.catalogs, isNotEmpty);
      expect(gateway.catalogs.last.topRoutineId, 'r2');
      expect(gateway.catalogs.last.topRoutineName, 'Starred Routine');
      expect(gateway.catalogs.last.topBrewId, 'b2');
      expect(gateway.catalogs.last.topBrewName, 'Starred Brew');
    },
  );
}
