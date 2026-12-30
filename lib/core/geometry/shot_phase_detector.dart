import 'dart:math';

import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'geometry_math.dart';
import 'pose_point.dart';

/// Index range framing the active shooting motion while excluding pre-shot
/// running/dribbling and post-shot walking.
class ShotWindow {
  final int startIndex;
  final int endIndex;

  const ShotWindow({
    required this.startIndex,
    required this.endIndex,
  });
}

/// Offline full-sequence phase detector that identifies Set Point, Release,
/// and Follow-Through across an entire video's pose frames.
///
/// Uses strict temporal windows around Release so earlier running, dribbling,
/// or trailing strides never pollute Set Point, tempo, or knee-load metrics.
class ShotPhaseDetector {
  static const double _visibilityThreshold = 0.5;
  static const double _setMaxElbowAngle = 125.0;
  static const double _minPlausibleSetElbowDeg = 58.0;
  static const double _minPlausibleKneeDeg = 75.0;
  static const double _releaseMinElbowAngle = 135.0;
  static const int _oneMotionMaxTempoMs = 420;

  static const int _setWindowMinBeforeReleaseMs = 80;
  static const int _setWindowMaxBeforeReleaseMs = 650;
  static const int _setWindowFallbackMaxMs = 950;
  static const int _kneeWindowBeforeSetMs = 450;
  static const int _kneeWindowFallbackBeforeSetMs = 700;

  /// Computes the active shooting window `[setPoint - preSetMs .. followThrough + postFollowThroughMs]`
  /// mapped to valid frame indices in [frames].
  static ShotWindow computeShotWindow(
    List<PoseFrame> frames,
    ShotMetrics metrics, {
    int preSetMs = 500,
    int postFollowThroughMs = 400,
  }) {
    if (frames.isEmpty) {
      return const ShotWindow(startIndex: 0, endIndex: 0);
    }

    final maxIdx = frames.length - 1;
    final setIdx = metrics.setPointIndex.clamp(0, maxIdx);
    final ftIdx = metrics.followThroughIndex.clamp(setIdx, maxIdx);

    final startTargetTs = frames[setIdx].timestampMs - preSetMs;
    final endTargetTs = frames[ftIdx].timestampMs + postFollowThroughMs;

    var startIdx = setIdx;
    while (startIdx > 0 && frames[startIdx - 1].timestampMs >= startTargetTs) {
      startIdx--;
    }

    var endIdx = ftIdx;
    while (endIdx < maxIdx && frames[endIdx + 1].timestampMs <= endTargetTs) {
      endIdx++;
    }

    return ShotWindow(startIndex: startIdx, endIndex: endIdx);
  }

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

    // Smooth single-frame angle spikes via 3-sample median filtering before phase selection.
    final smoothedSamples = _medianSmoothSamples(samples);

    // 1. Identify Release candidates: wrist above shoulder and elbow opened past threshold.
    final releaseCandidates = smoothedSamples
        .where((s) => s.wristElevation > 0 && s.elbowAngle >= _releaseMinElbowAngle)
        .toList();
    if (releaseCandidates.isEmpty) return null;

    // Prefer the frame combining peak elbow extension, high wrist elevation,
    // and a real flexed loading pocket 80–650ms earlier (ignoring casual hand raises).
    _FrameSample release = releaseCandidates.first;
    var bestScore = double.negativeInfinity;
    final maxElevation =
        releaseCandidates.map((s) => s.wristElevation).reduce(max);
    final elevationNorm = maxElevation <= 0 ? 1.0 : maxElevation;

