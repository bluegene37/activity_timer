import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';

part 'interval_phase.g.dart';

// Gene - Dec, 6, 2026: add empty none phase and custom icon catalog for user-defined steps
// @HiveType(typeId: 7)
// enum IntervalPhase {
//   @HiveField(0)
//   work('Work', Icons.fitness_center, Color(0xFFFF6D00)), // Energetic amber/orange
//   @HiveField(1)
//   rest('Rest', Icons.bedtime_outlined, Color(0xFF00B0FF)), // Calming cyan/blue
//   @HiveField(2)
//   prepare('Prepare', Icons.hourglass_top_outlined, Color(0xFFFFD600)), // Golden yellow
//   @HiveField(3)
//   cooldown('Cool Down', Icons.ac_unit, Color(0xFF00E676)); // Fresh mint green
//
//   const IntervalPhase(this.displayName, this.icon, this.defaultColor);
//
//   final String displayName;
//   final IconData icon;
//   final Color defaultColor;
//
//   static IntervalPhase fromString(String? name) {
//     if (name == null) return IntervalPhase.work;
//     final lowerName = name.toLowerCase();
//     return IntervalPhase.values.firstWhere(
//       (phase) => phase.name.toLowerCase() == lowerName,
//       orElse: () => IntervalPhase.work,
//     );
//   }
// }
@HiveType(typeId: 7)
enum IntervalPhase {
  @HiveField(0)
  work('Work', Icons.fitness_center, Color(0xFFFF6D00)),
  @HiveField(1)
  rest('Rest', Icons.bedtime_outlined, Color(0xFF00B0FF)),
  @HiveField(2)
  prepare('Prepare', Icons.hourglass_top_outlined, Color(0xFFFFD600)),
  @HiveField(3)
  cooldown('Cool Down', Icons.ac_unit, Color(0xFF00E676)),
  @HiveField(4)
  none('None', null, Color(0xFF8E8E93));

  const IntervalPhase(this.displayName, this.icon, this.defaultColor);

  final String displayName;
  final IconData? icon;
  final Color defaultColor;

  bool get isNone => this == IntervalPhase.none;

  // Put None first in the editor so custom steps start blank.
  static const List<IntervalPhase> editorOrder = [
    IntervalPhase.none,
    IntervalPhase.work,
    IntervalPhase.rest,
    IntervalPhase.prepare,
    IntervalPhase.cooldown,
  ];

  static IntervalPhase fromString(String? name) {
    if (name == null) return IntervalPhase.work;
    final lowerName = name.toLowerCase();
    return IntervalPhase.values.firstWhere(
      (phase) => phase.name.toLowerCase() == lowerName,
      orElse: () => IntervalPhase.work,
    );
  }
}

class TimerIconOption {
  const TimerIconOption(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;
}

// Keep all icons as const Material entries so release builds tree-shake fine.
abstract final class TimerIcons {
  static const String noneKey = 'none';

  static const List<TimerIconOption> all = [
    TimerIconOption('bolt', 'Energy', Icons.bolt),
    TimerIconOption('flame', 'Flame', Icons.local_fire_department),
    TimerIconOption('run', 'Run', Icons.directions_run),
    TimerIconOption('walk', 'Walk', Icons.directions_walk),
    TimerIconOption('bike', 'Bike', Icons.directions_bike),
    TimerIconOption('stretch', 'Stretch', Icons.self_improvement),
    TimerIconOption('heart', 'Cardio', Icons.favorite_outline),
    TimerIconOption('water', 'Hydrate', Icons.water_drop_outlined),
    TimerIconOption('breathe', 'Breathe', Icons.air),
    TimerIconOption('coffee', 'Coffee', Icons.coffee_outlined),
    TimerIconOption('cooking', 'Cook', Icons.restaurant_outlined),
    TimerIconOption('book', 'Read', Icons.menu_book_outlined),
    TimerIconOption('study', 'Study', Icons.school_outlined),
    TimerIconOption('laptop', 'Focus', Icons.laptop_mac),
    TimerIconOption('write', 'Write', Icons.edit_outlined),
    TimerIconOption('music', 'Music', Icons.music_note_outlined),
    TimerIconOption('headphones', 'Audio', Icons.headphones_outlined),
    TimerIconOption('meditate', 'Calm', Icons.spa_outlined),
    TimerIconOption('sun', 'Morning', Icons.wb_sunny_outlined),
    TimerIconOption('clean', 'Clean', Icons.cleaning_services_outlined),
    TimerIconOption('health', 'Health', Icons.medical_services_outlined),
    TimerIconOption('star', 'Star', Icons.star_outline),
    TimerIconOption('flag', 'Goal', Icons.flag_outlined),
    TimerIconOption('check', 'Done', Icons.check_circle_outline),
    TimerIconOption('bell', 'Alert', Icons.notifications_none),
    TimerIconOption('timer', 'Timer', Icons.timer_outlined),
    TimerIconOption('fitness', 'Work', Icons.fitness_center),
    TimerIconOption('rest', 'Rest', Icons.bedtime_outlined),
    TimerIconOption('prepare', 'Prepare', Icons.hourglass_top_outlined),
    TimerIconOption('cooldown', 'Cool Down', Icons.ac_unit),
  ];

  static TimerIconOption? byKey(String? key) {
    if (key == null || key == noneKey) return null;
    for (final option in all) {
      if (option.key == key) return option;
    }
    return null;
  }
}
