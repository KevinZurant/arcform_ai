import 'dart:math';

import '../models/shot_analysis.dart';
import '../models/shot_metrics.dart';
import 'pose_point.dart';
import 'shot_phase_detector.dart';

/// Shared relative timeline centered at `relativeMs == 0` (Release frame).
class ShotComparisonTimeline {
  final int minRelativeMs;
  final int maxRelativeMs;
  final int beforeReleaseMs;
  final int afterReleaseMs;

  const ShotComparisonTimeline({
    required this.minRelativeMs,
    required this.maxRelativeMs,
    required this.beforeReleaseMs,
    required this.afterReleaseMs,
  });

  int get totalDurationMs => max(1, maxRelativeMs - minRelativeMs);
}

/// Signed biomechanical deltas (`after - before`) between two analyzed shots.
class ShotComparisonDeltas {
  final int scoreDelta;
  final double setElbowDelta;
  final double releaseExtDelta;
  final double? kneeDelta;
  final int tempoDeltaMs;
  final double? arcDeltaDeg;

  const ShotComparisonDeltas({
    required this.scoreDelta,
    required this.setElbowDelta,
    required this.releaseExtDelta,
    required this.kneeDelta,
    required this.tempoDeltaMs,
    required this.arcDeltaDeg,
  });
}

/// Pure-Dart synchronization helper aligning two shot clips on their Release
/// frame so Before/After split-screen playback stays locked in phase.
class ShotComparisonSync {
  ShotComparisonSync._();

  static ShotComparisonTimeline computeTimeline({
    required List<PoseFrame> beforeFrames,
    required ShotMetrics beforeMetrics,
    required List<PoseFrame> afterFrames,
    required ShotMetrics afterMetrics,
  }) {
    final beforeRelMs = beforeFrames.isEmpty
        ? 0
        : beforeFrames[beforeMetrics.releaseIndex.clamp(0, beforeFrames.length - 1)]
            .timestampMs;
    final afterRelMs = afterFrames.isEmpty
        ? 0
        : afterFrames[afterMetrics.releaseIndex.clamp(0, afterFrames.length - 1)]
            .timestampMs;

    final beforeWin = ShotPhaseDetector.computeShotWindow(beforeFrames, beforeMetrics);
    final afterWin = ShotPhaseDetector.computeShotWindow(afterFrames, afterMetrics);

    final beforeMinRel = beforeFrames.isEmpty
        ? -400
        : beforeFrames[beforeWin.startIndex].timestampMs - beforeRelMs;
    final beforeMaxRel = beforeFrames.isEmpty
        ? 400
        : beforeFrames[beforeWin.endIndex].timestampMs - beforeRelMs;

    final afterMinRel = afterFrames.isEmpty
        ? -400
        : afterFrames[afterWin.startIndex].timestampMs - afterRelMs;
    final afterMaxRel = afterFrames.isEmpty
        ? 400
        : afterFrames[afterWin.endIndex].timestampMs - afterRelMs;

    final minRel = min(beforeMinRel, afterMinRel);
    final maxRel = max(beforeMaxRel, afterMaxRel);

    return ShotComparisonTimeline(
      minRelativeMs: minRel,
      maxRelativeMs: maxRel <= minRel ? minRel + 800 : maxRel,
      beforeReleaseMs: beforeRelMs,
      afterReleaseMs: afterRelMs,
    );
  }

  /// Returns the frame index in [frames] whose timestamp is closest to
  /// `releaseTimestampMs + relativeMs`.
  static int frameIndexAtRelativeMs(
    List<PoseFrame> frames,
    int releaseTimestampMs,
    int relativeMs,
  ) {
    if (frames.isEmpty) return 0;
    final targetMs = releaseTimestampMs + relativeMs;
    var bestIdx = 0;
    var bestDiff = (frames.first.timestampMs - targetMs).abs();
    for (var i = 1; i < frames.length; i++) {
      final diff = (frames[i].timestampMs - targetMs).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  static ShotComparisonDeltas computeDeltas({
    required ShotAnalysis before,
    required ShotAnalysis after,
  }) {
    final beforeKnee = before.metrics.kneeBendAngle;
    final afterKnee = after.metrics.kneeBendAngle;
    final beforeArc = before.ballArc?.launchAngleDeg;
    final afterArc = after.ballArc?.launchAngleDeg;

    return ShotComparisonDeltas(
      scoreDelta: after.report.overallScore - before.report.overallScore,
      setElbowDelta: after.metrics.setElbowAngle - before.metrics.setElbowAngle,
      releaseExtDelta: after.metrics.releaseExtensionAngle -
          before.metrics.releaseExtensionAngle,
      kneeDelta:
          (beforeKnee != null && afterKnee != null) ? (afterKnee - beforeKnee) : null,
      tempoDeltaMs: after.metrics.releaseTempoMs - before.metrics.releaseTempoMs,
      arcDeltaDeg:
          (beforeArc != null && afterArc != null) ? (afterArc - beforeArc) : null,
    );
  }
}
