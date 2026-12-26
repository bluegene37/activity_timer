// Gene - Dec, 6, 2026: import widgets for nullable custom IconData resolution
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';
import 'package:uuid/uuid.dart';

import 'alarm_sound.dart';
import 'interval_phase.dart';

part 'activity_timer.g.dart';

@HiveType(typeId: 1)
class ActivityTimer extends HiveObject {
  // Gene - Dec, 6, 2026: store optional custom icon key on ActivityTimer
  // ActivityTimer({
  //   String? id,
  //   required this.name,
  //   required this.durationInSeconds,
  //   this.description,
  //   this.alarmSoundName,
  //   this.phase = IntervalPhase.work,
  // }) : id = id ?? const Uuid().v4();
  //
  // // Gene - Nov, 14, 2026: Safely cast JSON numeric duration so deserialization handles Hive/JSON num values cleanly.
  // factory ActivityTimer.fromJson(Map<String, dynamic> json) => ActivityTimer(
  //   id: json['id'] as String?,
  //   name: json['name'] as String? ?? 'Timer',
  //   durationInSeconds: (json['durationInSeconds'] as num?)?.toInt() ?? 30,
  //   description: json['description'] as String?,
  //   alarmSoundName: json['alarmSoundName'] as String?,
  //   phase: IntervalPhase.fromString(json['phase'] as String?),
  // );
  ActivityTimer({
    String? id,
    required this.name,
    required this.durationInSeconds,
    this.description,
    this.alarmSoundName,
    this.phase = IntervalPhase.work,
    this.iconName,
  }) : id = id ?? const Uuid().v4();

  // Gene - Nov, 14, 2026: Safely cast JSON numeric duration so deserialization handles Hive/JSON num values cleanly.
  // factory ActivityTimer.fromJson(Map<String, dynamic> json) => ActivityTimer(
  //   id: json['id'] as String?,
  //   name: json['name'] as String? ?? 'Timer',
  //   durationInSeconds: json['durationInSeconds'] as int? ?? 30,
  //   description: json['description'] as String?,
  //   alarmSoundName: json['alarmSoundName'] as String?,
  //   phase: IntervalPhase.fromString(json['phase'] as String?),
  // );
  factory ActivityTimer.fromJson(Map<String, dynamic> json) => ActivityTimer(
    id: json['id'] as String?,
    name: json['name'] as String? ?? 'Timer',
    durationInSeconds: (json['durationInSeconds'] as num?)?.toInt() ?? 30,
    description: json['description'] as String?,
    alarmSoundName: json['alarmSoundName'] as String?,
    phase: IntervalPhase.fromString(json['phase'] as String?),
    iconName: json['iconName'] as String?,
  );

  @HiveField(0)
  final String id;

  @HiveField(1)
  String name;

  @HiveField(2)
  int durationInSeconds;

  @HiveField(3)
  String? description;

  @HiveField(4)
  String? alarmSoundName;

  @HiveField(5)
  IntervalPhase phase;

  // Gene - Dec, 6, 2026: optional icon key ('none' hides icon, null falls back to phase icon)
  @HiveField(6)
  String? iconName;

  AlarmSound? get alarmSound {
    final name = alarmSoundName;
    return name == null ? null : AlarmSound.fromString(name);
  }

  void setAlarmSound(AlarmSound? sound) {
    alarmSoundName = sound?.name;
  }

  bool get isWork => phase == IntervalPhase.work;
  bool get isRest => phase == IntervalPhase.rest;
  bool get isPrepare => phase == IntervalPhase.prepare;
  bool get isCooldown => phase == IntervalPhase.cooldown;
  // Gene - Dec, 6, 2026: check empty phase and resolve custom/default icon
  bool get isNone => phase == IntervalPhase.none;

  IconData? get resolvedIcon {
    if (iconName == TimerIcons.noneKey) return null;
    if (iconName != null) {
      return TimerIcons.byKey(iconName)?.icon ?? phase.icon;
    }
    return phase.icon;
  }

