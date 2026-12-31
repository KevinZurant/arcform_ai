import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../geometry/ball_trajectory_fitter.dart';
import '../geometry/geometry_math.dart';
import '../geometry/pose_point.dart';
import '../geometry/pro_ghost_generator.dart';
import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'video_frame_extractor.dart';

/// Tracks the basketball in a bounded post-release frame window using
/// downscaled RGBA frame differencing + orange/compactness scoring and fits a
/// smooth parabola via [BallTrajectoryFitter].
///
/// Falls back cleanly to a kinematic estimated arc when the ball exits frame
/// quickly or lighting prevents reliable detection.
class BallTrajectoryTracker {
  static const int _targetDecodeWidth = 480;
  static const int _maxPostReleaseFrames = 26;

  const BallTrajectoryTracker();

  Future<BallArcTrajectory?> trackFromExtractedFrames({
    required List<ExtractedFrame> extractedFrames,
    required List<PoseFrame> poseFrames,
    required ShotMetrics metrics,
    required ShootingHand hand,
  }) async {
    if (extractedFrames.isEmpty || poseFrames.isEmpty) return null;

    final maxIdx = min(extractedFrames.length, poseFrames.length) - 1;
    final relIdx = metrics.releaseIndex.clamp(0, maxIdx);
    final relPose = poseFrames[relIdx];

    final isRight = hand == ShootingHand.right;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;

    final wrist = relPose[wristId];
    final shoulder = relPose[shoulderId];
    if (!GeometryMath.isVisible(wrist)) return null;

    final facingSign =
        ProGhostGenerator.detectFacingSign(poseFrames, relIdx, hand);
    final props = ProGhostGenerator.measureSequence(poseFrames, hand);
    final torsoLen = props.torsoLen;
    final fullW = relPose.imageWidth <= 0 ? 720.0 : relPose.imageWidth;
    final fullH = relPose.imageHeight <= 0 ? 1280.0 : relPose.imageHeight;
    final releaseTs = relPose.timestampMs;

    // Slight fingertip offset upward/forward from wrist center.
    final sign = facingSign >= 0 ? 1.0 : -1.0;
    final releaseX = wrist!.x + sign * torsoLen * 0.08;
    final releaseY = wrist.y - torsoLen * 0.14;

    if (kIsWeb) {
      return BallTrajectoryFitter.buildEstimatedFallback(
        metrics: metrics,
        releaseTimestampMs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        imageWidth: fullW,
        imageHeight: fullH,
        facingSign: facingSign,
        torsoLen: torsoLen,
      );
    }

    final startIdx = max(0, relIdx - 1);
    final endIdx = min(maxIdx, relIdx + _maxPostReleaseFrames);
    final detections = <BallDetection>[];

    Uint8List? prevRgba;
    int prevW = 0;
    int prevH = 0;
    BallDetection? prevDet;
    BallDetection? lastDet;

    try {
      for (var i = startIdx; i <= endIdx; i++) {
        final decoded = await _decodeDownscaledRgba(extractedFrames[i].path);
        if (decoded == null) continue;

        final currW = decoded.width;
        final currH = decoded.height;
        final scaleX = currW / fullW;
        final scaleY = currH / fullH;

        if (prevRgba != null &&
            prevW == currW &&
            prevH == currH &&
            i >= relIdx) {
          final currTs = extractedFrames[i].timestampMs;
          final elapsedSec = max(0.0, (currTs - releaseTs) / 1000.0);
          final expectedRadius = (torsoLen * 0.13 * scaleX).clamp(4.0, 22.0);

          final wristScaledX = releaseX * scaleX;
          final wristScaledY = releaseY * scaleY;

          // Expand ROI forward and downward during late descent toward the hoop.
          final forwardReach = currW * (0.18 + elapsedSec * 0.55);
          final backwardSlack = currW * 0.08;
          final roiMinX = facingSign >= 0
              ? wristScaledX - backwardSlack
              : wristScaledX - forwardReach;
          final roiMaxX = facingSign >= 0
              ? wristScaledX + forwardReach
              : wristScaledX + backwardSlack;

          final roiMinY =
              max(0.0, wristScaledY - currH * (0.45 + elapsedSec * 0.30));
          final shoulderY = GeometryMath.isVisible(shoulder)
              ? shoulder!.y * scaleY
              : wristScaledY + currH * 0.12;
          final descentReachY = elapsedSec > 0.40
              ? wristScaledY + currH * 0.36
              : wristScaledY + currH * 0.22;
          final roiMaxY = min(currH - 1.0, max(shoulderY, descentReachY));

          double? predX;
          double? predY;
          if (prevDet != null && lastDet != null) {
            final dtPrev = lastDet.timestampMs - prevDet.timestampMs;
            if (dtPrev > 0) {
              final dtNext = currTs - lastDet.timestampMs;
              final ratio = (dtNext / dtPrev).clamp(0.3, 2.2);
              predX = (lastDet.x + (lastDet.x - prevDet.x) * ratio) * scaleX;
              predY = (lastDet.y + (lastDet.y - prevDet.y) * ratio) * scaleY;
            }
          } else if (lastDet != null) {
            predX = lastDet.x * scaleX;
            predY = lastDet.y * scaleY;
          }

          final candidate = BallBlobDetector.detectBestCandidate(
            currRgba: decoded.bytes,
            prevRgba: prevRgba,
            width: currW,
            height: currH,
            timestampMs: currTs,
            fullImageWidth: fullW,
            fullImageHeight: fullH,
            roiMinX: roiMinX,
            roiMaxX: roiMaxX,
            roiMinY: roiMinY,
            roiMaxY: roiMaxY,
            expectedRadiusPx: expectedRadius,
            predictedX: predX,
            predictedY: predY,
          );

          if (candidate != null && candidate.confidence >= 0.30) {
            detections.add(candidate);
            prevDet = lastDet;
            lastDet = candidate;
          }
        }

        prevRgba = decoded.bytes;
        prevW = currW;
        prevH = currH;
      }

      final fitted = BallTrajectoryFitter.fitFromDetections(
        detections: detections,
        releaseTimestampMs: releaseTs,
        releaseX: releaseX,
        releaseY: releaseY,
        imageWidth: fullW,
        imageHeight: fullH,
        facingSign: facingSign,
        torsoLen: torsoLen,
      );
      if (fitted != null) return fitted;
    } catch (e) {
      debugPrint('BallTrajectoryTracker fallback due to error: $e');
    }

    return BallTrajectoryFitter.buildEstimatedFallback(
      metrics: metrics,
      releaseTimestampMs: releaseTs,
      releaseX: releaseX,
      releaseY: releaseY,
      imageWidth: fullW,
      imageHeight: fullH,
      facingSign: facingSign,
      torsoLen: torsoLen,
    );
  }

  Future<_RgbaFrame?> _decodeDownscaledRgba(String path) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _targetDecodeWidth,
      );
      final info = await codec.getNextFrame();
      image = info.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      return _RgbaFrame(
        bytes: data.buffer.asUint8List(),
        width: image.width,
        height: image.height,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}

class _RgbaFrame {
  final Uint8List bytes;
  final int width;
  final int height;

  const _RgbaFrame({
    required this.bytes,
    required this.width,
    required this.height,
  });
}
