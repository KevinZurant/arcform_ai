/// A targeted shooting drill recommended by the AI Coach.
class DrillItem {
  final String title;
  final String duration;
  final String instructions;

  const DrillItem({
    required this.title,
    required this.duration,
    required this.instructions,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'duration': duration,
        'instructions': instructions,
      };

  factory DrillItem.fromJson(Map<String, dynamic> json) {
    return DrillItem(
      title: json['title'] as String? ?? 'Form Shooting',
      duration: json['duration'] as String? ?? '5 min',
      instructions: json['instructions'] as String? ?? '',
    );
  }
}

/// Structured coaching diagnostic returned by either [LocalRuleBasedCoachService]
/// or the cloud Gemini 2.5 Flash Edge Function.
class AiCoachReport {
  final int overallScore;
  final String headline;
  final String shotStyleSummary;
  final List<String> strengths;
  final List<String> improvements;
  final List<DrillItem> drills;
  final String proBenchmarkNote;

  /// `"local"` for offline rules engine, `"cloud"` / `"gemini"` for cloud AI.
  final String source;

  const AiCoachReport({
    required this.overallScore,
    required this.headline,
    required this.shotStyleSummary,
    required this.strengths,
    required this.improvements,
    required this.drills,
    required this.proBenchmarkNote,
    required this.source,
  });

  bool get isCloudAi => source != 'local';

  Map<String, dynamic> toJson() => {
        'overallScore': overallScore,
        'headline': headline,
        'shotStyleSummary': shotStyleSummary,
        'strengths': strengths,
        'improvements': improvements,
        'drills': drills.map((d) => d.toJson()).toList(),
        'proBenchmarkNote': proBenchmarkNote,
        'source': source,
      };

  factory AiCoachReport.fromJson(Map<String, dynamic> json) {
    return AiCoachReport(
      overallScore: (json['overallScore'] as num?)?.toInt() ?? 0,
      headline: json['headline'] as String? ?? '',
      shotStyleSummary: json['shotStyleSummary'] as String? ?? '',
      strengths: (json['strengths'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      improvements: (json['improvements'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      drills: (json['drills'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(DrillItem.fromJson)
          .toList(),
      proBenchmarkNote: json['proBenchmarkNote'] as String? ?? '',
      source: json['source'] as String? ?? 'local',
    );
  }
}
