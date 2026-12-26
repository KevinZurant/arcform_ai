import 'dart:math';

import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'geometry_math.dart';
import 'pose_point.dart';

/// Offline full-sequence phase detector that identifies Set Point, Release,
/// and Follow-Through across an entire video's pose frames.
///
/// Unlike a real-time FSM, having the full sequence lets us pick exact local
/// extrema (deepest elbow load prior to peak high-release extension).
class ShotPhaseDetector {
  static const double _visibilityThreshold = 0.5;
  static const double _setMaxElbowAngle = 125.0;
  static const double _releaseMinElbowAngle = 135.0;
  static const int _oneMotionMaxTempoMs = 420;

  /// Analyzes [frames] for the given [hand]. Returns `null` if no valid shot
  /// motion is detected or too few frames have visible upper-body landmarks.
  static ShotMetrics? analyzeSequence(
    List<PoseFrame> frames,
    ShootingHand hand,
  ) {
    if (frames.length < 4) return null;

    final isRight = hand == ShootingHand.right;
    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;
    final elbowId =
        isRight ? PoseLandmarkId.rightElbow : PoseLandmarkId.leftElbow;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final hipId = isRight ? PoseLandmarkId.rightHip : PoseLandmarkId.leftHip;
    final kneeId = isRight ? PoseLandmarkId.rightKnee : PoseLandmarkId.leftKnee;
    final ankleId =
        isRight ? PoseLandmarkId.rightAnkle : PoseLandmarkId.leftAnkle;

    final samples = <_FrameSample>[];
    for (var i = 0; i < frames.length; i++) {
      final frame = frames[i];
      final shoulder = frame[shoulderId];
      final elbow = frame[elbowId];
      final wrist = frame[wristId];

      if (!GeometryMath.isVisible(shoulder, threshold: _visibilityThreshold) ||
          !GeometryMath.isVisible(elbow, threshold: _visibilityThreshold) ||
          !GeometryMath.isVisible(wrist, threshold: _visibilityThreshold)) {
        continue;
      }

      final elbowAngle = GeometryMath.calculateAngle2D(shoulder!, elbow!, wrist!);
      // Positive when wrist is above shoulder (smaller Y in image coordinates).
      final wristElevation = shoulder.y - wrist.y;

      double? kneeAngle;
      final hip = frame[hipId];
      final knee = frame[kneeId];
      final ankle = frame[ankleId];
      if (GeometryMath.isVisible(hip, threshold: _visibilityThreshold) &&
          GeometryMath.isVisible(knee, threshold: _visibilityThreshold) &&
          GeometryMath.isVisible(ankle, threshold: _visibilityThreshold)) {
        kneeAngle = GeometryMath.calculateAngle2D(hip!, knee!, ankle!);
      }

      double? torsoLean;
      if (GeometryMath.isVisible(hip, threshold: _visibilityThreshold)) {
        torsoLean = GeometryMath.calculateVerticalTilt(shoulder, hip!);
      }

      samples.add(
        _FrameSample(
          index: i,
          timestampMs: frame.timestampMs,
          elbowAngle: elbowAngle,
          wristElevation: wristElevation,
          kneeAngle: kneeAngle,
          torsoLean: torsoLean,
        ),
      );
    }

    if (samples.length < 4) return null;

    // 1. Identify Release candidates: wrist above shoulder and elbow opened past threshold.
    final releaseCandidates = samples
        .where((s) => s.wristElevation > 0 && s.elbowAngle >= _releaseMinElbowAngle)
        .toList();
    if (releaseCandidates.isEmpty) return null;

    // Prefer the frame combining peak elbow extension with high wrist elevation.
    // Ignore trailing hold frames by rewarding the earliest near-peak extension.
    _FrameSample release = releaseCandidates.first;
    var bestScore = double.negativeInfinity;
    final maxElevation =
        releaseCandidates.map((s) => s.wristElevation).reduce(max);
    final elevationNorm = maxElevation <= 0 ? 1.0 : maxElevation;

    for (var i = 0; i < releaseCandidates.length; i++) {
      final candidate = releaseCandidates[i];
      double extensionVelocity = 0.0;
      final samplePos = samples.indexOf(candidate);
      if (samplePos > 0) {
        final prev = samples[samplePos - 1];
        final dt = max(1, candidate.timestampMs - prev.timestampMs);
        extensionVelocity = (candidate.elbowAngle - prev.elbowAngle) / dt * 100.0;
      }

      final score = candidate.elbowAngle * 0.90 +
          (candidate.wristElevation / elevationNorm) * 60.0 +
          extensionVelocity.clamp(-4.0, 8.0);

      if (score > bestScore + 0.5) {
        bestScore = score;
        release = candidate;
      }
    }

    // 2. Scan backward from Release to find Set Point (deepest flexed elbow < 125°).
    final priorSamples = samples.where((s) => s.index < release.index).toList();
    if (priorSamples.isEmpty) return null;

    final setCandidates = priorSamples
        .where((s) => s.elbowAngle < _setMaxElbowAngle)
        .toList();

    _FrameSample setPoint;
    if (setCandidates.isNotEmpty) {
      // Favor elevated set positions (hands near/above chest-shoulder) with compact angle.
      final elevated = setCandidates.where((s) => s.wristElevation > -80).toList();
      final pool = elevated.isNotEmpty ? elevated : setCandidates;
      setPoint = pool.reduce((a, b) => a.elbowAngle <= b.elbowAngle ? a : b);
    } else {
      // Fallback: minimum elbow angle prior to release.
      setPoint = priorSamples.reduce((a, b) => a.elbowAngle <= b.elbowAngle ? a : b);
    }

    // 3. Find Follow-Through frame ~200–350ms after Release.
    final targetFtMs = release.timestampMs + 260;
    final afterRelease = samples.where((s) => s.index > release.index).toList();
    final followThrough = afterRelease.isNotEmpty
        ? afterRelease.reduce(
            (a, b) =>
                (a.timestampMs - targetFtMs).abs() <= (b.timestampMs - targetFtMs).abs()
                    ? a
                    : b,
          )
        : release;

    // 4. Compute knee bend as the deepest athletic load around Gather -> Set Point.
    final loadWindow = samples
        .where((s) => s.index <= release.index && s.kneeAngle != null)
        .toList();
    final double? kneeBendAngle = loadWindow.isNotEmpty
        ? loadWindow.map((s) => s.kneeAngle!).reduce(min)
        : null;

    // 5. Compute tempo, style, and weighted biomechanical score.
    final releaseTempoMs = max(0, release.timestampMs - setPoint.timestampMs);
    final shotStyle = releaseTempoMs == 0
        ? ShotStyle.unknown
        : (releaseTempoMs <= _oneMotionMaxTempoMs
            ? ShotStyle.oneMotion
            : ShotStyle.twoMotion);

    final formScore = _computeFormScore(
      setElbowAngle: setPoint.elbowAngle,
      releaseExtensionAngle: release.elbowAngle,
      kneeBendAngle: kneeBendAngle,
      torsoLeanAngle: release.torsoLean,
    );

    return ShotMetrics(
      setPointIndex: setPoint.index,
      releaseIndex: release.index,
      followThroughIndex: followThrough.index,
      setElbowAngle: setPoint.elbowAngle,
      releaseExtensionAngle: release.elbowAngle,
      kneeBendAngle: kneeBendAngle,
      torsoLeanAngle: release.torsoLean,
      releaseTempoMs: releaseTempoMs,
      formScore: formScore,
      shotStyle: shotStyle,
    );
  }

