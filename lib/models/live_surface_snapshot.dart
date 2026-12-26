// Gene - Dec, 26, 2026: immutable live timer snapshot and quick-action catalog models for OS live surfaces
class LiveSurfaceSnapshot {
  const LiveSurfaceSnapshot({
    required this.sessionType,
    required this.sessionId,
    required this.title,
    required this.subtitle,
    required this.endsAtEpochMs,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.isPaused,
    required this.accentHex,
    required this.supportsExtend,
  });

  factory LiveSurfaceSnapshot.fromMap(Map<Object?, Object?> raw) {
    final map = Map<String, dynamic>.from(raw);
    return LiveSurfaceSnapshot(
      sessionType: map['sessionType'] as String? ?? 'activity',
      sessionId: map['sessionId'] as String? ?? '',
      title: map['title'] as String? ?? 'Activity Timer',
      subtitle: map['subtitle'] as String? ?? '',
      endsAtEpochMs: (map['endsAtEpochMs'] as num?)?.toInt(),
      remainingSeconds: (map['remainingSeconds'] as num?)?.toInt() ?? 0,
      totalSeconds: (map['totalSeconds'] as num?)?.toInt() ?? 1,
      isPaused: map['isPaused'] as bool? ?? false,
      accentHex: (map['accentHex'] as num?)?.toInt() ?? 0xFF4A6FFF,
      supportsExtend: map['supportsExtend'] as bool? ?? false,
    );
  }

  final String sessionType;
  final String sessionId;
  final String title;
  final String subtitle;
  final int? endsAtEpochMs;
  final int remainingSeconds;
  final int totalSeconds;
  final bool isPaused;
  final int accentHex;
  final bool supportsExtend;

  Map<String, Object?> toMap() => <String, Object?>{
    'sessionType': sessionType,
    'sessionId': sessionId,
    'title': title,
    'subtitle': subtitle,
    'endsAtEpochMs': endsAtEpochMs,
    'remainingSeconds': remainingSeconds,
    'totalSeconds': totalSeconds,
    'isPaused': isPaused,
    'accentHex': accentHex,
    'supportsExtend': supportsExtend,
  };

  /// Normalizes deadline to whole seconds for dedup comparisons so minor
  /// millisecond jitter never triggers redundant native channel updates.
  LiveSurfaceSnapshot normalizedForComparison() => LiveSurfaceSnapshot(
    sessionType: sessionType,
    sessionId: sessionId,
    title: title,
    subtitle: subtitle,
    endsAtEpochMs:
        endsAtEpochMs == null ? null : (endsAtEpochMs! ~/ 1000) * 1000,
    remainingSeconds: isPaused ? remainingSeconds : 0,
    totalSeconds: totalSeconds,
    isPaused: isPaused,
    accentHex: accentHex,
    supportsExtend: supportsExtend,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveSurfaceSnapshot &&
      other.sessionType == sessionType &&
      other.sessionId == sessionId &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.endsAtEpochMs == endsAtEpochMs &&
      other.remainingSeconds == remainingSeconds &&
      other.totalSeconds == totalSeconds &&
      other.isPaused == isPaused &&
      other.accentHex == accentHex &&
      other.supportsExtend == supportsExtend;

  @override
  int get hashCode => Object.hash(
    sessionType,
    sessionId,
    title,
    subtitle,
    endsAtEpochMs,
    remainingSeconds,
    totalSeconds,
    isPaused,
    accentHex,
    supportsExtend,
  );
}

class QuickActionCatalog {
  const QuickActionCatalog({
    this.topRoutineId,
    this.topRoutineName,
    this.topBrewId,
    this.topBrewName,
  });

  final String? topRoutineId;
  final String? topRoutineName;
  final String? topBrewId;
  final String? topBrewName;

  Map<String, Object?> toMap() => <String, Object?>{
    'topRoutineId': topRoutineId,
    'topRoutineName': topRoutineName,
    'topBrewId': topBrewId,
    'topBrewName': topBrewName,
  };

  @override
  bool operator ==(Object other) =>
      other is QuickActionCatalog &&
      other.topRoutineId == topRoutineId &&
      other.topRoutineName == topRoutineName &&
      other.topBrewId == topBrewId &&
      other.topBrewName == topBrewName;

  @override
  int get hashCode =>
      Object.hash(topRoutineId, topRoutineName, topBrewId, topBrewName);
}
