import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
// Gene - Dec, 21, 2026: import foundation for platform-specific audio session and vibration handling
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/alarm_sound.dart';
import '../models/settings.dart';

/// Plays the app's audible cues. Injected into the run controllers so tests
/// record cues instead of touching audio.
///
/// One interface for all three timers — activity routines, interval
/// schedules, and brews — so a cue sounds and feels the same everywhere.
abstract interface class CuePlayer {
  /// A boundary was reached: the routine's chosen alarm sound.
  Future<void> playAlarm(AlarmSound sound);

  /// The whole session is done: a longer, unmistakable alarm.
  Future<void> playCompletion();

  /// A short tone marking the start of a session.
  Future<void> playStart();

  Future<void> dispose();
}

// Gene - Nov, 8, 2026: Added PromptCuePlayer interface and CuePlayerPrompts extension for 3-2-1 countdown ticks and 50% halfway warning cues without breaking existing CuePlayer test doubles.
abstract interface class PromptCuePlayer {
  /// Short low-volume tick played on the final 3 seconds (3-2-1).
  Future<void> playCountdownTick();

  /// Gentle midpoint chime played at 50% of a step's duration.
  Future<void> playHalfwayWarning();

  // Gene - Dec, 21, 2026: soft cue when a brew pour window switches to wait
  /// Soft cue played when a brew pour window ends and waiting starts.
  Future<void> playPourWindowEnd();
}

extension CuePlayerPrompts on CuePlayer {
  Future<void> playCountdownTick() async {
    if (this is PromptCuePlayer) {
      await (this as PromptCuePlayer).playCountdownTick();
    }
  }

  Future<void> playHalfwayWarning() async {
    if (this is PromptCuePlayer) {
      await (this as PromptCuePlayer).playHalfwayWarning();
    }
  }

  Future<void> playPourWindowEnd() async {
    if (this is PromptCuePlayer) {
      await (this as PromptCuePlayer).playPourWindowEnd();
    }
  }
}

