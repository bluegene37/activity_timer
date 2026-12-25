// Gene - Nov, 14, 2026: Added dart:async, service_locator, and IntervalTimerController imports to keep IntervalTimer.isActive and active sessions synchronized.
import 'dart:async';

// Gene - Dec, 25, 2026: check TargetPlatform when dividing OS notification budget across armed intervals
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:signals/signals.dart';

import '../controllers/interval_run_controller.dart';
import '../controllers/interval_timer_controller.dart';
// Gene - Nov, 14, 2026: Fix locator import path to sibling services/locator.dart.
// import '../di/service_locator.dart';
// Gene - Nov, 14, 2026: Moved locator.dart import below parent relative imports to satisfy directives_ordering lint for release CI
// import 'locator.dart';
import '../models/interval_timer.dart';
import '../utils/signal_scheduling.dart';
// Gene - Nov, 7, 2026: Added AlarmScheduler import for dependency injection and background restoration.
import 'alarm_scheduler.dart';
import 'cue_player.dart';
// Gene - Nov, 06, 2026: Added DatabaseService import for interval session persistence.
import 'database_service.dart';
// Gene - Nov, 14, 2026: Ordered sibling locator.dart import alphabetically after database_service.dart
import 'locator.dart';

/// Owns the one running interval session, decoupled from any screen.
///
/// `IntervalTimerScreen` borrows its controller from here instead of creating
/// one, so popping the screen minimizes the schedule instead of killing it:
/// the clock, cues, and wakelock live in the controller, and the controller
/// lives here. The floating chip in `MainNavigation` watches [active] to
/// offer the way back.
class IntervalSessionService {
  factory IntervalSessionService() => _instance;

  IntervalSessionService._internal();

  static final IntervalSessionService _instance =
      IntervalSessionService._internal();

  /// The controller of the current session, or null when there is none.
  final active = signal<IntervalRunController?>(null);

  // Gene - Nov, 7, 2026: Cache injected dependencies so background lifecycle and notification-tap restoration use the same clock, cuePlayer, and scheduler.
  CuePlayer? _lastCuePlayer;
  AlarmScheduler? _lastScheduler;
  DateTime Function()? _lastClock;
  // Gene - Nov, 8, 2026: Guard against concurrent restoreSessionIfActive calls when notification tap and lifecycle resume fire simultaneously.
  Future<IntervalRunController?>? _restoreInFlight;
  // Gene - Nov, 22, 2026: Preserve recently completed interval timer so tapping Snooze 5m on a delivered notification still succeeds after auto-cleanup.
  IntervalTimer? _lastCompletedTimer;
  // Gene - Dec, 21, 2026: track mounted screens and slot assignments for multi-armed alerts
  int _attachedScreens = 0;
  static const int slotSize = 50;
  static const int maxSlots =
      LocalNotificationAlarmScheduler.idSpaceSize ~/ slotSize;
  final Map<String, int> _slotIndexByTimerId = <String, int>{};

  bool get hasAttachedScreen => _attachedScreens > 0;

  void attachScreen() {
    _attachedScreens++;
  }

  void detachScreen() {
    if (_attachedScreens > 0) {
      _attachedScreens--;
    }
  }

  // Stable FNV-1a 32-bit hash so slot IDs match across restarts and background isolates.
  int slotBaseFor(String timerId) {
    final existing = _slotIndexByTimerId[timerId];
    if (existing != null) {
      return LocalNotificationAlarmScheduler.intervalIdBase +
          (existing * slotSize);
    }
    var hash = 0x811c9dc5;
    for (final unit in timerId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    var slot = hash % maxSlots;
    final used = _slotIndexByTimerId.values.toSet();
    for (var probe = 0; probe < maxSlots && used.contains(slot); probe++) {
      slot = (slot + 1) % maxSlots;
    }
    _slotIndexByTimerId[timerId] = slot;
    return LocalNotificationAlarmScheduler.intervalIdBase + (slot * slotSize);
  }

  // Gene - Dec, 23, 2026: let background-armed interval slots schedule right away on Android
  // Gene - Dec, 25, 2026: accept perTimerBudget so multiple armed timers stay under iOS 64 / Android 500 OS limits
  // LocalNotificationAlarmScheduler _schedulerForTimer(
  //   String timerId, {
  //   DateTime Function()? clock,
  //   bool deferWhileForeground = true,
  // }) => LocalNotificationAlarmScheduler(
  //   idBase: slotBaseFor(timerId),
  //   slotSize: slotSize,
  //   clock: clock,
  //   deferWhileForeground: deferWhileForeground,
  // );
  static const int iosIntervalBudget = 44;
  static const int androidIntervalBudget = 360;

  static int perTimerNotificationBudget(int armedCount) {
    final count = armedCount < 1 ? 1 : armedCount;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return (androidIntervalBudget ~/ count).clamp(
        1,
        LocalNotificationAlarmScheduler.maxPendingAndroid,
      );
    }
    return (iosIntervalBudget ~/ count).clamp(
      1,
      LocalNotificationAlarmScheduler.maxPendingPerSession,
    );
  }

