// Gene - Dec, 26, 2026: offline voice coaching service and spoken phrase formatters
import 'package:flutter/services.dart';

import '../models/settings.dart';

/// Speaks short timer cues offline through native TTS.
///
/// Injected into run controllers so unit tests can record spoken text with a
/// fake clock and no platform channels.
abstract interface class VoiceCoach {
  Future<void> speak(String text);

  Future<void> stop();

  Future<void> dispose();
}

/// Production voice coach backed by iOS AVSpeechSynthesizer and Android
/// TextToSpeech over the existing platform channel.
class PlatformVoiceCoach implements VoiceCoach {
  PlatformVoiceCoach({double Function()? rateProvider})
    : _rateProvider = rateProvider;

  static const MethodChannel _platformChannel = MethodChannel(
    'dev.genexis.activitytimer/platform',
  );

  final double Function()? _rateProvider;
  bool _disposed = false;

  @override
  Future<void> speak(String text) async {
    if (_disposed) {
      return;
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final rate = (_rateProvider?.call() ?? AppSettings().voiceSpeechRate).clamp(
      0.25,
      0.75,
    );
    try {
      await _platformChannel.invokeMethod<bool>('speak', <String, Object>{
        'text': trimmed,
        'rate': rate,
      });
    } catch (_) {
      // Skip quietly in tests or when TTS is unavailable on the device.
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _platformChannel.invokeMethod<bool>('stopSpeech');
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await stop();
  }
}

/// Pure spoken phrase builders shared by all three timer subsystems.
class VoicePhrases {
  const VoicePhrases._();

  static String spokenDuration(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final hours = safe ~/ 3600;
    final minutes = (safe % 3600) ~/ 60;
    final seconds = safe % 60;
    final parts = <String>[];
    if (hours > 0) {
      parts.add(hours == 1 ? '1 hour' : '$hours hours');
    }
    if (minutes > 0) {
      parts.add(minutes == 1 ? '1 minute' : '$minutes minutes');
    }
    if (seconds > 0 || parts.isEmpty) {
      parts.add(seconds == 1 ? '1 second' : '$seconds seconds');
    }
    return parts.join(' ');
  }

  static String activityStepStart({
    required String stepName,
    required int durationSeconds,
    int? roundNumber,
    int? totalRounds,
  }) {
    final name = stepName.trim().isEmpty ? 'Next step' : stepName.trim();
    if (roundNumber != null && roundNumber > 1) {
      if (totalRounds != null && totalRounds > 1) {
        return 'Round $roundNumber of $totalRounds, $name';
      }
      return 'Round $roundNumber, $name';
    }
    return '$name, ${spokenDuration(durationSeconds)}';
  }

  static String activityComplete(String routineName) {
    final name = routineName.trim().isEmpty ? 'Routine' : routineName.trim();
    return '$name complete';
  }

  static String brewStepStart({required String stepName, int? targetGrams}) {
    final name = stepName.trim().isEmpty ? 'Next step' : stepName.trim();
    if (targetGrams != null) {
      return '$name, pour to $targetGrams grams';
    }
    return name;
  }

  static String brewPourStop() => 'Stop pouring, wait';

  static String brewComplete() => 'Brew complete';

  static String intervalAlarm(String name) =>
      name.trim().isEmpty ? 'Interval alarm' : name.trim();

  static String intervalComplete(String name) =>
      '${intervalAlarm(name)} complete';
}
