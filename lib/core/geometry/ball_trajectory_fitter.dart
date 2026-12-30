import 'dart:math';
import 'dart:typed_data';

import '../models/shot_metrics.dart';

/// Single candidate basketball detection mapped to full video frame coordinates.
class BallDetection {
  final int timestampMs;
  final double x;
  final double y;
  final double radiusPx;
  final double confidence;

  const BallDetection({
    required this.timestampMs,
    required this.x,
    required this.y,
    required this.radiusPx,
    required this.confidence,
  });
}

/// One sampled point along a fitted parabolic shot arc.
class BallTrajectoryPoint {
  final int timestampMs;
  final double x;
  final double y;

  const BallTrajectoryPoint({
    required this.timestampMs,
    required this.x,
    required this.y,
  });

  Map<String, dynamic> toJson() => {
        'timestampMs': timestampMs,
        'x': x,
        'y': y,
      };

  factory BallTrajectoryPoint.fromJson(Map<String, dynamic> json) {
    return BallTrajectoryPoint(
      timestampMs: (json['timestampMs'] as num).toInt(),
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
    );
  }
}

/// Fitted post-release basketball arc persisted inside [ShotAnalysis].
class BallArcTrajectory {
  final int releaseTimestampMs;
  final int endTimestampMs;
  final double imageWidth;
  final double imageHeight;
  final double launchAngleDeg;
  final bool isEstimated;
  final double confidence;
  final BallTrajectoryPoint apexPoint;
  final List<BallTrajectoryPoint> points;

  const BallArcTrajectory({
    required this.releaseTimestampMs,
    required this.endTimestampMs,
    required this.imageWidth,
    required this.imageHeight,
    required this.launchAngleDeg,
    required this.isEstimated,
    required this.confidence,
    required this.apexPoint,
    required this.points,
  });

  /// True when a tracked arc appears steeper than `62°` due to an oblique
  /// rear camera foreshortening horizontal flight speed in 2D projection.
  bool get isHighPerspectiveAngle => !isEstimated && launchAngleDeg > 62.0;

  /// Human-readable pill label for HUD and video callouts.
  String arcPillLabel() {
    if (isEstimated) return 'EST. ARC ${launchAngleDeg.round()}°';
    if (isHighPerspectiveAngle) return 'HIGH ARC';
    return 'ARC ${launchAngleDeg.round()}°';
  }

  /// Compact metric value for broadcast stat bars and end-cards.
  String arcMetricValue({bool isZh = false}) {
    if (isHighPerspectiveAngle) return isZh ? '高弧' : 'HIGH';
    return '${launchAngleDeg.round()}°';
  }

  /// Returns all sampled trajectory points at or before [timestampMs].
  List<BallTrajectoryPoint> pointsUpTo(int timestampMs) {
    if (points.isEmpty || timestampMs < releaseTimestampMs) return const [];
    final result = <BallTrajectoryPoint>[];
    for (final pt in points) {
      if (pt.timestampMs <= timestampMs) {
        result.add(pt);
      } else {
        break;
      }
    }
    if (result.isEmpty) return [points.first];
    return result;
  }

