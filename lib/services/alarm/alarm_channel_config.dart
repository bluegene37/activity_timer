// Gene - Dec, 26, 2026: extracted notification channel, sound staging, and timezone helpers from alarm_scheduler.dart
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../models/alarm_sound.dart';
import '../cue_player.dart';

class AlarmChannelConfig {
  AlarmChannelConfig._();

  static const String channelId = 'activity_timer_alarms';
  static const String channelIdV2 = '${channelId}_v2';
  static const String channelIdV3 = '${channelId}_v3';
  static const String channelName = 'Timer alarms';
  static const String channelDescription =
      'Alerts when a timer step, brew step, or interval finishes';

  static const String snooze5mActionId = 'snooze_5m';
  static const String dismissActionId = 'dismiss_alarm';
  static const String alarmCategoryId = 'alarm_actions';
  static const String brewCategoryId = 'brew_actions';

  static Iterable<String> get cueFileNames sync* {
    for (final sound in AlarmSound.values) {
      yield sound.fileName;
    }
    yield AudioCuePlayer.completionSound;
  }

  static String channelIdFor(
    AlarmSound? sound, {
    required bool isCompletion,
    bool playSound = true,
    bool enableVibration = true,
  }) {
    if (!playSound && !enableVibration) {
      return '${channelIdV3}_silent';
    }
    if (!playSound && enableVibration) {
      return '${channelIdV3}_vibrate';
    }
    final vibSuffix = enableVibration ? '' : '_novib';
    if (isCompletion) {
      return '${channelIdV3}_complete$vibSuffix';
    }
    return sound == null
        ? '$channelIdV3$vibSuffix'
        : '${channelIdV3}_${sound.name}$vibSuffix';
  }

  static String channelNameFor(
    AlarmSound? sound, {
    required bool isCompletion,
    bool playSound = true,
    bool enableVibration = true,
  }) {
    if (!playSound && !enableVibration) {
      return 'Timer alarms (Silent)';
    }
    if (!playSound && enableVibration) {
      return 'Timer alarms (Vibrate only)';
    }
    final vibLabel = enableVibration ? '' : ', no vibrate';
    if (isCompletion) {
      return 'Timer alarms (Complete$vibLabel)';
    }
    if (sound != null) {
      return 'Timer alarms (${sound.displayName}$vibLabel)';
    }
    return enableVibration ? channelName : '$channelName (No vibrate)';
  }

  static String rawResourceFor(String fileName) =>
      fileName.split('.').first.toLowerCase().replaceAll('-', '_');

  static Future<void> installDarwinSounds(MethodChannel platformChannel) async {
    if (!Platform.isIOS && !Platform.isMacOS) {
      return;
    }
    try {
      final library = await getLibraryDirectory();
      final sounds = Directory('${library.path}/Sounds');
      if (!sounds.existsSync()) {
        sounds.createSync(recursive: true);
      }
      for (final legacyMp3 in const <String>[
        'bell.mp3',
        'chime.mp3',
        'digital.mp3',
        'gentle.mp3',
      ]) {
        final legacyFile = File('${sounds.path}/$legacyMp3');
        if (legacyFile.existsSync()) {
          legacyFile.deleteSync();
        }
      }
      for (final fileName in cueFileNames) {
        if (Platform.isIOS) {
          try {
            final bundled = await platformChannel.invokeMethod<bool>(
              'hasBundledSound',
              <String, String>{'fileName': fileName},
            );
            if (bundled == true) {
              continue;
            }
          } catch (_) {}
        }
        final target = File('${sounds.path}/$fileName');
        final data = await rootBundle.load('assets/sounds/$fileName');
        if (target.existsSync() && target.lengthSync() == data.lengthInBytes) {
          continue;
        }
        await target.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
    } catch (_) {}
  }

  static Future<void> configureLocalTimeZone(
    MethodChannel platformChannel,
  ) async {
    try {
      final tzName = await platformChannel.invokeMethod<String>(
        'getLocalTimezone',
      );
      if (tzName != null && tzName.isNotEmpty) {
        try {
          tz.setLocalLocation(tz.getLocation(tzName));
          return;
        } catch (_) {}
      }
      final offset = DateTime.now().timeZoneOffset;
      for (final location in tz.timeZoneDatabase.locations.values) {
        if (location.currentTimeZone.offset == offset) {
          tz.setLocalLocation(location);
          return;
        }
      }
    } catch (_) {}
  }

  static Future<void> cleanupLegacyAndroidChannels(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    try {
      final android =
          plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (android == null) return;
      for (final prefix in const <String>[channelId, channelIdV2]) {
        await android.deleteNotificationChannel(channelId: prefix);
        await android.deleteNotificationChannel(
          channelId: '${prefix}_complete',
        );
        for (final sound in AlarmSound.values) {
          await android.deleteNotificationChannel(
            channelId: '${prefix}_${sound.name}',
          );
        }
      }
    } catch (_) {}
  }

  static Future<void> createAndroidChannels(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    try {
      final android =
          plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (android == null) return;
      for (final enableVibration in const <bool>[true, false]) {
        for (final sound in AlarmSound.values) {
          await android.createNotificationChannel(
            AndroidNotificationChannel(
              channelIdFor(
                sound,
                isCompletion: false,
                playSound: true,
                enableVibration: enableVibration,
              ),
              channelNameFor(
                sound,
                isCompletion: false,
                playSound: true,
                enableVibration: enableVibration,
              ),
              description: channelDescription,
              importance: Importance.max,
              playSound: true,
              enableVibration: enableVibration,
              audioAttributesUsage: AudioAttributesUsage.alarm,
              sound: RawResourceAndroidNotificationSound(
                rawResourceFor(sound.fileName),
              ),
            ),
          );
        }
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            channelIdFor(
              null,
              isCompletion: true,
              playSound: true,
              enableVibration: enableVibration,
            ),
            channelNameFor(
              null,
              isCompletion: true,
              playSound: true,
              enableVibration: enableVibration,
            ),
            description: channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: enableVibration,
            audioAttributesUsage: AudioAttributesUsage.alarm,
            sound: RawResourceAndroidNotificationSound(
              rawResourceFor(AudioCuePlayer.completionSound),
            ),
          ),
        );
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            channelIdFor(
              null,
              isCompletion: false,
              playSound: true,
              enableVibration: enableVibration,
            ),
            channelNameFor(
              null,
              isCompletion: false,
              playSound: true,
              enableVibration: enableVibration,
            ),
            description: channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: enableVibration,
            audioAttributesUsage: AudioAttributesUsage.alarm,
          ),
        );
      }
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          channelIdFor(
            null,
            isCompletion: false,
            playSound: false,
            enableVibration: true,
          ),
          channelNameFor(
            null,
            isCompletion: false,
            playSound: false,
            enableVibration: true,
          ),
          description: channelDescription,
          importance: Importance.high,
          playSound: false,
          enableVibration: true,
        ),
      );
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          channelIdFor(
            null,
            isCompletion: false,
            playSound: false,
            enableVibration: false,
          ),
          channelNameFor(
            null,
            isCompletion: false,
            playSound: false,
            enableVibration: false,
          ),
          description: channelDescription,
          importance: Importance.defaultImportance,
          playSound: false,
          enableVibration: false,
        ),
      );
    } catch (_) {}
  }
}
