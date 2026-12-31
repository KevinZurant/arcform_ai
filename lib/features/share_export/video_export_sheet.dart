import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme.dart';
import '../../core/geometry/ball_trajectory_fitter.dart';
import '../../core/geometry/pro_archetype_matcher.dart';
import '../../core/models/reel_theme.dart';
import '../../core/models/shot_analysis.dart';
import '../../core/services/highlight_video_exporter.dart';
import '../../core/services/monetization_service.dart';
import 'share_card_sheet.dart';

/// Bottom sheet that composites and exports a shareable slow-motion HUD MP4
/// highlight clip (with optional Pro Form Ghost overlay and Release freeze-frame).
class VideoExportSheet extends StatefulWidget {
  final ShotAnalysis analysis;
  final bool initialIncludeGhost;
  final bool initialIncludeArc;
  final ProShootingArchetype? archetype;
  final int? matchPercent;
  final String? unlockTipText;
  final BallArcTrajectory? ballArc;

  const VideoExportSheet({
    super.key,
    required this.analysis,
    this.initialIncludeGhost = true,
    this.initialIncludeArc = true,
    this.archetype,
    this.matchPercent,
    this.unlockTipText,
    this.ballArc,
  });

  @override
  State<VideoExportSheet> createState() => _VideoExportSheetState();
}