    for (var i = 0; i < releaseCandidates.length; i++) {
      final candidate = releaseCandidates[i];
      double extensionVelocity = 0.0;
      final samplePos = smoothedSamples.indexOf(candidate);
      if (samplePos > 0) {
        final prev = smoothedSamples[samplePos - 1];
        final dt = max(1, candidate.timestampMs - prev.timestampMs);
        extensionVelocity = (candidate.elbowAngle - prev.elbowAngle) / dt * 100.0;
      }

      final hasLoadedPocket = smoothedSamples.any(
        (s) =>
            s.index < candidate.index &&
            s.elbowAngle >= _minPlausibleSetElbowDeg &&
            s.elbowAngle < _setMaxElbowAngle &&
            candidate.timestampMs - s.timestampMs >= _setWindowMinBeforeReleaseMs &&
            candidate.timestampMs - s.timestampMs <= _setWindowMaxBeforeReleaseMs,
      );

      final score = candidate.elbowAngle * 0.90 +
          (candidate.wristElevation / elevationNorm) * 60.0 +
          extensionVelocity.clamp(-4.0, 8.0) +
          (hasLoadedPocket ? 18.0 : 0.0);

      if (score > bestScore + 0.5) {
        bestScore = score;
        release = candidate;
      }
    }

    // 2. Search for Set Point strictly inside the loading window before Release
    //    so earlier running/turnaround frames can never pollute the set pocket.
    final priorSamples =
        smoothedSamples.where((s) => s.index < release.index).toList();
    if (priorSamples.isEmpty) return null;

    List<_FrameSample> windowPrior(int maxMs) => priorSamples
        .where(
          (s) =>
              release.timestampMs - s.timestampMs >= _setWindowMinBeforeReleaseMs &&
              release.timestampMs - s.timestampMs <= maxMs,
        )
        .toList();

    final primaryWindow = windowPrior(_setWindowMaxBeforeReleaseMs);
    final fallbackWindow =
        primaryWindow.isNotEmpty ? primaryWindow : windowPrior(_setWindowFallbackMaxMs);
    final searchPool = fallbackWindow.isNotEmpty ? fallbackWindow : priorSamples;

    final plausibleSetCandidates = searchPool
        .where(
          (s) =>
              s.elbowAngle >= _minPlausibleSetElbowDeg &&
              s.elbowAngle < _setMaxElbowAngle,
        )
        .toList();
    final setCandidates = plausibleSetCandidates.isNotEmpty
        ? plausibleSetCandidates
        : searchPool.where((s) => s.elbowAngle < _setMaxElbowAngle).toList();

    final _FrameSample setPoint;
    if (setCandidates.isNotEmpty) {
      // Favor elevated set positions (hands near/above chest-shoulder) with compact angle.
      final elevated = setCandidates.where((s) => s.wristElevation > -80).toList();
      final pool = elevated.isNotEmpty ? elevated : setCandidates;
      setPoint = pool.reduce((a, b) => a.elbowAngle <= b.elbowAngle ? a : b);
    } else {
      setPoint = searchPool.reduce((a, b) => a.elbowAngle <= b.elbowAngle ? a : b);
    }

    // 3. Find Follow-Through frame ~200–350ms after Release.
    final targetFtMs = release.timestampMs + 260;
    final afterRelease =
        smoothedSamples.where((s) => s.index > release.index).toList();
    final followThrough = afterRelease.isNotEmpty
        ? afterRelease.reduce(
            (a, b) =>
                (a.timestampMs - targetFtMs).abs() <= (b.timestampMs - targetFtMs).abs()
                    ? a
                    : b,
          )
        : release;

    // 4. Compute knee bend strictly inside [setPoint - 450ms .. release],
    //    ignoring anatomically impossible 2D foreshortening (< 75°).
    final primaryKneeWindow = smoothedSamples
        .where(
          (s) =>
              s.kneeAngle != null &&
              s.kneeAngle! >= _minPlausibleKneeDeg &&
              s.timestampMs >= setPoint.timestampMs - _kneeWindowBeforeSetMs &&
              s.index <= release.index,
        )
        .toList();
    final kneeWindow = primaryKneeWindow.isNotEmpty
        ? primaryKneeWindow
        : smoothedSamples
            .where(
              (s) =>
                  s.kneeAngle != null &&
                  s.kneeAngle! >= _minPlausibleKneeDeg &&
                  s.timestampMs >=
                      setPoint.timestampMs - _kneeWindowFallbackBeforeSetMs &&
                  s.index <= release.index,
            )
            .toList();
    final double? kneeBendAngle = kneeWindow.isNotEmpty
        ? kneeWindow.map((s) => s.kneeAngle!).reduce(min)
        : null;