  /// Scores a metric against an ideal band `[idealMin, idealMax]`, returning `0..1`.
  static double _rangeScore(
    double value,
    double idealMin,
    double idealMax,
    double maxPenaltyDistance,
  ) {
    if (value >= idealMin && value <= idealMax) return 1.0;
    final dist = value < idealMin ? idealMin - value : value - idealMax;
    return (1.0 - (dist / maxPenaltyDistance)).clamp(0.0, 1.0);
  }

  static int _computeFormScore({
    required double setElbowAngle,
    required double releaseExtensionAngle,
    required double? kneeBendAngle,
    required double? torsoLeanAngle,
  }) {
    final setScore = _rangeScore(setElbowAngle, 80, 110, 45);
    final releaseScore = _rangeScore(releaseExtensionAngle, 155, 178, 45);

    var weightedSum = setScore * 30.0 + releaseScore * 35.0;
    var totalWeight = 65.0;

    if (kneeBendAngle != null) {
      weightedSum += _rangeScore(kneeBendAngle, 115, 145, 45) * 20.0;
      totalWeight += 20.0;
    }

    if (torsoLeanAngle != null) {
      weightedSum += _rangeScore(torsoLeanAngle, 0, 12, 25) * 15.0;
      totalWeight += 15.0;
    }

    return ((weightedSum / totalWeight) * 100.0).round().clamp(0, 100);
  }
}

class _FrameSample {
  final int index;
  final int timestampMs;
  final double elbowAngle;
  final double wristElevation;
  final double? kneeAngle;
  final double? torsoLean;

  const _FrameSample({
    required this.index,
    required this.timestampMs,
    required this.elbowAngle,
    required this.wristElevation,
    required this.kneeAngle,
    required this.torsoLean,
  });
}
