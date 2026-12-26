import 'dart:async';
// Gene - Dec, 6, 2026: import dart:ui for smooth drag elevation lerp
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
// Gene - Dec, 25, 2026: import semantics for keyboard/screen-reader step reorder actions
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

import '../controllers/timer_list_controller.dart';
import '../models/activity_timer.dart';
// Gene - Dec, 6, 2026: interval_phase import no longer needed directly after empty-phase Add Phase button
// import '../models/interval_phase.dart';
import '../services/locator.dart';
import '../theme/app_theme.dart';

class TimerListScreen extends StatefulWidget {
  const TimerListScreen({super.key, this.sequence});

  /// The routine to show, handed over by the route.
  final TimerSequence? sequence;

  @override
  State<TimerListScreen> createState() => _TimerListScreenState();
}

class _TimerListScreenState extends State<TimerListScreen> {
  @override
  void initState() {
    super.initState();
    // Handing the routine to the controller writes a signal, so it must not
    // happen during build.
    final incoming = widget.sequence;
    if (incoming != null) {
      locator<TimerListController>().load(incoming);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = locator<TimerListController>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        // Gene - Nov, 14, 2026: Add Back tooltip on navigation button for screen reader clarity.
        // leading: IconButton(
        //   icon: Icon(
        //     CupertinoIcons.chevron_back,
        //     color: colorScheme.onSurface,
        //     size: 22,
        //   ),
        //   onPressed: () => Navigator.pop(context),
        // ),
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(
            CupertinoIcons.chevron_back,
            color: colorScheme.onSurface,
            size: 22,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: SignalBuilder(
          builder:
              (_) => Text(
                controller.sequence.value.name.isEmpty
                    ? 'Activity Detail'
                    : controller.sequence.value.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
        ),
        actions: [
          SignalBuilder(
            builder:
                (_) => IconButton(
                  icon: Icon(
                    CupertinoIcons.repeat,
                    color:
                        controller.sequence.value.defaultLoopEnabled
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.5,
                            ),
                    size: 20,
                  ),
                  tooltip:
                      controller.sequence.value.defaultLoopEnabled
                          ? 'Disable Loop'
                          : 'Enable Loop',
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    controller.toggleDefaultLoop();
                  },
                ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Gene - Dec, 6, 2026: replace shrinkWrap ReorderableListView inside SingleChildScrollView with a single ReorderableListView, real drag handles, optional phase/icon display, and empty Add Phase button
            /*
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20.0,
                  vertical: 12.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Activity Summary Card (iOS Inset Grouped)
                    Container(
                      padding: const EdgeInsets.all(18),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primary.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          CupertinoIcons.flame_fill,
                                          color: colorScheme.primary,
                                          size: 12,
                                        ),
                                        const SizedBox(width: 5),
                                        SignalBuilder(
                                          builder:
                                              (_) => Text(
                                                controller
                                                    .sequence
                                                    .value
                                                    .category
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  color: colorScheme.primary,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              // Prep countdown picker
                              PopupMenuButton<int>(
                                initialValue:
                                    controller
                                        .sequence
                                        .value
                                        .preparationSeconds,
                                onSelected: (val) {
                                  HapticFeedback.selectionClick();
                                  controller.updatePreparationSeconds(val);
                                },
                                tooltip: 'Lead-in Countdown',
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                // Gene - Nov, 14, 2026: Enforce >= 44x44 tap target box around Prep countdown trigger.
                                // child: SignalBuilder(
                                //   builder:
                                //       (_) => Container(
                                //         padding: const EdgeInsets.symmetric(
                                //           horizontal: 10,
                                //           vertical: 5,
                                //         ),
                                //         decoration: BoxDecoration(
                                //           color:
                                //               colorScheme
                                //                   .surfaceContainerHighest,
                                //           borderRadius: BorderRadius.circular(
                                //             AppTheme.pillRadius,
                                //           ),
                                //         ),
                                //         child: Row(
                                //           children: [
                                //             Icon(
                                //               CupertinoIcons.hourglass,
                                //               size: 12,
                                //               color:
                                //                   colorScheme.onSurfaceVariant,
                                //             ),
                                //             const SizedBox(width: 4),
                                //             Text(
                                //               'Prep: ${controller.sequence.value.preparationSeconds}s',
                                //               style: TextStyle(
                                //                 fontSize: 11,
                                //                 color:
                                //                     colorScheme
                                //                         .onSurfaceVariant,
                                //                 fontWeight: FontWeight.w700,
                                //               ),
                                //             ),
                                //           ],
                                //         ),
                                //       ),
                                // ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  child: Center(
                                    widthFactor: 1.0,
                                    child: SignalBuilder(
                                      builder:
                                          (_) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color:
                                                  colorScheme
                                                      .surfaceContainerHighest,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppTheme.pillRadius,
                                                  ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  CupertinoIcons.hourglass,
                                                  size: 12,
                                                  color:
                                                      colorScheme
                                                          .onSurfaceVariant,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'Prep: ${controller.sequence.value.preparationSeconds}s',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        colorScheme
                                                            .onSurfaceVariant,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                                itemBuilder:
                                    (context) => const [
                                      PopupMenuItem(
                                        value: 0,
                                        child: Text('No Prep (0s)'),
                                      ),
                                      PopupMenuItem(
                                        value: 3,
                                        child: Text('3s Lead-in'),
                                      ),
                                      PopupMenuItem(
                                        value: 5,
                                        child: Text('5s Lead-in (Default)'),
                                      ),
                                      PopupMenuItem(
                                        value: 10,
                                        child: Text('10s Lead-in'),
                                      ),
                                    ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Total Duration',
                                      style: textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 2),
                                    SignalBuilder(
                                      builder:
                                          (_) => Text(
                                            controller.formatDuration(
                                              controller
                                                  .sequence
                                                  .value
                                                  .totalDuration,
                                            ),
                                            style: textTheme.titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 0.8,
                                height: 36,
                                color: AppTheme.separator(isDark: isDark),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Total Intervals',
                                      style: textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 2),
                                    SignalBuilder(
                                      builder:
                                          (_) => Text(
                                            '${controller.sequence.value.timers.length}',
                                            style: textTheme.titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Individual Timers Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Intervals & Steps',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        SignalBuilder(
                          builder:
                              (_) => Text(
                                '${controller.sequence.value.timers.length} items',
                                style: textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Timer List
                    SignalBuilder(
                      builder: (_) {
                        if (controller.sequence.value.timers.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 40),
                              child: Column(
                                children: [
                                  Icon(
                                    CupertinoIcons.timer,
                                    size: 56,
                                    color: colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.4),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'No intervals added yet',
                                    style: textTheme.titleMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: controller.sequence.value.timers.length,
                          onReorderItem: controller.reorderTimers,
                          proxyDecorator: (child, index, animation) {
                            return Material(
                              color: Colors.transparent,
                              child: child,
                            );
                          },
                          itemBuilder: (context, index) {
                            if (index < 0 ||
                                index >=
                                    controller.sequence.value.timers.length) {
                              return const SizedBox.shrink(
                                key: ValueKey('empty'),
                              );
                            }

                            final timer =
                                controller.sequence.value.timers[index];
                            final durationText = controller.formatDuration(
                              timer.durationInSeconds,
                            );
                            final phaseColor = timer.phase.defaultColor;

                            return Container(
                              key: ValueKey(timer.id),
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: AppTheme.cardBackground(isDark: isDark),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppTheme.separator(isDark: isDark),
                                  width: 0.8,
                                ),
                              ),
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  // Left Phase Icon Badge
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: phaseColor.withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    // Gene - Nov, 14, 2026: Use contrast-safe phase accent on light backgrounds.
                                    // child: Icon(
                                    //   timer.phase.icon,
                                    //   color: phaseColor,
                                    //   size: 18,
                                    // ),
                                    child: Icon(
                                      timer.phase.icon,
                                      color: AppTheme.readableAccent(
                                        phaseColor,
                                        isDark: isDark,
                                      ),
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 12),

                                  // Middle Content
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                timer.name,
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: phaseColor.withValues(
                                                  alpha: 0.15,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              // Gene - Nov, 14, 2026: Use contrast-safe phase accent text on light backgrounds.
                                              // child: Text(
                                              //   timer.phase.displayName
                                              //       .toUpperCase(),
                                              //   style: TextStyle(
                                              //     fontSize: 9,
                                              //     fontWeight: FontWeight.w800,
                                              //     color: phaseColor,
                                              //     letterSpacing: 0.3,
                                              //   ),
                                              // ),
                                              child: Text(
                                                timer.phase.displayName
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color:
                                                      AppTheme.readableAccent(
                                                        phaseColor,
                                                        isDark: isDark,
                                                      ),
                                                  letterSpacing: 0.3,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '$durationText${timer.description != null && timer.description!.isNotEmpty ? ' • ${timer.description}' : ''}',
                                          style: textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Right Actions
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Gene - Nov, 14, 2026: Add tooltips and >= 44x44 minimum tap targets on edit/delete step actions.
                                      // IconButton(
                                      //   icon: Icon(
                                      //     CupertinoIcons.pencil,
                                      //     color: colorScheme.onSurfaceVariant,
                                      //     size: 18,
                                      //   ),
                                      //   onPressed: () {
                                      //     HapticFeedback.selectionClick();
                                      //     controller.editTimer(index);
                                      //   },
                                      //   padding: EdgeInsets.zero,
                                      //   constraints: const BoxConstraints(),
                                      // ),
                                      // const SizedBox(width: 10),
                                      IconButton(
                                        tooltip: 'Edit ${timer.name}',
                                        icon: Icon(
                                          CupertinoIcons.pencil,
                                          color: colorScheme.onSurfaceVariant,
                                          size: 18,
                                        ),
                                        onPressed: () {
                                          HapticFeedback.selectionClick();
                                          controller.editTimer(index);
                                        },
                                        padding: const EdgeInsets.all(8),
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      IconButton(
                                        // Gene - Nov, 14, 2026: Add Delete tooltip for timer step button.
                                        tooltip: 'Delete ${timer.name}',
                                        icon: Icon(
                                          CupertinoIcons.trash,
                                          color: colorScheme.onSurfaceVariant,
                                          size: 18,
                                        ),
                                        onPressed: () async {
                                          final confirm = await showDialog<
                                            bool
                                          >(
                                            context: context,
                                            builder:
                                                (dialogContext) => AlertDialog(
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          18,
                                                        ),
                                                  ),
                                                  title: const Text(
                                                    'Delete Timer',
                                                  ),
                                                  content: Text(
                                                    'Are you sure you want to delete "${timer.name}"?',
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed:
                                                          () => Navigator.pop(
                                                            dialogContext,
                                                            false,
                                                          ),
                                                      child: const Text(
                                                        'Cancel',
                                                      ),
                                                    ),
                                                    TextButton(
                                                      onPressed:
                                                          () => Navigator.pop(
                                                            dialogContext,
                                                            true,
                                                          ),
                                                      child: const Text(
                                                        'Delete',
                                                        style: TextStyle(
                                                          color: Colors.red,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                          );

                                          if (confirm == true) {
                                            unawaited(
                                              controller.deleteTimer(index),
                                            );
                                          }
                                        },
                                        // Gene - Nov, 14, 2026: Enforce >= 44x44 minimum tap target on Delete action.
                                        // padding: EdgeInsets.zero,
                                        // constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(8),
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        CupertinoIcons.line_horizontal_3,
                                        color: colorScheme.outlineVariant,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),

                    // Quick Add Phase Chips
                    const SizedBox(height: 14),
                    Text(
                      'Quick Add Phase',
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Gene - Nov, 14, 2026: Use contrast-safe phase accents, 44pt button targets, and luminance-safe Start Activity ink.
                    // Row(
                    //   children: [
                    //     Expanded(
                    //       child: OutlinedButton.icon(
                    //         onPressed: () {
                    //           unawaited(HapticFeedback.selectionClick());
                    //           controller.addTimer(phase: IntervalPhase.work);
                    //         },
                    //         icon: Icon(
                    //           CupertinoIcons.bolt_fill,
                    //           size: 13,
                    //           color: AppTheme.iosOrange,
                    //         ),
                    //         label: const Text(
                    //           '+ Work',
                    //           style: TextStyle(
                    //             fontSize: 12,
                    //             fontWeight: FontWeight.w700,
                    //           ),
                    //         ),
                    //         style: OutlinedButton.styleFrom(
                    //           padding: const EdgeInsets.symmetric(vertical: 8),
                    //           shape: RoundedRectangleBorder(
                    //             borderRadius: BorderRadius.circular(10),
                    //           ),
                    //         ),
                    //       ),
                    //     ),
                    //     const SizedBox(width: 8),
                    //     Expanded(
                    //       child: OutlinedButton.icon(
                    //         onPressed: () {
                    //           unawaited(HapticFeedback.selectionClick());
                    //           controller.addTimer(phase: IntervalPhase.rest);
                    //         },
                    //         icon: Icon(
                    //           CupertinoIcons.moon_fill,
                    //           size: 13,
                    //           color: AppTheme.iosBlue,
                    //         ),
                    //         label: const Text(
                    //           '+ Rest',
                    //           style: TextStyle(
                    //             fontSize: 12,
                    //             fontWeight: FontWeight.w700,
                    //           ),
                    //         ),
                    //         style: OutlinedButton.styleFrom(
                    //           padding: const EdgeInsets.symmetric(vertical: 8),
                    //           shape: RoundedRectangleBorder(
                    //             borderRadius: BorderRadius.circular(10),
                    //           ),
                    //         ),
                    //       ),
                    //     ),
                    //     const SizedBox(width: 8),
                    //     Expanded(
                    //       child: OutlinedButton.icon(
                    //         onPressed: () {
                    //           unawaited(HapticFeedback.selectionClick());
                    //           controller.addTimer(
                    //             phase: IntervalPhase.cooldown,
                    //           );
                    //         },
                    //         icon: Icon(
                    //           CupertinoIcons.snow,
                    //           size: 13,
                    //           color: AppTheme.iosGreen,
                    //         ),
                    //         label: const Text(
                    //           '+ Cool',
                    //           style: TextStyle(
                    //             fontSize: 12,
                    //             fontWeight: FontWeight.w700,
                    //           ),
                    //         ),
                    //         style: OutlinedButton.styleFrom(
                    //           padding: const EdgeInsets.symmetric(vertical: 8),
                    //           shape: RoundedRectangleBorder(
                    //             borderRadius: BorderRadius.circular(10),
                    //           ),
                    //         ),
                    //       ),
                    //     ),
                    //   ],
                    // ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              controller.addTimer(phase: IntervalPhase.work);
                            },
                            icon: Icon(
                              CupertinoIcons.bolt_fill,
                              size: 13,
                              color: AppTheme.readableAccent(
                                AppTheme.iosOrange,
                                isDark: isDark,
                              ),
                            ),
                            label: const Text(
                              '+ Work',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              controller.addTimer(phase: IntervalPhase.rest);
                            },
                            icon: Icon(
                              CupertinoIcons.moon_fill,
                              size: 13,
                              color: AppTheme.readableAccent(
                                AppTheme.iosBlue,
                                isDark: isDark,
                              ),
                            ),
                            label: const Text(
                              '+ Rest',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              controller.addTimer(
                                phase: IntervalPhase.cooldown,
                              );
                            },
                            icon: Icon(
                              CupertinoIcons.snow,
                              size: 13,
                              color: AppTheme.readableAccent(
                                AppTheme.iosGreen,
                                isDark: isDark,
                              ),
                            ),
                            label: const Text(
                              '+ Cool',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            */
            Expanded(
              child: SignalBuilder(
                builder: (_) {
                  final routine = controller.sequence.value;
                  final timers = routine.timers;

                  final header = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Activity Summary Card (iOS Inset Grouped)
                      Container(
                        padding: const EdgeInsets.all(18),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Gene - Dec, 26, 2026: wrap category badge, Rounds chip, and Prep picker cleanly on narrow viewports
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.flame_fill,
                                        color: AppTheme.readableAccent(
                                          colorScheme.primary,
                                          isDark: isDark,
                                        ),
                                        size: 12,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        routine.category.toUpperCase(),
                                        style: TextStyle(
                                          color: AppTheme.readableAccent(
                                            colorScheme.primary,
                                            isDark: isDark,
                                          ),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                InkWell(
                                  key: const Key('timer-list-rounds-chip'),
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.pillRadius,
                                  ),
                                  onTap: () {
                                    unawaited(HapticFeedback.selectionClick());
                                    _showRoundsSheet(context, controller);
                                  },
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1.0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              (routine.defaultLoopEnabled ||
                                                      routine.hasFiniteRounds)
                                                  ? colorScheme.primary
                                                      .withValues(alpha: 0.14)
                                                  : colorScheme
                                                      .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.pillRadius,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              CupertinoIcons.repeat,
                                              size: 12,
                                              color:
                                                  (routine.defaultLoopEnabled ||
                                                          routine
                                                              .hasFiniteRounds)
                                                      ? AppTheme.readableAccent(
                                                        colorScheme.primary,
                                                        isDark: isDark,
                                                      )
                                                      : colorScheme
                                                          .onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              routine.defaultLoopEnabled
                                                  ? '∞ Loop'
                                                  : '${routine.effectiveRounds}x',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    (routine.defaultLoopEnabled ||
                                                            routine
                                                                .hasFiniteRounds)
                                                        ? AppTheme.readableAccent(
                                                          colorScheme.primary,
                                                          isDark: isDark,
                                                        )
                                                        : colorScheme
                                                            .onSurfaceVariant,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                // Prep countdown picker
                                PopupMenuButton<int>(
                                  initialValue: routine.preparationSeconds,
                                  onSelected: (val) {
                                    HapticFeedback.selectionClick();
                                    controller.updatePreparationSeconds(val);
                                  },
                                  tooltip: 'Lead-in Countdown',
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1.0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              colorScheme
                                                  .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.pillRadius,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              CupertinoIcons.hourglass,
                                              size: 12,
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Prep: ${routine.preparationSeconds}s',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    colorScheme
                                                        .onSurfaceVariant,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  itemBuilder:
                                      (context) => const [
                                        PopupMenuItem(
                                          value: 0,
                                          child: Text('No Prep (0s)'),
                                        ),
                                        PopupMenuItem(
                                          value: 3,
                                          child: Text('3s Lead-in'),
                                        ),
                                        PopupMenuItem(
                                          value: 5,
                                          child: Text('5s Lead-in (Default)'),
                                        ),
                                        PopupMenuItem(
                                          value: 10,
                                          child: Text('10s Lead-in'),
                                        ),
                                      ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Total Duration',
                                        style: textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 2),
                                      // Gene - Dec, 26, 2026: reflect multi-round total duration when finite rounds > 1
                                      Text(
                                        controller.formatDuration(
                                          routine.totalDurationWithRounds,
                                        ),
                                        style: textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 0.8,
                                  height: 36,
                                  color: AppTheme.separator(isDark: isDark),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Total Intervals',
                                        style: textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${timers.length}',
                                        style: textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Individual Timers Header
                      // Gene - Dec, 26, 2026: wrap Intervals & Steps header so 320px @ 2.0x text scale never overflows
                      // Row(
                      //   mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      //   children: [
                      //     Text(
                      //       'Intervals & Steps',
                      //       style: textTheme.titleMedium?.copyWith(
                      //         fontWeight: FontWeight.w700,
                      //         letterSpacing: -0.2,
                      //       ),
                      //     ),
                      //     Text(
                      //       '${timers.length} items',
                      //       style: textTheme.bodySmall?.copyWith(
                      //         fontWeight: FontWeight.w600,
                      //       ),
                      //     ),
                      //   ],
                      // ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Intervals & Steps',
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${timers.length} items',
                            style: textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                  );

                  final footer = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (timers.isEmpty)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Column(
                              children: [
                                Icon(
                                  CupertinoIcons.timer,
                                  size: 56,
                                  color: colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.4),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'No intervals added yet',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            unawaited(HapticFeedback.selectionClick());
                            unawaited(controller.addTimer());
                          },
                          icon: Icon(
                            CupertinoIcons.plus,
                            size: 16,
                            color: AppTheme.readableAccent(
                              colorScheme.primary,
                              isDark: isDark,
                            ),
                          ),
                          label: const Text(
                            'Add Phase',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 46),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  );

                  return ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20.0,
                      vertical: 12.0,
                    ),
                    buildDefaultDragHandles: false,
                    header: header,
                    footer: footer,
                    itemCount: timers.length,
                    onReorderItem: controller.reorderTimers,
                    proxyDecorator: (child, index, animation) {
                      return AnimatedBuilder(
                        animation: animation,
                        builder: (context, proxyChild) {
                          final animValue = Curves.easeInOut.transform(
                            animation.value,
                          );
                          final elevation = lerpDouble(0, 6, animValue) ?? 0;
                          return Material(
                            color: Colors.transparent,
                            elevation: elevation,
                            shadowColor: Colors.black26,
                            borderRadius: BorderRadius.circular(14),
                            child: proxyChild,
                          );
                        },
                        child: child,
                      );
                    },
                    itemBuilder: (context, index) {
                      if (index < 0 || index >= timers.length) {
                        return SizedBox.shrink(key: ValueKey('empty_$index'));
                      }

                      final timer = timers[index];
                      final durationText = controller.formatDuration(
                        timer.durationInSeconds,
                      );
                      final phaseColor =
                          timer.phase.isNone
                              ? colorScheme.primary
                              : timer.phase.defaultColor;
                      final stepIcon = timer.resolvedIcon;

                      return Container(
                        key: ValueKey(timer.id),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBackground(isDark: isDark),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppTheme.separator(isDark: isDark),
                            width: 0.8,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            // Long-press on the step body also reorders without blocking scroll.
                            Expanded(
                              child: ReorderableDelayedDragStartListener(
                                index: index,
                                child: Row(
                                  children: [
                                    if (stepIcon != null) ...[
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: phaseColor.withValues(
                                            alpha: 0.15,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          stepIcon,
                                          color: AppTheme.readableAccent(
                                            phaseColor,
                                            isDark: isDark,
                                          ),
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  timer.name,
                                                  style: textTheme.titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (!timer.phase.isNone) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: phaseColor
                                                        .withValues(
                                                          alpha: 0.15,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    timer.phase.displayName
                                                        .toUpperCase(),
                                                    style: TextStyle(
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          AppTheme.readableAccent(
                                                            phaseColor,
                                                            isDark: isDark,
                                                          ),
                                                      letterSpacing: 0.3,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '$durationText${timer.description != null && timer.description!.isNotEmpty ? ' • ${timer.description}' : ''}',
                                            style: textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Right Actions
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit ${timer.name}',
                                  icon: Icon(
                                    CupertinoIcons.pencil,
                                    color: colorScheme.onSurfaceVariant,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    unawaited(controller.editTimer(index));
                                  },
                                  padding: const EdgeInsets.all(8),
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete ${timer.name}',
                                  icon: Icon(
                                    CupertinoIcons.trash,
                                    color: colorScheme.onSurfaceVariant,
                                    size: 18,
                                  ),
                                  onPressed: () async {
                                    final confirm = await showDialog<bool>(
                                      context: context,
                                      builder:
                                          (dialogContext) => AlertDialog(
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                            ),
                                            title: const Text('Delete Timer'),
                                            content: Text(
                                              'Are you sure you want to delete "${timer.name}"?',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed:
                                                    () => Navigator.pop(
                                                      dialogContext,
                                                      false,
                                                    ),
                                                child: const Text('Cancel'),
                                              ),
                                              TextButton(
                                                onPressed:
                                                    () => Navigator.pop(
                                                      dialogContext,
                                                      true,
                                                    ),
                                                // Gene - Dec, 25, 2026: use contrast-safe destructive red in delete dialog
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
                                                    color:
                                                        AppTheme.destructiveColor(
                                                          isDark: isDark,
                                                        ),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                    );

                                    if (confirm == true) {
                                      unawaited(controller.deleteTimer(index));
                                    }
                                  },
                                  padding: const EdgeInsets.all(8),
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                ),
                                // Gene - Dec, 25, 2026: bump drag handle to 48dp and add semantic Move Up/Down actions for screen reader reordering
                                // ReorderableDragStartListener(
                                //   index: index,
                                //   child: Tooltip(
                                //     message: 'Reorder ${timer.name}',
                                //     child: ConstrainedBox(
                                //       constraints: const BoxConstraints(
                                //         minWidth: 44,
                                //         minHeight: 44,
                                //       ),
                                //       child: Center(
                                //         widthFactor: 1.0,
                                //         child: Icon(
                                //           CupertinoIcons.line_horizontal_3,
                                //           color: colorScheme.onSurfaceVariant,
                                //           size: 18,
                                //         ),
                                //       ),
                                //     ),
                                //   ),
                                // ),
                                Semantics(
                                  customSemanticsActions:
                                      <CustomSemanticsAction, VoidCallback>{
                                        if (index > 0)
                                          CustomSemanticsAction(
                                            label: 'Move ${timer.name} up',
                                          ): () {
                                            unawaited(
                                              controller.reorderTimers(
                                                index,
                                                index - 1,
                                              ),
                                            );
                                          },
                                        if (index <
                                            controller
                                                    .sequence
                                                    .value
                                                    .timers
                                                    .length -
                                                1)
                                          CustomSemanticsAction(
                                            label: 'Move ${timer.name} down',
                                          ): () {
                                            unawaited(
                                              controller.reorderTimers(
                                                index,
                                                index + 1,
                                              ),
                                            );
                                          },
                                      },
                                  child: ReorderableDragStartListener(
                                    index: index,
                                    child: Tooltip(
                                      message: 'Reorder ${timer.name}',
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minWidth: 48,
                                          minHeight: 48,
                                        ),
                                        child: Center(
                                          widthFactor: 1.0,
                                          child: Icon(
                                            CupertinoIcons.line_horizontal_3,
                                            color: colorScheme.onSurfaceVariant,
                                            size: 18,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),

            // Bottom Action Bar
            Container(
              padding: const EdgeInsets.all(16.0),
              decoration: BoxDecoration(
                color: AppTheme.cardBackground(isDark: isDark),
                border: Border(
                  top: BorderSide(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
              ),
              // Gene - Dec, 25, 2026: let Start Activity button expand at large text scales
              // child: SizedBox(
              //   width: double.infinity,
              //   height: 50,
              child: SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: ElevatedButton.icon(
                    onPressed: () {
                      unawaited(HapticFeedback.selectionClick());
                      controller.startTimerSequence();
                    },
                    icon: Icon(
                      CupertinoIcons.play_fill,
                      size: 18,
                      color: AppTheme.onColor(colorScheme.primary),
                    ),
                    label: Text(
                      'Start Activity',
                      style: TextStyle(
                        color: AppTheme.onColor(colorScheme.primary),
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: AppTheme.onColor(colorScheme.primary),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Gene - Dec, 26, 2026: bottom sheet for choosing finite rounds (1..99) or infinite loop
  void _showRoundsSheet(BuildContext context, TimerListController controller) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final current = controller.sequence.value;
    var selectedRounds = current.effectiveRounds;
    var infinite = current.defaultLoopEnabled;

    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: theme.scaffoldBackgroundColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder:
            (sheetContext) => StatefulBuilder(
              builder:
                  (context, setSheetState) => SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Routine Rounds',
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
                          const SizedBox(height: 6),
                          Text(
                            'Repeat all steps for a fixed number of rounds or loop endlessly.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final count in const [1, 2, 3, 4, 5, 8, 10])
                                ChoiceChip(
                                  label: Text('${count}x'),
                                  selected:
                                      !infinite && selectedRounds == count,
                                  onSelected: (_) {
                                    HapticFeedback.selectionClick();
                                    unawaited(
                                      controller.setTargetRounds(count),
                                    );
                                    Navigator.pop(sheetContext);
                                  },
                                ),
                              ChoiceChip(
                                label: const Text('∞ Infinite'),
                                selected: infinite,
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  unawaited(
                                    controller.setTargetRounds(
                                      selectedRounds,
                                      infinite: true,
                                    ),
                                  );
                                  Navigator.pop(sheetContext);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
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
                                Expanded(
                                  child: Text(
                                    'Custom rounds',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  key: const Key('rounds-decrement'),
                                  tooltip: 'Decrease rounds',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: const Icon(CupertinoIcons.minus_circle),
                                  onPressed:
                                      selectedRounds <= 1
                                          ? null
                                          : () => setSheetState(() {
                                            infinite = false;
                                            selectedRounds -= 1;
                                          }),
                                ),
                                Text(
                                  '${selectedRounds}x',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('rounds-increment'),
                                  tooltip: 'Increase rounds',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  icon: const Icon(CupertinoIcons.plus_circle),
                                  onPressed:
                                      selectedRounds >= 99
                                          ? null
                                          : () => setSheetState(() {
                                            infinite = false;
                                            selectedRounds += 1;
                                          }),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                unawaited(
                                  controller.setTargetRounds(
                                    selectedRounds,
                                    infinite: infinite,
                                  ),
                                );
                                Navigator.pop(sheetContext);
                              },
                              child: const Text('Apply'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ),
      ),
    );
  }
}
