import 'dart:async';

import 'package:signals/signals_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../components/visual_pulse_overlay.dart';
import '../models/brew_recipe.dart';
// Gene - Dec, 21, 2026: log completed brews into session history
import '../models/session_history.dart';
import '../models/settings.dart';
import '../services/alarm_scheduler.dart';
import '../services/cue_player.dart';
// Gene - Nov, 7, 2026: Added DatabaseService import for active brew session persistence.
import '../services/database_service.dart';
// Gene - Dec, 26, 2026: adopt shared SessionTicker, PulseCueEmitter, and SafeHistoryLogger
import '../services/timer_engine_primitives.dart';
// Gene - Dec, 26, 2026: import VoiceCoach for offline spoken brew cues
import '../services/voice_coach.dart';
// Gene - Nov, 22, 2026: Use WakelockCoordinator so ending/pausing a brew never disables screen wakelock while another session runs.
import '../services/wakelock_coordinator.dart';

/// Runs a brew on the clock. Steps advance strictly by time; inside a pour
/// step the controller also reports whether the pour window is still open, so
/// the screen can say POUR then WAIT.
class BrewRunController {
  // Gene - Dec, 26, 2026: inject optional VoiceCoach for offline spoken pour and completion cues
  // BrewRunController({
  //   required this.recipe,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  //   Future<void> Function(SessionHistory)? historyLogger,
  //   this.tickInterval = const Duration(milliseconds: 200),
  // }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
  // Gene - Dec, 26, 2026: add optional recipeSaver callback for saving pre-brew dose/ratio overrides
  // BrewRunController({
  //   required this.recipe,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   VoiceCoach? voiceCoach,
  //   DateTime Function()? clock,
  //   Future<void> Function(SessionHistory)? historyLogger,
  //   this.tickInterval = const Duration(milliseconds: 200),
  // }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
  //      _voiceCoach = voiceCoach ?? PlatformVoiceCoach(),
  //      _scheduler =
  //          scheduler ??
  //          LocalNotificationAlarmScheduler(
  //            idBase: LocalNotificationAlarmScheduler.brewIdBase,
  //          ),
  //      _now = clock ?? DateTime.now,
  //      _logHistory =
  //          historyLogger ??
  //          ((history) => DatabaseService().logSessionHistory(history));
  BrewRunController({
    required this.recipe,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    VoiceCoach? voiceCoach,
    DateTime Function()? clock,
    Future<void> Function(SessionHistory)? historyLogger,
    Future<void> Function(BrewRecipe)? recipeSaver,
    this.tickInterval = const Duration(milliseconds: 200),
  }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
       _voiceCoach = voiceCoach ?? PlatformVoiceCoach(),
       _scheduler =
           scheduler ??
           LocalNotificationAlarmScheduler(
             idBase: LocalNotificationAlarmScheduler.brewIdBase,
           ),
       _now = clock ?? DateTime.now,
       _logHistory =
           historyLogger ??
           ((history) => DatabaseService().logSessionHistory(history)),
       _saveRecipe =
           recipeSaver ??
           ((updated) => DatabaseService().updateBrewRecipe(updated));

  BrewRecipe recipe;
  final Duration tickInterval;

  final CuePlayer _cuePlayer;
  final AlarmScheduler _scheduler;
  // Gene - Dec, 26, 2026: offline voice coach collaborator
  final VoiceCoach _voiceCoach;
  final DateTime Function() _now;
  final Future<void> Function(SessionHistory) _logHistory;
  late final SafeHistoryLogger _safeHistory = SafeHistoryLogger(_logHistory);
  final Future<void> Function(BrewRecipe) _saveRecipe;

  final stepIndex = signal(0);
  final elapsedInStepMs = signal(0);
  final isRunning = signal(false);
  final isFinished = signal(false);
  // Gene - Dec, 21, 2026: per-session mute toggle, pour-end cue flag, and close guard
  final isMuted = signal(false);
  // Gene - Dec, 26, 2026: per-session voice toggle, shared pulse emitter, live scaling overrides, and actual drawdown seconds
  final isVoiceEnabled = signal<bool>(AppSettings().voiceCoachingEnabled);
  final _pulseEmitter = PulseCueEmitter();
  // final pulseCue = signal<PulseCue?>(null);
  Signal<PulseCue?> get pulseCue => _pulseEmitter.cue;
  late final activeDoseGrams = signal<double>(recipe.doseGrams);
  late final activeRatio = signal<double>(recipe.ratio);
  final actualTotalSeconds = signal<int?>(null);

  // Timer? _ticker;
  final _ticker = SessionTicker();
  Timer? _speechDelayTimer;
  DateTime? _stepStartedAt;
  int _carriedMs = 0;
  // int _pulseSeq = 0;
  bool _pourWindowCuePlayed = false;
  bool _isClosed = false;

  // void _emitPulse(PulseKind kind) {
  //   pulseCue.value = PulseCue(id: ++_pulseSeq, kind: kind);
  // }
  void _emitPulse(PulseKind kind) => _pulseEmitter.emit(kind);

  void _cancelPendingSpeech() {
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    unawaited(_voiceCoach.stop());
  }

  void _scheduleSpeech(String text, {bool afterChime = true}) {
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    if (_isClosed || isMuted.value || !isVoiceEnabled.value) {
      return;
    }
    if (!afterChime) {
      unawaited(_voiceCoach.speak(text));
      return;
    }
    _speechDelayTimer = Timer(const Duration(milliseconds: 280), () {
      _speechDelayTimer = null;
      if (_isClosed || isMuted.value || !isVoiceEnabled.value) {
        return;
      }
      unawaited(_voiceCoach.speak(text));
    });
  }

  void toggleVoice() {
    isVoiceEnabled.value = !isVoiceEnabled.value;
    if (!isVoiceEnabled.value) {
      _cancelPendingSpeech();
    }
    unawaited(_persistSession());
  }

  // Gene - Dec, 26, 2026: route targets/rates through effectiveRecipe and compute live pour pacer values
  BrewRecipe get effectiveRecipe =>
      hasScalingOverride
          ? recipe.copyWith(
            doseGrams: activeDoseGrams.value,
            ratio: activeRatio.value,
          )
          : recipe;

  bool get canScale =>
      !isRunning.value &&
      !isFinished.value &&
      stepIndex.value == 0 &&
      elapsedInStepMs.value == 0;

  bool get hasScalingOverride =>
      activeDoseGrams.value != recipe.doseGrams ||
      activeRatio.value != recipe.ratio;

  bool get isOnFinalStep => stepIndex.value == recipe.steps.length - 1;

  BrewStep get currentStep => effectiveRecipe.steps[stepIndex.value];

  int? get currentTarget => effectiveRecipe.targetGramsAt(stepIndex.value);

  int? get currentAdded => effectiveRecipe.addedGramsAt(stepIndex.value);

  double? get currentRate => effectiveRecipe.pourRateAt(stepIndex.value);

  /// Cumulative water target of the last pour before [stepIndex], or 0.
  int get previousTargetGrams {
    for (var i = stepIndex.value - 1; i >= 0; i--) {
      final earlier = effectiveRecipe.targetGramsAt(i);
      if (earlier != null) {
        return earlier;
      }
    }
    return 0;
  }

  /// Fraction (0..1) through the current step's pour window, or null when not a pour.
  double? get pourWindowProgress {
    final window = currentStep.pourSeconds;
    if (!currentStep.isPour || window == null || window <= 0) {
      return null;
    }
    return (elapsedInStepMs.value / (window * 1000)).clamp(0.0, 1.0);
  }

  /// Live interpolated scale reading in grams during a pour window.
  int? get pacedTargetGrams {
    final target = currentTarget;
    final progress = pourWindowProgress;
    if (target == null || progress == null) {
      return null;
    }
    final start = previousTargetGrams;
    return (start + (target - start) * progress).round();
  }

  void setSessionDose(double grams) {
    if (!canScale) {
      return;
    }
    final clamped = grams.clamp(1.0, 200.0);
    activeDoseGrams.value = (clamped * 2).round() / 2.0;
  }

  void setSessionRatio(double ratio) {
    if (!canScale) {
      return;
    }
    final clamped = ratio.clamp(1.0, 30.0);
    activeRatio.value = (clamped * 2).round() / 2.0;
  }

  void resetSessionScaling() {
    if (!canScale) {
      return;
    }
    activeDoseGrams.value = recipe.doseGrams;
    activeRatio.value = recipe.ratio;
  }

  Future<void> saveScalingToRecipe() async {
    if (!hasScalingOverride) {
      return;
    }
    recipe.doseGrams = activeDoseGrams.value;
    recipe.ratio = activeRatio.value;
    recipe.updatedAt = _now();
    await _saveRecipe(recipe);
  }

  /// True while the pour window of the current step is still open.
  bool get isPouring {
    final window = currentStep.pourSeconds;
    if (window == null || !currentStep.isPour) {
      return false;
    }
    return elapsedInStepMs.value < window * 1000;
  }

  Duration get stepRemaining => Duration(
    milliseconds: (currentStep.seconds * 1000 - elapsedInStepMs.value).clamp(
      0,
      1 << 30,
    ),
  );

  Duration get totalElapsed {
    var total = elapsedInStepMs.value;
    for (var i = 0; i < stepIndex.value; i++) {
      total += recipe.steps[i].seconds * 1000;
    }
    return Duration(milliseconds: total);
  }

  /// What the next step will ask for, e.g. 'pour to 320g' or 'Drawdown'.
  String? get nextStepLabel {
    final next = stepIndex.value + 1;
    if (next >= effectiveRecipe.steps.length) {
      return null;
    }
    final target = effectiveRecipe.targetGramsAt(next);
    return target == null
        ? effectiveRecipe.steps[next].name
        : 'pour to ${target}g';
  }

  // Gene - Nov, 7, 2026: Preserved original start, pendingAlarms, pause, reset, _tick, and _finish implementations.
  // void start() {
  //   if (isFinished.value) {
  //     return;
  //   }
  //   _stepStartedAt = _now();
  //   _ticker?.cancel();
  //   _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //   unawaited(WakelockPlus.enable());
  //   isRunning.value = true;
  //   unawaited(_syncBackgroundAlarms());
  // }
  //
  // /// Hands the remaining step boundaries to the OS so a brew keeps calling
  // /// the next pour even with the phone locked.
  // Future<void> _syncBackgroundAlarms() async {
  //   if (!isRunning.value || isFinished.value) {
  //     await _scheduler.cancelAll();
  //     return;
  //   }
  //   await _scheduler.ensurePermission();
  //   await _scheduler.schedule(pendingAlarms());
  // }
  //
  // /// The step boundaries still ahead, as wall-clock times. Exposed for tests.
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   var offsetMs = currentStep.seconds * 1000 - elapsedInStepMs.value;
  //   final from = _now();
  //
  //   for (var i = stepIndex.value; i < recipe.steps.length; i++) {
  //     if (i > stepIndex.value) {
  //       offsetMs += recipe.steps[i].seconds * 1000;
  //     }
  //     final isLast = i == recipe.steps.length - 1;
  //     final nextTarget = isLast ? null : recipe.targetGramsAt(i + 1);
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: i,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: recipe.name,
  //         body:
  //             isLast
  //                 ? 'Brew complete.'
  //                 : (nextTarget == null
  //                     ? 'Next: ${recipe.steps[i + 1].name}'
  //                     : 'Next: pour to ${nextTarget}g'),
  //         sound: recipe.alarmSound,
  //         isCompletion: isLast,
  //       ),
  //     );
  //   }
  //   return alarms;
  // }
  //
  // void pause() {
  //   _carriedMs = elapsedInStepMs.value;
  //   _stepStartedAt = null;
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(WakelockPlus.disable());
  //   isRunning.value = false;
  //   unawaited(_scheduler.cancelAll());
  // }
  //
  // void reset() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   _stepStartedAt = null;
  //   _carriedMs = 0;
  //   stepIndex.value = 0;
  //   elapsedInStepMs.value = 0;
  //   isRunning.value = false;
  //   isFinished.value = false;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  // }
  //
  // void _tick() {
  //   final startedAt = _stepStartedAt;
  //   if (startedAt == null) {
  //     return;
  //   }
  //   elapsedInStepMs.value =
  //       _carriedMs + _now().difference(startedAt).inMilliseconds;
  //
  //   while (!isFinished.value &&
  //       elapsedInStepMs.value >= currentStep.seconds * 1000) {
  //     final overflowMs = elapsedInStepMs.value - currentStep.seconds * 1000;
  //
  //     if (stepIndex.value == recipe.steps.length - 1) {
  //       // The final boundary gets the dedicated completion alarm rather
  //       // than a step cue.
  //       unawaited(_cuePlayer.playCompletion());
  //       _finish();
  //       return;
  //     }
  //     unawaited(_cuePlayer.playAlarm(recipe.alarmSound));
  //
  //     stepIndex.value += 1;
  //     _carriedMs = overflowMs;
  //     _stepStartedAt = _now();
  //     elapsedInStepMs.value = overflowMs;
  //   }
  // }
  //
  // void _finish() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   _stepStartedAt = null;
  //   elapsedInStepMs.value = currentStep.seconds * 1000;
  //   isRunning.value = false;
  //   isFinished.value = true;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  // }

  // Gene - Nov, 7, 2026: Added brew session persistence, notification payload, syncWithClock, and restoreFromSnapshot so running brew floaters survive backgrounding and notification taps.
  Future<void> persistSession() => _persistSession();

  Future<void> _persistSession() async {
    if (isFinished.value) {
      await DatabaseService().clearActiveBrewSession();
      return;
    }
    final data = <String, dynamic>{
      'recipeId': recipe.id,
      'recipeJson': recipe.toJson(),
      'stepIndex': stepIndex.value,
      'elapsedInStepMs': elapsedInStepMs.value,
      'carriedMs': _carriedMs,
      'stepStartedAtMs': _stepStartedAt?.millisecondsSinceEpoch,
      'isRunning': isRunning.value,
      'isMuted': isMuted.value,
      // Gene - Dec, 26, 2026: persist per-session voice coaching flag
      'isVoiceEnabled': isVoiceEnabled.value,
      // Gene - Dec, 26, 2026: persist session scaling overrides across cold restore
      'activeDoseGrams': activeDoseGrams.value,
      'activeRatio': activeRatio.value,
      'lastUpdatedMs': _now().millisecondsSinceEpoch,
    };
    try {
      await DatabaseService().saveActiveBrewSession(data);
    } catch (_) {}
  }

  // Gene - Nov, 8, 2026: Suspend the in-app periodic ticker when backgrounded so it never races and cancels OS notifications as they fire, and resume it cleanly in syncWithClock without re-playing already-fired cues.
  // void syncWithClock() {
  //   if (isRunning.value && !isFinished.value) {
  //     _tick();
  //   }
  // }
  void suspendTickerForBackground() {
    _ticker.stop();
  }

  // Gene - Dec, 21, 2026: allow catching up a missed cue when resume cancelled an unfired OS alarm
  void syncWithClock({bool playCueOnCatchUp = false}) {
    if (isRunning.value && !isFinished.value) {
      _tick(playCue: playCueOnCatchUp);
      if (isRunning.value && !isFinished.value && !_ticker.isActive) {
        _ticker.start(tickInterval, _tick);
      }
    }
  }

  // Gene - Nov, 22, 2026: Guard start() against double-start clock reset, compute exact elapsed ms on pause(), release wakelock via WakelockCoordinator, and expose rescheduleBackgroundAlarms().
  // void start() {
  //   if (isFinished.value) {
  //     return;
  //   }
  //   _stepStartedAt = _now();
  //   _ticker?.cancel();
  //   _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //   unawaited(WakelockPlus.enable());
  //   isRunning.value = true;
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  Future<void> rescheduleBackgroundAlarms() => _syncBackgroundAlarms();

  // Gene - Dec, 26, 2026: announce first brew step when starting fresh
  // void start() {
  //   if (isFinished.value || isRunning.value) {
  //     return;
  //   }
  //   _stepStartedAt = _now();
  //   _ticker?.cancel();
  //   _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //   unawaited(WakelockPlus.enable());
  //   isRunning.value = true;
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  void start() {
    if (isFinished.value || isRunning.value) {
      return;
    }
    final isFreshStart = stepIndex.value == 0 && elapsedInStepMs.value == 0;
    _stepStartedAt = _now();
    _ticker.start(tickInterval, _tick);
    unawaited(WakelockPlus.enable());
    isRunning.value = true;
    if (isFreshStart) {
      _emitPulse(PulseKind.transition);
      _scheduleSpeech(
        VoicePhrases.brewStepStart(
          stepName: currentStep.name,
          targetGrams: currentTarget,
        ),
      );
    }
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  /// Hands the remaining step boundaries to the OS so a brew keeps calling
  /// the next pour even with the phone locked.
  // Gene - Dec, 21, 2026: re-check state after awaiting ensurePermission so closed/paused brews don't leave orphan alarms
  Future<void> _syncBackgroundAlarms() async {
    if (_isClosed || !isRunning.value || isFinished.value) {
      await _scheduler.cancelAll();
      return;
    }
    await _scheduler.ensurePermission();
    if (_isClosed || !isRunning.value || isFinished.value) {
      await _scheduler.cancelAll();
      return;
    }
    await _scheduler.schedule(pendingAlarms());
  }

  /// The step boundaries still ahead, as wall-clock times. Exposed for tests.
  // Gene - Dec, 21, 2026: compute live elapsed ms when running and include per-session mute flag
  List<ScheduledAlarm> pendingAlarms() {
    final alarms = <ScheduledAlarm>[];
    final from = _now();
    final startedAt = _stepStartedAt;
    final liveElapsedMs =
        (isRunning.value && startedAt != null)
            ? _carriedMs + from.difference(startedAt).inMilliseconds
            : elapsedInStepMs.value;
    var offsetMs = currentStep.seconds * 1000 - liveElapsedMs;

    final scaled = effectiveRecipe;
    for (var i = stepIndex.value; i < scaled.steps.length; i++) {
      if (i > stepIndex.value) {
        offsetMs += scaled.steps[i].seconds * 1000;
      }
      final isLast = i == scaled.steps.length - 1;
      final nextTarget = isLast ? null : scaled.targetGramsAt(i + 1);
      alarms.add(
        ScheduledAlarm(
          id: i,
          at: from.add(Duration(milliseconds: offsetMs)),
          title: scaled.name,
          body:
              isLast
                  ? 'Brew complete.'
                  : (nextTarget == null
                      ? 'Next: ${scaled.steps[i + 1].name}'
                      : 'Next: pour to ${nextTarget}g'),
          sound: scaled.alarmSound,
          isCompletion: isLast,
          payload: 'brew:${scaled.id}',
          muted: isMuted.value,
        ),
      );
    }
    return alarms;
  }

  void toggleMute() {
    isMuted.value = !isMuted.value;
    // Gene - Dec, 26, 2026: stop speech right away when muting
    if (isMuted.value) {
      _cancelPendingSpeech();
    }
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  void refreshRecipe(BrewRecipe updated) {
    final hadOverride = hasScalingOverride;
    recipe = updated;
    if (canScale && !hadOverride) {
      activeDoseGrams.value = updated.doseGrams;
      activeRatio.value = updated.ratio;
    }
    if (stepIndex.value >= recipe.steps.length) {
      stepIndex.value = recipe.steps.length - 1;
    }
    // Gene - Dec, 23, 2026: clamp paused elapsed time when the edited step gets shorter
    if (!isRunning.value) {
      final maxMs = currentStep.seconds * 1000;
      _carriedMs = _carriedMs.clamp(0, maxMs);
      elapsedInStepMs.value = elapsedInStepMs.value.clamp(0, maxMs);
      _pourWindowCuePlayed = currentStep.isPour && !isPouring;
    }
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  // Gene - Nov, 22, 2026: Compute exact elapsed time from _now() on pause(), guard non-running pause(), and coordinate wakelock release on pause/reset.
  // void pause() {
  //   _carriedMs = elapsedInStepMs.value;
  //   _stepStartedAt = null;
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(WakelockPlus.disable());
  //   isRunning.value = false;
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(_persistSession());
  // }
  //
  // void reset() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   _stepStartedAt = null;
  //   _carriedMs = 0;
  //   stepIndex.value = 0;
  //   elapsedInStepMs.value = 0;
  //   isRunning.value = false;
  //   isFinished.value = false;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(DatabaseService().clearActiveBrewSession());
  // }
  void pause() {
    if (!isRunning.value) {
      return;
    }
    final startedAt = _stepStartedAt;
    if (startedAt != null) {
      final rawElapsed =
          _carriedMs + _now().difference(startedAt).inMilliseconds;
      final maxMs = currentStep.seconds * 1000;
      _carriedMs = rawElapsed.clamp(0, maxMs);
      elapsedInStepMs.value = _carriedMs;
    } else {
      _carriedMs = elapsedInStepMs.value;
    }
    _stepStartedAt = null;
    _ticker.stop();
    // Gene - Dec, 26, 2026: cancel active or queued speech on pause
    _cancelPendingSpeech();
    isRunning.value = false;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    unawaited(_persistSession());
  }

  void reset() {
    _ticker.stop();
    // Gene - Dec, 26, 2026: cancel active or queued speech on reset
    _cancelPendingSpeech();
    _stepStartedAt = null;
    _carriedMs = 0;
    _pourWindowCuePlayed = false;
    actualTotalSeconds.value = null;
    stepIndex.value = 0;
    elapsedInStepMs.value = 0;
    isRunning.value = false;
    isFinished.value = false;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    unawaited(DatabaseService().clearActiveBrewSession());
  }

  // Gene - Nov, 8, 2026: Added playCue flag to _tick so background step catch-up does not double-play cues over OS notification sounds.
  // void _tick() {
  //   final startedAt = _stepStartedAt;
  //   if (startedAt == null) {
  //     return;
  //   }
  //   elapsedInStepMs.value =
  //       _carriedMs + _now().difference(startedAt).inMilliseconds;
  //
  //   var advancedStep = false;
  //   while (!isFinished.value &&
  //       elapsedInStepMs.value >= currentStep.seconds * 1000) {
  //     final overflowMs = elapsedInStepMs.value - currentStep.seconds * 1000;
  //
  //     if (stepIndex.value == recipe.steps.length - 1) {
  //       // The final boundary gets the dedicated completion alarm rather
  //       // than a step cue.
  //       unawaited(_cuePlayer.playCompletion());
  //       _finish();
  //       return;
  //     }
  //     unawaited(_cuePlayer.playAlarm(recipe.alarmSound));
  //
  //     stepIndex.value += 1;
  //     _carriedMs = overflowMs;
  //     _stepStartedAt = _now();
  //     elapsedInStepMs.value = overflowMs;
  //     advancedStep = true;
  //   }
  //   if (advancedStep) {
  //     unawaited(_persistSession());
  //   }
  // }
  // Gene - Nov, 22, 2026: Coordinate wakelock release via WakelockCoordinator on _finish/_close and avoid duplicate _syncBackgroundAlarms call during restoreFromSnapshot catch-up.
  // void _tick({bool playCue = true}) {
  // Gene - Dec, 21, 2026: play at most one cue on multi-step catch-up and chime when a pour window closes
  void _tick({bool playCue = true, bool syncAlarms = true}) {
    final startedAt = _stepStartedAt;
    if (startedAt == null) {
      return;
    }
    elapsedInStepMs.value =
        _carriedMs + _now().difference(startedAt).inMilliseconds;

    var advancedStep = false;
    while (!isFinished.value &&
        elapsedInStepMs.value >= currentStep.seconds * 1000) {
      final overflowMs = elapsedInStepMs.value - currentStep.seconds * 1000;

      if (stepIndex.value == recipe.steps.length - 1) {
        if (playCue) {
          _emitPulse(PulseKind.completion);
          if (!isMuted.value) {
            unawaited(_cuePlayer.playCompletion());
            // Gene - Dec, 26, 2026: announce brew completion after chime
            _scheduleSpeech(VoicePhrases.brewComplete());
          }
        }
        _finish();
        return;
      }

      stepIndex.value += 1;
      _carriedMs = overflowMs;
      _stepStartedAt = _now();
      elapsedInStepMs.value = overflowMs;
      _pourWindowCuePlayed = false;
      advancedStep = true;
    }
    if (advancedStep) {
      if (playCue) {
        _emitPulse(PulseKind.transition);
        if (!isMuted.value) {
          unawaited(_cuePlayer.playAlarm(recipe.alarmSound));
          // Gene - Dec, 26, 2026: announce next pour or wait step after chime
          _scheduleSpeech(
            VoicePhrases.brewStepStart(
              stepName: currentStep.name,
              targetGrams: currentTarget,
            ),
          );
        }
      }
      if (syncAlarms) {
        unawaited(_syncBackgroundAlarms());
      }
      unawaited(_persistSession());
      return;
    }
    if (!isFinished.value &&
        currentStep.isPour &&
        !isPouring &&
        !_pourWindowCuePlayed) {
      _pourWindowCuePlayed = true;
      if (playCue) {
        _emitPulse(PulseKind.countdown);
        if (!isMuted.value) {
          unawaited(_cuePlayer.playPourWindowEnd());
          // Gene - Dec, 26, 2026: announce pour window stop cue
          _scheduleSpeech(VoicePhrases.brewPourStop());
        }
      }
    }
  }

  // Gene - Dec, 26, 2026: finish drawdown early on final step and record actual elapsed seconds
  void finishEarly() {
    if (!isRunning.value || isFinished.value || !isOnFinalStep) {
      return;
    }
    final startedAt = _stepStartedAt;
    if (startedAt != null) {
      final rawElapsed =
          _carriedMs + _now().difference(startedAt).inMilliseconds;
      elapsedInStepMs.value = rawElapsed.clamp(0, currentStep.seconds * 1000);
    }
    final recordedSeconds = totalElapsed.inSeconds.clamp(1, 86400);
    _emitPulse(PulseKind.completion);
    if (!isMuted.value) {
      unawaited(_cuePlayer.playCompletion());
      _scheduleSpeech(VoicePhrases.brewComplete());
    }
    _finish(actualSecondsOverride: recordedSeconds);
  }

  void _finish({int? actualSecondsOverride}) {
    _ticker.stop();
    _stepStartedAt = null;
    if (actualSecondsOverride == null) {
      elapsedInStepMs.value = currentStep.seconds * 1000;
    }
    final plannedSeconds = effectiveRecipe.totalSeconds;
    actualTotalSeconds.value =
        actualSecondsOverride ?? (plannedSeconds > 0 ? plannedSeconds : 1);
    isRunning.value = false;
    isFinished.value = true;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    _logSessionCompletion(durationSeconds: actualTotalSeconds.value);
    unawaited(DatabaseService().clearActiveBrewSession());
  }

  // Gene - Dec, 26, 2026: delegate completion history logging to SafeHistoryLogger
  // void _logSessionCompletion({int? durationSeconds}) {
  //   final totalSeconds =
  //       durationSeconds ??
  //       recipe.steps.fold<int>(0, (sum, step) => sum + step.seconds);
  //   try {
  //     unawaited(
  //       _logHistory(
  //         SessionHistory(
  //           title: recipe.name,
  //           totalDurationInSeconds: totalSeconds > 0 ? totalSeconds : 1,
  //           itemCount: recipe.steps.length,
  //           loopCount: 0,
  //           sessionType: 'brew',
  //         ),
  //       ).catchError((_) {}),
  //     );
  //   } catch (_) {}
  // }
  void _logSessionCompletion({int? durationSeconds}) {
    final totalSeconds =
        durationSeconds ??
        recipe.steps.fold<int>(0, (sum, step) => sum + step.seconds);
    _safeHistory.record(
      SessionHistory(
        title: recipe.name,
        totalDurationInSeconds: totalSeconds > 0 ? totalSeconds : 1,
        itemCount: recipe.steps.length,
        loopCount: 0,
        sessionType: 'brew',
      ),
    );
  }

  void restoreFromSnapshot({
    required int initialStepIndex,
    required int savedElapsedInStepMs,
    required int savedCarriedMs,
    required int? stepStartedAtMs,
    required bool wasRunning,
    bool savedIsMuted = false,
    bool? savedIsVoiceEnabled,
    double? savedActiveDoseGrams,
    double? savedActiveRatio,
  }) {
    stepIndex.value = initialStepIndex.clamp(0, recipe.steps.length - 1);
    isMuted.value = savedIsMuted;
    if (savedIsVoiceEnabled != null) {
      isVoiceEnabled.value = savedIsVoiceEnabled;
    }
    if (savedActiveDoseGrams != null) {
      activeDoseGrams.value = savedActiveDoseGrams.clamp(1.0, 200.0);
    }
    if (savedActiveRatio != null) {
      activeRatio.value = savedActiveRatio.clamp(1.0, 30.0);
    }
    _pourWindowCuePlayed = currentStep.isPour && !isPouring;
    if (!wasRunning) {
      _carriedMs = savedCarriedMs;
      elapsedInStepMs.value = savedElapsedInStepMs;
      _pourWindowCuePlayed = currentStep.isPour && !isPouring;
      isRunning.value = false;
      isFinished.value = false;
      return;
    }

    final now = _now();
    final startedAt =
        stepStartedAtMs != null
            ? DateTime.fromMillisecondsSinceEpoch(stepStartedAtMs)
            : now;
    _carriedMs = savedCarriedMs;
    _stepStartedAt = startedAt;
    isRunning.value = true;
    _tick(playCue: false, syncAlarms: false);
    if (!isFinished.value) {
      _ticker.start(tickInterval, _tick);
      unawaited(WakelockPlus.enable());
      unawaited(_syncBackgroundAlarms());
      unawaited(_persistSession());
    }
  }

  void onClose() {
    _isClosed = true;
    _ticker.stop();
    // Gene - Dec, 26, 2026: stop and dispose voice coach on close
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    isRunning.value = false;
    unawaited(_cuePlayer.dispose());
    unawaited(_voiceCoach.dispose());
    unawaited(_scheduler.cancelAll());
    unawaited(WakelockCoordinator.releaseIfIdle());
  }
}
