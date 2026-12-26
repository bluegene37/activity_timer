import 'dart:async';

import 'package:flutter/material.dart';
// Gene - Dec, 8, 2026: import MethodChannel support
import 'package:flutter/services.dart';
// Gene - Nov, 22, 2026: Expose NotificationPermissionStatus signal and OS permission recovery helpers for SettingsScreen.
import 'package:signals/signals_flutter.dart';

import '../components/alarm_sound_picker.dart';
import '../models/alarm_sound.dart';
import '../services/alarm_scheduler.dart';
// Gene - Dec, 26, 2026: imports for full offline backup export/restore from Settings
import '../services/backup_service.dart';
import '../services/cue_player.dart';
import '../services/file_share_service.dart';
import '../services/locator.dart';
import '../services/portable_codec.dart';
import '../services/ui_messenger.dart';
// Gene - Dec, 26, 2026: import VoiceCoach for Settings voice preview
import '../services/voice_coach.dart';
import 'app_controller.dart';

class SettingsController {
  // Gene - Dec, 8, 2026: open developer website via platform channel
  static const String developerName = 'genexis.dev';
  static const String developerWebsiteUrl = 'https://genexis.dev';
  static const MethodChannel _platformChannel = MethodChannel(
    'dev.genexis.activitytimer/platform',
  );

  final CuePlayer _cuePlayer = AudioCuePlayer();
  // Gene - Dec, 26, 2026: voice coach for testing speech rate from Settings
  final VoiceCoach _voiceCoach = PlatformVoiceCoach();
  late final AppController _appController;
  final notificationStatus = signal<NotificationPermissionStatus>(
    const NotificationPermissionStatus(),
  );

  void onInit() {
    _appController = locator<AppController>();
    unawaited(refreshNotificationStatus());
  }

  Future<void> refreshNotificationStatus() async {
    notificationStatus.value =
        await LocalNotificationAlarmScheduler.checkNotificationStatus();
  }

  // Gene - Dec, 21, 2026: keep old tap handler commented out and avoid kicking users to OS settings on first prompt
  // Future<void> handleNotificationAccessTap() async {
  //   final current = notificationStatus.value;
  //   if (current.notificationsEnabled == false ||
  //       current.exactAlarmsEnabled == false) {
  //     await LocalNotificationAlarmScheduler.requestPermissionsFromSettings();
  //     await refreshNotificationStatus();
  //     if (notificationStatus.value.needsAttention) {
  //       await LocalNotificationAlarmScheduler.openSystemNotificationSettings();
  //     }
  //     return;
  //   }
  //   await LocalNotificationAlarmScheduler.openSystemNotificationSettings();
  // }
  Future<void> handleNotificationAccessTap() async {
    final current = notificationStatus.value;
    if (current.notificationsEnabled == true &&
        current.exactAlarmsEnabled == false) {
      await LocalNotificationAlarmScheduler.requestExactAlarmsOnly();
      await refreshNotificationStatus();
      return;
    }
    if (current.notificationsEnabled == true &&
        current.exactAlarmsEnabled != false &&
        current.fullScreenIntentEnabled == false) {
      await LocalNotificationAlarmScheduler.openFullScreenIntentSettings();
      await refreshNotificationStatus();
      return;
    }
    if (current.notificationsEnabled == null) {
      await LocalNotificationAlarmScheduler.openSystemNotificationSettings();
      return;
    }
    final needsPermission =
        current.notificationsEnabled == false ||
        current.iosAlertsEnabled == false ||
        current.iosSoundsEnabled == false ||
        current.iosProvisionalOnly == true;
    if (needsPermission) {
      final alreadyPrompted =
          LocalNotificationAlarmScheduler.hasPromptedPermission;
      if (!alreadyPrompted) {
        await LocalNotificationAlarmScheduler.requestPermissionsFromSettings();
        await refreshNotificationStatus();
        return;
      }
      await LocalNotificationAlarmScheduler.openSystemNotificationSettings();
      return;
    }
    await LocalNotificationAlarmScheduler.openSystemNotificationSettings();
  }

  void onClose() {
    unawaited(_cuePlayer.dispose());
    // Gene - Dec, 26, 2026: stop any preview utterance when Settings closes
    unawaited(_voiceCoach.dispose());
  }

  // MaterialApp is wrapped in a SignalBuilder that reads these values, so
  // writing the signal is all it takes to restyle the app — no explicit
  // "rebuild everything" call.
  Future<void> setThemeMode(ThemeMode mode) =>
      _appController.setThemeMode(mode);

  Future<void> setThemeColor(Color color) =>
      _appController.setThemeColor(color);

  Future<void> toggleSound(bool enabled) async {
    await _appController.setSoundEnabled(enabled);
  }

  Future<void> toggleVibration(bool enabled) async {
    await _appController.setVibrationEnabled(enabled);
  }

  // Gene - Nov, 8, 2026: Added toggle methods for 3-2-1 countdown beeps and 50% halfway warning cue.
  Future<void> toggleCountdownBeeps(bool enabled) async {
    await _appController.setCountdownBeepsEnabled(enabled);
  }

  Future<void> toggleHalfwayWarning(bool enabled) async {
    await _appController.setHalfwayWarningEnabled(enabled);
  }

  // Gene - Dec, 26, 2026: handlers for voice coaching, speech rate preview, and visual pulse
  Future<void> toggleVoiceCoaching(bool enabled) async {
    await _appController.setVoiceCoachingEnabled(enabled);
    if (!enabled) {
      unawaited(_voiceCoach.stop());
    }
  }

  Future<void> setVoiceSpeechRate(double rate) async {
    await _appController.setVoiceSpeechRate(rate);
  }

