import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/ai_coach_report.dart';
import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';

/// Contract for generating a structured basketball shooting diagnostic report.
abstract class AiCoachService {
  Future<AiCoachReport> generateReport({
    required ShotMetrics metrics,
    required ShootingHand hand,
    required String languageCode,
    List<String>? keyframeImagePaths,
    Map<String, dynamic>? archetypeMatch,
  });
}

/// Deterministic offline biomechanical coach active by default when no
/// cloud backend URL / API key is configured.
class LocalRuleBasedCoachService implements AiCoachService {
  @override
  Future<AiCoachReport> generateReport({
    required ShotMetrics metrics,
    required ShootingHand hand,
    required String languageCode,
    List<String>? keyframeImagePaths,
    Map<String, dynamic>? archetypeMatch,
  }) async {
    final isZh = languageCode.startsWith('zh');
    final strengths = <String>[];
    final improvements = <String>[];
    final drills = <DrillItem>[];

    final setElbow = metrics.setElbowAngle;
    final relExt = metrics.releaseExtensionAngle;
    final knee = metrics.kneeBendAngle;
    final lean = metrics.torsoLeanAngle;

    // 1. Set Point Elbow Evaluation (Ideal: 80°–110°)
    if (setElbow >= 80 && setElbow <= 110) {
      strengths.add(
        isZh
            ? '举球点肘部角度非常标准（${setElbow.toStringAsFixed(0)}°），利于形成稳定的“L”型发力口袋。'
            : 'Strong set-point elbow pocket at ${setElbow.toStringAsFixed(0)}°, creating a compact L-shape launch angle.',
      );
    } else if (setElbow < 80) {
      improvements.add(
        isZh
            ? '举球时肘部过于收紧（${setElbow.toStringAsFixed(0)}°），建议打开至 85°–105° 避免投篮发闷。'
            : 'Set-point elbow is too tight (${setElbow.toStringAsFixed(0)}°). Open toward 85°–105° to avoid pushing the ball flat.',
      );
      drills.add(
        DrillItem(
          title: isZh ? '靠墙肘部对齐训练' : 'Wall Elbow Alignment',
          duration: isZh ? '5 分钟 · 3 组' : '5 min · 3 sets',
          instructions: isZh
              ? '侧身站于墙旁，举球停在眉眼高度 2 秒，确保肘部维持接近 90° 且正对篮筐。'
              : 'Stand beside a wall, raise into your set pocket and pause 2s keeping the elbow near 90° and stacked under the ball.',
        ),
      );
    } else {
      improvements.add(
        isZh
            ? '举球时手臂偏开（${setElbow.toStringAsFixed(0)}°），可能削弱出手的鞭打弹射感，建议略微收肘。'
            : 'Set-point elbow opens early (${setElbow.toStringAsFixed(0)}°). Tuck slightly toward 90°–105° for cleaner snap power.',
      );
      drills.add(
        DrillItem(
          title: isZh ? '单手定型近投' : 'One-Hand Form Holds',
          duration: isZh ? '5 分钟 · 25 球' : '5 min · 25 reps',
          instructions: isZh
              ? '距篮筐 1.5 米单手举球，刻意感受大臂与小臂折叠至约 90° 再向上伸展。'
              : 'From 5 ft out, pause briefly in your set pocket at ~90° before driving straight up through the ball.',
        ),
      );
    }

    // 2. Release Extension Evaluation (Ideal: 155°–178°)
    if (relExt >= 155) {
      strengths.add(
        isZh
            ? '出手瞬间手臂伸展充分（${relExt.toStringAsFixed(0)}°），有助于提高弧度与柔和手感。'
            : 'Full upward extension at release (${relExt.toStringAsFixed(0)}°), promoting a high arc and soft touch.',
      );
    } else {
      improvements.add(
        isZh
            ? '出手伸展略显不足（${relExt.toStringAsFixed(0)}°），完整伸肘至 160°+ 能明显提升远投稳定性。'
            : 'Elbow stops short at release (${relExt.toStringAsFixed(0)}°). Drive fully past 160° for stronger arc and range.',
      );
      drills.add(
        DrillItem(
          title: isZh ? '鹅颈随球定格练习' : 'Gooseneck Hold Drill',
          duration: isZh ? '6 分钟 · 30 次命中' : '6 min · 30 makes',
          instructions: isZh
              ? '近距离出手后保持手臂完全伸直、手腕下压，直到篮球落网再放下手臂。'
              : 'Shoot close range and freeze full elbow extension with a relaxed wrist flip until the ball splashes through the net.',
        ),
      );
    }

    // 3. Knee Bend Evaluation (Ideal: 115°–145°)
    if (knee != null) {
      if (knee >= 115 && knee <= 145) {
        strengths.add(
          isZh
              ? '下肢屈膝蓄力均衡（${knee.toStringAsFixed(0)}°），为远程投篮提供了流畅的蹬地力量。'
              : 'Athletic knee load at ${knee.toStringAsFixed(0)}°, delivering smooth ground-up energy transfer.',
        );
      } else if (knee > 145) {
        improvements.add(
          isZh
              ? '腿部弯曲偏浅（${knee.toStringAsFixed(0)}°），容易只靠手臂发力；适当下蹲至 120°–140°。'
              : 'Shallow knee load (${knee.toStringAsFixed(0)}°). Drop your hips slightly into 120°–140° so power starts from your legs.',
        );
        drills.add(
          DrillItem(
            title: isZh ? '下沉接球节奏投篮' : 'Dip-and-Flow Rhythm',
            duration: isZh ? '6 分钟 · 20 球' : '6 min · 20 shots',
            instructions: isZh
                ? '接球同时轻微下沉屈膝与收球，随后髋、膝、肘一气呵成向上蹬伸出手。'
                : 'Pair a soft hip drop with gathering the ball, then rise seamlessly through ankles, knees, and elbow in one rhythm.',
          ),
        );
      } else {
        improvements.add(
          isZh
              ? '下蹲过深（${knee.toStringAsFixed(0)}°），可能会拖慢出手速度，建议保持轻快的高位蓄力。'
              : 'Deep knee squat (${knee.toStringAsFixed(0)}°) can slow your release tempo. Stay lighter around 120°–140°.',
        );
      }
    }

    // 4. Torso Lean Evaluation (Ideal: 0°–12°)
    if (lean != null) {
      if (lean <= 12) {
        strengths.add(
          isZh
              ? '出手时躯干直立稳定（倾角 ${lean.toStringAsFixed(0)}°），核心控制出色。'
              : 'Balanced upright torso at release (${lean.toStringAsFixed(0)}° lean), showing strong core stability.',
        );
      } else {
        improvements.add(
          isZh
              ? '出手时躯干倾角偏大（${lean.toStringAsFixed(0)}°），注意保持头顶垂直向上发力，减少前后飘移。'
              : 'Excessive torso lean at release (${lean.toStringAsFixed(0)}°). Stack shoulders over hips and finish balanced vertically.',
        );
        drills.add(
          DrillItem(
            title: isZh ? '落地平衡定格投' : 'Stick-the-Landing Shot',
            duration: isZh ? '5 分钟 · 15 球' : '5 min · 15 reps',
            instructions: isZh
                ? '每次投篮落地后稳稳站住 1.5 秒不晃动，训练躯干和落地平衡一致性。'
                : 'Hold your landing spot for 1.5s without swaying after every shot to lock in vertical balance.',
          ),
        );
      }
    }

    // Ensure at least two concise coaching items & two drills.
    if (strengths.isEmpty) {
      strengths.add(
        isZh
            ? '完整捕捉到了从举球到出手的连续发力轨迹，动作节奏清晰。'
            : 'Captured a complete upward shooting chain with a clean detectable release point.',
      );
    }
    if (improvements.isEmpty) {
      improvements.add(
        isZh
            ? '继续通过重复投篮提升一致性，重点保持每次出手的节奏与高度一致。'
            : 'Keep locking in repeatability—focus on hitting the exact same release tempo and follow-through height on tired legs.',
      );
    }
    if (drills.isEmpty) {
      drills.addAll([
        DrillItem(
          title: isZh ? '近距定型热身' : 'Close-Range Form Shooting',
          duration: isZh ? '5 分钟 · 30 球' : '5 min · 30 makes',
          instructions: isZh
              ? '在油漆区边缘连续投篮，要求每球都保持完全伸肘与高弧度空心入网。'
              : 'Work around the paint focusing on soft touch, high arc, and holding your follow-through until the net snaps.',
        ),
        DrillItem(
          title: isZh ? '节奏一致性挑战' : 'Swish Consistency Series',
          duration: isZh ? '5 分钟 · 20 球' : '5 min · 20 shots',
          instructions: isZh
              ? '从同一投篮点连续拍摄 5 球并对比肘部角度偏差，目标控制在 ±5° 以内。'
              : 'Film 5 consecutive reps from one spot and keep your release elbow extension within ±5° across every shot.',
        ),
      ]);
    } else if (drills.length == 1) {
      drills.add(
        DrillItem(
          title: isZh ? '近距高弧度定型' : 'High-Arc Form Shooting',
          duration: isZh ? '5 分钟 · 25 球' : '5 min · 25 makes',
          instructions: isZh
              ? '将视线锁定篮筐后沿，保持举球到出手一气呵成并观察球的回旋。'
              : 'Fix your eyes on the back rim, lift smoothly through your shooting line, and hold a relaxed gooseneck finish.',
        ),
      );
    }

    final styleLabel = _buildStyleSummary(metrics, isZh);
    final headline = _buildHeadline(metrics.formScore, improvements.isNotEmpty, isZh);
    final matchedName = archetypeMatch?['topArchetypeName'] as String?;
    final matchedPct = (archetypeMatch?['similarityPercent'] as num?)?.round();
    final matchPrefix = (matchedName != null && matchedPct != null)
        ? (isZh
            ? '当前动作最接近 $matchedName（$matchedPct%）。'
            : 'Closest style match: $matchedName ($matchedPct%). ')
        : '';
    final benchmarkNote = isZh
        ? '$matchPrefix对标现代高出手标准区间：举球肘角 80°–110°、出手伸展 155°–178°、屈膝蓄力 115°–145°、躯干倾角 ≤12°。'
        : '${matchPrefix}Benchmarked against modern high-release form ranges: 80°–110° set pocket, 155°–178° release extension, 115°–145° knee load, ≤12° torso lean.';

    return AiCoachReport(
      overallScore: metrics.formScore,
      headline: headline,
      shotStyleSummary: styleLabel,
      strengths: strengths.take(3).toList(),
      improvements: improvements.take(2).toList(),
      drills: drills.take(2).toList(),
      proBenchmarkNote: benchmarkNote,
      source: 'local',
    );
  }

