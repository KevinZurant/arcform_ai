import 'dart:math';

import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:arcform_ai/core/geometry/shot_phase_detector.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:arcform_ai/core/services/demo_shot_factory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShotPhaseDetector', () {
    test('detects ordered phases and realistic metrics from demo jump shot', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right);

      expect(metrics, isNotNull);
      expect(metrics!.setPointIndex, lessThan(metrics.releaseIndex));
      expect(metrics.releaseIndex, lessThan(metrics.followThroughIndex));

      expect(metrics.setElbowAngle, inInclusiveRange(80.0, 110.0));
      expect(metrics.releaseExtensionAngle, inInclusiveRange(155.0, 178.0));
      expect(metrics.kneeBendAngle, isNotNull);
      expect(metrics.kneeBendAngle!, inInclusiveRange(115.0, 145.0));
      expect(metrics.torsoLeanAngle, isNotNull);
      expect(metrics.torsoLeanAngle!, lessThanOrEqualTo(12.0));
      expect(metrics.releaseTempoMs, greaterThan(0));
      expect(metrics.formScore, inInclusiveRange(80, 100));
      expect(metrics.shotStyle, ShotStyle.oneMotion);
    });

    test('works identically for mirrored left-handed demo shot', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.left);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.left);

      expect(metrics, isNotNull);
      expect(metrics!.setPointIndex, lessThan(metrics.releaseIndex));
      expect(metrics.releaseExtensionAngle, inInclusiveRange(155.0, 178.0));
    });

    test('returns null when sequence is too short', () {
      final metrics = ShotPhaseDetector.analyzeSequence(const [], ShootingHand.right);
      expect(metrics, isNull);
    });

    test('ignores 3s pre-shot running arm swings and deep stride knee bends', () {
      // Prepend 60 frames (3000ms @ 20 FPS) of running with a tight 62° elbow swing
      // and a deep 78° trailing knee bend.
      final runningFrames = <PoseFrame>[];
      const upper = 130.0;
      const forearm = 120.0;
      const thigh = 190.0;
      const shin = 185.0;

      for (var i = 0; i < 60; i++) {
        const shoulder = PosePoint(x: 340, y: 500);
        const elbow = PosePoint(x: 340, y: 500 + upper);
        // Elbow angle ~62°
        const wristRad = (62.0 - 90.0) * pi / 180.0;
        final wrist = PosePoint(
          x: elbow.x + cos(wristRad) * forearm,
          y: elbow.y + sin(wristRad) * forearm,
        );
        const hip = PosePoint(x: 335, y: 740);
        const knee = PosePoint(x: 335, y: 740 + thigh);
        // Trailing knee angle ~78°
        const ankleRad = (90.0 + 78.0) * pi / 180.0;
        final ankle = PosePoint(
          x: knee.x + cos(ankleRad) * shin,
          y: knee.y + sin(ankleRad) * shin,
        );

        runningFrames.add(
          PoseFrame(
            timestampMs: i * 50,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: {
              PoseLandmarkId.rightShoulder: shoulder,
              PoseLandmarkId.rightElbow: elbow,
              PoseLandmarkId.rightWrist: wrist,
              PoseLandmarkId.rightHip: hip,
              PoseLandmarkId.rightKnee: knee,
              PoseLandmarkId.rightAnkle: ankle,
            },
          ),
        );
      }

      final shiftedShot = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right)
          .map(
            (f) => PoseFrame(
              timestampMs: f.timestampMs + 3000,
              imageWidth: f.imageWidth,
              imageHeight: f.imageHeight,
              landmarks: f.landmarks,
            ),
          )
          .toList();

      final combined = [...runningFrames, ...shiftedShot];
      final metrics = ShotPhaseDetector.analyzeSequence(combined, ShootingHand.right);

      expect(metrics, isNotNull);
      expect(metrics!.setPointIndex, greaterThanOrEqualTo(60));
      expect(metrics.releaseIndex, greaterThan(metrics.setPointIndex));
      expect(metrics.releaseTempoMs, lessThanOrEqualTo(500));
      expect(metrics.shotStyle, ShotStyle.oneMotion);
      expect(metrics.kneeBendAngle, isNotNull);
      expect(metrics.kneeBendAngle!, inInclusiveRange(115.0, 145.0));

      final window = ShotPhaseDetector.computeShotWindow(combined, metrics);
      expect(window.startIndex, greaterThan(45));
      expect(window.endIndex, greaterThanOrEqualTo(metrics.followThroughIndex));
    });
  });
}
