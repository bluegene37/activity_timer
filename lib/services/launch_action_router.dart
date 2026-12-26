// Gene - Dec, 26, 2026: unified inbound action router for OS lock-screen controls, quick actions, and Siri shortcuts
import 'dart:async';

import '../controllers/activity_list_controller.dart';
import '../controllers/app_controller.dart';
import '../controllers/brew_controller.dart';
import '../controllers/interval_timer_controller.dart';
import '../models/activity_timer.dart';
import '../models/interval_phase.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
import 'activity_session_service.dart';
import 'alarm_scheduler.dart';
import 'brew_session_service.dart';
import 'cue_player.dart';
import 'database_service.dart';
import 'interval_session_service.dart';
import 'live_surface_service.dart';
import 'locator.dart';
import 'portable_codec.dart';
import 'ui_messenger.dart';

/// Handles structured launch and control actions coming from native OS surfaces
/// (Android ongoing notification buttons, iOS Live Activity taps, iOS/Android
/// app-icon Quick Actions, and iOS Siri AppIntents).
class LaunchActionRouter {
  // Gene - Dec, 26, 2026: support optional confirmImport hook for activitytimer://import deep links
  LaunchActionRouter({
    LiveSurfaceGateway? gateway,
    DatabaseService? databaseService,
    CuePlayer Function()? cuePlayerFactory,
    AlarmScheduler Function()? schedulerFactory,
    Future<bool> Function(PortableItem item)? confirmImport,
  }) : _gateway = gateway ?? LiveSurfaceCoordinator().gateway,
       _databaseService = databaseService ?? DatabaseService(),
       _cuePlayerFactory = cuePlayerFactory,
       _schedulerFactory = schedulerFactory,
       _confirmImport = confirmImport;

  final LiveSurfaceGateway _gateway;
  final DatabaseService _databaseService;
  final CuePlayer Function()? _cuePlayerFactory;
  final AlarmScheduler Function()? _schedulerFactory;
  final Future<bool> Function(PortableItem item)? _confirmImport;

  void attach() {
    _gateway.setActionHandler((action) {
      unawaited(handle(action));
    });
  }

  void detach() {
    _gateway.setActionHandler(null);
  }

  Future<void> drainPendingAction() async {
    final action = await _gateway.consumePendingLaunchAction();
    if (action != null) {
      await handle(action);
    }
  }

  Future<void> handle(Map<String, dynamic> payload) async {
    final action = payload['action'] as String?;
    if (action == null || action.isEmpty) {
      return;
    }

    switch (action) {
      case 'open_session':
        await _handleOpenSession(
          payload['sessionType'] as String?,
          payload['sessionId'] as String?,
        );
      case 'toggle_pause':
        _handleTogglePause(payload['sessionType'] as String?);
      case 'extend_1m':
        _handleExtendOneMinute(payload['sessionType'] as String?);
      case 'stop_session':
        _handleStopSession(payload['sessionType'] as String?);
      case 'quick_timer':
        final minutes = ((payload['minutes'] as num?)?.toInt() ?? 5).clamp(
          1,
          180,
        );
        await _handleQuickTimer(minutes);
      case 'open_routine':
        await _handleOpenRoutine(payload['id'] as String?);
      case 'open_brew':
        await _handleOpenBrew(payload['id'] as String?);
      case 'open_tab':
        _handleOpenTab(payload['tab'] as String?);
      case 'import_payload':
        await _handleImportPayload(payload['data'] as String?);
    }
  }

  Future<void> _handleOpenSession(
    String? sessionType,
    String? sessionId,
  ) async {
    switch (sessionType) {
      case 'brew':
        final active =
            BrewSessionService().active.value ??
            await BrewSessionService().restoreSessionIfActive(
              databaseService: _databaseService,
            );
        final recipe =
            active?.recipe ??
            (sessionId != null
                ? await _databaseService.getBrewRecipe(sessionId)
                : null);
        if (recipe != null) {
          unawaited(AppPages.push<void>(Routes.brew, extra: recipe));
        }
      case 'interval':
        final active =
            IntervalSessionService().active.value ??
            await IntervalSessionService().restoreSessionIfActive(
              databaseService: _databaseService,
            );
        final timer =
            active?.timer ??
            (sessionId != null
                ? await _databaseService.getIntervalTimer(sessionId)
                : null);
        if (timer != null) {
          unawaited(AppPages.push<void>(Routes.intervalTimer, extra: timer));
        }
      case 'activity':
      default:
        final active =
            ActivitySessionService().active.value ??
            await ActivitySessionService().restoreSessionIfActive(
              databaseService: _databaseService,
            );
        final seq =
            active?.sequence ??
            (sessionId != null
                ? await _databaseService.getActivitySequence(sessionId)
                : null);
        if (seq != null) {
          unawaited(AppPages.push<void>(Routes.timer, extra: seq));
        }
    }
  }

  void _handleTogglePause(String? sessionType) {
    final type = sessionType ?? _inferTopSessionType();
    switch (type) {
      case 'activity':
        ActivitySessionService().active.value?.toggle();
      case 'brew':
        final brew = BrewSessionService().active.value;
        if (brew != null && !brew.isFinished.value) {
          if (brew.isRunning.value) {
            brew.pause();
          } else {
            brew.start();
          }
        }
      case 'interval':
        IntervalSessionService().active.value?.toggle();
    }
  }

