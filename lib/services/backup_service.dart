// Gene - Dec, 26, 2026: full offline backup and restore service across all six Hive datasets
import 'dart:async';

import '../controllers/activity_list_controller.dart';
import '../controllers/app_controller.dart';
import '../controllers/brew_controller.dart';
import '../controllers/interval_timer_controller.dart';
import '../models/settings.dart';
import 'activity_session_service.dart';
import 'brew_session_service.dart';
import 'database_service.dart';
import 'interval_session_service.dart';
import 'live_surface_service.dart';
import 'locator.dart';
import 'portable_codec.dart';

enum RestoreMode { merge, replace }

class RestoreSummary {
  const RestoreSummary({
    required this.sequencesRestored,
    required this.brewRecipesRestored,
    required this.brewLogsRestored,
    required this.intervalTimersRestored,
    required this.historyRestored,
    required this.settingsRestored,
  });

  final int sequencesRestored;
  final int brewRecipesRestored;
  final int brewLogsRestored;
  final int intervalTimersRestored;
  final int historyRestored;
  final bool settingsRestored;

  int get totalItemsRestored =>
      sequencesRestored +
      brewRecipesRestored +
      brewLogsRestored +
      intervalTimersRestored +
      historyRestored;
}

class BackupService {
  BackupService({DatabaseService? databaseService})
    : _db = databaseService ?? DatabaseService();

  final DatabaseService _db;

  Future<BackupBundle> buildBackupBundle() async {
    final sequences = await _db.getAllActivitySequences();
    final brewRecipes = await _db.getAllBrewRecipes();
    final brewLogs = await _db.getAllBrewLogs();
    final intervalTimers = await _db.getAllIntervalTimers();
    final sessionHistory = await _db.getSessionHistory();
    final settings = AppSettings().exportJson();

    return BackupBundle(
      exportedAt: DateTime.now().toUtc(),
      sequences: sequences,
      brewRecipes: brewRecipes,
      brewLogs: brewLogs,
      intervalTimers: intervalTimers,
      sessionHistory: sessionHistory,
      settings: settings,
    );
  }

  Future<String> exportBackupJson() async {
    final bundle = await buildBackupBundle();
    return PortableCodec.encodeFullBackup(bundle);
  }

  static String defaultBackupFileName({DateTime? now}) {
    final date = now ?? DateTime.now();
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return 'activity_timer_backup_$y-$m-$d.json';
  }

  BackupBundle parseBackup(String rawJson) =>
      PortableCodec.decodeFullBackup(rawJson);

  Future<RestoreSummary> restoreBackup(
    BackupBundle bundle, {
    required RestoreMode mode,
    bool restoreSettings = true,
    bool syncAlarms = true,
  }) async {
    var sequencesRestored = 0;
    var brewRecipesRestored = 0;
    var brewLogsRestored = 0;
    var intervalTimersRestored = 0;
    var historyRestored = 0;
    var settingsRestored = false;

    if (mode == RestoreMode.replace) {
      ActivitySessionService().clear();
      BrewSessionService().clear();
      final existingIntervals = await _db.getAllIntervalTimers();
      for (final timer in existingIntervals) {
        try {
          await IntervalSessionService().disarmTimer(timer.id);
        } catch (_) {}
      }
      IntervalSessionService().clear();
      await _db.clearAllUserData();

      for (final seq in bundle.sequences) {
        await _db.createActivitySequence(seq);
        sequencesRestored++;
      }
      for (final recipe in bundle.brewRecipes) {
        await _db.createBrewRecipe(recipe);
        brewRecipesRestored++;
      }
      for (final log in bundle.brewLogs) {
        await _db.saveBrewLog(log);
        brewLogsRestored++;
      }
      for (final timer in bundle.intervalTimers) {
        await _db.createIntervalTimer(timer);
        intervalTimersRestored++;
      }
      for (final entry in bundle.sessionHistory) {
        await _db.logSessionHistory(entry);
        historyRestored++;
      }
    } else {
      final existingSeqIds =
          (await _db.getAllActivitySequences()).map((e) => e.id).toSet();
      for (final seq in bundle.sequences) {
        if (existingSeqIds.add(seq.id)) {
          await _db.createActivitySequence(seq);
          sequencesRestored++;
        }
      }

      final existingBrewIds =
          (await _db.getAllBrewRecipes()).map((e) => e.id).toSet();
      for (final recipe in bundle.brewRecipes) {
        if (existingBrewIds.add(recipe.id)) {
          await _db.createBrewRecipe(recipe);
          brewRecipesRestored++;
        }
      }

      final existingLogIds =
          (await _db.getAllBrewLogs()).map((e) => e.id).toSet();
      for (final log in bundle.brewLogs) {
        if (existingLogIds.add(log.id)) {
          await _db.saveBrewLog(log);
          brewLogsRestored++;
        }
      }

      final existingIntervalIds =
          (await _db.getAllIntervalTimers()).map((e) => e.id).toSet();
      for (final timer in bundle.intervalTimers) {
        if (existingIntervalIds.add(timer.id)) {
          await _db.createIntervalTimer(timer);
          intervalTimersRestored++;
        }
      }

      final existingHistoryIds =
          (await _db.getSessionHistory()).map((e) => e.id).toSet();
      for (final entry in bundle.sessionHistory) {
        if (existingHistoryIds.add(entry.id)) {
          await _db.logSessionHistory(entry);
          historyRestored++;
        }
      }
    }

    if (restoreSettings && bundle.settings != null) {
      await AppSettings().applyBackupJson(bundle.settings!);
      settingsRestored = true;
    }

    await _refreshLiveState(syncAlarms: syncAlarms);

    return RestoreSummary(
      sequencesRestored: sequencesRestored,
      brewRecipesRestored: brewRecipesRestored,
      brewLogsRestored: brewLogsRestored,
      intervalTimersRestored: intervalTimersRestored,
      historyRestored: historyRestored,
      settingsRestored: settingsRestored,
    );
  }

  Future<void> _refreshLiveState({required bool syncAlarms}) async {
    if (locator.isRegistered<AppController>()) {
      locator<AppController>().syncFromSettings();
    }
    if (locator.isRegistered<ActivityListController>()) {
      await locator<ActivityListController>().loadSequences();
      await locator<ActivityListController>().loadSessionHistory();
    }
    if (locator.isRegistered<BrewController>()) {
      await locator<BrewController>().loadRecipes();
    }
    if (locator.isRegistered<IntervalTimerController>()) {
      await locator<IntervalTimerController>().loadIntervalTimers();
    }
    if (syncAlarms) {
      try {
        await IntervalSessionService().syncAllArmedTimers();
      } catch (_) {}
    }
    final allSeqs = await _db.getAllActivitySequences();
    final allBrews = await _db.getAllBrewRecipes();
    unawaited(
      LiveSurfaceCoordinator().syncQuickActions(
        routines: allSeqs,
        brews: allBrews,
      ),
    );
  }
}
