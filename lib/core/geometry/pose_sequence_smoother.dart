import 'dart:math';

import 'geometry_math.dart';
import 'pose_point.dart';

/// Pure-Dart temporal smoother that fills brief ML Kit pose tracking dropouts
/// (e.g., 1–4 frames lost mid-jump or due to motion blur), suppresses isolated
/// single-frame joint teleport spikes, and clamps implausibly stretched limbs.
class PoseSequenceSmoother {
  PoseSequenceSmoother._();

  /// Returns a new frame list with short interior dropouts filled in,
  /// single-frame joint teleport spikes suppressed, and stretched limbs clamped.
  /// Leading/trailing empty frames and gaps longer than [maxGapFrames] or
  /// [maxGapMs] are left untouched.
  static List<PoseFrame> fillShortGaps(
    List<PoseFrame> frames, {
    int maxGapFrames = 4,
    int maxGapMs = 350,
    double visibilityThreshold = 0.5,
  }) {
    if (frames.length < 3) return frames;

    bool hasAnchor(PoseFrame frame) {
      return GeometryMath.isVisible(
            frame[PoseLandmarkId.rightShoulder],
            threshold: visibilityThreshold,
          ) ||
          GeometryMath.isVisible(
            frame[PoseLandmarkId.leftShoulder],
            threshold: visibilityThreshold,
          ) ||
          GeometryMath.isVisible(
            frame[PoseLandmarkId.rightHip],
            threshold: visibilityThreshold,
          ) ||
          GeometryMath.isVisible(
            frame[PoseLandmarkId.leftHip],
            threshold: visibilityThreshold,
          );
    }

    final result = List<PoseFrame>.from(frames);
    var i = 0;
    while (i < result.length) {
      if (hasAnchor(result[i])) {
        i++;
        continue;
      }

      final gapStart = i;
      while (i < result.length && !hasAnchor(result[i])) {
        i++;
      }
      final gapEnd = i - 1;
      final gapLen = gapEnd - gapStart + 1;
      final prevIdx = gapStart - 1;
      final nextIdx = i;

      if (prevIdx < 0 || nextIdx >= result.length || gapLen > maxGapFrames) {
        continue;
      }

      final prevFrame = result[prevIdx];
      final nextFrame = result[nextIdx];
      final totalDt = nextFrame.timestampMs - prevFrame.timestampMs;
      if (totalDt <= 0 || totalDt > maxGapMs) {
        continue;
      }

      for (var k = gapStart; k <= gapEnd; k++) {
        final cur = result[k];
        final t = ((cur.timestampMs - prevFrame.timestampMs) / totalDt)
            .clamp(0.0, 1.0);
        final interpolated = <PoseLandmarkId, PosePoint>{};

        for (final id in PoseLandmarkId.values) {
          final a = prevFrame[id];
          final b = nextFrame[id];
          if (GeometryMath.isVisible(a, threshold: visibilityThreshold) &&
              GeometryMath.isVisible(b, threshold: visibilityThreshold)) {
            interpolated[id] = PosePoint(
              x: a!.x + (b!.x - a.x) * t,
              y: a.y + (b.y - a.y) * t,
              z: a.z + (b.z - a.z) * t,
              likelihood: a.likelihood + (b.likelihood - a.likelihood) * t,
            );
          }
        }

        if (interpolated.isNotEmpty) {
          result[k] = PoseFrame(
            timestampMs: cur.timestampMs,
            imageWidth: cur.imageWidth,
            imageHeight: cur.imageHeight,
            landmarks: interpolated,
          );
        }
      }
    }

    return suppressSpikes(result, visibilityThreshold: visibilityThreshold);
  }

