import 'package:arcform_ai/core/geometry/geometry_math.dart';
import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GeometryMath', () {
    test('calculates 90 degree right angle in 2D', () {
      const a = PosePoint(x: 0, y: 10);
      const b = PosePoint(x: 0, y: 0);
      const c = PosePoint(x: 10, y: 0);
      expect(GeometryMath.calculateAngle2D(a, b, c), closeTo(90.0, 0.001));
    });

    test('calculates 180 degree straight angle in 2D', () {
      const a = PosePoint(x: -5, y: 0);
      const b = PosePoint(x: 0, y: 0);
      const c = PosePoint(x: 5, y: 0);
      expect(GeometryMath.calculateAngle2D(a, b, c), closeTo(180.0, 0.001));
    });

    test('calculates acute 45 degree angle in 2D', () {
      const a = PosePoint(x: 10, y: 0);
      const b = PosePoint(x: 0, y: 0);
      const c = PosePoint(x: 10, y: 10);
      expect(GeometryMath.calculateAngle2D(a, b, c), closeTo(45.0, 0.001));
    });

    test('returns 0 safely for zero-length vectors', () {
      const a = PosePoint(x: 5, y: 5);
      const b = PosePoint(x: 5, y: 5);
      const c = PosePoint(x: 10, y: 5);
      expect(GeometryMath.calculateAngle2D(a, b, c), 0.0);
    });

    test('calculates 3D right angle across z axis', () {
      const a = PosePoint(x: 1, y: 0, z: 0);
      const b = PosePoint(x: 0, y: 0, z: 0);
      const c = PosePoint(x: 0, y: 0, z: 1);
      expect(GeometryMath.calculateAngle3D(a, b, c), closeTo(90.0, 0.001));
    });

    test('calculates vertical tilt angle', () {
      const hip = PosePoint(x: 100, y: 300);
      const uprightShoulder = PosePoint(x: 100, y: 100);
      const tiltedShoulder = PosePoint(x: 300, y: 100);
      expect(GeometryMath.calculateVerticalTilt(uprightShoulder, hip), closeTo(0.0, 0.001));
      expect(GeometryMath.calculateVerticalTilt(tiltedShoulder, hip), closeTo(45.0, 0.001));
    });

    test('checks landmark visibility threshold', () {
      const low = PosePoint(x: 0, y: 0, likelihood: 0.3);
      const high = PosePoint(x: 0, y: 0, likelihood: 0.8);
      expect(GeometryMath.isVisible(null), isFalse);
      expect(GeometryMath.isVisible(low, threshold: 0.5), isFalse);
      expect(GeometryMath.isVisible(high, threshold: 0.5), isTrue);
    });
  });
}
