import 'package:arcform_ai/core/geometry/ball_trajectory_fitter.dart';
import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:arcform_ai/core/geometry/smart_frame_cropper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SmartFrameCropper', () {
    test('zooms in on distant shooter + ball arc while keeping zero black edges', () {
      const frames = [
        PoseFrame(
          timestampMs: 0,
          imageWidth: 720,
          imageHeight: 1280,
          landmarks: {
            PoseLandmarkId.nose: PosePoint(x: 410, y: 560),
            PoseLandmarkId.rightShoulder: PosePoint(x: 405, y: 585),
            PoseLandmarkId.rightHip: PosePoint(x: 400, y: 650),
            PoseLandmarkId.rightAnkle: PosePoint(x: 405, y: 740),
          },
        ),
      ];

      const arc = BallArcTrajectory(
        releaseTimestampMs: 0,
        endTimestampMs: 800,
        imageWidth: 720,
        imageHeight: 1280,
        launchAngleDeg: 52,
        isEstimated: false,
        confidence: 0.9,
        apexPoint: BallTrajectoryPoint(timestampMs: 400, x: 340, y: 400),
        points: [
          BallTrajectoryPoint(timestampMs: 0, x: 410, y: 540),
          BallTrajectoryPoint(timestampMs: 400, x: 340, y: 400),
          BallTrajectoryPoint(timestampMs: 800, x: 280, y: 520),
        ],
      );

      final vp = SmartFrameCropper.compute(
        frames: frames,
        ballArc: arc,
        srcWidth: 720,
        srcHeight: 1280,
        dstWidth: 544,
        dstHeight: 960,
        torsoLen: 65,
        useCover: true,
      );

      expect(vp.zoomFactor, greaterThan(1.15));
      expect(vp.zoomFactor, lessThanOrEqualTo(1.55));
      // Zero black edge gaps
      expect(vp.offsetX, lessThanOrEqualTo(0.001));
      expect(vp.offsetY, lessThanOrEqualTo(0.001));
      expect(vp.offsetX + 720 * vp.scale, greaterThanOrEqualTo(543.9));
      expect(vp.offsetY + 1280 * vp.scale, greaterThanOrEqualTo(959.9));

      // All landmarks & arc points remain inside the 544×960 canvas
      for (final pt in arc.points) {
        final sx = pt.x * vp.scale + vp.offsetX;
        final sy = pt.y * vp.scale + vp.offsetY;
        expect(sx, inInclusiveRange(0.0, 544.0));
        expect(sy, inInclusiveRange(0.0, 960.0));
      }
    });

    test('stays at zoomFactor 1.0 for close-up full-height shooter', () {
      const frames = [
        PoseFrame(
          timestampMs: 0,
          imageWidth: 720,
          imageHeight: 1280,
          landmarks: {
            PoseLandmarkId.nose: PosePoint(x: 360, y: 120),
            PoseLandmarkId.rightShoulder: PosePoint(x: 360, y: 200),
            PoseLandmarkId.rightHip: PosePoint(x: 360, y: 600),
            PoseLandmarkId.rightAnkle: PosePoint(x: 360, y: 1180),
          },
        ),
      ];

      final vp = SmartFrameCropper.compute(
        frames: frames,
        ballArc: null,
        srcWidth: 720,
        srcHeight: 1280,
        dstWidth: 544,
        dstHeight: 960,
        torsoLen: 260,
        useCover: true,
      );

      expect(vp.zoomFactor, closeTo(1.0, 0.01));
    });
  });
}
