// Gene - Dec, 26, 2026: extracted OS notification permission inspection and settings deep-link helpers from alarm_scheduler.dart
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'alarm_models.dart';

class AlarmPermissionHelper {
  AlarmPermissionHelper._();

  static Future<NotificationPermissionStatus> checkNotificationStatus({
    required FlutterLocalNotificationsPlugin plugin,
    required MethodChannel platformChannel,
  }) async {
    try {
      final android =
          plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (android != null) {
        bool? enabled;
        bool? exact;
        bool? fullScreen;
        try {
          enabled = await android.areNotificationsEnabled();
        } catch (_) {}
        try {
          exact = await android.canScheduleExactNotifications();
        } catch (_) {}
        try {
          fullScreen = await platformChannel.invokeMethod<bool>(
            'canUseFullScreenIntent',
          );
        } catch (_) {}
        return NotificationPermissionStatus(
          notificationsEnabled: enabled,
          exactAlarmsEnabled: exact,
          fullScreenIntentEnabled: fullScreen,
        );
      }
      final ios =
          plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >();
      if (ios != null) {
        NotificationsEnabledOptions? perms;
        try {
          perms = await ios.checkPermissions();
        } catch (_) {}
        return NotificationPermissionStatus(
          notificationsEnabled:
              perms == null ? null : (perms.isEnabled && perms.isAlertEnabled),
          exactAlarmsEnabled: null,
          iosAlertsEnabled: perms?.isAlertEnabled,
          iosSoundsEnabled: perms?.isSoundEnabled,
          iosProvisionalOnly:
              perms == null
                  ? null
                  : (!perms.isEnabled && perms.isProvisionalEnabled),
        );
      }
    } catch (_) {}
    return const NotificationPermissionStatus();
  }

  static Future<void> requestExactAlarmsOnly(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    try {
      final android =
          plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (android != null) {
        await android.requestExactAlarmsPermission();
      }
    } catch (_) {}
  }

  static Future<bool> openFullScreenIntentSettings(
    MethodChannel platformChannel,
  ) async {
    try {
      final opened = await platformChannel.invokeMethod<bool>(
        'openFullScreenIntentSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openSystemNotificationSettings(
    MethodChannel platformChannel,
  ) async {
    try {
      final opened = await platformChannel.invokeMethod<bool>(
        'openNotificationSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }
}
