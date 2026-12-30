import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme.dart';
import '../../core/geometry/ball_trajectory_fitter.dart';
import '../../core/geometry/geometry_math.dart';
import '../../core/geometry/pose_point.dart';
import '../../core/geometry/pro_archetype_matcher.dart';
import '../../core/geometry/pro_ghost_generator.dart';
import '../../core/models/shooting_hand.dart';
import '../../core/models/shot_analysis.dart';
import '../playback_hud/pose_hud_painter.dart';

/// Modal sheet displaying an NBA-broadcast-style Diagnostic Poster Card
/// rendered inside a [RepaintBoundary] for one-tap gallery save & social share.
class ShareCardSheet extends StatefulWidget {
  final ShotAnalysis analysis;
  final ArchetypeMatchResult? archetypeMatch;
  final BallArcTrajectory? ballArc;

  const ShareCardSheet({
    super.key,
    required this.analysis,
    this.archetypeMatch,
    this.ballArc,
  });

  @override
  State<ShareCardSheet> createState() => _ShareCardSheetState();
}

class _ShareCardSheetState extends State<ShareCardSheet> {
  final GlobalKey _posterKey = GlobalKey();
  bool _busy = false;

  Future<ui.Image?> _capturePosterImage() async {
    final boundary =
        _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    return boundary.toImage(pixelRatio: 3.0);
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final image = await _capturePosterImage();
      final byteData = await image?.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null) throw Exception('Poster render failed');

      if (kIsWeb) {
        await Share.shareXFiles(
          [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'arcform_card.png',
            ),
          ],
          text: l10n.shareText,
        );
        return;
      }

      final hasAccess = await Gal.hasAccess();
      if (!hasAccess) {
        await Gal.requestAccess();
      }
      await Gal.putImageBytes(bytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.savedToPhotos),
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePoster() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final image = await _capturePosterImage();
      final byteData = await image?.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null) throw Exception('Poster render failed');

      if (kIsWeb) {
        await Share.shareXFiles(
          [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'arcform_card.png',
            ),
          ],
          text: l10n.shareText,
        );
        return;
      }

      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/arcform_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(bytes);

      await Share.shareXFiles(
        [XFile(file.path)],
        text: l10n.shareText,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l10n.saveFailed} $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shot = widget.analysis;
    final releaseFrame = shot.frames.isNotEmpty
        ? shot.frames[
            shot.metrics.releaseIndex.clamp(0, shot.frames.length - 1)]
        : null;
    final score = shot.report.overallScore;
    final scoreColor = score >= 85
        ? AppColors.accent
        : (score >= 70 ? AppColors.amber : AppColors.danger);
    final match = widget.archetypeMatch ??
        ProArchetypeMatcher.match(
          metrics: shot.metrics,
          frames: shot.frames,
          hand: shot.shootingHand,
        ).topMatch;
    final matchColor = Color(match.archetype.accentColorHex);
    BallArcTrajectory? arc = widget.ballArc ?? shot.ballArc;
    if (arc == null && releaseFrame != null) {
      final wrist = releaseFrame[shot.shootingHand == ShootingHand.right
          ? PoseLandmarkId.rightWrist
          : PoseLandmarkId.leftWrist];
      if (GeometryMath.isVisible(wrist)) {
        final facingSign = ProGhostGenerator.detectFacingSign(
          shot.frames,
          shot.metrics.releaseIndex,
          shot.shootingHand,
        );
        final props = ProGhostGenerator.measureSequence(
          shot.frames,
          shot.shootingHand,
        );
        final sign = facingSign >= 0 ? 1.0 : -1.0;
        arc = BallTrajectoryFitter.buildEstimatedFallback(
          metrics: shot.metrics,
          releaseTimestampMs: releaseFrame.timestampMs,
          releaseX: wrist!.x + sign * props.torsoLen * 0.08,
          releaseY: wrist.y - props.torsoLen * 0.14,
          imageWidth: releaseFrame.imageWidth <= 0 ? 720.0 : releaseFrame.imageWidth,
          imageHeight: releaseFrame.imageHeight <= 0 ? 1280.0 : releaseFrame.imageHeight,
          facingSign: facingSign,
          torsoLen: props.torsoLen,
        );
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.shareCardTitle,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            RepaintBoundary(
              key: _posterKey,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF141923), Color(0xFF0A0D12)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.55),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.sports_basketball_rounded,
                              color: AppColors.primary,
                              size: 20,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'ARCFORM AI',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: scoreColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '$score / 100',
                            style: TextStyle(
                              color: scoreColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (releaseFrame != null)
                      AspectRatio(
                        aspectRatio: 16 / 14,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: CustomPaint(
                            painter: PoseHudPainter(
                              frame: releaseFrame,
                              shootingHand: shot.shootingHand,
                              showHud: true,
                              showGrid: true,
                              phaseLabel: l10n.phaseRelease,
                              phaseColor: AppColors.accent,
                              ballArc: arc,
                              showArc: arc != null,
                              arcDisplayTimestampMs: arc?.endTimestampMs,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: matchColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: matchColor.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Text(
                        '${match.similarityPercent}% ${l10n.matchPercentLabel} · ${match.archetype.name(l10n.isZh)}',
                        style: TextStyle(
                          color: matchColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      shot.report.headline,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      shot.report.shotStyleSummary,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _PosterMetric(
                          label: l10n.metricSetElbow,
                          value: '${shot.metrics.setElbowAngle.toStringAsFixed(0)}°',
                        ),
                        _PosterMetric(
                          label: l10n.metricReleaseExt,
                          value:
                              '${shot.metrics.releaseExtensionAngle.toStringAsFixed(0)}°',
                        ),
                        _PosterMetric(
                          label: l10n.metricKneeLoad,
                          value: shot.metrics.kneeBendAngle != null
                              ? '${shot.metrics.kneeBendAngle!.toStringAsFixed(0)}°'
                              : l10n.notVisible,
                        ),
                        _PosterMetric(
                          label: l10n.metricTorsoLean,
                          value: shot.metrics.torsoLeanAngle != null
                              ? '${shot.metrics.torsoLeanAngle!.toStringAsFixed(0)}°'
                              : l10n.notVisible,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(color: AppColors.border),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        l10n.cardWatermark,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _saveToGallery,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(l10n.saveToPhotos),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _busy ? null : _sharePoster,
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(l10n.shareNow),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PosterMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: AppColors.accent,
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
