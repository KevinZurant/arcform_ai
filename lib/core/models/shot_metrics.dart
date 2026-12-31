/// Shooting rhythm classification derived from Set-to-Release tempo.
enum ShotStyle {
  oneMotion,
  twoMotion,
  unknown;

  static ShotStyle fromApiValue(String? value) {
    switch (value) {
      case 'oneMotion':
        return ShotStyle.oneMotion;
      case 'twoMotion':
        return ShotStyle.twoMotion;
      default:
        return ShotStyle.unknown;
    }
  }
}

/// Core biomechanical metrics extracted from an offline shooting sequence.
class ShotMetrics {
  final int setPointIndex;
  final int releaseIndex;
  final int followThroughIndex;

  /// Elbow angle at the Set Point (ideal: 80°–110°).
  final double setElbowAngle;

  /// Elbow extension angle at Release (ideal: 155°–178°).
  final double releaseExtensionAngle;

  /// Knee bend angle at Gather/Set Point (ideal: 115°–145°). Nullable if legs are out of frame.
  final double? kneeBendAngle;

  /// Torso lean angle from vertical at Release (ideal: 0°–12°). Nullable if hip is not visible.
  final double? torsoLeanAngle;

  /// Elapsed milliseconds between Set Point and Release.
  final int releaseTempoMs;

  /// Wrist elevation above the shoulder normalized by median torso length.
  /// Nullable for legacy records or clips lacking visible upper-body landmarks.
  final double? releaseHeightRatio;

  /// Weighted biomechanical score in `[0, 100]`.
  final int formScore;

  /// Classified shooting rhythm.
  final ShotStyle shotStyle;

  const ShotMetrics({
    required this.setPointIndex,
    required this.releaseIndex,
    required this.followThroughIndex,
    required this.setElbowAngle,
    required this.releaseExtensionAngle,
    required this.kneeBendAngle,
    required this.torsoLeanAngle,
    required this.releaseTempoMs,
    this.releaseHeightRatio,
    required this.formScore,
    required this.shotStyle,
  });

  Map<String, dynamic> toJson() => {
        'setPointIndex': setPointIndex,
        'releaseIndex': releaseIndex,
        'followThroughIndex': followThroughIndex,
        'setElbowAngle': setElbowAngle,
        'releaseExtensionAngle': releaseExtensionAngle,
        'kneeBendAngle': kneeBendAngle,
        'torsoLeanAngle': torsoLeanAngle,
        'releaseTempoMs': releaseTempoMs,
        'releaseHeightRatio': releaseHeightRatio,
        'formScore': formScore,
        'shotStyle': shotStyle.name,
      };

  factory ShotMetrics.fromJson(Map<String, dynamic> json) {
    return ShotMetrics(
      setPointIndex: (json['setPointIndex'] as num).toInt(),
      releaseIndex: (json['releaseIndex'] as num).toInt(),
      followThroughIndex: (json['followThroughIndex'] as num).toInt(),
      setElbowAngle: (json['setElbowAngle'] as num).toDouble(),
      releaseExtensionAngle: (json['releaseExtensionAngle'] as num).toDouble(),
      kneeBendAngle: (json['kneeBendAngle'] as num?)?.toDouble(),
      torsoLeanAngle: (json['torsoLeanAngle'] as num?)?.toDouble(),
      releaseTempoMs: (json['releaseTempoMs'] as num).toInt(),
      releaseHeightRatio: (json['releaseHeightRatio'] as num?)?.toDouble(),
      formScore: (json['formScore'] as num).toInt(),
      shotStyle: ShotStyle.fromApiValue(json['shotStyle'] as String?),
    );
  }
}