  String _buildStyleSummary(ShotMetrics metrics, bool isZh) {
    final tempo = metrics.releaseTempoMs;
    switch (metrics.shotStyle) {
      case ShotStyle.oneMotion:
        return isZh
            ? '一段式发力（One-Motion · 举球到出手 ${tempo}ms）'
            : 'One-Motion ($tempo ms from set to release)';
      case ShotStyle.twoMotion:
        return isZh
            ? '二段式发力（Two-Motion · 举球到出手 ${tempo}ms）'
            : 'Two-Motion ($tempo ms from set to release)';
      case ShotStyle.unknown:
        return isZh ? '混合节奏投篮' : 'Balanced hybrid tempo';
    }
  }

  String _buildHeadline(int score, bool hasFix, bool isZh) {
    if (score >= 90) {
      return isZh
          ? '教科书级发力结构，保持一致性就是王道'
          : 'Textbook shooting mechanics — lock in repeatability';
    }
    if (score >= 78) {
      return isZh
          ? '整体动作扎实，微调一处关键细节即可更稳'
          : hasFix
              ? 'Solid foundation with one clear unlock for range'
              : 'Strong overall rhythm with clean balance';
    }
    if (score >= 60) {
      return isZh
          ? '发力链条已成型，重点打磨下肢与出手伸展'
          : 'Promising frame — tighten extension and lower-body load';
    }
    return isZh
        ? '先把动作框架稳住，从近距离定型练起'
        : 'Build a repeatable base starting from close-range form reps';
  }
}

