// Gene - Dec, 26, 2026: unit tests for decomposed alarm submodules under lib/services/alarm/
import 'dart:io';

import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/services/alarm/alarm_action_journal.dart';
import 'package:activity_timer/services/alarm/alarm_channel_config.dart';
import 'package:activity_timer/services/alarm/alarm_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AlarmChannelConfig', () {
    test('derives v3 channel IDs, names, and raw resource names cleanly', () {
      expect(
        AlarmChannelConfig.channelIdFor(AlarmSound.bell, isCompletion: false),
        'activity_timer_alarms_v3_bell',
      );
      expect(
        AlarmChannelConfig.channelIdFor(
          AlarmSound.bell,
          isCompletion: false,
          enableVibration: false,
        ),
        'activity_timer_alarms_v3_bell_novib',
      );
      expect(
        AlarmChannelConfig.channelIdFor(
          null,
          isCompletion: true,
          playSound: false,
          enableVibration: true,
        ),
        'activity_timer_alarms_v3_vibrate',
      );
      expect(
        AlarmChannelConfig.channelIdFor(
          null,
          isCompletion: false,
          playSound: false,
          enableVibration: false,
        ),
        'activity_timer_alarms_v3_silent',
      );
      expect(
        AlarmChannelConfig.channelNameFor(
          AlarmSound.chime,
          isCompletion: false,
        ),
        'Timer alarms (Chime)',
      );
      expect(
        AlarmChannelConfig.rawResourceFor('Complete-Chime.wav'),
        'complete_chime',
      );
      expect(
        AlarmChannelConfig.cueFileNames,
        contains(AlarmSound.beep.fileName),
      );
    });
  });

  group('NotificationPermissionStatus', () {
    test(
      'flags needsAttention for disabled alerts, exact alarms, sounds, or provisional iOS',
      () {
        expect(
          const NotificationPermissionStatus(
            notificationsEnabled: true,
            exactAlarmsEnabled: true,
          ).needsAttention,
          isFalse,
        );
        expect(
          const NotificationPermissionStatus(
            notificationsEnabled: false,
          ).needsAttention,
          isTrue,
        );
        expect(
          const NotificationPermissionStatus(
            exactAlarmsEnabled: false,
          ).needsAttention,
          isTrue,
        );
        expect(
          const NotificationPermissionStatus(
            iosSoundsEnabled: false,
          ).needsAttention,
          isTrue,
        );
        expect(
          const NotificationPermissionStatus(
            iosProvisionalOnly: true,
          ).needsAttention,
          isTrue,
        );
      },
    );
  });

  group('AlarmActionJournal', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'alarm_journal_mod_test_',
      );
      AlarmActionJournal.journalDirOverrideForTesting = tempDir;
    });

    tearDown(() async {
      AlarmActionJournal.journalDirOverrideForTesting = null;
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'appends multiple queued actions and drains them in order, skipping stale entries',
      () async {
        final now = DateTime.now();
        await AlarmActionJournal.writeEntry(
          payload: 'activity:1',
          actionId: AlarmChannelConfig.snooze5mActionId,
          notificationId: 9001,
          timestamp: now.subtract(const Duration(hours: 30)), // stale (>24h)
        );
        await AlarmActionJournal.writeEntry(
          payload: 'activity:2',
          actionId: AlarmChannelConfig.snooze5mActionId,
          notificationId: 9002,
          timestamp: now,
        );
        await AlarmActionJournal.writeEntry(
          payload: 'interval:3',
          actionId: AlarmChannelConfig.dismissActionId,
          notificationId: 11003,
          timestamp: now,
        );

        final replayed = <String>[];
        final didReplay = await AlarmActionJournal.drainEntries((entry) async {
          replayed.add(
            '${entry.payload}|${entry.actionId}|${entry.notificationId}',
          );
        });

        expect(didReplay, isTrue);
        expect(replayed, [
          'activity:2|snooze_5m|9002',
          'interval:3|dismiss_alarm|11003',
        ]);

        // Draining again returns false because file was cleared
        final second = await AlarmActionJournal.drainEntries((_) async {});
        expect(second, isFalse);
      },
    );
  });
}