  /// Replaces isolated single-frame joint teleport outliers and clamps limbs
  /// stretched beyond `1.55×` their sequence median length (catching multi-joint
  /// outliers where both elbow and wrist spike on the same frame).
  static List<PoseFrame> suppressSpikes(
    List<PoseFrame> frames, {
    double maxJumpTorsoRatio = 0.65,
    double maxLimbStretchRatio = 1.55,
    double visibilityThreshold = 0.5,
  }) {
    if (frames.length < 3) return frames;

    final torsoLen = _medianTorsoLength(frames, visibilityThreshold) ?? 150.0;
    final maxJumpPx = max(32.0, torsoLen * maxJumpTorsoRatio);
    final neighborStablePx = max(24.0, torsoLen * 0.55);

    // Pass 1: single-joint teleport spike suppression
    final result = List<PoseFrame>.from(frames);
    for (var i = 1; i < frames.length - 1; i++) {
      final prev = frames[i - 1];
      final cur = frames[i];
      final next = frames[i + 1];
      final dt = next.timestampMs - prev.timestampMs;
      final t = dt > 0
          ? ((cur.timestampMs - prev.timestampMs) / dt).clamp(0.0, 1.0)
          : 0.5;

      Map<PoseLandmarkId, PosePoint>? updated;
      for (final id in PoseLandmarkId.values) {
        final a = prev[id];
        final c = cur[id];
        final b = next[id];
        if (!GeometryMath.isVisible(a, threshold: visibilityThreshold) ||
            !GeometryMath.isVisible(c, threshold: visibilityThreshold) ||
            !GeometryMath.isVisible(b, threshold: visibilityThreshold)) {
          continue;
        }

        final neighborDist = _dist(a!, b!);
        if (neighborDist > neighborStablePx) continue;

        final midX = a.x + (b.x - a.x) * t;
        final midY = a.y + (b.y - a.y) * t;
        final jumpDist = sqrt(pow(c!.x - midX, 2) + pow(c.y - midY, 2));
        if (jumpDist > maxJumpPx) {
          updated ??= Map<PoseLandmarkId, PosePoint>.from(cur.landmarks);
          updated[id] = PosePoint(
            x: midX,
            y: midY,
            z: a.z + (b.z - a.z) * t,
            likelihood: (a.likelihood + b.likelihood) / 2.0,
          );
        }
      }

      if (updated != null) {
        result[i] = PoseFrame(
          timestampMs: cur.timestampMs,
          imageWidth: cur.imageWidth,
          imageHeight: cur.imageHeight,
          landmarks: updated,
        );
      }
    }

    // Pass 2: limb & torso stretch ceiling clamp (proximal -> distal ordering)
    final torsoMed = _medianTorsoLength(result, visibilityThreshold);
    final limbSpecs = <_LimbSpec>[
      _LimbSpec(
        PoseLandmarkId.rightHip,
        PoseLandmarkId.rightShoulder,
        torsoMed,
        maxStretchRatio: 1.45,
      ),
      _LimbSpec(
        PoseLandmarkId.leftHip,
        PoseLandmarkId.leftShoulder,
        torsoMed,
        maxStretchRatio: 1.45,
      ),
      _LimbSpec(
        PoseLandmarkId.rightShoulder,
        PoseLandmarkId.rightElbow,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.rightShoulder, PoseLandmarkId.rightElbow],
            [PoseLandmarkId.leftShoulder, PoseLandmarkId.leftElbow],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.leftShoulder,
        PoseLandmarkId.leftElbow,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.leftShoulder, PoseLandmarkId.leftElbow],
            [PoseLandmarkId.rightShoulder, PoseLandmarkId.rightElbow],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.rightElbow,
        PoseLandmarkId.rightWrist,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.rightElbow, PoseLandmarkId.rightWrist],
            [PoseLandmarkId.leftElbow, PoseLandmarkId.leftWrist],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.leftElbow,
        PoseLandmarkId.leftWrist,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.leftElbow, PoseLandmarkId.leftWrist],
            [PoseLandmarkId.rightElbow, PoseLandmarkId.rightWrist],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.rightHip,
        PoseLandmarkId.rightKnee,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.rightHip, PoseLandmarkId.rightKnee],
            [PoseLandmarkId.leftHip, PoseLandmarkId.leftKnee],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.leftHip,
        PoseLandmarkId.leftKnee,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.leftHip, PoseLandmarkId.leftKnee],
            [PoseLandmarkId.rightHip, PoseLandmarkId.rightKnee],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.rightKnee,
        PoseLandmarkId.rightAnkle,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.rightKnee, PoseLandmarkId.rightAnkle],
            [PoseLandmarkId.leftKnee, PoseLandmarkId.leftAnkle],
          ],
          visibilityThreshold,
        ),
      ),
      _LimbSpec(
        PoseLandmarkId.leftKnee,
        PoseLandmarkId.leftAnkle,
        _medianLimbLength(
          result,
          const [
            [PoseLandmarkId.leftKnee, PoseLandmarkId.leftAnkle],
            [PoseLandmarkId.rightKnee, PoseLandmarkId.rightAnkle],
          ],
          visibilityThreshold,
        ),
      ),
    ];

    for (var i = 1; i < result.length - 1; i++) {
      final prev = result[i - 1];
      final cur = result[i];
      final next = result[i + 1];
      final dt = next.timestampMs - prev.timestampMs;
      final t = dt > 0
          ? ((cur.timestampMs - prev.timestampMs) / dt).clamp(0.0, 1.0)
          : 0.5;

      Map<PoseLandmarkId, PosePoint>? updated;
      PosePoint? landmarkAt(PoseLandmarkId id) => updated?[id] ?? cur[id];

      for (final spec in limbSpecs) {
        final med = spec.medianLen;
        if (med == null || med < 10.0) continue;

        final p = landmarkAt(spec.proximal);
        final d = landmarkAt(spec.distal);
        if (!GeometryMath.isVisible(p, threshold: visibilityThreshold) ||
            !GeometryMath.isVisible(d, threshold: visibilityThreshold)) {
          continue;
        }

        final len = _dist(p!, d!);
        if (len <= med * (spec.maxStretchRatio ?? maxLimbStretchRatio)) continue;

        final prevD = prev[spec.distal];
        final nextD = next[spec.distal];
        final canInterpolate =
            GeometryMath.isVisible(prevD, threshold: visibilityThreshold) &&
                GeometryMath.isVisible(nextD, threshold: visibilityThreshold) &&
                _dist(prevD!, nextD!) <= max(32.0, med * 1.15);

        updated ??= Map<PoseLandmarkId, PosePoint>.from(cur.landmarks);
        if (canInterpolate) {
          updated[spec.distal] = PosePoint(
            x: prevD.x + (nextD.x - prevD.x) * t,
            y: prevD.y + (nextD.y - prevD.y) * t,
            z: prevD.z + (nextD.z - prevD.z) * t,
            likelihood: (prevD.likelihood + nextD.likelihood) / 2.0,
          );
        } else if (len > 0) {
          final clampLen = med * 1.15;
          final scale = clampLen / len;
          updated[spec.distal] = PosePoint(
            x: p.x + (d.x - p.x) * scale,
            y: p.y + (d.y - p.y) * scale,
            z: p.z + (d.z - p.z) * scale,
            likelihood: d.likelihood,
          );
        }
      }

      if (updated != null) {
        result[i] = PoseFrame(
          timestampMs: cur.timestampMs,
          imageWidth: cur.imageWidth,
          imageHeight: cur.imageHeight,
          landmarks: updated,
        );
      }
    }

    return result;
  }

  static double _dist(PosePoint a, PosePoint b) =>
      sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2));

  static double? _medianLimbLength(
    List<PoseFrame> frames,
    List<List<PoseLandmarkId>> pairs,
    double threshold,
  ) {
    final lengths = <double>[];
    for (final f in frames) {
      for (final pair in pairs) {
        final a = f[pair[0]];
        final b = f[pair[1]];
        if (GeometryMath.isVisible(a, threshold: threshold) &&
            GeometryMath.isVisible(b, threshold: threshold)) {
          final len = _dist(a!, b!);
          if (len >= 6.0) lengths.add(len);
        }
      }
    }
    if (lengths.isEmpty) return null;
    lengths.sort();
    final mid = lengths.length ~/ 2;
    return lengths.length.isOdd
        ? lengths[mid]
        : (lengths[mid - 1] + lengths[mid]) / 2.0;
  }

  static double? _medianTorsoLength(
    List<PoseFrame> frames,
    double threshold,
  ) {
    final lengths = <double>[];
    for (final f in frames) {
      double? len;
      final rs = f[PoseLandmarkId.rightShoulder];
      final rh = f[PoseLandmarkId.rightHip];
      if (GeometryMath.isVisible(rs, threshold: threshold) &&
          GeometryMath.isVisible(rh, threshold: threshold)) {
        len = _dist(rs!, rh!);
      } else {
        final ls = f[PoseLandmarkId.leftShoulder];
        final lh = f[PoseLandmarkId.leftHip];
        if (GeometryMath.isVisible(ls, threshold: threshold) &&
            GeometryMath.isVisible(lh, threshold: threshold)) {
          len = _dist(ls!, lh!);
        }
      }
      if (len != null && len >= 6.0) lengths.add(len);
    }
    if (lengths.isEmpty) return null;
    lengths.sort();
    final mid = lengths.length ~/ 2;
    return lengths.length.isOdd
        ? lengths[mid]
        : (lengths[mid - 1] + lengths[mid]) / 2.0;
  }
}

class _LimbSpec {
  final PoseLandmarkId proximal;
  final PoseLandmarkId distal;
  final double? medianLen;
  final double? maxStretchRatio;

  const _LimbSpec(
    this.proximal,
    this.distal,
    this.medianLen, {
    this.maxStretchRatio,
  });
}
