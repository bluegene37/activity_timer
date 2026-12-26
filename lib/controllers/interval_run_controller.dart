import 'dart:async';
// Gene - Nov, 16, 2026: Import dart:math for segment duration clamping in IntervalRunController.
import 'dart:math' as math;

// Gene - Dec, 21, 2026: import DateTimeComponents for recurring point-in-time OS alarms
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show DateTimeComponents;
import 'package:signals/signals_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../components/visual_pulse_overlay.dart';
import '../models/interval_timer.dart';
import '../models/session_history.dart';
import '../models/settings.dart';
import '../services/alarm_scheduler.dart';
import '../services/cue_player.dart';
import '../services/database_service.dart';
// Gene - Nov, 14, 2026: Added IntervalSessionService import to disarm interval timers on schedule completion and re-arm on reset/snooze.
import '../services/interval_session_service.dart';
// Gene - Dec, 26, 2026: notify OS live surfaces when snooze shifts next alarm
import '../services/live_surface_service.dart';
// Gene - Dec, 26, 2026: adopt shared SessionTicker, PulseCueEmitter, and SafeHistoryLogger
import '../services/timer_engine_primitives.dart';
// Gene - Dec, 26, 2026: import VoiceCoach for offline spoken interval announcements
import '../services/voice_coach.dart';
// Gene - Nov, 22, 2026: Use WakelockCoordinator so ending/pausing one session does not drop wakelock for other active sessions.
import '../services/wakelock_coordinator.dart';

