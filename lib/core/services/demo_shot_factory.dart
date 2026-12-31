import 'dart:math';

import '../geometry/ball_trajectory_fitter.dart';
import '../geometry/pose_point.dart';
import '../geometry/pro_ghost_generator.dart';
import '../geometry/shot_phase_detector.dart';
import '../models/shooting_hand.dart';
import '../models/shot_analysis.dart';
import '../models/shot_metrics.dart';
import 'ai_coach_service.dart';

/// Generates a biomechanically realistic 36-frame (1800ms @ 20 FPS) basketball
/// jump-shot pose sequence in a `720x1280` portrait coordinate space.
///
/// Allows new users, testers, and App Store reviewers to experience the full
/// slow-mo HUD, scrubbing, AI report, share card, and history flow instantly
/// without filming a clip first.
class DemoShotFactory {
  DemoShotFactory._();

  static const double width = 720.0;
  static const double height = 1280.0;
  static const int frameCount = 36;
  static const int frameIntervalMs = 50;

  static const double _upperArmLen = 135.0;
  static const double _forearmLen = 125.0;
  static const double _thighLen = 195.0;
  static const double _shinLen = 190.0;
  static const double _torsoLen = 250.0;

  /// Generates 36 smooth side-profile frames for a right-handed (or mirrored
  /// left-handed) jump shot progressing through Gather → Dip → Set Point
  /// (~94° elbow, ~128° knee) → Release (~166° extension) → Follow-Through.
  static List<PoseFrame> generateDemoFrames({
    ShootingHand hand = ShootingHand.right,
  }) {
    final frames = <PoseFrame>[];

    for (var i = 0; i < frameCount; i++) {
      final ts = i * frameIntervalMs;

      // Keyframe timeline:
      //  0..10  Gather -> Dip (knee bends 168° -> 128°, elbow loads near waist/chest)
      // 11..15  Rise to Set Point (frame 15: elbow ~94°, wrist elevated above shoulder)
      // 16..22  Drive & Release (frame 22: elbow extends to ~166°, wrist peaks high)
      // 23..35  Follow-Through & Landing
      final double jumpLift;
      final double kneeDeg;
      final double torsoLeanDeg;
      final double upperArmDeg; // 0° = right (+X), -90° = up (-Y)
      final double elbowInteriorDeg;

      if (i <= 10) {
        final t = _easeInOut(i / 10.0);
        jumpLift = 0.0;
        kneeDeg = _lerp(168.0, 128.0, t);
        torsoLeanDeg = _lerp(4.0, 10.0, t);
        upperArmDeg = _lerp(65.0, 32.0, t);
        elbowInteriorDeg = _lerp(116.0, 104.0, t);
      } else if (i <= 15) {
        final t = _easeInOut((i - 10) / 5.0);
        jumpLift = _lerp(0.0, 22.0, t);
        kneeDeg = _lerp(128.0, 148.0, t);
        torsoLeanDeg = _lerp(10.0, 6.0, t);
        upperArmDeg = _lerp(32.0, -12.0, t);
        elbowInteriorDeg = _lerp(104.0, 94.0, t);
      } else if (i <= 22) {
        final t = _easeOut((i - 15) / 7.0);
        jumpLift = _lerp(22.0, 96.0, t);
        kneeDeg = _lerp(148.0, 174.0, t);
        torsoLeanDeg = _lerp(6.0, 4.0, t);
        upperArmDeg = _lerp(-12.0, -60.0, t);
        elbowInteriorDeg = _lerp(94.0, 166.0, t);
      } else if (i <= 29) {
        final t = (i - 22) / 7.0;
        jumpLift = _lerp(96.0, 74.0, t);
        kneeDeg = _lerp(174.0, 172.0, t);
        torsoLeanDeg = _lerp(4.0, 5.0, t);
        upperArmDeg = _lerp(-60.0, -56.0, t);
        elbowInteriorDeg = _lerp(166.0, 162.0, t);
      } else {
        final t = _easeInOut((i - 29) / 6.0);
        jumpLift = _lerp(74.0, 0.0, t);
        kneeDeg = _lerp(172.0, 152.0, t);
        torsoLeanDeg = _lerp(5.0, 6.0, t);
        upperArmDeg = _lerp(-56.0, -18.0, t);
        elbowInteriorDeg = _lerp(162.0, 134.0, t);
      }

      // Compute ankle -> knee -> hip -> shoulder -> elbow -> wrist.
      const ankleBaseX = 335.0;
      const ankleBaseY = 1070.0;
      final ankle = PosePoint(x: ankleBaseX, y: ankleBaseY - jumpLift);

      // Shin slightly angled forward toward +X as knees bend.
      final shinTiltRad = _degToRad(_lerp(4.0, 14.0, (175.0 - kneeDeg) / 50.0));
      final knee = PosePoint(
        x: ankle.x + sin(shinTiltRad) * _shinLen,
        y: ankle.y - cos(shinTiltRad) * _shinLen,
      );

      // Vector from knee to ankle (down-back).
      final toAnkleAngleDeg =
          atan2(ankle.y - knee.y, ankle.x - knee.x) * 180.0 / pi;
      // Rotate clockwise-negative to place hip up-and-back with exact kneeDeg.
      final toHipAngleRad = _degToRad(toAnkleAngleDeg + kneeDeg);
      final hip = PosePoint(
        x: knee.x + cos(toHipAngleRad) * _thighLen,
        y: knee.y + sin(toHipAngleRad) * _thighLen,
      );

      final leanRad = _degToRad(torsoLeanDeg);
      final shoulder = PosePoint(
        x: hip.x + sin(leanRad) * _torsoLen,
        y: hip.y - cos(leanRad) * _torsoLen,
      );

      final nose = PosePoint(
        x: shoulder.x + sin(leanRad) * 68.0 + 18.0,
        y: shoulder.y - cos(leanRad) * 68.0 - 16.0,
      );

      final upperArmRad = _degToRad(upperArmDeg);
      final shootElbow = PosePoint(
        x: shoulder.x + cos(upperArmRad) * _upperArmLen,
        y: shoulder.y + sin(upperArmRad) * _upperArmLen,
      );

      // BA points from elbow back to shoulder.
      final baAngleDeg = upperArmDeg + 180.0;
      // Place forearm on the upper/counter-clockwise side so wrist rises overhead.
      final forearmRad = _degToRad(baAngleDeg + elbowInteriorDeg);
      final shootWrist = PosePoint(
        x: shootElbow.x + cos(forearmRad) * _forearmLen,
        y: shootElbow.y + sin(forearmRad) * _forearmLen,
      );

      // Guide arm trails closely near set point, then releases softly lower.
      final guideOffsetX = i <= 18 ? 14.0 : 28.0;
      final guideOffsetY = i <= 18 ? 16.0 : 72.0;
      final guideShoulder = PosePoint(x: shoulder.x - 18.0, y: shoulder.y + 4.0);
      final guideElbow = PosePoint(
        x: shootElbow.x - 24.0,
        y: shootElbow.y + (i <= 18 ? 14.0 : 48.0),
      );
      final guideWrist = PosePoint(
        x: shootWrist.x - guideOffsetX,
        y: shootWrist.y + guideOffsetY,
      );

      final backHip = PosePoint(x: hip.x - 18.0, y: hip.y + 4.0);
      final backKnee = PosePoint(x: knee.x - 18.0, y: knee.y + 6.0);
      final backAnkle = PosePoint(x: ankle.x - 20.0, y: ankle.y + 6.0);

      final isRight = hand == ShootingHand.right;
      final rawLandmarks = <PoseLandmarkId, PosePoint>{
        PoseLandmarkId.nose: nose,
        PoseLandmarkId.rightShoulder: isRight ? shoulder : guideShoulder,
        PoseLandmarkId.leftShoulder: isRight ? guideShoulder : shoulder,
        PoseLandmarkId.rightElbow: isRight ? shootElbow : guideElbow,
        PoseLandmarkId.leftElbow: isRight ? guideElbow : shootElbow,
        PoseLandmarkId.rightWrist: isRight ? shootWrist : guideWrist,
        PoseLandmarkId.leftWrist: isRight ? guideWrist : shootWrist,
        PoseLandmarkId.rightHip: isRight ? hip : backHip,
        PoseLandmarkId.leftHip: isRight ? backHip : hip,
        PoseLandmarkId.rightKnee: isRight ? knee : backKnee,
        PoseLandmarkId.leftKnee: isRight ? backKnee : knee,
        PoseLandmarkId.rightAnkle: isRight ? ankle : backAnkle,
        PoseLandmarkId.leftAnkle: isRight ? backAnkle : ankle,
      };

      // Mirror X coordinate if user shoots left-handed for visual clarity.
      final landmarks = isRight
          ? rawLandmarks
          : {
              for (final e in rawLandmarks.entries)
                e.key: PosePoint(
                  x: width - e.value.x,
                  y: e.value.y,
                  z: e.value.z,
                  likelihood: e.value.likelihood,
                ),
            };

      frames.add(
        PoseFrame(
          timestampMs: ts,
          imageWidth: width,
          imageHeight: height,
          landmarks: landmarks,
        ),
      );
    }

    return frames;
  }