  String get resolvedIconLabel {
    if (iconName == TimerIcons.noneKey) return 'No Icon';
    if (iconName != null) {
      final match = TimerIcons.byKey(iconName);
      if (match != null) return match.label;
    }
    return phase.icon == null ? 'No Icon' : '${phase.displayName} (Default)';
  }

  // Gene - Dec, 6, 2026: include iconName and clearIconName in copyWith and toJson
  // ActivityTimer copyWith({
  //   String? name,
  //   int? durationInSeconds,
  //   String? description,
  //   String? alarmSoundName,
  //   IntervalPhase? phase,
  // }) => ActivityTimer(
  //   id: id,
  //   name: name ?? this.name,
  //   durationInSeconds: durationInSeconds ?? this.durationInSeconds,
  //   description: description ?? this.description,
  //   alarmSoundName: alarmSoundName ?? this.alarmSoundName,
  //   phase: phase ?? this.phase,
  // );
  //
  // Map<String, dynamic> toJson() => {
  //   'id': id,
  //   'name': name,
  //   'durationInSeconds': durationInSeconds,
  //   'description': description,
  //   'alarmSoundName': alarmSoundName,
  //   'phase': phase.name,
  // };
  ActivityTimer copyWith({
    String? name,
    int? durationInSeconds,
    String? description,
    String? alarmSoundName,
    IntervalPhase? phase,
    String? iconName,
    bool clearIconName = false,
  }) => ActivityTimer(
    id: id,
    name: name ?? this.name,
    durationInSeconds: durationInSeconds ?? this.durationInSeconds,
    description: description ?? this.description,
    alarmSoundName: alarmSoundName ?? this.alarmSoundName,
    phase: phase ?? this.phase,
    iconName: clearIconName ? null : (iconName ?? this.iconName),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'durationInSeconds': durationInSeconds,
    'description': description,
    'alarmSoundName': alarmSoundName,
    'phase': phase.name,
    'iconName': iconName,
  };
}

