import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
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
import '../../core/geometry/shot_phase_detector.dart';
import '../../core/models/shooting_hand.dart';
import '../../core/models/shot_analysis.dart';
import '../../core/services/analysis_repository.dart';
import '../../core/services/monetization_service.dart';
import '../home/home_viewmodel.dart';
import '../playback_hud/pose_hud_painter.dart';
import '../share_export/share_card_sheet.dart';
import '../share_export/video_export_sheet.dart';

class AnalysisDetailPage extends StatefulWidget {
  final String analysisId;

  const AnalysisDetailPage({
    super.key,
    required this.analysisId,
  });

  @override
  State<AnalysisDetailPage> createState() => _AnalysisDetailPageState();
}

class _AnalysisDetailPageState extends State<AnalysisDetailPage>
    with SingleTickerProviderStateMixin {
  ShotAnalysis? _analysis;
  List<PoseFrame> _smoothedFrames = const [];
  ShooterProportions? _proportions;
  ArchetypeMatchReport? _matchReport;
  ProShootingArchetype? _selectedArchetype;
  BallArcTrajectory? _activeBallArc;
  ShotWindow _shotWindow = const ShotWindow(startIndex: 0, endIndex: 0);
  bool _loopShotOnly = false;
  bool _loading = true;
  int _frameIndex = 0;
  double _speed = 0.5;
  bool _showHud = true;
  bool _showGhost = false;
  bool _showArc = true;
  int _facingSign = 1;
  bool _isPlaying = false;

  VideoPlayerController? _videoController;
  AnimationController? _demoController;

  @override
  void initState() {
    super.initState();
    _loadAnalysis();
  }

  @override
  void dispose() {
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    _demoController?.dispose();
    super.dispose();
  }

  Future<void> _loadAnalysis() async {
    final homeVm = context.read<HomeViewModel>();
    var shot = homeVm.findById(widget.analysisId);
    shot ??= await context.read<AnalysisRepository>().getById(widget.analysisId);

    if (!mounted) return;
    if (shot == null) {
      setState(() => _loading = false);
      return;
    }

    _analysis = shot;
    _smoothedFrames = PoseSequenceSmoother.fillShortGaps(shot.frames);
    _shotWindow = ShotPhaseDetector.computeShotWindow(
      _smoothedFrames,
      shot.metrics,
    );
    _loopShotOnly = _shotWindow.startIndex > 2 ||
        _shotWindow.endIndex < _smoothedFrames.length - 3;
    _proportions = ProGhostGenerator.measureSequence(
      _smoothedFrames,
      shot.shootingHand,
    );
    _matchReport = ProArchetypeMatcher.match(
      metrics: shot.metrics,
      frames: _smoothedFrames,
      hand: shot.shootingHand,
    );
    _selectedArchetype = _matchReport!.topMatch.archetype;
    _frameIndex = shot.metrics.releaseIndex.clamp(
      0,
      _smoothedFrames.isEmpty ? 0 : _smoothedFrames.length - 1,
    );
    _facingSign = ProGhostGenerator.detectFacingSign(
      _smoothedFrames,
      shot.metrics.releaseIndex,
      shot.shootingHand,
    );
    _activeBallArc = shot.ballArc ?? _buildFallbackArc(shot);

    final videoPath = shot.videoPath;
    if (!kIsWeb && !shot.isDemo && videoPath != null && File(videoPath).existsSync()) {
      await _initVideoPlayer(File(videoPath), shot);
    } else {
      _initDemoAnimator(shot);
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _initVideoPlayer(File file, ShotAnalysis shot) async {
    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setPlaybackSpeed(_speed);
      final targetMs = shot.frames[_frameIndex].timestampMs;
      await controller.seekTo(Duration(milliseconds: targetMs));
      controller.addListener(_onVideoTick);
      _videoController = controller;
    } catch (_) {
      await controller.dispose();
      _initDemoAnimator(shot);
    }
  }

  void _initDemoAnimator(ShotAnalysis shot) {
    final totalMs = shot.frames.isEmpty ? 1500 : shot.frames.last.timestampMs;
    final durationMs = (totalMs / _speed).round().clamp(400, 12000);
    _demoController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: durationMs),
    )..addListener(() {
        final frames = _analysis?.frames;
        if (frames == null || frames.isEmpty) return;
        final idx = (_demoController!.value * (frames.length - 1))
            .round()
            .clamp(0, frames.length - 1);
        if (idx != _frameIndex && mounted) {
          setState(() => _frameIndex = idx);
        }
      });

    if (shot.frames.length > 1) {
      _demoController!.value = _frameIndex / (shot.frames.length - 1);
    }
  }

  void _onVideoTick() {
    final controller = _videoController;
    final frames = _smoothedFrames.isNotEmpty ? _smoothedFrames : _analysis?.frames;
    if (controller == null || frames == null || frames.isEmpty) return;
    final posMs = controller.value.position.inMilliseconds;

    if (_loopShotOnly && controller.value.isPlaying) {
      final startMs = frames[_shotWindow.startIndex].timestampMs;
      final endMs = frames[_shotWindow.endIndex].timestampMs;
      if (posMs > endMs + 40) {
        controller.seekTo(Duration(milliseconds: startMs));
        return;
      }
    }

    var closestIdx = 0;
    var minDiff = (frames.first.timestampMs - posMs).abs();
    for (var i = 1; i < frames.length; i++) {
      final diff = (frames[i].timestampMs - posMs).abs();
      if (diff < minDiff) {
        minDiff = diff;
        closestIdx = i;
      }
    }
    if (closestIdx != _frameIndex && mounted) {
      setState(() => _frameIndex = closestIdx);
    }
    if (_isPlaying != controller.value.isPlaying && mounted) {
      setState(() => _isPlaying = controller.value.isPlaying);
    }
  }

  void _togglePlay() {
    final frames = _smoothedFrames.isNotEmpty ? _smoothedFrames : _analysis?.frames;
    final video = _videoController;
    if (video != null) {
      if (video.value.isPlaying) {
        video.pause();
        setState(() => _isPlaying = false);
      } else {
        if (_loopShotOnly && frames != null && frames.isNotEmpty) {
          final inWindow = _frameIndex >= _shotWindow.startIndex &&
              _frameIndex <= _shotWindow.endIndex;
          if (!inWindow) {
            final startMs = frames[_shotWindow.startIndex].timestampMs;
            video.seekTo(Duration(milliseconds: startMs));
            _frameIndex = _shotWindow.startIndex;
          }
        }
        video.setPlaybackSpeed(_speed);
        video.play();
        setState(() => _isPlaying = true);
      }
      return;
    }

    final anim = _demoController;
    if (anim != null) {
      if (anim.isAnimating) {
        anim.stop();
        setState(() => _isPlaying = false);
      } else {
        anim.repeat();
        setState(() => _isPlaying = true);
      }
    }
  }

  void _setSpeed(double newSpeed) {
    setState(() => _speed = newSpeed);
    _videoController?.setPlaybackSpeed(newSpeed);
    final anim = _demoController;
    final shot = _analysis;
    if (anim != null && shot != null && shot.frames.isNotEmpty) {
      final totalMs = shot.frames.last.timestampMs;
      final durationMs = (totalMs / newSpeed).round().clamp(400, 12000);
      final current = anim.value;
      final wasPlaying = anim.isAnimating;
      anim.duration = Duration(milliseconds: durationMs);
      anim.value = current;
      if (wasPlaying) anim.repeat();
    }
  }

  void _jumpToFrame(int index) {
    final shot = _analysis;
    if (shot == null || shot.frames.isEmpty) return;
    final clamped = index.clamp(0, shot.frames.length - 1);
    setState(() => _frameIndex = clamped);

    final video = _videoController;
    if (video != null) {
      video.pause();
      video.seekTo(Duration(milliseconds: shot.frames[clamped].timestampMs));
      setState(() => _isPlaying = false);
      return;
    }

    final anim = _demoController;
    if (anim != null && shot.frames.length > 1) {
      anim.stop();
      anim.value = clamped / (shot.frames.length - 1);
      setState(() => _isPlaying = false);
    }
  }

  bool _isInShotWindow(int index) =>
      index >= _shotWindow.startIndex && index <= _shotWindow.endIndex;

  String _phaseLabel(AppLocalizations l10n, ShotAnalysis shot) {
    if (_frameIndex < _shotWindow.startIndex) {
      return l10n.phasePreShot;
    }
    if (_frameIndex > _shotWindow.endIndex) {
      return l10n.phasePostShot;
    }
    if ((_frameIndex - shot.metrics.setPointIndex).abs() <= 1) {
      return l10n.phaseSetPoint;
    }
    if ((_frameIndex - shot.metrics.releaseIndex).abs() <= 1) {
      return l10n.phaseRelease;
    }
    if ((_frameIndex - shot.metrics.followThroughIndex).abs() <= 1) {
      return l10n.phaseFollowThrough;
    }
    return l10n.phaseShotMotion;
  }

  Color _phaseColor(ShotAnalysis shot) {
    if (!_isInShotWindow(_frameIndex)) {
      return AppColors.textMuted;
    }
    if ((_frameIndex - shot.metrics.setPointIndex).abs() <= 1) {
      return AppColors.primary;
    }
    if ((_frameIndex - shot.metrics.releaseIndex).abs() <= 1) {
      return AppColors.accent;
    }
    if ((_frameIndex - shot.metrics.followThroughIndex).abs() <= 1) {
      return AppColors.amber;
    }
    return AppColors.textSecondary;
  }

  Future<void> _confirmDelete(AppLocalizations l10n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(l10n.deleteShot),
        content: Text(l10n.deleteShotConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.delete,
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted && _analysis != null) {
      await context.read<HomeViewModel>().deleteAnalysis(_analysis!.id);
      if (mounted) context.go('/');
    }
  }

  Future<void> _updateResult(bool isMade) async {
    final shot = _analysis;
    if (shot == null) return;
    final nextValue = shot.isMade == isMade ? null : isMade;
    await context.read<HomeViewModel>().updateShotResult(shot.id, nextValue);
    setState(() {
      _analysis = nextValue == null
          ? shot.copyWith(clearIsMade: true)
          : shot.copyWith(isMade: nextValue);
    });
  }

  BallArcTrajectory? _buildFallbackArc(ShotAnalysis shot) {
    if (_smoothedFrames.isEmpty) return null;
    final relIdx = shot.metrics.releaseIndex.clamp(0, _smoothedFrames.length - 1);
    final relFrame = _smoothedFrames[relIdx];
    final isRight = shot.shootingHand == ShootingHand.right;
    final wrist = relFrame[
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist];
    if (!GeometryMath.isVisible(wrist)) return null;
    final sign = _facingSign >= 0 ? 1.0 : -1.0;
    final torsoLen = _proportions?.torsoLen ?? 180.0;
    return BallTrajectoryFitter.buildEstimatedFallback(
      metrics: shot.metrics,
      releaseTimestampMs: relFrame.timestampMs,
      releaseX: wrist!.x + sign * torsoLen * 0.08,
      releaseY: wrist.y - torsoLen * 0.14,
      imageWidth: relFrame.imageWidth <= 0 ? 720.0 : relFrame.imageWidth,
      imageHeight: relFrame.imageHeight <= 0 ? 1280.0 : relFrame.imageHeight,
      facingSign: _facingSign,
      torsoLen: torsoLen,
    );
  }

  void _openShareSheet(ShotAnalysis shot) {
    final selectedMatch = _selectedMatchResult();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ShareCardSheet(
        analysis: shot,
        archetypeMatch: selectedMatch,
        ballArc: _activeBallArc,
      ),
    );
  }

  void _openVideoExportSheet(ShotAnalysis shot) {
    final selectedMatch = _selectedMatchResult();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => VideoExportSheet(
        analysis: shot,
        initialIncludeGhost: _showGhost,
        initialIncludeArc: _showArc,
        archetype: selectedMatch?.archetype,
        matchPercent: selectedMatch?.similarityPercent,
        ballArc: _activeBallArc,
      ),
    );
  }

  ArchetypeMatchResult? _selectedMatchResult() {
    final report = _matchReport;
    if (report == null) return null;
    final selected = _selectedArchetype;
    return selected == null ? report.topMatch : report.byId(selected.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final monetization = context.watch<MonetizationService>();

    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final shot = _analysis;
    if (shot == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.analysisTitle)),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.shotNotFound),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => context.go('/'),
                child: Text(l10n.backHome),
              ),
            ],
          ),
        ),
      );
    }

    final isLocked = !shot.isDemo && !monetization.isPro;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          shot.title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            onPressed: () => _openShareSheet(shot),
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: l10n.shareCard,
          ),
          IconButton(
            onPressed: () => _confirmDelete(l10n),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          _buildHudStage(l10n, shot),
          const SizedBox(height: 12),
          _buildPlaybackControls(l10n, shot),
          if (_matchReport != null) ...[
            const SizedBox(height: 16),
            _buildArchetypeHeroCard(
              l10n,
              shot,
              _matchReport!,
              canSwitchAll: shot.isDemo || monetization.isPro,
            ),
          ],
          const SizedBox(height: 16),
          _buildReportHeader(l10n, shot),
          const SizedBox(height: 16),
          _buildMetricsGrid(l10n, shot),
          const SizedBox(height: 18),
          _buildListCard(
            title: l10n.strengthsTitle,
            items: shot.report.strengths,
            icon: Icons.check_circle_rounded,
            accent: AppColors.accent,
          ),
          const SizedBox(height: 12),
          if (isLocked)
            _buildLockedCoachingTeaser(l10n, shot)
          else ...[
            _buildListCard(
              title: l10n.fixesTitle,
              items: shot.report.improvements,
              icon: Icons.trending_up_rounded,
              accent: AppColors.primary,
            ),
            const SizedBox(height: 12),
            _buildDrillsCard(l10n, shot),
          ],
          const SizedBox(height: 16),
          _buildResultToggle(l10n, shot),
          const SizedBox(height: 12),
          Text(
            shot.report.proBenchmarkNote,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: ElevatedButton.icon(
                  onPressed: () => _openVideoExportSheet(shot),
                  icon: const Icon(Icons.movie_creation_rounded, size: 18),
                  label: Text(l10n.exportSlowMoVideo),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  onPressed: () => _openShareSheet(shot),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(l10n.posterCardButton),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLockedCoachingTeaser(AppLocalizations l10n, ShotAnalysis shot) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
            child: IgnorePointer(
              child: Column(
                children: [
                  _buildListCard(
                    title: l10n.fixesTitle,
                    items: shot.report.improvements,
                    icon: Icons.trending_up_rounded,
                    accent: AppColors.primary,
                  ),
                  const SizedBox(height: 12),
                  _buildDrillsCard(l10n, shot),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.55),
                  width: 1.4,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withValues(alpha: 0.18),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.6),
                      ),
                    ),
                    child: const Icon(
                      Icons.lock_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    l10n.lockedFixesTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.lockedFixesBody,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton.icon(
                    onPressed: () => context.push('/paywall'),
                    icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                    label: Text(l10n.unlockWithTrial),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHudStage(AppLocalizations l10n, ShotAnalysis shot) {
    final frames = _smoothedFrames.isNotEmpty ? _smoothedFrames : shot.frames;
    final currentFrame = frames.isNotEmpty
        ? frames[_frameIndex.clamp(0, frames.length - 1)]
        : null;
    final hasVideo = _videoController != null &&
        _videoController!.value.isInitialized;
    final inShotWindow = _isInShotWindow(_frameIndex);
    final selectedArch = _selectedArchetype;
    final ghost = (currentFrame != null && _showGhost && inShotWindow)
        ? ProGhostGenerator.buildForFrame(
            userFrame: currentFrame,
            frameIndex: _frameIndex,
            metrics: shot.metrics,
            hand: shot.shootingHand,
            facingSign: _facingSign,
            proportions: _proportions,
            archetype: selectedArch,
            archetypeLabel: selectedArch?.shortLabel(l10n.isZh),
          )
        : null;
    final activeGhostColor =
        Color(selectedArch?.accentColorHex ?? 0xFF38BDF8);

    return AspectRatio(
      aspectRatio: 9 / 12,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasVideo)
                FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: _videoController!.value.size.width,
                    height: _videoController!.value.size.height,
                    child: VideoPlayer(_videoController!),
                  ),
                ),
              if (currentFrame != null)
                CustomPaint(
                  painter: PoseHudPainter(
                    frame: currentFrame,
                    shootingHand: shot.shootingHand,
                    showHud: _showHud,
                    showGrid: !hasVideo,
                    phaseLabel: _phaseLabel(l10n, shot),
                    phaseColor: _phaseColor(shot),
                    proGhost: ghost,
                    showGhost: _showGhost && inShotWindow && ghost != null,
                    ballArc: _activeBallArc,
                    showArc: _showArc && inShotWindow,
                    isActiveShotWindow: inShotWindow,
                  ),
                ),
              Positioned(
                top: 12,
                right: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => setState(() => _showArc = !_showArc),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: _showArc
                                ? const Color(0xFFFBBF24)
                                : AppColors.border,
                          ),
                        ),
                        child: Text(
                          _showArc ? l10n.arcOn : l10n.arcOff,
                          style: TextStyle(
                            color: _showArc
                                ? const Color(0xFFFBBF24)
                                : AppColors.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => setState(() => _showGhost = !_showGhost),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: _showGhost
                                ? activeGhostColor
                                : AppColors.border,
                          ),
                        ),
                        child: Text(
                          _showGhost ? l10n.ghostOn : l10n.ghostOff,
                          style: TextStyle(
                            color: _showGhost
                                ? activeGhostColor
                                : AppColors.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => setState(() => _showHud = !_showHud),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color:
                                _showHud ? AppColors.accent : AppColors.border,
                          ),
                        ),
                        child: Text(
                          _showHud ? l10n.hudOn : l10n.hudOff,
                          style: TextStyle(
                            color: _showHud
                                ? AppColors.accent
                                : AppColors.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (currentFrame != null)
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${(currentFrame.timestampMs / 1000).toStringAsFixed(2)}s',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaybackControls(AppLocalizations l10n, ShotAnalysis shot) {
    final frames = _smoothedFrames.isNotEmpty ? _smoothedFrames : shot.frames;
    final maxIdx = frames.isEmpty ? 0 : frames.length - 1;
    final hasPadding =
        _shotWindow.startIndex > 2 || _shotWindow.endIndex < frames.length - 3;
    final winStartSec = frames.isEmpty
        ? '0.0'
        : (frames[_shotWindow.startIndex.clamp(0, maxIdx)].timestampMs / 1000)
            .toStringAsFixed(1);
    final winEndSec = frames.isEmpty
        ? '0.0'
        : (frames[_shotWindow.endIndex.clamp(0, maxIdx)].timestampMs / 1000)
            .toStringAsFixed(1);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          if (hasPadding) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${l10n.shotWindowLabel} ${winStartSec}s – ${winEndSec}s',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                _MiniChip(
                  label: _loopShotOnly
                      ? l10n.loopShotOnly
                      : l10n.fullClipLabel,
                  active: _loopShotOnly,
                  accent: AppColors.accent,
                  onTap: () =>
                      setState(() => _loopShotOnly = !_loopShotOnly),
                ),
              ],
            ),
            const SizedBox(height: 4),
          ],
          if (maxIdx > 0)
            Slider(
              value: _frameIndex.toDouble().clamp(0, maxIdx.toDouble()),
              min: 0,
              max: maxIdx.toDouble(),
              divisions: maxIdx,
              onChanged: (v) => _jumpToFrame(v.round()),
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
                  child: _MiniChip(
                    label: '${s == 1.0 ? '1' : s}x',
                    active: _speed == s,
                    onTap: () => _setSpeed(s),
                  ),
                ),
              ),
              const Spacer(),
              _MiniChip(
                label: l10n.setShort,
                active: (_frameIndex - shot.metrics.setPointIndex).abs() <= 1,
                accent: AppColors.primary,
                onTap: () => _jumpToFrame(shot.metrics.setPointIndex),
              ),
              const SizedBox(width: 6),
              _MiniChip(
                label: l10n.relShort,
                active: (_frameIndex - shot.metrics.releaseIndex).abs() <= 1,
                accent: AppColors.accent,
                onTap: () => _jumpToFrame(shot.metrics.releaseIndex),
              ),
              const SizedBox(width: 6),
              _MiniChip(
                label: l10n.ftShort,
                active:
                    (_frameIndex - shot.metrics.followThroughIndex).abs() <= 1,
                accent: AppColors.amber,
                onTap: () => _jumpToFrame(shot.metrics.followThroughIndex),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildArchetypeHeroCard(
    AppLocalizations l10n,
    ShotAnalysis shot,
    ArchetypeMatchReport report, {
    required bool canSwitchAll,
  }) {
    final topId = report.topMatch.archetype.id;
    final selected = _selectedArchetype == null
        ? report.topMatch
        : report.byId(_selectedArchetype!.id);
    final accent = Color(selected.archetype.accentColorHex);
    final isZh = l10n.isZh;

    String axisLabel(String key) {
      return switch (key) {
        'setPocket' => l10n.axisSetPocket,
        'releaseExt' => l10n.axisRelease,
        'kneeDrive' => l10n.axisKneeDrive,
        'tempo' => l10n.axisTempo,
        _ => key,
      };
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.16),
            AppColors.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: accent.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 82,
                height: 82,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: selected.similarityPercent / 100.0,
                      strokeWidth: 7.5,
                      color: accent,
                      backgroundColor: AppColors.surfaceElevated,
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${selected.similarityPercent}%',
                            style: TextStyle(
                              color: accent,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.matchPercentLabel,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            l10n.proStyleMatchBadge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            selected.archetype.styleTag(isZh),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      selected.archetype.name(isZh),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      selected.archetype.tagline(isZh),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_activeBallArc != null || shot.metrics.releaseTempoMs > 0) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_activeBallArc != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: const Color(0xFFFBBF24).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '${_activeBallArc!.isEstimated ? '${l10n.estArcTag} ' : ''}${l10n.launchArcLabel} ${_activeBallArc!.launchAngleDeg.round()}°',
                      style: const TextStyle(
                        color: Color(0xFFFBBF24),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                if (shot.metrics.releaseTempoMs > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '${l10n.axisTempo} ${shot.metrics.releaseTempoMs}${l10n.tempoFastUnit}',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.bolt_rounded, color: accent, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.unlockToReach(
                          selected.unlockTip.projectedMatchPercent,
                        ),
                        style: TextStyle(
                          color: accent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        selected.unlockTip.tip(isZh),
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ...selected.axes.map(
            (axis) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          axisLabel(axis.key),
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${axis.userValueText} / ${axis.targetValueText}',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 46,
                        child: Text(
                          axis.deltaText,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: axis.similarity01 >= 0.8
                                ? AppColors.accent
                                : AppColors.amber,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: axis.similarity01.clamp(0.05, 1.0),
                      minHeight: 5.5,
                      color: axis.similarity01 >= 0.8 ? accent : AppColors.amber,
                      backgroundColor: AppColors.surfaceElevated,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.switchGhostTitle,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              if (!canSwitchAll)
                Text(
                  l10n.proUnlockGhostsHint,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: report.ranked.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final item = report.ranked[index];
                final isTop = item.archetype.id == topId;
                final isLockedChip = !canSwitchAll && !isTop;
                final isSelected =
                    item.archetype.id == selected.archetype.id;
                final chipColor = Color(item.archetype.accentColorHex);
                return GestureDetector(
                  onTap: () {
                    if (isLockedChip) {
                      context.push('/paywall');
                      return;
                    }
                    setState(() {
                      _selectedArchetype = item.archetype;
                      _showGhost = true;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? chipColor.withValues(alpha: 0.22)
                          : AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: isSelected ? chipColor : AppColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLockedChip) ...[
                          const Icon(
                            Icons.lock_rounded,
                            size: 11,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          '${item.archetype.shortLabel(isZh)} ${item.similarityPercent}%',
                          style: TextStyle(
                            color: isSelected
                                ? chipColor
                                : (isLockedChip
                                    ? AppColors.textMuted
                                    : AppColors.textSecondary),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _openVideoExportSheet(shot),
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(l10n.exportHighlightCta),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.archetypeDisclaimer,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 9.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportHeader(AppLocalizations l10n, ShotAnalysis shot) {
    final score = shot.report.overallScore;
    final color = score >= 85
        ? AppColors.accent
        : (score >= 70 ? AppColors.amber : AppColors.danger);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            height: 78,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: score / 100,
                  strokeWidth: 7,
                  color: color,
                  backgroundColor: AppColors.surfaceElevated,
                ),
                Center(
                  child: Text(
                    '$score',
                    style: TextStyle(
                      color: color,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (shot.report.isCloudAi
                            ? AppColors.accent
                            : AppColors.primary)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    shot.report.isCloudAi
                        ? l10n.geminiCoachBadge
                        : l10n.localCoachBadge,
                    style: TextStyle(
                      color: shot.report.isCloudAi
                          ? AppColors.accent
                          : AppColors.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  shot.report.headline,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  shot.report.shotStyleSummary,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(AppLocalizations l10n, ShotAnalysis shot) {
    final m = shot.metrics;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.55,
      children: [
        _MetricCard(
          label: l10n.metricSetElbow,
          value: '${m.setElbowAngle.toStringAsFixed(0)}°',
          ideal: '${l10n.targetLabel} 80°–110°',
          isGood: m.setElbowAngle >= 80 && m.setElbowAngle <= 110,
        ),
        _MetricCard(
          label: l10n.metricReleaseExt,
          value: '${m.releaseExtensionAngle.toStringAsFixed(0)}°',
          ideal: '${l10n.targetLabel} 155°–178°',
          isGood: m.releaseExtensionAngle >= 155,
        ),
        _MetricCard(
          label: l10n.metricKneeLoad,
          value: m.kneeBendAngle != null
              ? '${m.kneeBendAngle!.toStringAsFixed(0)}°'
              : l10n.notVisible,
          ideal: '${l10n.targetLabel} 115°–145°',
          isGood: m.kneeBendAngle != null &&
              m.kneeBendAngle! >= 115 &&
              m.kneeBendAngle! <= 145,
        ),
        _MetricCard(
          label: l10n.metricTorsoLean,
          value: m.torsoLeanAngle != null
              ? '${m.torsoLeanAngle!.toStringAsFixed(0)}°'
              : l10n.notVisible,
          ideal: '${l10n.targetLabel} ≤ 12°',
          isGood: m.torsoLeanAngle != null && m.torsoLeanAngle! <= 12,
        ),
      ],
    );
  }

  Widget _buildListCard({
    required String title,
    required List<String> items,
    required IconData icon,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          ...items.map(
            (text) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: accent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrillsCard(AppLocalizations l10n, ShotAnalysis shot) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.drillsTitle,
            style: const TextStyle(
              color: AppColors.amber,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          ...shot.report.drills.map(
            (drill) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          drill.title,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        drill.duration,
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    drill.instructions,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultToggle(AppLocalizations l10n, ShotAnalysis shot) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.markResultTitle,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _MiniChip(
            label: l10n.missed,
            active: shot.isMade == false,
            accent: AppColors.danger,
            onTap: () => _updateResult(false),
          ),
          const SizedBox(width: 8),
          _MiniChip(
            label: l10n.made,
            active: shot.isMade == true,
            accent: AppColors.accent,
            onTap: () => _updateResult(true),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final String ideal;
  final bool isGood;

  const _MetricCard({
    required this.label,
    required this.value,
    required this.ideal,
    required this.isGood,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isGood ? AppColors.accent : AppColors.amber;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isGood
              ? AppColors.accent.withValues(alpha: 0.35)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 26,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          Text(
            ideal,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _MiniChip({
    required this.label,
    required this.active,
    this.accent = AppColors.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.22)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? accent : AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
