import 'dart:math';

import 'geometry_math.dart';
import 'pose_point.dart';

/// Pure-Dart temporal smoother that fills brief ML Kit pose tracking dropouts
/// (e.g., 1–4 frames lost mid-jump or due to motion blur) and suppresses
/// single-frame joint teleport spikes via linear timestamp interpolation.
class PoseSequenceSmoother {
  PoseSequenceSmoother._();

  /// Returns a new frame list with short interior dropouts filled in and
  /// single-frame joint teleport spikes suppressed.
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

  /// Replaces isolated single-frame joint teleport outliers (where adjacent
  /// frames agree smoothly but the middle joint jumps wildly) with the
  /// time-weighted midpoint of its neighbors.
  static List<PoseFrame> suppressSpikes(
    List<PoseFrame> frames, {
    double maxJumpTorsoRatio = 0.85,
    double visibilityThreshold = 0.5,
  }) {
    if (frames.length < 3) return frames;

    final torsoLen = _medianTorsoLength(frames, visibilityThreshold) ?? 150.0;
    final maxJumpPx = max(32.0, torsoLen * maxJumpTorsoRatio);
    final neighborStablePx = max(24.0, torsoLen * 0.55);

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

        final neighborDist = sqrt(pow(b!.x - a!.x, 2) + pow(b.y - a.y, 2));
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

    return result;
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
        len = sqrt(pow(rs!.x - rh!.x, 2) + pow(rs.y - rh.y, 2));
      } else {
        final ls = f[PoseLandmarkId.leftShoulder];
        final lh = f[PoseLandmarkId.leftHip];
        if (GeometryMath.isVisible(ls, threshold: threshold) &&
            GeometryMath.isVisible(lh, threshold: threshold)) {
          len = sqrt(pow(ls!.x - lh!.x, 2) + pow(ls.y - lh.y, 2));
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
