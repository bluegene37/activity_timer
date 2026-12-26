import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

// Gene - Dec, 26, 2026: import BrewDialInSheet, BrewPourPacer, VisualPulseOverlay, BrewController, and DatabaseService
import '../components/brew_dial_in_sheet.dart';
import '../components/brew_pour_pacer.dart';
import '../components/visual_pulse_overlay.dart';
import '../controllers/app_controller.dart';
import '../controllers/brew_controller.dart';
import '../controllers/brew_run_controller.dart';
import '../models/brew_log_entry.dart';
import '../models/brew_recipe.dart';
import '../models/settings.dart';
import '../services/brew_session_service.dart';
import '../services/database_service.dart';
import '../services/locator.dart';
import '../services/ui_messenger.dart';
import '../theme/brew_theme.dart';

class BrewRunScreen extends StatefulWidget {
  const BrewRunScreen({required this.recipe, this.controller, super.key});

  final BrewRecipe recipe;

  /// Test seam: production borrows the controller from [BrewSessionService].
  final BrewRunController? controller;

  @override
  State<BrewRunScreen> createState() => _BrewRunScreenState();
}

class _BrewRunScreenState extends State<BrewRunScreen> {
  // The session service owns the production controller, so popping this
  // screen minimizes a running brew instead of killing it.
  // Claiming the session writes to the service's signal, so it happens in
  // initState — a write during build would mark the tree dirty mid-build.
  late final BrewRunController _controller;
  // Gene - Dec, 26, 2026: track whether tasting was already logged for this finished brew
  bool _hasLoggedTasting = false;

  Future<void> _openDialInSheet(int actualSeconds) async {
    BrewLogEntry? previous;
    try {
      previous = await DatabaseService().getLatestBrewLogForRecipe(
        _controller.recipe.id,
      );
    } catch (_) {}
    if (!mounted) {
      return;
    }
    final saved = await showBrewDialInEntrySheet(
      context: context,
      recipe: _controller.effectiveRecipe,
      actualSeconds: actualSeconds,
      previousLog: previous,
    );
    if (saved != null && mounted) {
      setState(() => _hasLoggedTasting = true);
    }
  }

