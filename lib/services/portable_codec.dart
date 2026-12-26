// Gene - Dec, 26, 2026: versioned JSON and gzip deep-link codec for offline backup and cross-mode sharing
import 'dart:convert';
import 'dart:io';

import '../models/activity_timer.dart';
import '../models/brew_log_entry.dart';
import '../models/brew_recipe.dart';
import '../models/interval_timer.dart';
import '../models/session_history.dart';
import '../utils/time_format.dart';
import 'database_service.dart';

class PortableFormatException implements FormatException {
  const PortableFormatException(this.message);

  @override
  final String message;

  @override
  int? get offset => null;

  @override
  Object? get source => null;

  @override
  String toString() => message;
}

enum PortableItemKind {
  routine('Routine'),
  brew('Coffee Brew'),
  interval('Interval Alert');

  const PortableItemKind(this.displayName);

  final String displayName;
}

class PortableItem {
  const PortableItem._({
    required this.kind,
    this.routine,
    this.brew,
    this.interval,
  });

  factory PortableItem.routine(TimerSequence sequence) =>
      PortableItem._(kind: PortableItemKind.routine, routine: sequence);

  factory PortableItem.brew(BrewRecipe recipe) =>
      PortableItem._(kind: PortableItemKind.brew, brew: recipe);

  factory PortableItem.interval(IntervalTimer timer) =>
      PortableItem._(kind: PortableItemKind.interval, interval: timer);

  final PortableItemKind kind;
  final TimerSequence? routine;
  final BrewRecipe? brew;
  final IntervalTimer? interval;

  String get title => switch (kind) {
    PortableItemKind.routine => routine!.name,
    PortableItemKind.brew => brew!.name,
    PortableItemKind.interval => interval!.name,
  };

  String get summary => switch (kind) {
    PortableItemKind.routine =>
      '${routine!.timers.length} steps · '
          '${TimeFormat.compact(routine!.totalDurationWithRounds)}'
          '${routine!.hasFiniteRounds ? ' (${routine!.effectiveRounds} rounds)' : ''}',
    PortableItemKind.brew =>
      '${brew!.method.displayName} · ${brew!.doseGrams.toStringAsFixed(brew!.doseGrams.truncateToDouble() == brew!.doseGrams ? 0 : 1)}g -> ${brew!.totalWaterGrams}g · '
          '${TimeFormat.compact(brew!.totalSeconds)}',
    PortableItemKind.interval =>
      '${interval!.shortIntervalString} · ${interval!.recurrenceLabel}',
  };

  Map<String, dynamic> toItemJson() => switch (kind) {
    PortableItemKind.routine => routine!.toJson(),
    PortableItemKind.brew => brew!.toJson(),
    PortableItemKind.interval => interval!.toJson(),
  };
}

class BackupBundle {
  const BackupBundle({
    required this.exportedAt,
    required this.sequences,
    required this.brewRecipes,
    required this.brewLogs,
    required this.intervalTimers,
    required this.sessionHistory,
    this.settings,
  });

  final DateTime exportedAt;
  final List<TimerSequence> sequences;
  final List<BrewRecipe> brewRecipes;
  final List<BrewLogEntry> brewLogs;
  final List<IntervalTimer> intervalTimers;
  final List<SessionHistory> sessionHistory;
  final Map<String, dynamic>? settings;

  int get totalRecords =>
      sequences.length +
      brewRecipes.length +
      brewLogs.length +
      intervalTimers.length +
      sessionHistory.length;
}

class PortableCodec {
  PortableCodec._();

  static const int currentSchemaVersion = 1;
  static const String appId = 'activity_timer';
  static const int maxDecodedPayloadBytes = 256 * 1024;
  static const String deepLinkScheme = 'activitytimer';
  static const String deepLinkImportHost = 'import';

