import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

import '../components/glowing_timer_ring.dart';
// Gene - Dec, 26, 2026: import VisualPulseOverlay and settings/app controller for pulse cues
import '../components/visual_pulse_overlay.dart';
import '../controllers/activity_run_controller.dart';
import '../controllers/app_controller.dart';
import '../models/activity_timer.dart';
import '../models/interval_phase.dart';
import '../models/settings.dart';
import '../services/activity_session_service.dart';
import '../services/locator.dart';
import '../theme/app_theme.dart';
import '../utils/time_format.dart';

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key, required this.sequence, this.controller});

  final TimerSequence sequence;

  /// Test seam: production borrows the controller from
  /// [ActivitySessionService].
  final ActivityRunController? controller;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> {
  // The session service owns the production controller, so popping this
  // screen minimizes the routine instead of killing it. The engine — the
  // clock, cues, looping, alarms, history — lives in the controller.
  // Claiming the session writes to the service's signal, so it happens in
  // initState — a write during build would mark the tree dirty mid-build.
  late final ActivityRunController _c;

  // Gene - Dec, 21, 2026: attach run screen so background completion keeps this controller alive for Snooze and Restart
  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      ActivitySessionService().attachScreen();
    }
    _c = widget.controller ?? ActivitySessionService().obtain(widget.sequence);
  }

  // final _settings = AppSettings();

  @override
  void dispose() {
    if (widget.controller == null) {
      ActivitySessionService().detachScreen();
      // A running routine survives the pop (the floater offers the way
      // back); a completed one has nothing to keep alive.
      ActivitySessionService().releaseIfIdle();
    }
    super.dispose();
  }

  void _confirmExit() {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Exit Activity?'),
            content: const Text('Are you sure you want to exit this activity?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  ActivitySessionService().clear();
                  Navigator.pop(context);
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
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    // Gene - Dec, 26, 2026: move Scaffold and AppBar outside high-frequency clock ticks; only the ring and countdown read remainingMs
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(widget.sequence.name),
        centerTitle: true,
        // Popping minimizes: a running routine keeps ticking in the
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
          SignalBuilder(
            builder:
                (_) => IconButton(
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
          ),
          SignalBuilder(
            builder:
                (_) => IconButton(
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
          ),
          IconButton(
            icon: Icon(
              CupertinoIcons.xmark,
              color: colorScheme.onSurface,
              size: 20,
            ),
            tooltip: 'End routine',
            onPressed: () {
              if (_c.isCompleted.value) {
                Navigator.pop(context);
              } else {
                _confirmExit();
              }
            },
          ),
          SignalBuilder(
            builder:
                (_) => IconButton(
                  icon: const Icon(CupertinoIcons.repeat, size: 20),
                  color:
                      _c.loopEnabled.value
                          ? AppTheme.readableAccent(
                            colorScheme.primary,
                            isDark: theme.brightness == Brightness.dark,
                          )
                          : colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.72,
                          ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _c.toggleLoop();
                  },
                  tooltip:
                      _c.loopEnabled.value ? 'Disable loop' : 'Enable loop',
                ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SignalBuilder(
        builder: (_) {
          final isCompleted = _c.isCompleted.value;
          final isPreparing = _c.isPreparing.value;
          final currentIndex = _c.currentIndex.value;
          final activePhase =
              isPreparing
                  ? IntervalPhase.prepare
                  : _c.timers[currentIndex].phase;
          final pulseEnabled =
              locator.isRegistered<AppController>()
                  ? locator<AppController>().visualPulseEnabled.value
                  : AppSettings().visualPulseEnabled;

          return VisualPulseOverlay(
            pulseCue: _c.pulseCue.value,
            color: _getPhaseColor(activePhase, 0.0, colorScheme.primary),
            enabled: pulseEnabled,
            child:
                isCompleted
                    ? _buildCompletedView(textTheme, colorScheme)
                    : isLandscape
                    ? _buildLandscapeLayout(textTheme, colorScheme)
                    : _buildPortraitLayout(textTheme, colorScheme),
          );
        },
      ),
    );
  }

  ({double progress, int remainingSeconds, double? minuteSweepProgress})
  _computeLiveClockMetrics() {
    final remainingMs = math.max(0, _c.remainingMs.value);
    final remainingSeconds = (remainingMs / 1000).ceil();
    final totalDurationMs = _c.currentDurationMs;
    final double progress =
        totalDurationMs > 0
            ? (1 - (remainingMs / totalDurationMs)).clamp(0.0, 1.0)
            : 0.0;
    final double? minuteSweepProgress =
        totalDurationMs >= 120000
            ? (() {
              if (remainingMs <= 0) return 1.0;
              final remMod = remainingMs % 60000;
              if (remMod == 0) {
                return remainingMs < totalDurationMs ? 1.0 : 0.0;
              }
              return (60000 - remMod) / 60000.0;
            })()
            : null;
    return (
      progress: progress,
      remainingSeconds: remainingSeconds,
      minuteSweepProgress: minuteSweepProgress,
    );
  }

  // Previous full-Scaffold SignalBuilder kept commented out (Dec 26, 2026):
  //   return SignalBuilder(
  //     builder: (_) {
  //       // Gene - Nov, 16, 2026: Compute 60s pace sweep progress for multi-minute / 1h+ activity timers and pass to portrait layout.
  //       // final remainingMs = math.max(0, _c.remainingMs.value);
  //       // final remainingSeconds = (remainingMs / 1000).ceil();
  //       // final double progress =
  //       //     _c.currentDurationMs > 0
  //       //         ? (1 - (remainingMs / _c.currentDurationMs)).clamp(0.0, 1.0)
  //       //         : 0.0;
  //       final remainingMs = math.max(0, _c.remainingMs.value);
  //       final remainingSeconds = (remainingMs / 1000).ceil();
  //       final totalDurationMs = _c.currentDurationMs;
  //       final double progress =
  //           totalDurationMs > 0
  //               ? (1 - (remainingMs / totalDurationMs)).clamp(0.0, 1.0)
  //               : 0.0;
  //       final double? minuteSweepProgress =
  //           totalDurationMs >= 120000
  //               ? (() {
  //                 if (remainingMs <= 0) return 1.0;
  //                 final remMod = remainingMs % 60000;
  //                 if (remMod == 0) {
  //                   return remainingMs < totalDurationMs ? 1.0 : 0.0;
  //                 }
  //                 return (60000 - remMod) / 60000.0;
  //               })()
  //               : null;
  //
  //       return Scaffold(
  //         backgroundColor: theme.scaffoldBackgroundColor,
  //         appBar: AppBar(
  //           title: Text(widget.sequence.name),
  //           centerTitle: true,
  //           leading: IconButton(
  //             icon: Icon(
  //               CupertinoIcons.chevron_down,
  //               color: colorScheme.onSurface,
  //               size: 22,
  //             ),
  //             tooltip: 'Minimize',
  //             onPressed: () => Navigator.pop(context),
  //           ),
  //           actions: [
  //             // Gene - Nov, 22, 2026: Route mute button through AppController when registered so SettingsScreen and background notifications update immediately.
  //             // Gene - Dec, 21, 2026: mute only this routine instead of global app sound settings
  //             // Gene - Dec, 26, 2026: per-session offline voice coaching toggle beside mute
  //             IconButton(
  //               icon: Icon(
  //                 _c.isVoiceEnabled.value
  //                     ? Icons.record_voice_over
  //                     : Icons.voice_over_off,
  //                 color:
  //                     _c.isVoiceEnabled.value
  //                         ? AppTheme.readableAccent(
  //                           colorScheme.primary,
  //                           isDark: theme.brightness == Brightness.dark,
  //                         )
  //                         : colorScheme.onSurfaceVariant,
  //                 size: 20,
  //               ),
  //               onPressed: () {
  //                 unawaited(HapticFeedback.selectionClick());
  //                 _c.toggleVoice();
  //               },
  //               tooltip:
  //                   _c.isVoiceEnabled.value
  //                       ? 'Disable voice coaching'
  //                       : 'Enable voice coaching',
  //             ),
  //             IconButton(
  //               icon: Icon(
  //                 _c.isMuted.value
  //                     ? CupertinoIcons.speaker_slash_fill
  //                     : CupertinoIcons.speaker_2_fill,
  //                 color:
  //                     _c.isMuted.value
  //                         ? colorScheme.onSurfaceVariant
  //                         : AppTheme.readableAccent(
  //                           colorScheme.primary,
  //                           isDark: theme.brightness == Brightness.dark,
  //                         ),
  //                 size: 20,
  //               ),
  //               onPressed: () {
  //                 unawaited(HapticFeedback.selectionClick());
  //                 _c.toggleMute();
  //               },
  //               tooltip: _c.isMuted.value ? 'Enable sound' : 'Mute sound',
  //             ),
  //             IconButton(
  //               icon: Icon(
  //                 CupertinoIcons.xmark,
  //                 color: colorScheme.onSurface,
  //                 size: 20,
  //               ),
  //               tooltip: 'End routine',
  //               onPressed: () {
  //                 if (_c.isCompleted.value) {
  //                   Navigator.pop(context);
  //                 } else {
  //                   _confirmExit();
  //                 }
  //               },
  //             ),
  //             IconButton(
  //               icon: Icon(
  //                 _c.loopEnabled.value
  //                     ? CupertinoIcons.repeat
  //                     : CupertinoIcons.repeat,
  //                 color:
  //                     _c.loopEnabled.value
  //                         ? AppTheme.readableAccent(
  //                           colorScheme.primary,
  //                           isDark: theme.brightness == Brightness.dark,
  //                         )
  //                         : colorScheme.onSurfaceVariant.withValues(
  //                           alpha: 0.72,
  //                         ),
  //                 size: 20,
  //               ),
  //               onPressed: () {
  //                 HapticFeedback.selectionClick();
  //                 _c.toggleLoop();
  //               },
  //               tooltip: _c.loopEnabled.value ? 'Disable loop' : 'Enable loop',
  //             ),
  //             const SizedBox(width: 4),
  //           ],
  //         ),
  //         body: VisualPulseOverlay(
  //           pulseCue: _c.pulseCue.value,
  //           color: _getPhaseColor(
  //             _c.isPreparing.value
  //                 ? IntervalPhase.prepare
  //                 : _c.currentTimer.phase,
  //             progress,
  //             colorScheme.primary,
  //           ),
  //           enabled:
  //               locator.isRegistered<AppController>()
  //                   ? locator<AppController>().visualPulseEnabled.value
  //                   : AppSettings().visualPulseEnabled,
  //           child:
  //               _c.isCompleted.value
  //                   ? _buildCompletedView(textTheme, colorScheme)
  //                   : isLandscape
  //                   ? _buildLandscapeLayout(
  //                     progress,
  //                     remainingSeconds,
  //                     textTheme,
  //                     colorScheme,
  //                   )
  //                   : _buildPortraitLayout(
  //                     progress,
  //                     remainingSeconds,
  //                     textTheme,
  //                     colorScheme,
  //                     minuteSweepProgress: minuteSweepProgress,
  //                   ),
  //         ),
  //       );
  //     },
  //   );

  // PORTRAIT LAYOUT
  // Gene - Nov, 14, 2026: Make TimerScreen portrait layout scrollable with dynamic ring sizing, Semantics(liveRegion: true), >=44pt adjustment buttons, AA button/pill contrast, and icon tooltips.
  // Widget _buildPortraitLayout(
  //   double progress,
  //   int remainingSeconds,
  //   TextTheme textTheme,
  //   ColorScheme colorScheme,
  // ) {
  //   final currentTimer = _c.timers[_c.currentIndex.value];
  //   final activePhase =
  //       _c.isPreparing.value ? IntervalPhase.prepare : currentTimer.phase;
  //   final phaseColor = _getPhaseColor(activePhase, progress);
  //
  //   return SafeArea(
  //     child: Column(
  //       children: [
  //         // Sequence Progress Bar (iOS Thin Bar)
  //         ClipRRect(
  //           borderRadius: BorderRadius.circular(2),
  //           child: LinearProgressIndicator(
  //             value:
  //                 _c.isPreparing.value
  //                     ? 0.0
  //                     : ((_c.currentIndex.value + progress) / _c.timers.length)
  //                         .clamp(0.0, 1.0),
  //             minHeight: 4,
  //             backgroundColor: colorScheme.onSurface.withValues(alpha: 0.06),
  //             color: phaseColor,
  //           ),
  //         ),
  //         const SizedBox(height: 16),
  //
  //         // Phase & Step Pills
  //         Padding(
  //           padding: const EdgeInsets.symmetric(horizontal: 20.0),
  //           child: Row(
  //             mainAxisAlignment: MainAxisAlignment.center,
  //             children: [
  //               _buildPhasePill(activePhase, phaseColor),
  //               const SizedBox(width: 8),
  //               if (!_c.isPreparing.value) ...[
  //                 Container(
  //                   padding: const EdgeInsets.symmetric(
  //                     horizontal: 10,
  //                     vertical: 5,
  //                   ),
  //                   decoration: BoxDecoration(
  //                     color: colorScheme.surfaceContainerHighest,
  //                     borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //                   ),
  //                   child: Text(
  //                     '${_c.currentIndex.value + 1} of ${_c.timers.length}',
  //                     style: textTheme.bodySmall?.copyWith(
  //                       fontWeight: FontWeight.w700,
  //                     ),
  //                   ),
  //                 ),
  //                 if (_c.loopEnabled.value && _c.loopCount.value > 0) ...[
  //                   const SizedBox(width: 8),
  //                   Container(
  //                     padding: const EdgeInsets.symmetric(
  //                       horizontal: 10,
  //                       vertical: 5,
  //                     ),
  //                     decoration: BoxDecoration(
  //                       color: colorScheme.primary.withValues(alpha: 0.15),
  //                       borderRadius: BorderRadius.circular(
  //                         AppTheme.pillRadius,
  //                       ),
  //                     ),
  //                     child: Text(
  //                       'Loop ${_c.loopCount.value + 1}',
  //                       style: textTheme.bodySmall?.copyWith(
  //                         color: colorScheme.primary,
  //                         fontWeight: FontWeight.w700,
  //                       ),
  //                     ),
  //                   ),
  //                 ],
  //               ],
  //             ],
  //           ),
  //         ),
  //
  //         const SizedBox(height: 12),
  //         Text(
  //           _c.isPreparing.value ? 'GET READY!' : currentTimer.name,
  //           style: textTheme.headlineMedium?.copyWith(
  //             fontWeight: FontWeight.w800,
  //             letterSpacing: -0.6,
  //           ),
  //           textAlign: TextAlign.center,
  //         ),
  //         if (!_c.isPreparing.value &&
  //             currentTimer.description != null &&
  //             currentTimer.description!.isNotEmpty) ...[
  //           const SizedBox(height: 4),
  //           Text(
  //             currentTimer.description!,
  //             style: textTheme.bodyMedium,
  //             textAlign: TextAlign.center,
  //           ),
  //         ],
  //
  //         // Centered Glowing Timer Ring (Apple Fitness Ring)
  //         Expanded(
  //           child: Center(
  //             child: GlowingTimerRing(
  //               progress: progress,
  //               color: phaseColor,
  //               backgroundColor: colorScheme.onSurface.withValues(alpha: 0.08),
  //               size: 280,
  //               strokeWidth: 20,
  //               child: Column(
  //                 mainAxisSize: MainAxisSize.min,
  //                 children: [
  //                   Text(
  //                     TimeFormat.clock(remainingSeconds),
  //                     style: TextStyle(
  //                       fontSize: 60,
  //                       fontWeight: FontWeight.w900,
  //                       color: colorScheme.onSurface,
  //                       letterSpacing: -1,
  //                       fontFeatures: const [FontFeature.tabularFigures()],
  //                     ),
  //                   ),
  //                   Text(
  //                     _c.isRunning.value
  //                         ? (_c.isPreparing.value
  //                             ? 'starting soon'
  //                             : 'remaining')
  //                         : 'paused',
  //                     style: textTheme.titleSmall?.copyWith(
  //                       color: colorScheme.onSurfaceVariant,
  //                       fontWeight: FontWeight.w500,
  //                     ),
  //                   ),
  //                 ],
  //               ),
  //             ),
  //           ),
  //         ),
  //
  //         Padding(
  //           padding: const EdgeInsets.symmetric(horizontal: 16.0),
  //           child: Wrap(
  //             alignment: WrapAlignment.center,
  //             spacing: 10,
  //             runSpacing: 8,
  //             children: [
  //               OutlinedButton.icon(
  //                 onPressed: () {
  //                   HapticFeedback.selectionClick();
  //                   _c.addSeconds(-15);
  //                 },
  //                 icon: const Icon(CupertinoIcons.minus, size: 13),
  //                 label: const Text('-15s'),
  //                 style: OutlinedButton.styleFrom(
  //                   visualDensity: VisualDensity.compact,
  //                   padding: const EdgeInsets.symmetric(
  //                     horizontal: 12,
  //                     vertical: 8,
  //                   ),
  //                   shape: RoundedRectangleBorder(
  //                     borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //                   ),
  //                 ),
  //               ),
  //               OutlinedButton.icon(
  //                 onPressed: () {
  //                   HapticFeedback.selectionClick();
  //                   _c.addSeconds(15);
  //                 },
  //                 icon: const Icon(CupertinoIcons.plus, size: 13),
  //                 label: const Text('+15s'),
  //                 style: OutlinedButton.styleFrom(
  //                   visualDensity: VisualDensity.compact,
  //                   padding: const EdgeInsets.symmetric(
  //                     horizontal: 12,
  //                     vertical: 8,
  //                   ),
  //                   shape: RoundedRectangleBorder(
  //                     borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //                   ),
  //                 ),
  //               ),
  //               OutlinedButton.icon(
  //                 key: const Key('activity-add-1m'),
  //                 onPressed: () {
  //                   HapticFeedback.selectionClick();
  //                   _c.addSeconds(60);
  //                 },
  //                 icon: const Icon(CupertinoIcons.plus, size: 13),
  //                 label: const Text('+1m'),
  //                 style: OutlinedButton.styleFrom(
  //                   visualDensity: VisualDensity.compact,
  //                   padding: const EdgeInsets.symmetric(
  //                     horizontal: 12,
  //                     vertical: 8,
  //                   ),
  //                   shape: RoundedRectangleBorder(
  //                     borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //                   ),
  //                 ),
  //               ),
  //               OutlinedButton.icon(
  //                 key: const Key('activity-add-5m'),
  //                 onPressed: () {
  //                   HapticFeedback.selectionClick();
  //                   _c.addSeconds(300);
  //                 },
  //                 icon: const Icon(CupertinoIcons.plus, size: 13),
  //                 label: const Text('+5m'),
  //                 style: OutlinedButton.styleFrom(
  //                   visualDensity: VisualDensity.compact,
  //                   padding: const EdgeInsets.symmetric(
  //                     horizontal: 12,
  //                     vertical: 8,
  //                   ),
  //                   shape: RoundedRectangleBorder(
  //                     borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //                   ),
  //                 ),
  //               ),
  //             ],
  //           ),
  //         ),
  //         const SizedBox(height: 12),
  //
  //         // Next Timer Preview
  //         _buildNextTimerPreview(colorScheme, textTheme),
  //         const SizedBox(height: 18),
  //
  //         // Bottom Control Row
  //         Padding(
  //           padding: const EdgeInsets.only(bottom: 24.0, left: 24, right: 24),
  //           child: Row(
  //             mainAxisAlignment: MainAxisAlignment.center,
  //             children: [
  //               IconButton(
  //                 icon: const Icon(Icons.skip_previous),
  //                 onPressed: () {
  //                   unawaited(HapticFeedback.selectionClick());
  //                   _c.goToPrevious();
  //                 },
  //                 iconSize: 28,
  //                 color: colorScheme.onSurfaceVariant,
  //                 style: IconButton.styleFrom(
  //                   backgroundColor: colorScheme.surface,
  //                   padding: const EdgeInsets.all(14),
  //                 ),
  //               ),
  //               const SizedBox(width: 24),
  //               FloatingActionButton.large(
  //                 heroTag: 'timer_screen_play_pause',
  //                 onPressed: () {
  //                   unawaited(HapticFeedback.mediumImpact());
  //                   _c.isRunning.value ? _c.pause() : _c.start();
  //                 },
  //                 backgroundColor: phaseColor,
  //                 foregroundColor: Colors.white,
  //                 elevation: 6,
  //                 shape: const CircleBorder(),
  //                 child: Icon(
  //                   _c.isRunning.value ? Icons.pause : Icons.play_arrow,
  //                   size: 36,
  //                 ),
  //               ),
  //               const SizedBox(width: 24),
  //               IconButton(
  //                 icon: const Icon(Icons.skip_next),
  //                 onPressed: () {
  //                   unawaited(HapticFeedback.selectionClick());
  //                   _c.skipToNext();
  //                 },
  //                 iconSize: 28,
  //                 color: colorScheme.onSurfaceVariant,
  //                 style: IconButton.styleFrom(
  //                   backgroundColor: colorScheme.surface,
  //                   padding: const EdgeInsets.all(14),
  //                 ),
  //               ),
  //             ],
  //           ),
  //         ),
  //       ],
  //     ),
  //   );
  // }
  // Gene - Nov, 16, 2026: Accept optional minuteSweepProgress for 60s inner pace ring.
  // Widget _buildPortraitLayout(
  //   double progress,
  //   int remainingSeconds,
  //   TextTheme textTheme,
  //   ColorScheme colorScheme,
  // ) {
  // Gene - Dec, 26, 2026: read remainingMs only inside tight inner SignalBuilders for the top bar and ring
  Widget _buildPortraitLayout(TextTheme textTheme, ColorScheme colorScheme) {
    final currentIndex = _c.currentIndex.value;
    final currentTimer = _c.timers[currentIndex];
    final isPreparing = _c.isPreparing.value;
    final isRunning = _c.isRunning.value;
    final loopEnabled = _c.loopEnabled.value;
    final loopCount = _c.loopCount.value;
    final activePhase =
        isPreparing ? IntervalPhase.prepare : currentTimer.phase;
    final phaseColor = _getPhaseColor(activePhase, 0.0, colorScheme.primary);
    final activeIcon =
        isPreparing ? IntervalPhase.prepare.icon : currentTimer.resolvedIcon;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final readablePrimary = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );
    final nextTimerPreview = _buildNextTimerPreview(colorScheme, textTheme);

    final adjustStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(64, 44),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
      ),
    );

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ringSize = (constraints.maxHeight * 0.35).clamp(140.0, 280.0);
          final strokeWidth = (ringSize * 0.072).clamp(12.0, 20.0);

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    children: [
                      // Sequence Progress Bar (iOS Thin Bar)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SignalBuilder(
                          builder: (_) {
                            final live = _computeLiveClockMetrics();
                            return LinearProgressIndicator(
                              value:
                                  isPreparing
                                      ? 0.0
                                      : ((currentIndex + live.progress) /
                                              _c.timers.length)
                                          .clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: colorScheme.onSurface.withValues(
                                alpha: 0.06,
                              ),
                              color: _getPhaseColor(
                                activePhase,
                                live.progress,
                                colorScheme.primary,
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Phase & Step Pills + LiveRegion status announcement
                      Semantics(
                        liveRegion: true,
                        container: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20.0),
                          child: Column(
                            children: [
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  // Gene - Dec, 6, 2026: skip phase pill when step has no phase and no custom icon
                                  // _buildPhasePill(activePhase, phaseColor),
                                  if (!activePhase.isNone || activeIcon != null)
                                    _buildPhasePill(
                                      activePhase,
                                      phaseColor,
                                      icon: activeIcon,
                                    ),
                                  // if (!_c.isPreparing.value) ...[
                                  if (!isPreparing) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            colorScheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(
                                          AppTheme.pillRadius,
                                        ),
                                      ),
                                      child: Text(
                                        // '${_c.currentIndex.value + 1} of ${_c.timers.length}',
                                        '${currentIndex + 1} of ${_c.timers.length}',
                                        style: textTheme.bodySmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    // Gene - Dec, 26, 2026: show Round X of Y pill for finite multi-round routines alongside infinite Loop pill
                                    if (_c.isFiniteRounds)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colorScheme.primary.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.pillRadius,
                                          ),
                                        ),
                                        child: Text(
                                          'Round ${loopCount + 1} of ${_c.targetRounds.value}',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: readablePrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      )
                                    else if (loopEnabled && loopCount > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colorScheme.primary.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.pillRadius,
                                          ),
                                        ),
                                        child: Text(
                                          // 'Loop ${_c.loopCount.value + 1}',
                                          'Loop ${loopCount + 1}',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: readablePrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                // _c.isPreparing.value
                                //     ? 'GET READY!'
                                //     : currentTimer.name,
                                isPreparing ? 'GET READY!' : currentTimer.name,
                                style: textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.6,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              // if (!_c.isPreparing.value &&
                              //     currentTimer.description != null &&
                              //     currentTimer.description!.isNotEmpty) ...[
                              if (!isPreparing &&
                                  currentTimer.description != null &&
                                  currentTimer.description!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  currentTimer.description!,
                                  style: textTheme.bodyMedium,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Centered Glowing Timer Ring (Apple Fitness Ring)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: SignalBuilder(
                        builder: (_) {
                          final live = _computeLiveClockMetrics();
                          final livePhaseColor = _getPhaseColor(
                            activePhase,
                            live.progress,
                            colorScheme.primary,
                          );
                          return GlowingTimerRing(
                            progress: live.progress,
                            secondaryProgress: live.minuteSweepProgress,
                            color: livePhaseColor,
                            backgroundColor: colorScheme.onSurface.withValues(
                              alpha: 0.08,
                            ),
                            size: ringSize,
                            strokeWidth: strokeWidth,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal:
                                    strokeWidth +
                                    (live.minuteSweepProgress != null
                                        ? 20
                                        : 12),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      TimeFormat.clock(live.remainingSeconds),
                                      style: TextStyle(
                                        fontSize: 60,
                                        fontWeight: FontWeight.w900,
                                        color: colorScheme.onSurface,
                                        letterSpacing: -1,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      isRunning
                                          ? (isPreparing
                                              ? 'starting soon'
                                              : 'remaining')
                                          : 'paused',
                                      style: textTheme.titleSmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  Column(
                    children: [
                      // Live In-Session Adjustment Buttons (-15s / +15s / +1m / +5m)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                _c.addSeconds(-15);
                              },
                              icon: const Icon(CupertinoIcons.minus, size: 13),
                              label: const Text('-15s'),
                              style: adjustStyle,
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                _c.addSeconds(15);
                              },
                              icon: const Icon(CupertinoIcons.plus, size: 13),
                              label: const Text('+15s'),
                              style: adjustStyle,
                            ),
                            OutlinedButton.icon(
                              key: const Key('activity-add-1m'),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                _c.addSeconds(60);
                              },
                              icon: const Icon(CupertinoIcons.plus, size: 13),
                              label: const Text('+1m'),
                              style: adjustStyle,
                            ),
                            OutlinedButton.icon(
                              key: const Key('activity-add-5m'),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                _c.addSeconds(300);
                              },
                              icon: const Icon(CupertinoIcons.plus, size: 13),
                              label: const Text('+5m'),
                              style: adjustStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Next Timer Preview
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        // child: _buildNextTimerPreview(colorScheme, textTheme),
                        child: nextTimerPreview,
                      ),
                      const SizedBox(height: 14),

                      // Bottom Control Row
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: 20.0,
                          left: 24,
                          right: 24,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Previous step',
                              icon: const Icon(Icons.skip_previous),
                              onPressed:
                                  (_c.isPreparing.value ||
                                          _c.currentIndex.value == 0)
                                      ? null
                                      : () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        _c.goToPrevious();
                                      },
                              iconSize: 28,
                              color: colorScheme.onSurfaceVariant,
                              style: IconButton.styleFrom(
                                backgroundColor: colorScheme.surface,
                                padding: const EdgeInsets.all(14),
                              ),
                            ),
                            const SizedBox(width: 24),
                            FloatingActionButton.large(
                              heroTag: 'timer_screen_play_pause',
                              // tooltip:
                              //     _c.isRunning.value
                              //         ? 'Pause timer'
                              //         : 'Start timer',
                              tooltip:
                                  isRunning ? 'Pause timer' : 'Start timer',
                              onPressed: () {
                                unawaited(HapticFeedback.mediumImpact());
                                _c.isRunning.value ? _c.pause() : _c.start();
                              },
                              backgroundColor: phaseColor,
                              foregroundColor: AppTheme.onColor(phaseColor),
                              elevation: 6,
                              shape: const CircleBorder(),
                              child: Icon(
                                // _c.isRunning.value
                                //     ? Icons.pause
                                //     : Icons.play_arrow,
                                isRunning ? Icons.pause : Icons.play_arrow,
                                size: 36,
                              ),
                            ),
                            const SizedBox(width: 24),
                            IconButton(
                              tooltip: 'Next step',
                              icon: const Icon(Icons.skip_next),
                              onPressed: () {
                                unawaited(HapticFeedback.selectionClick());
                                _c.skipToNext();
                              },
                              iconSize: 28,
                              color: colorScheme.onSurfaceVariant,
                              style: IconButton.styleFrom(
                                backgroundColor: colorScheme.surface,
                                padding: const EdgeInsets.all(14),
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
          );
        },
      ),
    );
  }

  // FULLSCREEN LANDSCAPE HUD (Split Layout for Gym Equipment & Desks)
  // Gene - Nov, 14, 2026: Make TimerScreen landscape layout scrollable with FittedBox clock, Semantics(liveRegion: true), tooltips, and contrast-safe FAB ink.
  // Widget _buildLandscapeLayout(
  //   double progress,
  //   int remainingSeconds,
  //   TextTheme textTheme,
  //   ColorScheme colorScheme,
  // ) {
  //   final currentTimer = _c.timers[_c.currentIndex.value];
  //   final activePhase =
  //       _c.isPreparing.value ? IntervalPhase.prepare : currentTimer.phase;
  //   final phaseColor = _getPhaseColor(activePhase, progress);
  //
  //   return SafeArea(
  //     child: Padding(
  //       padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
  //       child: Row(
  //         children: [
  //           Expanded(
  //             flex: 6,
  //             child: Column(
  //               mainAxisAlignment: MainAxisAlignment.center,
  //               crossAxisAlignment: CrossAxisAlignment.center,
  //               children: [
  //                 Row(
  //                   mainAxisAlignment: MainAxisAlignment.center,
  //                   children: [
  //                     _buildPhasePill(activePhase, phaseColor),
  //                     const SizedBox(width: 12),
  //                     Flexible(
  //                       child: Text(
  //                         _c.isPreparing.value
  //                             ? 'GET READY!'
  //                             : currentTimer.name,
  //                         style: textTheme.titleLarge?.copyWith(
  //                           fontWeight: FontWeight.w700,
  //                         ),
  //                         overflow: TextOverflow.ellipsis,
  //                       ),
  //                     ),
  //                   ],
  //                 ),
  //                 const SizedBox(height: 8),
  //                 Text(
  //                   TimeFormat.clock(remainingSeconds),
  //                   style: TextStyle(
  //                     fontSize: 88,
  //                     fontWeight: FontWeight.w900,
  //                     color: colorScheme.onSurface,
  //                     letterSpacing: -2,
  //                     fontFeatures: const [FontFeature.tabularFigures()],
  //                   ),
  //                 ),
  //                 const SizedBox(height: 8),
  //                 ClipRRect(
  //                   borderRadius: BorderRadius.circular(6),
  //                   child: LinearProgressIndicator(
  //                     value: progress,
  //                     minHeight: 10,
  //                     backgroundColor: colorScheme.onSurface.withValues(
  //                       alpha: 0.1,
  //                     ),
  //                     color: phaseColor,
  //                   ),
  //                 ),
  //               ],
  //             ),
  //           ),
  //           const SizedBox(width: 24),
  //           Container(width: 0.8, color: colorScheme.outlineVariant),
  //           const SizedBox(width: 24),
  //           Expanded(
  //             flex: 4,
  //             child: Column(
  //               mainAxisAlignment: MainAxisAlignment.center,
  //               children: [
  //                 _buildNextTimerPreview(colorScheme, textTheme),
  //                 const SizedBox(height: 16),
  //                 Row(
  //                   mainAxisAlignment: MainAxisAlignment.center,
  //                   children: [
  //                     OutlinedButton(
  //                       onPressed: () {
  //                         unawaited(HapticFeedback.selectionClick());
  //                         _c.addSeconds(-15);
  //                       },
  //                       child: const Text('-15s'),
  //                     ),
  //                     const SizedBox(width: 12),
  //                     OutlinedButton(
  //                       onPressed: () {
  //                         unawaited(HapticFeedback.selectionClick());
  //                         _c.addSeconds(15);
  //                       },
  //                       child: const Text('+15s'),
  //                     ),
  //                   ],
  //                 ),
  //                 const SizedBox(height: 16),
  //                 Row(
  //                   mainAxisAlignment: MainAxisAlignment.center,
  //                   children: [
  //                     IconButton(
  //                       icon: const Icon(Icons.skip_previous),
  //                       onPressed: () {
  //                         unawaited(HapticFeedback.selectionClick());
  //                         _c.goToPrevious();
  //                       },
  //                       iconSize: 26,
  //                     ),
  //                     const SizedBox(width: 14),
  //                     FloatingActionButton(
  //                       heroTag: 'landscape_play_pause',
  //                       onPressed: () {
  //                         unawaited(HapticFeedback.mediumImpact());
  //                         _c.isRunning.value ? _c.pause() : _c.start();
  //                       },
  //                       backgroundColor: phaseColor,
  //                       foregroundColor: Colors.white,
  //                       child: Icon(
  //                         _c.isRunning.value ? Icons.pause : Icons.play_arrow,
  //                         size: 28,
  //                       ),
  //                     ),
  //                     const SizedBox(width: 14),
  //                     IconButton(
  //                       icon: const Icon(Icons.skip_next),
  //                       onPressed: () {
  //                         unawaited(HapticFeedback.selectionClick());
  //                         _c.skipToNext();
  //                       },
  //                       iconSize: 26,
  //                     ),
  //                   ],
  //                 ),
  //               ],
  //             ),
  //           ),
  //         ],
  //       ),
  //     ),
  //   );
  // }
  // Gene - Dec, 26, 2026: read remainingMs only inside tight inner SignalBuilder for landscape clock and bar
  Widget _buildLandscapeLayout(TextTheme textTheme, ColorScheme colorScheme) {
    final currentTimer = _c.timers[_c.currentIndex.value];
    final activePhase =
        _c.isPreparing.value ? IntervalPhase.prepare : currentTimer.phase;
    final phaseColor = _getPhaseColor(activePhase, 0.0, colorScheme.primary);
    final activeIcon =
        _c.isPreparing.value
            ? IntervalPhase.prepare.icon
            : currentTimer.resolvedIcon;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 8.0),
        child: Row(
          children: [
            // Left Half: Massive Clock & Phase Badge (60% width)
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Semantics(
                      liveRegion: true,
                      container: true,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          // Gene - Dec, 6, 2026: skip phase pill when step has no phase and no custom icon
                          // _buildPhasePill(activePhase, phaseColor),
                          if (!activePhase.isNone || activeIcon != null)
                            _buildPhasePill(
                              activePhase,
                              phaseColor,
                              icon: activeIcon,
                            ),
                          // Gene - Dec, 26, 2026: show Round X of Y badge in landscape mode too
                          if (!_c.isPreparing.value && _c.isFiniteRounds)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primary.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppTheme.pillRadius,
                                ),
                              ),
                              child: Text(
                                'Round ${_c.loopCount.value + 1} of ${_c.targetRounds.value}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppTheme.readableAccent(
                                    colorScheme.primary,
                                    isDark:
                                        Theme.of(context).brightness ==
                                        Brightness.dark,
                                  ),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          Text(
                            _c.isPreparing.value
                                ? 'GET READY!'
                                : currentTimer.name,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SignalBuilder(
                      builder: (_) {
                        final live = _computeLiveClockMetrics();
                        final livePhaseColor = _getPhaseColor(
                          activePhase,
                          live.progress,
                          colorScheme.primary,
                        );
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                TimeFormat.clock(live.remainingSeconds),
                                style: TextStyle(
                                  fontSize: 88,
                                  fontWeight: FontWeight.w900,
                                  color: colorScheme.onSurface,
                                  letterSpacing: -2,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: live.progress,
                                minHeight: 10,
                                backgroundColor: colorScheme.onSurface
                                    .withValues(alpha: 0.1),
                                color: livePhaseColor,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(width: 24),
            Container(width: 0.8, color: colorScheme.outlineVariant),
            const SizedBox(width: 24),

            // Right Half: Controls & Next Up (40% width)
            Expanded(
              flex: 4,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Next preview
                    _buildNextTimerPreview(colorScheme, textTheme),
                    const SizedBox(height: 12),

                    // Quick adjustments (+/- 15s)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          onPressed: () {
                            unawaited(HapticFeedback.selectionClick());
                            _c.addSeconds(-15);
                          },
                          child: const Text('-15s'),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          onPressed: () {
                            unawaited(HapticFeedback.selectionClick());
                            _c.addSeconds(15);
                          },
                          child: const Text('+15s'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Action Buttons
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        IconButton(
                          tooltip: 'Previous step',
                          icon: const Icon(Icons.skip_previous),
                          onPressed:
                              (_c.isPreparing.value ||
                                      _c.currentIndex.value == 0)
                                  ? null
                                  : () {
                                    unawaited(HapticFeedback.selectionClick());
                                    _c.goToPrevious();
                                  },
                          iconSize: 26,
                        ),
                        FloatingActionButton(
                          heroTag: 'landscape_play_pause',
                          tooltip:
                              _c.isRunning.value
                                  ? 'Pause timer'
                                  : 'Start timer',
                          onPressed: () {
                            unawaited(HapticFeedback.mediumImpact());
                            _c.isRunning.value ? _c.pause() : _c.start();
                          },
                          backgroundColor: phaseColor,
                          foregroundColor: AppTheme.onColor(phaseColor),
                          child: Icon(
                            _c.isRunning.value ? Icons.pause : Icons.play_arrow,
                            size: 28,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next step',
                          icon: const Icon(Icons.skip_next),
                          onPressed: () {
                            unawaited(HapticFeedback.selectionClick());
                            _c.skipToNext();
                          },
                          iconSize: 26,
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
    );
  }

  // Gene - Nov, 14, 2026: Darken light-surface phase pill label & icon (e.g. Yellow Prepare) via AppTheme.readableAccent for WCAG 1.4.3 contrast.
  // Widget _buildPhasePill(IntervalPhase phase, Color color) {
  //   return Container(
  //     padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
  //     decoration: BoxDecoration(
  //       color: color.withValues(alpha: 0.15),
  //       borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //       border: Border.all(color: color.withValues(alpha: 0.4), width: 1.2),
  //     ),
  //     child: Row(
  //       mainAxisSize: MainAxisSize.min,
  //       children: [
  //         Icon(phase.icon, size: 14, color: color),
  //         const SizedBox(width: 6),
  //         Text(
  //           phase.displayName.toUpperCase(),
  //           style: TextStyle(
  //             color: color,
  //             fontWeight: FontWeight.w800,
  //             letterSpacing: 0.8,
  //             fontSize: 11,
  //           ),
  //         ),
  //       ],
  //     ),
  //   );
  // }
  // Gene - Dec, 6, 2026: support optional custom icon and hide phase label for empty none phase
  // Widget _buildPhasePill(IntervalPhase phase, Color color) {
  //   final isDark = Theme.of(context).brightness == Brightness.dark;
  //   final foregroundColor = AppTheme.readableAccent(color, isDark: isDark);
  //
  //   return Container(
  //     padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
  //     decoration: BoxDecoration(
  //       color: color.withValues(alpha: 0.15),
  //       borderRadius: BorderRadius.circular(AppTheme.pillRadius),
  //       border: Border.all(color: color.withValues(alpha: 0.4), width: 1.2),
  //     ),
  //     child: Row(
  //       mainAxisSize: MainAxisSize.min,
  //       children: [
  //         Icon(phase.icon, size: 14, color: foregroundColor),
  //         const SizedBox(width: 6),
  //         Text(
  //           phase.displayName.toUpperCase(),
  //           style: TextStyle(
  //             color: foregroundColor,
  //             fontWeight: FontWeight.w800,
  //             letterSpacing: 0.8,
  //             fontSize: 11,
  //           ),
  //         ),
  //       ],
  //     ),
  //   );
  // }
  Widget _buildPhasePill(IntervalPhase phase, Color color, {IconData? icon}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foregroundColor = AppTheme.readableAccent(color, isDark: isDark);
    final resolvedIcon = icon;

    if (phase.isNone && resolvedIcon == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: phase.isNone ? 10 : 14,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (resolvedIcon != null) ...[
            Icon(resolvedIcon, size: 14, color: foregroundColor),
            if (!phase.isNone) const SizedBox(width: 6),
          ],
          if (!phase.isNone)
            Text(
              phase.displayName.toUpperCase(),
              style: TextStyle(
                color: foregroundColor,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                fontSize: 11,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNextTimerPreview(ColorScheme colorScheme, TextTheme textTheme) {
    final isDark = colorScheme.brightness == Brightness.dark;
    if (_c.isPreparing.value) {
      final firstTimer = _c.timers.isNotEmpty ? _c.timers[0] : null;
      if (firstTimer == null) return const SizedBox.shrink();

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: colorScheme.outlineVariant, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gene - Dec, 25, 2026: keep next-step preview icons contrast-safe on surface pills
            Icon(
              CupertinoIcons.play_circle,
              size: 15,
              // color: colorScheme.primary,
              color: AppTheme.readableAccent(
                colorScheme.primary,
                isDark: isDark,
                background: colorScheme.surface,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Starts with: ${firstTimer.name} (${TimeFormat.clock(firstTimer.durationInSeconds)})',
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    if (_c.currentIndex.value < _c.timers.length - 1) {
      final nextTimer = _c.timers[_c.currentIndex.value + 1];
      final nextIcon = nextTimer.resolvedIcon;
      final nextAccent =
          nextTimer.phase.isNone
              ? colorScheme.primary
              : nextTimer.phase.defaultColor;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: colorScheme.outlineVariant, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gene - Dec, 6, 2026: only draw next-step icon when the step has one
            // Icon(
            //   nextTimer.phase.icon,
            //   size: 15,
            //   color: nextTimer.phase.defaultColor,
            // ),
            // const SizedBox(width: 6),
            if (nextIcon != null) ...[
              // Gene - Dec, 25, 2026: adjust phase icon color for >=4.5:1 contrast on surface pill
              Icon(
                nextIcon,
                size: 15,
                // color: nextAccent,
                color: AppTheme.readableAccent(
                  nextAccent,
                  isDark: isDark,
                  background: colorScheme.surface,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                'Next: ${nextTimer.name} (${TimeFormat.clock(nextTimer.durationInSeconds)})',
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    // Gene - Dec, 26, 2026: show next finite round preview on the final step of a non-final round
    if (_c.isFiniteRounds && _c.loopCount.value + 1 < _c.targetRounds.value) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: colorScheme.outlineVariant, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.repeat,
              size: 15,
              color: AppTheme.readableAccent(
                colorScheme.primary,
                isDark: isDark,
                background: colorScheme.surface,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Next: Round ${_c.loopCount.value + 2} · ${_c.timers[0].name}',
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    if (_c.loopEnabled.value) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: colorScheme.outlineVariant, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gene - Dec, 25, 2026: keep loop icon contrast-safe on surface pill
            Icon(
              CupertinoIcons.repeat,
              size: 15,
              // color: colorScheme.primary,
              color: AppTheme.readableAccent(
                colorScheme.primary,
                isDark: isDark,
                background: colorScheme.surface,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Next Loop: ${_c.timers[0].name}',
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildCompletedView(TextTheme textTheme, ColorScheme colorScheme) {
    return Center(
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
              // Gene - Nov, 14, 2026: Derive contrast-safe check-mark icon ink on completed view.
              // child: const Icon(
              //   CupertinoIcons.check_mark,
              //   size: 48,
              //   color: Colors.white,
              // ),
              child: Icon(
                CupertinoIcons.check_mark,
                size: 48,
                color: AppTheme.onColor(colorScheme.primary),
              ),
            ),
            const SizedBox(height: 24),
            // Gene - Dec, 25, 2026: announce routine completion to screen readers
            // Text(
            //   'Activity Complete!',
            //   style: textTheme.headlineLarge?.copyWith(
            //     fontWeight: FontWeight.w800,
            //     letterSpacing: -0.8,
            //   ),
            // ),
            // const SizedBox(height: 8),
            // Text(
            //   'Great job! Completed ${_c.timers.length} intervals.',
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
                    'Activity Complete!',
                    style: textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Great job! Completed ${_c.timers.length} intervals.',
                    style: textTheme.titleMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (_c.isFiniteRounds || _c.loopCount.value > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                ),
                // Gene - Dec, 26, 2026: show Rounds completed for finite multi-round routines
                child: Text(
                  _c.isFiniteRounds
                      ? 'Rounds completed: ${_c.targetRounds.value}'
                      : 'Loops completed: ${_c.loopCount.value}',
                  style: textTheme.titleSmall?.copyWith(
                    color: AppTheme.readableAccent(
                      colorScheme.primary,
                      isDark: colorScheme.brightness == Brightness.dark,
                    ),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            // Gene - Nov, 8, 2026: Added +1m and +5m Snooze controls on the completion screen so finished timers can be snoozed in one tap.
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('activity-snooze-1m'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _c.snooze(const Duration(minutes: 1));
                  },
                  icon: const Icon(CupertinoIcons.zzz, size: 16),
                  label: const Text('Snooze +1m'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('activity-snooze-5m'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _c.snooze(const Duration(minutes: 5));
                  },
                  icon: const Icon(CupertinoIcons.zzz, size: 16),
                  label: const Text('Snooze +5m'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Gene - Dec, 25, 2026: start the routine right away on Restart and let button expand for large text
            // SizedBox(
            //   width: 260,
            //   height: 50,
            //   child: ElevatedButton.icon(
            //     onPressed: () {
            //       HapticFeedback.selectionClick();
            //       _c.reset();
            //     },
            //     icon: const Icon(CupertinoIcons.restart, size: 18),
            //     label: const Text('Restart Activity'),
            //     style: ElevatedButton.styleFrom(
            //       shape: RoundedRectangleBorder(
            //         borderRadius: BorderRadius.circular(14),
            //       ),
            //     ),
            //   ),
            // ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 260, minHeight: 50),
              child: ElevatedButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _c.reset();
                  _c.start();
                },
                icon: const Icon(CupertinoIcons.restart, size: 18),
                label: const Text('Restart Activity'),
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
                'Back to Activities',
                style: textTheme.titleSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Gene - Dec, 6, 2026: use theme fallback color when phase is none
  // /// Phase accent, brightened at the start of a step and dimmed as it runs out.
  // Color _getPhaseColor(IntervalPhase phase, double progress) {
  //   final baseColor = switch (phase) {
  //     IntervalPhase.work => AppTheme.iosOrange, // High-energy Apple Orange
  //     IntervalPhase.rest => AppTheme.iosBlue, // Apple Blue
  //     IntervalPhase.prepare => AppTheme.iosYellow, // Apple Yellow Prep
  //     IntervalPhase.cooldown => AppTheme.iosGreen, // Apple Mint/Green
  //   };
  /// Phase accent, brightened at the start of a step and dimmed as it runs out.
  Color _getPhaseColor(
    IntervalPhase phase,
    double progress,
    Color fallbackColor,
  ) {
    final baseColor = switch (phase) {
      IntervalPhase.work => AppTheme.iosOrange, // High-energy Apple Orange
      IntervalPhase.rest => AppTheme.iosBlue, // Apple Blue
      IntervalPhase.prepare => AppTheme.iosYellow, // Apple Yellow Prep
      IntervalPhase.cooldown => AppTheme.iosGreen, // Apple Mint/Green
      IntervalPhase.none => fallbackColor,
    };

    final hsl = HSLColor.fromColor(baseColor);
    final targetLightness = (hsl.lightness + 0.05 - progress * 0.15).clamp(
      0.25,
      0.85,
    );
    return hsl.withLightness(targetLightness).toColor();
  }
}