  LocalNotificationAlarmScheduler _schedulerForTimer(
    String timerId, {
    DateTime Function()? clock,
    bool deferWhileForeground = true,
    int? maxPending,
  }) => LocalNotificationAlarmScheduler(
    idBase: slotBaseFor(timerId),
    slotSize: slotSize,
    clock: clock,
    deferWhileForeground: deferWhileForeground,
    maxPending: maxPending,
  );

  // Gene - Dec, 23, 2026: ignore closed focused controller and avoid foreground deferral for background-armed timers
  // Future<void> armTimer(
  //   IntervalTimer timer, {
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  //   timer.isActive = true;
  //   syncArmedFlag(timer.id, isActive: true);
  //   final current = active.value;
  //   if (current != null && current.timer.id == timer.id) {
  //     await current.rescheduleBackgroundAlarms();
  //     return;
  //   }
  //   final targetScheduler =
  //       scheduler ?? _schedulerForTimer(timer.id, clock: clock);
  //   await targetScheduler.ensurePermission();
  //   final alarms = IntervalRunController.buildPendingAlarmsForTimer(
  //     timer,
  //     (clock ?? DateTime.now)(),
  //     maxPending: slotSize,
  //   );
  //   await targetScheduler.schedule(alarms);
  // }
  // Gene - Dec, 25, 2026: cap each armed interval timer's OS alarms against total armed count so iOS stays <= 64 and Android <= 500
  // Future<void> armTimer(
  //   IntervalTimer timer, {
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  //   timer.isActive = true;
  //   syncArmedFlag(timer.id, isActive: true);
  //   final current = active.value;
  //   if (current != null && !current.isClosed && current.timer.id == timer.id) {
  //     if (current.isRunning.value && !current.isCompleted.value) {
  //       await current.rescheduleBackgroundAlarms();
  //     }
  //     return;
  //   }
  //   final targetScheduler =
  //       scheduler ??
  //       _schedulerForTimer(timer.id, clock: clock, deferWhileForeground: false);
  //   await targetScheduler.ensurePermission();
  //   final alarms = IntervalRunController.buildPendingAlarmsForTimer(
  //     timer,
  //     (clock ?? DateTime.now)(),
  //     maxPending: slotSize,
  //   );
  //   await targetScheduler.schedule(alarms);
  // }
  Future<void> armTimer(
    IntervalTimer timer, {
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
  }) async {
    timer.isActive = true;
    syncArmedFlag(timer.id, isActive: true);
    final current = active.value;
    if (current != null && !current.isClosed && current.timer.id == timer.id) {
      if (current.isRunning.value && !current.isCompleted.value) {
        await current.rescheduleBackgroundAlarms();
      }
      return;
    }
    var armedCount = 1;
    try {
      final allTimers = await DatabaseService().getAllIntervalTimers();
      final ids = <String>{timer.id};
      for (final item in allTimers) {
        if (item.isActive) {
          ids.add(item.id);
        }
      }
      if (current != null && !current.isClosed && !current.isCompleted.value) {
        ids.add(current.timer.id);
      }
      armedCount = ids.length;
    } catch (_) {}
    final budget = perTimerNotificationBudget(armedCount);
    final targetScheduler =
        scheduler ??
        _schedulerForTimer(
          timer.id,
          clock: clock,
          deferWhileForeground: false,
          maxPending: budget,
        );
    await targetScheduler.ensurePermission();
    final alarms = IntervalRunController.buildPendingAlarmsForTimer(
      timer,
      (clock ?? DateTime.now)(),
      maxPending: budget,
    );
    await targetScheduler.schedule(alarms);
    if (scheduler == null && armedCount > 2) {
      await syncAllArmedTimers(clock: clock);
    }
  }