/// Strips accidental trailing Supabase path segments such as `/rest/v1/` or
/// `/functions/v1/analyze-shot` so users can paste any project URL safely.
String normalizeSupabaseBaseUrl(String raw) {
  var cleaned = raw.trim().replaceAll(RegExp(r'/+$'), '');
  for (final suffix in const [
    '/functions/v1/analyze-shot',
    '/functions/v1',
    '/rest/v1',
  ]) {
    if (cleaned.toLowerCase().endsWith(suffix)) {
      cleaned = cleaned.substring(0, cleaned.length - suffix.length);
      cleaned = cleaned.replaceAll(RegExp(r'/+$'), '');
    }
  }
  return cleaned;
}

/// Diagnostic result returned by [CloudGeminiCoachService.testConnection].
class ConnectionTestResult {
  final bool ok;
  final int? statusCode;
  final String message;
  final String? sampleHeadline;

  const ConnectionTestResult({
    required this.ok,
    this.statusCode,
    required this.message,
    this.sampleHeadline,
  });
}

/// Calls the Supabase Edge Function (`analyze-shot`) powered by any configured
/// OpenAI-compatible model (Qwen-VL, Gemini 2.5 Flash, DeepSeek, etc.).
/// Safely falls back to [LocalRuleBasedCoachService] whenever [supabaseUrl] is
/// empty or a network error occurs.
class CloudGeminiCoachService implements AiCoachService {
  final String supabaseUrl;
  final String? anonKey;
  final AiCoachService _fallback;

  CloudGeminiCoachService({
    required this.supabaseUrl,
    this.anonKey,
    AiCoachService? fallback,
  }) : _fallback = fallback ?? LocalRuleBasedCoachService();

