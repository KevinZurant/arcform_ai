import 'dart:math';

import 'ball_trajectory_fitter.dart';
import 'geometry_math.dart';
import 'pose_point.dart';

/// Exact scale/offset transform shared identically by the exported background
/// video frame and [PoseHudPainter] so smart-zoomed footage stays pixel-locked.
class SmartViewportTransform {
  final double scale;
  final double offsetX;
  final double offsetY;
  final double zoomFactor;

  const SmartViewportTransform({
    required this.scale,
    required this.offsetX,
    required this.offsetY,
    required this.zoomFactor,
  });
}

/// Pure-Dart framing solver that zooms gently into distant shooter + ball-arc
/// bounding boxes while guaranteeing full-bleed coverage with zero black edges.
class SmartFrameCropper {
  SmartFrameCropper._();

  static SmartViewportTransform compute({
    required List<PoseFrame> frames,
    required BallArcTrajectory? ballArc,
    required double srcWidth,
    required double srcHeight,
    required double dstWidth,
    required double dstHeight,
    required double torsoLen,
    required bool useCover,
  }) {
    final baseScale = useCover
        ? max(dstWidth / srcWidth, dstHeight / srcHeight)
        : min(dstWidth / srcWidth, dstHeight / srcHeight);
    final baseOffsetX = (dstWidth - srcWidth * baseScale) / 2.0;
    final baseOffsetY = (dstHeight - srcHeight * baseScale) / 2.0;

    if (!useCover) {
      return SmartViewportTransform(
        scale: baseScale,
        offsetX: baseOffsetX,
        offsetY: baseOffsetY,
        zoomFactor: 1.0,
      );
    }

    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;

    void include(double x, double y) {
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    for (final frame in frames) {
      for (final pt in frame.landmarks.values) {
        if (GeometryMath.isVisible(pt)) {
          include(pt.x, pt.y);
        }
      }
    }

    if (ballArc != null) {
      for (final pt in ballArc.points) {
        include(pt.x, pt.y);
      }
    }

    if (!minX.isFinite || !maxX.isFinite || maxX <= minX || maxY <= minY) {
      return SmartViewportTransform(
        scale: baseScale,
        offsetX: baseOffsetX,
        offsetY: baseOffsetY,
        zoomFactor: 1.0,
      );
    }

    final rawW = maxX - minX;
    final rawH = maxY - minY;
    final padX = max(torsoLen * 0.55, rawW * 0.16);
    final padY = max(torsoLen * 0.45, rawH * 0.14);

    minX = (minX - padX).clamp(0.0, srcWidth).toDouble();
    maxX = (maxX + padX).clamp(0.0, srcWidth).toDouble();
    minY = (minY - padY).clamp(0.0, srcHeight).toDouble();
    maxY = (maxY + padY).clamp(0.0, srcHeight).toDouble();

    final boxW = max(1.0, maxX - minX);
    final boxH = max(1.0, maxY - minY);

    // Safe area inside logical 544×960 reel avoiding top bar and frosted bottom card.
    final sx = dstWidth / 544.0;
    final sy = dstHeight / 960.0;
    final safeW = 496.0 * sx;
    final safeH = 666.0 * sy;
    final safeCenterX = 272.0 * sx;
    final safeCenterY = 461.0 * sy;

    final fitBoxScale = min(safeW / boxW, safeH / boxH);
    final zoomFactor = (fitBoxScale / baseScale).clamp(1.0, 1.55).toDouble();
    final finalScale = baseScale * zoomFactor;

    final boxCenterX = (minX + maxX) / 2.0;
    final boxCenterY = (minY + maxY) / 2.0;

    final rawOffsetX = safeCenterX - boxCenterX * finalScale;
    final rawOffsetY = safeCenterY - boxCenterY * finalScale;

    final minOffsetX = dstWidth - srcWidth * finalScale;
    final minOffsetY = dstHeight - srcHeight * finalScale;

    final offsetX =
        minOffsetX <= 0 ? rawOffsetX.clamp(minOffsetX, 0.0).toDouble() : minOffsetX / 2.0;
    final offsetY =
        minOffsetY <= 0 ? rawOffsetY.clamp(minOffsetY, 0.0).toDouble() : minOffsetY / 2.0;

    return SmartViewportTransform(
      scale: finalScale,
      offsetX: offsetX,
      offsetY: offsetY,
      zoomFactor: zoomFactor,
    );
  }
}
