import 'package:arcform_ai/core/models/ai_coach_report.dart';
import 'package:arcform_ai/core/models/shooting_hand.dart';
import 'package:arcform_ai/core/models/shot_metrics.dart';
import 'package:arcform_ai/core/services/ai_coach_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = LocalRuleBasedCoachService();

  group('LocalRuleBasedCoachService', () {
    test('returns positive English report for textbook mechanics', () async {
      const metrics = ShotMetrics(
        setPointIndex: 15,
        releaseIndex: 22,
        followThroughIndex: 27,
        setElbowAngle: 94.0,
        releaseExtensionAngle: 166.0,
        kneeBendAngle: 128.0,
        torsoLeanAngle: 5.0,
        releaseTempoMs: 350,
        formScore: 98,
        shotStyle: ShotStyle.oneMotion,
      );

      final report = await service.generateReport(
        metrics: metrics,
        hand: ShootingHand.right,
        languageCode: 'en',
      );

      expect(report.source, 'local');
      expect(report.overallScore, 98);
      expect(report.strengths, isNotEmpty);
      expect(report.drills, isNotEmpty);
      expect(report.shotStyleSummary, contains('One-Motion'));
    });

    test('flags low extension and straight knees in English and Chinese', () async {
      const metrics = ShotMetrics(
        setPointIndex: 10,
        releaseIndex: 20,
        followThroughIndex: 25,
        setElbowAngle: 72.0,
        releaseExtensionAngle: 142.0,
        kneeBendAngle: 168.0,
        torsoLeanAngle: 18.0,
        releaseTempoMs: 520,
        formScore: 54,
        shotStyle: ShotStyle.twoMotion,
      );

      final enReport = await service.generateReport(
        metrics: metrics,
        hand: ShootingHand.right,
        languageCode: 'en',
      );
      expect(enReport.improvements.length, 2);
      expect(enReport.improvements.first.toLowerCase(), contains('elbow'));

      final zhReport = await service.generateReport(
        metrics: metrics,
        hand: ShootingHand.right,
        languageCode: 'zh',
      );
      expect(zhReport.shotStyleSummary, contains('二段式'));
      expect(zhReport.improvements, isNotEmpty);
      expect(zhReport.drills.length, 2);
    });

    test('AiCoachReport.isCloudAi detects cloud and legacy gemini sources', () {
      final local = AiCoachReport.fromJson(const {'source': 'local'});
      final cloud = AiCoachReport.fromJson(const {'source': 'cloud'});
      final gemini = AiCoachReport.fromJson(const {'source': 'gemini'});
      expect(local.isCloudAi, isFalse);
      expect(cloud.isCloudAi, isTrue);
      expect(gemini.isCloudAi, isTrue);
    });

    test('normalizeSupabaseBaseUrl strips accidental API path suffixes', () {
      expect(
        normalizeSupabaseBaseUrl(
          'https://kykiuyhfmcdhfuxeaasx.supabase.co/rest/v1/',
        ),
        'https://kykiuyhfmcdhfuxeaasx.supabase.co',
      );
      expect(
        normalizeSupabaseBaseUrl(
          ' https://example.supabase.co/functions/v1/analyze-shot/ ',
        ),
        'https://example.supabase.co',
      );
      expect(
        normalizeSupabaseBaseUrl('https://example.supabase.co/'),
        'https://example.supabase.co',
      );
    });
  });
}
