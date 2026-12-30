import 'geometry_math.dart';
import 'pose_point.dart';

/// Pure-Dart temporal smoother that fills brief ML Kit pose tracking dropouts
/// (e.g., 1–4 frames lost mid-jump or due to motion blur) via linear timestamp
/// interpolation between adjacent valid frames.
class PoseSequenceSmoother {
  PoseSequenceSmoother._();

  /// Returns a new frame list with short interior dropouts filled in.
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

    return result;
  }
}
