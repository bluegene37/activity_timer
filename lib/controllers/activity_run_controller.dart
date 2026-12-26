import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../components/visual_pulse_overlay.dart';
import '../models/activity_timer.dart';
import '../models/alarm_sound.dart';
import '../models/interval_phase.dart';
import '../models/session_history.dart';
import '../models/settings.dart';
import '../services/alarm_scheduler.dart';
import '../services/cue_player.dart';
import '../services/database_service.dart';
// Gene - Dec, 26, 2026: notify OS live surfaces when a running deadline shifts via +1m/snooze
import '../services/live_surface_service.dart';
import '../services/ui_messenger.dart';
// Gene - Dec, 26, 2026: import VoiceCoach for offline spoken coaching cues
import '../services/voice_coach.dart';
// Gene - Nov, 22, 2026: Coordinate wakelock release across concurrent sessions.
import '../services/wakelock_coordinator.dart';

/// Runs an activity routine on the clock, decoupled from any screen.
///
/// This is the engine that used to live inside `TimerScreen`: the
/// preparation countdown, the wall-clock deadline per step, looping, cues,
/// background alarms, and session history. Owning it here (via
/// `ActivitySessionService`) lets the screen be popped — minimized — without
/// stopping the routine, and lets the whole thing be tested with a fake
/// clock instead of a widget tree.
class ActivityRunController {
  // Gene - Nov, 06, 2026: Preserved original constructor and fields.
  // ActivityRunController({
  //   required this.sequence,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  //   Future<void> Function(SessionHistory)? historyLogger,
  //   Future<void> Function(TimerSequence)? sequenceSaver,
  //   this.tickInterval = const Duration(milliseconds: 100),
  // }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
  //      _scheduler =
  //          scheduler ??
  //          LocalNotificationAlarmScheduler(
  //            idBase: LocalNotificationAlarmScheduler.activityIdBase,
  //          ),
  //      _now = clock ?? DateTime.now,
  //      _logHistory =
  //          historyLogger ??
  //          ((history) => DatabaseService().logSessionHistory(history)),
  //      _saveSequence =
  //          sequenceSaver ??
  //          ((seq) => DatabaseService().updateActivitySequence(seq));
  //
  // final TimerSequence sequence;
  // final Duration tickInterval;
  //
  // final CuePlayer _cuePlayer;
  // final AlarmScheduler _scheduler;
  // final DateTime Function() _now;
  // final Future<void> Function(SessionHistory) _logHistory;
  // final Future<void> Function(TimerSequence) _saveSequence;