  Map<String, dynamic> toJson() => {
        'releaseTimestampMs': releaseTimestampMs,
        'endTimestampMs': endTimestampMs,
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'launchAngleDeg': launchAngleDeg,
        'isEstimated': isEstimated,
        'confidence': confidence,
        'apexPoint': apexPoint.toJson(),
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory BallArcTrajectory.fromJson(Map<String, dynamic> json) {
    return BallArcTrajectory(
      releaseTimestampMs: (json['releaseTimestampMs'] as num).toInt(),
      endTimestampMs: (json['endTimestampMs'] as num).toInt(),
      imageWidth: (json['imageWidth'] as num).toDouble(),
      imageHeight: (json['imageHeight'] as num).toDouble(),
      launchAngleDeg: (json['launchAngleDeg'] as num).toDouble(),
      isEstimated: json['isEstimated'] as bool? ?? false,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      apexPoint:
          BallTrajectoryPoint.fromJson(json['apexPoint'] as Map<String, dynamic>),
      points: (json['points'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(BallTrajectoryPoint.fromJson)
          .toList(),
    );
  }
}

/// Pure-Dart lightweight frame-differencing + basketball color/compactness
/// detector operating on downscaled RGBA pixel buffers.
class BallBlobDetector {
  BallBlobDetector._();

  static BallDetection? detectBestCandidate({
    required Uint8List currRgba,
    required Uint8List prevRgba,
    required int width,
    required int height,
    required int timestampMs,
    required double fullImageWidth,
    required double fullImageHeight,
    required double roiMinX,
    required double roiMaxX,
    required double roiMinY,
    required double roiMaxY,
    required double expectedRadiusPx,
    double? predictedX,
    double? predictedY,
  }) {
    if (width <= 0 || height <= 0) return null;
    final expectedBytes = width * height * 4;
    if (currRgba.length < expectedBytes || prevRgba.length < expectedBytes) {
      return null;
    }

    final minX = roiMinX.floor().clamp(0, width - 1);
    final maxX = roiMaxX.ceil().clamp(minX, width - 1);
    final minY = roiMinY.floor().clamp(0, height - 1);
    final maxY = roiMaxY.ceil().clamp(minY, height - 1);
    if (maxX - minX < 4 || maxY - minY < 4) return null;

    const cellSize = 3;
    final gridW = (width / cellSize).ceil();
    final gridH = (height / cellSize).ceil();
    final cellEnergy = Float32List(gridW * gridH);
    final cellOrange = Float32List(gridW * gridH);
    final cellCount = Int32List(gridW * gridH);
    final cellSumX = Float32List(gridW * gridH);
    final cellSumY = Float32List(gridW * gridH);

    for (var y = minY; y <= maxY; y++) {
      final rowOffset = y * width * 4;
      final gy = y ~/ cellSize;
      for (var x = minX; x <= maxX; x++) {
        final idx = rowOffset + x * 4;
        final r = currRgba[idx];
        final g = currRgba[idx + 1];
        final b = currRgba[idx + 2];

        final pr = prevRgba[idx];
        final pg = prevRgba[idx + 1];
        final pb = prevRgba[idx + 2];

        final dr = (r - pr).abs();
        final dg = (g - pg).abs();
        final db = (b - pb).abs();
        final motion = (dr + dg + db) / 3.0;
        if (motion < 12.0) continue;

        final prevLuma = 0.299 * pr + 0.587 * pg + 0.114 * pb;
        final currLuma = 0.299 * r + 0.587 * g + 0.114 * b;

        // Indoor bright orange OR outdoor shadowed/backlit warm brown ball.
        final isBrightOrange = r > 90 && r > b + 24 && r > g + 8 && g > b + 6;
        final isWarmBrown = r > 52 && r >= b + 12 && r >= g + 4;
        final orangeScore = isBrightOrange
            ? (((r - b) / max(1, r)) * ((r - g + 20) / 90.0)).clamp(0.0, 1.0)
            : (isWarmBrown
                ? (((r - b) / max(1, r)) * 0.72).clamp(0.0, 0.72)
                : 0.0);

        // Dark compact silhouette crossing a bright sky background.
        final isDarkAgainstSky =
            prevLuma > 120.0 && pb >= pr - 15 && (prevLuma - currLuma) > 28.0;

        final double weight;
        if (orangeScore >= 0.20) {
          weight = (motion / 255.0) * (1.2 + orangeScore * 2.5);
        } else if (isDarkAgainstSky) {
          weight = (motion / 255.0) * 1.9;
        } else if (motion >= 34.0) {
          weight = (motion / 255.0) * 0.55;
        } else {
          continue;
        }

        final cellIdx = gy * gridW + (x ~/ cellSize);
        cellEnergy[cellIdx] += weight;
        cellOrange[cellIdx] += isDarkAgainstSky ? max(orangeScore, 0.45) : orangeScore;
        cellCount[cellIdx] += 1;
        cellSumX[cellIdx] += x * weight;
        cellSumY[cellIdx] += y * weight;
      }
    }

    // Score each active cell neighborhood to capture compact ball-sized blobs.
    final radiusClamped = expectedRadiusPx.clamp(3.0, 26.0);
    final neighborR = max(1, (radiusClamped / cellSize).ceil());
    final maxAreaPx = pi * pow(radiusClamped * 2.8, 2);
    final minAreaPx = max(4.0, pi * pow(radiusClamped * 0.30, 2));

    var bestScore = 0.0;
    var bestCx = 0.0;
    var bestCy = 0.0;
    var bestConf = 0.0;

    final minGy = minY ~/ cellSize;
    final maxGy = maxY ~/ cellSize;
    final minGx = minX ~/ cellSize;
    final maxGx = maxX ~/ cellSize;

    for (var gy = minGy; gy <= maxGy; gy++) {
      for (var gx = minGx; gx <= maxGx; gx++) {
        final centerIdx = gy * gridW + gx;
        if (cellEnergy[centerIdx] <= 0.15) continue;

        var totalEnergy = 0.0;
        var totalOrange = 0.0;
        var totalCount = 0;
        var sumX = 0.0;
        var sumY = 0.0;
        var activeCells = 0;

        final y0 = max(0, gy - neighborR);
        final y1 = min(gridH - 1, gy + neighborR);
        final x0 = max(0, gx - neighborR);
        final x1 = min(gridW - 1, gx + neighborR);
        for (var ny = y0; ny <= y1; ny++) {
          for (var nx = x0; nx <= x1; nx++) {
            final ni = ny * gridW + nx;
            final e = cellEnergy[ni];
            if (e <= 0) continue;
            totalEnergy += e;
            totalOrange += cellOrange[ni];
            totalCount += cellCount[ni];
            sumX += cellSumX[ni];
            sumY += cellSumY[ni];
            activeCells++;
          }
        }

        if (totalCount < minAreaPx || totalCount > maxAreaPx) continue;
        if (totalEnergy < 0.85) continue;

        final cx = sumX / totalEnergy;
        final cy = sumY / totalEnergy;

        // Compactness favors round blobs over elongated arms/torsos.
        final cellSpan = (2 * neighborR + 1) * (2 * neighborR + 1);
        final density = totalCount / max(1.0, activeCells * cellSize * cellSize);
        final compactness =
            (density.clamp(0.15, 1.0)) * (1.0 - (activeCells / (cellSpan * 1.4)).clamp(0.0, 0.55));
        final orangeMean = totalOrange / max(1, totalCount);

        var proximityFactor = 1.0;
        if (predictedX != null && predictedY != null) {
          final dist = sqrt(pow(cx - predictedX, 2) + pow(cy - predictedY, 2));
          final sigma = max(24.0, radiusClamped * 5.0);
          proximityFactor = 0.55 + 0.75 * exp(-(dist * dist) / (2.0 * sigma * sigma));
        }

        final score = totalEnergy * (0.7 + orangeMean * 1.8) * compactness * proximityFactor;
        if (score > bestScore) {
          bestScore = score;
          bestCx = cx;
          bestCy = cy;
          bestConf = (score / 18.0).clamp(0.25, 0.98);
        }
      }
    }

    if (bestScore <= 0.0) return null;

    final scaleX = fullImageWidth / width;
    final scaleY = fullImageHeight / height;
    return BallDetection(
      timestampMs: timestampMs,
      x: bestCx * scaleX,
      y: bestCy * scaleY,
      radiusPx: radiusClamped * ((scaleX + scaleY) / 2.0),
      confidence: bestConf,
    );
  }
}

/// Pure-Dart RANSAC parabolic trajectory fitter anchored at the release hand.
///
/// Image coordinates use `+Y` downward, so an upward launch has `vy < 0` and
/// gravity acceleration `a = g/2 > 0` in `y(t) = y0 + vy * t + a * t^2`.
class BallTrajectoryFitter {
  BallTrajectoryFitter._();

  static const double _minVxPxPerSec = 15.0;
  static const double _minUpwardVy = -20.0;
  static const double _minGravityTerm = 80.0;
  static const double _maxGravityTerm = 4500.0;
  static const double _minLaunchAngleDeg = 25.0;
  static const double _maxLaunchAngleDeg = 78.0;

  /// Fits a smooth parabola anchored at `(releaseX, releaseY)` at [releaseTimestampMs]
  /// from raw [detections]. Returns `null` when fewer than 3 physically valid
  /// inliers agree on one trajectory.
  static BallArcTrajectory? fitFromDetections({
    required List<BallDetection> detections,
    required int releaseTimestampMs,
    required double releaseX,
    required double releaseY,
    required double imageWidth,
    required double imageHeight,
    required int facingSign,
    double torsoLen = 180.0,
  }) {
    final valid = detections
        .where((d) => d.timestampMs > releaseTimestampMs + 25)
        .toList()
      ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));

    if (valid.length < 3) return null;

    final sign = facingSign >= 0 ? 1.0 : -1.0;
    final inlierThreshold = max(18.0, torsoLen * 0.14);
    final sqThreshold = inlierThreshold * inlierThreshold;

    _ParabolaParams? bestParams;
    var bestInliers = <BallDetection>[];
    var bestSse = double.infinity;

    for (var i = 0; i < valid.length; i++) {
      for (var j = i + 1; j < valid.length; j++) {
        final d1 = valid[i];
        final d2 = valid[j];
        final t1 = (d1.timestampMs - releaseTimestampMs) / 1000.0;
        final t2 = (d2.timestampMs - releaseTimestampMs) / 1000.0;
        if (t1 < 0.03 || t2 - t1 < 0.03) continue;

        final det = t1 * t2 * (t2 - t1);
        if (det.abs() < 1e-6) continue;

        final dx1 = d1.x - releaseX;
        final dx2 = d2.x - releaseX;
        final vx = (t1 * dx1 + t2 * dx2) / (t1 * t1 + t2 * t2);

        final dy1 = d1.y - releaseY;
        final dy2 = d2.y - releaseY;
        final vy = (dy1 * t2 * t2 - dy2 * t1 * t1) / det;
        final a = (t1 * dy2 - t2 * dy1) / det;

        final candidate = _ParabolaParams(vx: vx, vy: vy, a: a);
        if (!_isPhysicallyValid(candidate, sign)) continue;

        final inliers = <BallDetection>[];
        var sse = 0.0;
        for (final d in valid) {
          final t = (d.timestampMs - releaseTimestampMs) / 1000.0;
          final px = releaseX + candidate.vx * t;
          final py = releaseY + candidate.vy * t + candidate.a * t * t;
          final sqDist = (px - d.x) * (px - d.x) + (py - d.y) * (py - d.y);
          if (sqDist <= sqThreshold) {
            inliers.add(d);
            sse += sqDist;
          }
        }

        if (inliers.length > bestInliers.length ||
            (inliers.length == bestInliers.length && sse < bestSse)) {
          bestInliers = inliers;
          bestSse = sse;
          bestParams = candidate;
        }
      }
    }

    if (bestParams == null || bestInliers.length < 3) return null;

    // Refine with closed-form least squares over all inliers.
    final refined = _refineLeastSquares(
      inliers: bestInliers,
      releaseTimestampMs: releaseTimestampMs,
      releaseX: releaseX,
      releaseY: releaseY,
    );
    final finalParams =
        (refined != null && _isPhysicallyValid(refined, sign)) ? refined : bestParams;

    final launchAngleDeg = _launchAngleDeg(finalParams);
    final lastInlierT =
        (bestInliers.last.timestampMs - releaseTimestampMs) / 1000.0;
    final apexT = max(0.08, -finalParams.vy / (2.0 * finalParams.a));
    final maxFlightSec = min(1.35, max(lastInlierT + 0.35, apexT * 2.0));

    final points = _sampleCurve(
      releaseTimestampMs: releaseTimestampMs,
      releaseX: releaseX,
      releaseY: releaseY,
      params: finalParams,
      maxFlightSec: maxFlightSec,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
    if (points.length < 2) return null;

    final clampedApexT = apexT.clamp(0.0, (points.last.timestampMs - releaseTimestampMs) / 1000.0);
    final apexPoint = BallTrajectoryPoint(
      timestampMs: releaseTimestampMs + (clampedApexT * 1000.0).round(),
      x: releaseX + finalParams.vx * clampedApexT,
      y: releaseY + finalParams.vy * clampedApexT + finalParams.a * clampedApexT * clampedApexT,
    );

    final inlierRatio = bestInliers.length / max(1, valid.length);
    final meanConf =
        bestInliers.fold<double>(0.0, (s, d) => s + d.confidence) / bestInliers.length;
    final confidence = ((0.55 * inlierRatio) + (0.45 * meanConf)).clamp(0.35, 0.99);

    return BallArcTrajectory(
      releaseTimestampMs: releaseTimestampMs,
      endTimestampMs: points.last.timestampMs,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      launchAngleDeg: launchAngleDeg,
      isEstimated: false,
      confidence: confidence,
      apexPoint: apexPoint,
      points: points,
    );
  }

  /// Constructs a clean kinematic arc from release pose parameters when ball
  /// detections are unavailable (e.g., severe backlight, clip cut, or Demo Shot).
  static BallArcTrajectory buildEstimatedFallback({
    required ShotMetrics metrics,
    required int releaseTimestampMs,
    required double releaseX,
    required double releaseY,
    required double imageWidth,
    required double imageHeight,
    required int facingSign,
    double torsoLen = 180.0,
    bool markAsEstimated = true,
    double? launchAngleOverrideDeg,
  }) {
    final sign = facingSign >= 0 ? 1.0 : -1.0;
    final derivedAngle =
        (43.0 + (metrics.releaseExtensionAngle - 145.0) * (10.0 / 30.0))
            .clamp(36.0, 58.0);
    final angleDeg = (launchAngleOverrideDeg ?? derivedAngle).clamp(32.0, 62.0);
    final angleRad = angleDeg * pi / 180.0;

    final spanX = (torsoLen * 2.1).clamp(imageWidth * 0.22, imageWidth * 0.48);
    const flightSec = 0.95;
    final vxAbs = spanX / flightSec;
    final vx = sign * vxAbs;
    final vy = -vxAbs * tan(angleRad);
    // Place apex around 48% of the rendered flight window so the arc crests cleanly in frame.
    final a = -vy / (2.0 * 0.48 * flightSec);

    final params = _ParabolaParams(vx: vx, vy: vy, a: a);
    final points = _sampleCurve(
      releaseTimestampMs: releaseTimestampMs,
      releaseX: releaseX,
      releaseY: releaseY,
      params: params,
      maxFlightSec: flightSec,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );

    final safePoints = points.length >= 2
        ? points
        : [
            BallTrajectoryPoint(
              timestampMs: releaseTimestampMs,
              x: releaseX,
              y: releaseY,
            ),
            BallTrajectoryPoint(
              timestampMs: releaseTimestampMs + 400,
              x: (releaseX + sign * 80.0).clamp(0.0, imageWidth),
              y: max(0.0, releaseY - 90.0),
            ),
          ];

    final apex = safePoints.reduce((p, q) => p.y <= q.y ? p : q);

    return BallArcTrajectory(
      releaseTimestampMs: releaseTimestampMs,
      endTimestampMs: safePoints.last.timestampMs,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      launchAngleDeg: angleDeg,
      isEstimated: markAsEstimated,
      confidence: markAsEstimated ? 0.35 : 0.95,
      apexPoint: apex,
      points: safePoints,
    );
  }

  static _ParabolaParams? _refineLeastSquares({
    required List<BallDetection> inliers,
    required int releaseTimestampMs,
    required double releaseX,
    required double releaseY,
  }) {
    var sumT2 = 0.0;
    var sumT3 = 0.0;
    var sumT4 = 0.0;
    var sumTDx = 0.0;
    var sumTDy = 0.0;
    var sumT2Dy = 0.0;

    for (final d in inliers) {
      final t = (d.timestampMs - releaseTimestampMs) / 1000.0;
      final t2 = t * t;
      final dx = d.x - releaseX;
      final dy = d.y - releaseY;
      sumT2 += t2;
      sumT3 += t2 * t;
      sumT4 += t2 * t2;
      sumTDx += t * dx;
      sumTDy += t * dy;
      sumT2Dy += t2 * dy;
    }

    if (sumT2 <= 1e-9) return null;
    final det = sumT2 * sumT4 - sumT3 * sumT3;
    if (det.abs() <= 1e-9) return null;

    final vx = sumTDx / sumT2;
    final vy = (sumT4 * sumTDy - sumT3 * sumT2Dy) / det;
    final a = (sumT2 * sumT2Dy - sumT3 * sumTDy) / det;
    return _ParabolaParams(vx: vx, vy: vy, a: a);
  }

  static bool _isPhysicallyValid(_ParabolaParams p, double facingSign) {
    if (facingSign >= 0 && p.vx < _minVxPxPerSec) return false;
    if (facingSign < 0 && p.vx > -_minVxPxPerSec) return false;
    if (p.vy >= _minUpwardVy) return false;
    if (p.a < _minGravityTerm || p.a > _maxGravityTerm) return false;
    final angle = _launchAngleDeg(p);
    return angle >= _minLaunchAngleDeg && angle <= _maxLaunchAngleDeg;
  }

  static double _launchAngleDeg(_ParabolaParams p) =>
      atan2(-p.vy, p.vx.abs()) * 180.0 / pi;

  static List<BallTrajectoryPoint> _sampleCurve({
    required int releaseTimestampMs,
    required double releaseX,
    required double releaseY,
    required _ParabolaParams params,
    required double maxFlightSec,
    required double imageWidth,
    required double imageHeight,
  }) {
    final points = <BallTrajectoryPoint>[];
    final maxMs = (maxFlightSec * 1000.0).round();
    const stepMs = 25;

    final minX = -imageWidth * 0.08;
    final maxX = imageWidth * 1.08;
    final minY = -imageHeight * 0.08;
    final maxY = imageHeight * 1.08;

    for (var ms = 0; ms <= maxMs; ms += stepMs) {
      final t = ms / 1000.0;
      final x = releaseX + params.vx * t;
      final y = releaseY + params.vy * t + params.a * t * t;
      if (ms > 0 && (x < minX || x > maxX || y < minY || y > maxY)) {
        break;
      }
      points.add(
        BallTrajectoryPoint(
          timestampMs: releaseTimestampMs + ms,
          x: x,
          y: y,
        ),
      );
    }

    return points;
  }
}

class _ParabolaParams {
  final double vx;
  final double vy;
  final double a;

  const _ParabolaParams({
    required this.vx,
    required this.vy,
    required this.a,
  });
}
