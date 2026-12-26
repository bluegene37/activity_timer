import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// Gene - Dec, 26, 2026: stats formatting moved to StatsBottomSheet
// import 'package:intl/intl.dart';
import 'package:signals/signals_flutter.dart';
// Gene - Dec, 21, 2026: tag quick timers with a quick- id prefix
import 'package:uuid/uuid.dart';

// Gene - Dec, 26, 2026: import unified Share/Import sheets, StatsBottomSheet, and PortableCodec
import '../components/share_import_sheets.dart';
import '../components/stats_bottom_sheet.dart';
import '../controllers/activity_list_controller.dart';
import '../models/activity_timer.dart';
// Gene - Nov, 8, 2026: Added IntervalPhase import for Quick Countdown Timer steps.
import '../models/interval_phase.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
import '../services/database_service.dart';
import '../services/locator.dart';
import '../services/portable_codec.dart';
import '../theme/app_theme.dart';

/// Actions offered in a routine card's overflow menu.
enum _RoutineAction {
  edit('Edit Name', CupertinoIcons.pencil),
  duplicate('Duplicate Routine', CupertinoIcons.doc_on_doc),
  // Gene - Dec, 26, 2026: open unified QR + JSON share sheet
  // share('Copy JSON to Share', CupertinoIcons.share),
  share('Share / QR', CupertinoIcons.share),
  delete('Delete', CupertinoIcons.trash, isDestructive: true);

  const _RoutineAction(this.label, this.icon, {this.isDestructive = false});

  final String label;
  final IconData icon;
  final bool isDestructive;
}

