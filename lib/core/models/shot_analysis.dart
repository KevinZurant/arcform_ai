import '../geometry/pose_point.dart';
import 'ai_coach_report.dart';
import 'shooting_hand.dart';
import 'shot_metrics.dart';

/// Complete persisted record of one analyzed basketball shot.
class ShotAnalysis {
  final String id;
  final DateTime createdAt;
  final String title;
  final String? videoPath;
  final bool isDemo;
  final ShootingHand shootingHand;
  final ShotMetrics metrics;
  final AiCoachReport report;
  final List<PoseFrame> frames;
  final double consistencyScore;

  /// Manual result tag (`true` = made, `false` = missed, `null` = untagged).
  final bool? isMade;

  const ShotAnalysis({
    required this.id,
    required this.createdAt,
    required this.title,
    this.videoPath,
    required this.isDemo,
    required this.shootingHand,
    required this.metrics,
    required this.report,
    required this.frames,
    required this.consistencyScore,
    this.isMade,
  });

  ShotAnalysis copyWith({
    String? title,
    AiCoachReport? report,
    double? consistencyScore,
    bool? isMade,
    bool clearIsMade = false,
  }) {
    return ShotAnalysis(
      id: id,
      createdAt: createdAt,
      title: title ?? this.title,
      videoPath: videoPath,
      isDemo: isDemo,
      shootingHand: shootingHand,
      metrics: metrics,
      report: report ?? this.report,
      frames: frames,
      consistencyScore: consistencyScore ?? this.consistencyScore,
      isMade: clearIsMade ? null : (isMade ?? this.isMade),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'title': title,
        'videoPath': videoPath,
        'isDemo': isDemo,
        'shootingHand': shootingHand.apiValue,
        'metrics': metrics.toJson(),
        'report': report.toJson(),
        'frames': frames.map((f) => f.toJson()).toList(),
        'consistencyScore': consistencyScore,
        'isMade': isMade,
      };

  factory ShotAnalysis.fromJson(Map<String, dynamic> json) {
    return ShotAnalysis(
      id: json['id'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      title: json['title'] as String? ?? 'Shot Analysis',
      videoPath: json['videoPath'] as String?,
      isDemo: json['isDemo'] as bool? ?? false,
      shootingHand: ShootingHand.fromApiValue(json['shootingHand'] as String?),
      metrics: ShotMetrics.fromJson(json['metrics'] as Map<String, dynamic>),
      report: AiCoachReport.fromJson(json['report'] as Map<String, dynamic>),
      frames: (json['frames'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PoseFrame.fromJson)
          .toList(),
      consistencyScore: (json['consistencyScore'] as num?)?.toDouble() ?? 100.0,
      isMade: json['isMade'] as bool?,
    );
  }
}
