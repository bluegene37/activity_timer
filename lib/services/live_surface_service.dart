// Gene - Dec, 26, 2026: OS live surface gateway and discrete-state coordinator for iOS Live Activities and Android ongoing chronometer
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:signals/signals_flutter.dart';

import '../controllers/activity_run_controller.dart';
import '../controllers/brew_run_controller.dart';
import '../controllers/interval_run_controller.dart';
import '../models/activity_timer.dart';
import '../models/brew_recipe.dart';
import '../models/interval_phase.dart';
import '../models/live_surface_snapshot.dart';
import '../models/settings.dart';
import '../theme/app_theme.dart';
import 'activity_session_service.dart';
import 'brew_session_service.dart';
import 'interval_session_service.dart';

/// Platform abstraction for updating OS lock-screen timers and launcher
/// shortcuts, plus receiving inbound actions back into Dart.
abstract interface class LiveSurfaceGateway {
  Future<void> upsertLiveTimer(LiveSurfaceSnapshot snapshot);

  Future<void> endLiveTimer();

  Future<void> syncQuickActions(QuickActionCatalog catalog);

  Future<Map<String, dynamic>?> consumePendingLaunchAction();

  void setActionHandler(void Function(Map<String, dynamic> action)? handler);
}

class PlatformLiveSurfaceGateway implements LiveSurfaceGateway {
  PlatformLiveSurfaceGateway() {
    _channel.setMethodCallHandler(_onNativeCall);
  }

  static const MethodChannel _channel = MethodChannel(
    'dev.genexis.activitytimer/live_surface',
  );

  void Function(Map<String, dynamic> action)? _actionHandler;

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'onLaunchAction' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      _actionHandler?.call(map);
      return true;
    }
    return null;
  }

  @override
  void setActionHandler(void Function(Map<String, dynamic> action)? handler) {
    _actionHandler = handler;
  }

  @override
  Future<void> upsertLiveTimer(LiveSurfaceSnapshot snapshot) async {
    try {
      await _channel.invokeMethod<bool>('upsertLiveTimer', snapshot.toMap());
    } catch (_) {}
  }

  @override
  Future<void> endLiveTimer() async {
    try {
      await _channel.invokeMethod<bool>('endLiveTimer');
    } catch (_) {}
  }

  @override
  Future<void> syncQuickActions(QuickActionCatalog catalog) async {
    try {
      await _channel.invokeMethod<bool>('syncQuickActions', catalog.toMap());
    } catch (_) {}
  }

  @override
  Future<Map<String, dynamic>?> consumePendingLaunchAction() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'consumePendingLaunchAction',
      );
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return null;
  }
}

/// Observes all three timer session services on discrete state transitions and
/// syncs the highest-priority active timer (Activity > Brew > Interval) to the
/// native lock screen / Dynamic Island without per-tick bridge chatter.
class LiveSurfaceCoordinator {
  factory LiveSurfaceCoordinator() => _instance;

  LiveSurfaceCoordinator._internal();

  static final LiveSurfaceCoordinator _instance =
      LiveSurfaceCoordinator._internal();

  LiveSurfaceGateway? _gateway;
  DateTime Function() _now = DateTime.now;
  EffectCleanup? _effectCleanup;
  final _manualRevision = signal(0);

  LiveSurfaceSnapshot? _lastNormalizedSnapshot;
  bool _hasActiveNativeSurface = false;
  QuickActionCatalog _catalog = const QuickActionCatalog();

  LiveSurfaceGateway get gateway => _gateway ??= PlatformLiveSurfaceGateway();

  void start({LiveSurfaceGateway? gateway, DateTime Function()? clock}) {
    dispose();
    _gateway = gateway ?? PlatformLiveSurfaceGateway();
    _now = clock ?? DateTime.now;
    _lastNormalizedSnapshot = null;
    _hasActiveNativeSurface = false;
    _effectCleanup = effect(_syncActiveSurface);
  }

  /// Nudges the coordinator when a running deadline shifts without changing
  /// step index (for example +1m / snooze).
  void notifyDeadlineChanged() {
    if (_effectCleanup == null) {
      return;
    }
    _manualRevision.value = _manualRevision.value + 1;
  }

