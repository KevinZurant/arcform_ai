import 'dart:math';

import 'pose_point.dart';

/// Pure-Dart biomechanical vector math helpers.
///
/// Uses vector dot products instead of slopes to avoid vertical-line singularities.
class GeometryMath {
  GeometryMath._();

  /// Computes the interior angle at vertex [b] in the 2D image plane (0°–180°).
  static double calculateAngle2D(PosePoint a, PosePoint b, PosePoint c) {
    final baX = a.x - b.x;
    final baY = a.y - b.y;
    final bcX = c.x - b.x;
    final bcY = c.y - b.y;

    final magBA = sqrt(baX * baX + baY * baY);
    final magBC = sqrt(bcX * bcX + bcY * bcY);
    if (magBA == 0 || magBC == 0) return 0.0;

    final dot = baX * bcX + baY * bcY;
    final cosTheta = (dot / (magBA * magBC)).clamp(-1.0, 1.0);
    return acos(cosTheta) * 180.0 / pi;
  }

  /// Computes the interior angle at vertex [b] in 3D space (0°–180°).
  static double calculateAngle3D(PosePoint a, PosePoint b, PosePoint c) {
    final baX = a.x - b.x;
    final baY = a.y - b.y;
    final baZ = a.z - b.z;
    final bcX = c.x - b.x;
    final bcY = c.y - b.y;
    final bcZ = c.z - b.z;

    final magBA = sqrt(baX * baX + baY * baY + baZ * baZ);
    final magBC = sqrt(bcX * bcX + bcY * bcY + bcZ * bcZ);
    if (magBA == 0 || magBC == 0) return 0.0;

    final dot = baX * bcX + baY * bcY + baZ * bcZ;
    final cosTheta = (dot / (magBA * magBC)).clamp(-1.0, 1.0);
    return acos(cosTheta) * 180.0 / pi;
  }

  /// Computes deviation from vertical (0° = upright, 90° = horizontal).
  static double calculateVerticalTilt(PosePoint top, PosePoint bottom) {
    final dx = (top.x - bottom.x).abs();
    final dy = (bottom.y - top.y).abs();
    if (dx == 0 && dy == 0) return 0.0;
    return atan2(dx, dy) * 180.0 / pi;
  }

  /// Checks whether a landmark exists and meets the confidence [threshold].
  static bool isVisible(PosePoint? point, {double threshold = 0.5}) {
    if (point == null) return false;
    return point.likelihood >= threshold;
  }
}
