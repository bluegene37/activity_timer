// Gene - Dec, 26, 2026: extracted alarm model types and scheduler interface from alarm_scheduler.dart
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../models/alarm_sound.dart';

@immutable
class ScheduledAlarm {
  const ScheduledAlarm({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.sound,
    this.isCompletion = false,
    this.payload,
    this.muted = false,
    this.matchDateTimeComponents,
  });

  /// Stable within a session; ids are reused across reschedules so a stale
  /// notification is always replaced rather than duplicated.
  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// The routine's chosen cue. Null falls back to the system default.
  final AlarmSound? sound;

  /// The end of the whole session, which uses the dedicated completion cue.
  final bool isCompletion;

  /// Route/session payload used when the notification is tapped.
  final String? payload;

  /// Per-session mute override so muting one timer does not silence others.
  final bool muted;

  /// Optional OS repeating pattern for recurring alerts.
  final DateTimeComponents? matchDateTimeComponents;

  @override
  bool operator ==(Object other) =>
      other is ScheduledAlarm &&
      other.id == id &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.sound == sound &&
      other.isCompletion == isCompletion &&
      other.payload == payload &&
      other.muted == muted &&
      other.matchDateTimeComponents == matchDateTimeComponents;

  @override
  int get hashCode => Object.hash(
    id,
    at,
    title,
    body,
    sound,
    isCompletion,
    payload,
    muted,
    matchDateTimeComponents,
  );

  @override
  String toString() =>
      'ScheduledAlarm($id, $at, $title, payload: $payload, muted: $muted)';
}

/// Raises alarms while the app is backgrounded or the screen is locked.
abstract interface class AlarmScheduler {
  /// Asks for permission if needed. Returns false when alarms cannot be
  /// raised in the background; callers carry on regardless.
  Future<bool> ensurePermission();

  /// Replaces every pending alarm for this session with [alarms].
  Future<void> schedule(List<ScheduledAlarm> alarms);

  /// Drops every pending alarm (paused, finished, or abandoned session).
  Future<void> cancelAll();
}

@immutable
class NotificationPermissionStatus {
  const NotificationPermissionStatus({
    this.notificationsEnabled,
    this.exactAlarmsEnabled,
    this.iosAlertsEnabled,
    this.iosSoundsEnabled,
    this.iosProvisionalOnly,
    this.fullScreenIntentEnabled,
  });

  final bool? notificationsEnabled;
  final bool? exactAlarmsEnabled;
  final bool? iosAlertsEnabled;
  final bool? iosSoundsEnabled;
  final bool? iosProvisionalOnly;
  final bool? fullScreenIntentEnabled;

  bool get needsAttention =>
      notificationsEnabled == false ||
      exactAlarmsEnabled == false ||
      iosAlertsEnabled == false ||
      iosSoundsEnabled == false ||
      iosProvisionalOnly == true;
}

/// Used when a session should not touch the OS at all (tests or unsupported hosts).
class NoopAlarmScheduler implements AlarmScheduler {
  @override
  Future<bool> ensurePermission() async => false;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {}

  @override
  Future<void> cancelAll() async {}
}
