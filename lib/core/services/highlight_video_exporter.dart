import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/theme.dart';
import '../../features/playback_hud/pose_hud_painter.dart';
import '../geometry/ball_trajectory_fitter.dart';
import '../geometry/geometry_math.dart';
import '../geometry/pose_point.dart';
import '../geometry/pose_sequence_smoother.dart';
import '../geometry/pro_archetype_matcher.dart';
import '../geometry/pro_ghost_generator.dart';
import '../geometry/shot_phase_detector.dart';
import '../models/shooting_hand.dart';
import '../models/shot_analysis.dart';
import 'video_frame_extractor.dart';

/// Composites a slow-motion vertical highlight clip (skeleton HUD + optional
/// Pro Form Ghost + broadcast score/metrics bar + optional watermark) and
/// encodes it into an H.264 MP4 via the native `VideoHighlightExporter` channel.
class HighlightVideoExporter {
  static const int exportWidth = 544;
  static const int exportHeight = 960;
  static const int exportFps = 10;
  static const MethodChannel _channel =
      MethodChannel('com.arcform.shotcoach/video_exporter');

  final VideoFrameExtractor _frameExtractor;

  HighlightVideoExporter({VideoFrameExtractor? frameExtractor})
      : _frameExtractor =
            frameExtractor ?? const MethodChannelVideoFrameExtractor();

