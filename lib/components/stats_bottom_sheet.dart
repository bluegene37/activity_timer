// Gene - Dec, 26, 2026: reusable multi-mode Stats & History bottom sheet with streaks, 7-day chart, and CSV export
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive.dart';
import 'package:intl/intl.dart';

import '../controllers/activity_list_controller.dart';
import '../models/brew_log_entry.dart';
import '../models/session_history.dart';
import '../services/database_service.dart';
import '../services/file_share_service.dart';
import '../services/locator.dart';
import '../services/stats_calculator.dart';
import '../services/ui_messenger.dart';
import '../theme/app_theme.dart';
import '../utils/time_format.dart';

class StatsBottomSheet extends StatefulWidget {
  const StatsBottomSheet({super.key});

  static Future<void> show(BuildContext context) {
    final theme = Theme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const StatsBottomSheet(),
    );
  }

  @override
  State<StatsBottomSheet> createState() => _StatsBottomSheetState();
}

class _StatsBottomSheetState extends State<StatsBottomSheet> {
  List<SessionHistory> _history = const [];
  List<BrewLogEntry> _brewLogs = const [];
  bool _loading = true;
  String _selectedMode = 'all'; // all, activity, brew, interval

  @override
  void initState() {
    super.initState();
    // Gene - Dec, 26, 2026: hydrate synchronously from already-open Hive boxes or ActivityListController so opening Stats has zero spinner flash
    if (Hive.isBoxOpen('session_history')) {
      final list =
          Hive.box<SessionHistory>('session_history').values.toList()
            ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
      _history = list;
      _loading = false;
    } else if (locator.isRegistered<ActivityListController>()) {
      _history = List.of(locator<ActivityListController>().sessionHistory);
      _loading = false;
    }
    if (Hive.isBoxOpen('brew_logs')) {
      final logs =
          Hive.box<BrewLogEntry>('brew_logs').values.toList()
            ..sort((a, b) => b.brewedAt.compareTo(a.brewedAt));
      _brewLogs = logs;
    }
    unawaited(_loadData());
  }

  Future<void> _loadData() async {
    final db = DatabaseService();
    final history = await db.getSessionHistory();
    final brewLogs = await db.getAllBrewLogs();
    if (!mounted) return;
    setState(() {
      _history = history;
      _brewLogs = brewLogs;
      _loading = false;
    });
  }

  Future<void> _exportCsv() async {
    if (_history.isEmpty) {
      UiMessenger().showMessage('No sessions to export yet.');
      return;
    }
    final csv = StatsCalculator.toCsv(_history);
    final now = DateTime.now();
    final dateTag =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final shared = await FileShareService().shareFile(
      fileName: 'activity_timer_history_$dateTag.csv',
      content: csv,
      mimeType: 'text/csv',
      subject: 'Activity Timer History ($dateTag)',
    );
    if (!shared) {
      await Clipboard.setData(ClipboardData(text: csv));
      UiMessenger().showMessage(
        'Session history CSV copied to clipboard.',
        title: 'Exported',
      );
    }
  }