@HiveType(typeId: 2)
class TimerSequence extends HiveObject {
  // Gene - Dec, 26, 2026: add targetRounds field for finite multi-round routines
  // TimerSequence({
  //   String? id,
  //   required this.name,
  //   required this.timers,
  //   this.defaultLoopEnabled = false,
  //   this.description,
  //   this.category = 'custom',
  //   this.preparationSeconds = 5,
  //   DateTime? createdAt,
  //   DateTime? updatedAt,
  // }) : id = id ?? const Uuid().v4(),
  //      createdAt = createdAt ?? DateTime.now(),
  //      updatedAt = updatedAt ?? DateTime.now();
  // Gene - Dec, 26, 2026: add isFavorite flag on TimerSequence for pinning and quick actions
  // TimerSequence({
  //   String? id,
  //   required this.name,
  //   required this.timers,
  //   this.defaultLoopEnabled = false,
  //   this.description,
  //   this.category = 'custom',
  //   this.preparationSeconds = 5,
  //   int targetRounds = 1,
  //   DateTime? createdAt,
  //   DateTime? updatedAt,
  // }) : id = id ?? const Uuid().v4(),
  //      targetRounds = targetRounds < 1 ? 1 : targetRounds,
  //      createdAt = createdAt ?? DateTime.now(),
  //      updatedAt = updatedAt ?? DateTime.now();
  TimerSequence({
    String? id,
    required this.name,
    required this.timers,
    this.defaultLoopEnabled = false,
    this.description,
    this.category = 'custom',
    this.preparationSeconds = 5,
    int targetRounds = 1,
    this.isFavorite = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = id ?? const Uuid().v4(),
       targetRounds = targetRounds < 1 ? 1 : targetRounds,
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  // Gene - Nov, 14, 2026: Normalize untyped nested Hive maps via Map<String, dynamic>.from and guard numeric fields so cold-start session restoration does not throw _TypeError.
  // factory TimerSequence.fromJson(Map<String, dynamic> json) => TimerSequence(
  //   id: json['id'] as String?,
  //   name: json['name'] as String? ?? 'Routine',
  //   description: json['description'] as String?,
  //   defaultLoopEnabled: json['defaultLoopEnabled'] as bool? ?? false,
  //   category: json['category'] as String? ?? 'custom',
  //   preparationSeconds: json['preparationSeconds'] as int? ?? 5,
  //   createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
  //   updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
  //   timers: [
  //     for (final timer in json['timers'] as List<dynamic>? ?? const [])
  //       ActivityTimer.fromJson(timer as Map<String, dynamic>),
  //   ],
  // );
  factory TimerSequence.fromJson(Map<String, dynamic> json) => TimerSequence(
    id: json['id'] as String?,
    name: json['name'] as String? ?? 'Routine',
    description: json['description'] as String?,
    defaultLoopEnabled: json['defaultLoopEnabled'] as bool? ?? false,
    category: json['category'] as String? ?? 'custom',
    preparationSeconds: (json['preparationSeconds'] as num?)?.toInt() ?? 5,
    targetRounds: (json['targetRounds'] as num?)?.toInt() ?? 1,
    isFavorite: json['isFavorite'] as bool? ?? false,
    createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    timers: [
      for (final timer in json['timers'] as List<dynamic>? ?? const [])
        if (timer is Map)
          ActivityTimer.fromJson(Map<String, dynamic>.from(timer)),
    ],
  );

  @HiveField(0)
  final String id;

  @HiveField(1)
  String name;

  @HiveField(2)
  List<ActivityTimer> timers;

  @HiveField(3)
  bool defaultLoopEnabled;

  @HiveField(4)
  DateTime createdAt;

  @HiveField(5)
  DateTime updatedAt;

  @HiveField(6)
  String? description;

  @HiveField(7)
  String category; // 'fitness', 'work', 'custom'

  @HiveField(8)
  int preparationSeconds; // 0, 3, 5, 10 seconds lead-in

  // Gene - Dec, 26, 2026: Hive field 9 for finite round count (1 = single pass, 2..99 = finite rounds)
  @HiveField(9)
  int targetRounds;

  // Gene - Dec, 26, 2026: Hive field 10 for pinning favorite routines
  @HiveField(10)
  bool isFavorite;

  /// Combined length of every step, ignoring loops and the lead-in.
  int get totalDuration =>
      timers.fold(0, (sum, timer) => sum + timer.durationInSeconds);

  int get effectiveRounds => targetRounds < 1 ? 1 : targetRounds;

  bool get hasFiniteRounds => !defaultLoopEnabled && effectiveRounds > 1;

  int get totalDurationWithRounds =>
      hasFiniteRounds ? totalDuration * effectiveRounds : totalDuration;

  TimerSequence copyWith({
    String? name,
    List<ActivityTimer>? timers,
    bool? defaultLoopEnabled,
    String? description,
    String? category,
    int? preparationSeconds,
    int? targetRounds,
    bool? isFavorite,
  }) => TimerSequence(
    id: id,
    name: name ?? this.name,
    timers: timers ?? [for (final timer in this.timers) timer.copyWith()],
    defaultLoopEnabled: defaultLoopEnabled ?? this.defaultLoopEnabled,
    description: description ?? this.description,
    category: category ?? this.category,
    preparationSeconds: preparationSeconds ?? this.preparationSeconds,
    targetRounds: targetRounds ?? this.targetRounds,
    isFavorite: isFavorite ?? this.isFavorite,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'defaultLoopEnabled': defaultLoopEnabled,
    'category': category,
    'preparationSeconds': preparationSeconds,
    'targetRounds': effectiveRounds,
    'isFavorite': isFavorite,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'timers': [for (final timer in timers) timer.toJson()],
  };
}