// Gene - Nov, 22, 2026: Await audio session configuration before playback, retry setAudioContext if it fails, guard against post-dispose calls, and serialize playback cleanly through _play.
// // class AudioCuePlayer implements CuePlayer {
// class AudioCuePlayer implements CuePlayer, PromptCuePlayer {
//   AudioCuePlayer() {
//     unawaited(_configure());
//   }
//
//   /// The whole session is over, so this cue is worth being longer and
//   /// louder than a step boundary.
//   static const String completionSound = 'timer_complete.wav';
//
//   static bool _contextConfigured = false;
//
//   final AudioPlayer _player = AudioPlayer();
//   final AppSettings _settings = AppSettings();
//
//   Future<void> _configure() async {
//     try {
//       // One-shot cues: stop (rather than release) after playback so the
//       // next cue starts without re-preparing the player.
//       await _player.setReleaseMode(ReleaseMode.stop);
//       await _player.setVolume(1);
//
//       if (_contextConfigured) {
//         return;
//       }
//       _contextConfigured = true;
//       // The audio session, and the two decisions that matter for a timer:
//       //
//       //  * respectSilence stays false, so iOS uses the `playback` category
//       //    and an alarm still sounds with the ringer switch off — the whole
//       //    point of an alarm.
//       //  * duckOthers dips music or a podcast for the length of the cue
//       //    instead of stopping it outright, which is what every timer app
//       //    people run alongside audio does.
//       await AudioPlayer.global.setAudioContext(
//         AudioContextConfig(focus: AudioContextConfigFocus.duckOthers).build(),
//       );
//     } catch (_) {
//       // Audio is best-effort; haptics still fire below.
//     }
//   }
//
//   Future<void> _play(String fileName) async {
//     if (_settings.soundEnabled) {
//       try {
//         await _player.stop();
//         await _player.setVolume(1);
//         await _player.setSource(AssetSource('sounds/$fileName'));
//         await _player.resume();
//       } catch (_) {}
//     }
//   }
//
//   Future<void> _buzz(int count) async {
//     if (!_settings.vibrationEnabled) {
//       return;
//     }
//     for (var i = 0; i < count; i++) {
//       if (i > 0) {
//         await Future<void>.delayed(const Duration(milliseconds: 220));
//       }
//       unawaited(HapticFeedback.heavyImpact());
//     }
//   }
//
//   @override
//   Future<void> playAlarm(AlarmSound sound) async {
//     await _play(sound.fileName);
//     unawaited(_buzz(2));
//   }
//
//   @override
//   Future<void> playCompletion() async {
//     await _play(completionSound);
//     // Three buzzes: felt through a pocket, and distinct from a boundary.
//     unawaited(_buzz(3));
//   }
//
//   @override
//   Future<void> playStart() async {
//     await _play(AlarmSound.beep.fileName);
//     unawaited(_buzz(1));
//   }
//
//   // Gene - Nov, 8, 2026: Implemented playCountdownTick and playHalfwayWarning on AudioCuePlayer.
//   @override
//   Future<void> playCountdownTick() async {
//     if (_settings.soundEnabled && _settings.countdownBeepsEnabled) {
//       try {
//         await _player.stop();
//         await _player.setVolume(0.45);
//         await _player.setSource(AssetSource('sounds/${AlarmSound.beep.fileName}'));
//         await _player.resume();
//       } catch (_) {}
//     }
//   }
//
//   @override
//   Future<void> playHalfwayWarning() async {
//     if (_settings.soundEnabled && _settings.halfwayWarningEnabled) {
//       try {
//         await _player.stop();
//         await _player.setVolume(0.65);
//         await _player.setSource(
//           AssetSource('sounds/${AlarmSound.chime.fileName}'),
//         );
//         await _player.resume();
//       } catch (_) {}
//     }
//     if (_settings.vibrationEnabled && _settings.halfwayWarningEnabled) {
//       unawaited(HapticFeedback.mediumImpact());
//     }
//   }
//
//   @override
//   Future<void> dispose() => _player.dispose();
// }
// Gene - Dec, 21, 2026: use alarm audio stream on Android, serialize cues, un-duck iOS music after playback, and buzz via native vibrator on Android
// class AudioCuePlayer implements CuePlayer, PromptCuePlayer {
//   AudioCuePlayer() {
//     _ready = _configure();
//   }
//
//   static const String completionSound = 'timer_complete.wav';
//   static bool _contextConfigured = false;
//
//   final AudioPlayer _player = AudioPlayer();
//   final AppSettings _settings = AppSettings();
//   late final Future<void> _ready;
//   bool _disposed = false;
//
//   Future<void> _configure() async {
//     ...
//     await AudioPlayer.global.setAudioContext(
//       AudioContextConfig(focus: AudioContextConfigFocus.duckOthers).build(),
//     );
//     ...
//   }
// }
class AudioCuePlayer implements CuePlayer, PromptCuePlayer {
  AudioCuePlayer() {
    _ready = _configure();
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (_disposed || _activeGeneration != _playGeneration) {
        return;
      }
      _activeGeneration = 0;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        unawaited(_deactivateIosAudioSession());
      }
    });
  }

  /// The whole session is over, so this cue is worth being longer and
  /// louder than a step boundary.
  static const String completionSound = 'timer_complete.wav';
  static const MethodChannel _platformChannel = MethodChannel(
    'dev.genexis.activitytimer/platform',
  );

  static bool _contextConfigured = false;

  final AudioPlayer _player = AudioPlayer();
  final AppSettings _settings = AppSettings();
  late final Future<void> _ready;
  StreamSubscription<void>? _completeSub;
  Future<void> _playChain = Future<void>.value();
  int _playGeneration = 0;
  int _activeGeneration = 0;
  bool _disposed = false;

  Future<void> _configure() async {
    try {
      if (_disposed) {
        return;
      }
      // One-shot cues: stop (rather than release) after playback so the
      // next cue starts without re-preparing the player.
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setVolume(1);

      if (_contextConfigured) {
        return;
      }
      // Keep foreground cues on the Android alarm stream and iOS playback
      // category so volume and ringer behavior match background alerts.
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.duckOthers},
          ),
        ),
      );
      _contextConfigured = true;
    } catch (_) {
      // Audio is best-effort; haptics still fire below.
    }
  }

  Future<void> _deactivateIosAudioSession() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await _platformChannel.invokeMethod<bool>('deactivateAudioSession');
    } catch (_) {}
  }

  Future<void> _play(String fileName, {double volume = 1.0}) {
    final generation = ++_playGeneration;
    final completer = Completer<void>();
    _playChain = _playChain.then((_) async {
      try {
        if (_disposed ||
            !_settings.soundEnabled ||
            generation != _playGeneration) {
          return;
        }
        await _ready;
        if (_disposed ||
            !_settings.soundEnabled ||
            generation != _playGeneration) {
          return;
        }
        _activeGeneration = generation;
        await _player.stop();
        if (_disposed || generation != _playGeneration) {
          if (_activeGeneration == generation) {
            _activeGeneration = 0;
          }
          return;
        }
        await _player.play(AssetSource('sounds/$fileName'), volume: volume);
      } catch (_) {
        if (_activeGeneration == generation) {
          _activeGeneration = 0;
        }
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  Future<void> _buzz(int count) async {
    if (_disposed || !_settings.vibrationEnabled || count <= 0) {
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final vibrated = await _platformChannel.invokeMethod<bool>(
          'vibrate',
          <String, Object>{
            'count': count,
            'durationMs': count >= 3 ? 240 : 160,
            'pauseMs': 150,
          },
        );
        if (vibrated == true) {
          return;
        }
      } catch (_) {}
    }
    for (var i = 0; i < count; i++) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }
      if (_disposed || !_settings.vibrationEnabled) {
        return;
      }
      unawaited(HapticFeedback.heavyImpact());
    }
  }

  @override
  Future<void> playAlarm(AlarmSound sound) async {
    await _play(sound.fileName);
    unawaited(_buzz(2));
  }

  @override
  Future<void> playCompletion() async {
    await _play(completionSound);
    // Three buzzes: felt through a pocket, and distinct from a boundary.
    unawaited(_buzz(3));
  }

  @override
  Future<void> playStart() async {
    await _play(AlarmSound.beep.fileName);
    unawaited(_buzz(1));
  }

  // Gene - Nov, 8, 2026: Implemented playCountdownTick and playHalfwayWarning on AudioCuePlayer.
  @override
  Future<void> playCountdownTick() async {
    if (_settings.soundEnabled && _settings.countdownBeepsEnabled) {
      await _play(AlarmSound.beep.fileName, volume: 0.45);
    }
  }

  @override
  Future<void> playHalfwayWarning() async {
    if (_disposed) {
      return;
    }
    if (_settings.soundEnabled && _settings.halfwayWarningEnabled) {
      await _play(AlarmSound.chime.fileName, volume: 0.65);
    }
    if (!_disposed &&
        _settings.vibrationEnabled &&
        _settings.halfwayWarningEnabled) {
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  // Gene - Dec, 21, 2026: play a soft cue when a brew pour window closes
  @override
  Future<void> playPourWindowEnd() async {
    if (_disposed) {
      return;
    }
    if (_settings.soundEnabled) {
      await _play(AlarmSound.beep.fileName, volume: 0.5);
    }
    if (!_disposed && _settings.vibrationEnabled) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final vibrated = await _platformChannel.invokeMethod<bool>(
            'vibrate',
            const <String, Object>{
              'count': 1,
              'durationMs': 90,
              'pauseMs': 100,
            },
          );
          if (vibrated == true) {
            return;
          }
        } catch (_) {}
      }
      unawaited(HapticFeedback.lightImpact());
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    final hadActiveCue = _activeGeneration != 0;
    _activeGeneration = 0;
    await _completeSub?.cancel();
    _completeSub = null;
    await _player.dispose();
    if (hadActiveCue && defaultTargetPlatform == TargetPlatform.iOS) {
      await _deactivateIosAudioSession();
    }
  }
}