  static String encodeFullBackup(BackupBundle bundle, {bool pretty = true}) {
    final map = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'app': appId,
      'kind': 'full_backup',
      'exportedAt': bundle.exportedAt.toUtc().toIso8601String(),
      'data': {
        'sequences': [for (final s in bundle.sequences) s.toJson()],
        'brewRecipes': [for (final b in bundle.brewRecipes) b.toJson()],
        'brewLogs': [for (final l in bundle.brewLogs) l.toJson()],
        'intervalTimers': [for (final i in bundle.intervalTimers) i.toJson()],
        'sessionHistory': [for (final h in bundle.sessionHistory) h.toJson()],
        if (bundle.settings != null) 'settings': bundle.settings,
      },
    };
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(map)
        : jsonEncode(map);
  }

  static BackupBundle decodeFullBackup(String rawJson) {
    final decoded = _decodeJsonMap(rawJson);
    _validateSchemaHeader(decoded, expectedKind: 'full_backup');

    final rawData = decoded['data'];
    if (rawData is! Map) {
      throw const PortableFormatException(
        'Backup file is missing its data section.',
      );
    }
    final data = Map<String, dynamic>.from(rawData);

    final sequences = <TimerSequence>[];
    for (final entry in _asMapList(data['sequences'])) {
      sequences.add(_parseAndValidateRoutine(entry));
    }

    final brewRecipes = <BrewRecipe>[];
    for (final entry in _asMapList(data['brewRecipes'])) {
      brewRecipes.add(_parseAndValidateBrew(entry));
    }

    final brewLogs = <BrewLogEntry>[];
    for (final entry in _asMapList(data['brewLogs'])) {
      brewLogs.add(BrewLogEntry.fromJson(entry));
    }

    final intervalTimers = <IntervalTimer>[];
    for (final entry in _asMapList(data['intervalTimers'])) {
      intervalTimers.add(_parseAndValidateInterval(entry));
    }

    final sessionHistory = <SessionHistory>[];
    for (final entry in _asMapList(data['sessionHistory'])) {
      sessionHistory.add(SessionHistory.fromJson(entry));
    }

    final rawSettings = data['settings'];
    final settings =
        rawSettings is Map ? Map<String, dynamic>.from(rawSettings) : null;

    final exportedAt =
        DateTime.tryParse(decoded['exportedAt'] as String? ?? '') ??
        DateTime.now();

    return BackupBundle(
      exportedAt: exportedAt,
      sequences: sequences,
      brewRecipes: brewRecipes,
      brewLogs: brewLogs,
      intervalTimers: intervalTimers,
      sessionHistory: sessionHistory,
      settings: settings,
    );
  }

  static String encodeSharedItem(PortableItem item, {bool pretty = true}) {
    final map = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'app': appId,
      'kind': item.kind.name,
      'item': item.toItemJson(),
    };
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(map)
        : jsonEncode(map);
  }

  /// Compresses [item] into an offline `activitytimer://import?d=...` deep link
  /// suitable for QR codes or text sharing.
  static String encodeDeepLink(PortableItem item) {
    final compactJson = encodeSharedItem(item, pretty: false);
    final compressed = gzip.encode(utf8.encode(compactJson));
    final token = base64UrlEncode(compressed).replaceAll('=', '');
    return '$deepLinkScheme://$deepLinkImportHost?d=$token';
  }

  static PortableItem decodeDeepLinkPayload(String rawToken) {
    final trimmed = rawToken.trim();
    if (trimmed.isEmpty) {
      throw const PortableFormatException('Import link payload is empty.');
    }

    final List<int> compressed;
    try {
      compressed = base64Url.decode(base64Url.normalize(trimmed));
    } catch (_) {
      throw const PortableFormatException(
        'Import link contains invalid encoded data.',
      );
    }

    final List<int> plainBytes;
    try {
      plainBytes = _boundedGzipDecode(compressed, maxDecodedPayloadBytes);
    } on PortableFormatException {
      rethrow;
    } catch (_) {
      throw const PortableFormatException(
        'Could not decompress the shared link data.',
      );
    }

    final String jsonText;
    try {
      jsonText = utf8.decode(plainBytes);
    } catch (_) {
      throw const PortableFormatException(
        'Shared link payload is not valid UTF-8 text.',
      );
    }
    return decodeSharedItem(jsonText);
  }

  /// Decodes a shared item from either an `activitytimer://import?d=...` link,
  /// a versioned envelope JSON, or legacy raw v1.0.x item JSON.
  static PortableItem decodeSharedItem(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const PortableFormatException('Paste JSON or a share link first.');
    }

    if (trimmed.startsWith('$deepLinkScheme://')) {
      final uri = Uri.tryParse(trimmed);
      final token = uri?.queryParameters['d'];
      if (uri == null ||
          uri.host.toLowerCase() != deepLinkImportHost ||
          token == null ||
          token.isEmpty) {
        throw const PortableFormatException(
          'Unrecognized activitytimer:// import link.',
        );
      }
      return decodeDeepLinkPayload(token);
    }

    final map = _decodeJsonMap(trimmed);

    // Versioned envelope path
    if (map.containsKey('kind') && map.containsKey('item')) {
      _validateSchemaHeader(map);
      final rawKind = map['kind'];
      final rawItem = map['item'];
      if (rawKind is! String || rawItem is! Map) {
        throw const PortableFormatException(
          'Shared JSON envelope is missing item data.',
        );
      }
      final itemMap = Map<String, dynamic>.from(rawItem);
      return switch (rawKind) {
        'routine' => PortableItem.routine(_parseAndValidateRoutine(itemMap)),
        'brew' => PortableItem.brew(_parseAndValidateBrew(itemMap)),
        'interval' => PortableItem.interval(_parseAndValidateInterval(itemMap)),
        _ =>
          throw PortableFormatException(
            'Unsupported shared item type: $rawKind',
          ),
      };
    }

    // Reject full backups when the user uses the single-item importer
    if (map['kind'] == 'full_backup') {
      throw const PortableFormatException(
        'This is a full app backup. Restore it from Settings -> Backup & Restore.',
      );
    }

    // Legacy raw JSON compatibility (v1.0.x routines + raw brew/interval JSON)
    if (map['timers'] is List) {
      return PortableItem.routine(_parseAndValidateRoutine(map));
    }
    if (map['steps'] is List && map.containsKey('doseGrams')) {
      return PortableItem.brew(_parseAndValidateBrew(map));
    }
    if (map.containsKey('intervalValue') && map.containsKey('startTime')) {
      return PortableItem.interval(_parseAndValidateInterval(map));
    }

    throw const PortableFormatException(
      'Unrecognized JSON format. Expected a routine, brew recipe, or interval timer.',
    );
  }

  static Map<String, dynamic> _decodeJsonMap(String rawJson) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const PortableFormatException('Invalid JSON syntax.');
    }
    if (decoded is! Map) {
      throw const PortableFormatException('JSON root must be an object.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  static void _validateSchemaHeader(
    Map<String, dynamic> map, {
    String? expectedKind,
  }) {
    final version = (map['schemaVersion'] as num?)?.toInt();
    if (version == null || version < 1 || version > currentSchemaVersion) {
      throw PortableFormatException(
        'Unsupported backup schema version ($version). Update the app to import this file.',
      );
    }
    if (expectedKind != null && map['kind'] != expectedKind) {
      throw PortableFormatException(
        'Expected a $expectedKind file, but found "${map['kind']}".',
      );
    }
  }

  static List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw const PortableFormatException(
        'Expected a list inside the backup data section.',
      );
    }
    final items = <Map<String, dynamic>>[];
    for (final entry in raw) {
      if (entry is Map) {
        items.add(Map<String, dynamic>.from(entry));
      }
    }
    return items;
  }

  static TimerSequence _parseAndValidateRoutine(Map<String, dynamic> map) {
    final seq = TimerSequence.fromJson(map);
    if (seq.name.trim().isEmpty) {
      throw const PortableFormatException('Routine name cannot be empty.');
    }
    if (seq.preparationSeconds < 0) {
      throw const PortableFormatException(
        'Routine preparation time cannot be negative.',
      );
    }
    if (seq.timers.isEmpty) {
      throw const PortableFormatException(
        'Routine must contain at least one timer step.',
      );
    }
    if (seq.timers.any((t) => t.durationInSeconds <= 0)) {
      throw const PortableFormatException(
        'Every routine step must last at least 1 second.',
      );
    }
    DatabaseService.sanitizeSequenceTimers(seq);
    return seq;
  }

  static BrewRecipe _parseAndValidateBrew(Map<String, dynamic> map) {
    final recipe = BrewRecipe.fromJson(map);
    final errors = recipe.validationErrors();
    if (errors.isNotEmpty) {
      throw PortableFormatException(errors.first);
    }
    return recipe;
  }

  static IntervalTimer _parseAndValidateInterval(Map<String, dynamic> map) {
    final timer = IntervalTimer.fromJson(map);
    if (timer.name.trim().isEmpty) {
      throw const PortableFormatException(
        'Interval timer name cannot be empty.',
      );
    }
    if (timer.intervalValue <= 0) {
      throw const PortableFormatException(
        'Interval value must be greater than 0.',
      );
    }
    return timer;
  }

  static List<int> _boundedGzipDecode(List<int> compressed, int maxBytes) {
    final output = <int>[];
    final sink = ByteConversionSink.withCallback((_) {});
    final decoderSink = gzip.decoder.startChunkedConversion(
      _BoundedByteSink(output, maxBytes),
    );
    try {
      decoderSink.add(compressed);
      decoderSink.close();
    } finally {
      sink.close();
    }
    return output;
  }
}

class _BoundedByteSink implements Sink<List<int>> {
  _BoundedByteSink(this._buffer, this._maxBytes);

  final List<int> _buffer;
  final int _maxBytes;

  @override
  void add(List<int> data) {
    if (_buffer.length + data.length > _maxBytes) {
      throw const PortableFormatException(
        'Shared payload exceeds maximum allowed size.',
      );
    }
    _buffer.addAll(data);
  }

  @override
  void close() {}
}