  void _handleExtendOneMinute(String? sessionType) {
    final type = sessionType ?? _inferTopSessionType();
    switch (type) {
      case 'activity':
        final act = ActivitySessionService().active.value;
        if (act != null && !act.isCompleted.value) {
          act.addSeconds(60);
          LiveSurfaceCoordinator().notifyDeadlineChanged();
        }
      case 'interval':
        final interval = IntervalSessionService().active.value;
        if (interval != null && !interval.isCompleted.value) {
          interval.snooze(const Duration(minutes: 1));
          LiveSurfaceCoordinator().notifyDeadlineChanged();
        }
    }
  }

  void _handleStopSession(String? sessionType) {
    final type = sessionType ?? _inferTopSessionType();
    switch (type) {
      case 'activity':
        ActivitySessionService().clear();
      case 'brew':
        BrewSessionService().clear();
      case 'interval':
        IntervalSessionService().clear();
    }
  }

  Future<void> _handleQuickTimer(int minutes) async {
    final label = '$minutes min Quick Timer';
    final sequence = TimerSequence(
      id: 'quick-timer-${DateTime.now().millisecondsSinceEpoch}',
      name: label,
      category: 'custom',
      preparationSeconds: 0,
      defaultLoopEnabled: false,
      timers: [
        ActivityTimer(
          name: '$minutes min Countdown',
          durationInSeconds: minutes * 60,
          phase: IntervalPhase.work,
        ),
      ],
    );
    ActivitySessionService().obtain(
      sequence,
      cuePlayer: _cuePlayerFactory?.call(),
      scheduler: _schedulerFactory?.call(),
    );
    unawaited(AppPages.push<void>(Routes.timer, extra: sequence));
  }

  Future<void> _handleOpenRoutine(String? id) async {
    if (id == null || id.isEmpty) {
      _handleOpenTab('activities');
      return;
    }
    final sequence = await _databaseService.getActivitySequence(id);
    if (sequence != null) {
      unawaited(AppPages.push<void>(Routes.timerList, extra: sequence));
    } else {
      _handleOpenTab('activities');
    }
  }

  Future<void> _handleOpenBrew(String? id) async {
    if (id == null || id.isEmpty) {
      _handleOpenTab('brew');
      return;
    }
    final recipe = await _databaseService.getBrewRecipe(id);
    if (recipe != null) {
      unawaited(AppPages.push<void>(Routes.brew, extra: recipe));
    } else {
      _handleOpenTab('brew');
    }
  }

  void _handleOpenTab(String? tab) {
    final index = switch (tab) {
      'brew' => 1,
      'intervals' => 2,
      'settings' => 3,
      _ => 0,
    };
    if (locator.isRegistered<AppController>()) {
      locator<AppController>().selectedTab.value = index;
    }
  }

  // Gene - Dec, 26, 2026: decode scanned QR / activitytimer://import deep links with confirmation
  Future<void> _handleImportPayload(String? rawToken) async {
    if (rawToken == null || rawToken.trim().isEmpty) {
      return;
    }
    final PortableItem item;
    try {
      item = PortableCodec.decodeDeepLinkPayload(rawToken);
    } on PortableFormatException catch (e) {
      UiMessenger().showMessage(e.message, title: 'Import Failed');
      return;
    }

    final confirm =
        _confirmImport ??
        (PortableItem candidate) => UiMessenger().confirm(
          title: 'Import ${candidate.kind.displayName}?',
          message: '"${candidate.title}"\n${candidate.summary}',
          confirmLabel: 'Import',
        );
    final accepted = await confirm(item);
    if (!accepted) {
      return;
    }

    await persistImportedItem(item);
  }

  /// Clones and saves a decoded [PortableItem] with a fresh UUID so shared
  /// items never overwrite existing local entries.
  Future<void> persistImportedItem(PortableItem item) async {
    switch (item.kind) {
      case PortableItemKind.routine:
        final src = item.routine!;
        final cloned = TimerSequence(
          name: src.name,
          description: src.description,
          category: src.category,
          preparationSeconds: src.preparationSeconds,
          defaultLoopEnabled: src.defaultLoopEnabled,
          targetRounds: src.effectiveRounds,
          timers: [for (final t in src.timers) t.copyWith()],
        );
        DatabaseService.sanitizeSequenceTimers(cloned);
        await _databaseService.createActivitySequence(cloned);
        if (locator.isRegistered<ActivityListController>()) {
          await locator<ActivityListController>().loadSequences();
        }
        _handleOpenTab('activities');
      case PortableItemKind.brew:
        final cloned = item.brew!.cloneAsNew();
        await _databaseService.createBrewRecipe(cloned);
        if (locator.isRegistered<BrewController>()) {
          await locator<BrewController>().loadRecipes();
        }
        _handleOpenTab('brew');
      case PortableItemKind.interval:
        final cloned = item.interval!.cloneAsNew();
        await _databaseService.createIntervalTimer(cloned);
        if (locator.isRegistered<IntervalTimerController>()) {
          await locator<IntervalTimerController>().loadIntervalTimers();
        }
        _handleOpenTab('intervals');
    }
    UiMessenger().showMessage(
      'Added "${item.title}" to your ${item.kind.displayName.toLowerCase()}s.',
      title: 'Imported',
    );
  }

  String? _inferTopSessionType() {
    if (ActivitySessionService().active.value != null) {
      return 'activity';
    }
    if (BrewSessionService().active.value != null) {
      return 'brew';
    }
    if (IntervalSessionService().active.value != null) {
      return 'interval';
    }
    return null;
  }
}