  // Gene - Dec, 21, 2026: attach brew screen so finish sync doesn't drop the live completion view
  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      BrewSessionService().attachScreen();
    }
    _controller =
        widget.controller ?? BrewSessionService().obtain(widget.recipe);
  }

  String _clock(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      BrewSessionService().detachScreen();
      // A running brew survives the pop (the floater offers the way back);
      // an unstarted or finished one has nothing to keep alive.
      BrewSessionService().releaseIfIdle();
    }
    super.dispose();
  }

  void _confirmExit() {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Exit Brew?'),
            content: const Text('Are you sure you want to end this brew?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  BrewSessionService().clear();
                  Navigator.pop(context);
                },
                child: const Text('Exit'),
              ),
            ],
          ),
    );
  }

  // Gene - Oct, 9, 2026: Preserved original build method that hardcoded BrewTheme.themeFor.
  // @override
  // Widget build(BuildContext context) {
  //   final theme = BrewTheme.themeFor(Theme.of(context).brightness);
  //   final palette = BrewTheme.paletteFor(Theme.of(context).brightness);
  //
  //   return Theme(
  //     data: theme,
  //     child: Scaffold(
  //       backgroundColor: palette.paper,

  // Gene - Oct, 9, 2026: Removed hardcoded BrewTheme wrapper so BrewRunScreen dynamically
  // adopts the Modern theme (AppTheme) as well as the Coffee theme (BrewTheme).
  @override
  Widget build(BuildContext context) {
    final palette = BrewTheme.of(context);

    return Scaffold(
      backgroundColor: palette.paper,
      appBar: AppBar(
        backgroundColor: palette.paper,
        foregroundColor: palette.ink,
        elevation: 0,
        // Popping minimizes: a running brew keeps ticking in the session
        // service and the floating chip brings it back.
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          tooltip: 'Minimize',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(widget.recipe.name),
        // Gene - Dec, 21, 2026: add per-session mute and exit controls matching Activity and Interval screens
        actions: [
          // Gene - Dec, 26, 2026: per-session voice coaching toggle beside mute
          SignalBuilder(
            builder:
                (_) => IconButton(
                  icon: Icon(
                    _controller.isVoiceEnabled.value
                        ? Icons.record_voice_over
                        : Icons.voice_over_off,
                    color:
                        _controller.isVoiceEnabled.value
                            ? palette.lead
                            : palette.inkSoft,
                    size: 20,
                  ),
                  tooltip:
                      _controller.isVoiceEnabled.value
                          ? 'Disable voice coaching'
                          : 'Enable voice coaching',
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    _controller.toggleVoice();
                  },
                ),
          ),
          SignalBuilder(
            builder:
                (_) => IconButton(
                  icon: Icon(
                    _controller.isMuted.value
                        ? CupertinoIcons.speaker_slash_fill
                        : CupertinoIcons.speaker_2_fill,
                    color:
                        _controller.isMuted.value
                            ? palette.inkSoft
                            : palette.lead,
                    size: 20,
                  ),
                  tooltip:
                      _controller.isMuted.value ? 'Enable sound' : 'Mute sound',
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    _controller.toggleMute();
                  },
                ),
          ),
          IconButton(
            icon: Icon(CupertinoIcons.xmark, color: palette.ink, size: 20),
            tooltip: 'End brew',
            onPressed: () {
              if (_controller.isFinished.value) {
                Navigator.pop(context);
              } else {
                _confirmExit();
              }
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      // Gene - Nov, 14, 2026: Wrap SignalBuilder inside LayoutBuilder so all controller signals are read synchronously inside SignalBuilder's tracking scope (original body preserved commented below).
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 540;
            final verticalPad = compact ? 12.0 : 16.0;
            final minBodyHeight = (constraints.maxHeight - (verticalPad * 2))
                .clamp(0.0, double.infinity);

            return SignalBuilder(
              builder: (_) {
                final pulseEnabled =
                    locator.isRegistered<AppController>()
                        ? locator<AppController>().visualPulseEnabled.value
                        : AppSettings().visualPulseEnabled;
                return VisualPulseOverlay(
                  pulseCue: _controller.pulseCue.value,
                  color: palette.lead,
                  enabled: pulseEnabled,
                  child: _buildBrewBody(
                    palette: palette,
                    compact: compact,
                    verticalPad: verticalPad,
                    minBodyHeight: minBodyHeight,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  // Gene - Dec, 26, 2026: extract brew body helper so VisualPulseOverlay wraps both running and completed states
  Widget _buildBrewBody({
    required BrewPalette palette,
    required bool compact,
    required double verticalPad,
    required double minBodyHeight,
  }) {
    // Gene - Dec, 21, 2026: show total time and Brew Again / Back to Brews actions
    // if (_controller.isFinished.value) {
    //   return Center(
    //     child: Text(
    //       'Brew complete',
    //       style: TextStyle(fontSize: 28, color: palette.ink),
    //     ),
    //   );
    // }
    if (_controller.isFinished.value) {
      final totalSeconds = _controller.effectiveRecipe.totalSeconds;
      final actualSeconds =
          _controller.actualTotalSeconds.value ?? totalSeconds;
      final summaryDuration =
          actualSeconds != totalSeconds
              ? '${_clock(Duration(seconds: actualSeconds))} actual · ${_clock(Duration(seconds: totalSeconds))} target'
              : '${_clock(Duration(seconds: totalSeconds))} total';
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.coffee, size: 48, color: palette.lead),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                container: true,
                header: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Brew complete',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_controller.recipe.name} · $summaryDuration',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: palette.inkSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // Gene - Dec, 26, 2026: optional quick tasting & dial-in log button on completion
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      _hasLoggedTasting
                          ? null
                          : () => unawaited(_openDialInSheet(actualSeconds)),
                  icon: Icon(
                    _hasLoggedTasting
                        ? CupertinoIcons.check_mark_circled_solid
                        : CupertinoIcons.doc_text,
                    size: 18,
                    color: palette.lead,
                  ),
                  label: Text(
                    _hasLoggedTasting
                        ? 'Tasting Logged'
                        : 'Log Tasting & Dial-In',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    setState(() => _hasLoggedTasting = false);
                    _controller.reset();
                    _controller.start();
                  },
                  child: const Text('Brew Again'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Back to Brews'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Gene - Dec, 26, 2026: keep high-frequency elapsedInStepMs reads out of the outer brew body SignalBuilder
    // final target = _controller.currentTarget;
    // final added = _controller.currentAdded;
    // final rate = _controller.currentRate;
    // final next = _controller.nextStepLabel;
    // final pacedGrams = _controller.pacedTargetGrams;
    // final pourProgress = _controller.pourWindowProgress;
    // final showScaler = _controller.canScale;
    // final showFinishEarly =
    //     _controller.isRunning.value && _controller.isOnFinalStep;
    final target = _controller.currentTarget;
    final added = _controller.currentAdded;
    final rate = _controller.currentRate;
    final next = _controller.nextStepLabel;
    final showScaler = _controller.canScale;
    final showFinishEarly =
        _controller.isRunning.value && _controller.isOnFinalStep;

    // Gene - Nov, 14, 2026: Make BrewRunScreen responsive and scrollable with Semantics(liveRegion: true) on step/phase transitions so compact/landscape viewports never overflow.
    // return Padding(
    //   padding: const EdgeInsets.symmetric(
    //     horizontal: 24,
    //     vertical: 16,
    //   ),
    //   child: Column(
    //     crossAxisAlignment: CrossAxisAlignment.start,
    //     children: [
    //       Text(
    //         _controller.currentStep.name,
    //         style: TextStyle(fontSize: 20, color: palette.inkSoft),
    //       ),
    //       const SizedBox(height: 8),
    //       Text(
    //         target == null
    //             ? _controller.currentStep.kind.displayName
    //             : 'pour to ${target}g',
    //         style: TextStyle(
    //           fontSize: 48,
    //           height: 1.1,
    //           letterSpacing: -1.9,
    //           color: palette.ink,
    //         ),
    //       ),
    //       const SizedBox(height: 8),
    //       if (added != null)
    //         Text(
    //           rate == null
    //               ? '+${added}g'
    //               : '+${added}g · ≈${rate.toStringAsFixed(1)} g/s',
    //           style: TextStyle(fontSize: 16, color: palette.inkSoft),
    //         ),
    //       if (_controller.currentStep.description != null) ...[
    //         const SizedBox(height: 12),
    //         Text(
    //           _controller.currentStep.description!,
    //           style: TextStyle(fontSize: 15, color: palette.inkSoft),
    //         ),
    //       ],
    //       const SizedBox(height: 24),
    //       if (_controller.currentStep.isPour)
    //         Text(
    //           _controller.isPouring ? 'POUR' : 'WAIT',
    //           style: TextStyle(
    //             fontSize: 32,
    //             letterSpacing: 4,
    //             color:
    //                 _controller.isPouring
    //                     ? palette.lead
    //                     : palette.inkSoft,
    //           ),
    //         ),
    //       const Spacer(),
    //       Text(
    //         _clock(_controller.stepRemaining),
    //         style: TextStyle(fontSize: 64, color: palette.ink),
    //       ),
    //       Text(
    //         'total ${_clock(_controller.totalElapsed)}',
    //         style: TextStyle(fontSize: 14, color: palette.inkSoft),
    //       ),
    //       const SizedBox(height: 16),
    //       if (next != null)
    //         Text(
    //           'next: $next',
    //           style: TextStyle(fontSize: 15, color: palette.inkSoft),
    //         ),
    //       const SizedBox(height: 16),
    //       Row(
    //         children: [
    //           Expanded(
    //             child: ElevatedButton(
    //               onPressed:
    //                   _controller.isRunning.value
    //                       ? _controller.pause
    //                       : _controller.start,
    //               child: Text(
    //                 _controller.isRunning.value ? 'Pause' : 'Start',
    //               ),
    //             ),
    //           ),
    //           const SizedBox(width: 12),
    //           OutlinedButton(
    //             onPressed: _controller.reset,
    //             child: const Text('Reset'),
    //           ),
    //         ],
    //       ),
    //     ],
    //   ),
    // );
    // Gene - Nov, 14, 2026: Moved LayoutBuilder outside SignalBuilder above; return SingleChildScrollView directly inside SignalBuilder.
    // return LayoutBuilder(
    //   builder: (context, constraints) {
    //     final compact = constraints.maxHeight < 540;
    //     final verticalPad = compact ? 12.0 : 16.0;
    //     final minBodyHeight =
    //         (constraints.maxHeight - (verticalPad * 2)).clamp(
    //           0.0,
    //           double.infinity,
    //         );
    //
    //     return SingleChildScrollView(
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: verticalPad),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minBodyHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              container: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _controller.currentStep.name,
                    style: TextStyle(
                      fontSize: compact ? 18 : 20,
                      color: palette.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      target == null
                          ? _controller.currentStep.kind.displayName
                          : 'pour to ${target}g',
                      style: TextStyle(
                        fontSize: compact ? 34 : 48,
                        height: 1.1,
                        letterSpacing: -1.9,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (added != null)
                    Text(
                      rate == null
                          ? '+${added}g'
                          : '+${added}g · ≈${rate.toStringAsFixed(1)} g/s',
                      style: TextStyle(fontSize: 16, color: palette.inkSoft),
                    ),
                  if (_controller.currentStep.description != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _controller.currentStep.description!,
                      style: TextStyle(fontSize: 15, color: palette.inkSoft),
                    ),
                  ],
                  SizedBox(height: compact ? 14 : 24),
                  // Gene - Dec, 26, 2026: scope pour state and live pacer bar to their own inner SignalBuilder
                  // if (_controller.currentStep.isPour)
                  //   Text(
                  //     _controller.isPouring ? 'POUR' : 'WAIT',
                  //     style: TextStyle(
                  //       fontSize: compact ? 24 : 32,
                  //       letterSpacing: 4,
                  //       color:
                  //           _controller.isPouring
                  //               ? palette.lead
                  //               : palette.inkSoft,
                  //     ),
                  //   ),
                  // if (_controller.currentStep.isPour &&
                  //     target != null &&
                  //     pacedGrams != null &&
                  //     pourProgress != null &&
                  //     !showScaler) ...[
                  //   SizedBox(height: compact ? 10 : 14),
                  //   BrewPourPacerCard(
                  //     pacedGrams: pacedGrams,
                  //     targetGrams: target,
                  //     progress: pourProgress,
                  //     isPouring: _controller.isPouring,
                  //     palette: palette,
                  //   ),
                  // ],
                  if (_controller.currentStep.isPour)
                    SignalBuilder(
                      builder: (_) {
                        final isPouring = _controller.isPouring;
                        final pacedGrams = _controller.pacedTargetGrams;
                        final pourProgress = _controller.pourWindowProgress;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isPouring ? 'POUR' : 'WAIT',
                              style: TextStyle(
                                fontSize: compact ? 24 : 32,
                                letterSpacing: 4,
                                color:
                                    isPouring ? palette.lead : palette.inkSoft,
                              ),
                            ),
                            if (target != null &&
                                pacedGrams != null &&
                                pourProgress != null &&
                                !showScaler) ...[
                              SizedBox(height: compact ? 10 : 14),
                              BrewPourPacerCard(
                                pacedGrams: pacedGrams,
                                targetGrams: target,
                                progress: pourProgress,
                                isPouring: isPouring,
                                palette: palette,
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  if (showScaler) ...[
                    SizedBox(height: compact ? 10 : 14),
                    BrewPreStartScalerBar(
                      doseGrams: _controller.activeDoseGrams.value,
                      ratio: _controller.activeRatio.value,
                      totalWaterGrams:
                          _controller.effectiveRecipe.totalWaterGrams,
                      hasOverride: _controller.hasScalingOverride,
                      palette: palette,
                      onDoseChanged: _controller.setSessionDose,
                      onRatioChanged: _controller.setSessionRatio,
                      onSaveToRecipe: () {
                        unawaited(() async {
                          await _controller.saveScalingToRecipe();
                          if (locator.isRegistered<BrewController>()) {
                            await locator<BrewController>().refreshRecipes();
                          }
                          UiMessenger().showMessage(
                            'Updated recipe dose and ratio',
                            title: 'Saved',
                          );
                        }());
                      },
                      onResetScaling: _controller.resetSessionScaling,
                    ),
                  ],
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                // Gene - Dec, 26, 2026: isolate 100ms brew clock updates so Start/Pause and Reset stay static
                // FittedBox(
                //   fit: BoxFit.scaleDown,
                //   alignment: Alignment.centerLeft,
                //   child: Text(
                //     _clock(_controller.stepRemaining),
                //     style: TextStyle(
                //       fontSize: compact ? 48 : 64,
                //       color: palette.ink,
                //     ),
                //   ),
                // ),
                // Text(
                //   'total ${_clock(_controller.totalElapsed)}',
                //   style: TextStyle(fontSize: 14, color: palette.inkSoft),
                // ),
                SignalBuilder(
                  builder:
                      (_) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _clock(_controller.stepRemaining),
                              style: TextStyle(
                                fontSize: compact ? 48 : 64,
                                color: palette.ink,
                              ),
                            ),
                          ),
                          Text(
                            'total ${_clock(_controller.totalElapsed)}',
                            style: TextStyle(
                              fontSize: 14,
                              color: palette.inkSoft,
                            ),
                          ),
                        ],
                      ),
                ),
                SizedBox(height: compact ? 12 : 16),
                if (next != null) ...[
                  Text(
                    'next: $next',
                    style: TextStyle(fontSize: 15, color: palette.inkSoft),
                  ),
                  SizedBox(height: compact ? 12 : 16),
                ],
                if (showFinishEarly) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        unawaited(HapticFeedback.mediumImpact());
                        _controller.finishEarly();
                      },
                      icon: Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: palette.lead,
                      ),
                      label: const Text('Finish Drawdown'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed:
                            _controller.isRunning.value
                                ? _controller.pause
                                : _controller.start,
                        child: Text(
                          _controller.isRunning.value ? 'Pause' : 'Start',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: _controller.reset,
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
