import 'package:flutter/foundation.dart';

import '../../core/geometry/consistency_calculator.dart';
import '../../core/geometry/pro_archetype_matcher.dart';
import '../../core/models/shooting_hand.dart';
import '../../core/models/shot_analysis.dart';
import '../../core/services/ai_coach_service.dart';
import '../../core/services/analysis_repository.dart';
import '../../core/services/demo_shot_factory.dart';
import '../../core/services/pose_sequence_analyzer.dart';

/// Manages the shot analysis history, offline demo creation, and full
/// video-to-report orchestration.
class HomeViewModel extends ChangeNotifier {
  final AnalysisRepository _repository;
  final PoseSequenceAnalyzer _sequenceAnalyzer;

  HomeViewModel({
    required AnalysisRepository repository,
    PoseSequenceAnalyzer? sequenceAnalyzer,
  })  : _repository = repository,
        _sequenceAnalyzer = sequenceAnalyzer ?? PoseSequenceAnalyzer();

  List<ShotAnalysis> _analyses = [];
  bool _isLoading = true;

  List<ShotAnalysis> get analyses => List.unmodifiable(_analyses);
  bool get isLoading => _isLoading;
  int get totalShots => _analyses.length;

  double get avgFormScore {
    if (_analyses.isEmpty) return 0.0;
    final total = _analyses.fold<int>(
      0,
      (sum, item) => sum + item.report.overallScore,
    );
    return total / _analyses.length;
  }

  double get avgConsistency {
    if (_analyses.isEmpty) return 0.0;
    final total = _analyses.fold<double>(
      0.0,
      (sum, item) => sum + item.consistencyScore,
    );
    return total / _analyses.length;
  }

  ShotAnalysis? findById(String id) {
    return _analyses.where((a) => a.id == id).firstOrNull;
  }

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    _analyses = await _repository.getAll();
    _isLoading = false;
    notifyListeners();
  }

  /// Generates and persists the built-in Demo Shot without consuming quota.
  Future<ShotAnalysis> createDemoAnalysis({
    required ShootingHand hand,
    required String languageCode,
  }) async {
    final demo = await DemoShotFactory.buildDemoAnalysis(
      hand: hand,
      languageCode: languageCode,
    );
    await _repository.save(demo);
    _analyses = [demo, ..._analyses];
    notifyListeners();
    return demo;
  }

  /// Full offline-to-AI pipeline for a real imported or recorded video clip.
  Future<ShotAnalysis> analyzeVideoClip({
    required String videoPath,
    required ShootingHand hand,
    required String languageCode,
    required AiCoachService coachService,
    void Function(double progress, String stage)? onProgress,
  }) async {
    final result = await _sequenceAnalyzer.analyzeVideo(
      videoPath: videoPath,
      hand: hand,
      onProgress: onProgress,
    );

    onProgress?.call(0.9, 'reporting');
    final archetypeMatch = ProArchetypeMatcher.match(
      metrics: result.metrics,
      frames: result.frames,
      hand: hand,
    );
    final report = await coachService.generateReport(
      metrics: result.metrics,
      hand: hand,
      languageCode: languageCode,
      keyframeImagePaths: result.keyframeImagePaths,
      archetypeMatch: archetypeMatch.toPromptJson(),
    );

    final priorAngles = _analyses
        .take(20)
        .map((a) => a.metrics.releaseExtensionAngle)
        .toList();
    final consistency = ConsistencyCalculator.calculateConsistencyScore(
      result.metrics.releaseExtensionAngle,
      priorAngles,
    );

    final shotNumber = _analyses.where((a) => !a.isDemo).length + 1;
    final analysis = ShotAnalysis(
      id: 'shot_${DateTime.now().millisecondsSinceEpoch}',
      createdAt: DateTime.now(),
      title: languageCode.startsWith('zh')
          ? '投篮分析 #$shotNumber'
          : 'Shot Breakdown #$shotNumber',
      videoPath: videoPath,
      isDemo: false,
      shootingHand: hand,
      metrics: result.metrics,
      report: report,
      frames: result.frames,
      consistencyScore: consistency,
      ballArc: result.ballArc,
    );

    await _repository.save(analysis);
    _analyses = [analysis, ..._analyses];
    onProgress?.call(1.0, 'done');
    notifyListeners();
    return analysis;
  }

  Future<void> updateShotResult(String id, bool? isMade) async {
    final index = _analyses.indexWhere((a) => a.id == id);
    if (index == -1) return;
    final updated = isMade == null
        ? _analyses[index].copyWith(clearIsMade: true)
        : _analyses[index].copyWith(isMade: isMade);
    await _repository.save(updated);
    _analyses[index] = updated;
    notifyListeners();
  }

  Future<void> deleteAnalysis(String id) async {
    await _repository.deleteById(id);
    _analyses.removeWhere((a) => a.id == id);
    notifyListeners();
  }

  Future<void> clearAll() async {
    await _repository.clearAll();
    _analyses = [];
    notifyListeners();
  }
}