/// Runs an interval timer on the wall clock, decoupled from any screen.
///
/// This is the engine that used to live inside `IntervalTimerScreen`:
/// normalizing the start/end window to today, ticking once a second, sounding
/// a cue at every alarm boundary, and logging the session when the last alarm
/// fires. Owning it here (via `IntervalSessionService`) lets the screen be
/// popped — minimized — without stopping the schedule.
class IntervalRunController {
  // Gene - Dec, 26, 2026: inject optional VoiceCoach for offline spoken interval cues
  // IntervalRunController({
  //   required this.timer,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  //   Future<void> Function(SessionHistory)? historyLogger,
  //   this.tickInterval = const Duration(seconds: 1),
  // }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
  IntervalRunController({
    required this.timer,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    VoiceCoach? voiceCoach,
    DateTime Function()? clock,
    Future<void> Function(SessionHistory)? historyLogger,
    this.tickInterval = const Duration(seconds: 1),
  }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
       _voiceCoach = voiceCoach ?? PlatformVoiceCoach(),
       _scheduler =
           scheduler ??
           LocalNotificationAlarmScheduler(
             idBase: LocalNotificationAlarmScheduler.intervalIdBase,
           ),
       _now = clock ?? DateTime.now,
       _logHistory =
           historyLogger ??
           ((history) => DatabaseService().logSessionHistory(history));

  final IntervalTimer timer;
  final Duration tickInterval;

  final CuePlayer _cuePlayer;
  final AlarmScheduler _scheduler;
  // Gene - Dec, 26, 2026: offline voice coach collaborator
  final VoiceCoach _voiceCoach;
  final DateTime Function() _now;
  final Future<void> Function(SessionHistory) _logHistory;
  late final SafeHistoryLogger _safeHistory = SafeHistoryLogger(_logHistory);

  late final currentTime = signal(_now());
  late final nextAlarmTime = signal(_now());
  // Gene - Nov, 16, 2026: Track start timestamp of the active countdown segment so progress scales accurately over 1h+ intervals and point-in-time alerts.
  late final segmentStartTime = signal(_now());
  final currentAlarmIndex = signal(0);
  final isRunning = signal(true);
  final isCompleted = signal(false);
  // Gene - Dec, 21, 2026: per-session mute toggle, close guard, snooze-only mode, and paused display clock
  final isMuted = signal(false);
  // Gene - Dec, 23, 2026: freeze countdown at pause time while the wall clock keeps ticking
  final pausedAt = signal<DateTime?>(null);
  // Gene - Dec, 26, 2026: per-session voice toggle and shared PulseCueEmitter
  final isVoiceEnabled = signal<bool>(AppSettings().voiceCoachingEnabled);
  final _pulseEmitter = PulseCueEmitter();
  // final pulseCue = signal<PulseCue?>(null);
  Signal<PulseCue?> get pulseCue => _pulseEmitter.cue;

  /// Today's full alarm schedule, computed once per (re)initialization.
  List<DateTime> allAlarmTimes = const [];

  // Timer? _ticker;
  // Timer? _clockTicker;
  final _ticker = SessionTicker();
  final _clockTicker = SessionTicker();
  Timer? _speechDelayTimer;
  // int _pulseSeq = 0;
  bool _isClosed = false;
  bool _isSnoozeOnly = false;
  bool _hasCustomSnooze = false;

  // void _emitPulse(PulseKind kind) {
  //   pulseCue.value = PulseCue(id: ++_pulseSeq, kind: kind);
  // }
  void _emitPulse(PulseKind kind) => _pulseEmitter.emit(kind);

  void _cancelPendingSpeech() {
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    unawaited(_voiceCoach.stop());
  }

  void _scheduleSpeech(String text) {
    _speechDelayTimer?.cancel();
    _speechDelayTimer = null;
    if (_isClosed || isMuted.value || !isVoiceEnabled.value) {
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
    _persistSessionIfActive();
  }

  bool get isClosed => _isClosed;

  bool get isRecurring => timer.activeDays.isNotEmpty;

  DateTime get countdownReferenceTime =>
      (!isRunning.value && pausedAt.value != null)
          ? pausedAt.value!
          : currentTime.value;

  // Gene - Dec, 23, 2026: measure remaining time and progress from countdownReferenceTime when paused
  // Duration get untilNextAlarm {
  //   final difference = nextAlarmTime.value.difference(currentTime.value);
  //   return difference.isNegative ? Duration.zero : difference;
  // }
  Duration get untilNextAlarm {
    final difference = nextAlarmTime.value.difference(countdownReferenceTime);
    return difference.isNegative ? Duration.zero : difference;
  }

  // Gene - Nov, 16, 2026: Expose current segment duration and clamped 0..1 progress for outer ring rendering.
  int get currentSegmentDurationMs => math.max(
    0,
    nextAlarmTime.value.difference(segmentStartTime.value).inMilliseconds,
  );

  // double get currentSegmentProgress {
  //   if (isCompleted.value) return 1.0;
  //   final totalMs = currentSegmentDurationMs;
  //   if (totalMs <= 0) return 0.0;
  //   final remainingMs =
  //       nextAlarmTime.value.difference(currentTime.value).inMilliseconds;
  //   return (1.0 - (remainingMs / totalMs)).clamp(0.0, 1.0);
  // }
  double get currentSegmentProgress {
    if (isCompleted.value) return 1.0;
    final totalMs = currentSegmentDurationMs;
    if (totalMs <= 0) return 0.0;
    final remainingMs = math.max(
      0,
      nextAlarmTime.value.difference(countdownReferenceTime).inMilliseconds,
    );
    return (1.0 - (remainingMs / totalMs)).clamp(0.0, 1.0);
  }

  void onInit() {
    _initialize();
    _startTicker();
    unawaited(_syncBackgroundAlarms());
  }

  // Gene - Nov, 22, 2026: Expose full interval snapshot serialization/restoration (preserving paused state, snooze alarms, and finished single-day windows) and active-session rescheduling.
  Future<void> rescheduleBackgroundAlarms() => _syncBackgroundAlarms();

  Map<String, dynamic> toSnapshot() => {
    'timerId': timer.id,
    'timerJson': timer.toJson(),
    'startedAtMs': _now().millisecondsSinceEpoch,
    'isRunning': isRunning.value,
    'isCompleted': isCompleted.value,
    'currentAlarmIndex': currentAlarmIndex.value,
    'allAlarmTimesMs':
        allAlarmTimes.map((t) => t.millisecondsSinceEpoch).toList(),
    'nextAlarmTimeMs': nextAlarmTime.value.millisecondsSinceEpoch,
    'segmentStartTimeMs': segmentStartTime.value.millisecondsSinceEpoch,
    'isMuted': isMuted.value,
    // Gene - Dec, 26, 2026: persist per-session voice coaching flag
    'isVoiceEnabled': isVoiceEnabled.value,
    'isSnoozeOnly': _isSnoozeOnly,
    'hasCustomSnooze': _hasCustomSnooze,
    // Gene - Dec, 23, 2026: save pause timestamp so a killed app keeps the frozen countdown
    'pausedAtMs': pausedAt.value?.millisecondsSinceEpoch,
  };

  void restoreFromSnapshot(
    Map<String, dynamic> data, {
    bool syncAlarms = true,
  }) {
    isMuted.value = data['isMuted'] as bool? ?? false;
    final savedVoice = data['isVoiceEnabled'] as bool?;
    if (savedVoice != null) {
      isVoiceEnabled.value = savedVoice;
    }
    _isSnoozeOnly = data['isSnoozeOnly'] as bool? ?? false;
    _hasCustomSnooze = data['hasCustomSnooze'] as bool? ?? false;
    final rawAlarms = data['allAlarmTimesMs'];
    if (rawAlarms is List && rawAlarms.isNotEmpty) {
      allAlarmTimes =
          rawAlarms
              .map(
                (e) => DateTime.fromMillisecondsSinceEpoch((e as num).toInt()),
              )
              .toList();
      final now = _now();
      currentTime.value = now;
      final savedIdx = (data['currentAlarmIndex'] as num?)?.toInt() ?? 0;
      currentAlarmIndex.value = savedIdx.clamp(0, allAlarmTimes.length - 1);
      final savedNextMs = (data['nextAlarmTimeMs'] as num?)?.toInt();
      nextAlarmTime.value =
          savedNextMs != null
              ? DateTime.fromMillisecondsSinceEpoch(savedNextMs)
              : allAlarmTimes[currentAlarmIndex.value];
      final savedSegMs = (data['segmentStartTimeMs'] as num?)?.toInt();
      segmentStartTime.value =
          savedSegMs != null
              ? DateTime.fromMillisecondsSinceEpoch(savedSegMs)
              : (currentAlarmIndex.value > 0
                  ? allAlarmTimes[currentAlarmIndex.value - 1]
                  : now);
      final wasRunning = data['isRunning'] as bool? ?? true;
      isCompleted.value = false;
      if (!wasRunning) {
        // Gene - Dec, 23, 2026: restore pausedAt timestamp when resuming a paused snapshot
        final savedPausedMs = (data['pausedAtMs'] as num?)?.toInt();
        pausedAt.value =
            savedPausedMs != null
                ? DateTime.fromMillisecondsSinceEpoch(savedPausedMs)
                : now;
        isRunning.value = false;
        _startClockTicker();
        if (syncAlarms) {
          unawaited(_scheduler.cancelAll());
        }
        unawaited(WakelockCoordinator.releaseIfIdle());
        return;
      }
      pausedAt.value = null;
      isRunning.value = true;
      _tick(playCue: false, syncAlarms: syncAlarms);
      if (!isCompleted.value) {
        _startTicker();
        if (syncAlarms) {
          unawaited(_syncBackgroundAlarms());
        }
      }
      return;
    }
    onInit();
  }

  void _persistSessionIfActive() {
    if (identical(IntervalSessionService().active.value, this)) {
      unawaited(IntervalSessionService().persistActiveSession());
    }
  }

  /// Hands every future alarm to the OS so a locked phone still rings, and
  /// withdraws them the moment the session stops being live.
  // Gene - Dec, 21, 2026: re-check state after ensurePermission so closed/paused sessions don't leave orphan alarms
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

  // Gene - Dec, 21, 2026: pure schedule builder shared with background multi-armed alert syncing
  static List<ScheduledAlarm> buildPendingAlarmsForTimer(
    IntervalTimer timer,
    DateTime now, {
    int maxPending = LocalNotificationAlarmScheduler.maxPendingPerSession,
    bool muted = false,
  }) {
    final alarms = <ScheduledAlarm>[];
    final sortedDays = timer.activeDays.toSet().toList()..sort();

    // Recurring point-in-time uses native OS repeating calendar triggers (1-7 slots forever).
    if (timer.isPointInTime && sortedDays.isNotEmpty) {
      if (sortedDays.length == 7) {
        var next = DateTime(
          now.year,
          now.month,
          now.day,
          timer.startTime.hour,
          timer.startTime.minute,
          timer.startTime.second,
        );
        if (!next.isAfter(now)) {
          next = next.add(const Duration(days: 1));
        }
        alarms.add(
          ScheduledAlarm(
            id: 0,
            at: next,
            title: timer.name,
            body: 'Scheduled alert',
            sound: timer.alarmSound,
            isCompletion: false,
            payload: 'interval:${timer.id}',
            muted: muted,
            matchDateTimeComponents: DateTimeComponents.time,
          ),
        );
        return alarms;
      }
      for (final weekday in sortedDays) {
        var next = DateTime(
          now.year,
          now.month,
          now.day,
          timer.startTime.hour,
          timer.startTime.minute,
          timer.startTime.second,
        );
        final diff = (weekday - next.weekday + 7) % 7;
        next = next.add(Duration(days: diff));
        if (!next.isAfter(now)) {
          next = next.add(const Duration(days: 7));
        }
        alarms.add(
          ScheduledAlarm(
            id: weekday,
            at: next,
            title: timer.name,
            body: 'Scheduled alert',
            sound: timer.alarmSound,
            isCompletion: false,
            payload: 'interval:${timer.id}',
            muted: muted,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          ),
        );
      }
      return alarms;
    }

    final window = _computeNextWindow(timer, now);
    final times = List<DateTime>.from(window.getAllAlarmTimes());
    final futureTimes = <DateTime>[
      for (final t in times)
        if (t.isAfter(now)) t,
    ];
    if (sortedDays.isNotEmpty && !timer.isPointInTime) {
      var cursorDay = DateTime(
        window.startTime.year,
        window.startTime.month,
        window.startTime.day,
      ).add(const Duration(days: 1));
      for (var d = 0; d < 14 && futureTimes.length < maxPending; d++) {
        if (timer.matchesWeekday(cursorDay.weekday)) {
          final nextWindow = _windowOnDate(timer, cursorDay);
          futureTimes.addAll(nextWindow.getAllAlarmTimes());
        }
        cursorDay = cursorDay.add(const Duration(days: 1));
      }
    }
    final limit = math.min(futureTimes.length, maxPending);
    for (var i = 0; i < limit; i++) {
      final isLastOneTime = sortedDays.isEmpty && i == futureTimes.length - 1;
      alarms.add(
        ScheduledAlarm(
          id: i % LocalNotificationAlarmScheduler.idSpaceSize,
          at: futureTimes[i],
          title: timer.name,
          body:
              isLastOneTime
                  ? 'Final alarm — the schedule is complete.'
                  : 'Alarm ${i + 1} of ${futureTimes.length}',
          sound: timer.alarmSound,
          isCompletion: isLastOneTime,
          payload: 'interval:${timer.id}',
          muted: muted,
        ),
      );
    }
    return alarms;
  }

  static IntervalTimer _windowOnDate(IntervalTimer timer, DateTime date) {
    final start = DateTime(
      date.year,
      date.month,
      date.day,
      timer.startTime.hour,
      timer.startTime.minute,
      timer.startTime.second,
    );
    var end =
        timer.isPointInTime
            ? start
            : DateTime(
              date.year,
              date.month,
              date.day,
              timer.endTime.hour,
              timer.endTime.minute,
              timer.endTime.second,
            );
    if (!timer.isPointInTime && end.isBefore(start)) {
      end = end.add(const Duration(days: 1));
    }
    return IntervalTimer(
      id: timer.id,
      name: timer.name,
      startTime: start,
      endTime: end,
      intervalValue: timer.intervalValue,
      intervalType: timer.intervalType,
      isPointInTime: timer.isPointInTime,
      activeDays: timer.activeDays,
      alarmSoundName: timer.alarmSoundName,
    );
  }

  static IntervalTimer _computeNextWindow(IntervalTimer timer, DateTime now) {
    // Check yesterday's overnight window first so 22:00-06:00 opened at 01:00 stays in tonight's run.
    if (!timer.isPointInTime) {
      final todayStartClock =
          timer.startTime.hour * 3600 +
          timer.startTime.minute * 60 +
          timer.startTime.second;
      final todayEndClock =
          timer.endTime.hour * 3600 +
          timer.endTime.minute * 60 +
          timer.endTime.second;
      if (todayEndClock < todayStartClock) {
        final yesterday = now.subtract(const Duration(days: 1));
        if (timer.matchesWeekday(yesterday.weekday)) {
          final overnight = _windowOnDate(timer, yesterday);
          if (!now.isAfter(overnight.endTime)) {
            return overnight;
          }
        }
      }
    }

    var candidate = _windowOnDate(timer, now);
    if (now.isAfter(candidate.endTime)) {
      candidate = _windowOnDate(timer, now.add(const Duration(days: 1)));
    }
    var daysChecked = 0;
    while (daysChecked < 7 &&
        !timer.matchesWeekday(candidate.startTime.weekday)) {
      candidate = _windowOnDate(
        timer,
        candidate.startTime.add(const Duration(days: 1)),
      );
      daysChecked++;
    }
    return candidate;
  }

  // Gene - Dec, 21, 2026: support recurring OS triggers, future-day rollover alarms, and per-session mute
  // List<ScheduledAlarm> pendingAlarms() {
  //   if (_isSnoozeOnly) {
  //     if (allAlarmTimes.isEmpty) {
  //       return const <ScheduledAlarm>[];
  //     }
  //     return <ScheduledAlarm>[
  //       ScheduledAlarm(
  //         id: 0,
  //         at: allAlarmTimes.last,
  //         title: timer.name,
  //         body: 'Snooze finished.',
  //         sound: timer.alarmSound,
  //         isCompletion: true,
  //         payload: 'interval:${timer.id}',
  //         muted: isMuted.value,
  //       ),
  //     ];
  //   }
  //
  //   if (timer.isPointInTime && isRecurring && !_hasCustomSnooze) {
  //     return buildPendingAlarmsForTimer(
  //       timer,
  //       _now(),
  //       maxPending: LocalNotificationAlarmScheduler.maxPendingPerSession,
  //       muted: isMuted.value,
  //     );
  //   }
  // Gene - Dec, 25, 2026: keep repeating OS alarms scheduled when snoozing a recurring alert
  List<ScheduledAlarm> pendingAlarms() {
    if (_isSnoozeOnly) {
      if (allAlarmTimes.isEmpty) {
        return const <ScheduledAlarm>[];
      }
      if (!isRecurring) {
        return <ScheduledAlarm>[
          ScheduledAlarm(
            id: 0,
            at: allAlarmTimes.last,
            title: timer.name,
            body: 'Snooze finished.',
            sound: timer.alarmSound,
            isCompletion: true,
            payload: 'interval:${timer.id}',
            muted: isMuted.value,
          ),
        ];
      }
      final snoozeId = IntervalSessionService.slotSize - 1;
      return <ScheduledAlarm>[
        ScheduledAlarm(
          id: snoozeId,
          at: allAlarmTimes.last,
          title: timer.name,
          body: 'Snooze finished.',
          sound: timer.alarmSound,
          isCompletion: false,
          payload: 'interval:${timer.id}',
          muted: isMuted.value,
        ),
        ...buildPendingAlarmsForTimer(
          timer,
          _now(),
          maxPending: IntervalSessionService.slotSize - 1,
          muted: isMuted.value,
        ),
      ];
    }

    if (timer.isPointInTime && isRecurring) {
      final now = _now();
      final repeating = buildPendingAlarmsForTimer(
        timer,
        now,
        maxPending: IntervalSessionService.slotSize - 5,
        muted: isMuted.value,
      );
      if (!_hasCustomSnooze) {
        return repeating;
      }
      final customSnoozes = <ScheduledAlarm>[];
      var nextSnoozeId = IntervalSessionService.slotSize - 1;
      for (
        var i = currentAlarmIndex.value;
        i < allAlarmTimes.length && customSnoozes.length < 5;
        i++
      ) {
        final candidate = allAlarmTimes[i];
        if (!candidate.isAfter(now)) {
          continue;
        }
        final matchesRepeating = repeating.any(
          (alarm) => alarm.at.isAtSameMomentAs(candidate),
        );
        if (matchesRepeating) {
          continue;
        }
        customSnoozes.add(
          ScheduledAlarm(
            id: nextSnoozeId,
            at: candidate,
            title: timer.name,
            body: 'Snooze finished.',
            sound: timer.alarmSound,
            isCompletion: false,
            payload: 'interval:${timer.id}',
            muted: isMuted.value,
          ),
        );
        nextSnoozeId--;
      }
      return <ScheduledAlarm>[...customSnoozes, ...repeating];
    }

    // Gene - Dec, 25, 2026: wrap alarm IDs inside IntervalSessionService.slotSize (0..47) so alarm #50+ are never dropped, and keep final completion alarm when a one-time window exceeds 20 alarms
    // final alarms = <ScheduledAlarm>[];
    // for (
    //   var i = currentAlarmIndex.value;
    //   i < allAlarmTimes.length &&
    //       alarms.length < LocalNotificationAlarmScheduler.maxPendingPerSession;
    //   i++
    // ) {
    //   final isLast = !isRecurring && i == allAlarmTimes.length - 1;
    //   alarms.add(
    //     ScheduledAlarm(
    //       id: i % LocalNotificationAlarmScheduler.idSpaceSize,
    //       at: allAlarmTimes[i],
    //       title: timer.name,
    //       body:
    //           isLast
    //               ? 'Final alarm — the schedule is complete.'
    //               : 'Alarm ${i + 1} of ${allAlarmTimes.length}',
    //       sound: timer.alarmSound,
    //       isCompletion: isLast,
    //       payload: 'interval:${timer.id}',
    //       muted: isMuted.value,
    //     ),
    //   );
    // }
    //
    // if (isRecurring &&
    //     !timer.isPointInTime &&
    //     allAlarmTimes.isNotEmpty &&
    //     alarms.length < LocalNotificationAlarmScheduler.maxPendingPerSession) {
    //   var cursorDay = DateTime(
    //     allAlarmTimes.first.year,
    //     allAlarmTimes.first.month,
    //     allAlarmTimes.first.day,
    //   ).add(const Duration(days: 1));
    //   var nextId = allAlarmTimes.length;
    //   for (
    //     var d = 0;
    //     d < 14 &&
    //         alarms.length <
    //             LocalNotificationAlarmScheduler.maxPendingPerSession;
    //     d++
    //   ) {
    //     if (timer.matchesWeekday(cursorDay.weekday)) {
    //       final nextWindow = _windowOnDate(timer, cursorDay);
    //       final nextTimes = nextWindow.getAllAlarmTimes();
    //       for (
    //         var j = 0;
    //         j < nextTimes.length &&
    //             alarms.length <
    //                 LocalNotificationAlarmScheduler.maxPendingPerSession;
    //         j++
    //       ) {
    //         alarms.add(
    //           ScheduledAlarm(
    //             id: nextId % LocalNotificationAlarmScheduler.idSpaceSize,
    //             at: nextTimes[j],
    //             title: timer.name,
    //             body: 'Alarm ${j + 1} of ${nextTimes.length}',
    //             sound: timer.alarmSound,
    //             isCompletion: false,
    //             payload: 'interval:${timer.id}',
    //             muted: isMuted.value,
    //           ),
    //         );
    //         nextId++;
    //       }
    //     }
    //     cursorDay = cursorDay.add(const Duration(days: 1));
    //   }
    // }
    // return alarms;
    const regularSlotMod = IntervalSessionService.slotSize - 2;
    const truncatedCompletionId = IntervalSessionService.slotSize - 2;
    const maxPending = LocalNotificationAlarmScheduler.maxPendingPerSession;
    final alarms = <ScheduledAlarm>[];
    final remainingCount = allAlarmTimes.length - currentAlarmIndex.value;
    final needsTruncatedCompletion =
        !isRecurring && remainingCount > maxPending;
    final regularLimit = needsTruncatedCompletion ? maxPending - 1 : maxPending;

    for (
      var i = currentAlarmIndex.value;
      i < allAlarmTimes.length && alarms.length < regularLimit;
      i++
    ) {
      final isLast = !isRecurring && i == allAlarmTimes.length - 1;
      alarms.add(
        ScheduledAlarm(
          id: i % regularSlotMod,
          at: allAlarmTimes[i],
          title: timer.name,
          body:
              isLast
                  ? 'Final alarm — the schedule is complete.'
                  : 'Alarm ${i + 1} of ${allAlarmTimes.length}',
          sound: timer.alarmSound,
          isCompletion: isLast,
          payload: 'interval:${timer.id}',
          muted: isMuted.value,
        ),
      );
    }

    if (needsTruncatedCompletion && allAlarmTimes.isNotEmpty) {
      alarms.add(
        ScheduledAlarm(
          id: truncatedCompletionId,
          at: allAlarmTimes.last,
          title: timer.name,
          body: 'Final alarm — the schedule is complete.',
          sound: timer.alarmSound,
          isCompletion: true,
          payload: 'interval:${timer.id}',
          muted: isMuted.value,
        ),
      );
    }

    if (isRecurring &&
        !timer.isPointInTime &&
        allAlarmTimes.isNotEmpty &&
        alarms.length < maxPending) {
      var cursorDay = DateTime(
        allAlarmTimes.first.year,
        allAlarmTimes.first.month,
        allAlarmTimes.first.day,
      ).add(const Duration(days: 1));
      var nextId = allAlarmTimes.length;
      for (var d = 0; d < 14 && alarms.length < maxPending; d++) {
        if (timer.matchesWeekday(cursorDay.weekday)) {
          final nextWindow = _windowOnDate(timer, cursorDay);
          final nextTimes = nextWindow.getAllAlarmTimes();
          for (
            var j = 0;
            j < nextTimes.length && alarms.length < maxPending;
            j++
          ) {
            alarms.add(
              ScheduledAlarm(
                id: nextId % regularSlotMod,
                at: nextTimes[j],
                title: timer.name,
                body: 'Alarm ${j + 1} of ${nextTimes.length}',
                sound: timer.alarmSound,
                isCompletion: false,
                payload: 'interval:${timer.id}',
                muted: isMuted.value,
              ),
            );
            nextId++;
          }
        }
        cursorDay = cursorDay.add(const Duration(days: 1));
      }
    }
    return alarms;
  }

  void suspendTickerForBackground() {
    _ticker.stop();
    _clockTicker.stop();
  }

  // Gene - Dec, 21, 2026: play missed cue when resume cancelled an unfired OS alarm
  void syncWithClock({bool playCueOnCatchUp = false}) {
    if (isRunning.value && !isCompleted.value) {
      _tick(playCue: playCueOnCatchUp);
      if (isRunning.value && !isCompleted.value && !_ticker.isActive) {
        _startTicker();
      }
    } else if (!isCompleted.value) {
      currentTime.value = _now();
      // Gene - Dec, 23, 2026: restart the wall-clock ticker after returning from background while paused
      if (!_isClosed && !_clockTicker.isActive) {
        _startClockTicker();
      }
    }
  }

  // Gene - Nov, 8, 2026: Updated _initialize to support point-in-time clock alerts (isPointInTime) and advance to the next matching weekday in activeDays.
  // void _initialize() {
  //   final now = _now();
  //   currentTime.value = now;
  //
  //   // Normalize start and end times to the current day.
  //   DateTime normalizedStart = DateTime(
  //     now.year,
  //     now.month,
  //     now.day,
  //     timer.startTime.hour,
  //     timer.startTime.minute,
  //     timer.startTime.second,
  //   );
  //
  //   DateTime normalizedEnd = DateTime(
  //     now.year,
  //     now.month,
  //     now.day,
  //     timer.endTime.hour,
  //     timer.endTime.minute,
  //     timer.endTime.second,
  //   );
  //
  //   // A range whose end precedes its start crosses midnight: push the end
  //   // to the next day.
  //   if (normalizedEnd.isBefore(normalizedStart)) {
  //     normalizedEnd = normalizedEnd.add(const Duration(days: 1));
  //   }
  //
  //   // If the entire window is in the past, shift it to the next day.
  //   if (now.isAfter(normalizedEnd)) {
  //     normalizedStart = normalizedStart.add(const Duration(days: 1));
  //     normalizedEnd = normalizedEnd.add(const Duration(days: 1));
  //   }
  //
  //   // A temporary timer model with normalized dates computes the schedule.
  //   final tempTimer = IntervalTimer(
  //     id: timer.id,
  //     name: timer.name,
  //     startTime: normalizedStart,
  //     endTime: normalizedEnd,
  //     intervalValue: timer.intervalValue,
  //     intervalType: timer.intervalType,
  //   );
  //
  //   allAlarmTimes = tempTimer.getAllAlarmTimes();
  //
  //   if (now.isBefore(normalizedStart)) {
  //     // Before the window opens the first alarm is the start itself.
  //     nextAlarmTime.value = normalizedStart;
  //     currentAlarmIndex.value = 0;
  //   } else if (now.isAfter(normalizedEnd)) {
  //     // Unreachable given the normalization above, but kept for safety.
  //     nextAlarmTime.value = normalizedEnd;
  //     currentAlarmIndex.value = allAlarmTimes.length - 1;
  //     isCompleted.value = true;
  //   } else {
  //     nextAlarmTime.value = tempTimer.getNextAlarmTime(now);
  //     currentAlarmIndex.value = allAlarmTimes.indexWhere(
  //       (time) => time.isAtSameMomentAs(nextAlarmTime.value),
  //     );
  //
  //     if (currentAlarmIndex.value == -1) {
  //       // No exact match: the closest future alarm, or done.
  //       currentAlarmIndex.value = allAlarmTimes.indexWhere(
  //         (time) => time.isAfter(now),
  //       );
  //       if (currentAlarmIndex.value == -1) {
  //         currentAlarmIndex.value = allAlarmTimes.length - 1;
  //         isCompleted.value = true;
  //       } else {
  //         nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
  //       }
  //     }
  //   }
  // }
  // Gene - Dec, 21, 2026: check yesterday's overnight window before shifting to tonight
  void _initialize() {
    _isSnoozeOnly = false;
    _hasCustomSnooze = false;
    // Gene - Dec, 23, 2026: clear stale pause time on schedule init
    pausedAt.value = null;
    final now = _now();
    currentTime.value = now;

    final tempTimer = _computeNextWindow(timer, now);
    final normalizedStart = tempTimer.startTime;
    final normalizedEnd = tempTimer.endTime;

    allAlarmTimes = tempTimer.getAllAlarmTimes();

    // Gene - Nov, 16, 2026: Initialize segmentStartTime alongside nextAlarmTime so multi-hour alerts and pre-window countdowns show immediate progress.
    // if (now.isBefore(normalizedStart)) {
    //   // Before the window opens the first alarm is the start itself.
    //   nextAlarmTime.value = normalizedStart;
    //   currentAlarmIndex.value = 0;
    // } else if (now.isAfter(normalizedEnd)) {
    //   // Unreachable given the normalization above, but kept for safety.
    //   nextAlarmTime.value = normalizedEnd;
    //   currentAlarmIndex.value = allAlarmTimes.length - 1;
    //   isCompleted.value = true;
    // } else {
    //   nextAlarmTime.value = tempTimer.getNextAlarmTime(now);
    //   currentAlarmIndex.value = allAlarmTimes.indexWhere(
    //     (time) => time.isAtSameMomentAs(nextAlarmTime.value),
    //   );
    //
    //   if (currentAlarmIndex.value == -1) {
    //     // No exact match: the closest future alarm, or done.
    //     currentAlarmIndex.value = allAlarmTimes.indexWhere(
    //       (time) => time.isAfter(now),
    //     );
    //     if (currentAlarmIndex.value == -1) {
    //       currentAlarmIndex.value = allAlarmTimes.length - 1;
    //       isCompleted.value = true;
    //     } else {
    //       nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
    //     }
    //   }
    // }
    if (now.isBefore(normalizedStart)) {
      // Before the window opens the first alarm is the start itself.
      nextAlarmTime.value = normalizedStart;
      currentAlarmIndex.value = 0;
    } else if (now.isAfter(normalizedEnd)) {
      // Unreachable given the normalization above, but kept for safety.
      nextAlarmTime.value = normalizedEnd;
      currentAlarmIndex.value = allAlarmTimes.length - 1;
      isCompleted.value = true;
    } else {
      nextAlarmTime.value = tempTimer.getNextAlarmTime(now);
      currentAlarmIndex.value = allAlarmTimes.indexWhere(
        (time) => time.isAtSameMomentAs(nextAlarmTime.value),
      );

      if (currentAlarmIndex.value == -1) {
        // No exact match: the closest future alarm, or done.
        currentAlarmIndex.value = allAlarmTimes.indexWhere(
          (time) => time.isAfter(now),
        );
        if (currentAlarmIndex.value == -1) {
          currentAlarmIndex.value = allAlarmTimes.length - 1;
          isCompleted.value = true;
        } else {
          nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
        }
      }
    }

    if (currentAlarmIndex.value > 0 &&
        !isCompleted.value &&
        !now.isBefore(allAlarmTimes[currentAlarmIndex.value - 1])) {
      segmentStartTime.value = allAlarmTimes[currentAlarmIndex.value - 1];
    } else {
      segmentStartTime.value = now;
    }
  }

  void _startTicker() {
    _clockTicker.stop();
    unawaited(WakelockPlus.enable());
    _ticker.start(tickInterval, _tick);
  }

  void _startClockTicker() {
    _clockTicker.start(const Duration(seconds: 1), () {
      if (!isRunning.value && !isCompleted.value && !_isClosed) {
        currentTime.value = _now();
      }
    });
  }

  // Gene - Nov, 8, 2026: Added playCue flag to _tick so background boundary catch-up does not double-play cues over OS notification sounds.
  // void _tick() {
  //   currentTime.value = _now();
  //   if (isCompleted.value || currentTime.value.isBefore(nextAlarmTime.value)) {
  //     return;
  //   }
  //   // Advance past every alarm that already elapsed (several may have passed
  //   // at once if the app was backgrounded), sounding only once — the
  //   // dedicated completion alarm when the schedule just ended, a step cue
  //   // otherwise.
  //   while (!isCompleted.value &&
  //       !currentTime.value.isBefore(nextAlarmTime.value)) {
  //     _advance();
  //   }
  //   if (isCompleted.value) {
  //     unawaited(_cuePlayer.playCompletion());
  //   } else {
  //     unawaited(_cuePlayer.playAlarm(timer.alarmSound));
  //   }
  // }
  // Gene - Nov, 15, 2026: Replenish the rolling OS alarm window after advancing across an alarm boundary while still running.
  // void _tick({bool playCue = true}) {
  //   currentTime.value = _now();
  //   if (isCompleted.value || currentTime.value.isBefore(nextAlarmTime.value)) {
  //     return;
  //   }
  //   // Advance past every alarm that already elapsed (several may have passed
  //   // at once if the app was backgrounded), sounding only once — the
  //   // dedicated completion alarm when the schedule just ended, a step cue
  //   // otherwise.
  //   while (!isCompleted.value &&
  //       !currentTime.value.isBefore(nextAlarmTime.value)) {
  //     _advance();
  //   }
  //   if (!playCue) {
  //     return;
  //   }
  //   if (isCompleted.value) {
  //     unawaited(_cuePlayer.playCompletion());
  //   } else {
  //     unawaited(_cuePlayer.playAlarm(timer.alarmSound));
  //   }
  // }
  // Gene - Dec, 25, 2026: persist snapshot once after multi-alarm catch-up instead of writing Hive inside every loop iteration
  // void _tick({bool playCue = true, bool syncAlarms = true}) {
  //   currentTime.value = _now();
  //   if (isCompleted.value || currentTime.value.isBefore(nextAlarmTime.value)) {
  //     return;
  //   }
  //   while (!isCompleted.value &&
  //       !currentTime.value.isBefore(nextAlarmTime.value)) {
  //     _advance();
  //   }
  //   if (!isCompleted.value && syncAlarms) {
  //     unawaited(_syncBackgroundAlarms());
  //   }
  //   if (!playCue || isMuted.value) {
  //     return;
  //   }
  //   if (isCompleted.value) {
  //     unawaited(_cuePlayer.playCompletion());
  //   } else {
  //     unawaited(_cuePlayer.playAlarm(timer.alarmSound));
  //   }
  // }
  void _tick({bool playCue = true, bool syncAlarms = true}) {
    currentTime.value = _now();
    if (isCompleted.value || currentTime.value.isBefore(nextAlarmTime.value)) {
      return;
    }
    var advanced = false;
    while (!isCompleted.value &&
        !currentTime.value.isBefore(nextAlarmTime.value)) {
      _advance(persist: false);
      advanced = true;
    }
    if (advanced && !isCompleted.value) {
      _persistSessionIfActive();
    }
    if (!isCompleted.value && syncAlarms) {
      unawaited(_syncBackgroundAlarms());
    }
    if (!playCue) {
      return;
    }
    if (isCompleted.value) {
      _emitPulse(PulseKind.completion);
      if (!isMuted.value) {
        unawaited(_cuePlayer.playCompletion());
        // Gene - Dec, 26, 2026: announce interval schedule completion after chime
        _scheduleSpeech(VoicePhrases.intervalComplete(timer.name));
      }
    } else {
      _emitPulse(PulseKind.transition);
      if (!isMuted.value) {
        unawaited(_cuePlayer.playAlarm(timer.alarmSound));
        // Gene - Dec, 26, 2026: announce interval alarm name after chime
        _scheduleSpeech(VoicePhrases.intervalAlarm(timer.name));
      }
    }
  }

  // Gene - Nov, 16, 2026: Update segmentStartTime when advancing or skipping to the next alarm.
  // void _advance() {
  //   if (currentAlarmIndex.value < allAlarmTimes.length - 1) {
  //     currentAlarmIndex.value += 1;
  //     nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
  //   } else {
  //     isCompleted.value = true;
  //     isRunning.value = false;
  //     _ticker?.cancel();
  //     _ticker = null;
  //     unawaited(WakelockPlus.disable());
  //     unawaited(_scheduler.cancelAll());
  //     _logSessionCompletion();
  //     // Gene - Nov, 7, 2026: Clear persisted interval session when schedule completes.
  //     unawaited(DatabaseService().clearActiveIntervalSession());
  //     // Gene - Nov, 14, 2026: Disarm IntervalTimer.isActive when schedule completes so the card switch reflects completion.
  //     timer.isActive = false;
  //     IntervalSessionService().syncArmedFlag(timer.id, isActive: false);
  //   }
  // }
  //
  // /// The forward button: silently skip to the next alarm.
  // void skipToNext() {
  //   _advance();
  //   unawaited(_syncBackgroundAlarms());
  // }
  // Gene - Nov, 22, 2026: Coordinate wakelock release via WakelockCoordinator and persist interval snapshots on advance, skip, toggle, and close.
  // void _advance() {
  //   if (currentAlarmIndex.value < allAlarmTimes.length - 1) {
  //     currentAlarmIndex.value += 1;
  //     nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
  //     segmentStartTime.value = allAlarmTimes[currentAlarmIndex.value - 1];
  //   } else {
  //     isCompleted.value = true;
  //     isRunning.value = false;
  //     _ticker?.cancel();
  //     _ticker = null;
  //     unawaited(WakelockPlus.disable());
  //     unawaited(_scheduler.cancelAll());
  //     _logSessionCompletion();
  //     // Gene - Nov, 7, 2026: Clear persisted interval session when schedule completes.
  //     unawaited(DatabaseService().clearActiveIntervalSession());
  //     // Gene - Nov, 14, 2026: Disarm IntervalTimer.isActive when schedule completes so the card switch reflects completion.
  //     timer.isActive = false;
  //     IntervalSessionService().syncArmedFlag(timer.id, isActive: false);
  //   }
  // }
  //
  // /// The forward button: silently skip to the next alarm.
  // void skipToNext() {
  //   _advance();
  //   if (!isCompleted.value) {
  //     final now = _now();
  //     currentTime.value = now;
  //     if (now.isBefore(segmentStartTime.value)) {
  //       segmentStartTime.value = now;
  //     }
  //   }
  //   unawaited(_syncBackgroundAlarms());
  // }
  //
  // void toggle() {
  //   if (isCompleted.value) {
  //     return;
  //   }
  //   if (isRunning.value) {
  //     _ticker?.cancel();
  //     _ticker = null;
  //     unawaited(WakelockPlus.disable());
  //   } else {
  //     _startTicker();
  //   }
  //   isRunning.value = !isRunning.value;
  //   unawaited(_syncBackgroundAlarms());
  // }
  // Gene - Dec, 21, 2026: roll recurring schedules onto the next active day instead of disarming them
  // Gene - Dec, 25, 2026: roll recurring snooze-only sessions back into their repeating schedule instead of disarming
  // Gene - Dec, 25, 2026: allow skipping per-step Hive write when _tick catches up several alarms at once
  // void _advance() {
  void _advance({bool persist = true}) {
    if (currentAlarmIndex.value < allAlarmTimes.length - 1) {
      currentAlarmIndex.value += 1;
      nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
      segmentStartTime.value = allAlarmTimes[currentAlarmIndex.value - 1];
      if (timer.isPointInTime &&
          isRecurring &&
          _hasCustomSnooze &&
          currentAlarmIndex.value == allAlarmTimes.length - 1) {
        _hasCustomSnooze = false;
      }
      if (persist) {
        _persistSessionIfActive();
      }
    } else if (isRecurring && _isSnoozeOnly) {
      _logSessionCompletion();
      _isSnoozeOnly = false;
      _hasCustomSnooze = false;
      _initialize();
      isCompleted.value = false;
      isRunning.value = true;
      timer.isActive = true;
      if (persist) {
        _persistSessionIfActive();
      }
    } else if (isRecurring && !_isSnoozeOnly && allAlarmTimes.isNotEmpty) {
      _logSessionCompletion();
      _hasCustomSnooze = false;
      final afterLast = allAlarmTimes.last.add(const Duration(seconds: 1));
      var nextDay = DateTime(afterLast.year, afterLast.month, afterLast.day);
      if (allAlarmTimes.first.year == nextDay.year &&
          allAlarmTimes.first.month == nextDay.month &&
          allAlarmTimes.first.day == nextDay.day) {
        nextDay = nextDay.add(const Duration(days: 1));
      }
      var daysChecked = 0;
      while (daysChecked < 7 && !timer.matchesWeekday(nextDay.weekday)) {
        nextDay = nextDay.add(const Duration(days: 1));
        daysChecked++;
      }
      final nextWindow = _windowOnDate(timer, nextDay);
      allAlarmTimes = nextWindow.getAllAlarmTimes();
      currentAlarmIndex.value = 0;
      segmentStartTime.value = _now();
      nextAlarmTime.value = allAlarmTimes.first;
      isCompleted.value = false;
      isRunning.value = true;
      timer.isActive = true;
      if (persist) {
        _persistSessionIfActive();
      }
    } else {
      isCompleted.value = true;
      isRunning.value = false;
      // Gene - Dec, 23, 2026: clear pause time when schedule finishes
      pausedAt.value = null;
      _isSnoozeOnly = false;
      _ticker.stop();
      _clockTicker.stop();
      unawaited(WakelockCoordinator.releaseIfIdle());
      unawaited(_scheduler.cancelAll());
      _logSessionCompletion();
      unawaited(DatabaseService().clearActiveIntervalSession());
      timer.isActive = false;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: false);
    }
  }

  /// The forward button: silently skip to the next alarm.
  void skipToNext() {
    // Gene - Dec, 26, 2026: cancel queued speech when skipping
    _cancelPendingSpeech();
    // Gene - Dec, 25, 2026: skip double Hive write in _advance since skipToNext saves right below
    // _advance();
    _advance(persist: false);
    if (!isCompleted.value) {
      final now = _now();
      currentTime.value = now;
      // Gene - Dec, 23, 2026: update pausedAt when skipping while paused so the new alarm freezes right away
      if (!isRunning.value) {
        pausedAt.value = now;
      }
      if (now.isBefore(segmentStartTime.value)) {
        segmentStartTime.value = now;
      }
      _persistSessionIfActive();
    }
    unawaited(_syncBackgroundAlarms());
  }

  // Gene - Dec, 21, 2026: skip missed alarms silently on resume and keep the wall clock ticking while paused
  // void toggle() {
  //   if (isCompleted.value) {
  //     return;
  //   }
  //   final nextRunning = !isRunning.value;
  //   isRunning.value = nextRunning;
  //   if (!nextRunning) {
  //     _ticker?.cancel();
  //     _ticker = null;
  //     _startClockTicker();
  //     unawaited(WakelockCoordinator.releaseIfIdle());
  //   } else {
  //     _tick(playCue: false, syncAlarms: false);
  //     if (!isCompleted.value) {
  //       _startTicker();
  //     }
  //   }
  //   _persistSessionIfActive();
  //   unawaited(_syncBackgroundAlarms());
  // }
  // Gene - Dec, 23, 2026: snapshot pausedAt before stopping ticker and clear it before resuming
  void toggle() {
    if (isCompleted.value) {
      return;
    }
    final nextRunning = !isRunning.value;
    if (!nextRunning) {
      final now = _now();
      currentTime.value = now;
      pausedAt.value = now;
      isRunning.value = false;
      _ticker.stop();
      // Gene - Dec, 26, 2026: cancel queued speech on pause
      _cancelPendingSpeech();
      _startClockTicker();
      unawaited(WakelockCoordinator.releaseIfIdle());
    } else {
      pausedAt.value = null;
      isRunning.value = true;
      _clockTicker.stop();
      _tick(playCue: false, syncAlarms: false);
      if (!isCompleted.value) {
        _startTicker();
      }
    }
    _persistSessionIfActive();
    unawaited(_syncBackgroundAlarms());
  }

  void toggleMute() {
    isMuted.value = !isMuted.value;
    // Gene - Dec, 26, 2026: stop speech immediately when muting
    if (isMuted.value) {
      _cancelPendingSpeech();
    }
    _persistSessionIfActive();
    unawaited(_syncBackgroundAlarms());
  }

  // Gene - Nov, 14, 2026: Re-arm active interval session state when restarted or snoozed while registered as the active session.
  // void reset() {
  //   _ticker?.cancel();
  //   isCompleted.value = false;
  //   isRunning.value = true;
  //   _initialize();
  //   _startTicker();
  //   unawaited(_syncBackgroundAlarms());
  // }
  //
  // // Gene - Nov, 8, 2026: Added snooze() to schedule an immediate follow-up alarm after [duration] (both mid-schedule and after completion) and re-sync OS notifications.
  // void snooze(Duration duration) {
  //   final now = _now();
  //   final snoozeTime = now.add(duration);
  //   currentTime.value = now;
  //
  //   final updated = List<DateTime>.from(allAlarmTimes)..add(snoozeTime);
  //   updated.sort();
  //   allAlarmTimes = updated;
  //
  //   final idx = allAlarmTimes.indexWhere(
  //     (t) => t.isAtSameMomentAs(snoozeTime),
  //   );
  //   currentAlarmIndex.value = idx >= 0 ? idx : allAlarmTimes.length - 1;
  //   nextAlarmTime.value = snoozeTime;
  //   isCompleted.value = false;
  //   isRunning.value = true;
  //   _startTicker();
  //   unawaited(_syncBackgroundAlarms());
  // }
  void reset() {
    _ticker.stop();
    // Gene - Dec, 26, 2026: cancel queued speech on reset
    _cancelPendingSpeech();
    // Gene - Dec, 23, 2026: clear pause time when resetting schedule
    pausedAt.value = null;
    isCompleted.value = false;
    isRunning.value = true;
    _initialize();
    _startTicker();
    if (identical(IntervalSessionService().active.value, this)) {
      timer.isActive = true;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: true);
      unawaited(IntervalSessionService().persistActiveSession());
    }
    unawaited(_syncBackgroundAlarms());
  }

