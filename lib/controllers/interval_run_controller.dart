import 'dart:async';
// Gene - Nov, 16, 2026: Import dart:math for segment duration clamping in IntervalRunController.
import 'dart:math' as math;

import 'package:signals/signals_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/interval_timer.dart';
import '../models/session_history.dart';
import '../services/alarm_scheduler.dart';
import '../services/cue_player.dart';
import '../services/database_service.dart';
// Gene - Nov, 14, 2026: Added IntervalSessionService import to disarm interval timers on schedule completion and re-arm on reset/snooze.
import '../services/interval_session_service.dart';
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
  IntervalRunController({
    required this.timer,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
    Future<void> Function(SessionHistory)? historyLogger,
    this.tickInterval = const Duration(seconds: 1),
  }) : _cuePlayer = cuePlayer ?? AudioCuePlayer(),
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
  final DateTime Function() _now;
  final Future<void> Function(SessionHistory) _logHistory;

  late final currentTime = signal(_now());
  late final nextAlarmTime = signal(_now());
  // Gene - Nov, 16, 2026: Track start timestamp of the active countdown segment so progress scales accurately over 1h+ intervals and point-in-time alerts.
  late final segmentStartTime = signal(_now());
  final currentAlarmIndex = signal(0);
  final isRunning = signal(true);
  final isCompleted = signal(false);

  /// Today's full alarm schedule, computed once per (re)initialization.
  List<DateTime> allAlarmTimes = const [];

  Timer? _ticker;

  Duration get untilNextAlarm {
    final difference = nextAlarmTime.value.difference(currentTime.value);
    return difference.isNegative ? Duration.zero : difference;
  }

  // Gene - Nov, 16, 2026: Expose current segment duration and clamped 0..1 progress for outer ring rendering.
  int get currentSegmentDurationMs => math.max(
    0,
    nextAlarmTime.value.difference(segmentStartTime.value).inMilliseconds,
  );

  double get currentSegmentProgress {
    if (isCompleted.value) return 1.0;
    final totalMs = currentSegmentDurationMs;
    if (totalMs <= 0) return 0.0;
    final remainingMs =
        nextAlarmTime.value.difference(currentTime.value).inMilliseconds;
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
  };

  void restoreFromSnapshot(Map<String, dynamic> data) {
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
        isRunning.value = false;
        unawaited(_scheduler.cancelAll());
        unawaited(WakelockCoordinator.releaseIfIdle());
        return;
      }
      isRunning.value = true;
      _tick(playCue: false);
      if (!isCompleted.value) {
        _startTicker();
        unawaited(_syncBackgroundAlarms());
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
  Future<void> _syncBackgroundAlarms() async {
    if (!isRunning.value || isCompleted.value) {
      await _scheduler.cancelAll();
      return;
    }
    await _scheduler.ensurePermission();
    await _scheduler.schedule(pendingAlarms());
  }

  /// The alarms still ahead of the current position, as the OS should see
  /// them. Exposed for tests.
  // Gene - Nov, 7, 2026: Preserved original pendingAlarms implementation without payload.
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   for (var i = currentAlarmIndex.value; i < allAlarmTimes.length; i++) {
  //     final isLast = i == allAlarmTimes.length - 1;
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: i,
  //         at: allAlarmTimes[i],
  //         title: timer.name,
  //         body:
  //             isLast
  //                 ? 'Final alarm — the schedule is complete.'
  //                 : 'Alarm ${i + 1} of ${allAlarmTimes.length}',
  //         sound: timer.alarmSound,
  //         isCompletion: isLast,
  //       ),
  //     );
  //   }
  //   return alarms;
  // }

  // Gene - Nov, 7, 2026: Added interval payload to ScheduledAlarm and syncWithClock() for background notification tap handling.
  // Gene - Nov, 15, 2026: Bound pendingAlarms to maxPendingPerSession and wrap IDs within idSpaceSize so long/frequent interval schedules fit within OS notification quotas without dropping alarms.
  // List<ScheduledAlarm> pendingAlarms() {
  //   final alarms = <ScheduledAlarm>[];
  //   for (var i = currentAlarmIndex.value; i < allAlarmTimes.length; i++) {
  //     final isLast = i == allAlarmTimes.length - 1;
  //     alarms.add(
  //       ScheduledAlarm(
  //         id: i,
  //         at: allAlarmTimes[i],
  //         title: timer.name,
  //         body:
  //             isLast
  //                 ? 'Final alarm — the schedule is complete.'
  //                 : 'Alarm ${i + 1} of ${allAlarmTimes.length}',
  //         sound: timer.alarmSound,
  //         isCompletion: isLast,
  //         payload: 'interval:${timer.id}',
  //       ),
  //     );
  //   }
  //   return alarms;
  // }
  List<ScheduledAlarm> pendingAlarms() {
    final alarms = <ScheduledAlarm>[];
    for (
      var i = currentAlarmIndex.value;
      i < allAlarmTimes.length &&
          alarms.length < LocalNotificationAlarmScheduler.maxPendingPerSession;
      i++
    ) {
      final isLast = i == allAlarmTimes.length - 1;
      alarms.add(
        ScheduledAlarm(
          id: i % LocalNotificationAlarmScheduler.idSpaceSize,
          at: allAlarmTimes[i],
          title: timer.name,
          body:
              isLast
                  ? 'Final alarm — the schedule is complete.'
                  : 'Alarm ${i + 1} of ${allAlarmTimes.length}',
          sound: timer.alarmSound,
          isCompletion: isLast,
          payload: 'interval:${timer.id}',
        ),
      );
    }
    return alarms;
  }

  // Gene - Nov, 8, 2026: Suspend the in-app periodic ticker when backgrounded so it never races with OS notifications, and resume it cleanly in syncWithClock without re-playing already-fired cues.
  // void syncWithClock() {
  //   if (isRunning.value && !isCompleted.value) {
  //     _tick();
  //   } else if (!isCompleted.value) {
  //     currentTime.value = _now();
  //   }
  // }
  void suspendTickerForBackground() {
    _ticker?.cancel();
    _ticker = null;
  }

  void syncWithClock() {
    if (isRunning.value && !isCompleted.value) {
      _tick(playCue: false);
      if (isRunning.value && !isCompleted.value && _ticker == null) {
        _startTicker();
      }
    } else if (!isCompleted.value) {
      currentTime.value = _now();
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
  void _initialize() {
    final now = _now();
    currentTime.value = now;

    // Normalize start and end times to the current day.
    DateTime normalizedStart = DateTime(
      now.year,
      now.month,
      now.day,
      timer.startTime.hour,
      timer.startTime.minute,
      timer.startTime.second,
    );

    DateTime normalizedEnd =
        timer.isPointInTime
            ? normalizedStart
            : DateTime(
              now.year,
              now.month,
              now.day,
              timer.endTime.hour,
              timer.endTime.minute,
              timer.endTime.second,
            );

    // A range whose end precedes its start crosses midnight: push the end
    // to the next day.
    if (!timer.isPointInTime && normalizedEnd.isBefore(normalizedStart)) {
      normalizedEnd = normalizedEnd.add(const Duration(days: 1));
    }

    // If the entire window is in the past, shift it to the next day.
    if (now.isAfter(normalizedEnd)) {
      normalizedStart = normalizedStart.add(const Duration(days: 1));
      normalizedEnd = normalizedEnd.add(const Duration(days: 1));
    }

    // Advance up to 7 days if normalizedStart's weekday is excluded by activeDays.
    var daysChecked = 0;
    while (daysChecked < 7 && !timer.matchesWeekday(normalizedStart.weekday)) {
      normalizedStart = normalizedStart.add(const Duration(days: 1));
      normalizedEnd = normalizedEnd.add(const Duration(days: 1));
      daysChecked++;
    }

    // A temporary timer model with normalized dates computes the schedule.
    final tempTimer = IntervalTimer(
      id: timer.id,
      name: timer.name,
      startTime: normalizedStart,
      endTime: normalizedEnd,
      intervalValue: timer.intervalValue,
      intervalType: timer.intervalType,
      isPointInTime: timer.isPointInTime,
      activeDays: timer.activeDays,
    );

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
    unawaited(WakelockPlus.enable());
    _ticker?.cancel();
    _ticker = Timer.periodic(tickInterval, (_) => _tick());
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
  void _tick({bool playCue = true}) {
    currentTime.value = _now();
    if (isCompleted.value || currentTime.value.isBefore(nextAlarmTime.value)) {
      return;
    }
    // Advance past every alarm that already elapsed (several may have passed
    // at once if the app was backgrounded), sounding only once — the
    // dedicated completion alarm when the schedule just ended, a step cue
    // otherwise.
    while (!isCompleted.value &&
        !currentTime.value.isBefore(nextAlarmTime.value)) {
      _advance();
    }
    if (!isCompleted.value) {
      unawaited(_syncBackgroundAlarms());
    }
    if (!playCue) {
      return;
    }
    if (isCompleted.value) {
      unawaited(_cuePlayer.playCompletion());
    } else {
      unawaited(_cuePlayer.playAlarm(timer.alarmSound));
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
  void _advance() {
    if (currentAlarmIndex.value < allAlarmTimes.length - 1) {
      currentAlarmIndex.value += 1;
      nextAlarmTime.value = allAlarmTimes[currentAlarmIndex.value];
      segmentStartTime.value = allAlarmTimes[currentAlarmIndex.value - 1];
      _persistSessionIfActive();
    } else {
      isCompleted.value = true;
      isRunning.value = false;
      _ticker?.cancel();
      _ticker = null;
      unawaited(WakelockCoordinator.releaseIfIdle());
      unawaited(_scheduler.cancelAll());
      _logSessionCompletion();
      // Gene - Nov, 7, 2026: Clear persisted interval session when schedule completes.
      unawaited(DatabaseService().clearActiveIntervalSession());
      // Gene - Nov, 14, 2026: Disarm IntervalTimer.isActive when schedule completes so the card switch reflects completion.
      timer.isActive = false;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: false);
    }
  }

  /// The forward button: silently skip to the next alarm.
  void skipToNext() {
    _advance();
    if (!isCompleted.value) {
      final now = _now();
      currentTime.value = now;
      if (now.isBefore(segmentStartTime.value)) {
        segmentStartTime.value = now;
      }
      _persistSessionIfActive();
    }
    unawaited(_syncBackgroundAlarms());
  }

  void toggle() {
    if (isCompleted.value) {
      return;
    }
    final nextRunning = !isRunning.value;
    isRunning.value = nextRunning;
    if (!nextRunning) {
      _ticker?.cancel();
      _ticker = null;
      unawaited(WakelockCoordinator.releaseIfIdle());
    } else {
      _startTicker();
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
    _ticker?.cancel();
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
  void snooze(Duration duration) {
    final now = _now();
    final snoozeTime = now.add(duration);
    currentTime.value = now;
    segmentStartTime.value = now;

    final updated = List<DateTime>.from(allAlarmTimes)..add(snoozeTime);
    updated.sort();
    allAlarmTimes = updated;

    final idx = allAlarmTimes.indexWhere((t) => t.isAtSameMomentAs(snoozeTime));
    currentAlarmIndex.value = idx >= 0 ? idx : allAlarmTimes.length - 1;
    nextAlarmTime.value = snoozeTime;
    isCompleted.value = false;
    isRunning.value = true;
    _startTicker();
    if (identical(IntervalSessionService().active.value, this)) {
      timer.isActive = true;
      IntervalSessionService().syncArmedFlag(timer.id, isActive: true);
      unawaited(IntervalSessionService().persistActiveSession());
    }
    unawaited(_syncBackgroundAlarms());
  }

  void _logSessionCompletion() {
    final durationInSeconds =
        allAlarmTimes.last.difference(allAlarmTimes.first).inSeconds;
    try {
      unawaited(
        _logHistory(
          SessionHistory(
            title: timer.name,
            totalDurationInSeconds:
                durationInSeconds > 0 ? durationInSeconds : 60,
            itemCount: allAlarmTimes.length,
            loopCount: 0,
            sessionType: 'interval',
          ),
        ),
      );
    } catch (_) {
      // History is a nicety; a logging failure must not kill the alarm flow.
    }
  }

  // Gene - Nov, 22, 2026: Release wakelock only when no concurrent session is running.
  // void onClose() {
  //   _ticker?.cancel();
  //   unawaited(_cuePlayer.dispose());
  //   unawaited(_scheduler.cancelAll());
  //   unawaited(WakelockPlus.disable());
  // }
  void onClose() {
    _ticker?.cancel();
    unawaited(_cuePlayer.dispose());
    unawaited(_scheduler.cancelAll());
    unawaited(WakelockCoordinator.releaseIfIdle());
  }
}
