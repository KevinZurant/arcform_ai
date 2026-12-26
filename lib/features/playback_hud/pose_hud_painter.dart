import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/geometry/geometry_math.dart';
import '../../core/geometry/pose_point.dart';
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

  const PoseHudPainter({
    required this.frame,
    required this.shootingHand,
    this.showHud = true,
    this.showGrid = false,
    this.phaseLabel,
    this.phaseColor = AppColors.accent,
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

    final transform = _FitTransform(
      srcWidth: frame.imageWidth <= 0 ? 720 : frame.imageWidth,
      srcHeight: frame.imageHeight <= 0 ? 1280 : frame.imageHeight,
      dstSize: size,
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

    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final guidePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 2.0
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
    final hip = frame[hipId];
    final shoulder = frame[shoulderId];
    if (GeometryMath.isVisible(hip) && GeometryMath.isVisible(shoulder)) {
      final hipPos = transform.map(hip!);
      final refTop = Offset(hipPos.dx, transform.map(shoulder!).dy - 36);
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
      ..strokeWidth = 11.0
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0)
      ..strokeCap = StrokeCap.round;

    final armPaint = Paint()
      ..color = armColor
      ..strokeWidth = 4.2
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
        11.0 * transform.scale.clamp(0.45, 1.3),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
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
        isShootJoint ? 8.5 : 4.8,
        Paint()..color = dotColor.withValues(alpha: isShootJoint ? 0.30 : 0.22),
      );
      canvas.drawCircle(
        pos,
        isShootJoint ? 4.4 : 2.6,
        Paint()..color = dotColor,
      );
    }

    // 7. Elbow protractor arc + readout
    if (elbowAngle != null && shoulder != null && elbow != null && wrist != null) {
      final sPos = transform.map(shoulder);
      final ePos = transform.map(elbow);
      final wPos = transform.map(wrist);
      _drawAngleArc(canvas, ePos, sPos, wPos, armColor, 26);
      _drawPillLabel(
        canvas,
        ePos + const Offset(14, -22),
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
      _drawAngleArc(canvas, kPos, hPos, aPos, AppColors.amber, 22);
      _drawPillLabel(
        canvas,
        kPos + const Offset(12, -10),
        '${kneeAngle.toStringAsFixed(0)}°',
        AppColors.amber,
      );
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

  void _drawDashedLine(Canvas canvas, Offset start, Offset end, Color color) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const dash = 6.0;
    const gap = 5.0;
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
      Rect.fromLTWH(12, 12, tp.width + 18, tp.height + 10),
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
    tp.paint(canvas, const Offset(21, 17));
  }

  @override
  bool shouldRepaint(covariant PoseHudPainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.showHud != showHud ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.phaseLabel != phaseLabel ||
        oldDelegate.shootingHand != shootingHand;
  }
}

class _FitTransform {
  final double scale;
  final double offsetX;
  final double offsetY;

  _FitTransform({
    required double srcWidth,
    required double srcHeight,
    required Size dstSize,
  })  : scale = min(dstSize.width / srcWidth, dstSize.height / srcHeight),
        offsetX = (dstSize.width -
                srcWidth * min(dstSize.width / srcWidth, dstSize.height / srcHeight)) /
            2,
        offsetY = (dstSize.height -
                srcHeight * min(dstSize.width / srcWidth, dstSize.height / srcHeight)) /
            2;

  Offset map(PosePoint p) => Offset(p.x * scale + offsetX, p.y * scale + offsetY);
}
