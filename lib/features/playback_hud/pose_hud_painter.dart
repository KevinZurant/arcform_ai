import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/geometry/ball_trajectory_fitter.dart';
import '../../core/geometry/geometry_math.dart';
import '../../core/geometry/pose_point.dart';
import '../../core/geometry/pro_ghost_generator.dart';
import '../../core/models/shooting_hand.dart';

/// Upgraded NBA-broadcast-style skeleton HUD painter.
///
/// Draws a clean athletic body skeleton, glowing shooting arm, elbow and knee
/// protractor arcs, torso vertical dashed reference line, live angle readouts,
/// and an optional court-grid backdrop for the built-in Demo Shot.
class PoseHudPainter extends CustomPainter {
  final PoseFrame frame;
  final ShootingHand shootingHand;
  final bool showHud;
  final bool showGrid;
  final String? phaseLabel;
  final Color phaseColor;
  final ProGhostOverlayData? proGhost;
  final bool showGhost;
  final BallArcTrajectory? ballArc;
  final bool showArc;
  final int? arcDisplayTimestampMs;
  final List<Color>? arcColors;
  final bool isActiveShotWindow;
  final bool coverFit;
  final double topBadgeOffsetY;
  final bool ghostPillTopRight;
  final bool showGhostPill;
  final double? customScale;
  final double? customOffsetX;
  final double? customOffsetY;

  const PoseHudPainter({
    required this.frame,
    required this.shootingHand,
    this.showHud = true,
    this.showGrid = false,
    this.phaseLabel,
    this.phaseColor = AppColors.accent,
    this.proGhost,
    this.showGhost = false,
    this.ballArc,
    this.showArc = true,
    this.arcDisplayTimestampMs,
    this.arcColors,
    this.isActiveShotWindow = true,
    this.coverFit = false,
    this.topBadgeOffsetY = 12.0,
    this.ghostPillTopRight = false,
    this.showGhostPill = true,
    this.customScale,
    this.customOffsetX,
    this.customOffsetY,
  });

  static const _torsoLegConnections = [
    [PoseLandmarkId.leftShoulder, PoseLandmarkId.rightShoulder],
    [PoseLandmarkId.leftHip, PoseLandmarkId.rightHip],
    [PoseLandmarkId.leftShoulder, PoseLandmarkId.leftHip],
    [PoseLandmarkId.rightShoulder, PoseLandmarkId.rightHip],
    [PoseLandmarkId.leftHip, PoseLandmarkId.leftKnee],
    [PoseLandmarkId.leftKnee, PoseLandmarkId.leftAnkle],
    [PoseLandmarkId.rightHip, PoseLandmarkId.rightKnee],
    [PoseLandmarkId.rightKnee, PoseLandmarkId.rightAnkle],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) {
      _drawCourtGrid(canvas, size);
    }

    if (!showHud) return;

    final transform = (customScale != null &&
            customOffsetX != null &&
            customOffsetY != null)
        ? _FitTransform.direct(
            scale: customScale!,
            offsetX: customOffsetX!,
            offsetY: customOffsetY!,
          )
        : _FitTransform(
            srcWidth: frame.imageWidth <= 0 ? 720 : frame.imageWidth,
            srcHeight: frame.imageHeight <= 0 ? 1280 : frame.imageHeight,
            dstSize: size,
            coverFit: coverFit,
          );

    final isRight = shootingHand == ShootingHand.right;
    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;
    final elbowId =
        isRight ? PoseLandmarkId.rightElbow : PoseLandmarkId.leftElbow;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final hipId = isRight ? PoseLandmarkId.rightHip : PoseLandmarkId.leftHip;
    final kneeId = isRight ? PoseLandmarkId.rightKnee : PoseLandmarkId.leftKnee;
    final ankleId =
        isRight ? PoseLandmarkId.rightAnkle : PoseLandmarkId.leftAnkle;

    final guideShoulder =
        isRight ? PoseLandmarkId.leftShoulder : PoseLandmarkId.rightShoulder;
    final guideElbow =
        isRight ? PoseLandmarkId.leftElbow : PoseLandmarkId.rightElbow;
    final guideWrist =
        isRight ? PoseLandmarkId.leftWrist : PoseLandmarkId.rightWrist;

