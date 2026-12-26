import 'dart:async';
// Gene - Nov, 16, 2026: Import dart:math for segment/minute-sweep ring calculations.
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:signals/signals_flutter.dart';

import '../components/glowing_timer_ring.dart';
// Gene - Dec, 26, 2026: import VisualPulseOverlay and settings/app controller for pulse cues
import '../components/visual_pulse_overlay.dart';
import '../controllers/app_controller.dart';
import '../controllers/interval_run_controller.dart';
import '../models/interval_timer.dart';
import '../models/settings.dart';
import '../services/interval_session_service.dart';
import '../services/locator.dart';
import '../theme/app_theme.dart';

class IntervalTimerScreen extends StatefulWidget {
  const IntervalTimerScreen({super.key, required this.timer, this.controller});

  final IntervalTimer timer;

  /// Test seam: production borrows the controller from
  /// [IntervalSessionService].
  final IntervalRunController? controller;

  @override
  State<IntervalTimerScreen> createState() => _IntervalTimerScreenState();
}

class _IntervalTimerScreenState extends State<IntervalTimerScreen> {
  // The session service owns the production controller, so popping this
  // screen minimizes a running schedule instead of killing it. The engine —
  // schedule normalization, ticking, alarms — lives in the controller.
  // Claiming the session writes to the service's signal, so it happens in
  // initState — a write during build would mark the tree dirty mid-build.
  late final IntervalRunController _c;