class ActivityListScreen extends StatelessWidget {
  const ActivityListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = locator<ActivityListController>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        // Gene - Nov, 14, 2026: Increase bottom list padding so cards clear 48pt FAB and stacked floaters, and use contrast-safe header icon color.
        // child: SingleChildScrollView(
        //   padding: const EdgeInsets.only(
        //     left: 20.0,
        //     right: 20.0,
        //     top: 12.0,
        //     bottom: 100.0,
        //   ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: 20.0,
            right: 20.0,
            top: 12.0,
            bottom: 140.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // iOS Large Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colorScheme.primary,
                          colorScheme.primary.withValues(alpha: 0.8),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    // Gene - Nov, 14, 2026: Derive contrast-safe icon foreground from primary color.
                    // child: const Icon(
                    //   CupertinoIcons.flame_fill,
                    //   color: Colors.white,
                    //   size: 26,
                    // ),
                    child: Icon(
                      CupertinoIcons.flame_fill,
                      color: AppTheme.onColor(colorScheme.primary),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Activity Timer',
                          style: textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'For Athletes & Focused Workers',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Gene - Dec, 26, 2026: expose unified Import button next to Stats in header
                  IconButton(
                    key: const Key('activities-import-btn'),
                    icon: Icon(
                      CupertinoIcons.square_arrow_down,
                      color: colorScheme.onSurfaceVariant,
                      size: 22,
                    ),
                    onPressed:
                        () => unawaited(
                          ImportItemSheet.show(
                            context,
                            hintKind: PortableItemKind.routine,
                          ),
                        ),
                    tooltip: 'Import Routine',
                  ),
                  IconButton(
                    icon: Icon(
                      CupertinoIcons.chart_bar_alt_fill,
                      color: AppTheme.readableAccent(
                        colorScheme.primary,
                        isDark: isDark,
                      ),
                      size: 22,
                    ),
                    onPressed: () => _showStatsBottomSheet(context, controller),
                    tooltip: 'Session History & Stats',
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Gene - Nov, 8, 2026: Added Quick Countdown Timer card for instant 1-tap timers (1m, 3m, 5m, 10m, 15m, 30m) and custom H:M:S countdowns without creating a multi-step routine.
              _buildQuickTimerCard(context, isDark, colorScheme, textTheme),
              const SizedBox(height: 14),

              // iOS Styled Search Bar
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: TextField(
                  onChanged: controller.setSearchQuery,
                  style: TextStyle(fontSize: 15, color: colorScheme.onSurface),
                  decoration: InputDecoration(
                    hintText: 'Search routines...',
                    hintStyle: TextStyle(
                      fontSize: 15,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    prefixIcon: Icon(
                      CupertinoIcons.search,
                      color: colorScheme.onSurfaceVariant,
                      size: 18,
                    ),
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Category Filter Bar (Segmented Control)
              // Gene - Nov, 14, 2026: Prevent segment label wrapping/overflow at narrow widths & accessibility text scales.
              // SignalBuilder(
              //   builder:
              //       (_) => SizedBox(
              //         width: double.infinity,
              //         child: SegmentedButton<String>(
              //           segments: const [
              //             ButtonSegment(
              //               value: 'all',
              //               label: Text('All'),
              //               icon: Icon(
              //                 CupertinoIcons.square_grid_2x2,
              //                 size: 16,
              //               ),
              //             ),
              //             ButtonSegment(
              //               value: 'fitness',
              //               label: Text('Fitness'),
              //               icon: Icon(CupertinoIcons.bolt_fill, size: 16),
              //             ),
              //             ButtonSegment(
              //               value: 'work',
              //               label: Text('Work'),
              //               icon: Icon(CupertinoIcons.briefcase_fill, size: 16),
              //             ),
              //           ],
              //           selected: {controller.selectedCategory.value},
              //           onSelectionChanged: (selection) {
              //             HapticFeedback.selectionClick();
              //             controller.setCategory(selection.first);
              //           },
              //           style: SegmentedButton.styleFrom(
              //             selectedBackgroundColor: colorScheme.primary
              //                 .withValues(alpha: 0.18),
              //             selectedForegroundColor: colorScheme.primary,
              //             side: BorderSide(
              //               color: AppTheme.separator(isDark: isDark),
              //               width: 0.8,
              //             ),
              //             shape: RoundedRectangleBorder(
              //               borderRadius: BorderRadius.circular(10),
              //             ),
              //           ),
              //         ),
              //       ),
              // ),
              // Gene - Dec, 26, 2026: switch category filter to responsive Wrap chips so Favorites fits cleanly at 320px @ 2.0x
              // SignalBuilder(
              //   builder:
              //       (_) => SizedBox(
              //         width: double.infinity,
              //         child: SegmentedButton<String>(
              //           segments: const [
              //             ButtonSegment(
              //               value: 'all',
              //               label: Text(
              //                 'All',
              //                 maxLines: 1,
              //                 softWrap: false,
              //                 overflow: TextOverflow.ellipsis,
              //               ),
              //               icon: Icon(
              //                 CupertinoIcons.square_grid_2x2,
              //                 size: 16,
              //               ),
              //             ),
              //             ButtonSegment(
              //               value: 'fitness',
              //               label: Text(
              //                 'Fitness',
              //                 maxLines: 1,
              //                 softWrap: false,
              //                 overflow: TextOverflow.ellipsis,
              //               ),
              //               icon: Icon(CupertinoIcons.bolt_fill, size: 16),
              //             ),
              //             ButtonSegment(
              //               value: 'work',
              //               label: Text(
              //                 'Work',
              //                 maxLines: 1,
              //                 softWrap: false,
              //                 overflow: TextOverflow.ellipsis,
              //               ),
              //               icon: Icon(CupertinoIcons.briefcase_fill, size: 16),
              //             ),
              //           ],
              //           selected: {controller.selectedCategory.value},
              //           onSelectionChanged: (selection) {
              //             HapticFeedback.selectionClick();
              //             controller.setCategory(selection.first);
              //           },
              //           style: SegmentedButton.styleFrom(
              //             padding: const EdgeInsets.symmetric(horizontal: 6),
              //             selectedBackgroundColor: colorScheme.primary
              //                 .withValues(alpha: 0.18),
              //             selectedForegroundColor: AppTheme.readableAccent(
              //               colorScheme.primary,
              //               isDark: isDark,
              //             ),
              //             side: BorderSide(
              //               color: AppTheme.separator(isDark: isDark),
              //               width: 0.8,
              //             ),
              //             shape: RoundedRectangleBorder(
              //               borderRadius: BorderRadius.circular(10),
              //             ),
              //           ),
              //         ),
              //       ),
              // ),
              SignalBuilder(
                builder: (_) {
                  final selected = controller.selectedCategory.value;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final chip in const [
                        ('all', 'All', CupertinoIcons.square_grid_2x2),
                        ('favorites', 'Favorites', CupertinoIcons.star_fill),
                        ('fitness', 'Fitness', CupertinoIcons.bolt_fill),
                        ('work', 'Work', CupertinoIcons.briefcase_fill),
                      ])
                        ChoiceChip(
                          key: Key('activity-filter-${chip.$1}'),
                          avatar: Icon(chip.$3, size: 15),
                          label: Text(chip.$2),
                          selected: selected == chip.$1,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            controller.setCategory(chip.$1);
                          },
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 22),

              // Routines Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Your Routines',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Flexible on both sides: at accessibility text sizes the
                  // heading and the button together are wider than a 320pt
                  // phone, and an unbounded button pushed the row off-screen.
                  Flexible(
                    child: TextButton.icon(
                      onPressed:
                          () => _showPresetsBottomSheet(context, controller),
                      icon: Icon(
                        CupertinoIcons.sparkles,
                        size: 16,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                      ),
                      label: Text(
                        'Explore Presets',
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppTheme.readableAccent(
                            colorScheme.primary,
                            isDark: isDark,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Activity List (iOS Inset Grouped style)
              SignalBuilder(
                builder: (_) {
                  if (controller.isLoading.value) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: CupertinoActivityIndicator(radius: 14),
                      ),
                    );
                  }

                  final list = controller.filteredSequences;

                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Column(
                          children: [
                            Icon(
                              CupertinoIcons.timer,
                              size: 56,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              controller.sequences.isEmpty
                                  ? 'No routines created yet'
                                  : 'No routines match your filter',
                              style: textTheme.titleMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed:
                                  () => _showPresetsBottomSheet(
                                    context,
                                    controller,
                                  ),
                              icon: const Icon(
                                CupertinoIcons.sparkles,
                                size: 18,
                              ),
                              label: const Text('Add from Preset Library'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: list.length,
                    separatorBuilder:
                        (context, index) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final sequence = list[index];
                      final originalIndex = controller.sequences.indexOf(
                        sequence,
                      );
                      // Gene - Dec, 26, 2026: include finite round count in routine total duration
                      // final totalDuration = controller.formatTotalDuration(
                      //   sequence.totalDuration,
                      // );
                      final totalDuration = controller.formatTotalDuration(
                        sequence.totalDurationWithRounds,
                      );
                      final isFitness = sequence.category == 'fitness';
                      final isWork = sequence.category == 'work';

                      final categoryColor =
                          isFitness
                              ? AppTheme.iosOrange
                              : isWork
                              ? AppTheme.iosBlue
                              : colorScheme.primary;

                      return DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppTheme.cardBackground(isDark: isDark),
                          borderRadius: BorderRadius.circular(
                            AppTheme.cardRadius,
                          ),
                          border: Border.all(
                            color: AppTheme.separator(isDark: isDark),
                            width: 0.8,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Card Top: Name + Category badge + Menu
                              Row(
                                children: [
                                  // Gene - Dec, 26, 2026: use Wrap for routine title and category badge so adding the favorite star never overflows at 320px @ 2.0x
                                  // Expanded(
                                  //   child: Row(
                                  //     children: [
                                  //       Flexible(
                                  //         child: Text(
                                  //           sequence.name,
                                  //           style: textTheme.titleMedium
                                  //               ?.copyWith(
                                  //                 fontWeight: FontWeight.w700,
                                  //                 letterSpacing: -0.2,
                                  //               ),
                                  //           overflow: TextOverflow.ellipsis,
                                  //         ),
                                  //       ),
                                  //       const SizedBox(width: 8),
                                  //       _buildSmallCategoryBadge(
                                  //         switch (sequence.category
                                  //             .toLowerCase()) {
                                  //           'fitness' => 'FITNESS',
                                  //           'work' => 'WORK',
                                  //           _ => 'CUSTOM',
                                  //         },
                                  //         AppTheme.readableAccent(
                                  //           categoryColor,
                                  //           isDark: isDark,
                                  //         ),
                                  //       ),
                                  //     ],
                                  //   ),
                                  // ),
                                  Expanded(
                                    child: Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                          sequence.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.2,
                                              ),
                                        ),
                                        _buildSmallCategoryBadge(
                                          switch (sequence.category
                                              .toLowerCase()) {
                                            'fitness' => 'FITNESS',
                                            'work' => 'WORK',
                                            _ => 'CUSTOM',
                                          },
                                          AppTheme.readableAccent(
                                            categoryColor,
                                            isDark: isDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Gene - Dec, 26, 2026: favorite star button on each routine card
                                  IconButton(
                                    key: Key(
                                      'activity-favorite-${sequence.id}',
                                    ),
                                    tooltip:
                                        sequence.isFavorite
                                            ? 'Remove ${sequence.name} from favorites'
                                            : 'Favorite ${sequence.name}',
                                    icon: Icon(
                                      sequence.isFavorite
                                          ? CupertinoIcons.star_fill
                                          : CupertinoIcons.star,
                                      size: 19,
                                      color:
                                          sequence.isFavorite
                                              ? AppTheme.readableAccent(
                                                AppTheme.iosOrange,
                                                isDark: isDark,
                                              )
                                              : colorScheme.onSurfaceVariant,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      unawaited(
                                        controller.toggleFavorite(sequence),
                                      );
                                    },
                                  ),
                                  PopupMenuButton<_RoutineAction>(
                                    icon: Icon(
                                      CupertinoIcons.ellipsis,
                                      size: 18,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    onSelected: (action) {
                                      switch (action) {
                                        case _RoutineAction.edit:
                                          _showEditDialog(
                                            context,
                                            controller,
                                            originalIndex,
                                          );
                                        case _RoutineAction.duplicate:
                                          controller.duplicateSequence(
                                            originalIndex,
                                          );
                                        case _RoutineAction.share:
                                          // Gene - Dec, 26, 2026: open unified Share / QR sheet instead of clipboard-only export
                                          // controller.exportSequenceToClipboard(
                                          //   sequence,
                                          // );
                                          unawaited(
                                            ShareItemSheet.show(
                                              context,
                                              PortableItem.routine(sequence),
                                            ),
                                          );
                                        case _RoutineAction.delete:
                                          _showDeleteDialog(
                                            context,
                                            controller,
                                            originalIndex,
                                            sequence.name,
                                          );
                                      }
                                    },
                                    itemBuilder:
                                        (context) => [
                                          for (final action
                                              in _RoutineAction.values)
                                            PopupMenuItem(
                                              value: action,
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    action.icon,
                                                    size: 18,
                                                    color:
                                                        action.isDestructive
                                                            ? (isDark
                                                                ? Colors
                                                                    .redAccent
                                                                : const Color(
                                                                  0xFFD70015,
                                                                ))
                                                            : null,
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Text(
                                                    action.label,
                                                    style:
                                                        action.isDestructive
                                                            ? TextStyle(
                                                              color:
                                                                  isDark
                                                                      ? Colors
                                                                          .redAccent
                                                                      : const Color(
                                                                        0xFFD70015,
                                                                      ),
                                                            )
                                                            : null,
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                  ),
                                ],
                              ),

                              if (sequence.description != null &&
                                  sequence.description!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  sequence.description!,
                                  style: textTheme.bodyMedium,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],

                              const SizedBox(height: 12),

                              // Meta Info Row
                              // Gene - Nov, 14, 2026: Replace unwrapped Meta Info Row with Wrap so routine metadata badges wrap cleanly without right overflow on narrow viewports or large text scales.
                              // Row(
                              //   children: [
                              //     Icon(
                              //       CupertinoIcons.stopwatch,
                              //       size: 14,
                              //       color: colorScheme.onSurfaceVariant,
                              //     ),
                              //     const SizedBox(width: 4),
                              //     Text(
                              //       totalDuration,
                              //       style: textTheme.bodySmall?.copyWith(
                              //         fontWeight: FontWeight.w700,
                              //       ),
                              //     ),
                              //     const SizedBox(width: 10),
                              //     Text('•', style: textTheme.bodySmall),
                              //     const SizedBox(width: 10),
                              //     Icon(
                              //       CupertinoIcons.list_number,
                              //       size: 14,
                              //       color: colorScheme.onSurfaceVariant,
                              //     ),
                              //     const SizedBox(width: 4),
                              //     Text(
                              //       '${sequence.timers.length} steps',
                              //       style: textTheme.bodySmall,
                              //     ),
                              //     if (sequence.defaultLoopEnabled) ...[
                              //       const SizedBox(width: 10),
                              //       Text('•', style: textTheme.bodySmall),
                              //       const SizedBox(width: 10),
                              //       Icon(
                              //         CupertinoIcons.repeat,
                              //         size: 14,
                              //         color: colorScheme.primary,
                              //       ),
                              //       const SizedBox(width: 4),
                              //       Text(
                              //         'Loop',
                              //         style: textTheme.bodySmall?.copyWith(
                              //           color: colorScheme.primary,
                              //           fontWeight: FontWeight.w700,
                              //         ),
                              //       ),
                              //     ],
                              //   ],
                              // ),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.stopwatch,
                                        size: 14,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        totalDuration,
                                        style: textTheme.bodySmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.list_number,
                                        size: 14,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${sequence.timers.length} steps',
                                        style: textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  if (sequence.defaultLoopEnabled)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.repeat,
                                          size: 14,
                                          color: AppTheme.readableAccent(
                                            colorScheme.primary,
                                            isDark: isDark,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Loop',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: AppTheme.readableAccent(
                                              colorScheme.primary,
                                              isDark: isDark,
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    )
                                  // Gene - Dec, 26, 2026: display Nx badge for finite multi-round routines
                                  else if (sequence.hasFiniteRounds)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.repeat,
                                          size: 14,
                                          color: AppTheme.readableAccent(
                                            colorScheme.primary,
                                            isDark: isDark,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${sequence.effectiveRounds}x',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: AppTheme.readableAccent(
                                              colorScheme.primary,
                                              isDark: isDark,
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Open & Start Buttons
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed:
                                          () => AppPages.push<void>(
                                            Routes.timerList,
                                            extra: sequence,
                                          ),
                                      icon: const Icon(
                                        CupertinoIcons.slider_horizontal_3,
                                        size: 15,
                                      ),
                                      label: const Text('Customize'),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        if (sequence.timers.isEmpty) {
                                          AppPages.push<void>(
                                            Routes.timerList,
                                            extra: sequence,
                                          );
                                        } else {
                                          AppPages.push<void>(
                                            Routes.timer,
                                            extra: sequence,
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        CupertinoIcons.play_fill,
                                        size: 15,
                                      ),
                                      // Gene - Nov, 14, 2026: Derive contrast-safe Start button foreground and protect label from wrapping overflow.
                                      // label: const Text('Start'),
                                      // style: ElevatedButton.styleFrom(
                                      //   backgroundColor: colorScheme.primary,
                                      //   foregroundColor: Colors.white,
                                      //   padding: const EdgeInsets.symmetric(
                                      //     vertical: 10,
                                      //   ),
                                      //   shape: RoundedRectangleBorder(
                                      //     borderRadius: BorderRadius.circular(
                                      //       10,
                                      //     ),
                                      //   ),
                                      // ),
                                      label: const Text(
                                        'Start',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: colorScheme.primary,
                                        foregroundColor: AppTheme.onColor(
                                          colorScheme.primary,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSmallCategoryBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  // Temporarily hidden: Import routine dialog
  // void _showImportDialog(
  //   BuildContext context,
  //   ActivityListController controller,
  // ) {
  //   final textController = TextEditingController();
  //   showDialog<void>(
  //     context: context,
  //     builder:
  //         (dialogContext) => AlertDialog(
  //           shape: RoundedRectangleBorder(
  //             borderRadius: BorderRadius.circular(18),
  //           ),
  //           title: const Text('Import Routine JSON'),
  //           content: Column(
  //             mainAxisSize: MainAxisSize.min,
  //             crossAxisAlignment: CrossAxisAlignment.start,
  //             children: [
  //               const Text(
  //                 'Paste a timer routine JSON string below to import it:',
  //               ),
  //               const SizedBox(height: 12),
  //               TextField(
  //                 controller: textController,
  //                 maxLines: 5,
  //                 decoration: InputDecoration(
  //                   hintText: '{\n  "name": "My Shared Workout",\n  ...\n}',
  //                   border: OutlineInputBorder(
  //                     borderRadius: BorderRadius.circular(12),
  //                   ),
  //                 ),
  //               ),
  //             ],
  //           ),
  //           actions: [
  //             TextButton(
  //               onPressed: () => Navigator.pop(dialogContext),
  //               child: const Text('Cancel'),
  //             ),
  //             ElevatedButton(
  //               onPressed: () async {
  //                 final jsonStr = textController.text.trim();
  //                 if (jsonStr.isNotEmpty) {
  //                   Navigator.pop(dialogContext);
  //                   await controller.importSequenceFromJson(jsonStr);
  //                 }
  //               },
  //               child: const Text('Import'),
  //             ),
  //           ],
  //         ),
  //   );
  // }

  void _showPresetsBottomSheet(
    BuildContext context,
    ActivityListController controller,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final db = DatabaseService();
    final allPresets = db.getPresetTemplates();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        // Gene - Dec, 25, 2026: replace shared TabBarView scrollController with one filtered list and add Close tooltip
        String selectedPresetTab = 'all';
        final isDark = theme.brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final visiblePresets =
                selectedPresetTab == 'all'
                    ? allPresets
                    : allPresets
                        .where((p) => p.category == selectedPresetTab)
                        .toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.8,
              maxChildSize: 0.95,
              builder:
                  (context, scrollController) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20.0,
                      vertical: 12.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // iOS modal drag bar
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
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Preset Library',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              icon: const Icon(
                                CupertinoIcons.xmark_circle_fill,
                                size: 22,
                              ),
                              color: colorScheme.onSurfaceVariant,
                              onPressed: () => Navigator.pop(sheetContext),
                            ),
                          ],
                        ),
                        Text(
                          '1-Click add tested templates for athletes and productivity.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'all',
                                label: Text(
                                  'All',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: 'fitness',
                                label: Text(
                                  'Fitness',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: 'work',
                                label: Text(
                                  'Work',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            selected: {selectedPresetTab},
                            onSelectionChanged: (selection) {
                              unawaited(HapticFeedback.selectionClick());
                              setSheetState(() {
                                selectedPresetTab = selection.first;
                              });
                            },
                            style: SegmentedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              selectedBackgroundColor: colorScheme.primary
                                  .withValues(alpha: 0.18),
                              selectedForegroundColor: AppTheme.readableAccent(
                                colorScheme.primary,
                                isDark: isDark,
                              ),
                              side: BorderSide(
                                color: AppTheme.separator(isDark: isDark),
                                width: 0.8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Expanded(
                          child: _buildPresetList(
                            visiblePresets,
                            controller,
                            sheetContext,
                            scrollController,
                          ),
                        ),
                      ],
                    ),
                  ),
            );
          },
        );
      },
    );
  }

  Widget _buildPresetList(
    List<TimerSequence> presets,
    ActivityListController controller,
    BuildContext context,
    ScrollController scrollController,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return ListView.builder(
      controller: scrollController,
      itemCount: presets.length,
      itemBuilder: (context, index) {
        final preset = presets[index];
        final isFitness = preset.category == 'fitness';
        final badgeColor = isFitness ? AppTheme.iosOrange : AppTheme.iosBlue;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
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
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                // Gene - Dec, 25, 2026: keep preset icon contrast >= 4.5:1 on tinted circle
                child: Icon(
                  isFitness
                      ? CupertinoIcons.bolt_fill
                      : CupertinoIcons.briefcase_fill,
                  // color: badgeColor,
                  color: AppTheme.readableOnTint(badgeColor, isDark: isDark),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (preset.description != null)
                      Text(
                        preset.description!,
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 3),
                    // Gene - Dec, 25, 2026: keep preset summary text readable on light/dark cards
                    Text(
                      '${preset.timers.length} intervals • ${controller.formatTotalDuration(preset.totalDuration)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        // color: colorScheme.primary,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  controller.addPresetTemplate(preset);
                  Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  // Gene - Dec, 25, 2026: bump preset Add button height to 44pt for iOS tap target compliance
                  // minimumSize: const Size(60, 36),
                  minimumSize: const Size(64, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Add'),
              ),
            ],
          ),
        );
      },
    );
  }

  // Gene - Dec, 26, 2026: delegate to reusable StatsBottomSheet with streaks, 7-day chart, and mode filters
  void _showStatsBottomSheet(
    BuildContext context,
    ActivityListController controller,
  ) {
    unawaited(StatsBottomSheet.show(context));
  }

  /* Previous inline stats modal replaced by StatsBottomSheet (Dec 26, 2026):
  void _showStatsBottomSheet(
    BuildContext context,
    ActivityListController controller,
  ) {
    controller.loadSessionHistory();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final dateFormat = DateFormat('MMM d, h:mm a');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (context) => SignalBuilder(
            builder: (_) {
              final historyList = controller.sessionHistory;
              final int totalSeconds = historyList.fold(
                0,
                (sum, s) => sum + s.totalDurationInSeconds,
              );
              final formattedTotalTime = controller.formatTotalDuration(
                totalSeconds,
              );

              final fitnessSeconds = historyList
                  .where((s) => s.category == 'fitness')
                  .fold(0, (sum, s) => sum + s.totalDurationInSeconds);
              final workSeconds = historyList
                  .where((s) => s.category == 'work')
                  .fold(0, (sum, s) => sum + s.totalDurationInSeconds);

              return DraggableScrollableSheet(
                expand: false,
                initialChildSize: 0.75,
                maxChildSize: 0.9,
                builder:
                    (context, scrollController) => Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: ListView(
                        controller: scrollController,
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
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Activity Stats & History',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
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
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: AppTheme.cardBackground(
                                      isDark: isDark,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.cardRadius,
                                    ),
                                    border: Border.all(
                                      color: AppTheme.separator(isDark: isDark),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Completed',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 4),
                                      // Gene - Dec, 25, 2026: keep stats values readable across all theme accents
                                      Text(
                                        '${historyList.length}',
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              // color: colorScheme.primary,
                                              color: AppTheme.readableAccent(
                                                colorScheme.primary,
                                                isDark: isDark,
                                              ),
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      Text(
                                        'Sessions',
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: AppTheme.cardBackground(
                                      isDark: isDark,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.cardRadius,
                                    ),
                                    border: Border.all(
                                      color: AppTheme.separator(isDark: isDark),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Total Time',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 4),
                                      // Gene - Dec, 25, 2026: keep stats total time readable across all theme accents
                                      Text(
                                        formattedTotalTime,
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              // color: colorScheme.primary,
                                              color: AppTheme.readableAccent(
                                                colorScheme.primary,
                                                isDark: isDark,
                                              ),
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      Text(
                                        'Active Logged',
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Category Time Breakdown (Apple Activity Style)
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppTheme.iosOrange.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Fitness Time',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.readableAccent(
                                            AppTheme.iosOrange,
                                            isDark: isDark,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        controller.formatTotalDuration(
                                          fitnessSeconds,
                                        ),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.readableAccent(
                                            AppTheme.iosOrange,
                                            isDark: isDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppTheme.iosBlue.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Work Time',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.readableAccent(
                                            AppTheme.iosBlue,
                                            isDark: isDark,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        controller.formatTotalDuration(
                                          workSeconds,
                                        ),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.readableAccent(
                                            AppTheme.iosBlue,
                                            isDark: isDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),
                          Text(
                            'Recent History',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (historyList.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text(
                                  'No completed sessions logged yet.\nComplete a workout or work timer to see it here!',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            )
                          else
                            ...historyList.map(
                              (session) => Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppTheme.cardBackground(
                                    isDark: isDark,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppTheme.separator(isDark: isDark),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    // Gene - Dec, 25, 2026: show coffee icon for completed brew sessions in history
                                    // Icon(
                                    //   session.sessionType == 'interval'
                                    //       ? CupertinoIcons.stopwatch
                                    //       : CupertinoIcons
                                    //           .check_mark_circled_solid,
                                    //   color: colorScheme.primary,
                                    //   size: 20,
                                    // ),
                                    Icon(
                                      switch (session.sessionType) {
                                        'brew' => Icons.coffee,
                                        'interval' => CupertinoIcons.stopwatch,
                                        _ =>
                                          CupertinoIcons
                                              .check_mark_circled_solid,
                                      },
                                      color: AppTheme.readableAccent(
                                        colorScheme.primary,
                                        isDark: isDark,
                                      ),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            session.title,
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          Text(
                                            '${controller.formatTotalDuration(session.totalDurationInSeconds)} • ${dateFormat.format(session.completedAt)}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
              );
            },
          ),
    );
  }
  */

  Future<void> _showEditDialog(
    BuildContext context,
    ActivityListController controller,
    int index,
  ) async {
    final sequence = controller.sequences[index];
    final nameController = TextEditingController(text: sequence.name);
    final descController = TextEditingController(
      text: sequence.description ?? '',
    );

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final result = await showDialog<({String name, String description})>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: const Text('Edit Activity'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Activity Name',
                      filled: true,
                      fillColor: colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                    ),
                    autofocus: true,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: descController,
                    decoration: InputDecoration(
                      labelText: 'Description (Optional)',
                      filled: true,
                      fillColor: colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, (
                    name: nameController.text.trim(),
                    description: descController.text.trim(),
                  ));
                },
                child: const Text(
                  'Save',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
    );

    Future<void>.delayed(const Duration(seconds: 1), () {
      nameController.dispose();
      descController.dispose();
    });

    if (result case (name: final name, description: final description)) {
      unawaited(controller.editSequence(index, name, description));
    }
  }

  Future<void> _showDeleteDialog(
    BuildContext context,
    ActivityListController controller,
    int index,
    String name,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: const Text('Delete Activity'),
            content: Text('Are you sure you want to delete "$name"?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                // Gene - Dec, 25, 2026: use contrast-safe destructive red in light and dark dialogs
                // child: const Text(
                //   'Delete',
                //   style: TextStyle(
                //     color: Colors.red,
                //     fontWeight: FontWeight.bold,
                //   ),
                // ),
                child: Text(
                  'Delete',
                  style: TextStyle(
                    color: AppTheme.destructiveColor(
                      isDark:
                          Theme.of(dialogContext).brightness == Brightness.dark,
                    ),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
    );

    if (confirm == true) {
      unawaited(controller.deleteSequence(index));
    }
  }

  // Gene - Nov, 8, 2026: Added Quick Countdown Timer card and custom H:M:S bottom sheet so users can start an instant single-step timer in one tap.
  Widget _buildQuickTimerCard(
    BuildContext context,
    bool isDark,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    const presets = <(String, int)>[
      ('1m', 1),
      ('3m', 3),
      ('5m', 5),
      ('10m', 10),
      ('15m', 15),
      ('30m', 30),
    ];

    return DecoratedBox(
      key: const Key('quick-timer-card'),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground(isDark: isDark),
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: AppTheme.separator(isDark: isDark),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Gene - Dec, 25, 2026: keep Quick Timer icon contrast-safe on light/dark cards
                      Icon(
                        CupertinoIcons.timer_fill,
                        size: 16,
                        // color: colorScheme.primary,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Quick Timer',
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Gene - Nov, 14, 2026: Enforce >=44pt minimum touch target on Quick Timer Custom button and Quick Timer preset chips, and AA accent label contrast.
                // TextButton.icon(
                //   key: const Key('quick-timer-custom-button'),
                //   onPressed: () {
                //     unawaited(HapticFeedback.selectionClick());
                //     _showQuickTimerCustomSheet(context);
                //   },
                //   icon: Icon(
                //     CupertinoIcons.slider_horizontal_3,
                //     size: 14,
                //     color: colorScheme.primary,
                //   ),
                //   label: Text(
                //     'Custom',
                //     style: textTheme.bodySmall?.copyWith(
                //       color: colorScheme.primary,
                //       fontWeight: FontWeight.w700,
                //     ),
                //   ),
                //   style: TextButton.styleFrom(
                //     visualDensity: VisualDensity.compact,
                //     padding: const EdgeInsets.symmetric(horizontal: 8),
                //     minimumSize: Size.zero,
                //     tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                //   ),
                // ),
                TextButton.icon(
                  key: const Key('quick-timer-custom-button'),
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    _showQuickTimerCustomSheet(context);
                  },
                  icon: Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 14,
                    color: AppTheme.readableAccent(
                      colorScheme.primary,
                      isDark: isDark,
                    ),
                  ),
                  label: Text(
                    'Custom',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppTheme.readableAccent(
                        colorScheme.primary,
                        isDark: isDark,
                      ),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Wrap(
            //   spacing: 8,
            //   runSpacing: 8,
            //   children: [
            //     for (final (label, minutes) in presets)
            //       ActionChip(
            //         key: Key('quick-timer-$label'),
            //         label: Text(
            //           label,
            //           style: TextStyle(
            //             fontSize: 12.5,
            //             fontWeight: FontWeight.w700,
            //             color: colorScheme.primary,
            //           ),
            //         ),
            //         backgroundColor: colorScheme.primary.withValues(
            //           alpha: 0.12,
            //         ),
            //         side: BorderSide.none,
            //         visualDensity: VisualDensity.compact,
            //         onPressed: () {
            //           unawaited(HapticFeedback.selectionClick());
            //           _startQuickTimer(
            //             Duration(minutes: minutes),
            //             customTitle: '$minutes Min Timer',
            //           );
            //         },
            //       ),
            //   ],
            // ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (label, minutes) in presets)
                  ActionChip(
                    key: Key('quick-timer-$label'),
                    label: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.readableAccent(
                          colorScheme.primary,
                          isDark: isDark,
                        ),
                      ),
                    ),
                    backgroundColor: colorScheme.primary.withValues(
                      alpha: 0.12,
                    ),
                    side: BorderSide.none,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onPressed: () {
                      unawaited(HapticFeedback.selectionClick());
                      _startQuickTimer(
                        Duration(minutes: minutes),
                        customTitle: '$minutes Min Timer',
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _startQuickTimer(Duration duration, {String? customTitle}) {
    final totalSeconds = duration.inSeconds.clamp(1, 86400);
    final label =
        (customTitle != null && customTitle.trim().isNotEmpty)
            ? customTitle.trim()
            : 'Quick Timer';
    final quickSequence = TimerSequence(
      id: 'quick-${const Uuid().v4()}',
      name: label,
      preparationSeconds: 0,
      defaultLoopEnabled: false,
      category: 'custom',
      timers: [
        ActivityTimer(
          name: label,
          durationInSeconds: totalSeconds,
          phase: IntervalPhase.work,
        ),
      ],
    );
    unawaited(AppPages.push<void>(Routes.timer, extra: quickSequence));
  }

  void _showQuickTimerCustomSheet(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    Duration selectedDuration = const Duration(minutes: 5);
    final labelController = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        // Gene - Nov, 14, 2026: Wrap QuickTimerCustomSheet in SingleChildScrollView + Expanded header title + Close tooltip so keyboard/compact viewports never overflow.
        // return Padding(
        //   padding: EdgeInsets.only(
        //     left: 20,
        //     right: 20,
        //     top: 14,
        //     bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
        //   ),
        //   child: Column(
        //     mainAxisSize: MainAxisSize.min,
        //     crossAxisAlignment: CrossAxisAlignment.start,
        //     children: [
        //       Center(
        //         child: Container(
        //           width: 36,
        //           height: 5,
        //           decoration: BoxDecoration(
        //             color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
        //             borderRadius: BorderRadius.circular(2.5),
        //           ),
        //         ),
        //       ),
        //       const SizedBox(height: 14),
        //       Row(
        //         mainAxisAlignment: MainAxisAlignment.spaceBetween,
        //         children: [
        //           Text(
        //             'Custom Quick Timer',
        //             style: textTheme.titleLarge?.copyWith(
        //               fontWeight: FontWeight.w700,
        //             ),
        //           ),
        //           IconButton(
        //             icon: const Icon(
        //               CupertinoIcons.xmark_circle_fill,
        //               size: 22,
        //             ),
        //             color: colorScheme.onSurfaceVariant,
        //             onPressed: () => Navigator.pop(sheetContext),
        //           ),
        //         ],
        //       ),
        //       const SizedBox(height: 10),
        //       DecoratedBox(
        //         decoration: BoxDecoration(
        //           color: AppTheme.cardBackground(isDark: isDark),
        //           borderRadius: BorderRadius.circular(12),
        //           border: Border.all(
        //             color: AppTheme.separator(isDark: isDark),
        //             width: 0.8,
        //           ),
        //         ),
        //         child: TextField(
        //           controller: labelController,
        //           decoration: const InputDecoration(
        //             hintText: 'Timer label (optional, e.g. Pasta, Nap)...',
        //             border: InputBorder.none,
        //             contentPadding: EdgeInsets.symmetric(
        //               horizontal: 14,
        //               vertical: 12,
        //             ),
        //           ),
        //         ),
        //       ),
        //       const SizedBox(height: 12),
        //       SizedBox(
        //         height: 180,
        //         child: CupertinoTimerPicker(
        //           mode: CupertinoTimerPickerMode.hms,
        //           initialTimerDuration: selectedDuration,
        //           onTimerDurationChanged: (newDuration) {
        //             if (newDuration.inSeconds > 0) {
        //               selectedDuration = newDuration;
        //             }
        //           },
        //         ),
        //       ),
        //       const SizedBox(height: 16),
        //       SizedBox(
        //         width: double.infinity,
        //         height: 48,
        //         child: ElevatedButton.icon(
        //           key: const Key('start-custom-quick-timer-button'),
        //           onPressed: () {
        //             final label = labelController.text.trim();
        //             Navigator.pop(sheetContext);
        //             _startQuickTimer(
        //               selectedDuration,
        //               customTitle: label.isEmpty ? null : label,
        //             );
        //           },
        //           icon: const Icon(CupertinoIcons.play_fill, size: 16),
        //           label: const Text(
        //             'Start Quick Timer',
        //             style: TextStyle(fontWeight: FontWeight.w700),
        //           ),
        //           style: ElevatedButton.styleFrom(
        //             backgroundColor: colorScheme.primary,
        //             foregroundColor: Colors.white,
        //             shape: RoundedRectangleBorder(
        //               borderRadius: BorderRadius.circular(12),
        //             ),
        //           ),
        //         ),
        //       ),
        //     ],
        //   ),
        // );
        return SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 14,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Custom Quick Timer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(
                      CupertinoIcons.xmark_circle_fill,
                      size: 22,
                    ),
                    color: colorScheme.onSurfaceVariant,
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: TextField(
                  controller: labelController,
                  decoration: const InputDecoration(
                    hintText: 'Timer label (optional, e.g. Pasta, Nap)...',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 180,
                child: CupertinoTimerPicker(
                  mode: CupertinoTimerPickerMode.hms,
                  initialTimerDuration: selectedDuration,
                  onTimerDurationChanged: (newDuration) {
                    if (newDuration.inSeconds > 0) {
                      selectedDuration = newDuration;
                    }
                  },
                ),
              ),
              const SizedBox(height: 16),
              // Gene - Dec, 25, 2026: let Start Quick Timer button grow at large text scales
              // SizedBox(
              //   width: double.infinity,
              //   height: 48,
              //   child: ElevatedButton.icon(
              SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: ElevatedButton.icon(
                    key: const Key('start-custom-quick-timer-button'),
                    onPressed: () {
                      final label = labelController.text.trim();
                      Navigator.pop(sheetContext);
                      _startQuickTimer(
                        selectedDuration,
                        customTitle: label.isEmpty ? null : label,
                      );
                    },
                    icon: const Icon(CupertinoIcons.play_fill, size: 16),
                    label: const Text(
                      'Start Quick Timer',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: AppTheme.onColor(colorScheme.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      Future<void>.delayed(
        const Duration(milliseconds: 500),
        labelController.dispose,
      );
    });
  }
}