  // Gene - Nov, 8, 2026: Added snooze() to schedule an immediate follow-up alarm after [duration] (both mid-schedule and after completion) and re-sync OS notifications.
  // Gene - Nov, 16, 2026: Set segmentStartTime to now on snooze so snooze countdown ring animates from 0% to 100%.
  // void snooze(Duration duration) {
  //   final now = _now();
  //   final snoozeTime = now.add(duration);
  //   currentTime.value = now;
  //
  //   final updated = List<DateTime>.from(allAlarmTimes)..add(snoozeTime);
  //   updated.sort();
  //   allAlarmTimes = updated;
  //
  //   final idx = allAlarmTimes.indexWhere(
  //     (t) => t.isAtSameMomentAs(snoozeTime),
  //   );
  //   currentAlarmIndex.value = idx >= 0 ? idx : allAlarmTimes.length - 1;
  //   nextAlarmTime.value = snoozeTime;
  //   isCompleted.value = false;
  //   isRunning.value = true;
  //   _startTicker();
  //   if (identical(IntervalSessionService().active.value, this)) {
  //     timer.isActive = true;
  //     IntervalSessionService().syncArmedFlag(timer.id, isActive: true);
  //     unawaited(IntervalSessionService().persistActiveSession());
  //   }
  //   unawaited(_syncBackgroundAlarms());
  // }
  // Gene - Dec, 21, 2026: schedule only the snooze alarm on cold-start snooze without shifting to tomorrow
  void startSnoozeOnly(Duration duration) {
    final now = _now();
    final snoozeTime = now.add(duration);
    currentTime.value = now;
    segmentStartTime.value = now;
    allAlarmTimes = <DateTime>[snoozeTime];
    currentAlarmIndex.value = 0;
    nextAlarmTime.value = snoozeTime;
    // Gene - Dec, 23, 2026: clear pause time when starting a snooze alarm
    pausedAt.value = null;
    isCompleted.value = false;
    isRunning.value = true;
    _isSnoozeOnly = true;
    _hasCustomSnooze = true;
    _startTicker();
    if (identical(IntervalSessionService().active.value, this)) {
      timer.isActive = true;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: true);
      unawaited(IntervalSessionService().persistActiveSession());
    }
    unawaited(_syncBackgroundAlarms());
    LiveSurfaceCoordinator().notifyDeadlineChanged();
  }

  void snooze(Duration duration) {
    final now = _now();
    final snoozeTime = now.add(duration);
    currentTime.value = now;
    segmentStartTime.value = now;
    _hasCustomSnooze = true;

    final updated = List<DateTime>.from(allAlarmTimes)..add(snoozeTime);
    updated.sort();
    allAlarmTimes = updated;

    final idx = allAlarmTimes.indexWhere((t) => t.isAtSameMomentAs(snoozeTime));
    currentAlarmIndex.value = idx >= 0 ? idx : allAlarmTimes.length - 1;
    nextAlarmTime.value = snoozeTime;
    // Gene - Dec, 23, 2026: clear pause time when snoozing
    pausedAt.value = null;
    isCompleted.value = false;
    isRunning.value = true;
    _startTicker();
    if (identical(IntervalSessionService().active.value, this)) {
      timer.isActive = true;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: true);
      unawaited(IntervalSessionService().persistActiveSession());
    }
    unawaited(_syncBackgroundAlarms());
    LiveSurfaceCoordinator().notifyDeadlineChanged();
  }

  // Gene - Dec, 26, 2026: delegate completion history logging to SafeHistoryLogger
  // void _logSessionCompletion() {
  //   final durationInSeconds =
  //       allAlarmTimes.last.difference(allAlarmTimes.first).inSeconds;
  //   try {
  //     unawaited(
  //       _logHistory(
  //         SessionHistory(
  //           title: timer.name,
  //           totalDurationInSeconds:
  //               durationInSeconds > 0 ? durationInSeconds : 60,
  //           itemCount: allAlarmTimes.length,
  //           loopCount: 0,
  //           sessionType: 'interval',
  //         ),
  //       ).catchError((_) {}),
  //     );
  //   } catch (_) {}
  // }
  void _logSessionCompletion() {
    final durationInSeconds =
        allAlarmTimes.last.difference(allAlarmTimes.first).inSeconds;
    _safeHistory.record(
      SessionHistory(
        title: timer.name,
        totalDurationInSeconds: durationInSeconds > 0 ? durationInSeconds : 60,
        itemCount: allAlarmTimes.length,
        loopCount: 0,
        sessionType: 'interval',
      ),
    );
  }

  // Gene - Nov, 22, 2026: Release wakelock only when no concurrent session is running.
  // void onClose() {
  //   _ticker?.cancel();
  //   unawaited(_cuePlayer.dispose());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(WakelockPlus.disable());
  // }
  // Gene - Dec, 21, 2026: clear isRunning before releasing wakelock so this closed controller doesn't hold it on
  void onClose() {
    _isClosed = true;
    _ticker.stop();
    _clockTicker.stop();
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
