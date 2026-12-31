import 'package:arcform_ai/core/geometry/geometry_math.dart';
import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:arcform_ai/core/geometry/pose_sequence_smoother.dart';
import 'package:arcform_ai/core/geometry/pro_ghost_generator.dart';
import 'package:arcform_ai/core/geometry/shot_phase_detector.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/services/demo_shot_factory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProGhostGenerator', () {
    test('detects facing direction for right and mirrored left demo shots', () {
      final rightFrames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final rightMetrics = ShotPhaseDetector.analyzeSequence(rightFrames, ShootingHand.right)!;
      expect(
        ProGhostGenerator.detectFacingSign(rightFrames, rightMetrics.releaseIndex, ShootingHand.right),
        1,
      );

      final leftFrames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.left);
      final leftMetrics = ShotPhaseDetector.analyzeSequence(leftFrames, ShootingHand.left)!;
      expect(
        ProGhostGenerator.detectFacingSign(leftFrames, leftMetrics.releaseIndex, ShootingHand.left),
        -1,
      );
    });

    test('produces textbook elbow targets at Set Point and Release', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;

      final setGhost = ProGhostGenerator.buildForFrame(
        userFrame: frames[metrics.setPointIndex],
        frameIndex: metrics.setPointIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      )!;
      expect(setGhost.targetElbowAngle, closeTo(94.0, 0.5));
      expect(setGhost.elbowDeltaDeg, isNotNull);

      final gSetAngle = GeometryMath.calculateAngle2D(
        setGhost.ghostFrame[PoseLandmarkId.rightShoulder]!,
        setGhost.ghostFrame[PoseLandmarkId.rightElbow]!,
        setGhost.ghostFrame[PoseLandmarkId.rightWrist]!,
      );
      expect(gSetAngle, closeTo(94.0, 1.0));

      final relGhost = ProGhostGenerator.buildForFrame(
        userFrame: frames[metrics.releaseIndex],
        frameIndex: metrics.releaseIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      )!;
      expect(relGhost.targetElbowAngle, closeTo(168.0, 0.5));
      final gRelAngle = GeometryMath.calculateAngle2D(
        relGhost.ghostFrame[PoseLandmarkId.rightShoulder]!,
        relGhost.ghostFrame[PoseLandmarkId.rightElbow]!,
        relGhost.ghostFrame[PoseLandmarkId.rightWrist]!,
      );
      expect(gRelAngle, closeTo(168.0, 1.0));
    });

    test('computes signed elbow delta accurately (user - target)', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;
      final relFrame = frames[metrics.releaseIndex];
      final userElbow = GeometryMath.calculateAngle2D(
        relFrame[PoseLandmarkId.rightShoulder]!,
        relFrame[PoseLandmarkId.rightElbow]!,
        relFrame[PoseLandmarkId.rightWrist]!,
      );

      final ghost = ProGhostGenerator.buildForFrame(
        userFrame: relFrame,
        frameIndex: metrics.releaseIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      )!;

      expect(ghost.elbowDeltaDeg, closeTo(userElbow - ghost.targetElbowAngle, 0.01));
    });

    test('falls back cleanly when hip and legs are missing from frame', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;
      const upperOnly = PoseFrame(
        timestampMs: 500,
        imageWidth: 720,
        imageHeight: 1280,
        landmarks: {
          PoseLandmarkId.rightShoulder: PosePoint(x: 340, y: 460),
          PoseLandmarkId.rightElbow: PosePoint(x: 430, y: 430),
          PoseLandmarkId.rightWrist: PosePoint(x: 430, y: 310),
        },
      );

      final ghost = ProGhostGenerator.buildForFrame(
        userFrame: upperOnly,
        frameIndex: metrics.setPointIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      )!;

      expect(ghost.ghostFrame[PoseLandmarkId.rightShoulder], isNotNull);
      expect(ghost.ghostFrame[PoseLandmarkId.rightHip], isNotNull);
      expect(ghost.ghostFrame[PoseLandmarkId.rightElbow], isNotNull);
      expect(ghost.ghostFrame[PoseLandmarkId.rightWrist], isNotNull);
    });

    test('returns null when neither hip nor shoulder is visible (no giant phantom ghost)', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;
      const emptyFrame = PoseFrame(
        timestampMs: 900,
        imageWidth: 720,
        imageHeight: 1280,
        landmarks: {},
      );

      final ghost = ProGhostGenerator.buildForFrame(
        userFrame: emptyFrame,
        frameIndex: metrics.releaseIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      );

      expect(ghost, isNull);
    });

    test('measureSequence locks ghost scale to a distant small shooter (~45px torso)', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;
      const distantFrame = PoseFrame(
        timestampMs: 700,
        imageWidth: 540,
        imageHeight: 960,
        landmarks: {
          PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: 580),
          PoseLandmarkId.rightHip: PosePoint(x: 360, y: 625),
          PoseLandmarkId.rightElbow: PosePoint(x: 345, y: 560),
          PoseLandmarkId.rightWrist: PosePoint(x: 340, y: 540),
        },
      );

      final props = ProGhostGenerator.measureSequence([distantFrame], ShootingHand.right);
      expect(props.torsoLen, closeTo(45.0, 0.5));

      final ghost = ProGhostGenerator.buildForFrame(
        userFrame: distantFrame,
        frameIndex: metrics.releaseIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: -1,
        proportions: props,
      )!;
      final gs = ghost.ghostFrame[PoseLandmarkId.rightShoulder]!;
      final gh = ghost.ghostFrame[PoseLandmarkId.rightHip]!;
      final gTorsoLen = (gs.y - gh.y).abs();
      expect(gTorsoLen, lessThan(48.0));
    });
  });

  group('PoseSequenceSmoother', () {
    test('interpolates brief mid-jump dropouts and leaves long gaps untouched', () {
      PoseFrame makeValid(int ts, double y) => PoseFrame(
            timestampMs: ts,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: {
              PoseLandmarkId.rightShoulder: PosePoint(x: 300, y: y),
              PoseLandmarkId.rightHip: PosePoint(x: 300, y: y + 50),
            },
          );
      PoseFrame makeEmpty(int ts) => PoseFrame(
            timestampMs: ts,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: const {},
          );

      final smoothedShort = PoseSequenceSmoother.fillShortGaps([
        makeValid(0, 500),
        makeEmpty(50),
        makeEmpty(100),
        makeValid(150, 470),
      ]);
      expect(smoothedShort[1][PoseLandmarkId.rightShoulder]?.y, closeTo(490.0, 0.01));
      expect(smoothedShort[2][PoseLandmarkId.rightShoulder]?.y, closeTo(480.0, 0.01));

      final untouchedLong = PoseSequenceSmoother.fillShortGaps([
        makeValid(0, 500),
        makeEmpty(50),
        makeEmpty(100),
        makeEmpty(150),
        makeEmpty(200),
        makeEmpty(250),
        makeValid(300, 450),
      ]);
      expect(untouchedLong[2].landmarks, isEmpty);
    });

    test('suppresses isolated 1-frame wrist teleport spike', () {
      PoseFrame makeFrame(int ts, double wristX, double wristY) => PoseFrame(
            timestampMs: ts,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: {
              PoseLandmarkId.rightShoulder: const PosePoint(x: 360, y: 500),
              PoseLandmarkId.rightHip: const PosePoint(x: 360, y: 600), // torso = 100px
              PoseLandmarkId.rightWrist: PosePoint(x: wristX, y: wristY),
            },
          );

      final smoothed = PoseSequenceSmoother.fillShortGaps([
        makeFrame(0, 390, 420),
        makeFrame(50, 170, 300), // >220px 1-frame ML Kit outlier spike
        makeFrame(100, 394, 416),
      ]);

      final fixedWrist = smoothed[1][PoseLandmarkId.rightWrist]!;
      expect(fixedWrist.x, closeTo(392.0, 1.0));
      expect(fixedWrist.y, closeTo(418.0, 1.0));
    });

    test('clamps stretched multi-joint arm outlier exceeding 1.55x median limb length', () {
      PoseFrame makeValid(int ts, double shoulderY) => PoseFrame(
            timestampMs: ts,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: {
              PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: shoulderY),
              PoseLandmarkId.rightHip: PosePoint(x: 360, y: shoulderY + 120),
              PoseLandmarkId.rightElbow: PosePoint(x: 360, y: shoulderY - 50),
              PoseLandmarkId.rightWrist: PosePoint(x: 360, y: shoulderY - 95),
            },
          );

      final smoothed = PoseSequenceSmoother.fillShortGaps([
        makeValid(0, 500),
        const PoseFrame(
          timestampMs: 50,
          imageWidth: 720,
          imageHeight: 1280,
          landmarks: {
            PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: 500),
            PoseLandmarkId.rightHip: PosePoint(x: 360, y: 620),
            // Both elbow and wrist spike far upward (>2.5x arm length)
            PoseLandmarkId.rightElbow: PosePoint(x: 320, y: 340),
            PoseLandmarkId.rightWrist: PosePoint(x: 300, y: 180),
          },
        ),
        makeValid(100, 500),
      ]);

      final fixedElbow = smoothed[1][PoseLandmarkId.rightElbow]!;
      final fixedWrist = smoothed[1][PoseLandmarkId.rightWrist]!;
      expect(fixedElbow.y, closeTo(450.0, 2.0));
      expect(fixedWrist.y, closeTo(405.0, 2.0));
    });

    test('clamps 1-frame torso+arm upward spike back onto smooth path', () {
      PoseFrame makeValid(int ts) => PoseFrame(
            timestampMs: ts,
            imageWidth: 720,
            imageHeight: 1280,
            landmarks: const {
              PoseLandmarkId.rightHip: PosePoint(x: 360, y: 620),
              PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: 500), // torso = 120px
              PoseLandmarkId.rightElbow: PosePoint(x: 360, y: 450),
              PoseLandmarkId.rightWrist: PosePoint(x: 360, y: 405),
            },
          );

      final smoothed = PoseSequenceSmoother.fillShortGaps([
        makeValid(0),
        const PoseFrame(
          timestampMs: 50,
          imageWidth: 720,
          imageHeight: 1280,
          landmarks: {
            PoseLandmarkId.rightHip: PosePoint(x: 360, y: 620),
            // Entire upper body jumps up by 120px (torso stretched 2x -> 240px)
            PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: 380),
            PoseLandmarkId.rightElbow: PosePoint(x: 360, y: 330),
            PoseLandmarkId.rightWrist: PosePoint(x: 360, y: 285),
          },
        ),
        makeValid(100),
      ]);

      expect(smoothed[1][PoseLandmarkId.rightShoulder]!.y, closeTo(500.0, 2.0));
      expect(smoothed[1][PoseLandmarkId.rightElbow]!.y, closeTo(450.0, 2.0));
      expect(smoothed[1][PoseLandmarkId.rightWrist]!.y, closeTo(405.0, 2.0));
    });
  });
}