  // Gene - Dec, 21, 2026: attach run screen so background completion keeps this controller alive
  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      IntervalSessionService().attachScreen();
    }
    _c = widget.controller ?? IntervalSessionService().obtain(widget.timer);
  }

  // final _settings = AppSettings();

  // Gene - Nov, 16, 2026: Prevent low-progress lightness boost from washing out the ring color in Light Mode.
  // Color _getTimerColor(double progress, ColorScheme colorScheme) {
  //   final baseColor = HSLColor.fromColor(colorScheme.primary);
  //   final targetLightness = (baseColor.lightness + 0.15 - progress * 0.3).clamp(
  //     0.2,
  //     0.8,
  //   );
  //   return baseColor.withLightness(targetLightness).toColor();
  // }
  Color _getTimerColor(double progress, ColorScheme colorScheme) {
    final baseColor = HSLColor.fromColor(colorScheme.primary);
    final targetLightness = (baseColor.lightness + 0.04 - progress * 0.14)
        .clamp(0.32, 0.62);
    return baseColor.withLightness(targetLightness).toColor();
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      IntervalSessionService().detachScreen();
      // A running schedule survives the pop (the floater offers the way
      // back); a completed one has nothing to keep alive.
      IntervalSessionService().releaseIfIdle();
    }
    super.dispose();
  }

  void _confirmExit() {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Exit Timer?'),
            content: const Text('Are you sure you want to exit this timer?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext); // Close dialog
                  IntervalSessionService().clear(); // End the session
                  Navigator.pop(context); // Close timer screen
                },
                child: const Text('Exit'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final timeFormat = DateFormat('h:mm:ss a');
    final timeFormatShort = DateFormat('h:mm a');

    return SignalBuilder(
      builder:
          (_) => Scaffold(
            backgroundColor: theme.scaffoldBackgroundColor,
            appBar: AppBar(
              title: Text(widget.timer.name),
              centerTitle: true,
              // Popping minimizes: a running schedule keeps ticking in the
              // session service and the floating chip brings it back.
              leading: IconButton(
                icon: Icon(
                  CupertinoIcons.chevron_down,
                  color: colorScheme.onSurface,
                  size: 22,
                ),
                tooltip: 'Minimize',
                onPressed: () => Navigator.pop(context),
              ),
              actions: [
                // Gene - Nov, 22, 2026: Route mute button through AppController when registered so SettingsScreen and background notifications update immediately.
                // // Sound toggle button
                // IconButton(
                //   icon: Icon(
                //     _settings.soundEnabled
                //         ? CupertinoIcons.speaker_2_fill
                //         : CupertinoIcons.speaker_slash_fill,
                //     color:
                //         _settings.soundEnabled
                //             ? colorScheme.primary
                //             : colorScheme.onSurfaceVariant,
                //     size: 20,
                //   ),
                //   onPressed: () async {
                //     unawaited(HapticFeedback.selectionClick());
                //     final bool newValue = !_settings.soundEnabled;
                //     await _settings.setSoundEnabled(newValue);
                //     setState(() {});
                //   },
                //   tooltip:
                //       _settings.soundEnabled ? 'Mute sound' : 'Enable sound',
                // ),
                // Gene - Dec, 21, 2026: mute only this interval schedule instead of global sound settings
                // IconButton(
                //   icon: Icon(
                //     (locator.isRegistered<AppController>()
                //             ? locator<AppController>().soundEnabled.value
                //             : _settings.soundEnabled)
                //         ? CupertinoIcons.speaker_2_fill
                //         : CupertinoIcons.speaker_slash_fill,
                //     color:
                //         (locator.isRegistered<AppController>()
                //                 ? locator<AppController>().soundEnabled.value
                //                 : _settings.soundEnabled)
                //             ? colorScheme.primary
                //             : colorScheme.onSurfaceVariant,
                //     size: 20,
                //   ),
                //   onPressed: () async {
                //     unawaited(HapticFeedback.selectionClick());
                //     final hasApp = locator.isRegistered<AppController>();
                //     final current =
                //         hasApp
                //             ? locator<AppController>().soundEnabled.value
                //             : _settings.soundEnabled;
                //     final next = !current;
                //     if (hasApp) {
                //       await locator<AppController>().setSoundEnabled(next);
                //     } else {
                //       await _settings.setSoundEnabled(next);
                //     }
                //     if (mounted) {
                //       setState(() {});
                //     }
                //   },
                //   tooltip:
                //       (locator.isRegistered<AppController>()
                //               ? locator<AppController>().soundEnabled.value
                //               : _settings.soundEnabled)
                //           ? 'Mute sound'
                //           : 'Enable sound',
                // ),
                // Gene - Dec, 26, 2026: per-session offline voice coaching toggle beside mute
                IconButton(
                  icon: Icon(
                    _c.isVoiceEnabled.value
                        ? Icons.record_voice_over
                        : Icons.voice_over_off,
                    color:
                        _c.isVoiceEnabled.value
                            ? AppTheme.readableAccent(
                              colorScheme.primary,
                              isDark: theme.brightness == Brightness.dark,
                            )
                            : colorScheme.onSurfaceVariant,
                    size: 20,
                  ),
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    _c.toggleVoice();
                  },
                  tooltip:
                      _c.isVoiceEnabled.value
                          ? 'Disable voice coaching'
                          : 'Enable voice coaching',
                ),
                IconButton(
                  icon: Icon(
                    _c.isMuted.value
                        ? CupertinoIcons.speaker_slash_fill
                        : CupertinoIcons.speaker_2_fill,
                    color:
                        _c.isMuted.value
                            ? colorScheme.onSurfaceVariant
                            : AppTheme.readableAccent(
                              colorScheme.primary,
                              isDark: theme.brightness == Brightness.dark,
                            ),
                    size: 20,
                  ),
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    _c.toggleMute();
                  },
                  tooltip: _c.isMuted.value ? 'Enable sound' : 'Mute sound',
                ),
                IconButton(
                  icon: Icon(
                    CupertinoIcons.xmark,
                    color: colorScheme.onSurface,
                    size: 20,
                  ),
                  tooltip: 'End timer',
                  onPressed: () {
                    if (_c.isCompleted.value) {
                      Navigator.pop(context);
                    } else {
                      _confirmExit();
                    }
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
            // Gene - Dec, 26, 2026: wrap interval body in VisualPulseOverlay for transition pulses
            // body:
            //     _c.isCompleted.value
            //         ? _buildCompletedView(
            //           textTheme,
            //           colorScheme,
            //           timeFormatShort,
            //         )
            //         : _buildRunningView(
            //           textTheme,
            //           colorScheme,
            //           timeFormat,
            //           timeFormatShort,
            //         ),
            body: VisualPulseOverlay(
              pulseCue: _c.pulseCue.value,
              color: colorScheme.primary,
              enabled:
                  locator.isRegistered<AppController>()
                      ? locator<AppController>().visualPulseEnabled.value
                      : AppSettings().visualPulseEnabled,
              child:
                  _c.isCompleted.value
                      ? _buildCompletedView(
                        textTheme,
                        colorScheme,
                        timeFormatShort,
                      )
                      : _buildRunningView(
                        textTheme,
                        colorScheme,
                        timeFormat,
                        timeFormatShort,
                      ),
            ),
          ),
    );
  }

  Widget _buildRunningView(
    TextTheme textTheme,
    ColorScheme colorScheme,
    DateFormat timeFormat,
    DateFormat timeFormatShort,
  ) {
    // Gene - Nov, 14, 2026: Hoist all signal reads synchronously before LayoutBuilder and ListView.builder so SignalBuilder tracks every change.
    // final timeDifference = _c.nextAlarmTime.value.difference(
    //   _c.currentTime.value,
    // );
    // Gene - Nov, 16, 2026: Hoist segmentStartTime and compute progress across the active countdown segment plus a 60s pace ring for >= 2-minute intervals.
    // final currentTime = _c.currentTime.value;
    // final nextAlarmTime = _c.nextAlarmTime.value;
    // final currentAlarmIndex = _c.currentAlarmIndex.value;
    // final isRunning = _c.isRunning.value;
    // final timeDifference = nextAlarmTime.difference(currentTime);
    // final hours = timeDifference.inHours;
    // final minutes = timeDifference.inMinutes % 60;
    // final seconds = timeDifference.inSeconds % 60;
    //
    // // Calculate progress for the current interval
    // final totalSeconds = widget.timer.intervalInSeconds;
    // final remainingSeconds = timeDifference.inSeconds;
    //
    // double progress =
    //     totalSeconds > 0 ? 1.0 - (remainingSeconds / totalSeconds) : 0.0;
    // progress = progress.clamp(0.0, 1.0);
    final currentTime = _c.currentTime.value;
    final nextAlarmTime = _c.nextAlarmTime.value;
    final segmentStartTime = _c.segmentStartTime.value;
    final currentAlarmIndex = _c.currentAlarmIndex.value;
    final isRunning = _c.isRunning.value;
    // Gene - Dec, 23, 2026: read clamped frozen countdown so pause stops ticking and never wraps negative
    // final timeDifference = nextAlarmTime.difference(currentTime);
    final _ = _c.pausedAt.value;
    final timeDifference = _c.untilNextAlarm;
    final hours = timeDifference.inHours;
    final minutes = timeDifference.inMinutes % 60;
    final seconds = timeDifference.inSeconds % 60;

    final totalSegmentMs = math.max(
      0,
      nextAlarmTime.difference(segmentStartTime).inMilliseconds,
    );
    final remainingMs = math.max(0, timeDifference.inMilliseconds);
    final double progress = _c.currentSegmentProgress;
    final double? minuteSweepProgress =
        totalSegmentMs >= 120000
            ? (() {
              if (remainingMs <= 0) return 1.0;
              final remMod = remainingMs % 60000;
              if (remMod == 0) {
                return remainingMs < totalSegmentMs ? 1.0 : 0.0;
              }
              return (60000 - remMod) / 60000.0;
            })()
            : null;

    // Gene - Nov, 14, 2026: Make IntervalTimerScreen responsive with dynamic ring sizing, scalable timeline cards, contrast-safe Play/Pause FAB, control tooltips, and Semantics(liveRegion: true).
    // return SafeArea(
    //   child: Column(
    //     children: [
    //       // Progress indicator (iOS Thin Bar)
    //       ClipRRect(
    //         borderRadius: BorderRadius.circular(2),
    //         child: LinearProgressIndicator(
    //           value:
    //               _c.allAlarmTimes.length > 1
    //                   ? (_c.currentAlarmIndex.value /
    //                           (_c.allAlarmTimes.length - 1))
    //                       .clamp(0.0, 1.0)
    //                   : 0.0,
    //           minHeight: 4,
    //           backgroundColor: colorScheme.onSurface.withValues(alpha: 0.06),
    //           color: colorScheme.primary,
    //         ),
    //       ),
    //
    //       // Timer info
    //       Padding(
    //         padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
    //         child: Column(
    //           children: [
    //             Text(
    //               'Current Time',
    //               style: textTheme.bodySmall?.copyWith(
    //                 color: colorScheme.onSurfaceVariant,
    //               ),
    //             ),
    //             const SizedBox(height: 2),
    //             Text(
    //               timeFormat.format(_c.currentTime.value),
    //               style: textTheme.headlineSmall?.copyWith(
    //                 fontWeight: FontWeight.w700,
    //                 letterSpacing: -0.4,
    //               ),
    //             ),
    //             const SizedBox(height: 14),
    //             Container(
    //               padding: const EdgeInsets.symmetric(
    //                 horizontal: 14,
    //                 vertical: 6,
    //               ),
    //               decoration: BoxDecoration(
    //                 color: colorScheme.primary.withValues(alpha: 0.12),
    //                 borderRadius: BorderRadius.circular(AppTheme.pillRadius),
    //               ),
    //               child: Row(
    //                 mainAxisSize: MainAxisSize.min,
    //                 children: [
    //                   Text(
    //                     'Alarm ${_c.currentAlarmIndex.value + 1} of ${_c.allAlarmTimes.length}',
    //                     style: textTheme.bodySmall?.copyWith(
    //                       color: colorScheme.primary,
    //                       fontWeight: FontWeight.w700,
    //                     ),
    //                   ),
    //                   const SizedBox(width: 10),
    //                   Icon(
    //                     CupertinoIcons.bell_fill,
    //                     size: 13,
    //                     color: colorScheme.primary,
    //                   ),
    //                   const SizedBox(width: 4),
    //                   Text(
    //                     widget.timer.alarmSound.displayName,
    //                     style: TextStyle(
    //                       fontSize: 12,
    //                       color: colorScheme.primary,
    //                       fontWeight: FontWeight.w700,
    //                     ),
    //                   ),
    //                 ],
    //               ),
    //             ),
    //           ],
    //         ),
    //       ),
    //
    //       // Next alarm countdown inside GlowingTimerRing
    //       Expanded(
    //         child: Center(
    //           child: GlowingTimerRing(
    //             progress: progress,
    //             color: _getTimerColor(progress, colorScheme),
    //             backgroundColor: colorScheme.onSurface.withValues(alpha: 0.08),
    //             size: 280,
    //             strokeWidth: 20,
    //             child: Column(
    //               mainAxisSize: MainAxisSize.min,
    //               children: [
    //                 Text(
    //                   '${hours > 0 ? '${hours.toString()}:' : ''}${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
    //                   style: TextStyle(
    //                     fontSize: hours > 0 ? 46 : 60,
    //                     fontWeight: FontWeight.w900,
    //                     color: colorScheme.onSurface,
    //                     letterSpacing: -1.5,
    //                     fontFeatures: const [FontFeature.tabularFigures()],
    //                   ),
    //                 ),
    //                 Text(
    //                   'till next alarm',
    //                   style: textTheme.titleSmall?.copyWith(
    //                     color: colorScheme.onSurfaceVariant,
    //                     fontWeight: FontWeight.w500,
    //                   ),
    //                 ),
    //               ],
    //             ),
    //           ),
    //         ),
    //       ),
    //
    //       // Alarm list (iOS Inset Timeline)
    //       Container(
    //         height: 130,
    //         padding: const EdgeInsets.symmetric(vertical: 12),
    //         decoration: BoxDecoration(
    //           color: colorScheme.surfaceContainerLow,
    //           border: Border(
    //             top: BorderSide(color: colorScheme.outlineVariant, width: 0.8),
    //           ),
    //         ),
    //         child: Column(
    //           crossAxisAlignment: CrossAxisAlignment.start,
    //           children: [
    //             Padding(
    //               padding: const EdgeInsets.symmetric(
    //                 horizontal: 20,
    //                 vertical: 2,
    //               ),
    //               child: Row(
    //                 mainAxisAlignment: MainAxisAlignment.spaceBetween,
    //                 children: [
    //                   Text(
    //                     'Alarm Schedule',
    //                     style: textTheme.titleSmall?.copyWith(
    //                       fontWeight: FontWeight.w700,
    //                     ),
    //                   ),
    //                   Flexible(
    //                     child: Text(
    //                       'Next: ${timeFormatShort.format(_c.nextAlarmTime.value)}',
    //                       maxLines: 1,
    //                       overflow: TextOverflow.ellipsis,
    //                       style: textTheme.bodySmall?.copyWith(
    //                         color: colorScheme.primary,
    //                         fontWeight: FontWeight.w700,
    //                       ),
    //                     ),
    //                   ),
    //                 ],
    //               ),
    //             ),
    //             const SizedBox(height: 8),
    //             Expanded(
    //               child: ListView.builder(
    //                 scrollDirection: Axis.horizontal,
    //                 itemCount: _c.allAlarmTimes.length,
    //                 padding: const EdgeInsets.symmetric(horizontal: 16),
    //                 itemBuilder: (context, index) {
    //                   final alarmTime = _c.allAlarmTimes[index];
    //                   final isCurrentAlarm =
    //                       index == _c.currentAlarmIndex.value;
    //                   final isPastAlarm = index < _c.currentAlarmIndex.value;
    //
    //                   return Container(
    //                     width: 78,
    //                     margin: const EdgeInsets.symmetric(horizontal: 5),
    //                     decoration: BoxDecoration(
    //                       color:
    //                           isCurrentAlarm
    //                               ? colorScheme.primary.withValues(alpha: 0.12)
    //                               : colorScheme.surface,
    //                       borderRadius: BorderRadius.circular(12),
    //                       border: Border.all(
    //                         color:
    //                             isCurrentAlarm
    //                                 ? colorScheme.primary
    //                                 : colorScheme.outlineVariant,
    //                         width: isCurrentAlarm ? 1.5 : 0.8,
    //                       ),
    //                     ),
    //                     child: Column(
    //                       mainAxisAlignment: MainAxisAlignment.center,
    //                       children: [
    //                         Text(
    //                           '#${index + 1}',
    //                           style: TextStyle(
    //                             fontWeight: FontWeight.w700,
    //                             fontSize: 12,
    //                             color:
    //                                 isCurrentAlarm
    //                                     ? colorScheme.primary
    //                                     : isPastAlarm
    //                                     ? colorScheme.onSurfaceVariant
    //                                     : colorScheme.onSurface,
    //                           ),
    //                         ),
    //                         const SizedBox(height: 2),
    //                         Text(
    //                           timeFormatShort.format(alarmTime),
    //                           style: TextStyle(
    //                             fontSize: 11,
    //                             fontWeight:
    //                                 isCurrentAlarm
    //                                     ? FontWeight.w700
    //                                     : FontWeight.normal,
    //                             color:
    //                                 isCurrentAlarm
    //                                     ? colorScheme.primary
    //                                     : isPastAlarm
    //                                     ? colorScheme.onSurfaceVariant
    //                                     : colorScheme.onSurface,
    //                           ),
    //                         ),
    //                         const SizedBox(height: 4),
    //                         Icon(
    //                           isPastAlarm
    //                               ? CupertinoIcons.check_mark_circled_solid
    //                               : CupertinoIcons.circle,
    //                           size: 14,
    //                           color:
    //                               isPastAlarm
    //                                   ? AppTheme.iosGreen
    //                                   : isCurrentAlarm
    //                                   ? colorScheme.primary
    //                                   : colorScheme.onSurfaceVariant.withValues(
    //                                     alpha: 0.4,
    //                                   ),
    //                         ),
    //                       ],
    //                     ),
    //                   );
    //                 },
    //               ),
    //             ),
    //           ],
    //         ),
    //       ),
    //
    //       // Control buttons
    //       Padding(
    //         padding: const EdgeInsets.symmetric(
    //           horizontal: 24.0,
    //           vertical: 20.0,
    //         ),
    //         child: Row(
    //           mainAxisAlignment: MainAxisAlignment.center,
    //           children: [
    //             IconButton(
    //               icon: const Icon(CupertinoIcons.restart),
    //               onPressed: () {
    //                 HapticFeedback.selectionClick();
    //                 _c.reset();
    //               },
    //               iconSize: 24,
    //               color: colorScheme.onSurfaceVariant,
    //               style: IconButton.styleFrom(
    //                 backgroundColor: colorScheme.surfaceContainerHighest,
    //                 padding: const EdgeInsets.all(14),
    //               ),
    //             ),
    //             const SizedBox(width: 24),
    //             FloatingActionButton.large(
    //               heroTag: 'play_pause',
    //               onPressed: () {
    //                 HapticFeedback.mediumImpact();
    //                 _c.toggle();
    //               },
    //               backgroundColor: colorScheme.primary,
    //               foregroundColor: Colors.white,
    //               elevation: 6,
    //               shape: const CircleBorder(),
    //               child: Icon(
    //                 _c.isRunning.value
    //                     ? CupertinoIcons.pause_fill
    //                     : CupertinoIcons.play_fill,
    //                 size: 36,
    //               ),
    //             ),
    //             const SizedBox(width: 24),
    //             IconButton(
    //               icon: const Icon(CupertinoIcons.forward_fill),
    //               onPressed: () {
    //                 HapticFeedback.selectionClick();
    //                 _c.skipToNext();
    //               },
    //               iconSize: 24,
    //               color: colorScheme.onSurfaceVariant,
    //               style: IconButton.styleFrom(
    //                 backgroundColor: colorScheme.surfaceContainerHighest,
    //                 padding: const EdgeInsets.all(14),
    //               ),
    //             ),
    //           ],
    //         ),
    //       ),
    //     ],
    //   ),
    // );
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readablePrimary = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );
    // Gene - Dec, 23, 2026: match orange paused accent used on the interval list card
    final readablePaused = AppTheme.readableAccent(
      AppTheme.iosOrange,
      isDark: isDark,
    );

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ringSize = (constraints.maxHeight * 0.34).clamp(140.0, 280.0);
          final strokeWidth = (ringSize * 0.072).clamp(12.0, 20.0);
          final timelineHeight =
              (130.0 * textScale.clamp(1.0, 1.45)).roundToDouble();
          final cardWidth = (78.0 * textScale.clamp(1.0, 1.35)).roundToDouble();

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Progress indicator (iOS Thin Bar)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      // value:
                      //     _c.allAlarmTimes.length > 1
                      //         ? (_c.currentAlarmIndex.value /
                      //                 (_c.allAlarmTimes.length - 1))
                      //             .clamp(0.0, 1.0)
                      //         : 0.0,
                      value:
                          _c.allAlarmTimes.length > 1
                              ? (currentAlarmIndex /
                                      (_c.allAlarmTimes.length - 1))
                                  .clamp(0.0, 1.0)
                              : 0.0,
                      minHeight: 4,
                      backgroundColor: colorScheme.onSurface.withValues(
                        alpha: 0.06,
                      ),
                      color: colorScheme.primary,
                    ),
                  ),

                  // Timer info + liveRegion alarm announcement
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: constraints.maxHeight < 600 ? 10 : 16,
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Current Time',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          // timeFormat.format(_c.currentTime.value),
                          timeFormat.format(currentTime),
                          style: textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          container: true,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              // Gene - Dec, 23, 2026: tint status pill orange and show Paused badge when stopped
                              // color: colorScheme.primary.withValues(
                              //   alpha: 0.12,
                              // ),
                              color:
                                  isRunning
                                      ? colorScheme.primary.withValues(
                                        alpha: 0.12,
                                      )
                                      : AppTheme.iosOrange.withValues(
                                        alpha: isDark ? 0.22 : 0.14,
                                      ),
                              borderRadius: BorderRadius.circular(
                                AppTheme.pillRadius,
                              ),
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (!isRunning)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: const BoxDecoration(
                                          color: AppTheme.iosOrange,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Paused',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: readablePaused,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                Text(
                                  // 'Alarm ${_c.currentAlarmIndex.value + 1} of ${_c.allAlarmTimes.length}',
                                  'Alarm ${currentAlarmIndex + 1} of ${_c.allAlarmTimes.length}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color:
                                        isRunning
                                            ? readablePrimary
                                            : readablePaused,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      CupertinoIcons.bell_fill,
                                      size: 13,
                                      color:
                                          isRunning
                                              ? readablePrimary
                                              : readablePaused,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        widget.timer.alarmSound.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color:
                                              isRunning
                                                  ? readablePrimary
                                                  : readablePaused,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Next alarm countdown inside GlowingTimerRing
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      // Gene - Nov, 16, 2026: Pass secondaryProgress 60s pace ring and extra inner clearance padding for multi-minute / 1h+ timers.
                      // child: GlowingTimerRing(
                      //   progress: progress,
                      //   color: _getTimerColor(progress, colorScheme),
                      //   backgroundColor: colorScheme.onSurface.withValues(
                      //     alpha: 0.08,
                      //   ),
                      //   size: ringSize,
                      //   strokeWidth: strokeWidth,
                      //   child: Padding(
                      //     padding: EdgeInsets.symmetric(
                      //       horizontal: strokeWidth + 12,
                      //     ),
                      child: GlowingTimerRing(
                        progress: progress,
                        secondaryProgress: minuteSweepProgress,
                        // Gene - Dec, 23, 2026: dim ring orange while paused
                        // color: _getTimerColor(progress, colorScheme),
                        color:
                            isRunning
                                ? _getTimerColor(progress, colorScheme)
                                : AppTheme.iosOrange.withValues(alpha: 0.65),
                        backgroundColor: colorScheme.onSurface.withValues(
                          alpha: 0.08,
                        ),
                        size: ringSize,
                        strokeWidth: strokeWidth,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal:
                                strokeWidth +
                                (minuteSweepProgress != null ? 20 : 12),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${hours > 0 ? '${hours.toString()}:' : ''}${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
                                  style: TextStyle(
                                    fontSize: hours > 0 ? 46 : 60,
                                    fontWeight: FontWeight.w900,
                                    color: colorScheme.onSurface,
                                    letterSpacing: -1.5,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                // Gene - Dec, 23, 2026: show paused label inside the ring instead of till next alarm
                                // Text(
                                //   'till next alarm',
                                //   style: textTheme.titleSmall?.copyWith(
                                //     color: colorScheme.onSurfaceVariant,
                                //     fontWeight: FontWeight.w500,
                                //   ),
                                // ),
                                Text(
                                  isRunning
                                      ? 'till next alarm'
                                      : 'alarms paused',
                                  style: textTheme.titleSmall?.copyWith(
                                    color:
                                        isRunning
                                            ? colorScheme.onSurfaceVariant
                                            : readablePaused,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Alarm list (iOS Inset Timeline)
                  Container(
                    height: timelineHeight,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      border: Border(
                        top: BorderSide(
                          color: colorScheme.outlineVariant,
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  'Alarm Schedule',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  // 'Next: ${timeFormatShort.format(_c.nextAlarmTime.value)}',
                                  'Next: ${timeFormatShort.format(nextAlarmTime)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: readablePrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: _c.allAlarmTimes.length,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemBuilder: (context, index) {
                              final alarmTime = _c.allAlarmTimes[index];
                              // final isCurrentAlarm =
                              //     index == _c.currentAlarmIndex.value;
                              // final isPastAlarm =
                              //     index < _c.currentAlarmIndex.value;
                              final isCurrentAlarm = index == currentAlarmIndex;
                              final isPastAlarm = index < currentAlarmIndex;

                              return Container(
                                width: cardWidth,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isCurrentAlarm
                                          ? colorScheme.primary.withValues(
                                            alpha: 0.12,
                                          )
                                          : colorScheme.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color:
                                        isCurrentAlarm
                                            ? colorScheme.primary
                                            : colorScheme.outlineVariant,
                                    width: isCurrentAlarm ? 1.5 : 0.8,
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '#${index + 1}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                          color:
                                              isCurrentAlarm
                                                  ? readablePrimary
                                                  : isPastAlarm
                                                  ? colorScheme.onSurfaceVariant
                                                  : colorScheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        timeFormatShort.format(alarmTime),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight:
                                              isCurrentAlarm
                                                  ? FontWeight.w700
                                                  : FontWeight.normal,
                                          color:
                                              isCurrentAlarm
                                                  ? readablePrimary
                                                  : isPastAlarm
                                                  ? colorScheme.onSurfaceVariant
                                                  : colorScheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Icon(
                                        isPastAlarm
                                            ? CupertinoIcons
                                                .check_mark_circled_solid
                                            : CupertinoIcons.circle,
                                        size: 14,
                                        color:
                                            isPastAlarm
                                                ? AppTheme.readableAccent(
                                                  AppTheme.iosGreen,
                                                  isDark:
                                                      colorScheme.brightness ==
                                                      Brightness.dark,
                                                )
                                                : isCurrentAlarm
                                                ? readablePrimary
                                                : colorScheme.onSurfaceVariant
                                                    .withValues(alpha: 0.72),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Control buttons
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 24.0,
                      vertical: constraints.maxHeight < 600 ? 12.0 : 20.0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Reset schedule',
                          icon: const Icon(CupertinoIcons.restart),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            _c.reset();
                          },
                          iconSize: 24,
                          color: colorScheme.onSurfaceVariant,
                          style: IconButton.styleFrom(
                            backgroundColor:
                                colorScheme.surfaceContainerHighest,
                            padding: const EdgeInsets.all(14),
                          ),
                        ),
                        const SizedBox(width: 24),
                        FloatingActionButton.large(
                          heroTag: 'play_pause',
                          // tooltip:
                          //     _c.isRunning.value
                          //         ? 'Pause schedule'
                          //         : 'Resume schedule',
                          tooltip:
                              isRunning ? 'Pause schedule' : 'Resume schedule',
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            _c.toggle();
                          },
                          backgroundColor: colorScheme.primary,
                          foregroundColor: AppTheme.onColor(
                            colorScheme.primary,
                          ),
                          elevation: 6,
                          shape: const CircleBorder(),
                          child: Icon(
                            // _c.isRunning.value
                            //     ? CupertinoIcons.pause_fill
                            //     : CupertinoIcons.play_fill,
                            isRunning
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            size: 36,
                          ),
                        ),
                        const SizedBox(width: 24),
                        IconButton(
                          tooltip: 'Next alarm',
                          icon: const Icon(CupertinoIcons.forward_fill),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            _c.skipToNext();
                          },
                          iconSize: 24,
                          color: colorScheme.onSurfaceVariant,
                          style: IconButton.styleFrom(
                            backgroundColor:
                                colorScheme.surfaceContainerHighest,
                            padding: const EdgeInsets.all(14),
                          ),
                        ),
                      ],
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

  // Gene - Nov, 14, 2026: Wrap completed interval view in SafeArea + SingleChildScrollView and derive contrast-safe check-mark ink.
  // Widget _buildCompletedView(
  //   TextTheme textTheme,
  //   ColorScheme colorScheme,
  //   DateFormat timeFormatShort,
  // ) {
  //   return Center(
  //     child: Padding(
  //       padding: const EdgeInsets.all(24.0),
  //       child: Column(
  //         mainAxisAlignment: MainAxisAlignment.center,
  //         children: [
  //           Container(
  //             width: 90,
  //             height: 90,
  //             decoration: BoxDecoration(
  //               gradient: LinearGradient(
  //                 colors: [
  //                   colorScheme.primary,
  //                   colorScheme.primary.withValues(alpha: 0.8),
  //                 ],
  //                 begin: Alignment.topLeft,
  //                 end: Alignment.bottomRight,
  //               ),
  //               shape: BoxShape.circle,
  //               boxShadow: [
  //                 BoxShadow(
  //                   color: colorScheme.primary.withValues(alpha: 0.35),
  //                   blurRadius: 20,
  //                   offset: const Offset(0, 8),
  //                 ),
  //               ],
  //             ),
  //             child: const Icon(
  //               CupertinoIcons.check_mark,
  //               size: 48,
  //               color: Colors.white,
  //             ),
  //           ),
  //           const SizedBox(height: 24),
  //           Text(
  //             'Timer Complete!',
  //             style: textTheme.headlineLarge?.copyWith(
  //               fontWeight: FontWeight.w800,
  //               letterSpacing: -0.8,
  //             ),
  //           ),
  //           const SizedBox(height: 8),
  //           Text(
  //             'All ${_c.allAlarmTimes.length} alarms have been triggered',
  //             style: textTheme.titleMedium?.copyWith(
  //               color: colorScheme.onSurfaceVariant,
  //             ),
  //           ),
  //           const SizedBox(height: 14),
  //           Container(
  //             padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  //             decoration: BoxDecoration(
  //               color: colorScheme.surfaceContainerHighest,
  //               borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //             ),
  //             child: Text(
  //               'Time Range: ${DateFormat('h:mm a').format(_c.allAlarmTimes.first)} - ${DateFormat('h:mm a').format(_c.allAlarmTimes.last)}',
  //               style: textTheme.bodySmall?.copyWith(
  //                 fontWeight: FontWeight.w600,
  //               ),
  //             ),
  //           ),
  //           const SizedBox(height: 24),
  //           SizedBox(
  //             width: 260,
  //             height: 46,
  //             child: OutlinedButton.icon(
  //               key: const Key('interval-snooze-5m'),
  //               onPressed: () {
  //                 HapticFeedback.selectionClick();
  //                 _c.snooze(const Duration(minutes: 5));
  //               },
  //               icon: const Icon(CupertinoIcons.zzz, size: 18),
  //               label: const Text('Snooze +5m'),
  //               style: OutlinedButton.styleFrom(
  //                 shape: RoundedRectangleBorder(
  //                   borderRadius: BorderRadius.circular(14),
  //                 ),
  //               ),
  //             ),
  //           ),
  //           const SizedBox(height: 12),
  //           SizedBox(
  //             width: 260,
  //             height: 50,
  //             child: ElevatedButton.icon(
  //               onPressed: () {
  //                 HapticFeedback.selectionClick();
  //                 _c.reset();
  //               },
  //               icon: const Icon(CupertinoIcons.restart, size: 18),
  //               label: const Text('Restart Timer'),
  //               style: ElevatedButton.styleFrom(
  //                 shape: RoundedRectangleBorder(
  //                   borderRadius: BorderRadius.circular(14),
  //                 ),
  //               ),
  //             ),
  //           ),
  //           const SizedBox(height: 12),
  //           TextButton(
  //             onPressed: () => Navigator.pop(context),
  //             child: Text(
  //               'Back to Timers',
  //               style: textTheme.titleSmall?.copyWith(
  //                 color: colorScheme.onSurfaceVariant,
  //               ),
  //             ),
  //           ),
  //         ],
  //       ),
  //     ),
  //   );
  // }
  Widget _buildCompletedView(
    TextTheme textTheme,
    ColorScheme colorScheme,
    DateFormat timeFormatShort,
  ) {
    final onPrimary = AppTheme.onColor(colorScheme.primary);

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colorScheme.primary,
                      colorScheme.primary.withValues(alpha: 0.8),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.primary.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Icon(
                  CupertinoIcons.check_mark,
                  size: 48,
                  color: onPrimary,
                ),
              ),
              const SizedBox(height: 24),
              // Gene - Dec, 25, 2026: announce interval completion to screen readers
              // Text(
              //   'Timer Complete!',
              //   textAlign: TextAlign.center,
              //   style: textTheme.headlineLarge?.copyWith(
              //     fontWeight: FontWeight.w800,
              //     letterSpacing: -0.8,
              //   ),
              // ),
              // const SizedBox(height: 8),
              // Text(
              //   'All ${_c.allAlarmTimes.length} alarms have been triggered',
              //   textAlign: TextAlign.center,
              //   style: textTheme.titleMedium?.copyWith(
              //     color: colorScheme.onSurfaceVariant,
              //   ),
              // ),
              Semantics(
                liveRegion: true,
                container: true,
                header: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Timer Complete!',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'All ${_c.allAlarmTimes.length} alarms have been triggered',
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                ),
                child: Text(
                  'Time Range: ${DateFormat('h:mm a').format(_c.allAlarmTimes.first)} - ${DateFormat('h:mm a').format(_c.allAlarmTimes.last)}',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Gene - Nov, 8, 2026: Added Snooze +5m button on the completed interval/time-alert screen.
              // Gene - Dec, 25, 2026: use minWidth/minHeight so completion buttons grow cleanly with large text
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 260, minHeight: 46),
                child: OutlinedButton.icon(
                  key: const Key('interval-snooze-5m'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _c.snooze(const Duration(minutes: 5));
                  },
                  icon: const Icon(CupertinoIcons.zzz, size: 18),
                  label: const Text('Snooze +5m'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 260, minHeight: 50),
                child: ElevatedButton.icon(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _c.reset();
                  },
                  icon: const Icon(CupertinoIcons.restart, size: 18),
                  label: const Text('Restart Timer'),
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Back to Timers',
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