  Future<void> disarmTimer(String timerId, {AlarmScheduler? scheduler}) async {
    syncArmedFlag(timerId, isActive: false);
    final current = active.value;
    if (current != null && current.timer.id == timerId) {
      clear(timerId: timerId);
      return;
    }
    final targetScheduler = scheduler ?? _schedulerForTimer(timerId);
    await targetScheduler.cancelAll();
  }

  // Gene - Dec, 25, 2026: divide OS notification budget across all armed timers so multi-armed schedules never exceed platform caps
  // Future<void> syncAllArmedTimers({
  //   DatabaseService? databaseService,
  //   DateTime Function()? clock,
  // }) async {
  //   final db = databaseService ?? DatabaseService();
  //   final timers = await db.getAllIntervalTimers();
  //   final activeId = active.value?.timer.id;
  //   for (final timer in timers) {
  //     if (!timer.isActive || timer.id == activeId) {
  //       continue;
  //     }
  //     final targetScheduler = _schedulerForTimer(
  //       timer.id,
  //       clock: clock,
  //       deferWhileForeground: false,
  //     );
  //     final alarms = IntervalRunController.buildPendingAlarmsForTimer(
  //       timer,
  //       (clock ?? DateTime.now)(),
  //       maxPending: slotSize,
  //     );
  //     if (alarms.isNotEmpty) {
  //       await targetScheduler.schedule(alarms);
  //     } else if (timer.activeDays.isEmpty) {
  //       syncArmedFlag(timer.id, isActive: false);
  //       await targetScheduler.cancelAll();
  //     }
  //   }
  // }
  Future<void> syncAllArmedTimers({
    DatabaseService? databaseService,
    DateTime Function()? clock,
  }) async {
    final db = databaseService ?? DatabaseService();
    final timers = await db.getAllIntervalTimers();
    final activeId = active.value?.timer.id;
    final armedTimers = timers.where((t) => t.isActive).toList();
    final budget = perTimerNotificationBudget(armedTimers.length);
    for (final timer in armedTimers) {
      if (timer.id == activeId) {
        continue;
      }
      final targetScheduler = _schedulerForTimer(
        timer.id,
        clock: clock,
        deferWhileForeground: false,
        maxPending: budget,
      );
      final alarms = IntervalRunController.buildPendingAlarmsForTimer(
        timer,
        (clock ?? DateTime.now)(),
        maxPending: budget,
      );
      if (alarms.isNotEmpty) {
        await targetScheduler.schedule(alarms);
      } else if (timer.activeDays.isEmpty) {
        syncArmedFlag(timer.id, isActive: false);
        await targetScheduler.cancelAll();
      }
    }
  }

  /// True while an interval schedule is still ticking toward alarms —
  /// exactly the window in which the floater should be visible. (Interval
  /// sessions start the moment they are opened, so unlike a brew there is
  /// no "opened but never started" state.)
  bool get hasSessionInProgress {
    final controller = active.value;
    return controller != null && !controller.isCompleted.value;
  }

  /// The controller for [timer] — the existing one when the session already
  /// runs this timer (reopening resumes, never restarts), a fresh one
  /// otherwise. Starting a different timer replaces the old session.
  // Gene - Nov, 06, 2026: Preserved original obtain and clear implementations.
  // IntervalRunController obtain(IntervalTimer timer, {CuePlayer? cuePlayer}) {
  //   final current = active.value;
  //   if (current != null && current.timer.id == timer.id) {
  //     return current;
  //   }
  //   clear();
  //   final controller = IntervalRunController(
  //     timer: timer,
  //     cuePlayer: cuePlayer,
  //   );
  //   // Nothing constructs controllers for us, so the service runs the
  //   // lifecycle hook screens rely on.
  //   controller.onInit();
  //   setAfterBuild(active, controller);
  //   return controller;
  // }
  //
  // /// Ends the session: cancels the ticker, releases the wakelock, disposes
  // /// the cue player.
  // void clear() {
  //   active.value?.onClose();
  //   setAfterBuild(active, null);
  // }

