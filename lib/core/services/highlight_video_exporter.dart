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
import '../geometry/smart_frame_cropper.dart';
import '../models/reel_theme.dart';
import '../models/shooting_hand.dart';
import '../models/shot_analysis.dart';
import 'video_frame_extractor.dart';

/// Composites a 3-beat themed 9:16 broadcast highlight clip:
///   Beat 1 — Slow-mo `ShotWindow` with skeleton HUD, optional Ghost & Shot Arc
///   Beat 2 — Release freeze-frame spotlight with darkened vignette & full arc
///   Beat 3 — 1.2s End-Card bumper with archetype match ring & unlock tip
/// Encodes to H.264 MP4 via the native `VideoHighlightExporter` channel.
class HighlightVideoExporter {
  static const double _logicalWidth = 544.0;
  static const double _logicalHeight = 960.0;
  static const int exportWidth = 544;
  static const int exportHeight = 960;
  static const int hdExportWidth = 720;
  static const int hdExportHeight = 1280;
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
    bool includeSwishBadge = false,
    bool includeAudio = true,
    bool highDefinition = false,
    ReelVisualTheme theme = ReelVisualTheme.broadcastOrange,
    BallArcTrajectory? ballArc,
    ProShootingArchetype? archetype,
    int? matchPercent,
    String? archetypeName,
    String? styleTag,
    String? unlockTipText,
    bool isZh = false,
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
    final baseWindow = ShotPhaseDetector.computeShotWindow(
      frames,
      metrics,
      postFollowThroughMs: 950,
    );
    final startIdx = baseWindow.startIndex;
    var endIdx = baseWindow.endIndex;
    final relTs = frames[metrics.releaseIndex.clamp(0, frames.length - 1)].timestampMs;
    final targetArcEnd = analysis.ballArc != null
        ? min(analysis.ballArc!.endTimestampMs, relTs + 1250)
        : relTs + 1150;
    while (endIdx < frames.length - 1 &&
        frames[endIdx + 1].timestampMs <= targetArcEnd) {
      endIdx++;
    }
    final windowIndices = <int>[
      for (var i = startIdx; i <= endIdx; i++) i,
    ];
    if (windowIndices.isEmpty) {
      throw const VideoExportException('Shot window is empty.');
    }

    final outWidth = highDefinition ? hdExportWidth : exportWidth;
    final outHeight = highDefinition ? hdExportHeight : exportHeight;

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
      const logicalSize = Size(_logicalWidth, _logicalHeight);
      final windowedFrames = <PoseFrame>[
        for (final idx in windowIndices) frames[idx],
      ];
      SmartViewportTransform? viewport;
      var useCover = false;
      final swishStartTs = resolvedArc != null
          ? resolvedArc.apexPoint.timestampMs + 180
          : frames[max(metrics.followThroughIndex, endIdx - 4)
                  .clamp(0, frames.length - 1)]
              .timestampMs;

