// Gene - Dec, 26, 2026: per-recipe pour-over dial-in log model and taste direction hints
import 'package:hive_ce/hive.dart';
import 'package:uuid/uuid.dart';

import 'brew_recipe.dart';

part 'brew_log_entry.g.dart';

@HiveType(typeId: 13)
enum BrewTasteDirection {
  @HiveField(0)
  underExtracted(
    'Sour / Thin',
    'Try grinding slightly finer or pouring hotter next brew',
  ),
  @HiveField(1)
  balanced('Balanced', 'Dialed in: keep this grind and ratio'),
  @HiveField(2)
  overExtracted(
    'Bitter / Dry',
    'Try grinding slightly coarser or shortening drawdown',
  );

  const BrewTasteDirection(this.displayName, this.dialInHint);

  final String displayName;
  final String dialInHint;

  static BrewTasteDirection fromString(String? value) =>
      BrewTasteDirection.values.firstWhere(
        (dir) => dir.name == value,
        orElse: () => BrewTasteDirection.balanced,
      );
}

@HiveType(typeId: 12)
class BrewLogEntry extends HiveObject {
  BrewLogEntry({
    String? id,
    required this.recipeId,
    required this.recipeName,
    required this.method,
    DateTime? brewedAt,
    required this.doseGrams,
    required this.ratio,
    required this.waterGrams,
    required this.actualSeconds,
    required this.targetSeconds,
    this.grindSetting,
    this.waterTempC,
    this.beanName,
    int rating = 4,
    this.tasteDirection = BrewTasteDirection.balanced,
    this.notes,
  }) : id = id ?? const Uuid().v4(),
       brewedAt = brewedAt ?? DateTime.now(),
       rating = rating.clamp(1, 5);

  factory BrewLogEntry.fromJson(Map<String, dynamic> json) => BrewLogEntry(
    id: json['id'] as String?,
    recipeId: json['recipeId'] as String? ?? '',
    recipeName: json['recipeName'] as String? ?? 'Brew',
    method: BrewMethod.fromString(json['method'] as String?),
    brewedAt: DateTime.tryParse(json['brewedAt'] as String? ?? ''),
    doseGrams: (json['doseGrams'] as num?)?.toDouble() ?? 18,
    ratio: (json['ratio'] as num?)?.toDouble() ?? 16,
    waterGrams: (json['waterGrams'] as num?)?.toInt() ?? 288,
    actualSeconds: (json['actualSeconds'] as num?)?.toInt() ?? 180,
    targetSeconds: (json['targetSeconds'] as num?)?.toInt() ?? 180,
    grindSetting: json['grindSetting'] as String?,
    waterTempC: (json['waterTempC'] as num?)?.toDouble(),
    beanName: json['beanName'] as String?,
    rating: (json['rating'] as num?)?.toInt() ?? 4,
    tasteDirection: BrewTasteDirection.fromString(
      json['tasteDirection'] as String?,
    ),
    notes: json['notes'] as String?,
  );

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String recipeId;

  @HiveField(2)
  final String recipeName;

  @HiveField(3)
  final BrewMethod method;

  @HiveField(4)
  final DateTime brewedAt;

  @HiveField(5)
  final double doseGrams;

  @HiveField(6)
  final double ratio;

  @HiveField(7)
  final int waterGrams;

  @HiveField(8)
  final int actualSeconds;

  @HiveField(9)
  final int targetSeconds;

  @HiveField(10)
  final String? grindSetting;

  @HiveField(11)
  final double? waterTempC;

  @HiveField(12)
  final String? beanName;

  @HiveField(13)
  final int rating;

  @HiveField(14)
  final BrewTasteDirection tasteDirection;

  @HiveField(15)
  final String? notes;

  Map<String, dynamic> toJson() => {
    'id': id,
    'recipeId': recipeId,
    'recipeName': recipeName,
    'method': method.name,
    'brewedAt': brewedAt.toIso8601String(),
    'doseGrams': doseGrams,
    'ratio': ratio,
    'waterGrams': waterGrams,
    'actualSeconds': actualSeconds,
    'targetSeconds': targetSeconds,
    'grindSetting': grindSetting,
    'waterTempC': waterTempC,
    'beanName': beanName,
    'rating': rating,
    'tasteDirection': tasteDirection.name,
    'notes': notes,
  };
}