  Future<void> _clearHistory() async {
    if (_history.isEmpty) return;
    final confirmed = await UiMessenger().confirm(
      title: 'Clear Session History?',
      message:
          'This removes all ${_history.length} logged sessions and resets streaks. '
          'Your saved routines, brews, and interval timers stay untouched.',
      confirmLabel: 'Clear',
      isDestructive: true,
    );
    if (!confirmed) return;
    await DatabaseService().clearSessionHistory();
    if (locator.isRegistered<ActivityListController>()) {
      await locator<ActivityListController>().loadSessionHistory();
    }
    await _loadData();
    UiMessenger().showMessage('Session history cleared.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.readableAccent(colorScheme.primary, isDark: isDark);
    final stats = StatsCalculator.compute(_history, brewLogs: _brewLogs);
    final filteredHistory =
        _selectedMode == 'all'
            ? _history
            : _history.where((e) => e.sessionType == _selectedMode).toList();
    final dateFormat = DateFormat('MMM d, h:mm a');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.94,
      builder:
          (context, scrollController) => SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.3,
                      ),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Stats & History',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('stats-export-csv'),
                      tooltip: 'Export history CSV',
                      icon: Icon(CupertinoIcons.share, size: 20, color: accent),
                      onPressed: _exportCsv,
                    ),
                    if (_history.isNotEmpty)
                      IconButton(
                        key: const Key('stats-clear-history'),
                        tooltip: 'Clear history',
                        icon: Icon(
                          CupertinoIcons.trash,
                          size: 19,
                          color: colorScheme.error,
                        ),
                        onPressed: _clearHistory,
                      ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 22,
                      ),
                      color: colorScheme.onSurfaceVariant,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  // KPI Row (responsive Wrap so 320px @ 2.0x never overflows)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 340;
                      final cardWidth =
                          wide
                              ? (constraints.maxWidth - 20) / 3
                              : (constraints.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: cardWidth,
                            child: _KpiCard(
                              label: 'Completed',
                              value: '${stats.totalSessions}',
                              caption: 'Sessions',
                              accent: accent,
                              isDark: isDark,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: _KpiCard(
                              label: 'Total Time',
                              value: TimeFormat.compact(stats.totalSeconds),
                              caption: 'Logged',
                              accent: accent,
                              isDark: isDark,
                            ),
                          ),
                          SizedBox(
                            width: wide ? cardWidth : constraints.maxWidth,
                            child: _KpiCard(
                              label: 'Streak',
                              value: '${stats.currentStreakDays}d',
                              caption: 'Best ${stats.longestStreakDays}d',
                              accent: AppTheme.readableAccent(
                                AppTheme.iosOrange,
                                isDark: isDark,
                              ),
                              isDark: isDark,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // 7-Day Rolling Activity Strip
                  _SevenDayChart(
                    buckets: stats.last7Days,
                    activeDays: stats.activeDaysLast7,
                    accent: accent,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 14),

                  // Mode Breakdown
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final tileWidth =
                          constraints.maxWidth >= 360
                              ? (constraints.maxWidth - 20) / 3
                              : constraints.maxWidth;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: tileWidth,
                            child: _ModeSplitCard(
                              title: 'Activities',
                              countLabel: '${stats.activitySessions} runs',
                              timeLabel: TimeFormat.compact(
                                stats.activitySeconds,
                              ),
                              extra:
                                  stats.fitnessSeconds > 0 ||
                                          stats.workSeconds > 0
                                      ? 'Fit ${TimeFormat.compact(stats.fitnessSeconds)} · Work ${TimeFormat.compact(stats.workSeconds)}'
                                      : null,
                              tint: AppTheme.iosOrange,
                              isDark: isDark,
                            ),
                          ),
                          SizedBox(
                            width: tileWidth,
                            child: _ModeSplitCard(
                              title: 'Coffee Brew',
                              countLabel: '${stats.brewSessions} cups',
                              timeLabel: TimeFormat.compact(stats.brewSeconds),
                              extra:
                                  stats.averageBrewRating != null
                                      ? 'Avg ${stats.averageBrewRating!.toStringAsFixed(1)}★ (${stats.brewLogCount} logs)'
                                      : null,
                              tint: const Color(0xFFB4402C),
                              isDark: isDark,
                            ),
                          ),
                          SizedBox(
                            width: tileWidth,
                            child: _ModeSplitCard(
                              title: 'Intervals',
                              countLabel: '${stats.intervalSessions} done',
                              timeLabel: TimeFormat.compact(
                                stats.intervalSeconds,
                              ),
                              tint: AppTheme.iosBlue,
                              isDark: isDark,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),

                  // History Filter Chips
                  Text(
                    'Recent Sessions',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final chip in const [
                        ('all', 'All'),
                        ('activity', 'Activities'),
                        ('brew', 'Brew'),
                        ('interval', 'Intervals'),
                      ])
                        ChoiceChip(
                          key: Key('stats-filter-${chip.$1}'),
                          label: Text(chip.$2),
                          selected: _selectedMode == chip.$1,
                          onSelected: (_) {
                            setState(() => _selectedMode = chip.$1);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (filteredHistory.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          _history.isEmpty
                              ? 'Complete a timer or brew to start tracking streaks and history.'
                              : 'No sessions logged in this category yet.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final item in filteredHistory.take(50))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBackground(isDark: isDark),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.separator(isDark: isDark),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            children: [
                              _ModeIconBadge(
                                sessionType: item.sessionType,
                                isDark: isDark,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      dateFormat.format(item.completedAt),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                TimeFormat.compact(item.totalDurationInSeconds),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ],
            ),
          ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.accent,
    required this.isDark,
  });

  final String label;
  final String value;
  final String caption;
  final Color accent;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground(isDark: isDark),
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: AppTheme.separator(isDark: isDark),
          width: 0.8,
        ),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: accent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SevenDayChart extends StatelessWidget {
  const _SevenDayChart({
    required this.buckets,
    required this.activeDays,
    required this.accent,
    required this.isDark,
  });

  final List<DailyActivityBucket> buckets;
  final int activeDays;
  final Color accent;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxSeconds = buckets.fold<int>(
      1,
      (best, b) => math.max(best, b.totalSeconds),
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground(isDark: isDark),
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: AppTheme.separator(isDark: isDark),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Last 7 Days',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$activeDays / 7 active days',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < buckets.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 54,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor:
                                  buckets[i].totalSeconds == 0
                                      ? 0.08
                                      : (buckets[i].totalSeconds / maxSeconds)
                                          .clamp(0.18, 1.0),
                              child: Container(
                                width: 16,
                                decoration: BoxDecoration(
                                  color:
                                      buckets[i].totalSeconds == 0
                                          ? theme.colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.16)
                                          : (i == buckets.length - 1
                                              ? accent
                                              : accent.withValues(alpha: 0.65)),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          buckets[i].weekdayLabel,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight:
                                i == buckets.length - 1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                            color:
                                i == buckets.length - 1
                                    ? accent
                                    : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeSplitCard extends StatelessWidget {
  const _ModeSplitCard({
    required this.title,
    required this.countLabel,
    required this.timeLabel,
    required this.tint,
    required this.isDark,
    this.extra,
  });

  final String title;
  final String countLabel;
  final String timeLabel;
  final String? extra;
  final Color tint;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final readable = AppTheme.readableAccent(tint, isDark: isDark);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: readable,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            timeLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: readable,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            countLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          if (extra != null) ...[
            const SizedBox(height: 2),
            Text(
              extra!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeIconBadge extends StatelessWidget {
  const _ModeIconBadge({required this.sessionType, required this.isDark});

  final String sessionType;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (sessionType) {
      'brew' => (Icons.coffee, const Color(0xFFB4402C)),
      'interval' => (CupertinoIcons.bell_fill, AppTheme.iosBlue),
      _ => (CupertinoIcons.timer_fill, AppTheme.iosOrange),
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        icon,
        size: 18,
        color: AppTheme.readableAccent(color, isDark: isDark),
      ),
    );
  }
}