    final hip = frame[hipId];
    final shoulder = frame[shoulderId];

    // Adapt stroke widths and joint radii to apparent on-screen body size so
    // distant full-court gym clips stay crisp instead of chunky.
    double? renderedTorsoPx;
    if (GeometryMath.isVisible(shoulder) && GeometryMath.isVisible(hip)) {
      renderedTorsoPx =
          (transform.map(shoulder!) - transform.map(hip!)).distance;
    } else if (proGhost != null) {
      final gs = proGhost!.ghostFrame[shoulderId];
      final gh = proGhost!.ghostFrame[hipId];
      if (gs != null && gh != null) {
        renderedTorsoPx = (transform.map(gs) - transform.map(gh)).distance;
      }
    }
    final bodyScale =
        renderedTorsoPx == null ? 1.0 : (renderedTorsoPx / 150.0).clamp(0.45, 1.1);

    // Outside the active shooting window (e.g., pre-shot running/dribbling or
    // post-shot walk-off), keep tracking understated with no ghost or angle badges.
    if (!isActiveShotWindow) {
      final mutedLine = Paint()
        ..color = Colors.white.withValues(alpha: 0.28)
        ..strokeWidth = 1.9 * bodyScale
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      for (final pair in _torsoLegConnections) {
        _drawSegment(canvas, transform, pair[0], pair[1], mutedLine);
      }
      _drawSegment(canvas, transform, guideShoulder, guideElbow, mutedLine);
      _drawSegment(canvas, transform, guideElbow, guideWrist, mutedLine);
      _drawSegment(canvas, transform, shoulderId, elbowId, mutedLine);
      _drawSegment(canvas, transform, elbowId, wristId, mutedLine);

      final noseMuted = frame[PoseLandmarkId.nose];
      if (GeometryMath.isVisible(noseMuted)) {
        canvas.drawCircle(
          transform.map(noseMuted!),
          9.5 * bodyScale,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.24)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 * bodyScale,
        );
      }
      for (final entry in frame.landmarks.entries) {
        if (!GeometryMath.isVisible(entry.value)) continue;
        canvas.drawCircle(
          transform.map(entry.value),
          2.2 * bodyScale,
          Paint()..color = Colors.white.withValues(alpha: 0.34),
        );
      }
      if (phaseLabel != null && phaseLabel!.isNotEmpty) {
        _drawPhaseBadge(canvas, phaseLabel!, phaseColor);
      }
      return;
    }

    // 0. Draw Pro Form Ghost beneath the user's skeleton so user lines stay crisp on top.
    if (showGhost && proGhost != null) {
      _drawProGhost(
        canvas,
        size,
        transform,
        proGhost!,
        bodyScale: bodyScale,
        shoulderId: shoulderId,
        elbowId: elbowId,
        wristId: wristId,
        hipId: hipId,
        kneeId: kneeId,
        ankleId: ankleId,
      );
    }

    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 2.4 * bodyScale
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final guidePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 2.0 * bodyScale
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // 1. Torso & legs
    for (final pair in _torsoLegConnections) {
      _drawSegment(canvas, transform, pair[0], pair[1], basePaint);
    }

    // 2. Guide arm
    _drawSegment(canvas, transform, guideShoulder, guideElbow, guidePaint);
    _drawSegment(canvas, transform, guideElbow, guideWrist, guidePaint);

    // 3. Vertical torso reference line (hip upward)
    if (GeometryMath.isVisible(hip) && GeometryMath.isVisible(shoulder)) {
      final hipPos = transform.map(hip!);
      final refTop = Offset(hipPos.dx, transform.map(shoulder!).dy - 36 * bodyScale);
      _drawDashedLine(
        canvas,
        hipPos,
        refTop,
        Colors.white.withValues(alpha: 0.35),
      );
    }

    // 4. Shooting arm glow + primary stroke
    final elbow = frame[elbowId];
    final wrist = frame[wristId];
    double? elbowAngle;
    if (GeometryMath.isVisible(shoulder) &&
        GeometryMath.isVisible(elbow) &&
        GeometryMath.isVisible(wrist)) {
      elbowAngle = GeometryMath.calculateAngle2D(shoulder!, elbow!, wrist!);
    }

    final armColor = _elbowColor(elbowAngle);
    final glowPaint = Paint()
      ..color = armColor.withValues(alpha: 0.48)
      ..strokeWidth = 10.5 * bodyScale
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6.5 * bodyScale)
      ..strokeCap = StrokeCap.round;

    final armPaint = Paint()
      ..color = armColor
      ..strokeWidth = 4.0 * bodyScale
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    _drawSegment(canvas, transform, shoulderId, elbowId, glowPaint);
    _drawSegment(canvas, transform, elbowId, wristId, glowPaint);
    _drawSegment(canvas, transform, shoulderId, elbowId, armPaint);
    _drawSegment(canvas, transform, elbowId, wristId, armPaint);

    // 5. Head circle from nose
    final nose = frame[PoseLandmarkId.nose];
    if (GeometryMath.isVisible(nose)) {
      final headPos = transform.map(nose!);
      canvas.drawCircle(
        headPos,
        11.0 * bodyScale,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * bodyScale,
      );
    }

    // 6. Joint dots
    for (final entry in frame.landmarks.entries) {
      if (!GeometryMath.isVisible(entry.value)) continue;
      final isShootJoint =
          entry.key == shoulderId || entry.key == elbowId || entry.key == wristId;
      final pos = transform.map(entry.value);
      final dotColor = isShootJoint ? armColor : Colors.white;
      canvas.drawCircle(
        pos,
        (isShootJoint ? 8.0 : 4.5) * bodyScale,
        Paint()..color = dotColor.withValues(alpha: isShootJoint ? 0.30 : 0.22),
      );
      canvas.drawCircle(
        pos,
        (isShootJoint ? 4.2 : 2.5) * bodyScale,
        Paint()..color = dotColor,
      );
    }

    // 7. Elbow protractor arc + readout
    if (elbowAngle != null && shoulder != null && elbow != null && wrist != null) {
      final sPos = transform.map(shoulder);
      final ePos = transform.map(elbow);
      final wPos = transform.map(wrist);
      _drawAngleArc(canvas, ePos, sPos, wPos, armColor, 26 * bodyScale);
      _drawPillLabel(
        canvas,
        ePos + Offset(12 * bodyScale, -22 * bodyScale),
        '${elbowAngle.toStringAsFixed(0)}°',
        armColor,
      );
    }

    // 8. Knee protractor arc + readout
    final knee = frame[kneeId];
    final ankle = frame[ankleId];
    if (GeometryMath.isVisible(hip) &&
        GeometryMath.isVisible(knee) &&
        GeometryMath.isVisible(ankle)) {
      final kneeAngle = GeometryMath.calculateAngle2D(hip!, knee!, ankle!);
      final hPos = transform.map(hip);
      final kPos = transform.map(knee);
      final aPos = transform.map(ankle);
      _drawAngleArc(canvas, kPos, hPos, aPos, AppColors.amber, 22 * bodyScale);
      _drawPillLabel(
        canvas,
        kPos + Offset(10 * bodyScale, -10 * bodyScale),
        '${kneeAngle.toStringAsFixed(0)}°',
        AppColors.amber,
      );
    }

    // 8.5 Glowing broadcast shot arc after Release
    final arc = ballArc;
    final arcTs = arcDisplayTimestampMs ?? frame.timestampMs;
    if (showArc && arc != null && arcTs >= arc.releaseTimestampMs) {
      _drawBallArc(canvas, size, transform, arc, arcTs, bodyScale);
    }

    // 9. Optional phase pill
    if (phaseLabel != null && phaseLabel!.isNotEmpty) {
      _drawPhaseBadge(canvas, phaseLabel!, phaseColor);
    }
  }

  Color _elbowColor(double? angle) {
    if (angle == null) return AppColors.accent;
    if (angle >= 150) return AppColors.accent;
    if (angle >= 80 && angle <= 115) return AppColors.primary;
    return AppColors.amber;
  }

  void _drawCourtGrid(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF10151D), Color(0xFF090C10)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1.0;

    const step = 36.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Subtle hardwood floor baseline
    final floorY = size.height * 0.85;
    canvas.drawLine(
      Offset(0, floorY),
      Offset(size.width, floorY),
      Paint()
        ..color = AppColors.primary.withValues(alpha: 0.35)
        ..strokeWidth = 1.5,
    );
  }

  void _drawSegment(
    Canvas canvas,
    _FitTransform transform,
    PoseLandmarkId a,
    PoseLandmarkId b,
    Paint paint,
  ) {
    final p1 = frame[a];
    final p2 = frame[b];
    if (!GeometryMath.isVisible(p1) || !GeometryMath.isVisible(p2)) return;
    canvas.drawLine(transform.map(p1!), transform.map(p2!), paint);
  }

  void _drawAngleArc(
    Canvas canvas,
    Offset center,
    Offset startPoint,
    Offset endPoint,
    Color color,
    double radius,
  ) {
    final startAngle =
        atan2(startPoint.dy - center.dy, startPoint.dx - center.dx);
    final endAngle = atan2(endPoint.dy - center.dy, endPoint.dx - center.dx);
    var sweep = endAngle - startAngle;
    if (sweep > pi) sweep -= 2 * pi;
    if (sweep < -pi) sweep += 2 * pi;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweep,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawProGhost(
    Canvas canvas,
    Size size,
    _FitTransform transform,
    ProGhostOverlayData ghost, {
    required double bodyScale,
    required PoseLandmarkId shoulderId,
    required PoseLandmarkId elbowId,
    required PoseLandmarkId wristId,
    required PoseLandmarkId hipId,
    required PoseLandmarkId kneeId,
    required PoseLandmarkId ankleId,
  }) {
    final gFrame = ghost.ghostFrame;
    final segments = [
      [shoulderId, elbowId],
      [elbowId, wristId],
      [shoulderId, hipId],
      [hipId, kneeId],
      [kneeId, ankleId],
    ];

    final ghostColor = Color(ghost.accentColorHex ?? 0xFF38BDF8);
    final glowColor = ghostColor.withValues(alpha: 0.28);
    final lineColor = ghostColor.withValues(alpha: 0.85);
    final glowPaint = Paint()
      ..color = glowColor
      ..strokeWidth = 8.5 * bodyScale
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5.5 * bodyScale)
      ..strokeCap = StrokeCap.round;

    for (final pair in segments) {
      final p1 = gFrame[pair[0]];
      final p2 = gFrame[pair[1]];
      if (p1 == null || p2 == null) continue;
      final a = transform.map(p1);
      final b = transform.map(p2);
      canvas.drawLine(a, b, glowPaint);
      _drawDashedLine(
        canvas,
        a,
        b,
        lineColor,
        strokeWidth: 2.5 * bodyScale,
        dash: 7.5 * bodyScale,
        gap: 4.5 * bodyScale,
      );
    }

    // Hollow head ring
    final nose = gFrame[PoseLandmarkId.nose];
    if (nose != null) {
      canvas.drawCircle(
        transform.map(nose),
        10.0 * bodyScale,
        Paint()
          ..color = ghostColor.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * bodyScale,
      );
    }

    // Hollow joint rings for clean visual separation from user's solid dots
    final ringPaint = Paint()
      ..color = ghostColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * bodyScale;
    for (final id in [shoulderId, elbowId, wristId, hipId, kneeId, ankleId]) {
      final pt = gFrame[id];
      if (pt == null) continue;
      final isArm = id == shoulderId || id == elbowId || id == wristId;
      canvas.drawCircle(
        transform.map(pt),
        (isArm ? 5.2 : 4.0) * bodyScale,
        ringPaint,
      );
    }

    // Bottom-left (or top-right on full-bleed reels) Pro Form / Archetype pill
    if (!showGhostPill) return;
    final targetStr = ghost.targetElbowAngle.toStringAsFixed(0);
    final prefix = ghost.archetypeLabel ?? 'PRO FORM';
    final label = ghost.elbowDeltaDeg == null
        ? '$prefix $targetStr°'
        : '$prefix $targetStr° · Δ ${ghost.elbowDeltaDeg! >= 0 ? '+' : ''}${ghost.elbowDeltaDeg!.toStringAsFixed(0)}°';

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: ghostColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pillW = tp.width + 18;
    final pillH = tp.height + 10;
    final pillLeft = ghostPillTopRight ? size.width - pillW - 12 : 12.0;
    final pillTop = ghostPillTopRight
        ? topBadgeOffsetY
        : size.height - pillH - 12;

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pillLeft, pillTop, pillW, pillH),
      const Radius.circular(99),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xD90B0D10));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = ghostColor.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    tp.paint(canvas, Offset(pillLeft + 9, pillTop + 5));
  }

  void _drawBallArc(
    Canvas canvas,
    Size size,
    _FitTransform transform,
    BallArcTrajectory arc,
    int upToTimestampMs,
    double bodyScale,
  ) {
    final rawPts = arc.pointsUpTo(upToTimestampMs);
    if (rawPts.length < 2) return;

    final offsets = rawPts
        .map((p) => transform.map(PosePoint(x: p.x, y: p.y)))
        .toList();

    final palette = (arcColors != null && arcColors!.length >= 2)
        ? arcColors!
        : const [
            Color(0xFFFF5C1A),
            Color(0xFFFBBF24),
            Color(0xFF00E5A0),
          ];
    final bloomBase = palette.first;
    final badgeAccent = palette.length >= 2 ? palette[1] : palette.first;

    final bounds = Rect.fromPoints(offsets.first, offsets.last).inflate(24);
    final midShader = LinearGradient(colors: palette).createShader(bounds);

    final bloomPaint = Paint()
      ..color = bloomBase.withValues(alpha: 0.34)
      ..strokeWidth = 11.5 * bodyScale.clamp(0.7, 1.15)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 7.0 * bodyScale.clamp(0.7, 1.15));

    final midPaint = Paint()
      ..shader = midShader
      ..strokeWidth = 4.2 * bodyScale.clamp(0.7, 1.15)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final corePaint = Paint()
      ..color = const Color(0xFFFFF7ED).withValues(alpha: arc.isEstimated ? 0.80 : 0.96)
      ..strokeWidth = 1.8 * bodyScale.clamp(0.7, 1.15)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (arc.isEstimated) {
      // Visually honest dashed trajectory for estimated launch vectors.
      for (var i = 0; i < offsets.length - 1; i++) {
        if (i % 3 == 2) continue;
        canvas.drawLine(offsets[i], offsets[i + 1], bloomPaint);
        canvas.drawLine(offsets[i], offsets[i + 1], midPaint);
        canvas.drawLine(offsets[i], offsets[i + 1], corePaint);
      }
    } else {
      final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (var i = 1; i < offsets.length; i++) {
        path.lineTo(offsets[i].dx, offsets[i].dy);
      }
      canvas.drawPath(path, bloomPaint);
      canvas.drawPath(path, midPaint);
      canvas.drawPath(path, corePaint);
    }

    // Glowing comet head at leading ball position
    final head = offsets.last;
    final headRadius = 6.2 * bodyScale.clamp(0.7, 1.15);
    canvas.drawCircle(
      head,
      headRadius * 2.2,
      Paint()
        ..color = bloomBase.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      head,
      headRadius,
      Paint()..color = bloomBase,
    );
    canvas.drawCircle(
      head,
      headRadius * 0.48,
      Paint()..color = const Color(0xFFFFF7ED),
    );

    // Floating broadcast launch-arc pill near the visible apex/highest point
    final apexOffset = offsets.reduce((a, b) => a.dy <= b.dy ? a : b);
    final labelText = arc.arcPillLabel();
    final tp = TextPainter(
      text: TextSpan(
        text: labelText,
        style: TextStyle(
          color: arc.isEstimated ? AppColors.amber : badgeAccent,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pillW = tp.width + 16;
    final pillH = tp.height + 8;
    final minTop = topBadgeOffsetY + 34.0;
    final pillLeft = (apexOffset.dx - pillW / 2)
        .clamp(8.0, max(8.0, size.width - pillW - 8.0))
        .toDouble();
    final pillTop = (apexOffset.dy - pillH - 12)
        .clamp(minTop, max(minTop, size.height - pillH - 12.0))
        .toDouble();
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pillLeft, pillTop, pillW, pillH),
      const Radius.circular(99),
    );
    canvas.drawRRect(pillRect, Paint()..color = const Color(0xD90B0D10));
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = (arc.isEstimated ? AppColors.amber : badgeAccent)
            .withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    tp.paint(canvas, Offset(pillLeft + 8, pillTop + 4));
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Color color, {
    double strokeWidth = 1.5,
    double dash = 6.0,
    double gap = 5.0,
  }) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final dist = sqrt(dx * dx + dy * dy);
    if (dist <= 0) return;

    final ux = dx / dist;
    final uy = dy / dist;
    var drawn = 0.0;
    while (drawn < dist) {
      final segEnd = (drawn + dash).clamp(0.0, dist);
      canvas.drawLine(
        Offset(start.dx + ux * drawn, start.dy + uy * drawn),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
      drawn += dash + gap;
    }
  }

  void _drawPillLabel(Canvas canvas, Offset origin, String text, Color accent) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: accent,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(origin.dx, origin.dy, tp.width + 12, tp.height + 6),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      rect,
      Paint()..color = const Color(0xCC0B0D10),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = accent.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    tp.paint(canvas, origin + const Offset(6, 3));
  }

  void _drawPhaseBadge(Canvas canvas, String label, Color accent) {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: accent,
          fontSize: 11,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(12, topBadgeOffsetY, tp.width + 18, tp.height + 10),
      const Radius.circular(99),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xD90B0D10));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    tp.paint(canvas, Offset(21, topBadgeOffsetY + 5));
  }

  @override
  bool shouldRepaint(covariant PoseHudPainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.showHud != showHud ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.phaseLabel != phaseLabel ||
        oldDelegate.shootingHand != shootingHand ||
        oldDelegate.showGhost != showGhost ||
        oldDelegate.proGhost != proGhost ||
        oldDelegate.showArc != showArc ||
        oldDelegate.ballArc != ballArc ||
        oldDelegate.arcDisplayTimestampMs != arcDisplayTimestampMs ||
        oldDelegate.arcColors != arcColors ||
        oldDelegate.coverFit != coverFit ||
        oldDelegate.topBadgeOffsetY != topBadgeOffsetY ||
        oldDelegate.ghostPillTopRight != ghostPillTopRight ||
        oldDelegate.showGhostPill != showGhostPill ||
        oldDelegate.customScale != customScale ||
        oldDelegate.customOffsetX != customOffsetX ||
        oldDelegate.customOffsetY != customOffsetY ||
        oldDelegate.isActiveShotWindow != isActiveShotWindow;
  }
}

class _FitTransform {
  final double scale;
  final double offsetX;
  final double offsetY;

  const _FitTransform.direct({
    required this.scale,
    required this.offsetX,
    required this.offsetY,
  });

  _FitTransform({
    required double srcWidth,
    required double srcHeight,
    required Size dstSize,
    bool coverFit = false,
  })  : scale = coverFit
            ? max(dstSize.width / srcWidth, dstSize.height / srcHeight)
            : min(dstSize.width / srcWidth, dstSize.height / srcHeight),
        offsetX = (dstSize.width -
                srcWidth *
                    (coverFit
                        ? max(dstSize.width / srcWidth, dstSize.height / srcHeight)
                        : min(dstSize.width / srcWidth, dstSize.height / srcHeight))) /
            2,
        offsetY = (dstSize.height -
                srcHeight *
                    (coverFit
                        ? max(dstSize.width / srcWidth, dstSize.height / srcHeight)
                        : min(dstSize.width / srcWidth, dstSize.height / srcHeight))) /
            2;

  Offset map(PosePoint p) => Offset(p.x * scale + offsetX, p.y * scale + offsetY);
}
