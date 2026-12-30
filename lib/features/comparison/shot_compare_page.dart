import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme.dart';
import '../../core/geometry/ball_trajectory_fitter.dart';
import '../../core/geometry/geometry_math.dart';
import '../../core/geometry/pose_point.dart';
import '../../core/geometry/pose_sequence_smoother.dart';
import '../../core/geometry/pro_archetype_matcher.dart';
import '../../core/geometry/pro_ghost_generator.dart';
import '../../core/geometry/shot_comparison_sync.dart';
import '../../core/models/shooting_hand.dart';
import '../../core/models/shot_analysis.dart';
import '../home/home_viewmodel.dart';
import '../playback_hud/pose_hud_painter.dart';

/// Side-by-side Before / After comparison workspace locked to both shots'
/// exact Release frame (`relativeMs == 0`).
class ShotComparePage extends StatefulWidget {
  final String? initialLeftId;
  final String? initialRightId;

  const ShotComparePage({
    super.key,
    this.initialLeftId,
    this.initialRightId,
  });

  @override
  State<ShotComparePage> createState() => _ShotComparePageState();
}

class _ShotComparePageState extends State<ShotComparePage>
    with SingleTickerProviderStateMixin {
  ShotAnalysis? _beforeShot;
  ShotAnalysis? _afterShot;
  List<PoseFrame> _beforeFrames = const [];
  List<PoseFrame> _afterFrames = const [];
  BallArcTrajectory? _beforeArc;
  BallArcTrajectory? _afterArc;
  ShotComparisonTimeline? _timeline;

  VideoPlayerController? _beforeVideo;
  VideoPlayerController? _afterVideo;
  int _beforeLoadToken = 0;
  int _afterLoadToken = 0;
  bool _seekingBefore = false;
  bool _seekingAfter = false;

  late AnimationController _syncController;
  int _relativeMs = 0;
  double _speed = 0.5;
  bool _isPlaying = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _syncController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..addListener(_onSyncTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final analyses = context.read<HomeViewModel>().analyses;
    if (analyses.length < 2) return;

    ShotAnalysis? find(String? id) {
      if (id == null || id.isEmpty) return null;
      return analyses.where((a) => a.id == id).firstOrNull;
    }

    final right = find(widget.initialRightId) ?? analyses.first;
    final leftCandidate = find(widget.initialLeftId);
    final left = (leftCandidate != null && leftCandidate.id != right.id)
        ? leftCandidate
        : analyses.firstWhere((a) => a.id != right.id, orElse: () => analyses[1]);

    _applyShots(before: left, after: right);
  }

  @override
  void dispose() {
    _beforeLoadToken++;
    _afterLoadToken++;
    _syncController.dispose();
    _beforeVideo?.dispose();
    _afterVideo?.dispose();
    super.dispose();
  }

  void _applyShots({
    required ShotAnalysis before,
    required ShotAnalysis after,
  }) {
    _syncController.stop();
    _isPlaying = false;

    _beforeShot = before;
    _afterShot = after;
    _beforeFrames = PoseSequenceSmoother.fillShortGaps(before.frames);
    _afterFrames = PoseSequenceSmoother.fillShortGaps(after.frames);
    _beforeArc = before.ballArc ?? _fallbackArc(before, _beforeFrames);
    _afterArc = after.ballArc ?? _fallbackArc(after, _afterFrames);

    final timeline = ShotComparisonSync.computeTimeline(
      beforeFrames: _beforeFrames,
      beforeMetrics: before.metrics,
      afterFrames: _afterFrames,
      afterMetrics: after.metrics,
    );
    _timeline = timeline;
    _relativeMs = 0;

    final durMs = (timeline.totalDurationMs / _speed).round().clamp(500, 14000);
    _syncController.duration = Duration(milliseconds: durMs);
    final normalizedZero =
        ((0 - timeline.minRelativeMs) / timeline.totalDurationMs)
            .clamp(0.0, 1.0);
    _syncController.value = normalizedZero;

    _initVideo(isBefore: true, shot: before);
    _initVideo(isBefore: false, shot: after);
    if (mounted) setState(() {});
  }

  Future<void> _initVideo({
    required bool isBefore,
    required ShotAnalysis shot,
  }) async {
    final token = isBefore ? ++_beforeLoadToken : ++_afterLoadToken;
    final previous = isBefore ? _beforeVideo : _afterVideo;
    if (isBefore) {
      _beforeVideo = null;
    } else {
      _afterVideo = null;
    }
    await previous?.dispose();

    final videoPath = shot.videoPath;
    if (kIsWeb || shot.isDemo || videoPath == null || !File(videoPath).existsSync()) {
      if (mounted) setState(() {});
      return;
    }

    final controller = VideoPlayerController.file(File(videoPath));
    try {
      await controller.initialize();
      await controller.setVolume(0);
      final currentToken = isBefore ? _beforeLoadToken : _afterLoadToken;
      if (!mounted || token != currentToken) {
        await controller.dispose();
        return;
      }
      if (isBefore) {
        _beforeVideo = controller;
      } else {
        _afterVideo = controller;
      }
      await _seekVideosToRelative(_relativeMs, force: true);
      if (mounted) setState(() {});
    } catch (_) {
      await controller.dispose();
    }
  }

  BallArcTrajectory? _fallbackArc(ShotAnalysis shot, List<PoseFrame> frames) {
    if (frames.isEmpty) return null;
    final relIdx = shot.metrics.releaseIndex.clamp(0, frames.length - 1);
    final relFrame = frames[relIdx];
    final isRight = shot.shootingHand == ShootingHand.right;
    final wrist = relFrame[
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist];
    if (!GeometryMath.isVisible(wrist)) return null;
    final facingSign = ProGhostGenerator.detectFacingSign(
      frames,
      shot.metrics.releaseIndex,
      shot.shootingHand,
    );
    final props = ProGhostGenerator.measureSequence(frames, shot.shootingHand);
    final sign = facingSign >= 0 ? 1.0 : -1.0;
    return BallTrajectoryFitter.buildEstimatedFallback(
      metrics: shot.metrics,
      releaseTimestampMs: relFrame.timestampMs,
      releaseX: wrist!.x + sign * props.torsoLen * 0.08,
      releaseY: wrist.y - props.torsoLen * 0.14,
      imageWidth: relFrame.imageWidth <= 0 ? 720.0 : relFrame.imageWidth,
      imageHeight: relFrame.imageHeight <= 0 ? 1280.0 : relFrame.imageHeight,
      facingSign: facingSign,
      torsoLen: props.torsoLen,
    );
  }

  void _onSyncTick() {
    final timeline = _timeline;
    if (timeline == null || !mounted) return;
    final nextRel = (timeline.minRelativeMs +
            _syncController.value * timeline.totalDurationMs)
        .round();
    if (nextRel != _relativeMs) {
      setState(() => _relativeMs = nextRel);
      _seekVideosToRelative(nextRel);
    }
  }

  Future<void> _seekVideosToRelative(int relMs, {bool force = false}) async {
    final timeline = _timeline;
    if (timeline == null) return;

    final beforeCtrl = _beforeVideo;
    if (beforeCtrl != null &&
        beforeCtrl.value.isInitialized &&
        (force || !_seekingBefore)) {
      _seekingBefore = true;
      final target = (timeline.beforeReleaseMs + relMs).clamp(
        0,
        beforeCtrl.value.duration.inMilliseconds,
      );
      try {
        await beforeCtrl.seekTo(Duration(milliseconds: target));
      } catch (_) {}
      _seekingBefore = false;
    }

    final afterCtrl = _afterVideo;
    if (afterCtrl != null &&
        afterCtrl.value.isInitialized &&
        (force || !_seekingAfter)) {
      _seekingAfter = true;
      final target = (timeline.afterReleaseMs + relMs).clamp(
        0,
        afterCtrl.value.duration.inMilliseconds,
      );
      try {
        await afterCtrl.seekTo(Duration(milliseconds: target));
      } catch (_) {}
      _seekingAfter = false;
    }
  }

  void _togglePlay() {
    if (_timeline == null) return;
    if (_syncController.isAnimating) {
      _syncController.stop();
      setState(() => _isPlaying = false);
    } else {
      _syncController.repeat();
      setState(() => _isPlaying = true);
    }
  }

  void _setSpeed(double newSpeed) {
    final timeline = _timeline;
    if (timeline == null) return;
    final wasPlaying = _syncController.isAnimating;
    final currentVal = _syncController.value;
    setState(() => _speed = newSpeed);
    _syncController.duration = Duration(
      milliseconds: (timeline.totalDurationMs / newSpeed).round().clamp(500, 14000),
    );
    _syncController.value = currentVal;
    if (wasPlaying) _syncController.repeat();
  }

  void _jumpToRelativeMs(int relMs) {
    final timeline = _timeline;
    if (timeline == null) return;
    _syncController.stop();
    final clamped = relMs.clamp(timeline.minRelativeMs, timeline.maxRelativeMs);
    _syncController.value =
        ((clamped - timeline.minRelativeMs) / timeline.totalDurationMs)
            .clamp(0.0, 1.0);
    setState(() {
      _isPlaying = false;
      _relativeMs = clamped;
    });
    _seekVideosToRelative(clamped, force: true);
  }

  Future<void> _pickShot({required bool isBefore}) async {
    final l10n = AppLocalizations.of(context);
    final analyses = context.read<HomeViewModel>().analyses;
    final current = isBefore ? _beforeShot : _afterShot;

    final chosen = await showModalBottomSheet<ShotAnalysis>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(
              '${l10n.pickShotTitle} (${isBefore ? l10n.beforeLabel : l10n.afterLabel})',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            ...analyses.map(
              (shot) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: CircleAvatar(
                  backgroundColor: AppColors.surfaceElevated,
                  child: Text(
                    '${shot.report.overallScore}',
                    style: const TextStyle(
                      color: AppColors.accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                title: Text(
                  shot.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  'Set ${shot.metrics.setElbowAngle.round()}° · Rel ${shot.metrics.releaseExtensionAngle.round()}°',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                trailing: current?.id == shot.id
                    ? const Icon(Icons.check_circle_rounded, color: AppColors.accent)
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(shot),
              ),
            ),
          ],
        ),
      ),
    );

    if (chosen == null || !mounted || _beforeShot == null || _afterShot == null) {
      return;
    }
    _applyShots(
      before: isBefore ? chosen : _beforeShot!,
      after: isBefore ? _afterShot! : chosen,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final before = _beforeShot;
    final after = _afterShot;
    final timeline = _timeline;

    if (before == null || after == null || timeline == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.compareTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.needTwoShots,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => context.go('/'),
                  child: Text(l10n.backHome),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final beforeIdx = ShotComparisonSync.frameIndexAtRelativeMs(
      _beforeFrames,
      timeline.beforeReleaseMs,
      _relativeMs,
    );
    final afterIdx = ShotComparisonSync.frameIndexAtRelativeMs(
      _afterFrames,
      timeline.afterReleaseMs,
      _relativeMs,
    );
    final beforeFrame = _beforeFrames.isEmpty ? null : _beforeFrames[beforeIdx];
    final afterFrame = _afterFrames.isEmpty ? null : _afterFrames[afterIdx];

    final deltas = ShotComparisonSync.computeDeltas(
      before: before,
      after: after,
    );
    final beforeMatch = ProArchetypeMatcher.match(
      metrics: before.metrics,
      frames: _beforeFrames,
      hand: before.shootingHand,
    ).topMatch;
    final afterMatch = ProArchetypeMatcher.match(
      metrics: after.metrics,
      frames: _afterFrames,
      hand: after.shootingHand,
    ).topMatch;

    final relText =
        '${_relativeMs >= 0 ? '+' : ''}${(_relativeMs / 1000).toStringAsFixed(2)}s'
        '${_relativeMs.abs() <= 35 ? ' REL' : ''}';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.compareTitle,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: _SelectorPill(
                  tag: l10n.beforeLabel,
                  title: before.title,
                  score: before.report.overallScore,
                  accent: AppColors.textSecondary,
                  onTap: () => _pickShot(isBefore: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SelectorPill(
                  tag: l10n.afterLabel,
                  title: after.title,
                  score: after.report.overallScore,
                  accent: AppColors.accent,
                  onTap: () => _pickShot(isBefore: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ComparePane(
                  label: l10n.beforeLabel,
                  accent: AppColors.textSecondary,
                  shot: before,
                  frame: beforeFrame,
                  arc: _beforeArc,
                  videoController: _beforeVideo,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ComparePane(
                  label: l10n.afterLabel,
                  accent: AppColors.accent,
                  shot: after,
                  frame: afterFrame,
                  arc: _afterArc,
                  videoController: _afterVideo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      relText,
                      style: TextStyle(
                        color: _relativeMs.abs() <= 35
                            ? AppColors.accent
                            : AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _jumpToRelativeMs(0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: AppColors.accent.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          l10n.syncToRelease,
                          style: const TextStyle(
                            color: AppColors.accent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _relativeMs
                      .toDouble()
                      .clamp(
                        timeline.minRelativeMs.toDouble(),
                        timeline.maxRelativeMs.toDouble(),
                      ),
                  min: timeline.minRelativeMs.toDouble(),
                  max: timeline.maxRelativeMs.toDouble(),
                  onChanged: (v) => _jumpToRelativeMs(v.round()),
                ),
                Row(
                  children: [
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _togglePlay,
                      icon: Icon(
                        _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ...[0.25, 0.5, 1.0].map(
                      (s) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onTap: () => _setSpeed(s),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: _speed == s
                                  ? AppColors.primary.withValues(alpha: 0.22)
                                  : AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _speed == s
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                            ),
                            child: Text(
                              '${s == 1.0 ? '1' : s}x',
                              style: TextStyle(
                                color: _speed == s
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.deltaTitle,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 12),
                _DeltaRow(
                  label: l10n.formScoreLabel,
                  beforeText: '${before.report.overallScore}',
                  afterText: '${after.report.overallScore}',
                  deltaText:
                      '${deltas.scoreDelta >= 0 ? '+' : ''}${deltas.scoreDelta}',
                  positiveIsGood: deltas.scoreDelta >= 0,
                ),
                _DeltaRow(
                  label: l10n.metricSetElbow,
                  beforeText: '${before.metrics.setElbowAngle.round()}°',
                  afterText: '${after.metrics.setElbowAngle.round()}°',
                  deltaText:
                      '${deltas.setElbowDelta >= 0 ? '+' : ''}${deltas.setElbowDelta.round()}°',
                  positiveIsGood: (after.metrics.setElbowAngle - 95).abs() <=
                      (before.metrics.setElbowAngle - 95).abs(),
                ),
                _DeltaRow(
                  label: l10n.metricReleaseExt,
                  beforeText: '${before.metrics.releaseExtensionAngle.round()}°',
                  afterText: '${after.metrics.releaseExtensionAngle.round()}°',
                  deltaText:
                      '${deltas.releaseExtDelta >= 0 ? '+' : ''}${deltas.releaseExtDelta.round()}°',
                  positiveIsGood: deltas.releaseExtDelta >= 0,
                ),
                _DeltaRow(
                  label: l10n.metricKneeLoad,
                  beforeText: before.metrics.kneeBendAngle != null
                      ? '${before.metrics.kneeBendAngle!.round()}°'
                      : '--',
                  afterText: after.metrics.kneeBendAngle != null
                      ? '${after.metrics.kneeBendAngle!.round()}°'
                      : '--',
                  deltaText: deltas.kneeDelta != null
                      ? '${deltas.kneeDelta! >= 0 ? '+' : ''}${deltas.kneeDelta!.round()}°'
                      : '--',
                  positiveIsGood: (deltas.kneeDelta ?? 0).abs() <= 15,
                ),
                _DeltaRow(
                  label: l10n.axisTempo,
                  beforeText: '${before.metrics.releaseTempoMs}ms',
                  afterText: '${after.metrics.releaseTempoMs}ms',
                  deltaText:
                      '${deltas.tempoDeltaMs >= 0 ? '+' : ''}${deltas.tempoDeltaMs}ms',
                  positiveIsGood: deltas.tempoDeltaMs <= 0,
                ),
                _DeltaRow(
                  label: l10n.launchArcLabel,
                  beforeText: before.ballArc != null
                      ? '${before.ballArc!.launchAngleDeg.round()}°'
                      : '--',
                  afterText: after.ballArc != null
                      ? '${after.ballArc!.launchAngleDeg.round()}°'
                      : '--',
                  deltaText: deltas.arcDeltaDeg != null
                      ? '${deltas.arcDeltaDeg! >= 0 ? '+' : ''}${deltas.arcDeltaDeg!.round()}°'
                      : '--',
                  positiveIsGood: (deltas.arcDeltaDeg ?? 0) >= 0,
                ),
                const Divider(color: AppColors.border, height: 22),
                Text(
                  l10n.archetypeShiftLabel,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${beforeMatch.archetype.shortLabel(l10n.isZh)} ${beforeMatch.similarityPercent}%  →  '
                  '${afterMatch.archetype.shortLabel(l10n.isZh)} ${afterMatch.similarityPercent}%',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectorPill extends StatelessWidget {
  final String tag;
  final String title;
  final int score;
  final Color accent;
  final VoidCallback onTap;

  const _SelectorPill({
    required this.tag,
    required this.title,
    required this.score,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tag,
                    style: TextStyle(
                      color: accent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '$score',
              style: TextStyle(
                color: accent,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            const Icon(
              Icons.unfold_more_rounded,
              size: 16,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ComparePane extends StatelessWidget {
  final String label;
  final Color accent;
  final ShotAnalysis shot;
  final PoseFrame? frame;
  final BallArcTrajectory? arc;
  final VideoPlayerController? videoController;

  const _ComparePane({
    required this.label,
    required this.accent,
    required this.shot,
    required this.frame,
    required this.arc,
    required this.videoController,
  });

  @override
  Widget build(BuildContext context) {
    final hasVideo =
        videoController != null && videoController!.value.isInitialized;
    return AspectRatio(
      aspectRatio: 9 / 14,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasVideo)
                FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: videoController!.value.size.width,
                    height: videoController!.value.size.height,
                    child: VideoPlayer(videoController!),
                  ),
                ),
              if (frame != null)
                CustomPaint(
                  painter: PoseHudPainter(
                    frame: frame!,
                    shootingHand: shot.shootingHand,
                    showHud: true,
                    showGrid: !hasVideo,
                    phaseLabel: label,
                    phaseColor: accent,
                    ballArc: arc,
                    showArc: arc != null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeltaRow extends StatelessWidget {
  final String label;
  final String beforeText;
  final String afterText;
  final String deltaText;
  final bool positiveIsGood;

  const _DeltaRow({
    required this.label,
    required this.beforeText,
    required this.afterText,
    required this.deltaText,
    required this.positiveIsGood,
  });

  @override
  Widget build(BuildContext context) {
    final chipColor = positiveIsGood ? AppColors.accent : AppColors.amber;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              '$beforeText → $afterText',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 3),
            decoration: BoxDecoration(
              color: chipColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              deltaText,
              style: TextStyle(
                color: chipColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