  /// Creates a ready-to-display [ShotAnalysis] built from the demo jump shot.
  static Future<ShotAnalysis> buildDemoAnalysis({
    ShootingHand hand = ShootingHand.right,
    String languageCode = 'en',
  }) async {
    final frames = generateDemoFrames(hand: hand);
    final metrics = ShotPhaseDetector.analyzeSequence(frames, hand) ??
        const ShotMetrics(
          setPointIndex: 15,
          releaseIndex: 22,
          followThroughIndex: 27,
          setElbowAngle: 94.0,
          releaseExtensionAngle: 166.0,
          kneeBendAngle: 128.0,
          torsoLeanAngle: 5.0,
          releaseTempoMs: 350,
          formScore: 96,
          shotStyle: ShotStyle.oneMotion,
        );

    final coach = LocalRuleBasedCoachService();
    final report = await coach.generateReport(
      metrics: metrics,
      hand: hand,
      languageCode: languageCode,
    );

    final relFrame = frames[metrics.releaseIndex.clamp(0, frames.length - 1)];
    final wristId =
        hand == ShootingHand.right ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final wrist = relFrame[wristId];
    final facingSign =
        ProGhostGenerator.detectFacingSign(frames, metrics.releaseIndex, hand);
    final sign = facingSign >= 0 ? 1.0 : -1.0;
    final ballArc = wrist == null
        ? null
        : BallTrajectoryFitter.buildEstimatedFallback(
            metrics: metrics,
            releaseTimestampMs: relFrame.timestampMs,
            releaseX: wrist.x + sign * 18.0,
            releaseY: wrist.y - 26.0,
            imageWidth: width,
            imageHeight: height,
            facingSign: facingSign,
            torsoLen: _torsoLen,
            markAsEstimated: false,
            launchAngleOverrideDeg: 48.0,
          );

    return ShotAnalysis(
      id: 'demo_${DateTime.now().millisecondsSinceEpoch}',
      createdAt: DateTime.now(),
      title: languageCode == 'zh' ? '示例投篮分析' : 'Demo Jump Shot',
      videoPath: null,
      isDemo: true,
      shootingHand: hand,
      metrics: metrics,
      report: report,
      frames: frames,
      consistencyScore: 100.0,
      ballArc: ballArc,
      isMade: true,
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
  static double _degToRad(double deg) => deg * pi / 180.0;
  static double _easeInOut(double t) => t * t * (3.0 - 2.0 * t);
  static double _easeOut(double t) => 1.0 - (1.0 - t) * (1.0 - t);
}