    // 5. Compute release height ratio normalized by torso length for archetype matching.
    double? releaseHeightRatio;
    final relFrame = frames[release.index];
    final relShoulder = relFrame[shoulderId];
    final relWrist = relFrame[wristId];
    final relHip = relFrame[hipId];
    double? torsoLen;
    if (GeometryMath.isVisible(relShoulder, threshold: _visibilityThreshold) &&
        GeometryMath.isVisible(relHip, threshold: _visibilityThreshold)) {
      final dx = relShoulder!.x - relHip!.x;
      final dy = relShoulder.y - relHip.y;
      final d = sqrt(dx * dx + dy * dy);
      if (d >= 6.0) torsoLen = d;
    }
    if (torsoLen == null) {
      final torsos = <double>[];
      final oppShoulderId =
          isRight ? PoseLandmarkId.leftShoulder : PoseLandmarkId.rightShoulder;
      final oppHipId = isRight ? PoseLandmarkId.leftHip : PoseLandmarkId.rightHip;
      for (final f in frames) {
        final s = f[shoulderId];
        final h = f[hipId];
        if (GeometryMath.isVisible(s, threshold: _visibilityThreshold) &&
            GeometryMath.isVisible(h, threshold: _visibilityThreshold)) {
          final d = sqrt(pow(s!.x - h!.x, 2) + pow(s.y - h.y, 2));
          if (d >= 6.0) torsos.add(d);
        } else {
          final os = f[oppShoulderId];
          final oh = f[oppHipId];
          if (GeometryMath.isVisible(os, threshold: _visibilityThreshold) &&
              GeometryMath.isVisible(oh, threshold: _visibilityThreshold)) {
            final d = sqrt(pow(os!.x - oh!.x, 2) + pow(os.y - oh.y, 2));
            if (d >= 6.0) torsos.add(d);
          }
        }
      }
      if (torsos.isNotEmpty) {
        torsos.sort();
        final mid = torsos.length ~/ 2;
        torsoLen = torsos.length.isOdd
            ? torsos[mid]
            : (torsos[mid - 1] + torsos[mid]) / 2.0;
      }
    }
    if (torsoLen != null &&
        torsoLen > 0 &&
        GeometryMath.isVisible(relShoulder, threshold: _visibilityThreshold) &&
        GeometryMath.isVisible(relWrist, threshold: _visibilityThreshold)) {
      releaseHeightRatio =
          ((relShoulder!.y - relWrist!.y) / torsoLen).clamp(0.2, 1.5);
    }

    // 6. Compute tempo, style, and weighted biomechanical score.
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
      releaseHeightRatio: releaseHeightRatio,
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

  static List<_FrameSample> _medianSmoothSamples(List<_FrameSample> samples) {
    if (samples.length < 3) return samples;
    final out = <_FrameSample>[samples.first];
    for (var i = 1; i < samples.length - 1; i++) {
      final prev = samples[i - 1];
      final cur = samples[i];
      final next = samples[i + 1];

      final elbows = [prev.elbowAngle, cur.elbowAngle, next.elbowAngle]..sort();
      final knees = <double>[
        if (prev.kneeAngle != null) prev.kneeAngle!,
        if (cur.kneeAngle != null) cur.kneeAngle!,
        if (next.kneeAngle != null) next.kneeAngle!,
      ]..sort();
      final smoothedKnee = knees.length == 3 ? knees[1] : cur.kneeAngle;

      out.add(
        _FrameSample(
          index: cur.index,
          timestampMs: cur.timestampMs,
          elbowAngle: elbows[1],
          wristElevation: cur.wristElevation,
          kneeAngle: smoothedKnee,
          torsoLean: cur.torsoLean,
        ),
      );
    }
    out.add(samples.last);
    return out;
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
