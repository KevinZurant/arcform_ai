import 'dart:math';
import 'dart:typed_data';

import 'package:arcform_ai/core/geometry/ball_trajectory_fitter.dart';
import 'package:arcform_ai/core/models/shot_analysis.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:arcform_ai/core/services/demo_shot_factory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BallTrajectoryFitter', () {
    List<BallDetection> synthesizeArc({
      required int releaseTs,
      required double releaseX,
      required double releaseY,
      required double vx,
      required double vy,
      required double a,
      int count = 8,
    }) {
      return [
        for (var i = 1; i <= count; i++)
          BallDetection(
            timestampMs: releaseTs + i * 80,
            x: releaseX + vx * (i * 0.08),
            y: releaseY + vy * (i * 0.08) + a * pow(i * 0.08, 2),
            radiusPx: 14,
            confidence: 0.9,
          ),
      ];
    }

    test('RANSAC recovers ~48° arc and apex despite 2 gross outliers', () {
      const releaseTs = 1000;
      const releaseX = 200.0;
      const releaseY = 600.0;
      const vx = 320.0;
      const angleRad = 48.0 * pi / 180.0;
      final vy = -vx * tan(angleRad);
      const a = 420.0;

      final detections = synthesizeArc(
        releaseTs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        vx: vx,
        vy: vy,
        a: a,
        count: 8,
      )
        ..add(
          const BallDetection(
            timestampMs: releaseTs + 200,
            x: 680,
            y: 90,
            radiusPx: 14,
            confidence: 0.85,
          ),
        )
        ..add(
          const BallDetection(
            timestampMs: releaseTs + 450,
            x: 110,
            y: 900,
            radiusPx: 14,
            confidence: 0.8,
          ),
        );

      final arc = BallTrajectoryFitter.fitFromDetections(
        detections: detections,
        releaseTimestampMs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        imageWidth: 720,
        imageHeight: 1280,
        facingSign: 1,
        torsoLen: 180,
      );

      expect(arc, isNotNull);
      expect(arc!.isEstimated, isFalse);
      expect(arc.launchAngleDeg, closeTo(48.0, 2.0));
      expect(arc.apexPoint.y, lessThan(releaseY));
      expect(arc.points.length, greaterThan(10));
    });

    test('handles mirrored left-facing shots (facingSign = -1)', () {
      const releaseTs = 500;
      const releaseX = 540.0;
      const releaseY = 580.0;
      const vx = -300.0;
      final vy = -300.0 * tan(46.0 * pi / 180.0);

      final detections = synthesizeArc(
        releaseTs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        vx: vx,
        vy: vy,
        a: 390.0,
        count: 6,
      );

      final arc = BallTrajectoryFitter.fitFromDetections(
        detections: detections,
        releaseTimestampMs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        imageWidth: 720,
        imageHeight: 1280,
        facingSign: -1,
        torsoLen: 170,
      );

      expect(arc, isNotNull);
      expect(arc!.launchAngleDeg, closeTo(46.0, 2.0));
      expect(arc.points.last.x, lessThan(releaseX));
    });

    test('returns null for <3 detections or invalid downward points', () {
      expect(
        BallTrajectoryFitter.fitFromDetections(
          detections: const [
            BallDetection(
              timestampMs: 1100,
              x: 240,
              y: 520,
              radiusPx: 12,
              confidence: 0.9,
            ),
            BallDetection(
              timestampMs: 1200,
              x: 280,
              y: 470,
              radiusPx: 12,
              confidence: 0.9,
            ),
          ],
          releaseTimestampMs: 1000,
          releaseX: 200,
          releaseY: 600,
          imageWidth: 720,
          imageHeight: 1280,
          facingSign: 1,
        ),
        isNull,
      );

      final downwardOnly = [
        for (var i = 1; i <= 5; i++)
          BallDetection(
            timestampMs: 1000 + i * 80,
            x: 200 + i * 35.0,
            y: 600 + i * 50.0,
            radiusPx: 12,
            confidence: 0.9,
          ),
      ];
      expect(
        BallTrajectoryFitter.fitFromDetections(
          detections: downwardOnly,
          releaseTimestampMs: 1000,
          releaseX: 200,
          releaseY: 600,
          imageWidth: 720,
          imageHeight: 1280,
          facingSign: 1,
        ),
        isNull,
      );
    });

    test('buildEstimatedFallback generates upward parabola in [36, 58] deg', () {
      const metrics = ShotMetrics(
        setPointIndex: 10,
        releaseIndex: 16,
        followThroughIndex: 22,
        setElbowAngle: 94,
        releaseExtensionAngle: 165,
        kneeBendAngle: 128,
        torsoLeanAngle: 5,
        releaseTempoMs: 320,
        formScore: 95,
        shotStyle: ShotStyle.oneMotion,
      );

      final arc = BallTrajectoryFitter.buildEstimatedFallback(
        metrics: metrics,
        releaseTimestampMs: 800,
        releaseX: 360,
        releaseY: 420,
        imageWidth: 720,
        imageHeight: 1280,
        facingSign: 1,
      );

      expect(arc.isEstimated, isTrue);
      expect(arc.launchAngleDeg, inInclusiveRange(36.0, 58.0));
      expect(arc.apexPoint.y, lessThan(420.0));
      expect(arc.points.first.x, closeTo(360.0, 0.01));
    });
  });

  group('BallBlobDetector', () {
    test('detects moving orange basketball circle inside RGBA frame pair', () {
      const w = 160;
      const h = 240;
      final prev = Uint8List(w * h * 4);
      final curr = Uint8List(w * h * 4);

      // Fill dark neutral background
      for (var i = 0; i < w * h * 4; i += 4) {
        prev[i] = 28;
        prev[i + 1] = 32;
        prev[i + 2] = 40;
        prev[i + 3] = 255;
        curr[i] = 28;
        curr[i + 1] = 32;
        curr[i + 2] = 40;
        curr[i + 3] = 255;
      }

      // Draw moving orange ball centered at (92, 84), radius 7
      const targetX = 92;
      const targetY = 84;
      const r = 7;
      for (var y = targetY - r; y <= targetY + r; y++) {
        for (var x = targetX - r; x <= targetX + r; x++) {
          if (pow(x - targetX, 2) + pow(y - targetY, 2) <= r * r) {
            final idx = (y * w + x) * 4;
            curr[idx] = 235;
            curr[idx + 1] = 112;
            curr[idx + 2] = 36;
          }
        }
      }

      final det = BallBlobDetector.detectBestCandidate(
        currRgba: curr,
        prevRgba: prev,
        width: w,
        height: h,
        timestampMs: 920,
        fullImageWidth: 320,
        fullImageHeight: 480,
        roiMinX: 40,
        roiMaxX: 150,
        roiMinY: 20,
        roiMaxY: 160,
        expectedRadiusPx: 7,
      );

      expect(det, isNotNull);
      // Scaled 2x to full frame (184, 168)
      expect(det!.x, closeTo(184.0, 6.0));
      expect(det.y, closeTo(168.0, 6.0));
    });

    test('detects small backlit dark-brown basketball against bright blue sky', () {
      const w = 240;
      const h = 320;
      final prev = Uint8List(w * h * 4);
      final curr = Uint8List(w * h * 4);

      // Fill bright outdoor blue sky background (R=75, G=148, B=225)
      for (var i = 0; i < w * h * 4; i += 4) {
        prev[i] = 75;
        prev[i + 1] = 148;
        prev[i + 2] = 225;
        prev[i + 3] = 255;
        curr[i] = 75;
        curr[i + 1] = 148;
        curr[i + 2] = 225;
        curr[i + 3] = 255;
      }

      // Draw small shadowed dark-brown ball (r=5) centered at (132, 96)
      const targetX = 132;
      const targetY = 96;
      const r = 5;
      for (var y = targetY - r; y <= targetY + r; y++) {
        for (var x = targetX - r; x <= targetX + r; x++) {
          if (pow(x - targetX, 2) + pow(y - targetY, 2) <= r * r) {
            final idx = (y * w + x) * 4;
            curr[idx] = 88;
            curr[idx + 1] = 52;
            curr[idx + 2] = 36;
          }
        }
      }

      final det = BallBlobDetector.detectBestCandidate(
        currRgba: curr,
        prevRgba: prev,
        width: w,
        height: h,
        timestampMs: 1120,
        fullImageWidth: 480,
        fullImageHeight: 640,
        roiMinX: 60,
        roiMaxX: 210,
        roiMinY: 20,
        roiMaxY: 180,
        expectedRadiusPx: 5,
      );

      expect(det, isNotNull);
      expect(det!.x, closeTo(264.0, 8.0));
      expect(det.y, closeTo(192.0, 8.0));
    });
  });

  group('BallArcTrajectory JSON serialization', () {
    test('round-trips cleanly and ShotAnalysis remains backward compatible', () async {
      final demo = await DemoShotFactory.buildDemoAnalysis();
      expect(demo.ballArc, isNotNull);
      expect(demo.ballArc!.isEstimated, isFalse);
      expect(demo.ballArc!.launchAngleDeg, closeTo(48.0, 0.5));

      final json = demo.toJson();
      final decoded = ShotAnalysis.fromJson(json);
      expect(decoded.ballArc, isNotNull);
      expect(decoded.ballArc!.launchAngleDeg, closeTo(48.0, 0.5));
      expect(decoded.ballArc!.points.length, demo.ballArc!.points.length);

      final legacyJson = Map<String, dynamic>.from(json)..remove('ballArc');
      final legacyDecoded = ShotAnalysis.fromJson(legacyJson);
      expect(legacyDecoded.ballArc, isNull);
    });

    test('perspective-aware arc labels mark steep 2D rear-angle arcs as HIGH ARC', () {
      const normalArc = BallArcTrajectory(
        releaseTimestampMs: 0,
        endTimestampMs: 800,
        imageWidth: 720,
        imageHeight: 1280,
        launchAngleDeg: 48.0,
        isEstimated: false,
        confidence: 0.9,
        apexPoint: BallTrajectoryPoint(timestampMs: 400, x: 360, y: 300),
        points: [],
      );
      expect(normalArc.isHighPerspectiveAngle, isFalse);
      expect(normalArc.arcPillLabel(), 'ARC 48°');
      expect(normalArc.arcMetricValue(), '48°');

      const estArc = BallArcTrajectory(
        releaseTimestampMs: 0,
        endTimestampMs: 800,
        imageWidth: 720,
        imageHeight: 1280,
        launchAngleDeg: 48.0,
        isEstimated: true,
        confidence: 0.35,
        apexPoint: BallTrajectoryPoint(timestampMs: 400, x: 360, y: 300),
        points: [],
      );
      expect(estArc.isHighPerspectiveAngle, isFalse);
      expect(estArc.arcPillLabel(), 'EST. ARC 48°');

      const steepArc = BallArcTrajectory(
        releaseTimestampMs: 0,
        endTimestampMs: 800,
        imageWidth: 720,
        imageHeight: 1280,
        launchAngleDeg: 76.0,
        isEstimated: false,
        confidence: 0.9,
        apexPoint: BallTrajectoryPoint(timestampMs: 400, x: 360, y: 260),
        points: [],
      );
      expect(steepArc.isHighPerspectiveAngle, isTrue);
      expect(steepArc.arcPillLabel(), 'HIGH ARC');
      expect(steepArc.arcMetricValue(), 'HIGH');
      expect(steepArc.arcMetricValue(isZh: true), '高弧');
    });

    test('soft-anchored quadratic fit tracks perspective deceleration accurately despite hand offset', () {
      // Simulate oblique rear shot with horizontal perspective deceleration (ax < 0)
      const releaseTs = 1000;
      const trueCx = 420.0;
      const trueVx = -240.0;
      const trueAx = 70.0; // decelerates leftward magnitude as ball flies deeper
      const trueCy = 520.0;
      const trueVy = -460.0;
      const trueAy = 420.0;

      final detections = [
        for (var i = 1; i <= 9; i++)
          BallDetection(
            timestampMs: releaseTs + i * 90,
            x: trueCx + trueVx * (i * 0.09) + trueAx * pow(i * 0.09, 2),
            y: trueCy + trueVy * (i * 0.09) + trueAy * pow(i * 0.09, 2),
            radiusPx: 10,
            confidence: 0.9,
          ),
      ];

      // Hand anchor intentionally offset by ~25px
      final arc = BallTrajectoryFitter.fitFromDetections(
        detections: detections,
        releaseTimestampMs: releaseTs,
        releaseX: trueCx + 24.0,
        releaseY: trueCy + 10.0,
        imageWidth: 720,
        imageHeight: 1280,
        facingSign: -1,
        torsoLen: 140,
      );

      expect(arc, isNotNull);
      expect(arc!.isEstimated, isFalse);
      final lastDet = detections.last;
      final closest = arc.points.reduce(
        (a, b) =>
            (a.timestampMs - lastDet.timestampMs).abs() <=
                    (b.timestampMs - lastDet.timestampMs).abs()
                ? a
                : b,
      );
      final errPx = sqrt(
        pow(closest.x - lastDet.x, 2) + pow(closest.y - lastDet.y, 2),
      );
      expect(errPx, lessThanOrEqualTo(10.0));
    });

    test('BallBlobDetector detects warm-brown basketball crossing green foliage', () {
      const w = 240;
      const h = 320;
      final prev = Uint8List(w * h * 4);
      final curr = Uint8List(w * h * 4);

      // Green outdoor tree canopy background (R=55, G=128, B=52)
      for (var i = 0; i < w * h * 4; i += 4) {
        prev[i] = 55;
        prev[i + 1] = 128;
        prev[i + 2] = 52;
        prev[i + 3] = 255;
        curr[i] = 55;
        curr[i + 1] = 128;
        curr[i + 2] = 52;
        curr[i + 3] = 255;
      }

      // Draw warm-brown moving ball (r=5) centered at (110, 140)
      const targetX = 110;
      const targetY = 140;
      const r = 5;
      for (var y = targetY - r; y <= targetY + r; y++) {
        for (var x = targetX - r; x <= targetX + r; x++) {
          if (pow(x - targetX, 2) + pow(y - targetY, 2) <= r * r) {
            final idx = (y * w + x) * 4;
            curr[idx] = 152;
            curr[idx + 1] = 84;
            curr[idx + 2] = 38;
          }
        }
      }

      final det = BallBlobDetector.detectBestCandidate(
        currRgba: curr,
        prevRgba: prev,
        width: w,
        height: h,
        timestampMs: 1350,
        fullImageWidth: 480,
        fullImageHeight: 640,
        roiMinX: 50,
        roiMaxX: 190,
        roiMinY: 80,
        roiMaxY: 220,
        expectedRadiusPx: 5,
      );

      expect(det, isNotNull);
      expect(det!.x, closeTo(220.0, 8.0));
      expect(det.y, closeTo(280.0, 8.0));
    });
  });
}
