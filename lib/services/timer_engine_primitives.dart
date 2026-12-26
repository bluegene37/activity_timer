// Gene - Dec, 26, 2026: shared timer engine primitives for Activity, Brew, and Interval run controllers
import 'dart:async';

import 'package:signals/signals_flutter.dart';

import '../components/visual_pulse_overlay.dart';
import '../models/session_history.dart';
import '../models/settings.dart';

/// Wraps a periodic [Timer] with safe restart and idempotent stop semantics.
class SessionTicker {
  Timer? _timer;

  bool get isActive => _timer != null;

  void start(Duration period, void Function() onTick) {
    _timer?.cancel();
    _timer = Timer.periodic(period, (_) => onTick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Emits monotonic visual pulse increments only when visual pulse cues are enabled.
class VisualPulseTrigger {
  VisualPulseTrigger({bool Function()? isEnabled})
    : _isEnabled = isEnabled ?? (() => AppSettings().visualPulseEnabled);

  final bool Function() _isEnabled;
  final tick = signal(0);

  void fire() {
    if (!_isEnabled()) return;
    tick.value = tick.value + 1;
  }
}

/// Owns a screen-edge [PulseCue] signal and monotonically incremented sequence ID.
class PulseCueEmitter {
  final cue = signal<PulseCue?>(null);
  int _seq = 0;

  void emit(PulseKind kind) {
    cue.value = PulseCue(id: ++_seq, kind: kind);
  }
}

/// Logs [SessionHistory] without allowing sync or async storage failures to
/// disrupt timer completion.
class SafeHistoryLogger {
  SafeHistoryLogger(this._writer);

  final Future<void> Function(SessionHistory) _writer;

  void record(SessionHistory entry) {
    try {
      unawaited(_writer(entry).catchError((_) {}));
    } catch (_) {}
  }
}
