// Gene - Dec, 26, 2026: pure-Dart analytics engine for streaks, 7-day activity buckets, mode splits, and CSV export
import 'package:intl/intl.dart';

import '../models/brew_log_entry.dart';
import '../models/session_history.dart';

class DailyActivityBucket {
  const DailyActivityBucket({
    required this.date,
    required this.weekdayLabel,
    required this.totalSeconds,
    required this.sessionCount,
  });

  final DateTime date;
  final String weekdayLabel;
  final int totalSeconds;
  final int sessionCount;
}

class UsageStatsSnapshot {
  const UsageStatsSnapshot({
    required this.totalSessions,
    required this.totalSeconds,
    required this.currentStreakDays,
    required this.longestStreakDays,
    required this.activeDaysLast7,
    required this.last7Days,
    required this.activitySessions,
    required this.activitySeconds,
    required this.fitnessSeconds,
    required this.workSeconds,
    required this.customSeconds,
    required this.brewSessions,
    required this.brewSeconds,
    required this.brewLogCount,
    required this.averageBrewRating,
    required this.intervalSessions,
    required this.intervalSeconds,
  });

  final int totalSessions;
  final int totalSeconds;
  final int currentStreakDays;
  final int longestStreakDays;
  final int activeDaysLast7;
  final List<DailyActivityBucket> last7Days;

  final int activitySessions;
  final int activitySeconds;
  final int fitnessSeconds;
  final int workSeconds;
  final int customSeconds;

  final int brewSessions;
  final int brewSeconds;
  final int brewLogCount;
  final double? averageBrewRating;

  final int intervalSessions;
  final int intervalSeconds;
}

class StatsCalculator {
  StatsCalculator._();

  static DateTime _dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static UsageStatsSnapshot compute(
    List<SessionHistory> history, {
    List<BrewLogEntry> brewLogs = const [],
    DateTime? now,
  }) {
    final today = _dayOnly(now ?? DateTime.now());
    final weekdayFmt = DateFormat('E');

    var totalSeconds = 0;
    var activitySessions = 0;
    var activitySeconds = 0;
    var fitnessSeconds = 0;
    var workSeconds = 0;
    var customSeconds = 0;
    var brewSessions = 0;
    var brewSeconds = 0;
    var intervalSessions = 0;
    var intervalSeconds = 0;

    final activeDays = <DateTime>{};
    final secondsByDay = <DateTime, int>{};
    final countsByDay = <DateTime, int>{};

    for (final entry in history) {
      final secs =
          entry.totalDurationInSeconds < 0 ? 0 : entry.totalDurationInSeconds;
      totalSeconds += secs;
      final day = _dayOnly(entry.completedAt);
      activeDays.add(day);
      secondsByDay[day] = (secondsByDay[day] ?? 0) + secs;
      countsByDay[day] = (countsByDay[day] ?? 0) + 1;

      switch (entry.sessionType) {
        case 'brew':
          brewSessions++;
          brewSeconds += secs;
        case 'interval':
          intervalSessions++;
          intervalSeconds += secs;
        default:
          activitySessions++;
          activitySeconds += secs;
          switch (entry.category.toLowerCase()) {
            case 'fitness':
              fitnessSeconds += secs;
            case 'work':
              workSeconds += secs;
            default:
              customSeconds += secs;
          }
      }
    }

    // Current streak: active today or yesterday keeps the streak alive.
    var currentStreak = 0;
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    DateTime? cursor;
    if (activeDays.contains(today)) {
      cursor = today;
    } else if (activeDays.contains(yesterday)) {
      cursor = yesterday;
    }
    while (cursor != null && activeDays.contains(cursor)) {
      currentStreak++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }

    // Longest streak across all distinct local calendar days.
    var longestStreak = 0;
    if (activeDays.isNotEmpty) {
      final sortedDays = activeDays.toList()..sort();
      var run = 1;
      longestStreak = 1;
      for (var i = 1; i < sortedDays.length; i++) {
        final prev = sortedDays[i - 1];
        final expectedNext = DateTime(prev.year, prev.month, prev.day + 1);
        if (sortedDays[i] == expectedNext) {
          run++;
          if (run > longestStreak) longestStreak = run;
        } else {
          run = 1;
        }
      }
    }

    // 7-day rolling window ending today.
    final last7Days = <DailyActivityBucket>[];
    var activeDaysLast7 = 0;
    for (var offset = 6; offset >= 0; offset--) {
      final day = DateTime(today.year, today.month, today.day - offset);
      final secs = secondsByDay[day] ?? 0;
      final count = countsByDay[day] ?? 0;
      if (count > 0) activeDaysLast7++;
      last7Days.add(
        DailyActivityBucket(
          date: day,
          weekdayLabel: weekdayFmt.format(day).substring(0, 1),
          totalSeconds: secs,
          sessionCount: count,
        ),
      );
    }

    double? avgBrewRating;
    if (brewLogs.isNotEmpty) {
      final sum = brewLogs.fold<int>(0, (acc, e) => acc + e.rating);
      avgBrewRating = sum / brewLogs.length;
    }

    return UsageStatsSnapshot(
      totalSessions: history.length,
      totalSeconds: totalSeconds,
      currentStreakDays: currentStreak,
      longestStreakDays: longestStreak,
      activeDaysLast7: activeDaysLast7,
      last7Days: last7Days,
      activitySessions: activitySessions,
      activitySeconds: activitySeconds,
      fitnessSeconds: fitnessSeconds,
      workSeconds: workSeconds,
      customSeconds: customSeconds,
      brewSessions: brewSessions,
      brewSeconds: brewSeconds,
      brewLogCount: brewLogs.length,
      averageBrewRating: avgBrewRating,
      intervalSessions: intervalSessions,
      intervalSeconds: intervalSeconds,
    );
  }

  static String toCsv(List<SessionHistory> history) {
    final buffer = StringBuffer(
      'completed_at,mode,category,title,duration_seconds,items,loops\n',
    );
    for (final entry in history) {
      buffer.writeln(
        [
          _csvCell(entry.completedAt.toIso8601String()),
          _csvCell(entry.sessionType),
          _csvCell(entry.category),
          _csvCell(entry.title),
          '${entry.totalDurationInSeconds}',
          '${entry.itemCount}',
          '${entry.loopCount}',
        ].join(','),
      );
    }
    return buffer.toString();
  }

  static String _csvCell(String raw) {
    if (raw.contains(',') ||
        raw.contains('"') ||
        raw.contains('\n') ||
        raw.contains('\r')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }
}