      for (var i = 0; i < windowIndices.length; i++) {
        final frameIdx = windowIndices[i];
        final poseFrame = frames[frameIdx];

        ui.Image? bgImage;
        final bgPath = bgMap[frameIdx];
        if (bgPath != null) {
          bgImage = await _decodeUiImage(bgPath);
        }

        if (viewport == null && bgImage != null) {
          final srcW = bgImage.width.toDouble();
          final srcH = bgImage.height.toDouble();
          useCover = srcH >= srcW * 0.85;
          viewport = SmartFrameCropper.compute(
            frames: windowedFrames,
            ballArc: includeArc ? resolvedArc : null,
            srcWidth: srcW,
            srcHeight: srcH,
            dstWidth: logicalSize.width,
            dstHeight: logicalSize.height,
            torsoLen: proportions.torsoLen,
            useCover: useCover,
          );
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
            ? Color(theme.primaryHex)
            : (isReleaseBand
                ? Color(theme.secondaryHex)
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
                archetypeLabel: archetype?.shortLabel(isZh),
              )
            : null;

        try {
          final pngBytes = await _renderFramePng(
            logicalSize: logicalSize,
            outWidth: outWidth,
            outHeight: outHeight,
            theme: theme,
            bgImage: bgImage,
            poseFrame: poseFrame,
            analysis: analysis,
            phaseLabel: phaseLabel,
            phaseColor: phaseColor,
            proGhost: ghost,
            includeGhost: includeGhost,
            includeWatermark: includeWatermark,
            viewport: viewport,
            useCover: useCover,
            ballArc: resolvedArc,
            includeArc: includeArc,
            includeSwishBadge: includeSwishBadge,
            showSwishStamp: includeSwishBadge &&
                (poseFrame.timestampMs >= swishStartTs ||
                    i >= windowIndices.length - 4),
            showGhostPill: isSet || isReleaseBand || isFt,
            isReleaseSpotlight: isRelease,
            arcDisplayTimestampMs: resolvedArc == null
                ? poseFrame.timestampMs
                : (isRelease
                    ? resolvedArc.releaseTimestampMs + 140
                    : (frameIdx > metrics.releaseIndex
                        ? max(
                            poseFrame.timestampMs,
                            resolvedArc.releaseTimestampMs + 140,
                          )
                        : poseFrame.timestampMs)),
            archetype: archetype,
            matchPercent: matchPercent,
            isZh: isZh,
          );
          final outPng = File(
            '${runDir.path}/hud_${i.toString().padLeft(4, '0')}.png',
          );
          await outPng.writeAsBytes(pngBytes, flush: true);
          compositedPaths.add(outPng.path);
          // Beat 2: hold the exact Release frame for ~0.9s spotlight.
          repeatCounts.add(isRelease ? 9 : 1);
        } finally {
          bgImage?.dispose();
        }

        final ratio = (i + 1) / windowIndices.length;
        onProgress?.call(0.18 + ratio * 0.52, 'compositing');
      }

      // Beat 3: append a 1.2s broadcast End-Card bumper.
      final endCardBytes = await _renderEndCardPng(
        logicalSize: logicalSize,
        outWidth: outWidth,
        outHeight: outHeight,
        theme: theme,
        analysis: analysis,
        ballArc: resolvedArc,
        archetype: archetype,
        matchPercent: matchPercent,
        archetypeName: archetypeName ?? archetype?.name(isZh),
        styleTag: styleTag ?? archetype?.styleTag(isZh),
        unlockTipText: unlockTipText,
        includeSwishBadge: includeSwishBadge,
        includeWatermark: includeWatermark,
        isZh: isZh,
      );
      final endCardFile = File('${runDir.path}/end_card.png');
      await endCardFile.writeAsBytes(endCardBytes, flush: true);
      compositedPaths.add(endCardFile.path);
      repeatCounts.add(12);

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
          'width': outWidth,
          'height': outHeight,
          'fps': exportFps,
          'sourceVideoPath':
              (hasRealVideo && includeAudio) ? videoPath : null,
          'audioStartMs': frames[startIdx].timestampMs,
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
    required Size logicalSize,
    required int outWidth,
    required int outHeight,
    required ReelVisualTheme theme,
    required ui.Image? bgImage,
    required PoseFrame poseFrame,
    required ShotAnalysis analysis,
    required String phaseLabel,
    required Color phaseColor,
    required ProGhostOverlayData? proGhost,
    required bool includeGhost,
    required bool includeWatermark,
    SmartViewportTransform? viewport,
    bool useCover = false,
    BallArcTrajectory? ballArc,
    bool includeArc = true,
    bool includeSwishBadge = false,
    bool showSwishStamp = false,
    bool showGhostPill = true,
    bool isReleaseSpotlight = false,
    int? arcDisplayTimestampMs,
    ProShootingArchetype? archetype,
    int? matchPercent,
    bool isZh = false,
  }) async {
    final bgColor = Color(theme.backgroundHex);
    final borderColor = Color(theme.borderHex);
    final primaryColor = Color(theme.primaryHex);
    final secondaryColor = Color(theme.secondaryHex);
    final arcPalette = theme.arcColorHexes.map(Color.new).toList();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
    );
    canvas.scale(outWidth / logicalSize.width, outHeight / logicalSize.height);

    // 1. Theme backdrop
    canvas.drawRect(
      Offset.zero & logicalSize,
      Paint()..color = bgColor,
    );

    // 2. Full-bleed edge-to-edge video stage with smart shooter/arc framing
    final fullRect = Offset.zero & logicalSize;
    final resolvedUseCover = bgImage != null ? useCover : false;
    SmartViewportTransform? resolvedViewport = viewport;
    if (bgImage != null) {
      final srcW = bgImage.width.toDouble();
      final srcH = bgImage.height.toDouble();
      resolvedViewport ??= SmartFrameCropper.compute(
        frames: [poseFrame],
        ballArc: includeArc ? ballArc : null,
        srcWidth: srcW,
        srcHeight: srcH,
        dstWidth: logicalSize.width,
        dstHeight: logicalSize.height,
        torsoLen: 140.0,
        useCover: resolvedUseCover,
      );
      final dst = Rect.fromLTWH(
        resolvedViewport.offsetX,
        resolvedViewport.offsetY,
        srcW * resolvedViewport.scale,
        srcH * resolvedViewport.scale,
      );
      canvas.save();
      canvas.clipRect(fullRect);
      canvas.drawImageRect(
        bgImage,
        Rect.fromLTWH(0, 0, srcW, srcH),
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }

    // Beat 2 vignette spotlight at exact Release freeze-frame
    if (isReleaseSpotlight) {
      canvas.drawRect(
        fullRect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.72,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.54),
            ],
          ).createShader(fullRect),
      );
    }

    // Draw skeleton, ghost & glowing shot arc pixel-aligned with the smart-zoomed stage
    final painter = PoseHudPainter(
      frame: poseFrame,
      shootingHand: analysis.shootingHand,
      showHud: true,
      showGrid: bgImage == null,
      phaseLabel: isReleaseSpotlight
          ? (isZh ? '出手定格高光' : 'RELEASE SPOTLIGHT')
          : phaseLabel,
      phaseColor: phaseColor,
      proGhost: proGhost,
      showGhost: includeGhost && proGhost != null,
      ballArc: ballArc,
      showArc: includeArc && ballArc != null,
      arcDisplayTimestampMs: arcDisplayTimestampMs,
      arcColors: arcPalette,
      coverFit: resolvedUseCover,
      customScale: resolvedViewport?.scale,
      customOffsetX: resolvedViewport?.offsetX,
      customOffsetY: resolvedViewport?.offsetY,
      topBadgeOffsetY: 74.0,
      ghostPillTopRight: true,
      showGhostPill: showGhostPill,
    );
    painter.paint(canvas, logicalSize);

    // Subtle top & bottom gradient scrims so floating broadcast chrome pops cleanly
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 544, 130),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.62),
            Colors.transparent,
          ],
        ).createShader(const Rect.fromLTWH(0, 0, 544, 130)),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 760, 544, 200),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.72),
          ],
        ).createShader(const Rect.fromLTWH(0, 760, 544, 200)),
    );

    // Optional SWISH ✓ celebration stamp after Follow-Through
    if (includeSwishBadge && showSwishStamp) {
      _drawSwishStamp(canvas, centerX: logicalSize.width / 2, topY: 118);
    }

    // 3. Floating broadcast top bar: brand mark + larger match pill + score pill
    _drawText(
      canvas,
      'ARCFORM AI',
      const Offset(20, 26),
      TextStyle(
        color: primaryColor,
        fontSize: 17.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.4,
      ),
    );

    if (archetype != null && matchPercent != null) {
      _drawBadgeLeft(
        canvas,
        leftEdge: 152,
        top: 20,
        text: '$matchPercent% · ${archetype.shortLabel(isZh)}',
        accent: secondaryColor,
        fontSize: 13.0,
      );
    }

    final score = analysis.report.overallScore;
    final scoreColor = score >= 85
        ? secondaryColor
        : (score >= 70 ? AppColors.amber : AppColors.danger);
    _drawBadgeRight(
      canvas,
      rightEdge: logicalSize.width - 20,
      top: 19,
      text: '$score / 100',
      accent: scoreColor,
      fontSize: 16.5,
    );

    // 4. Frosted translucent floating metrics pill bar
    final m = analysis.metrics;
    final kneeStr =
        m.kneeBendAngle != null ? '${m.kneeBendAngle!.toStringAsFixed(0)}°' : '--';
    final barRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 814, 512, 88),
      const Radius.circular(22),
    );
    canvas.drawRRect(barRect, Paint()..color = const Color(0xBF0B0D10));
    canvas.drawRRect(
      barRect,
      Paint()
        ..color = borderColor.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    _drawMetricColumn(
      canvas,
      centerX: 82,
      topY: 834,
      label: 'SET',
      value: '${m.setElbowAngle.toStringAsFixed(0)}°',
      color: primaryColor,
    );
    _drawMetricColumn(
      canvas,
      centerX: 208,
      topY: 834,
      label: 'RELEASE',
      value: '${m.releaseExtensionAngle.toStringAsFixed(0)}°',
      color: secondaryColor,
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
      value: ballArc != null ? ballArc.arcMetricValue(isZh: isZh) : '--',
      color: arcPalette.length >= 2 ? arcPalette[1] : primaryColor,
    );

    // 5. Optional subtle watermark for free exports
    if (includeWatermark) {
      _drawWatermark(canvas, logicalSize);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(outWidth, outHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (byteData == null) {
      throw const VideoExportException('Could not encode PNG frame.');
    }
    return byteData.buffer.asUint8List();
  }

  Future<Uint8List> _renderEndCardPng({
    required Size logicalSize,
    required int outWidth,
    required int outHeight,
    required ReelVisualTheme theme,
    required ShotAnalysis analysis,
    required BallArcTrajectory? ballArc,
    required ProShootingArchetype? archetype,
    required int? matchPercent,
    required String? archetypeName,
    required String? styleTag,
    required String? unlockTipText,
    required bool includeSwishBadge,
    required bool includeWatermark,
    required bool isZh,
  }) async {
    final bgColor = Color(theme.backgroundHex);
    final surfaceColor = Color(theme.surfaceHex);
    final borderColor = Color(theme.borderHex);
    final primaryColor = Color(theme.primaryHex);
    final secondaryColor = Color(theme.secondaryHex);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
    );
    canvas.scale(outWidth / logicalSize.width, outHeight / logicalSize.height);

    // Atmospheric themed background
    canvas.drawRect(
      Offset.zero & logicalSize,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(bgColor, primaryColor, 0.16) ?? bgColor,
            bgColor,
            Color.lerp(bgColor, secondaryColor, 0.10) ?? bgColor,
          ],
        ).createShader(Offset.zero & logicalSize),
    );

    // Brand header
    _drawCenteredText(
      canvas,
      'ARCFORM AI',
      centerX: logicalSize.width / 2,
      topY: 112,
      style: TextStyle(
        color: primaryColor,
        fontSize: 22,
        fontWeight: FontWeight.w900,
        letterSpacing: 2.2,
      ),
    );
    _drawCenteredText(
      canvas,
      isZh ? 'AI 篮球投篮风格诊断' : 'AI SHOT BREAKDOWN CARD',
      centerX: logicalSize.width / 2,
      topY: 146,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
      ),
    );

    // Center hero ring (Match % if available, else Form Score)
    final score = analysis.report.overallScore;
    final heroVal = matchPercent ?? score;
    final heroLabel = matchPercent != null
        ? (isZh ? '球风匹配度' : 'STYLE MATCH')
        : (isZh ? '综合动作分' : 'FORM SCORE');
    const center = Offset(272, 330);
    const radius = 112.0;

    canvas.drawCircle(
      center,
      radius + 14,
      Paint()
        ..color = primaryColor.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = surfaceColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = borderColor
        ..strokeWidth = 14
        ..style = PaintingStyle.stroke,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      2 * pi * (heroVal.clamp(0, 100) / 100.0),
      false,
      Paint()
        ..shader = SweepGradient(
          colors: [primaryColor, secondaryColor, primaryColor],
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    _drawCenteredText(
      canvas,
      '$heroVal%',
      centerX: center.dx,
      topY: center.dy - 46,
      style: TextStyle(
        color: primaryColor,
        fontSize: 64,
        fontWeight: FontWeight.w900,
      ),
    );
    _drawCenteredText(
      canvas,
      heroLabel,
      centerX: center.dx,
      topY: center.dy + 34,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
      ),
    );

    // Archetype title & style tag
    final displayTitle = archetypeName ?? analysis.title;
    _drawCenteredText(
      canvas,
      displayTitle,
      centerX: logicalSize.width / 2,
      topY: 482,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 28,
        fontWeight: FontWeight.w900,
      ),
    );

    final badgeText = styleTag != null
        ? '$styleTag  ·  ${isZh ? '动作分' : 'SCORE'} $score/100'
        : '${isZh ? '动作分' : 'FORM SCORE'} $score / 100';
    _drawCenteredText(
      canvas,
      badgeText,
      centerX: logicalSize.width / 2,
      topY: 526,
      style: TextStyle(
        color: secondaryColor,
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
      ),
    );

    if (includeSwishBadge) {
      _drawSwishStamp(canvas, centerX: logicalSize.width / 2, topY: 554);
    }

    // 4-column metric card (shifted slightly down when SWISH stamp is shown for clean breathing room)
    final m = analysis.metrics;
    final kneeStr =
        m.kneeBendAngle != null ? '${m.kneeBendAngle!.toStringAsFixed(0)}°' : '--';
    final cardTop = includeSwishBadge ? 604.0 : 586.0;
    final metricTextTop = cardTop + 30.0;
    final cardRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(28, cardTop, 488, 114),
      const Radius.circular(22),
    );
    canvas.drawRRect(cardRect, Paint()..color = surfaceColor);
    canvas.drawRRect(
      cardRect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    _drawMetricColumn(
      canvas,
      centerX: 90,
      topY: metricTextTop,
      label: 'SET',
      value: '${m.setElbowAngle.toStringAsFixed(0)}°',
      color: primaryColor,
    );
    _drawMetricColumn(
      canvas,
      centerX: 211,
      topY: metricTextTop,
      label: 'RELEASE',
      value: '${m.releaseExtensionAngle.toStringAsFixed(0)}°',
      color: secondaryColor,
    );
    _drawMetricColumn(
      canvas,
      centerX: 332,
      topY: metricTextTop,
      label: 'KNEE',
      value: kneeStr,
      color: AppColors.amber,
    );
    _drawMetricColumn(
      canvas,
      centerX: 454,
      topY: metricTextTop,
      label: ballArc != null && ballArc.isEstimated ? 'EST. ARC' : 'ARC',
      value: ballArc != null ? ballArc.arcMetricValue(isZh: isZh) : '--',
      color: theme.arcColorHexes.length >= 2
          ? Color(theme.arcColorHexes[1])
          : primaryColor,
    );

    // #1 Unlock Tip card
    if (unlockTipText != null && unlockTipText.isNotEmpty) {
      final tipTop = includeSwishBadge ? 744.0 : 728.0;
      final tipRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(28, tipTop, 488, 110),
        const Radius.circular(20),
      );
      canvas.drawRRect(
        tipRect,
        Paint()..color = primaryColor.withValues(alpha: 0.12),
      );
      canvas.drawRRect(
        tipRect,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      _drawCenteredText(
        canvas,
        isZh ? '⚡ 头号突破建议' : '⚡ #1 UNLOCK TO LEVEL UP',
        centerX: logicalSize.width / 2,
        topY: tipTop + 18.0,
        style: TextStyle(
          color: primaryColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      );
      final tipTp = TextPainter(
        text: TextSpan(
          text: unlockTipText,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 440);
      tipTp.paint(
        canvas,
        Offset(logicalSize.width / 2 - tipTp.width / 2, tipTop + 48.0),
      );
    }

    if (includeWatermark) {
      _drawWatermark(canvas, logicalSize);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(outWidth, outHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (byteData == null) {
      throw const VideoExportException('Could not encode end-card PNG.');
    }
    return byteData.buffer.asUint8List();
  }

  void _drawSwishStamp(
    Canvas canvas, {
    required double centerX,
    required double topY,
  }) {
    const label = 'SWISH ✓';
    final tp = TextPainter(
      text: const TextSpan(
        text: label,
        style: TextStyle(
          color: AppColors.accent,
          fontSize: 14,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pillW = tp.width + 26;
    final pillH = tp.height + 10;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(centerX - pillW / 2, topY, pillW, pillH),
      const Radius.circular(99),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xE009261B));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    tp.paint(canvas, Offset(centerX - tp.width / 2, topY + 5));
  }

  void _drawWatermark(Canvas canvas, Size logicalSize) {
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
    wm.paint(canvas, Offset((logicalSize.width - wm.width) / 2, 920));
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  void _drawCenteredText(
    Canvas canvas,
    String text, {
    required double centerX,
    required double topY,
    required TextStyle style,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 492);
    tp.paint(canvas, Offset(centerX - tp.width / 2, topY));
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
