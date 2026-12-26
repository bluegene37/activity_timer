// Gene - Dec, 26, 2026: unit tests for StatsCalculator streaks, 7-day rolling buckets, mode splits, and CSV export
import 'package:activity_timer/models/brew_log_entry.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/services/stats_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

SessionHistory _entry({
  required DateTime at,
  int seconds = 180,
  String type = 'activity',
  String category = 'fitness',
  String title = 'Session',
}) => SessionHistory(
  title: title,
  completedAt: at,
  totalDurationInSeconds: seconds,
  sessionType: type,
  category: category,
);

void main() {
  group('StatsCalculator', () {
    test(
      'computes current streak ending today and longest streak across gaps',
      () {
        final now = DateTime(2026, 12, 26, 14, 0);
        final history = [
          // Older 4-day streak (Dec 10..13)
          _entry(at: DateTime(2026, 12, 10, 9)),
          _entry(at: DateTime(2026, 12, 11, 9)),
          _entry(at: DateTime(2026, 12, 12, 9)),
          _entry(at: DateTime(2026, 12, 13, 9)),
          // Current 3-day streak (Dec 24..26) with duplicate sessions on Dec 26
          _entry(at: DateTime(2026, 12, 24, 8), type: 'brew', seconds: 210),
          _entry(at: DateTime(2026, 12, 25, 8), type: 'interval', seconds: 600),
          _entry(
            at: DateTime(2026, 12, 26, 7),
            type: 'activity',
            category: 'fitness',
            seconds: 300,
          ),
          _entry(
            at: DateTime(2026, 12, 26, 11),
            type: 'activity',
            category: 'work',
            seconds: 900,
          ),
        ];

        final stats = StatsCalculator.compute(history, now: now);
        expect(stats.totalSessions, 8);
        expect(stats.currentStreakDays, 3);
        expect(stats.longestStreakDays, 4);
        expect(stats.activeDaysLast7, 3);
        expect(stats.activitySessions, 6);
        expect(stats.brewSessions, 1);
        expect(stats.intervalSessions, 1);
        expect(stats.fitnessSeconds, 4 * 180 + 300);
        expect(stats.workSeconds, 900);
        expect(stats.brewSeconds, 210);
        expect(stats.intervalSeconds, 600);
        expect(stats.last7Days, hasLength(7));
        expect(stats.last7Days.last.date, DateTime(2026, 12, 26));
        expect(stats.last7Days.last.totalSeconds, 1200);
        expect(stats.last7Days.last.sessionCount, 2);
      },
    );

    test(
      'keeps current streak alive when last session was yesterday, resets at 2 days ago',
      () {
        final now = DateTime(2026, 12, 26, 10, 0);

        final yesterdayOnly = StatsCalculator.compute([
          _entry(at: DateTime(2026, 12, 24, 9)),
          _entry(at: DateTime(2026, 12, 25, 9)),
        ], now: now);
        expect(yesterdayOnly.currentStreakDays, 2);
        expect(yesterdayOnly.longestStreakDays, 2);

        final twoDaysAgo = StatsCalculator.compute([
          _entry(at: DateTime(2026, 12, 23, 9)),
          _entry(at: DateTime(2026, 12, 24, 9)),
        ], now: now);
        expect(twoDaysAgo.currentStreakDays, 0);
        expect(twoDaysAgo.longestStreakDays, 2);
      },
    );

    test('computes average brew dial-in rating and RFC-4180 CSV export', () {
      final logs = [
        BrewLogEntry(
          recipeId: 'r1',
          recipeName: 'V60',
          method: BrewMethod.v60,
          doseGrams: 18,
          ratio: 16,
          waterGrams: 288,
          actualSeconds: 170,
          targetSeconds: 170,
          rating: 4,
          tasteDirection: BrewTasteDirection.balanced,
        ),
        BrewLogEntry(
          recipeId: 'r1',
          recipeName: 'V60',
          method: BrewMethod.v60,
          doseGrams: 18,
          ratio: 16,
          waterGrams: 288,
          actualSeconds: 175,
          targetSeconds: 170,
          rating: 5,
          tasteDirection: BrewTasteDirection.balanced,
        ),
      ];
      final history = [
        _entry(
          at: DateTime(2026, 12, 26, 8, 30),
          title: 'Morning "V60", Kenya',
          type: 'brew',
          seconds: 175,
        ),
      ];

      final stats = StatsCalculator.compute(
        history,
        brewLogs: logs,
        now: DateTime(2026, 12, 26, 12),
      );
      expect(stats.brewLogCount, 2);
      expect(stats.averageBrewRating, closeTo(4.5, 0.001));

      final csv = StatsCalculator.toCsv(history);
      expect(
        csv,
        contains(
          'completed_at,mode,category,title,duration_seconds,items,loops',
        ),
      );
      expect(csv, contains('"Morning ""V60"", Kenya"'));
    });
  });
}