  // Gene - Nov, 06, 2026: Persist interval session state and clear it on session end.
  // IntervalRunController obtain(IntervalTimer timer, {CuePlayer? cuePlayer}) {
  //   final current = active.value;
  //   if (current != null && current.timer.id == timer.id) {
  //     return current;
  //   }
  //   clear();
  //   final controller = IntervalRunController(
  //     timer: timer,
  //     cuePlayer: cuePlayer,
  //   );
  //   controller.onInit();
  //   setAfterBuild(active, controller);
  //   DatabaseService().saveActiveIntervalSession({
  //     'timerId': timer.id,
  //     'startedAtMs': DateTime.now().millisecondsSinceEpoch,
  //   });
  //   return controller;
  // }
  //
  // /// Ends the session: cancels the ticker, releases the wakelock, disposes
  // /// the cue player.
  // void clear() {
  //   active.value?.onClose();
  //   setAfterBuild(active, null);
  //   DatabaseService().clearActiveIntervalSession();
  // }
  //
  // /// Called when the run screen is popped: a completed schedule has nothing
  // /// worth floating, so let it go.
  // void releaseIfIdle() {
  //   if (!hasSessionInProgress) {
  //     clear();
  //   }
  // }
  //
  // // Gene - Nov, 06, 2026: Restores active interval session from DatabaseService on app relaunch.
  // Future<IntervalRunController?> restoreSessionIfActive({
  //   DatabaseService? databaseService,
  //   CuePlayer? cuePlayer,
  // }) async {
  //   final db = databaseService ?? DatabaseService();
  //   final data = await db.getActiveIntervalSession();
  //   if (data == null) return null;
  //
  //   final timerId = data['timerId'] as String?;
  //   if (timerId == null) {
  //     await db.clearActiveIntervalSession();
  //     return null;
  //   }
  //
  //   final timer = await db.getIntervalTimer(timerId);
  //   if (timer == null) {
  //     await db.clearActiveIntervalSession();
  //     return null;
  //   }
  //
  //   final controller = obtain(timer, cuePlayer: cuePlayer);
  //   if (controller.isCompleted.value) {
  //     clear();
  //     return null;
  //   }
  //   return controller;
  // }

