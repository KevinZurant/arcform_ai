import 'package:arcform_ai/core/geometry/ball_trajectory_fitter.dart';
import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:arcform_ai/core/geometry/shot_comparison_sync.dart';
import 'package:arcform_ai/core/models/ai_coach_report.dart';
import 'package:arcform_ai/core/models/reel_theme.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/models/shot_analysis.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<PoseFrame> makeFrames({
    required int count,
    required int startOffsetMs,
    int stepMs = 50,
  }) {
    return [
      for (var i = 0; i < count; i++)
        PoseFrame(
          timestampMs: startOffsetMs + i * stepMs,
          imageWidth: 720,
          imageHeight: 1280,
          landmarks: const {},
        ),
    ];
  }

  ShotAnalysis makeAnalysis({
    required String id,
    required int score,
    required double setElbow,
    required double relExt,
    required double? knee,
    required int tempoMs,
    required int setIdx,
    required int relIdx,
    required int ftIdx,
    required List<PoseFrame> frames,
    double? launchAngleDeg,
  }) {
    final arc = launchAngleDeg == null
        ? null
        : BallArcTrajectory(
            releaseTimestampMs: frames[relIdx].timestampMs,
            endTimestampMs: frames[relIdx].timestampMs + 600,
            imageWidth: 720,
            imageHeight: 1280,
            launchAngleDeg: launchAngleDeg,
            isEstimated: false,
            confidence: 0.9,
            apexPoint: BallTrajectoryPoint(
              timestampMs: frames[relIdx].timestampMs + 300,
              x: 420,
              y: 220,
            ),
            points: const [],
          );
    return ShotAnalysis(
      id: id,
      createdAt: DateTime(2026, 12, 30),
      title: id,
      isDemo: true,
      shootingHand: ShootingHand.right,
      metrics: ShotMetrics(
        setPointIndex: setIdx,
        releaseIndex: relIdx,
        followThroughIndex: ftIdx,
        setElbowAngle: setElbow,
        releaseExtensionAngle: relExt,
        kneeBendAngle: knee,
        torsoLeanAngle: 5,
        releaseTempoMs: tempoMs,
        formScore: score,
        shotStyle: ShotStyle.oneMotion,
      ),
      report: AiCoachReport(
        overallScore: score,
        headline: 'Test',
        shotStyleSummary: 'One-Motion',
        strengths: const [],
        improvements: const [],
        drills: const [],
        proBenchmarkNote: '',
        source: 'local',
      ),
      frames: frames,
      consistencyScore: 95,
      ballArc: arc,
    );
  }

  group('ShotComparisonSync', () {
    test('aligns two clips with different pre-shot padding on exact Release frame', () {
      // Shot A has 2s pre-shot padding; release at index 50 (2500ms)
      final framesA = makeFrames(count: 65, startOffsetMs: 0);
      // Shot B starts near Set Point; release at index 10 (500ms)
      final framesB = makeFrames(count: 25, startOffsetMs: 0);

      final before = makeAnalysis(
        id: 'a',
        score: 76,
        setElbow: 86,
        relExt: 156,
        knee: 140,
        tempoMs: 410,
        setIdx: 42,
        relIdx: 50,
        ftIdx: 56,
        frames: framesA,
      );
      final after = makeAnalysis(
        id: 'b',
        score: 90,
        setElbow: 94,
        relExt: 168,
        knee: 128,
        tempoMs: 340,
        setIdx: 3,
        relIdx: 10,
        ftIdx: 16,
        frames: framesB,
      );

      final timeline = ShotComparisonSync.computeTimeline(
        beforeFrames: framesA,
        beforeMetrics: before.metrics,
        afterFrames: framesB,
        afterMetrics: after.metrics,
      );

      expect(timeline.beforeReleaseMs, 2500);
      expect(timeline.afterReleaseMs, 500);
      expect(timeline.minRelativeMs, lessThan(0));
      expect(timeline.maxRelativeMs, greaterThan(0));

      expect(
        ShotComparisonSync.frameIndexAtRelativeMs(
          framesA,
          timeline.beforeReleaseMs,
          0,
        ),
        50,
      );
      expect(
        ShotComparisonSync.frameIndexAtRelativeMs(
          framesB,
          timeline.afterReleaseMs,
          0,
        ),
        10,
      );
    });

    test('computeDeltas returns signed deltas and handles nullable knee/arc', () {
      final frames = makeFrames(count: 20, startOffsetMs: 0);
      final before = makeAnalysis(
        id: 'before',
        score: 78,
        setElbow: 85,
        relExt: 155,
        knee: null,
        tempoMs: 420,
        setIdx: 4,
        relIdx: 10,
        ftIdx: 15,
        frames: frames,
        launchAngleDeg: 43,
      );
      final after = makeAnalysis(
        id: 'after',
        score: 92,
        setElbow: 93,
        relExt: 167,
        knee: 128,
        tempoMs: 350,
        setIdx: 4,
        relIdx: 10,
        ftIdx: 15,
        frames: frames,
        launchAngleDeg: 49,
      );

      final deltas = ShotComparisonSync.computeDeltas(
        before: before,
        after: after,
      );
      expect(deltas.scoreDelta, 14);
      expect(deltas.setElbowDelta, closeTo(8, 0.01));
      expect(deltas.releaseExtDelta, closeTo(12, 0.01));
      expect(deltas.kneeDelta, isNull);
      expect(deltas.tempoDeltaMs, -70);
      expect(deltas.arcDeltaDeg, closeTo(6, 0.01));
    });
  });

  group('ReelVisualTheme', () {
    test('defines 3 unique themes with only Broadcast Orange free', () {
      final ids = ReelVisualTheme.all.map((t) => t.id).toSet();
      expect(ReelVisualTheme.all.length, 3);
      expect(ids.length, 3);
      expect(ReelVisualTheme.broadcastOrange.isProOnly, isFalse);
      expect(ReelVisualTheme.cyberCyan.isProOnly, isTrue);
      expect(ReelVisualTheme.minimalGold.isProOnly, isTrue);
    });
  });
}