  Map<String, String> _buildHeaders() => <String, String>{
        'Content-Type': 'application/json',
        if (anonKey != null && anonKey!.isNotEmpty) ...{
          'apikey': anonKey!,
          'Authorization': 'Bearer $anonKey',
        },
      };

  /// Sends a lightweight sample payload (no images) to verify that the
  /// Edge Function is reachable, unblocked, and returning valid JSON.
  Future<ConnectionTestResult> testConnection({
    required String languageCode,
  }) async {
    final baseUrl = normalizeSupabaseBaseUrl(supabaseUrl);
    if (baseUrl.isEmpty) {
      return ConnectionTestResult(
        ok: false,
        message: languageCode.startsWith('zh')
            ? '请先输入 Supabase 项目地址。'
            : 'Please enter your Supabase project URL first.',
      );
    }

    final uri = Uri.parse('$baseUrl/functions/v1/analyze-shot');
    const sampleMetrics = ShotMetrics(
      setPointIndex: 15,
      releaseIndex: 22,
      followThroughIndex: 27,
      setElbowAngle: 94.0,
      releaseExtensionAngle: 164.0,
      kneeBendAngle: 129.0,
      torsoLeanAngle: 5.0,
      releaseTempoMs: 350,
      formScore: 93,
      shotStyle: ShotStyle.oneMotion,
    );

    try {
      final response = await http
          .post(
            uri,
            headers: _buildHeaders(),
            body: jsonEncode({
              'metrics': sampleMetrics.toJson(),
              'hand': ShootingHand.right.apiValue,
              'languageCode': languageCode,
              'keyframesBase64': const <String>[],
            }),
          )
          .timeout(const Duration(seconds: 20));

      final code = response.statusCode;
      if (code >= 200 && code < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final report = AiCoachReport.fromJson(decoded);
        return ConnectionTestResult(
          ok: true,
          statusCode: code,
          message: 'HTTP $code',
          sampleHeadline: report.headline,
        );
      }

      final snippet = response.body.trim();
      final shortBody =
          snippet.length > 180 ? '${snippet.substring(0, 180)}...' : snippet;
      final hint = switch (code) {
        401 => languageCode.startsWith('zh')
            ? '鉴权拦截：请在 Supabase 后台关闭 analyze-shot 的 Enforce JWT Verification。'
            : 'Auth rejected: disable Enforce JWT Verification on analyze-shot in Supabase.',
        404 => languageCode.startsWith('zh')
            ? '未找到函数：请确认 URL 正确且已部署 analyze-shot。'
            : 'Function not found: verify the project URL and deploy analyze-shot.',
        _ => shortBody.isEmpty ? 'Unexpected server response.' : shortBody,
      };

      return ConnectionTestResult(
        ok: false,
        statusCode: code,
        message: 'HTTP $code — $hint',
      );
    } catch (e) {
      return ConnectionTestResult(
        ok: false,
        message: '$e',
      );
    }
  }

  @override
  Future<AiCoachReport> generateReport({
    required ShotMetrics metrics,
    required ShootingHand hand,
    required String languageCode,
    List<String>? keyframeImagePaths,
    Map<String, dynamic>? archetypeMatch,
  }) async {
    final baseUrl = normalizeSupabaseBaseUrl(supabaseUrl);
    if (baseUrl.isEmpty) {
      return _fallback.generateReport(
        metrics: metrics,
        hand: hand,
        languageCode: languageCode,
        keyframeImagePaths: keyframeImagePaths,
        archetypeMatch: archetypeMatch,
      );
    }

    try {
      final keyframesBase64 = <String>[];
      if (!kIsWeb && keyframeImagePaths != null) {
        for (final path in keyframeImagePaths.take(3)) {
          final file = File(path);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            keyframesBase64.add(base64Encode(bytes));
          }
        }
      }

      final uri = Uri.parse('$baseUrl/functions/v1/analyze-shot');
      final response = await http
          .post(
            uri,
            headers: _buildHeaders(),
            body: jsonEncode({
              'metrics': metrics.toJson(),
              'hand': hand.apiValue,
              'languageCode': languageCode,
              'keyframesBase64': keyframesBase64,
              if (archetypeMatch != null) 'archetypeMatch': archetypeMatch,
            }),
          )
          .timeout(const Duration(seconds: 18));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        return AiCoachReport.fromJson(decoded);
      }

      debugPrint(
        'CloudGeminiCoachService HTTP ${response.statusCode}: falling back to local coach.',
      );
    } catch (e) {
      debugPrint('CloudGeminiCoachService error: $e — falling back to local coach.');
    }

    return _fallback.generateReport(
      metrics: metrics,
      hand: hand,
      languageCode: languageCode,
      keyframeImagePaths: keyframeImagePaths,
      archetypeMatch: archetypeMatch,
    );
  }
}