  Future<void> previewVoiceCoaching() =>
      _voiceCoach.speak('Bloom, pour to 60 grams');

  Future<void> toggleVisualPulse(bool enabled) async {
    await _appController.setVisualPulseEnabled(enabled);
  }

  Future<void> selectDefaultAlarmSound() async {
    final choice = await UiMessenger().showDialogBuilder<AlarmSoundChoice>(
      (dialogContext) => AlarmSoundPickerDialog(
        selected: _appController.defaultAlarmSound.value,
        title: 'Default Alarm Sound',
        cuePlayer: _cuePlayer,
      ),
    );
    final sound = choice?.sound;
    if (sound != null) {
      await _appController.setDefaultAlarmSound(sound);
    }
  }

  /// Previews through the same player the timers use, so what you hear
  /// while picking is what you get while running.
  Future<void> previewAlarmSound(AlarmSound sound) =>
      _cuePlayer.playAlarm(sound);

  // Gene - Dec, 8, 2026: launch genexis.dev in external browser and show fallback snackbar on failure
  Future<bool> openDeveloperWebsite() async {
    var opened = false;
    try {
      opened =
          await _platformChannel.invokeMethod<bool>('openUrl', <String, String>{
            'url': developerWebsiteUrl,
          }) ??
          false;
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      UiMessenger().showMessage('Could not open $developerName');
    }
    return opened;
  }

  // Gene - Dec, 26, 2026: offline full-app backup export and merge/replace restore helpers
  Future<void> exportFullBackup() async {
    try {
      final service = BackupService();
      final jsonText = await service.exportBackupJson();
      final fileName = BackupService.defaultBackupFileName();
      final shared = await FileShareService().shareFile(
        fileName: fileName,
        content: jsonText,
        subject: 'Activity Timer Backup',
      );
      if (!shared) {
        await Clipboard.setData(ClipboardData(text: jsonText));
        UiMessenger().showMessage(
          'Backup JSON copied to clipboard.',
          title: 'Backup Ready',
        );
      }
    } catch (e) {
      UiMessenger().showMessage('Could not export backup: $e', title: 'Error');
    }
  }

  Future<void> copyFullBackupToClipboard() async {
    try {
      final jsonText = await BackupService().exportBackupJson();
      await Clipboard.setData(ClipboardData(text: jsonText));
      UiMessenger().showMessage(
        'Full backup JSON copied to clipboard.',
        title: 'Copied',
      );
    } catch (e) {
      UiMessenger().showMessage('Could not export backup: $e', title: 'Error');
    }
  }

  Future<void> startRestoreFromFile() async {
    final raw = await FileShareService().pickJsonFile();
    if (raw == null || raw.trim().isEmpty) {
      return;
    }
    await _previewAndRestoreBackup(raw);
  }

  Future<void> startRestoreFromPaste() async {
    final textController = TextEditingController();
    final pasted = await UiMessenger().showDialogBuilder<String>(
      (dialogContext) => AlertDialog(
        title: const Text('Paste Backup JSON'),
        content: SingleChildScrollView(
          child: TextField(
            controller: textController,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: 'Paste exported backup JSON here...',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, textController.text),
            child: const Text('Inspect'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    textController.dispose();

    if (pasted == null || pasted.trim().isEmpty) {
      return;
    }
    await _previewAndRestoreBackup(pasted);
  }

  Future<void> _previewAndRestoreBackup(String rawJson) async {
    final service = BackupService();
    final BackupBundle bundle;
    try {
      bundle = service.parseBackup(rawJson);
    } on PortableFormatException catch (e) {
      UiMessenger().showMessage(e.message, title: 'Invalid Backup');
      return;
    }

    var mode = RestoreMode.merge;
    var restoreSettings = true;

    final confirmed = await UiMessenger().showDialogBuilder<bool>(
      (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final summaryLines = <String>[
            '${bundle.sequences.length} routines',
            '${bundle.brewRecipes.length} coffee brews',
            '${bundle.brewLogs.length} dial-in logs',
            '${bundle.intervalTimers.length} interval alerts',
            '${bundle.sessionHistory.length} history sessions',
          ].join(' · ');

          return AlertDialog(
            title: const Text('Restore Backup'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summaryLines),
                  const SizedBox(height: 14),
                  RadioGroup<RestoreMode>(
                    groupValue: mode,
                    onChanged: (next) {
                      if (next != null) {
                        setDialogState(() => mode = next);
                      }
                    },
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<RestoreMode>(
                          contentPadding: EdgeInsets.zero,
                          value: RestoreMode.merge,
                          title: Text('Merge (Recommended)'),
                          subtitle: Text(
                            'Keep existing data and add missing items from backup',
                          ),
                        ),
                        RadioListTile<RestoreMode>(
                          contentPadding: EdgeInsets.zero,
                          value: RestoreMode.replace,
                          title: Text('Replace All'),
                          subtitle: Text(
                            'Erase current local data and restore exact backup',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (bundle.settings != null)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: restoreSettings,
                      onChanged: (val) {
                        setDialogState(() => restoreSettings = val ?? true);
                      },
                      title: const Text('Restore app preferences'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  mode == RestoreMode.replace ? 'Replace' : 'Merge',
                  style:
                      mode == RestoreMode.replace
                          ? TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error,
                          )
                          : null,
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true) return;
    final summary = await service.restoreBackup(
      bundle,
      mode: mode,
      restoreSettings: restoreSettings,
    );
    UiMessenger().showMessage(
      'Restored ${summary.totalItemsRestored} items'
      '${summary.settingsRestored ? ' and preferences' : ''}.',
      title: 'Backup Restored',
    );
  }
}
