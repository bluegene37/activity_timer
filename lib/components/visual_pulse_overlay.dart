// Gene - Dec, 26, 2026: screen-edge visual pulse overlay for muted or gym timer cues
import 'dart:async';

import 'package:flutter/material.dart';

enum PulseKind { transition, countdown, completion }

class PulseCue {
  const PulseCue({required this.id, required this.kind});

  final int id;
  final PulseKind kind;
}

/// Renders a brief edge glow over its [child] whenever [pulseCue] gets a new id.
class VisualPulseOverlay extends StatefulWidget {
  const VisualPulseOverlay({
    required this.pulseCue,
    required this.color,
    required this.enabled,
    required this.child,
    super.key,
  });

  final PulseCue? pulseCue;
  final Color color;
  final bool enabled;
  final Widget child;

  @override
  State<VisualPulseOverlay> createState() => _VisualPulseOverlayState();
}

class _VisualPulseOverlayState extends State<VisualPulseOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int? _lastPulseId;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _lastPulseId = widget.pulseCue?.id;
  }

  @override
  void didUpdateWidget(covariant VisualPulseOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final cue = widget.pulseCue;
    if (cue == null || cue.id == _lastPulseId) {
      return;
    }
    _lastPulseId = cue.id;
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _controller.duration = Duration(
      milliseconds: cue.kind == PulseKind.countdown ? 220 : 420,
    );
    unawaited(_controller.forward(from: 0));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (widget.enabled)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  if (!_controller.isAnimating && _controller.value == 0) {
                    return const SizedBox.shrink();
                  }
                  final t = Curves.easeOut.transform(_controller.value);
                  final strength = (1.0 - t).clamp(0.0, 1.0);
                  if (strength <= 0.01) {
                    return const SizedBox.shrink();
                  }
                  final isCountdown =
                      widget.pulseCue?.kind == PulseKind.countdown;
                  final maxAlpha = isCountdown ? 0.35 : 0.6;
                  final borderWidth = isCountdown ? 4.0 : 7.0;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: widget.color.withValues(
                          alpha: maxAlpha * strength,
                        ),
                        width: borderWidth,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: widget.color.withValues(
                            alpha: (maxAlpha * 0.45) * strength,
                          ),
                          blurRadius: 24,
                          spreadRadius: -6,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
