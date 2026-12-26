// Gene - Dec, 26, 2026: extracted cross-isolate background notification action port and file journal from alarm_scheduler.dart
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui show IsolateNameServer;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

class JournaledAlarmAction {
  const JournaledAlarmAction({
    required this.payload,
    required this.actionId,
    this.notificationId,
  });

  final String payload;
  final String actionId;
  final int? notificationId;
}

class AlarmActionJournal {
  AlarmActionJournal._();

  static const String bgActionPortName =
      'dev.genexis.activitytimer/bg_notif_actions';
  static const String _journalFileName = 'bg_notification_action.json';
  static ReceivePort? _mainActionPort;
  static Directory? _journalDirOverride;

  static bool get hasRegisteredPort => _mainActionPort != null;

  static void setJournalDirOverride(Directory? dir) {
    _journalDirOverride = dir;
  }

  @visibleForTesting
  static set journalDirOverrideForTesting(Directory? dir) =>
      _journalDirOverride = dir;

  static void resetForTesting() {
    _journalDirOverride = null;
    ui.IsolateNameServer.removePortNameMapping(bgActionPortName);
    _mainActionPort?.close();
    _mainActionPort = null;
  }

  static void registerMainIsolateActionPort(
    Future<void> Function(
      String? payload, {
      String? actionId,
      int? notificationId,
    })
    onAction,
  ) {
    _mainActionPort?.close();
    _mainActionPort = null;
    ui.IsolateNameServer.removePortNameMapping(bgActionPortName);
    final port = ReceivePort();
    _mainActionPort = port;
    ui.IsolateNameServer.registerPortWithName(port.sendPort, bgActionPortName);
    port.listen((dynamic message) async {
      if (message is! Map) {
        return;
      }
      final replyPort = message['replyPort'];
      var handled = false;
      try {
        await onAction(
          message['payload'] as String?,
          actionId: message['actionId'] as String?,
          notificationId: (message['notificationId'] as num?)?.toInt(),
        );
        handled = true;
      } catch (_) {}
      if (replyPort is SendPort) {
        try {
          replyPort.send(handled);
        } catch (_) {}
      }
    });
  }

  static Future<File> _resolveJournalFile() async {
    final dir = _journalDirOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File('${dir.path}/$_journalFileName');
  }

  static Future<void> writeEntry({
    required String payload,
    required String actionId,
    int? notificationId,
    DateTime? timestamp,
  }) async {
    try {
      final file = await _resolveJournalFile();
      final entries = <Map<String, Object?>>[];
      if (file.existsSync()) {
        try {
          final existing = jsonDecode(await file.readAsString());
          if (existing is List) {
            for (final item in existing) {
              if (item is Map) {
                entries.add(Map<String, Object?>.from(item));
              }
            }
          } else if (existing is Map) {
            entries.add(Map<String, Object?>.from(existing));
          }
        } catch (_) {}
      }
      entries.add(<String, Object?>{
        'payload': payload,
        'actionId': actionId,
        'notificationId': notificationId,
        'timestampMs': (timestamp ?? DateTime.now()).millisecondsSinceEpoch,
      });
      if (entries.length > 20) {
        entries.removeRange(0, entries.length - 20);
      }
      final encoded = jsonEncode(entries);
      final tempFile = File('${file.path}.tmp');
      try {
        await tempFile.writeAsString(encoded, flush: true);
        await tempFile.rename(file.path);
      } catch (_) {
        await file.writeAsString(encoded, flush: true);
      }
    } catch (_) {}
  }

  static Future<bool> drainEntries(
    Future<void> Function(JournaledAlarmAction entry) handler,
  ) async {
    try {
      final file = await _resolveJournalFile();
      if (!file.existsSync()) {
        return false;
      }
      final raw = await file.readAsString();
      try {
        await file.delete();
      } catch (_) {}
      final decoded = jsonDecode(raw);
      final entries = <Map<dynamic, dynamic>>[];
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            entries.add(item);
          }
        }
      } else if (decoded is Map) {
        entries.add(decoded);
      } else {
        return false;
      }
      var replayed = false;
      final now = DateTime.now();
      for (final entry in entries) {
        final payload = entry['payload'] as String?;
        final actionId = entry['actionId'] as String?;
        final notificationId = (entry['notificationId'] as num?)?.toInt();
        final timestampMs = (entry['timestampMs'] as num?)?.toInt();
        if (payload == null || actionId == null) {
          continue;
        }
        if (timestampMs != null) {
          final age = now.difference(
            DateTime.fromMillisecondsSinceEpoch(timestampMs),
          );
          if (age > const Duration(hours: 24)) {
            continue;
          }
        }
        await handler(
          JournaledAlarmAction(
            payload: payload,
            actionId: actionId,
            notificationId: notificationId,
          ),
        );
        replayed = true;
      }
      return replayed;
    } catch (_) {
      return false;
    }
  }
}
