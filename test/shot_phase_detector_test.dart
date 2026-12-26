import 'package:arcform_ai/core/geometry/shot_phase_detector.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:arcform_ai/core/services/demo_shot_factory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShotPhaseDetector', () {
    test('detects ordered phases and realistic metrics from demo jump shot', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right);

      expect(metrics, isNotNull);
      expect(metrics!.setPointIndex, lessThan(metrics.releaseIndex));
      expect(metrics.releaseIndex, lessThan(metrics.followThroughIndex));

      expect(metrics.setElbowAngle, inInclusiveRange(80.0, 110.0));
      expect(metrics.releaseExtensionAngle, inInclusiveRange(155.0, 178.0));
      expect(metrics.kneeBendAngle, isNotNull);
      expect(metrics.kneeBendAngle!, inInclusiveRange(115.0, 145.0));
      expect(metrics.torsoLeanAngle, isNotNull);
      expect(metrics.torsoLeanAngle!, lessThanOrEqualTo(12.0));
      expect(metrics.releaseTempoMs, greaterThan(0));
      expect(metrics.formScore, inInclusiveRange(80, 100));
      expect(metrics.shotStyle, ShotStyle.oneMotion);
    });

    test('works identically for mirrored left-handed demo shot', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.left);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.left);

      expect(metrics, isNotNull);
      expect(metrics!.setPointIndex, lessThan(metrics.releaseIndex));
      expect(metrics.releaseExtensionAngle, inInclusiveRange(155.0, 178.0));
    });

    test('returns null when sequence is too short', () {
      final metrics = ShotPhaseDetector.analyzeSequence(const [], ShootingHand.right);
      expect(metrics, isNull);
    });
  });
}
