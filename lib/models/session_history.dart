import 'package:hive_ce/hive.dart';
import 'package:uuid/uuid.dart';

part 'session_history.g.dart';

@HiveType(typeId: 6)
class SessionHistory extends HiveObject {
  SessionHistory({
    String? id,
    required this.title,
    DateTime? completedAt,
    required this.totalDurationInSeconds,
    this.itemCount = 1,
    this.loopCount = 0,
    this.sessionType = 'activity',
    this.category = 'custom',
  }) : id = id ?? const Uuid().v4(),
       completedAt = completedAt ?? DateTime.now();

  // Gene - Dec, 26, 2026: JSON serialization for offline full-app backup and restore
  factory SessionHistory.fromJson(Map<String, dynamic> json) => SessionHistory(
    id: json['id'] as String?,
    title: json['title'] as String? ?? 'Session',
    completedAt: DateTime.tryParse(json['completedAt'] as String? ?? ''),
    totalDurationInSeconds:
        ((json['totalDurationInSeconds'] as num?)?.toInt() ?? 0).clamp(
          0,
          1 << 30,
        ),
    itemCount: ((json['itemCount'] as num?)?.toInt() ?? 1).clamp(1, 10000),
    loopCount: ((json['loopCount'] as num?)?.toInt() ?? 0).clamp(0, 10000),
    sessionType: json['sessionType'] as String? ?? 'activity',
    category: json['category'] as String? ?? 'custom',
  );

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String title;

  @HiveField(2)
  final DateTime completedAt;

  @HiveField(3)
  final int totalDurationInSeconds;

  @HiveField(4)
  final int itemCount;

  @HiveField(5)
  final int loopCount;

  @HiveField(6)
  final String sessionType; // 'activity' or 'interval'

  @HiveField(7)
  final String category; // 'fitness', 'work', 'custom'

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'completedAt': completedAt.toIso8601String(),
    'totalDurationInSeconds': totalDurationInSeconds,
    'itemCount': itemCount,
    'loopCount': loopCount,
    'sessionType': sessionType,
    'category': category,
  };
}
