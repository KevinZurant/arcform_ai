import 'package:arcform_ai/core/geometry/geometry_math.dart';
import 'package:arcform_ai/core/geometry/pose_point.dart';
import 'package:arcform_ai/core/geometry/pro_archetype_matcher.dart';
import 'package:arcform_ai/core/geometry/pro_ghost_generator.dart';
import 'package:arcform_ai/core/geometry/shot_phase_detector.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:arcform_ai/core/services/demo_shot_factory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ShotMetrics makeMetrics({
    required double setElbow,
    required double releaseExt,
    required double knee,
    required double lean,
    required int tempoMs,
    required double heightRatio,
    required ShotStyle style,
  }) {
    return ShotMetrics(
      setPointIndex: 5,
      releaseIndex: 12,
      followThroughIndex: 17,
      setElbowAngle: setElbow,
      releaseExtensionAngle: releaseExt,
      kneeBendAngle: knee,
      torsoLeanAngle: lean,
      releaseTempoMs: tempoMs,
      releaseHeightRatio: heightRatio,
      formScore: 90,
      shotStyle: style,
    );
  }

  group('ProArchetypeMatcher', () {
    test('defines 6 unique copyright-safe archetypes', () {
      final ids = ProArchetypeMatcher.archetypes.map((a) => a.id).toSet();
      expect(ProArchetypeMatcher.archetypes.length, 6);
      expect(ids.length, 6);
    });

    test('matches distinct shooting profiles to expected archetypes', () {
      final quickReport = ProArchetypeMatcher.match(
        metrics: makeMetrics(
          setElbow: 88,
          releaseExt: 164,
          knee: 132,
          lean: 7,
          tempoMs: 255,
          heightRatio: 0.78,
          style: ShotStyle.oneMotion,
        ),
        frames: const [],
        hand: ShootingHand.right,
      );
      expect(quickReport.topMatch.archetype.id, 'quick_release_sniper');

      final textbookReport = ProArchetypeMatcher.match(
        metrics: makeMetrics(
          setElbow: 94,
          releaseExt: 168,
          knee: 128,
          lean: 4,
          tempoMs: 340,
          heightRatio: 0.90,
          style: ShotStyle.oneMotion,
        ),
        frames: const [],
        hand: ShootingHand.right,
      );
      expect(textbookReport.topMatch.archetype.id, 'textbook_catch_shoot');

      final highApexReport = ProArchetypeMatcher.match(
        metrics: makeMetrics(
          setElbow: 98,
          releaseExt: 162,
          knee: 126,
          lean: 8,
          tempoMs: 560,
          heightRatio: 1.04,
          style: ShotStyle.twoMotion,
        ),
        frames: const [],
        hand: ShootingHand.right,
      );
      expect(highApexReport.topMatch.archetype.id, 'high_apex_classic');

      final elevatedReport = ProArchetypeMatcher.match(
        metrics: makeMetrics(
          setElbow: 104,
          releaseExt: 173,
          knee: 138,
          lean: 4,
          tempoMs: 490,
          heightRatio: 1.12,
          style: ShotStyle.twoMotion,
        ),
        frames: const [],
        hand: ShootingHand.right,
      );
      expect(elevatedReport.topMatch.archetype.id, 'elevated_release');
    });

    test('returns sorted ranking of 6 results, 4 axes, unlock tip, and prompt JSON', () {
      final report = ProArchetypeMatcher.match(
        metrics: makeMetrics(
          setElbow: 86,
          releaseExt: 152,
          knee: 148,
          lean: 11,
          tempoMs: 380,
          heightRatio: 0.85,
          style: ShotStyle.oneMotion,
        ),
        frames: const [],
        hand: ShootingHand.right,
      );

      expect(report.ranked.length, 6);
      for (var i = 0; i < report.ranked.length; i++) {
        final item = report.ranked[i];
        expect(item.similarityPercent, inInclusiveRange(42, 99));
        expect(item.axes.length, 4);
        expect(item.unlockTip.tipEn, isNotEmpty);
        expect(item.unlockTip.tipZh, isNotEmpty);
        if (i > 0) {
          expect(
            report.ranked[i - 1].similarityPercent >= item.similarityPercent,
            isTrue,
          );
        }
      }

      final json = report.toPromptJson();
      expect(
        json.keys,
        containsAll([
          'topArchetypeId',
          'topArchetypeName',
          'styleTag',
          'similarityPercent',
          'topUnlockTip',
          'projectedMatchPercent',
          'runnerUp',
        ]),
      );
    });

    test('ShotMetrics JSON preserves legacy records without releaseHeightRatio', () {
      final legacy = ShotMetrics.fromJson(const {
        'setPointIndex': 10,
        'releaseIndex': 18,
        'followThroughIndex': 23,
        'setElbowAngle': 92.0,
        'releaseExtensionAngle': 166.0,
        'kneeBendAngle': 130.0,
        'torsoLeanAngle': 5.0,
        'releaseTempoMs': 350,
        'formScore': 94,
        'shotStyle': 'oneMotion',
      });
      expect(legacy.releaseHeightRatio, isNull);
    });

    test('ProGhostGenerator switches Set Point targets across archetypes while preserving defaults', () {
      final frames = DemoShotFactory.generateDemoFrames(hand: ShootingHand.right);
      final metrics = ShotPhaseDetector.analyzeSequence(frames, ShootingHand.right)!;
      final setFrame = frames[metrics.setPointIndex];

      final defaultGhost = ProGhostGenerator.buildForFrame(
        userFrame: setFrame,
        frameIndex: metrics.setPointIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
      )!;
      expect(defaultGhost.targetElbowAngle, closeTo(94.0, 0.5));

      final quickGhost = ProGhostGenerator.buildForFrame(
        userFrame: setFrame,
        frameIndex: metrics.setPointIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
        archetype: ProArchetypeMatcher.quickReleaseSniper,
      )!;
      final elevatedGhost = ProGhostGenerator.buildForFrame(
        userFrame: setFrame,
        frameIndex: metrics.setPointIndex,
        metrics: metrics,
        hand: ShootingHand.right,
        facingSign: 1,
        archetype: ProArchetypeMatcher.elevatedRelease,
      )!;

      expect(quickGhost.targetElbowAngle, closeTo(88.0, 0.5));
      expect(elevatedGhost.targetElbowAngle, closeTo(104.0, 0.5));
      expect(quickGhost.archetypeLabel, ProArchetypeMatcher.quickReleaseSniper.shortLabelEn);
      expect(elevatedGhost.accentColorHex, ProArchetypeMatcher.elevatedRelease.accentColorHex);

      final elevatedAngle = GeometryMath.calculateAngle2D(
        elevatedGhost.ghostFrame[PoseLandmarkId.rightShoulder]!,
        elevatedGhost.ghostFrame[PoseLandmarkId.rightElbow]!,
        elevatedGhost.ghostFrame[PoseLandmarkId.rightWrist]!,
      );
      expect(elevatedAngle, closeTo(104.0, 1.0));
    });
  });
}