  Future<String> exportHighlightMp4({
    required ShotAnalysis analysis,
    required bool includeGhost,
    required bool includeWatermark,
    required String setLabel,
    required String releaseLabel,
    required String followThroughLabel,
    required String liveLabel,
    bool includeArc = true,
    BallArcTrajectory? ballArc,
    ProShootingArchetype? archetype,
    int? matchPercent,
    void Function(double progress, String stage)? onProgress,
  }) async {
    if (kIsWeb) {
      throw const VideoExportException(
        'MP4 highlight export is available on Android and iOS devices.',
      );
    }

    if (analysis.frames.isEmpty) {
      throw const VideoExportException('No pose frames available to export.');
    }

    final frames = PoseSequenceSmoother.fillShortGaps(analysis.frames);
    final metrics = analysis.metrics;
    final window = ShotPhaseDetector.computeShotWindow(frames, metrics);
    final startIdx = window.startIndex;
    final endIdx = window.endIndex;
    final windowIndices = <int>[
      for (var i = startIdx; i <= endIdx; i++) i,
    ];
    if (windowIndices.isEmpty) {
      throw const VideoExportException('Shot window is empty.');
    }

    final workDir = await getTemporaryDirectory();
    final runDir = Directory(
      '${workDir.path}/arcform_export_${DateTime.now().millisecondsSinceEpoch}',
    );
    await runDir.create(recursive: true);

    final bgMap = <int, String>{};
    final bgDirs = <Directory>{};
    try {
      final videoPath = analysis.videoPath;
      final hasRealVideo =
          !analysis.isDemo && videoPath != null && File(videoPath).existsSync();

      if (hasRealVideo) {
        onProgress?.call(0.08, 'extracting');
        final timestamps = [
          for (final idx in windowIndices) frames[idx].timestampMs,
        ];
        final extracted = await _frameExtractor.extractFramesAtTimestamps(
          videoPath,
          timestamps,
        );
        for (var i = 0; i < extracted.length && i < windowIndices.length; i++) {
          final path = extracted[i].path;
          bgMap[windowIndices[i]] = path;
          bgDirs.add(File(path).parent);
        }
      }

      final facingSign = ProGhostGenerator.detectFacingSign(
        frames,
        metrics.releaseIndex,
        analysis.shootingHand,
      );
      final proportions = ProGhostGenerator.measureSequence(
        frames,
        analysis.shootingHand,
      );
      BallArcTrajectory? resolvedArc = ballArc ?? analysis.ballArc;
      if (resolvedArc == null && frames.isNotEmpty) {
        final relIdx = metrics.releaseIndex.clamp(0, frames.length - 1);
        final relFrame = frames[relIdx];
        final isRight = analysis.shootingHand == ShootingHand.right;
        final wrist = relFrame[
            isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist];
        if (GeometryMath.isVisible(wrist)) {
          final sign = facingSign >= 0 ? 1.0 : -1.0;
          resolvedArc = BallTrajectoryFitter.buildEstimatedFallback(
            metrics: metrics,
            releaseTimestampMs: relFrame.timestampMs,
            releaseX: wrist!.x + sign * proportions.torsoLen * 0.08,
            releaseY: wrist.y - proportions.torsoLen * 0.14,
            imageWidth: relFrame.imageWidth <= 0 ? 720.0 : relFrame.imageWidth,
            imageHeight: relFrame.imageHeight <= 0 ? 1280.0 : relFrame.imageHeight,
            facingSign: facingSign,
            torsoLen: proportions.torsoLen,
          );
        }
      }

      final compositedPaths = <String>[];
      final repeatCounts = <int>[];
      const canvasSize = Size(544.0, 960.0);

      for (var i = 0; i < windowIndices.length; i++) {
        final frameIdx = windowIndices[i];
        final poseFrame = frames[frameIdx];

        ui.Image? bgImage;
        final bgPath = bgMap[frameIdx];
        if (bgPath != null) {
          bgImage = await _decodeUiImage(bgPath);
        }

        final isSet = (frameIdx - metrics.setPointIndex).abs() <= 1;
        final isRelease = frameIdx == metrics.releaseIndex;
        final isReleaseBand = (frameIdx - metrics.releaseIndex).abs() <= 1;
        final isFt = (frameIdx - metrics.followThroughIndex).abs() <= 1;

        final phaseLabel = isSet
            ? setLabel
            : (isReleaseBand
                ? releaseLabel
                : (isFt ? followThroughLabel : liveLabel));
        final phaseColor = isSet
            ? AppColors.primary
            : (isReleaseBand
                ? AppColors.accent
                : (isFt ? AppColors.amber : AppColors.textSecondary));

        final ghost = includeGhost
            ? ProGhostGenerator.buildForFrame(
                userFrame: poseFrame,
                frameIndex: frameIdx,
                metrics: metrics,
                hand: analysis.shootingHand,
                facingSign: facingSign,
                proportions: proportions,
                archetype: archetype,
              )
            : null;

        try {
          final pngBytes = await _renderFramePng(
            canvasSize: canvasSize,
            bgImage: bgImage,
            poseFrame: poseFrame,
            analysis: analysis,
            phaseLabel: phaseLabel,
            phaseColor: phaseColor,
            proGhost: ghost,
            includeGhost: includeGhost,
            includeWatermark: includeWatermark,
            ballArc: resolvedArc,
            includeArc: includeArc,
            arcDisplayTimestampMs:
                isRelease ? resolvedArc?.endTimestampMs : poseFrame.timestampMs,
            archetype: archetype,
            matchPercent: matchPercent,
          );
          final outPng = File(
            '${runDir.path}/hud_${i.toString().padLeft(4, '0')}.png',
          );
          await outPng.writeAsBytes(pngBytes, flush: true);
          compositedPaths.add(outPng.path);
          // Hold the exact Release frame for ~0.9s for a broadcast freeze-frame spotlight.
          repeatCounts.add(isRelease ? 9 : 1);
        } finally {
          bgImage?.dispose();
        }

        final ratio = (i + 1) / windowIndices.length;
        onProgress?.call(0.18 + ratio * 0.56, 'compositing');
      }

      if (compositedPaths.isEmpty) {
        throw const VideoExportException('No HUD frames could be rendered.');
      }

      onProgress?.call(0.80, 'encoding');
      final outputPath =
          '${workDir.path}/arcform_highlight_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final encodedPath = await _channel.invokeMethod<String>(
        'encodeMp4',
        <String, dynamic>{
          'framePaths': compositedPaths,
          'repeatCounts': repeatCounts,
          'outputPath': outputPath,
          'width': exportWidth,
          'height': exportHeight,
          'fps': exportFps,
        },
      );

      if (encodedPath == null || encodedPath.isEmpty) {
        throw const VideoExportException('Native encoder returned empty path.');
      }

      onProgress?.call(1.0, 'done');
      return encodedPath;
    } on MissingPluginException {
      throw const VideoExportException(
        'Native VideoHighlightExporter bridge is not registered on this build.',
      );
    } on PlatformException catch (e) {
      throw VideoExportException(
        e.message ?? 'Failed to encode highlight MP4 (${e.code}).',
      );
    } finally {
      try {
        if (await runDir.exists()) {
          await runDir.delete(recursive: true);
        }
      } catch (_) {}
      for (final dir in bgDirs) {
        try {
          if (await dir.exists()) {
            await dir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }
  }

  Future<ui.Image?> _decodeUiImage(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frameInfo = await codec.getNextFrame();
    codec.dispose();
    return frameInfo.image;
  }

  Future<Uint8List> _renderFramePng({
    required Size canvasSize,
    required ui.Image? bgImage,
    required PoseFrame poseFrame,
    required ShotAnalysis analysis,
    required String phaseLabel,
    required Color phaseColor,
    required ProGhostOverlayData? proGhost,
    required bool includeGhost,
    required bool includeWatermark,
    BallArcTrajectory? ballArc,
    bool includeArc = true,
    int? arcDisplayTimestampMs,
    ProShootingArchetype? archetype,
    int? matchPercent,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & canvasSize);

    // 1. Dark court backdrop
    canvas.drawRect(
      Offset.zero & canvasSize,
      Paint()..color = AppColors.background,
    );

    // 2. Reserve top/bottom chrome slightly or draw full-bleed video + HUD inside stage
    const stageRect = Rect.fromLTWH(0, 72, 544, 725);
    if (bgImage != null) {
      final srcW = bgImage.width.toDouble();
      final srcH = bgImage.height.toDouble();
      final scale = min(stageRect.width / srcW, stageRect.height / srcH);
      final drawW = srcW * scale;
      final drawH = srcH * scale;
      final dst = Rect.fromLTWH(
        stageRect.left + (stageRect.width - drawW) / 2,
        stageRect.top + (stageRect.height - drawH) / 2,
        drawW,
        drawH,
      );
      canvas.drawImageRect(
        bgImage,
        Rect.fromLTWH(0, 0, srcW, srcH),
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }

    canvas.save();
    canvas.translate(stageRect.left, stageRect.top);
    final painter = PoseHudPainter(
      frame: poseFrame,
      shootingHand: analysis.shootingHand,
      showHud: true,
      showGrid: bgImage == null,
      phaseLabel: phaseLabel,
      phaseColor: phaseColor,
      proGhost: proGhost,
      showGhost: includeGhost && proGhost != null,
      ballArc: ballArc,
      showArc: includeArc && ballArc != null,
      arcDisplayTimestampMs: arcDisplayTimestampMs,
    );
    painter.paint(canvas, stageRect.size);
    canvas.restore();

    // 3. Broadcast top bar: brand mark + archetype match pill + score pill
    _drawText(
      canvas,
      'ARCFORM AI',
      const Offset(20, 26),
      const TextStyle(
        color: AppColors.primary,
        fontSize: 16,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.4,
      ),
    );

    if (archetype != null && matchPercent != null) {
      final archColor = Color(archetype.accentColorHex);
      _drawBadgeLeft(
        canvas,
        leftEdge: 146,
        top: 22,
        text: '$matchPercent% · ${archetype.shortLabelEn}',
        accent: archColor,
        fontSize: 11.5,
      );
    }

    final score = analysis.report.overallScore;
    final scoreColor = score >= 85
        ? AppColors.accent
        : (score >= 70 ? AppColors.amber : AppColors.danger);
    _drawBadgeRight(
      canvas,
      rightEdge: canvasSize.width - 20,
      top: 20,
      text: '$score / 100',
      accent: scoreColor,
      fontSize: 16,
    );

    // 4. Bottom broadcast metrics bar
    final m = analysis.metrics;
    final kneeStr =
        m.kneeBendAngle != null ? '${m.kneeBendAngle!.toStringAsFixed(0)}°' : '--';
    final barRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 816, 512, 86),
      const Radius.circular(18),
    );
    canvas.drawRRect(barRect, Paint()..color = AppColors.surface);
    canvas.drawRRect(
      barRect,
      Paint()
        ..color = AppColors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    _drawMetricColumn(
      canvas,
      centerX: 82,
      topY: 834,
      label: 'SET',
      value: '${m.setElbowAngle.toStringAsFixed(0)}°',
      color: AppColors.primary,
    );
    _drawMetricColumn(
      canvas,
      centerX: 208,
      topY: 834,
      label: 'RELEASE',
      value: '${m.releaseExtensionAngle.toStringAsFixed(0)}°',
      color: AppColors.accent,
    );
    _drawMetricColumn(
      canvas,
      centerX: 334,
      topY: 834,
      label: 'KNEE',
      value: kneeStr,
      color: AppColors.amber,
    );
    _drawMetricColumn(
      canvas,
      centerX: 460,
      topY: 834,
      label: ballArc != null && ballArc.isEstimated ? 'EST. ARC' : 'ARC',
      value: ballArc != null ? '${ballArc.launchAngleDeg.round()}°' : '--',
      color: const Color(0xFFFBBF24),
    );

    // 5. Optional subtle watermark for free exports
    if (includeWatermark) {
      final wm = TextPainter(
        text: const TextSpan(
          text: 'Analyzed with ArcForm AI',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      wm.paint(canvas, Offset((canvasSize.width - wm.width) / 2, 920));
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(exportWidth, exportHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (byteData == null) {
      throw const VideoExportException('Could not encode PNG frame.');
    }
    return byteData.buffer.asUint8List();
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  void _drawBadgeRight(
    Canvas canvas, {
    required double rightEdge,
    required double top,
    required String text,
    required Color accent,
    required double fontSize,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: accent,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        rightEdge - tp.width - 24,
        top,
        tp.width + 24,
        tp.height + 12,
      ),
      const Radius.circular(99),
    );
    canvas.drawRRect(rect, Paint()..color = accent.withValues(alpha: 0.16));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = accent.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    tp.paint(canvas, Offset(rightEdge - tp.width - 12, top + 6));
  }

  void _drawBadgeLeft(
    Canvas canvas, {
    required double leftEdge,
    required double top,
    required String text,
    required Color accent,
    required double fontSize,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: accent,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(leftEdge, top, tp.width + 18, tp.height + 10),
      const Radius.circular(99),
    );
    canvas.drawRRect(rect, Paint()..color = accent.withValues(alpha: 0.14));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = accent.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    tp.paint(canvas, Offset(leftEdge + 9, top + 5));
  }

  void _drawMetricColumn(
    Canvas canvas, {
    required double centerX,
    required double topY,
    required String label,
    required String value,
    required Color color,
  }) {
    final labelTp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    labelTp.paint(canvas, Offset(centerX - labelTp.width / 2, topY));

    final valueTp = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color,
          fontSize: 28,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    valueTp.paint(canvas, Offset(centerX - valueTp.width / 2, topY + 18));
  }
}

class VideoExportException implements Exception {
  final String message;

  const VideoExportException(this.message);

  @override
  String toString() => message;
}