  // Gene - Dec, 26, 2026: prefer starred routine and starred brew for OS quick actions
  // Future<void> syncQuickActions({
  //   List<TimerSequence>? routines,
  //   List<BrewRecipe>? brews,
  // }) async {
  //   final topRoutine =
  //       routines != null && routines.isNotEmpty ? routines.first : null;
  //   final topBrew = brews != null && brews.isNotEmpty ? brews.first : null;
  Future<void> syncQuickActions({
    List<TimerSequence>? routines,
    List<BrewRecipe>? brews,
  }) async {
    final topRoutine =
        routines == null || routines.isEmpty
            ? null
            : (routines.where((r) => r.isFavorite).firstOrNull ??
                routines.first);
    final topBrew =
        brews == null || brews.isEmpty
            ? null
            : (brews.where((b) => b.isFavorite).firstOrNull ?? brews.first);
    final next = QuickActionCatalog(
      topRoutineId: routines != null ? topRoutine?.id : _catalog.topRoutineId,
      topRoutineName:
          routines != null ? topRoutine?.name : _catalog.topRoutineName,
      topBrewId: brews != null ? topBrew?.id : _catalog.topBrewId,
      topBrewName: brews != null ? topBrew?.name : _catalog.topBrewName,
    );
    if (next == _catalog) {
      return;
    }
    _catalog = next;
    if (_gateway != null) {
      await _gateway!.syncQuickActions(next);
    }
  }

  void _syncActiveSurface() {
    // Subscribe to manual deadline shifts (e.g., +1m / snooze).
    _manualRevision.value;

    final activity = ActivitySessionService().active.value;
    final brew = BrewSessionService().active.value;
    final interval = IntervalSessionService().active.value;

    final LiveSurfaceSnapshot? snapshot =
        _snapshotForActivity(activity) ??
        _snapshotForBrew(brew) ??
        _snapshotForInterval(interval);

    final activeGateway = _gateway;
    if (activeGateway == null) {
      return;
    }

    if (snapshot == null) {
      if (_hasActiveNativeSurface) {
        _hasActiveNativeSurface = false;
        _lastNormalizedSnapshot = null;
        unawaited(activeGateway.endLiveTimer());
      }
      return;
    }

    final normalized = snapshot.normalizedForComparison();
    if (_hasActiveNativeSurface && _lastNormalizedSnapshot == normalized) {
      return;
    }
    _hasActiveNativeSurface = true;
    _lastNormalizedSnapshot = normalized;
    unawaited(activeGateway.upsertLiveTimer(snapshot));
  }

  LiveSurfaceSnapshot? _snapshotForActivity(ActivityRunController? c) {
    if (c == null) {
      return null;
    }
    // Subscribe strictly to discrete state signals (never remainingMs).
    final completed = c.isCompleted.value;
    final running = c.isRunning.value;
    final preparing = c.isPreparing.value;
    final stepIdx = c.currentIndex.value;
    final loops = c.loopCount.value;
    final rounds = c.targetRounds.value;
    final loopOn = c.loopEnabled.value;

    if (completed) {
      return null;
    }

    final remainingMs = c.remainingMsNow.clamp(0, 1 << 30);
    final remainingSec = (remainingMs / 1000).ceil();
    final totalSec = (c.currentDurationMs / 1000).ceil().clamp(1, 86400);
    final now = _now();
    final endsAtMs =
        running
            ? now
                .add(Duration(milliseconds: remainingMs))
                .millisecondsSinceEpoch
            : null;

    final String subtitle;
    if (preparing) {
      subtitle = 'Get ready · ${c.timers.first.name}';
    } else if (!loopOn && rounds > 1) {
      subtitle = 'Round ${loops + 1} of $rounds · ${c.timers[stepIdx].name}';
    } else if (loopOn && loops > 0) {
      subtitle = 'Loop ${loops + 1} · ${c.timers[stepIdx].name}';
    } else {
      subtitle = c.timers[stepIdx].name;
    }

    final phase = preparing ? IntervalPhase.prepare : c.timers[stepIdx].phase;
    final accentColor = switch (phase) {
      IntervalPhase.work => AppTheme.iosOrange,
      IntervalPhase.rest => AppTheme.iosBlue,
      IntervalPhase.prepare => AppTheme.iosYellow,
      IntervalPhase.cooldown => AppTheme.iosGreen,
      IntervalPhase.none => AppSettings().themeColor,
    };

    return LiveSurfaceSnapshot(
      sessionType: 'activity',
      sessionId: c.sequence.id,
      title: c.sequence.name,
      subtitle: subtitle,
      endsAtEpochMs: endsAtMs,
      remainingSeconds: remainingSec,
      totalSeconds: totalSec,
      isPaused: !running,
      accentHex: accentColor.toARGB32(),
      supportsExtend: true,
    );
  }