  // Gene - Dec, 26, 2026: inject optional VoiceCoach for offline spoken step and countdown cues
  // ActivityRunController({
  //   required this.sequence,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  //   Future<void> Function(SessionHistory)? historyLogger,
  //   Future<void> Function(TimerSequence)? sequenceSaver,
  //   Future<void> Function(Map<String, dynamic>)? sessionSaver,
  //   Future<void> Function()? sessionClearer,
  //   this.tickInterval = const Duration(milliseconds: 100),
  // }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
  ActivityRunController({
    required this.sequence,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    VoiceCoach? voiceCoach,
    DateTime Function()? clock,
    Future<void> Function(SessionHistory)? historyLogger,
    Future<void> Function(TimerSequence)? sequenceSaver,
    Future<void> Function(Map<String, dynamic>)? sessionSaver,
    Future<void> Function()? sessionClearer,
    this.tickInterval = const Duration(milliseconds: 100),
  }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
       _voiceCoach = voiceCoach ?? PlatformVoiceCoach(),
       _scheduler =
           scheduler ??
           LocalNotificationAlarmScheduler(
             idBase: LocalNotificationAlarmScheduler.activityIdBase,
           ),
       _now = clock ?? DateTime.now,
       _logHistory =
           historyLogger ??
           ((history) => DatabaseService().logSessionHistory(history)),
       _saveSequence =
           sequenceSaver ??
           ((seq) => DatabaseService().updateActivitySequence(seq)),
       _saveSession =
           sessionSaver ??
           ((data) => DatabaseService().saveActiveActivitySession(data)),
       _clearSession =
           sessionClearer ??
           (() => DatabaseService().clearActiveActivitySession());

  final TimerSequence sequence;
  final Duration tickInterval;

  final CuePlayer _cuePlayer;
  final AlarmScheduler _scheduler;
  // Gene - Dec, 26, 2026: offline voice coach collaborator
  final VoiceCoach _voiceCoach;
  final DateTime Function() _now;
  final Future<void> Function(SessionHistory) _logHistory;
  final Future<void> Function(TimerSequence) _saveSequence;
  final Future<void> Function(Map<String, dynamic>) _saveSession;
  final Future<void> Function() _clearSession;

  /// The steps being run. A routine saved with no steps still has to run
  /// something, so it falls back to a single 30-second work step.
  late final List<ActivityTimer> timers =
      sequence.timers.isEmpty
          ? [
            ActivityTimer(
              name: 'Timer',
              durationInSeconds: 30,
              phase: IntervalPhase.work,
            ),
          ]
          : List<ActivityTimer>.from(sequence.timers);

  final currentIndex = signal(0);
  final isPreparing = signal(false);
  final isRunning = signal(false);
  final isCompleted = signal(false);
  final loopEnabled = signal(false);
  final loopCount = signal(0);
  // Gene - Dec, 26, 2026: track finite routine round target (1 = single pass, 2..99 = finite rounds)
  final targetRounds = signal(1);
  // Gene - Dec, 21, 2026: per-session mute toggle and close guard for async permission checks
  final isMuted = signal(false);
  // Gene - Dec, 26, 2026: per-session voice toggle and screen-edge pulse cue signal
  final isVoiceEnabled = signal<bool>(AppSettings().voiceCoachingEnabled);
  final pulseCue = signal<PulseCue?>(null);

  /// Milliseconds left in the current step. Driven by the ticker so the
  /// screen can observe it without rebuilding on anything else.
  final remainingMs = signal(0);

  Timer? _ticker;
  Timer? _speechDelayTimer;
  DateTime? _deadline;
  int _prepDurationMs = 0;
  // Gene - Nov, 16, 2026: Track expanded duration of the active step when extended or snoozed so progress never clamps to 0.0.
  int _activeStepDurationMs = 0;
  int _lastHapticSecond = -1;
  int _pulseSeq = 0;
  // Gene - Nov, 8, 2026: Track whether the 50% halfway cue has fired for the current step.
  bool _halfwayCuePlayed = false;
  bool _isClosed = false;

  void _emitPulse(PulseKind kind) {
    pulseCue.value = PulseCue(id: ++_pulseSeq, kind: kind);
  }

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

  int get _cycleMs =>
      timers.fold<int>(0, (sum, t) => sum + t.durationInSeconds * 1000);

  ActivityTimer get currentTimer => timers[currentIndex.value];

  // Gene - Nov, 16, 2026: Expand currentDurationMs when step is extended or snoozed past its baseline duration.
  // int get currentDurationMs =>
  //     isPreparing.value
  //         ? _prepDurationMs
  //         : timers[currentIndex.value].durationInSeconds * 1000;
  int get currentDurationMs {
    if (isPreparing.value) return _prepDurationMs;
    final baseMs = timers[currentIndex.value].durationInSeconds * 1000;
    return math.max(baseMs, _activeStepDurationMs);
  }

  /// The live remaining time: derived from the deadline while running, and
  /// from the stored value while paused.
  int get remainingMsNow {
    final deadline = _deadline;
    if (isRunning.value && deadline != null) {
      return deadline.difference(_now()).inMilliseconds;
    }
    return remainingMs.value;
  }

  bool get isFiniteRounds => !loopEnabled.value && targetRounds.value > 1;

  bool get _hasMoreRounds =>
      loopEnabled.value ||
      (isFiniteRounds && loopCount.value + 1 < targetRounds.value);

  ActivityTimer? get nextTimer {
    if (isPreparing.value) {
      return timers.first;
    }
    if (currentIndex.value < timers.length - 1) {
      return timers[currentIndex.value + 1];
    }
    return _hasMoreRounds ? timers.first : null;
  }

  // Gene - Nov, 16, 2026: Reset _activeStepDurationMs on initialization.
  // void onInit() {
  //   loopEnabled.value = sequence.defaultLoopEnabled;
  //
  //   if (sequence.preparationSeconds > 0) {
  //     isPreparing.value = true;
  //     _prepDurationMs = sequence.preparationSeconds * 1000;
  //     remainingMs.value = _prepDurationMs;
  //   } else {
  //     isPreparing.value = false;
  //     remainingMs.value = currentDurationMs;
  //   }
  //   start();
  // }
  void onInit() {
    loopEnabled.value = sequence.defaultLoopEnabled;
    // Gene - Dec, 26, 2026: load finite targetRounds from sequence
    targetRounds.value = sequence.effectiveRounds;
    _activeStepDurationMs = 0;

    if (sequence.preparationSeconds > 0) {
      isPreparing.value = true;
      _prepDurationMs = sequence.preparationSeconds * 1000;
      remainingMs.value = _prepDurationMs;
    } else {
      isPreparing.value = false;
      remainingMs.value = currentDurationMs;
    }
    start();
  }

  // Gene - Nov, 06, 2026: Helper method to persist active session state snapshot to Hive.
  // Future<void> _persistSession() async {
  //   if (isCompleted.value) {
  //     await _clearSession();
  //     return;
  //   }
  //   final data = <String, dynamic>{
  //     'sequenceId': sequence.id,
  //     'currentIndex': currentIndex.value,
  //     'isPreparing': isPreparing.value,
  //     'deadlineMs': _deadline?.millisecondsSinceEpoch,
  //     'remainingMs': remainingMs.value,
  //     'isRunning': isRunning.value,
  //     'loopEnabled': loopEnabled.value,
  //     'loopCount': loopCount.value,
  //     'lastUpdatedMs': _now().millisecondsSinceEpoch,
  //   };
  //   try {
  //     await _saveSession(data);
  //   } catch (_) {}
  // }

  // Gene - Nov, 7, 2026: Included serialized sequenceJson in persisted session snapshot so sessions restore reliably even if the sequence is not yet stored in the sequences box, and exposed persistSession() for background lifecycle hooks.
  // Gene - Nov, 22, 2026: Save expanded step/prep durations in session snapshot and expose rescheduleBackgroundAlarms() for sound setting updates.
  // Future<void> persistSession() => _persistSession();
  //
  // Future<void> _persistSession() async {
  //   if (isCompleted.value) {
  //     await _clearSession();
  //     return;
  //   }
  //   final data = <String, dynamic>{
  //     'sequenceId': sequence.id,
  //     'sequenceJson': sequence.toJson(),
  //     'currentIndex': currentIndex.value,
  //     'isPreparing': isPreparing.value,
  //     'deadlineMs': _deadline?.millisecondsSinceEpoch,
  //     'remainingMs': remainingMs.value,
  //     'isRunning': isRunning.value,
  //     'loopEnabled': loopEnabled.value,
  //     'loopCount': loopCount.value,
  //     'lastUpdatedMs': _now().millisecondsSinceEpoch,
  //   };
  //   try {
  //     await _saveSession(data);
  //   } catch (_) {}
  // }
  Future<void> persistSession() => _persistSession();

  Future<void> rescheduleBackgroundAlarms() => _syncBackgroundAlarms();

  Future<void> _persistSession() async {
    if (isCompleted.value) {
      await _clearSession();
      return;
    }
    final data = <String, dynamic>{
      'sequenceId': sequence.id,
      'sequenceJson': sequence.toJson(),
      'currentIndex': currentIndex.value,
      'isPreparing': isPreparing.value,
      'deadlineMs': _deadline?.millisecondsSinceEpoch,
      'remainingMs': remainingMs.value,
      'isRunning': isRunning.value,
      'loopEnabled': loopEnabled.value,
      'loopCount': loopCount.value,
      // Gene - Dec, 26, 2026: persist finite targetRounds in active session snapshot
      'targetRounds': targetRounds.value,
      'activeStepDurationMs': _activeStepDurationMs,
      'prepDurationMs': _prepDurationMs,
      'isMuted': isMuted.value,
      // Gene - Dec, 26, 2026: persist per-session voice coaching flag
      'isVoiceEnabled': isVoiceEnabled.value,
      'lastUpdatedMs': _now().millisecondsSinceEpoch,
    };
    try {
      await _saveSession(data);
    } catch (_) {}
  }

  // Gene - Nov, 7, 2026: Synchronizes running countdown and step boundaries immediately when returning from background or handling a notification tap.
  // void syncWithClock() {
  //   if (isRunning.value && !isCompleted.value) {
  //     _tick();
  //   }
  // }

  // Gene - Nov, 8, 2026: Suspend the in-app periodic ticker when backgrounded so it never races and cancels OS notifications as they fire, and resume it cleanly in syncWithClock without re-playing already-fired cues.
  void suspendTickerForBackground() {
    _ticker?.cancel();
    _ticker = null;
  }

  // Gene - Dec, 21, 2026: allow playing a missed cue when resume cancelled an unfired OS alarm
  void syncWithClock({bool playCueOnCatchUp = false}) {
    if (isRunning.value && !isCompleted.value) {
      _tick(playCue: playCueOnCatchUp);
      if (isRunning.value && !isCompleted.value && _ticker == null) {
        _ticker = Timer.periodic(tickInterval, (_) => _tick());
      }
    }
  }

  // Gene - Nov, 06, 2026: Preserved original start, pause, and addSeconds implementations.
  // void start() {
  //   if (isCompleted.value) {
  //     return;
  //   }
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   _ticker?.cancel();
  //   _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //   unawaited(WakelockPlus.enable());
  //   isRunning.value = true;
  //   unawaited(_syncBackgroundAlarms());
  // }
  //
  // void pause() {
  //   remainingMs.value = math.max(0, remainingMsNow);
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isRunning.value = false;
  // }
  //
  // void toggle() => isRunning.value ? pause() : start();
  //
  // /// The +15s / -15s controls: stretch the running deadline, or the stored
  // /// remainder when paused. Never drops below one second.
  // void addSeconds(int deltaSeconds) {
  //   final deltaMs = deltaSeconds * 1000;
  //   final deadline = _deadline;
  //   if (isRunning.value && deadline != null) {
  //     final extended = deadline.add(Duration(milliseconds: deltaMs));
  //     if (extended.isAfter(_now().add(const Duration(seconds: 1)))) {
  //       _deadline = extended;
  //     }
  //     remainingMs.value = math.max(0, remainingMsNow);
  //     unawaited(_syncBackgroundAlarms());
  //   } else {
  //     remainingMs.value = math.max(1000, remainingMs.value + deltaMs);
  //   }
  // }

  // Gene - Dec, 26, 2026: announce initial step when starting fresh without prep and emit transition pulse
  // void start() {
  //   if (isCompleted.value) {
  //     return;
  //   }
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   _ticker?.cancel();
  //   _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //   unawaited(WakelockPlus.enable());
  //   isRunning.value = true;
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  void start({bool announce = true}) {
    if (isCompleted.value) {
      return;
    }
    final isFreshStepZero =
        announce &&
        !isRunning.value &&
        !isPreparing.value &&
        currentIndex.value == 0 &&
        loopCount.value == 0 &&
        remainingMs.value == currentDurationMs;
    _deadline = _now().add(Duration(milliseconds: remainingMs.value));
    _ticker?.cancel();
    _ticker = Timer.periodic(tickInterval, (_) => _tick());
    unawaited(WakelockPlus.enable());
    isRunning.value = true;
    if (isFreshStepZero) {
      _emitPulse(PulseKind.transition);
      _scheduleSpeech(
        VoicePhrases.activityStepStart(
          stepName: currentTimer.name,
          durationSeconds: currentTimer.durationInSeconds,
        ),
      );
    }
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  // Gene - Dec, 26, 2026: cancel any queued or active speech on pause
  // void pause() {
  //   remainingMs.value = math.max(0, remainingMsNow);
  //   _ticker?.cancel();
  //   _ticker = null;
  //   isRunning.value = false;
  //   unawaited(WakelockCoordinator.releaseIfIdle());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(_persistSession());
  // }
  void pause() {
    remainingMs.value = math.max(0, remainingMsNow);
    _ticker?.cancel();
    _ticker = null;
    _cancelPendingSpeech();
    isRunning.value = false;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    unawaited(_persistSession());
  }

  void toggle() => isRunning.value ? pause() : start();

  /// The +15s / -15s controls: stretch the running deadline, or the stored
  /// remainder when paused. Never drops below one second.
  // Gene - Nov, 16, 2026: Expand _prepDurationMs / _activeStepDurationMs when extending past original step duration so ring progress stays visible.
  // void addSeconds(int deltaSeconds) {
  //   final deltaMs = deltaSeconds * 1000;
  //   final deadline = _deadline;
  //   if (isRunning.value && deadline != null) {
  //     final extended = deadline.add(Duration(milliseconds: deltaMs));
  //     if (extended.isAfter(_now().add(const Duration(seconds: 1)))) {
  //       _deadline = extended;
  //     }
  //     remainingMs.value = math.max(0, remainingMsNow);
  //     unawaited(_syncBackgroundAlarms());
  //   } else {
  //     remainingMs.value = math.max(1000, remainingMs.value + deltaMs);
  //   }
  //   unawaited(_persistSession());
  // }
  // Gene - Dec, 21, 2026: clamp negative -15s adjustments to 1s and reset cue flags when stretched back
  void addSeconds(int deltaSeconds) {
    final deltaMs = deltaSeconds * 1000;
    final deadline = _deadline;
    if (isRunning.value && deadline != null) {
      final minDeadline = _now().add(const Duration(seconds: 1));
      final extended = deadline.add(Duration(milliseconds: deltaMs));
      _deadline = extended.isAfter(minDeadline) ? extended : minDeadline;
      remainingMs.value = math.max(1000, remainingMsNow);
      unawaited(_syncBackgroundAlarms());
    } else {
      remainingMs.value = math.max(1000, remainingMs.value + deltaMs);
    }
    if (isPreparing.value) {
      _prepDurationMs = math.max(_prepDurationMs, remainingMs.value);
    } else {
      _activeStepDurationMs = math.max(
        _activeStepDurationMs,
        remainingMs.value,
      );
    }
    if (remainingMs.value > 3000) {
      _lastHapticSecond = -1;
    }
    if (!isPreparing.value && remainingMs.value > currentDurationMs / 2) {
      _halfwayCuePlayed = false;
    }
    LiveSurfaceCoordinator().notifyDeadlineChanged();
    unawaited(_persistSession());
  }

  // Gene - Nov, 8, 2026: Added playCue flag to _tick, _finishPreparation, advance, and _complete so catching up backgrounded boundaries does not double-play in-app audio over OS notification sounds.
  // void _tick() {
  //   if (!isRunning.value) {
  //     return;
  //   }
  //   final remaining = _deadline!.difference(_now()).inMilliseconds;
  //
  //   if (remaining <= 0) {
  //     if (isPreparing.value) {
  //       // Gene - Nov, 7, 2026: Preserved original _finishPreparation() call without overshoot.
  //       // _finishPreparation();
  //       // Gene - Nov, 7, 2026: Pass overshootMs when preparation finishes so background elapsed time carries into the first step.
  //       _finishPreparation(overshootMs: -remaining);
  //     } else {
  //       // The last step of a non-looping routine ends the session, and
  //       // _complete() owns that cue — so only intermediate boundaries get a
  //       // step alarm here. Completion is announced from one place, which
  //       // also covers a catch-up that crosses several boundaries at once.
  //       final endsSession =
  //           currentIndex.value == timers.length - 1 &&
  //           !(loopEnabled.value && sequence.totalDuration > 0);
  //       if (!endsSession) {
  //         unawaited(
  //           _cuePlayer.playAlarm(
  //             currentTimer.alarmSound ?? AppSettings().defaultAlarmSound,
  //           ),
  //         );
  //       }
  //       advance(overshootMs: -remaining);
  //     }
  //     return;
  //   }
  //
  //   remainingMs.value = remaining;
  //
  //   final secondsLeft = (remaining / 1000).ceil();
  //   if (secondsLeft <= 3 && secondsLeft != _lastHapticSecond) {
  //     _lastHapticSecond = secondsLeft;
  //     if (AppSettings().vibrationEnabled) {
  //       unawaited(HapticFeedback.selectionClick());
  //     }
  //   }
  // }
  void _tick({bool playCue = true}) {
    if (!isRunning.value) {
      return;
    }
    final remaining = _deadline!.difference(_now()).inMilliseconds;

    if (remaining <= 0) {
      if (isPreparing.value) {
        // Gene - Nov, 7, 2026: Preserved original _finishPreparation() call without overshoot.
        // _finishPreparation();
        // Gene - Nov, 7, 2026: Pass overshootMs when preparation finishes so background elapsed time carries into the first step.
        _finishPreparation(overshootMs: -remaining, playCue: playCue);
      } else {
        // The last step of a non-looping routine ends the session, and
        // _complete() owns that cue — so only intermediate boundaries get a
        // step alarm here. Completion is announced from one place, which
        // also covers a catch-up that crosses several boundaries at once.
        final endsSession =
            currentIndex.value == timers.length - 1 &&
            !(_hasMoreRounds && _cycleMs > 0);
        if (!endsSession && playCue && !isMuted.value) {
          unawaited(
            _cuePlayer.playAlarm(
              currentTimer.alarmSound ?? AppSettings().defaultAlarmSound,
            ),
          );
        }
        advance(overshootMs: -remaining, playCue: playCue);
      }
      return;
    }

    remainingMs.value = remaining;

    if (!isPreparing.value &&
        !_halfwayCuePlayed &&
        currentDurationMs >= 10000 &&
        remaining <= currentDurationMs ~/ 2) {
      _halfwayCuePlayed = true;
      if (playCue && !isMuted.value && AppSettings().halfwayWarningEnabled) {
        unawaited(_cuePlayer.playHalfwayWarning());
        // Gene - Dec, 26, 2026: speak Halfway after the midpoint chime when voice coaching is on
        _scheduleSpeech('Halfway');
      }
    }

    final secondsLeft = (remaining / 1000).ceil();
    if (secondsLeft <= 3 && secondsLeft != _lastHapticSecond) {
      _lastHapticSecond = secondsLeft;
      if (playCue) {
        _emitPulse(PulseKind.countdown);
      }
      if (AppSettings().vibrationEnabled) {
        unawaited(HapticFeedback.selectionClick());
      }
      // Gene - Dec, 26, 2026: speak 3-2-1 instead of beeps when voice coaching is enabled
      // if (playCue && !isMuted.value && AppSettings().countdownBeepsEnabled) {
      //   unawaited(_cuePlayer.playCountdownTick());
      // }
      if (playCue && !isMuted.value && AppSettings().countdownBeepsEnabled) {
        if (isVoiceEnabled.value) {
          _scheduleSpeech('$secondsLeft', afterChime: false);
        } else {
          unawaited(_cuePlayer.playCountdownTick());
        }
      }
    }
  }

  // Gene - Nov, 06, 2026: Preserved original _finishPreparation and advance implementations.
  // void _finishPreparation() {
  //   isPreparing.value = false;
  //   currentIndex.value = 0;
  //   remainingMs.value = currentDurationMs;
  //   _lastHapticSecond = -1;
  //   unawaited(_cuePlayer.playStart());
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  // }
  //
  // /// Moves to the next step, carrying any overshoot so a backgrounded
  // /// routine catches up instead of drifting.
  // void advance({int overshootMs = 0}) {
  //   var index = currentIndex.value;
  //   var carry = overshootMs;
  //   var loops = loopCount.value;
  //
  //   final cycleMs = sequence.totalDuration * 1000;
  //   while (true) {
  //     if (index < timers.length - 1) {
  //       index++;
  //     } else if (loopEnabled.value && cycleMs > 0) {
  //       index = 0;
  //       loops++;
  //       if (carry >= cycleMs) {
  //         loops += carry ~/ cycleMs;
  //         carry %= cycleMs;
  //       }
  //     } else {
  //       _complete();
  //       return;
  //     }
  //
  //     final durationMs = timers[index].durationInSeconds * 1000;
  //     if (carry < durationMs) {
  //       currentIndex.value = index;
  //       loopCount.value = loops;
  //       remainingMs.value = durationMs - carry;
  //       break;
  //     }
  //     carry -= durationMs;
  //   }
  //
  //   _lastHapticSecond = -1;
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  // }

  // Gene - Nov, 06, 2026: Added _persistSession() call when preparation finishes or steps advance.
  // void _finishPreparation() {
  //   isPreparing.value = false;
  //   currentIndex.value = 0;
  //   remainingMs.value = currentDurationMs;
  //   _lastHapticSecond = -1;
  //   unawaited(_cuePlayer.playStart());
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }

  // Gene - Nov, 7, 2026: Updated _finishPreparation to carry overshootMs into step 0 (or subsequent steps) when preparation completes while backgrounded.
  // Gene - Nov, 8, 2026: Respect playCue flag when finishing preparation or catching up elapsed background steps.
  // void _finishPreparation({int overshootMs = 0}) {
  //   isPreparing.value = false;
  //   currentIndex.value = 0;
  //   _lastHapticSecond = -1;
  //   unawaited(_cuePlayer.playStart());
  //   final d0 = currentDurationMs;
  //   if (overshootMs <= 0) {
  //     remainingMs.value = d0;
  //   } else if (overshootMs < d0) {
  //     remainingMs.value = d0 - overshootMs;
  //   } else {
  //     advance(overshootMs: overshootMs - d0);
  //     return;
  //   }
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  // Gene - Nov, 16, 2026: Reset _activeStepDurationMs when transitioning out of preparation.
  // void _finishPreparation({int overshootMs = 0, bool playCue = true}) {
  //   isPreparing.value = false;
  //   currentIndex.value = 0;
  //   _lastHapticSecond = -1;
  //   // Gene - Nov, 8, 2026: Reset halfway cue flag when step 0 starts after preparation.
  //   _halfwayCuePlayed = false;
  //   final d0 = currentDurationMs;
  //   if (overshootMs <= 0) {
  //     if (playCue) {
  //       unawaited(_cuePlayer.playStart());
  //     }
  //     remainingMs.value = d0;
  //   } else if (overshootMs < d0) {
  //     if (playCue) {
  //       unawaited(_cuePlayer.playStart());
  //     }
  //     remainingMs.value = d0 - overshootMs;
  //   } else {
  //     advance(overshootMs: overshootMs - d0, playCue: playCue);
  //     return;
  //   }
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  void _finishPreparation({int overshootMs = 0, bool playCue = true}) {
    isPreparing.value = false;
    currentIndex.value = 0;
    _activeStepDurationMs = 0;
    _lastHapticSecond = -1;
    // Gene - Nov, 8, 2026: Reset halfway cue flag when step 0 starts after preparation.
    _halfwayCuePlayed = false;
    final d0 = currentDurationMs;
    if (overshootMs <= 0) {
      if (playCue && !isMuted.value) {
        unawaited(_cuePlayer.playStart());
      }
      remainingMs.value = d0;
    } else if (overshootMs < d0) {
      if (playCue && !isMuted.value) {
        unawaited(_cuePlayer.playStart());
      }
      remainingMs.value = d0 - overshootMs;
    } else {
      advance(overshootMs: overshootMs - d0, playCue: playCue);
      return;
    }
    // Gene - Dec, 26, 2026: announce step 0 and pulse when prep ends
    if (playCue) {
      _emitPulse(PulseKind.transition);
      _scheduleSpeech(
        VoicePhrases.activityStepStart(
          stepName: currentTimer.name,
          durationSeconds: currentTimer.durationInSeconds,
        ),
      );
    }
    _deadline = _now().add(Duration(milliseconds: remainingMs.value));
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  /// Moves to the next step, carrying any overshoot so a backgrounded
  /// routine catches up instead of drifting.
  // Gene - Nov, 8, 2026: Added playCue flag to advance and avoided redundant double _syncBackgroundAlarms in skipToNext.
  // void advance({int overshootMs = 0}) {
  //   var index = currentIndex.value;
  //   var carry = overshootMs;
  //   var loops = loopCount.value;
  //
  //   final cycleMs = sequence.totalDuration * 1000;
  //   while (true) {
  //     if (index < timers.length - 1) {
  //       index++;
  //     } else if (loopEnabled.value && cycleMs > 0) {
  //       index = 0;
  //       loops++;
  //       if (carry >= cycleMs) {
  //         loops += carry ~/ cycleMs;
  //         carry %= cycleMs;
  //       }
  //     } else {
  //       _complete();
  //       return;
  //     }
  //
  //     final durationMs = timers[index].durationInSeconds * 1000;
  //     if (carry < durationMs) {
  //       currentIndex.value = index;
  //       loopCount.value = loops;
  //       remainingMs.value = durationMs - carry;
  //       break;
  //     }
  //     carry -= durationMs;
  //   }
  //
  //   _lastHapticSecond = -1;
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  // Gene - Nov, 16, 2026: Reset _activeStepDurationMs when advancing to the next step.
  // void advance({int overshootMs = 0, bool playCue = true}) {
  //   var index = currentIndex.value;
  //   var carry = overshootMs;
  //   var loops = loopCount.value;
  //
  //   final cycleMs = sequence.totalDuration * 1000;
  //   while (true) {
  //     if (index < timers.length - 1) {
  //       index++;
  //     } else if (loopEnabled.value && cycleMs > 0) {
  //       index = 0;
  //       loops++;
  //       if (carry >= cycleMs) {
  //         loops += carry ~/ cycleMs;
  //         carry %= cycleMs;
  //       }
  //     } else {
  //       _complete(playCue: playCue);
  //       return;
  //     }
  //
  //     final durationMs = timers[index].durationInSeconds * 1000;
  //     if (carry < durationMs) {
  //       currentIndex.value = index;
  //       loopCount.value = loops;
  //       remainingMs.value = durationMs - carry;
  //       break;
  //     }
  //     carry -= durationMs;
  //   }
  //
  //   _lastHapticSecond = -1;
  //   // Gene - Nov, 8, 2026: Reset halfway cue flag when advancing to a new step.
  //   _halfwayCuePlayed = remainingMs.value <= currentDurationMs ~/ 2;
  //   _deadline = _now().add(Duration(milliseconds: remainingMs.value));
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  // Gene - Dec, 25, 2026: allow skipping alarm sync and save when restoreFromSnapshot is about to call start()
  // void advance({int overshootMs = 0, bool playCue = true}) {
  void advance({
    int overshootMs = 0,
    bool playCue = true,
    bool syncAlarms = true,
    bool persist = true,
  }) {
    var index = currentIndex.value;
    var carry = overshootMs;
    var loops = loopCount.value;
    _activeStepDurationMs = 0;

    final prevLoops = loopCount.value;
    // Gene - Dec, 26, 2026: support finite round rollover and overshoot clamping alongside infinite loop
    final cycleMs = _cycleMs;
    while (true) {
      if (index < timers.length - 1) {
        index++;
      } else if (loopEnabled.value && cycleMs > 0) {
        index = 0;
        loops++;
        if (carry >= cycleMs) {
          loops += carry ~/ cycleMs;
          carry %= cycleMs;
        }
      } else if (isFiniteRounds &&
          loops + 1 < targetRounds.value &&
          cycleMs > 0) {
        index = 0;
        loops++;
        if (carry >= cycleMs) {
          final extraRounds = carry ~/ cycleMs;
          if (loops + extraRounds >= targetRounds.value) {
            loopCount.value = targetRounds.value - 1;
            _complete(playCue: playCue);
            return;
          }
          loops += extraRounds;
          carry %= cycleMs;
        }
      } else {
        _complete(playCue: playCue);
        return;
      }

      final durationMs = timers[index].durationInSeconds * 1000;
      if (carry < durationMs) {
        currentIndex.value = index;
        loopCount.value = loops;
        remainingMs.value = durationMs - carry;
        break;
      }
      carry -= durationMs;
    }

    _lastHapticSecond = -1;
    // Gene - Nov, 8, 2026: Reset halfway cue flag when advancing to a new step.
    _halfwayCuePlayed = remainingMs.value <= currentDurationMs ~/ 2;
    // Gene - Dec, 26, 2026: announce the next step (and round rollover) with a visual pulse
    if (playCue) {
      _emitPulse(PulseKind.transition);
      _scheduleSpeech(
        VoicePhrases.activityStepStart(
          stepName: currentTimer.name,
          durationSeconds: currentTimer.durationInSeconds,
          roundNumber: loops > prevLoops ? loops + 1 : null,
          totalRounds:
              (loops > prevLoops && isFiniteRounds) ? targetRounds.value : null,
        ),
      );
    }
    _deadline = _now().add(Duration(milliseconds: remainingMs.value));
    if (syncAlarms) {
      unawaited(_syncBackgroundAlarms());
    }
    if (persist) {
      unawaited(_persistSession());
    }
  }

  // Gene - Nov, 8, 2026: Restart ticker cleanly in skipToNext when running without calling start() a second time after advance() already synced alarms.
  // void skipToNext() {
  //   if (isPreparing.value) {
  //     _finishPreparation();
  //     return;
  //   }
  //   if (currentIndex.value < timers.length - 1 || loopEnabled.value) {
  //     final wasRunning = isRunning.value;
  //     _ticker?.cancel();
  //     advance();
  //     if (wasRunning) {
  //       start();
  //     } else {
  //       _deadline = null;
  //       isRunning.value = false;
  //     }
  //   }
  // }
  // Gene - Nov, 22, 2026: Preserve paused state on skipToNext (prep & step) and persist goToPrevious when paused.
  // void skipToNext() {
  //   if (isPreparing.value) {
  //     _finishPreparation();
  //     return;
  //   }
  //   if (currentIndex.value < timers.length - 1 || loopEnabled.value) {
  //     final wasRunning = isRunning.value;
  //     _ticker?.cancel();
  //     _ticker = null;
  //     advance();
  //     if (wasRunning && !isCompleted.value) {
  //       _ticker = Timer.periodic(tickInterval, (_) => _tick());
  //       unawaited(WakelockPlus.enable());
  //       isRunning.value = true;
  //     } else if (!isCompleted.value) {
  //       _deadline = null;
  //       isRunning.value = false;
  //     }
  //   }
  // }
  //
  // // Gene - Nov, 16, 2026: Reset _activeStepDurationMs when navigating to the previous step.
  // // void goToPrevious() {
  // //   if (isPreparing.value || currentIndex.value == 0) {
  // //     return;
  // //   }
  // //   final wasRunning = isRunning.value;
  // //   _ticker?.cancel();
  // //   currentIndex.value -= 1;
  // //   remainingMs.value = currentDurationMs;
  // //   _lastHapticSecond = -1;
  // //   // Gene - Nov, 8, 2026: Reset halfway cue flag when going to previous step.
  // //   _halfwayCuePlayed = false;
  // //   isRunning.value = false;
  // //   if (wasRunning) {
  // //     start();
  // //   }
  // // }
  // void goToPrevious() {
  //   if (isPreparing.value || currentIndex.value == 0) {
  //     return;
  //   }
  //   final wasRunning = isRunning.value;
  //   _ticker?.cancel();
  //   currentIndex.value -= 1;
  //   _activeStepDurationMs = 0;
  //   remainingMs.value = currentDurationMs;
  //   _lastHapticSecond = -1;
  //   // Gene - Nov, 8, 2026: Reset halfway cue flag when going to previous step.
  //   _halfwayCuePlayed = false;
  //   isRunning.value = false;
  //   if (wasRunning) {
  //     start();
  //   }
  // }
  void skipToNext() {
    // Gene - Dec, 26, 2026: stop stale speech before skipping
    _cancelPendingSpeech();
    if (isPreparing.value) {
      if (!isRunning.value) {
        isPreparing.value = false;
        currentIndex.value = 0;
        _activeStepDurationMs = 0;
        remainingMs.value = currentDurationMs;
        _lastHapticSecond = -1;
        _halfwayCuePlayed = false;
        _deadline = null;
        unawaited(_scheduler.cancelAll());
        unawaited(_persistSession());
        return;
      }
      _finishPreparation();
      return;
    }
    if (currentIndex.value < timers.length - 1 ||
        loopEnabled.value ||
        isFiniteRounds) {
      final wasRunning = isRunning.value;
      _ticker?.cancel();
      _ticker = null;
      advance();
      if (wasRunning && !isCompleted.value) {
        _ticker = Timer.periodic(tickInterval, (_) => _tick());
        unawaited(WakelockPlus.enable());
        isRunning.value = true;
      } else if (!isCompleted.value) {
        _deadline = null;
        isRunning.value = false;
        unawaited(_scheduler.cancelAll());
        unawaited(_persistSession());
      }
    }
  }

  void goToPrevious() {
    if (isPreparing.value || currentIndex.value == 0) {
      return;
    }
    // Gene - Dec, 26, 2026: stop stale speech before stepping backward
    _cancelPendingSpeech();
    final wasRunning = isRunning.value;
    _ticker?.cancel();
    _ticker = null;
    currentIndex.value -= 1;
    _activeStepDurationMs = 0;
    remainingMs.value = currentDurationMs;
    _lastHapticSecond = -1;
    // Gene - Nov, 8, 2026: Reset halfway cue flag when going to previous step.
    _halfwayCuePlayed = false;
    isRunning.value = false;
    _deadline = null;
    if (wasRunning) {
      start();
    } else {
      unawaited(_persistSession());
    }
  }

  // Gene - Nov, 06, 2026: Preserved original _complete and reset implementations.
  // void _complete() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(_cuePlayer.playCompletion());
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isRunning.value = false;
  //   isCompleted.value = true;
  //   _logSessionCompletion();
  // }
  //
  // void reset() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isPreparing.value = sequence.preparationSeconds > 0;
  //   _prepDurationMs = sequence.preparationSeconds * 1000;
  //   currentIndex.value = 0;
  //   remainingMs.value = isPreparing.value ? _prepDurationMs : currentDurationMs;
  //   isRunning.value = false;
  //   isCompleted.value = false;
  //   loopCount.value = 0;
  //   _lastHapticSecond = -1;
  //   _deadline = null;
  // }

  // Gene - Nov, 06, 2026: Clear persisted active session on routine completion and reset.
  // Gene - Nov, 8, 2026: Added playCue flag to _complete so background completion catch-up does not double-play completion audio over the OS notification sound.
  // void _complete() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(_cuePlayer.playCompletion());
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isRunning.value = false;
  //   isCompleted.value = true;
  //   _logSessionCompletion();
  //   unawaited(_clearSession());
  // }
  // Gene - Nov, 22, 2026: Coordinate wakelock release via WakelockCoordinator on _complete & reset and persist loop state in toggleLoop.
  // void _complete({bool playCue = true}) {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   if (playCue) {
  //     unawaited(_cuePlayer.playCompletion());
  //   }
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isRunning.value = false;
  //   isCompleted.value = true;
  //   _logSessionCompletion();
  //   unawaited(_clearSession());
  // }
  void _complete({bool playCue = true}) {
    _ticker?.cancel();
    _ticker = null;
    if (playCue) {
      _emitPulse(PulseKind.completion);
      if (!isMuted.value) {
        unawaited(_cuePlayer.playCompletion());
        // Gene - Dec, 26, 2026: announce routine completion after the completion chime
        _scheduleSpeech(VoicePhrases.activityComplete(sequence.name));
      }
    }
    isRunning.value = false;
    isCompleted.value = true;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    _logSessionCompletion();
    unawaited(_clearSession());
  }

  // Gene - Nov, 16, 2026: Reset _activeStepDurationMs on reset and set it to durationMs on snooze.
  // void reset() {
  //   _ticker?.cancel();
  //   _ticker = null;
  //   unawaited(WakelockPlus.disable());
  //   unawaited(_scheduler.cancelAll());
  //   isPreparing.value = sequence.preparationSeconds > 0;
  //   _prepDurationMs = sequence.preparationSeconds * 1000;
  //   currentIndex.value = 0;
  //   remainingMs.value = isPreparing.value ? _prepDurationMs : currentDurationMs;
  //   isRunning.value = false;
  //   isCompleted.value = false;
  //   loopCount.value = 0;
  //   _lastHapticSecond = -1;
  //   // Gene - Nov, 8, 2026: Reset halfway cue flag on reset and add snooze() method to extend or re-arm completed timers.
  //   _halfwayCuePlayed = false;
  //   _deadline = null;
  //   unawaited(_clearSession());
  // }
  //
  // /// Re-arms a completed timer (or extends a running timer) by [duration]
  // /// and schedules the background OS notification for the snoozed deadline.
  // void snooze(Duration duration) {
  //   final durationMs = math.max(1000, duration.inMilliseconds);
  //   _ticker?.cancel();
  //   _ticker = null;
  //   isPreparing.value = false;
  //   isCompleted.value = false;
  //   currentIndex.value = timers.length - 1;
  //   remainingMs.value = durationMs;
  //   _lastHapticSecond = -1;
  //   _halfwayCuePlayed = true;
  //   start();
  // }
  void reset() {
    _ticker?.cancel();
    _ticker = null;
    // Gene - Dec, 26, 2026: stop queued or active speech on reset
    _cancelPendingSpeech();
    isRunning.value = false;
    isCompleted.value = false;
    unawaited(WakelockCoordinator.releaseIfIdle());
    unawaited(_scheduler.cancelAll());
    isPreparing.value = sequence.preparationSeconds > 0;
    _prepDurationMs = sequence.preparationSeconds * 1000;
    _activeStepDurationMs = 0;
    currentIndex.value = 0;
    remainingMs.value = isPreparing.value ? _prepDurationMs : currentDurationMs;
    loopCount.value = 0;
    _lastHapticSecond = -1;
    // Gene - Nov, 8, 2026: Reset halfway cue flag on reset and add snooze() method to extend or re-arm completed timers.
    _halfwayCuePlayed = false;
    _deadline = null;
    unawaited(_clearSession());
  }

  /// Re-arms a completed timer (or extends a running timer) by [duration]
  /// and schedules the background OS notification for the snoozed deadline.
  // Gene - Dec, 21, 2026: keep current step index when snoozing mid-routine
  void snooze(Duration duration) {
    final durationMs = math.max(1000, duration.inMilliseconds);
    final wasCompleted = isCompleted.value;
    _ticker?.cancel();
    _ticker = null;
    isPreparing.value = false;
    isCompleted.value = false;
    if (wasCompleted) {
      currentIndex.value = timers.length - 1;
    }
    _activeStepDurationMs = durationMs;
    remainingMs.value = durationMs;
    _lastHapticSecond = -1;
    _halfwayCuePlayed = true;
    start();
    LiveSurfaceCoordinator().notifyDeadlineChanged();
  }

  void toggleMute() {
    isMuted.value = !isMuted.value;
    // Gene - Dec, 26, 2026: stop speech immediately when muting
    if (isMuted.value) {
      _cancelPendingSpeech();
    }
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  /// The loop toggle is the routine's saved preference, not just a switch
  /// for this run.
  // Gene - Nov, 22, 2026: Persist active session snapshot when toggling loop so background restore keeps the updated loop preference.
  // void toggleLoop() {
  //   // Flip relative to the routine, not to the cached signal: the list
  //   // screen can change the routine while this session is minimized, and
  //   // toggling off a stale value would write the old setting back.
  //   final next = !sequence.defaultLoopEnabled;
  //   sequence.defaultLoopEnabled = next;
  //   loopEnabled.value = next;
  //   unawaited(_persistLoop());
  //   unawaited(_syncBackgroundAlarms());
  // }
  void toggleLoop() {
    // Flip relative to the routine, not to the cached signal: the list
    // screen can change the routine while this session is minimized, and
    // toggling off a stale value would write the old setting back.
    final next = !sequence.defaultLoopEnabled;
    sequence.defaultLoopEnabled = next;
    loopEnabled.value = next;
    unawaited(_persistLoop());
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  /// Re-reads the routine's saved preference. The session service calls this
  /// when a screen reopens an existing session, so the loop icon shows what
  /// the routine actually says.
  // Gene - Dec, 21, 2026: sync loop and edited steps into live session and avoid saving quick timers to routines
  // void refreshFromSequence({TimerSequence? updated}) {
  //   final source = updated ?? sequence;
  //   sequence.defaultLoopEnabled = source.defaultLoopEnabled;
  //   sequence.preparationSeconds = source.preparationSeconds;
  //   sequence.name = source.name;
  //   if (source.timers.isNotEmpty) {
  //     timers
  //       ..clear()
  //       ..addAll(source.timers);
  //     if (currentIndex.value >= timers.length) {
  //       currentIndex.value = timers.length - 1;
  //     }
  //     if (!isRunning.value && !isCompleted.value && !isPreparing.value) {
  //       remainingMs.value = currentDurationMs;
  //     }
  //   }
  //   loopEnabled.value = source.defaultLoopEnabled;
  //   unawaited(_syncBackgroundAlarms());
  //   unawaited(_persistSession());
  // }
  // Gene - Dec, 23, 2026: keep paused remaining time when reopening or editing unrelated fields
  void refreshFromSequence({TimerSequence? updated}) {
    final source = updated ?? sequence;
    final previousIndex = currentIndex.value;
    final previousTimerId =
        previousIndex < timers.length ? timers[previousIndex].id : null;
    final previousDurationSec =
        previousIndex < timers.length
            ? timers[previousIndex].durationInSeconds
            : null;
    sequence.defaultLoopEnabled = source.defaultLoopEnabled;
    sequence.preparationSeconds = source.preparationSeconds;
    sequence.name = source.name;
    if (source.timers.isNotEmpty) {
      timers
        ..clear()
        ..addAll(source.timers);
      if (currentIndex.value >= timers.length) {
        currentIndex.value = timers.length - 1;
      }
      final stepChanged =
          updated != null &&
          (currentIndex.value != previousIndex ||
              timers[currentIndex.value].id != previousTimerId ||
              timers[currentIndex.value].durationInSeconds !=
                  previousDurationSec);
      if (stepChanged &&
          !isRunning.value &&
          !isCompleted.value &&
          !isPreparing.value) {
        _activeStepDurationMs = 0;
        remainingMs.value = currentDurationMs;
      }
    }
    loopEnabled.value = source.defaultLoopEnabled;
    sequence.targetRounds = source.effectiveRounds;
    targetRounds.value = source.effectiveRounds;
    unawaited(_syncBackgroundAlarms());
    unawaited(_persistSession());
  }

  Future<void> _persistLoop() async {
    if (sequence.id.startsWith('quick-')) {
      return;
    }
    try {
      await _saveSequence(sequence);
    } catch (e) {
      // The toggle still applies to this run, but it will not be there next
      // time — and a silent failure here is exactly how "it didn't save"
      // goes unexplained.
      UiMessenger().showMessage(
        'Could not save the loop setting: $e',
        title: 'Not saved',
      );
    }
  }

  // Gene - Dec, 21, 2026: re-check state after awaiting ensurePermission so closed/paused sessions don't leave orphan alarms
  Future<void> _syncBackgroundAlarms() async {
    if (_isClosed || !isRunning.value || isCompleted.value) {
      await _scheduler.cancelAll();
      return;
    }
    await _scheduler.ensurePermission();
    if (_isClosed || !isRunning.value || isCompleted.value) {
      await _scheduler.cancelAll();
      return;
    }
    await _scheduler.schedule(pendingAlarms());
  }

  /// The boundaries still ahead, as wall-clock times. A looping routine only
  /// schedules the current pass; the list is refreshed whenever the session
  /// changes state, so the next lap is handed over when it begins.
  // Gene - Nov, 06, 2026: Preserved original pendingAlarms implementation.
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   var offsetMs = remainingMsNow;
  //   if (offsetMs <= 0) {
  //     return alarms;
  //   }
  //   final from = _now();
  //
  //   if (isPreparing.value) {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: 0,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: 'Get ready — starting ${timers.first.name}.',
  //         sound: _soundFor(0),
  //       ),
  //     );
  //     for (var i = 0; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: i + 1,
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //         ),
  //       );
  //     }
  //   } else {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: currentIndex.value,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: _bodyFor(currentIndex.value),
  //         sound: _soundFor(currentIndex.value),
  //         isCompletion: _endsSessionAt(currentIndex.value),
  //       ),
  //     );
  //     for (var i = currentIndex.value + 1; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: i + 1,
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //         ),
  //       );
  //     }
  //   }
  //   return alarms;
  // }

  // Gene - Nov, 06, 2026: Included payload with sequence id so background notifications navigate straight to the active routine on tap.
  // Gene - Nov, 8, 2026: Assigned stable step notification IDs (1..N offset by loopCount) so step 0 never collides with preparation notification ID 0.
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   var offsetMs = remainingMsNow;
  //   if (offsetMs <= 0) {
  //     return alarms;
  //   }
  //   final from = _now();
  //
  //   if (isPreparing.value) {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: 0,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: 'Get ready — starting ${timers.first.name}.',
  //         sound: _soundFor(0),
  //         payload: 'activity:${sequence.id}',
  //       ),
  //     );
  //     for (var i = 0; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: i + 1,
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //           payload: 'activity:${sequence.id}',
  //         ),
  //       );
  //     }
  //   } else {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: currentIndex.value,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: _bodyFor(currentIndex.value),
  //         sound: _soundFor(currentIndex.value),
  //         isCompletion: _endsSessionAt(currentIndex.value),
  //         payload: 'activity:${sequence.id}',
  //       ),
  //     );
  //     for (var i = currentIndex.value + 1; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: i + 1,
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //           payload: 'activity:${sequence.id}',
  //         ),
  //       );
  //     }
  //   }
  //   return alarms;
  // }
  // Gene - Nov, 15, 2026: Schedule upcoming loop laps (up to maxPendingPerSession) when loopEnabled is true so looping routines continue firing notifications in the background, and label loop-wrap notifications with the first step name.
  // int _alarmIdForStep(int stepIndex) =>
  //     ((loopCount.value * timers.length + stepIndex) %
  //         (LocalNotificationAlarmScheduler.idSpaceSize - 1)) +
  //     1;
  //
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   var offsetMs = remainingMsNow;
  //   if (offsetMs <= 0) {
  //     return alarms;
  //   }
  //   final from = _now();
  //
  //   if (isPreparing.value) {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: 0,
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: 'Get ready — starting ${timers.first.name}.',
  //         sound: _soundFor(0),
  //         payload: 'activity:${sequence.id}',
  //       ),
  //     );
  //     // Keep going past the countdown. The OS is the only thing running once
  //     // the phone is pocketed — Dart timers are suspended, so
  //     // _finishPreparation() never fires to hand over the rest. Stopping at
  //     // the prep alarm left a routine started and immediately pocketed
  //     // ringing exactly once and then silent for the whole session.
  //     for (var i = 0; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: _alarmIdForStep(i),
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //           payload: 'activity:${sequence.id}',
  //         ),
  //       );
  //     }
  //   } else {
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: _alarmIdForStep(currentIndex.value),
  //         at: from.add(Duration(milliseconds: offsetMs)),
  //         title: sequence.name,
  //         body: _bodyFor(currentIndex.value),
  //         sound: _soundFor(currentIndex.value),
  //         isCompletion: _endsSessionAt(currentIndex.value),
  //         payload: 'activity:${sequence.id}',
  //       ),
  //     );
  //     for (var i = currentIndex.value + 1; i < timers.length; i++) {
  //       offsetMs += timers[i].durationInSeconds * 1000;
  //       alarms.add(
  //         ScheduledAlarm(
  //           id: _alarmIdForStep(i),
  //           at: from.add(Duration(milliseconds: offsetMs)),
  //           title: sequence.name,
  //           body: _bodyFor(i),
  //           sound: _soundFor(i),
  //           isCompletion: _endsSessionAt(i),
  //           payload: 'activity:${sequence.id}',
  //         ),
  //       );
  //     }
  //   }
  //   return alarms;
  // }
  int _alarmIdForStep(int stepIndex, {int loopOffset = 0}) =>
      (((loopCount.value + loopOffset) * timers.length + stepIndex) %
          (LocalNotificationAlarmScheduler.idSpaceSize - 1)) +
      1;

  // Gene - Dec, 25, 2026: keep the final completion alarm in the last slot when a non-looping routine has more than 20 remaining steps
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   var offsetMs = remainingMsNow;
  //   if (offsetMs <= 0 || timers.isEmpty) {
  //     return alarms;
  //   }
  //   final from = _now();
  //   const maxPending = LocalNotificationAlarmScheduler.maxPendingPerSession;
  //   ...
  // }
  // Gene - Dec, 26, 2026: schedule upcoming alarms across finite rounds with completion reserved in the final slot
  List<ScheduledAlarm> pendingAlarms() {
    final alarms = <ScheduledAlarm>[];
    var offsetMs = remainingMsNow;
    if (offsetMs <= 0 || timers.isEmpty) {
      return alarms;
    }
    final from = _now();
    const maxPending = LocalNotificationAlarmScheduler.maxPendingPerSession;

    if (isFiniteRounds) {
      final totalRounds = targetRounds.value;
      final remainingRounds = math.max(1, totalRounds - loopCount.value);
      final firstPassSteps =
          isPreparing.value
              ? timers.length
              : (timers.length - currentIndex.value);
      final totalBoundaries =
          (isPreparing.value ? 1 : 0) +
          firstPassSteps +
          ((remainingRounds - 1) * timers.length);
      final needsFinalSlot = totalBoundaries > maxPending;
      final regularCap = needsFinalSlot ? maxPending - 1 : maxPending;

      if (isPreparing.value) {
        alarms.add(
          ScheduledAlarm(
            id: 0,
            at: from.add(Duration(milliseconds: offsetMs)),
            title: sequence.name,
            body: 'Get ready — starting ${timers.first.name}.',
            sound: _soundFor(0),
            payload: 'activity:${sequence.id}',
            muted: isMuted.value,
          ),
        );
      }

      for (var roundOffset = 0; roundOffset < remainingRounds; roundOffset++) {
        final roundNumber = loopCount.value + roundOffset + 1;
        final isFinalRound = roundNumber >= totalRounds;
        final startStep =
            (roundOffset == 0 && !isPreparing.value) ? currentIndex.value : 0;
        for (var i = startStep; i < timers.length; i++) {
          final isFirstLiveStep =
              roundOffset == 0 && !isPreparing.value && i == currentIndex.value;
          if (!isFirstLiveStep) {
            offsetMs += timers[i].durationInSeconds * 1000;
          }
          final isFinalStepOfRoutine = isFinalRound && i == timers.length - 1;
          final String body;
          if (isFinalStepOfRoutine) {
            body = 'Routine complete.';
          } else if (i < timers.length - 1) {
            body = 'Next: ${timers[i + 1].name}';
          } else {
            body =
                'Next: Round ${roundNumber + 1} of $totalRounds — ${timers.first.name}';
          }

          if (alarms.length < regularCap ||
              (needsFinalSlot && isFinalStepOfRoutine)) {
            alarms.add(
              ScheduledAlarm(
                id: _alarmIdForStep(i, loopOffset: roundOffset),
                at: from.add(Duration(milliseconds: offsetMs)),
                title: sequence.name,
                body: body,
                sound: _soundFor(i),
                isCompletion: isFinalStepOfRoutine,
                payload: 'activity:${sequence.id}',
                muted: isMuted.value,
              ),
            );
          }
        }
      }
      return alarms;
    }

    if (isPreparing.value) {
      final totalBoundaries = 1 + timers.length;
      final needsFinalSlot = !loopEnabled.value && totalBoundaries > maxPending;
      final regularCap = needsFinalSlot ? maxPending - 1 : maxPending;
      alarms.add(
        ScheduledAlarm(
          id: 0,
          at: from.add(Duration(milliseconds: offsetMs)),
          title: sequence.name,
          body: 'Get ready — starting ${timers.first.name}.',
          sound: _soundFor(0),
          payload: 'activity:${sequence.id}',
          muted: isMuted.value,
        ),
      );
      for (var i = 0; i < timers.length; i++) {
        offsetMs += timers[i].durationInSeconds * 1000;
        if (alarms.length < regularCap) {
          alarms.add(
            ScheduledAlarm(
              id: _alarmIdForStep(i),
              at: from.add(Duration(milliseconds: offsetMs)),
              title: sequence.name,
              body: _bodyFor(i),
              sound: _soundFor(i),
              isCompletion: _endsSessionAt(i),
              payload: 'activity:${sequence.id}',
              muted: isMuted.value,
            ),
          );
        } else if (needsFinalSlot && i == timers.length - 1) {
          alarms.add(
            ScheduledAlarm(
              id: _alarmIdForStep(i),
              at: from.add(Duration(milliseconds: offsetMs)),
              title: sequence.name,
              body: _bodyFor(i),
              sound: _soundFor(i),
              isCompletion: true,
              payload: 'activity:${sequence.id}',
              muted: isMuted.value,
            ),
          );
        }
      }
    } else {
      final totalBoundaries = timers.length - currentIndex.value;
      final needsFinalSlot = !loopEnabled.value && totalBoundaries > maxPending;
      final regularCap = needsFinalSlot ? maxPending - 1 : maxPending;
      alarms.add(
        ScheduledAlarm(
          id: _alarmIdForStep(currentIndex.value),
          at: from.add(Duration(milliseconds: offsetMs)),
          title: sequence.name,
          body: _bodyFor(currentIndex.value),
          sound: _soundFor(currentIndex.value),
          isCompletion: _endsSessionAt(currentIndex.value),
          payload: 'activity:${sequence.id}',
          muted: isMuted.value,
        ),
      );
      for (var i = currentIndex.value + 1; i < timers.length; i++) {
        offsetMs += timers[i].durationInSeconds * 1000;
        if (alarms.length < regularCap) {
          alarms.add(
            ScheduledAlarm(
              id: _alarmIdForStep(i),
              at: from.add(Duration(milliseconds: offsetMs)),
              title: sequence.name,
              body: _bodyFor(i),
              sound: _soundFor(i),
              isCompletion: _endsSessionAt(i),
              payload: 'activity:${sequence.id}',
              muted: isMuted.value,
            ),
          );
        } else if (needsFinalSlot && i == timers.length - 1) {
          alarms.add(
            ScheduledAlarm(
              id: _alarmIdForStep(i),
              at: from.add(Duration(milliseconds: offsetMs)),
              title: sequence.name,
              body: _bodyFor(i),
              sound: _soundFor(i),
              isCompletion: true,
              payload: 'activity:${sequence.id}',
              muted: isMuted.value,
            ),
          );
        }
      }
    }

    if (loopEnabled.value && _cycleMs > 0) {
      var loopOffset = 1;
      while (alarms.length < maxPending) {
        for (var i = 0; i < timers.length && alarms.length < maxPending; i++) {
          offsetMs += timers[i].durationInSeconds * 1000;
          alarms.add(
            ScheduledAlarm(
              id: _alarmIdForStep(i, loopOffset: loopOffset),
              at: from.add(Duration(milliseconds: offsetMs)),
              title: sequence.name,
              body: _bodyFor(i),
              sound: _soundFor(i),
              isCompletion: _endsSessionAt(i),
              payload: 'activity:${sequence.id}',
              muted: isMuted.value,
            ),
          );
        }
        loopOffset++;
      }
    }
    return alarms;
  }

  /// The cue that marks the end of step [index] — its own sound when it has
  /// one, the app default otherwise.
  AlarmSound _soundFor(int index) =>
      timers[index].alarmSound ?? AppSettings().defaultAlarmSound;

  bool _endsSessionAt(int index) =>
      index >= timers.length - 1 && !loopEnabled.value;

  // Gene - Nov, 15, 2026: Preserve original _bodyFor and announce loop restart step when loopEnabled is true.
  // String _bodyFor(int finishedIndex) =>
  //     finishedIndex >= timers.length - 1
  //         ? 'Routine complete.'
  //         : 'Next: ${timers[finishedIndex + 1].name}';
  String _bodyFor(int finishedIndex) {
    if (finishedIndex < timers.length - 1) {
      return 'Next: ${timers[finishedIndex + 1].name}';
    }
    return loopEnabled.value
        ? 'Next: ${timers.first.name}'
        : 'Routine complete.';
  }

  void _logSessionCompletion() {
    try {
      // Gene - Dec, 21, 2026: guard async history failures so completion never leaks unhandled errors
      unawaited(
        _logHistory(
          SessionHistory(
            title: sequence.name,
            // Gene - Dec, 23, 2026: log duration from live timers list instead of stale sequence.totalDuration
            // totalDurationInSeconds:
            //     sequence.totalDuration * (loopCount.value + 1),
            totalDurationInSeconds: math.max(
              1,
              (_cycleMs ~/ 1000) * (loopCount.value + 1),
            ),
            itemCount: timers.length,
            loopCount: loopCount.value,
            sessionType: 'activity',
            category: sequence.category,
          ),
        ).catchError((_) {}),
      );
    } catch (_) {
      // History is a nicety; a logging failure must not kill the session.
    }
  }

  // Gene - Nov, 06, 2026: Preserved original onClose implementation.
  // void onClose() {
  //   _ticker?.cancel();
  //   unawaited(_cuePlayer.dispose());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(WakelockPlus.disable());
  // }

  // Gene - Nov, 22, 2026: Release wakelock via WakelockCoordinator on close, restore expanded activeStepDurationMs/prepDurationMs, and initialize _halfwayCuePlayed cleanly so restored mid-step routines do not replay halfway chimes.
  // void onClose() {
  //   _ticker?.cancel();
  //   unawaited(_cuePlayer.dispose());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(WakelockPlus.disable());
  // }
  void onClose() {
    _isClosed = true;
    _ticker?.cancel();
    // Gene - Dec, 26, 2026: stop and dispose voice coach on close
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    isRunning.value = false;
    unawaited(_cuePlayer.dispose());
    unawaited(_voiceCoach.dispose());
    unawaited(_scheduler.cancelAll());
    unawaited(WakelockCoordinator.releaseIfIdle());
  }

  void restoreFromSnapshot({
    required int initialIndex,
    required bool wasPreparing,
    required bool wasRunning,
    required int savedRemainingMs,
    required int? deadlineMs,
    required bool savedLoopEnabled,
    required int savedLoopCount,
    int? savedActiveStepDurationMs,
    int? savedPrepDurationMs,
    bool savedIsMuted = false,
    bool? savedIsVoiceEnabled,
    int? savedTargetRounds,
  }) {
    loopEnabled.value = savedLoopEnabled;
    loopCount.value = savedLoopCount;
    targetRounds.value = (savedTargetRounds ?? sequence.effectiveRounds).clamp(
      1,
      99,
    );
    isMuted.value = savedIsMuted;
    if (savedIsVoiceEnabled != null) {
      isVoiceEnabled.value = savedIsVoiceEnabled;
    }
    _prepDurationMs = math.max(
      sequence.preparationSeconds * 1000,
      savedPrepDurationMs ?? 0,
    );
    _activeStepDurationMs = savedActiveStepDurationMs ?? 0;

    if (!wasRunning) {
      isPreparing.value = wasPreparing;
      currentIndex.value = initialIndex.clamp(0, timers.length - 1);
      remainingMs.value = savedRemainingMs;
      if (!wasPreparing) {
        _activeStepDurationMs = math.max(
          _activeStepDurationMs,
          savedRemainingMs,
        );
      } else {
        _prepDurationMs = math.max(_prepDurationMs, savedRemainingMs);
      }
      _halfwayCuePlayed =
          !wasPreparing && remainingMs.value <= currentDurationMs ~/ 2;
      isRunning.value = false;
      isCompleted.value = false;
      return;
    }

    final now = _now();
    final deadline =
        deadlineMs != null
            ? DateTime.fromMillisecondsSinceEpoch(deadlineMs)
            : now.add(Duration(milliseconds: savedRemainingMs));

    final diffMs = deadline.difference(now).inMilliseconds;

    if (diffMs > 0) {
      // The current step is still in progress.
      isPreparing.value = wasPreparing;
      currentIndex.value = initialIndex.clamp(0, timers.length - 1);
      remainingMs.value = diffMs;
      if (!wasPreparing) {
        _activeStepDurationMs = math.max(_activeStepDurationMs, diffMs);
      } else {
        _prepDurationMs = math.max(_prepDurationMs, diffMs);
      }
      _halfwayCuePlayed =
          !wasPreparing && remainingMs.value <= currentDurationMs ~/ 2;
      start(announce: false);
      return;
    }

    // Step has elapsed while app was suspended/killed.
    final overshootMs = -diffMs;
    if (wasPreparing) {
      isPreparing.value = false;
      currentIndex.value = 0;
      _activeStepDurationMs = 0;
      final d0 = timers[0].durationInSeconds * 1000;
      if (overshootMs < d0) {
        remainingMs.value = d0 - overshootMs;
        _halfwayCuePlayed = remainingMs.value <= currentDurationMs ~/ 2;
        start(announce: false);
        return;
      }
      // Gene - Dec, 25, 2026: skip redundant alarm sync and save here because start() runs right below
      // advance(overshootMs: overshootMs - d0, playCue: false);
      advance(
        overshootMs: overshootMs - d0,
        playCue: false,
        syncAlarms: false,
        persist: false,
      );
    } else {
      currentIndex.value = initialIndex.clamp(0, timers.length - 1);
      // advance(overshootMs: overshootMs, playCue: false);
      advance(
        overshootMs: overshootMs,
        playCue: false,
        syncAlarms: false,
        persist: false,
      );
    }

    if (!isCompleted.value) {
      _halfwayCuePlayed = remainingMs.value <= currentDurationMs ~/ 2;
      start(announce: false);
    }
  }
}
