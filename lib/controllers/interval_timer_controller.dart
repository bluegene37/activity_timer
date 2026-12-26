import 'package:signals/signals_flutter.dart';

import '../models/interval_timer.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
import '../services/database_service.dart';
// Gene - Nov, 8, 2026: Added IntervalSessionService import to arm/disarm schedules directly from the card switch.
import '../services/interval_session_service.dart';
import '../services/ui_messenger.dart';

class IntervalTimerController {
  final _databaseService = DatabaseService();

  // Reactive variables
  final intervalTimers = listSignal<IntervalTimer>([]);
  final isLoading = signal(true);
  // Gene - Dec, 26, 2026: search, mode/status filter, and favorites support for interval timers
  final searchQuery = signal('');
  final selectedFilter = signal(
    'all',
  ); // all, favorites, armed, interval, fixed

  List<IntervalTimer> get filteredTimers {
    final query = searchQuery.value.trim().toLowerCase();
    final filter = selectedFilter.value;
    final matched =
        intervalTimers.where((timer) {
          final matchesFilter = switch (filter) {
            'favorites' => timer.isFavorite,
            'armed' => timer.isActive,
            'interval' => !timer.isPointInTime,
            'fixed' => timer.isPointInTime,
            _ => true,
          };
          if (!matchesFilter) return false;
          if (query.isEmpty) return true;
          return timer.name.toLowerCase().contains(query) ||
              timer.intervalString.toLowerCase().contains(query) ||
              timer.recurrenceLabel.toLowerCase().contains(query);
        }).toList();
    return [
      ...matched.where((t) => t.isFavorite),
      ...matched.where((t) => !t.isFavorite),
    ];
  }

  void setSearchQuery(String query) {
    searchQuery.value = query;
  }

  void setFilter(String filter) {
    selectedFilter.value = filter;
  }

  Future<void> toggleFavorite(IntervalTimer timer) async {
    timer.isFavorite = !timer.isFavorite;
    try {
      await _databaseService.updateIntervalTimer(timer);
      intervalTimers.value = List.of(intervalTimers);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update favorite: $e',
        title: 'Error',
      );
    }
  }

  void onInit() {
    loadIntervalTimers();
  }

  Future<void> loadIntervalTimers() async {
    isLoading.value = true;
    try {
      final timers = await _databaseService.getAllIntervalTimers();
      timers.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      intervalTimers.value = List.of(timers);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to load interval timers: $e',
        title: 'Error',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addNewIntervalTimer() async {
    final now = DateTime.now();
    final startTime = DateTime(now.year, now.month, now.day, now.hour, 0);
    final endTime = startTime.add(const Duration(hours: 8));

    final result = await AppPages.push<dynamic>(
      Routes.editIntervalTimer,
      extra: (
        timer: IntervalTimer(
          name: 'New Interval Timer',
          startTime: startTime,
          endTime: endTime,
          intervalValue: 1,
          intervalType: IntervalType.hour,
        ),
        isNew: true,
      ),
    );

    if (result == true) {
      await refreshTimers();
    }
  }

  // Gene - Nov, 22, 2026: Clear active interval session and disarm OS alarms when deleting the currently running timer.
  // Future<void> deleteIntervalTimer(String id) async {
  //   try {
  //     await _databaseService.deleteIntervalTimer(id);
  //     intervalTimers.removeWhere((timer) => timer.id == id);
  //
  //     // Delay snackbar slightly to ensure any dialog has closed
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage('Interval timer deleted', title: 'Success');
  //   } catch (e) {
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage(
  //       'Failed to delete interval timer: $e',
  //       title: 'Error',
  //     );
  //   }
  // }
  // Gene - Dec, 21, 2026: disarm the deleted timer's slot even if another alert is focused
  // Future<void> deleteIntervalTimer(String id) async {
  //   try {
  //     if (IntervalSessionService().active.value?.timer.id == id) {
  //       IntervalSessionService().clear(timerId: id);
  //     }
  //     await _databaseService.deleteIntervalTimer(id);
  //     intervalTimers.removeWhere((timer) => timer.id == id);
  //
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage('Interval timer deleted', title: 'Success');
  //   } catch (e) {
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage(
  //       'Failed to delete interval timer: $e',
  //       title: 'Error',
  //     );
  //   }
  // }
  Future<void> deleteIntervalTimer(String id) async {
    try {
      await IntervalSessionService().disarmTimer(id);
      await _databaseService.deleteIntervalTimer(id);
      intervalTimers.removeWhere((timer) => timer.id == id);

      // Delay snackbar slightly to ensure any dialog has closed
      await Future<void>.delayed(const Duration(milliseconds: 100));
      UiMessenger().showMessage('Interval timer deleted', title: 'Success');
    } catch (e) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      UiMessenger().showMessage(
        'Failed to delete interval timer: $e',
        title: 'Error',
      );
    }
  }

  Future<void> refreshTimers() async {
    await loadIntervalTimers();
  }

  // Gene - Dec, 21, 2026: let multiple interval and time alerts stay armed at the same time
  // Future<void> toggleTimerActive(IntervalTimer timer, bool active) async {
  //   try {
  //     timer.isActive = active;
  //     timer.updatedAt = DateTime.now();
  //     await _databaseService.updateIntervalTimer(timer);
  //
  //     if (active) {
  //       for (final other in intervalTimers) {
  //         if (other.id != timer.id && other.isActive) {
  //           other.isActive = false;
  //           await _databaseService.updateIntervalTimer(other);
  //         }
  //       }
  //       IntervalSessionService().obtain(timer);
  //       UiMessenger().showMessage(
  //         'Armed "${timer.name}" (${timer.recurrenceLabel})',
  //         title: 'Alert Armed',
  //       );
  //     } else {
  //       final running = IntervalSessionService().active.value;
  //       if (running != null && running.timer.id == timer.id) {
  //         IntervalSessionService().clear();
  //       }
  //     }
  //     intervalTimers.value = List.of(intervalTimers);
  //   } catch (e) {
  //     UiMessenger().showMessage(
  //       'Failed to update alert state: $e',
  //       title: 'Error',
  //     );
  //   }
  // }
  Future<void> toggleTimerActive(IntervalTimer timer, bool active) async {
    try {
      timer.isActive = active;
      timer.updatedAt = DateTime.now();
      await _databaseService.updateIntervalTimer(timer);

      if (active) {
        await IntervalSessionService().armTimer(timer);
        UiMessenger().showMessage(
          'Armed "${timer.name}" (${timer.recurrenceLabel})',
          title: 'Alert Armed',
        );
      } else {
        await IntervalSessionService().disarmTimer(timer.id);
      }
      intervalTimers.value = List.of(intervalTimers);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update alert state: $e',
        title: 'Error',
      );
    }
  }

  // Gene - Dec, 22, 2026: stop a running or armed interval timer from the list card
  Future<void> stopIntervalTimer(IntervalTimer timer) async {
    try {
      timer.isActive = false;
      timer.updatedAt = DateTime.now();
      intervalTimers.set(List<IntervalTimer>.of(intervalTimers), force: true);
      await IntervalSessionService().disarmTimer(timer.id);
      await _databaseService.updateIntervalTimer(timer);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to stop interval timer: $e',
        title: 'Error',
      );
    }
  }
}