  LiveSurfaceSnapshot? _snapshotForBrew(BrewRunController? c) {
    if (c == null) {
      return null;
    }
    // Subscribe strictly to discrete state signals (never elapsedInStepMs).
    final finished = c.isFinished.value;
    final running = c.isRunning.value;
    final stepIdx = c.stepIndex.value;
    c.activeDoseGrams.value;
    c.activeRatio.value;

    final started = running || stepIdx > 0 || c.elapsedInStepMs.peek() > 0;
    if (finished || !started) {
      return null;
    }

    final step = c.effectiveRecipe.steps[stepIdx];
    final target = c.effectiveRecipe.targetGramsAt(stepIdx);
    final remainingMs = (step.seconds * 1000 - c.elapsedInStepMs.peek()).clamp(
      0,
      1 << 30,
    );
    final remainingSec = (remainingMs / 1000).ceil();
    final now = _now();
    final endsAtMs =
        running
            ? now
                .add(Duration(milliseconds: remainingMs))
                .millisecondsSinceEpoch
            : null;
    final subtitle =
        target != null ? '${step.name} · Pour to ${target}g' : step.name;

    return LiveSurfaceSnapshot(
      sessionType: 'brew',
      sessionId: c.recipe.id,
      title: c.recipe.name,
      subtitle: subtitle,
      endsAtEpochMs: endsAtMs,
      remainingSeconds: remainingSec,
      totalSeconds: step.seconds > 0 ? step.seconds : 1,
      isPaused: !running,
      accentHex: 0xFFB4402C,
      supportsExtend: false,
    );
  }

  LiveSurfaceSnapshot? _snapshotForInterval(IntervalRunController? c) {
    if (c == null) {
      return null;
    }
    // Subscribe strictly to discrete schedule signals (never currentTime).
    final completed = c.isCompleted.value;
    final running = c.isRunning.value;
    final nextAlarm = c.nextAlarmTime.value;
    final pausedAt = c.pausedAt.value;
    c.currentAlarmIndex.value;

    if (completed) {
      return null;
    }

    final refTime = (!running && pausedAt != null) ? pausedAt : _now();
    final diffMs = nextAlarm
        .difference(refTime)
        .inMilliseconds
        .clamp(0, 1 << 30);
    final remainingSec = (diffMs / 1000).ceil();
    final segmentSec = (c.currentSegmentDurationMs / 1000).ceil().clamp(
      1,
      86400,
    );
    final formattedAlarm = DateFormat('h:mm a').format(nextAlarm);

    return LiveSurfaceSnapshot(
      sessionType: 'interval',
      sessionId: c.timer.id,
      title: c.timer.name,
      subtitle: 'Next alarm $formattedAlarm',
      endsAtEpochMs: running ? nextAlarm.millisecondsSinceEpoch : null,
      remainingSeconds: remainingSec,
      totalSeconds: segmentSec,
      isPaused: !running,
      accentHex: AppSettings().themeColor.toARGB32(),
      supportsExtend: true,
    );
  }

  void dispose() {
    _effectCleanup?.call();
    _effectCleanup = null;
    _lastNormalizedSnapshot = null;
    _hasActiveNativeSurface = false;
  }
}