  // Gene - Nov, 7, 2026: Added scheduler/clock injection, timerJson fallback persistence, and syncOrRestore/suspendInMemory lifecycle helpers for interval sessions.
  // Gene - Nov, 22, 2026: Sync armed card switch when starting an interval session, persist full snapshot (alarms, paused/snooze state), support cold-start Snooze 5m & Dismiss, and reschedule on sound setting changes.
  // IntervalRunController obtain(
  //   IntervalTimer timer, {
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) {
  //   final current = active.value;
  //   if (current != null && current.timer.id == timer.id) {
  //     return current;
  //   }
  //   active.value?.onClose();
  //   _lastCuePlayer = cuePlayer;
  //   _lastScheduler = scheduler;
  //   _lastClock = clock;
  //   final controller = IntervalRunController(
  //     timer: timer,
  //     cuePlayer: cuePlayer,
  //     scheduler: scheduler,
  //     clock: clock,
  //   );
  //   controller.onInit();
  //   setAfterBuild(active, controller);
  //   final nowMs = (clock ?? DateTime.now)().millisecondsSinceEpoch;
  //   DatabaseService().saveActiveIntervalSession({
  //     'timerId': timer.id,
  //     'timerJson': timer.toJson(),
  //     'startedAtMs': nowMs,
  //   });
  //   return controller;
  // }
  // Gene - Dec, 21, 2026: assign a dedicated notification slot per timer and leave other armed alerts alone
  IntervalRunController obtain(
    IntervalTimer timer, {
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
  }) {
    final current = active.value;
    if (current != null && current.timer.id == timer.id) {
      return current;
    }
    // final previousTimer = current?.timer;
    // current?.onClose();
    // if (previousTimer != null &&
    //     previousTimer.id != timer.id &&
    //     previousTimer.isActive) {
    //   unawaited(armTimer(previousTimer, clock: _lastClock));
    // }
    // Gene - Dec, 22, 2026: only keep the previous timer armed if it was running, not paused
    final previousTimer = current?.timer;
    final previousWasRunning =
        current != null &&
        current.isRunning.value &&
        !current.isCompleted.value;
    current?.onClose();
    if (previousTimer != null && previousTimer.id != timer.id) {
      if (previousTimer.isActive && previousWasRunning) {
        unawaited(armTimer(previousTimer, clock: _lastClock));
      } else if (previousTimer.isActive) {
        syncArmedFlag(previousTimer.id, isActive: false);
        previousTimer.isActive = false;
      }
    }
    _lastCompletedTimer = null;
    _lastCuePlayer = cuePlayer;
    _lastScheduler = scheduler;
    _lastClock = clock;
    timer.isActive = true;
    syncArmedFlag(timer.id, isActive: true);
    final resolvedScheduler =
        scheduler ?? _schedulerForTimer(timer.id, clock: clock);
    final controller = IntervalRunController(
      timer: timer,
      cuePlayer: cuePlayer,
      scheduler: resolvedScheduler,
      clock: clock,
    );
    controller.onInit();
    setAfterBuild(active, controller);
    unawaited(
      DatabaseService().saveActiveIntervalSession(controller.toSnapshot()),
    );
    return controller;
  }

  // Gene - Dec, 25, 2026: also reschedule background-armed timers when sound or vibration settings change
  // Future<void> rescheduleActiveAlarms() async {
  //   final current = active.value;
  //   if (current != null && !current.isCompleted.value) {
  //     await current.rescheduleBackgroundAlarms();
  //   }
  // }
  Future<void> rescheduleActiveAlarms() async {
    final current = active.value;
    if (current != null && !current.isCompleted.value) {
      await current.rescheduleBackgroundAlarms();
    }
    await syncAllArmedTimers();
  }

  /// Ends the session: cancels the ticker, releases the wakelock, disposes
  /// the cue player.
  // Gene - Nov, 14, 2026: Synchronize IntervalTimer.isActive in Hive and any registered IntervalTimerController, disarm on clear(), and refresh running/armed sessions after edits.
  // void clear() {
  //   active.value?.onClose();
  //   _lastCuePlayer = null;
  //   _lastScheduler = null;
  //   _lastClock = null;
  //   _restoreInFlight = null;
  //   setAfterBuild(active, null);
  //   DatabaseService().clearActiveIntervalSession();
  // }
  void syncArmedFlag(String timerId, {required bool isActive}) {
    unawaited(
      DatabaseService().setIntervalTimerArmedIfOpen(
        timerId,
        isActive: isActive,
      ),
    );
    if (locator.isRegistered<IntervalTimerController>()) {
      final ctrl = locator<IntervalTimerController>();
      var changed = false;
      for (final item in ctrl.intervalTimers) {
        if (item.id == timerId && item.isActive != isActive) {
          item.isActive = isActive;
          changed = true;
        }
      }
      if (changed) {
        // Gene - Nov, 14, 2026: Provide explicit type argument to List.of for analyzer strict inference.
        // setAfterBuild(ctrl.intervalTimers, List.of(ctrl.intervalTimers));
        setAfterBuild(
          ctrl.intervalTimers,
          List<IntervalTimer>.of(ctrl.intervalTimers),
        );
      }
    }
  }

  // Gene - Dec, 21, 2026: save full snapshot on edit refresh and arm/disarm without wiping unrelated alerts
  IntervalRunController? refreshIfActive(IntervalTimer updatedTimer) {
    final current = active.value;
    if (current == null && !updatedTimer.isActive) {
      return null;
    }
    if (current != null && current.timer.id != updatedTimer.id) {
      if (updatedTimer.isActive) {
        unawaited(armTimer(updatedTimer));
      } else {
        unawaited(disarmTimer(updatedTimer.id));
      }
      return current;
    }
    // Gene - Dec, 23, 2026: keep paused state after editing a paused interval timer
    final wasPaused =
        current != null &&
        current.timer.id == updatedTimer.id &&
        !current.isRunning.value &&
        !current.isCompleted.value;
    final cuePlayer = _lastCuePlayer;
    final scheduler =
        _lastScheduler ??
        _schedulerForTimer(updatedTimer.id, clock: _lastClock);
    final clock = _lastClock;
    current?.onClose();
    _restoreInFlight = null;
    if (!updatedTimer.isActive) {
      setAfterBuild(active, null);
      unawaited(DatabaseService().clearActiveIntervalSession());
      unawaited(scheduler.cancelAll());
      return null;
    }
    final next = IntervalRunController(
      timer: updatedTimer,
      cuePlayer: cuePlayer,
      scheduler: scheduler,
      clock: clock,
    );
    next.onInit();
    if (wasPaused && !next.isCompleted.value) {
      next.toggle();
    }
    setAfterBuild(active, next);
    unawaited(DatabaseService().saveActiveIntervalSession(next.toSnapshot()));
    return next;
  }

  // Gene - Nov, 22, 2026: Cancel OS alarms & disarm payload timerId even on cold-start Dismiss when active.value is null; persist & restore full interval snapshots (avoiding zombie tomorrow shift); preserve Snooze 5m fallback.
  // void clear() {
  //   final endedTimerId = active.value?.timer.id;
  //   active.value?.timer.isActive = false;
  //   active.value?.onClose();
  //   _lastCuePlayer = null;
  //   _lastScheduler = null;
  //   _lastClock = null;
  //   _restoreInFlight = null;
  //   setAfterBuild(active, null);
  //   DatabaseService().clearActiveIntervalSession();
  //   if (endedTimerId != null) {
  //     syncArmedFlag(endedTimerId, isActive: false);
  //   }
  // }
  //
  // /// Drops the in-memory controller while preserving the persisted Hive
  // /// snapshot (simulating OS process eviction while backgrounded).
  // void suspendInMemory() {
  //   active.value?.onClose();
  //   _restoreInFlight = null;
  //   setAfterBuild(active, null);
  // }
  //
  // Future<void> persistActiveSession() async {
  //   final current = active.value;
  //   if (current != null && !current.isCompleted.value) {
  //     final nowMs = (_lastClock ?? DateTime.now)().millisecondsSinceEpoch;
  //     await DatabaseService().saveActiveIntervalSession({
  //       'timerId': current.timer.id,
  //       'timerJson': current.timer.toJson(),
  //       'startedAtMs': nowMs,
  //     });
  //   }
  // }
  // Gene - Dec, 21, 2026: only clear the matching timer slot when a specific timerId is passed
  void clear({String? timerId, bool preserveSnoozeFallback = false}) {
    final current = active.value;
    if (timerId != null && current != null && current.timer.id != timerId) {
      unawaited(_schedulerForTimer(timerId).cancelAll());
      syncArmedFlag(timerId, isActive: false);
      return;
    }
    final endedTimerId = current?.timer.id ?? timerId;
    if (preserveSnoozeFallback && current != null) {
      _lastCompletedTimer = current.timer;
    } else if (!preserveSnoozeFallback) {
      _lastCompletedTimer = null;
    }
    if (current != null) {
      current.timer.isActive = false;
      current.onClose();
    } else {
      final scheduler =
          _lastScheduler ??
          (endedTimerId != null
              ? _schedulerForTimer(endedTimerId)
              : LocalNotificationAlarmScheduler(
                idBase: LocalNotificationAlarmScheduler.intervalIdBase,
              ));
      unawaited(scheduler.cancelAll());
    }
    _lastCuePlayer = null;
    _lastScheduler = null;
    _lastClock = null;
    _restoreInFlight = null;
    setAfterBuild(active, null);
    unawaited(DatabaseService().clearActiveIntervalSession());
    if (endedTimerId != null) {
      syncArmedFlag(endedTimerId, isActive: false);
    }
  }

  /// Drops the in-memory controller while preserving the persisted Hive
  /// snapshot (simulating OS process eviction while backgrounded).
  void suspendInMemory() {
    active.value?.onClose();
    _restoreInFlight = null;
    setAfterBuild(active, null);
  }

  Future<void> persistActiveSession() async {
    final current = active.value;
    if (current != null && !current.isCompleted.value) {
      await DatabaseService().saveActiveIntervalSession(current.toSnapshot());
    }
  }

  // Gene - Nov, 8, 2026: Suspend in-app periodic ticker when entering background so it never races with OS notifications.
  Future<void> onEnterBackground() async {
    final current = active.value;
    if (current != null && !current.isCompleted.value) {
      current.suspendTickerForBackground();
      await persistActiveSession();
    }
  }

  /// Called when the run screen is popped: a completed schedule has nothing
  /// worth floating, so let it go.
  void releaseIfIdle() {
    if (active.value != null && !hasSessionInProgress) {
      clear();
    }
  }

  // Gene - Nov, 22, 2026: Preserve snooze fallback on completion sync, restore full interval snapshot without shifting completed schedules to tomorrow, and support timerId DB fallback in snoozeActiveOrRestored.
  // Future<IntervalRunController?> syncOrRestore({
  //   DatabaseService? databaseService,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  //   final current = active.value;
  //   if (current != null) {
  //     current.syncWithClock();
  //     if (current.isCompleted.value) {
  //       clear();
  //       return null;
  //     }
  //     return current;
  //   }
  //   return restoreSessionIfActive(
  //     databaseService: databaseService,
  //     cuePlayer: cuePlayer ?? _lastCuePlayer,
  //     scheduler: scheduler ?? _lastScheduler,
  //     clock: clock ?? _lastClock,
  //   );
  // }
  // Gene - Dec, 21, 2026: keep completed controller alive while a run screen is attached or opened from a notification
  Future<IntervalRunController?> syncOrRestore({
    DatabaseService? databaseService,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
    bool playMissedCue = false,
    bool keepCompletedForNavigation = false,
  }) async {
    final current = active.value;
    if (current != null) {
      current.syncWithClock(playCueOnCatchUp: playMissedCue);
      if (current.isCompleted.value) {
        _lastCompletedTimer = current.timer;
        unawaited(DatabaseService().clearActiveIntervalSession());
        if (hasAttachedScreen || keepCompletedForNavigation) {
          return current;
        }
        clear(preserveSnoozeFallback: true);
        return null;
      }
      return current;
    }
    return restoreSessionIfActive(
      databaseService: databaseService,
      cuePlayer: cuePlayer ?? _lastCuePlayer,
      scheduler: scheduler ?? _lastScheduler,
      clock: clock ?? _lastClock,
    );
  }

  // Gene - Nov, 8, 2026: Deduplicate concurrent restoreSessionIfActive calls via _restoreInFlight so notification tap + app resume never spawn duplicate controllers.
  // Future<IntervalRunController?> restoreSessionIfActive({
  //   DatabaseService? databaseService,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  Future<IntervalRunController?> restoreSessionIfActive({
    DatabaseService? databaseService,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
  }) {
    final inFlight = _restoreInFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _doRestoreSessionIfActive(
      databaseService: databaseService,
      cuePlayer: cuePlayer,
      scheduler: scheduler,
      clock: clock,
    );
    _restoreInFlight = future;
    return future.whenComplete(() {
      if (identical(_restoreInFlight, future)) {
        _restoreInFlight = null;
      }
    });
  }

  // Gene - Nov, 22, 2026: Restore saved interval snapshot directly when present so completed alerts do not roll over to tomorrow and paused/snoozed states survive process eviction; recover snooze from completed fallback or payload timerId.
  // Future<IntervalRunController?> _doRestoreSessionIfActive({
  //   DatabaseService? databaseService,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  //   final existing = active.value;
  //   if (existing != null) {
  //     existing.syncWithClock();
  //     if (existing.isCompleted.value) {
  //       clear();
  //       return null;
  //     }
  //     return existing;
  //   }
  //   final db = databaseService ?? DatabaseService();
  //   final data = await db.getActiveIntervalSession();
  //   if (data == null) return null;
  //
  //   final timerId = data['timerId'] as String?;
  //   if (timerId == null) {
  //     await db.clearActiveIntervalSession();
  //     return null;
  //   }
  //
  //   IntervalTimer? timer = await db.getIntervalTimer(timerId);
  //   if (timer == null && data['timerJson'] is Map) {
  //     timer = IntervalTimer.fromJson(
  //       Map<String, dynamic>.from(data['timerJson'] as Map),
  //     );
  //   }
  //   if (timer == null) {
  //     await db.clearActiveIntervalSession();
  //     return null;
  //   }
  //
  //   final controller = obtain(
  //     timer,
  //     cuePlayer: cuePlayer ?? _lastCuePlayer,
  //     scheduler: scheduler ?? _lastScheduler,
  //     clock: clock ?? _lastClock,
  //   );
  //   if (controller.isCompleted.value) {
  //     clear();
  //     return null;
  //   }
  //   return controller;
  // }
  //
  // // Gene - Nov, 8, 2026: Added snoozeActiveOrRestored() so tapping "Snooze 5m" on an OS notification re-arms the interval/time-alert schedule even if its final alarm just completed.
  // Future<IntervalRunController?> snoozeActiveOrRestored(
  //   Duration duration, {
  //   DatabaseService? databaseService,
  //   CuePlayer? cuePlayer,
  //   AlarmScheduler? scheduler,
  //   DateTime Function()? clock,
  // }) async {
  //   final existing = active.value;
  //   if (existing != null) {
  //     existing.snooze(duration);
  //     return existing;
  //   }
  //
  //   final db = databaseService ?? DatabaseService();
  //   final data = await db.getActiveIntervalSession();
  //   if (data == null) {
  //     return null;
  //   }
  //
  //   final timerId = data['timerId'] as String?;
  //   if (timerId == null) {
  //     return null;
  //   }
  //
  //   IntervalTimer? timer = await db.getIntervalTimer(timerId);
  //   if (timer == null && data['timerJson'] is Map) {
  //     timer = IntervalTimer.fromJson(
  //       Map<String, dynamic>.from(data['timerJson'] as Map),
  //     );
  //   }
  //   if (timer == null) {
  //     return null;
  //   }
  //
  //   final controller = obtain(
  //     timer,
  //     cuePlayer: cuePlayer ?? _lastCuePlayer,
  //     scheduler: scheduler ?? _lastScheduler,
  //     clock: clock ?? _lastClock,
  //   );
  //   controller.snooze(duration);
  //   return controller;
  // }
  Future<IntervalRunController?> _doRestoreSessionIfActive({
    DatabaseService? databaseService,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
  }) async {
    final existing = active.value;
    if (existing != null) {
      existing.syncWithClock();
      if (existing.isCompleted.value) {
        clear(preserveSnoozeFallback: true);
        return null;
      }
      return existing;
    }
    final db = databaseService ?? DatabaseService();
    final data = await db.getActiveIntervalSession();
    if (data == null) return null;

    final timerId = data['timerId'] as String?;
    if (timerId == null) {
      await db.clearActiveIntervalSession();
      return null;
    }

    IntervalTimer? timer = await db.getIntervalTimer(timerId);
    if (timer == null && data['timerJson'] is Map) {
      timer = IntervalTimer.fromJson(
        Map<String, dynamic>.from(data['timerJson'] as Map),
      );
    }
    if (timer == null) {
      await db.clearActiveIntervalSession();
      return null;
    }

    final resolvedCuePlayer = cuePlayer ?? _lastCuePlayer;
    final resolvedScheduler =
        scheduler ??
        _lastScheduler ??
        _schedulerForTimer(timer.id, clock: clock ?? _lastClock);
    final resolvedClock = clock ?? _lastClock;

    final controller = IntervalRunController(
      timer: timer,
      cuePlayer: resolvedCuePlayer,
      scheduler: resolvedScheduler,
      clock: resolvedClock,
    );
    controller.restoreFromSnapshot(data);

    if (controller.isCompleted.value) {
      _lastCompletedTimer = timer;
      controller.onClose();
      await db.clearActiveIntervalSession();
      syncArmedFlag(timer.id, isActive: false);
      return null;
    }

    _lastCuePlayer = resolvedCuePlayer;
    _lastScheduler = resolvedScheduler;
    _lastClock = resolvedClock;
    setAfterBuild(active, controller);
    return controller;
  }

  // Gene - Dec, 21, 2026: avoid calling obtain() on cold snooze so finished schedules don't shift to tomorrow or double-schedule
  Future<IntervalRunController?> snoozeActiveOrRestored(
    Duration duration, {
    String? timerId,
    DatabaseService? databaseService,
    CuePlayer? cuePlayer,
    AlarmScheduler? scheduler,
    DateTime Function()? clock,
  }) async {
    final existing = active.value;
    if (existing != null && (timerId == null || existing.timer.id == timerId)) {
      existing.snooze(duration);
      return existing;
    }

    final db = databaseService ?? DatabaseService();
    IntervalTimer? timer;
    Map<String, dynamic>? savedSnapshot;
    final data = await db.getActiveIntervalSession();
    if (data != null && (timerId == null || data['timerId'] == timerId)) {
      savedSnapshot = data;
      final savedId = data['timerId'] as String?;
      if (savedId != null) {
        timer = await db.getIntervalTimer(savedId);
      }
      if (timer == null && data['timerJson'] is Map) {
        timer = IntervalTimer.fromJson(
          Map<String, dynamic>.from(data['timerJson'] as Map),
        );
      }
    }

    timer ??=
        (_lastCompletedTimer != null &&
                (timerId == null || _lastCompletedTimer!.id == timerId))
            ? _lastCompletedTimer
            : null;
    if (timer == null && timerId != null) {
      timer = await db.getIntervalTimer(timerId);
    }
    if (timer == null) {
      return null;
    }

    final resolvedCuePlayer = cuePlayer ?? _lastCuePlayer;
    final resolvedClock = clock ?? _lastClock;
    final resolvedScheduler =
        scheduler ??
        _lastScheduler ??
        _schedulerForTimer(timer.id, clock: resolvedClock);

    existing?.onClose();
    _lastCuePlayer = resolvedCuePlayer;
    _lastScheduler = resolvedScheduler;
    _lastClock = resolvedClock;

    final controller = IntervalRunController(
      timer: timer,
      cuePlayer: resolvedCuePlayer,
      scheduler: resolvedScheduler,
      clock: resolvedClock,
    );
    setAfterBuild(active, controller);
    if (savedSnapshot != null && savedSnapshot['allAlarmTimesMs'] is List) {
      controller.restoreFromSnapshot(savedSnapshot, syncAlarms: false);
      if (!controller.isCompleted.value) {
        controller.snooze(duration);
        return controller;
      }
    }
    controller.startSnoozeOnly(duration);
    return controller;
  }
}