class _VideoExportSheetState extends State<VideoExportSheet> {
  final HighlightVideoExporter _exporter = HighlightVideoExporter();
  late bool _includeGhost;
  late bool _includeArc;
  late bool _includeSwishBadge;
  bool _includeAudio = true;
  ReelVisualTheme _selectedTheme = ReelVisualTheme.broadcastOrange;
  bool _isExporting = false;
  bool _isSaving = false;
  double _progress = 0.0;
  String _stage = '';
  String? _exportedPath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _includeGhost = widget.initialIncludeGhost;
    _includeArc = widget.initialIncludeArc;
    _includeSwishBadge = widget.analysis.isMade == true;
  }

  Future<void> _generateVideo() async {
    if (_isExporting) return;
    final l10n = AppLocalizations.of(context);
    final isPro = context.read<MonetizationService>().isPro;

    setState(() {
      _isExporting = true;
      _progress = 0.04;
      _stage = 'extracting';
      _exportedPath = null;
      _errorMessage = null;
    });

    try {
      final path = await _exporter.exportHighlightMp4(
        analysis: widget.analysis,
        includeGhost: _includeGhost,
        includeWatermark: !isPro,
        setLabel: l10n.phaseSetPoint,
        releaseLabel: l10n.phaseRelease,
        followThroughLabel: l10n.phaseFollowThrough,
        liveLabel: l10n.phaseLive,
        includeArc: _includeArc,
        includeSwishBadge: _includeSwishBadge,
        includeAudio: _includeAudio,
        highDefinition: isPro,
        theme: _selectedTheme,
        ballArc: widget.ballArc,
        archetype: widget.archetype,
        matchPercent: widget.matchPercent,
        archetypeName: widget.archetype?.name(l10n.isZh),
        styleTag: widget.archetype?.styleTag(l10n.isZh),
        unlockTipText: widget.unlockTipText,
        isZh: l10n.isZh,
        onProgress: (value, stage) {
          if (!mounted) return;
          setState(() {
            _progress = value;
            _stage = stage;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _exportedPath = path;
        _isExporting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isExporting = false;
      });
    }
  }

  Future<void> _saveVideoToPhotos() async {
    final path = _exportedPath;
    if (path == null || _isSaving) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isSaving = true);
    try {
      final hasAccess = await Gal.hasAccess();
      if (!hasAccess) {
        await Gal.requestAccess();
      }
      await Gal.putVideo(path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.videoSavedToPhotos),
            backgroundColor: const Color(0xFF123828),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l10n.saveFailed} $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _shareVideo() async {
    final path = _exportedPath;
    if (path == null) return;
    final l10n = AppLocalizations.of(context);
    await Share.shareXFiles(
      [XFile(path, mimeType: 'video/mp4')],
      text: l10n.shareText,
    );
  }

  String _stageText(AppLocalizations l10n) {
    return switch (_stage) {
      'extracting' => l10n.exportStageExtracting,
      'compositing' => l10n.exportStageCompositing,
      'encoding' => l10n.exportStageEncoding,
      _ => l10n.exportStageCompositing,
    };
  }

  void _openPosterFallback() {
    final navigator = Navigator.of(context);
    final rootContext = navigator.context;
    navigator.pop();
    showModalBottomSheet<void>(
      context: rootContext,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ShareCardSheet(analysis: widget.analysis),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isPro = context.watch<MonetizationService>().isPro;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.movie_creation_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.exportVideoTitle,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.exportVideoSubtitle,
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
            const SizedBox(height: 20),
            if (kIsWeb) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  l10n.exportWebNotice,
                  style: const TextStyle(
                    color: AppColors.amber,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _openPosterFallback,
                  icon: const Icon(Icons.image_rounded),
                  label: Text(l10n.posterCardButton),
                ),
              ),
            ] else ...[
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SwitchListTile(
                  value: _includeGhost,
                  activeThumbColor: const Color(0xFF38BDF8),
                  title: Text(
                    l10n.includeGhostLabel,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    l10n.includeGhostSub,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  onChanged: _isExporting
                      ? null
                      : (v) => setState(() => _includeGhost = v),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SwitchListTile(
                  value: _includeArc,
                  activeThumbColor: const Color(0xFFFBBF24),
                  title: Text(
                    l10n.includeArcLabel,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    l10n.includeArcSub,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  onChanged: _isExporting
                      ? null
                      : (v) => setState(() => _includeArc = v),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SwitchListTile(
                  value: _includeSwishBadge,
                  activeThumbColor: AppColors.accent,
                  title: Text(
                    l10n.includeSwishLabel,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    l10n.includeSwishSub,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  onChanged: _isExporting
                      ? null
                      : (v) => setState(() => _includeSwishBadge = v),
                ),
              ),
              if (!widget.analysis.isDemo) ...[
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SwitchListTile(
                    value: _includeAudio,
                    activeThumbColor: AppColors.primary,
                    title: Text(
                      l10n.includeAudioLabel,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      l10n.includeAudioSub,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    onChanged: _isExporting
                        ? null
                        : (v) => setState(() => _includeAudio = v),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                l10n.reelThemeTitle,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: ReelVisualTheme.all.map((theme) {
                  final locked = theme.isProOnly &&
                      !isPro &&
                      !widget.analysis.isDemo;
                  final selected = _selectedTheme.id == theme.id;
                  final accent = Color(theme.primaryHex);
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: theme.id == ReelVisualTheme.all.last.id ? 0 : 8,
                      ),
                      child: GestureDetector(
                        onTap: _isExporting
                            ? null
                            : () {
                                if (locked) {
                                  Navigator.of(context).pop();
                                  context.push('/paywall');
                                  return;
                                }
                                setState(() => _selectedTheme = theme);
                              },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withValues(alpha: 0.16)
                                : AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? accent : AppColors.border,
                              width: selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [
                                          Color(theme.primaryHex),
                                          Color(theme.secondaryHex),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (locked) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.lock_rounded,
                                      size: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                theme.name(l10n.isZh),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected
                                      ? accent
                                      : (locked
                                          ? AppColors.textMuted
                                          : AppColors.textSecondary),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: (isPro ? AppColors.accent : AppColors.border)
                      .withValues(alpha: isPro ? 0.12 : 0.25),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      isPro ? Icons.verified_rounded : Icons.branding_watermark_rounded,
                      color: isPro ? AppColors.accent : AppColors.textSecondary,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isPro ? l10n.watermarkFreeNote : l10n.watermarkIncludedNote,
                        style: TextStyle(
                          color: isPro ? AppColors.accent : AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!isPro)
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          context.push('/paywall');
                        },
                        child: Text(
                          l10n.removeWithPro,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (_isExporting) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 8,
                    color: AppColors.accent,
                    backgroundColor: AppColors.surfaceElevated,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _stageText(l10n),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    Text(
                      '${(_progress * 100).round()}%',
                      style: const TextStyle(
                        color: AppColors.accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ] else if (_exportedPath != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.accent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.exportReady,
                          style: const TextStyle(
                            color: AppColors.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isSaving ? null : _saveVideoToPhotos,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text(l10n.saveVideoToPhotos),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _shareVideo,
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: Text(l10n.shareNow),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                if (_errorMessage != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _generateVideo,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(l10n.generateHighlightBtn),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
