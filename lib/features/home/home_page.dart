import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/l10n/app_localizations.dart';
import '../../app/theme.dart';
import '../../core/models/shot_analysis.dart';
import '../../core/services/monetization_service.dart';
import '../../core/services/video_picker_service.dart';
import 'home_viewmodel.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final VideoPickerService _videoPicker = VideoPickerService();
  bool _isImportingVideo = false;

  Future<void> _openAnalyzeSheet() async {
    if (_isImportingVideo) return;
    final l10n = AppLocalizations.of(context);
    final selected = await showModalBottomSheet<_AnalyzeOption>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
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
                const SizedBox(height: 20),
                Text(
                  l10n.analyzeAShot,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                _SheetOptionTile(
                  icon: Icons.video_library_rounded,
                  iconColor: AppColors.primary,
                  title: l10n.pickFromGallery,
                  subtitle: l10n.pickFromGallerySub,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AnalyzeOption.gallery),
                ),
                const SizedBox(height: 10),
                _SheetOptionTile(
                  icon: Icons.videocam_rounded,
                  iconColor: AppColors.accent,
                  title: l10n.recordVideo,
                  subtitle: l10n.recordVideoSub,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AnalyzeOption.camera),
                ),
                const SizedBox(height: 10),
                _SheetOptionTile(
                  icon: Icons.play_circle_fill_rounded,
                  iconColor: AppColors.amber,
                  title: l10n.demoShotOption,
                  subtitle: l10n.demoShotOptionSub,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AnalyzeOption.demo),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || selected == null) return;
    switch (selected) {
      case _AnalyzeOption.gallery:
        await _handleVideoSource(ImageSource.gallery);
      case _AnalyzeOption.camera:
        await _handleVideoSource(ImageSource.camera);
      case _AnalyzeOption.demo:
        await _runDemoShot();
    }
  }

  Future<void> _showErrorDialog(AppLocalizations l10n, Object error) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(l10n.analysisFailedTitle),
        content: Text(
          error.toString(),
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _runDemoShot();
            },
            child: Text(l10n.tryDemoShot),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  Future<void> _runDemoShot() async {
    final settings = context.read<AppSettingsViewModel>();
    final homeVm = context.read<HomeViewModel>();
    final lang = Localizations.localeOf(context).languageCode;
    final demo = await homeVm.createDemoAnalysis(
      hand: settings.shootingHand,
      languageCode: lang,
    );
    if (!mounted) return;
    context.push('/analysis/${demo.id}');
  }

  Future<void> _handleVideoSource(ImageSource source) async {
    if (_isImportingVideo) return;
    final monetization = context.read<MonetizationService>();
    if (!monetization.canAnalyze) {
      context.push('/paywall');
      return;
    }

    final l10n = AppLocalizations.of(context);
    setState(() => _isImportingVideo = true);

    String? videoPath;
    try {
      // On iOS, the native bridge copies PHPicker/camera video safely into a
      // UUID temp path (avoiding image_picker_ios filename formatting bugs).
      videoPath = await _videoPicker.pickVideo(
        source: source,
        maxDuration:
            source == ImageSource.camera ? const Duration(seconds: 12) : null,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isImportingVideo = false);
        await _showErrorDialog(l10n, e);
      }
      return;
    }

    if (!mounted) return;
    setState(() => _isImportingVideo = false);
    if (videoPath == null || videoPath.isEmpty) return;

    final settings = context.read<AppSettingsViewModel>();
    final homeVm = context.read<HomeViewModel>();
    final lang = Localizations.localeOf(context).languageCode;

    final progressNotifier = ValueNotifier<_AnalysisProgress>(
      _AnalysisProgress(0.05, l10n.stageExtracting),
    );

    var dialogShown = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.border),
          ),
          content: ValueListenableBuilder<_AnalysisProgress>(
            valueListenable: progressNotifier,
            builder: (context, progress, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  CircularProgressIndicator(
                    value: progress.value,
                    color: AppColors.accent,
                    backgroundColor: AppColors.surfaceElevated,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.analyzingVideo,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    progress.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    try {
      final analysis = await homeVm.analyzeVideoClip(
        videoPath: videoPath,
        hand: settings.shootingHand,
        languageCode: lang,
        coachService: settings.createCoachService(),
        onProgress: (value, stage) {
          final label = switch (stage) {
            'extracting' => l10n.stageExtracting,
            'detecting' => l10n.stageDetecting,
            'analyzing' => l10n.stageAnalyzing,
            'reporting' => l10n.stageReporting,
            _ => l10n.analyzingVideo,
          };
          progressNotifier.value = _AnalysisProgress(value, label);
        },
      );
      await monetization.consumeFreeQuota();
      if (!mounted) return;
      if (dialogShown) {
        dialogShown = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
      context.push('/analysis/${analysis.id}');
    } catch (e) {
      if (!mounted) return;
      if (dialogShown) {
        dialogShown = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
      await _showErrorDialog(l10n, e);
    } finally {
      progressNotifier.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final monetization = context.watch<MonetizationService>();
    final homeVm = context.watch<HomeViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(
              Icons.sports_basketball_rounded,
              color: AppColors.primary,
              size: 26,
            ),
            const SizedBox(width: 8),
            Text(
              l10n.appName,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 22,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          GestureDetector(
            onTap: () => context.push('/paywall'),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: monetization.isPro
                    ? AppColors.accent.withValues(alpha: 0.16)
                    : AppColors.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: monetization.isPro
                      ? AppColors.accent.withValues(alpha: 0.6)
                      : AppColors.primary.withValues(alpha: 0.6),
                ),
              ),
              child: Text(
                monetization.isPro
                    ? l10n.proBadge
                    : l10n.freeLeftBadge(monetization.remainingFreeAnalyses),
                style: TextStyle(
                  color: monetization.isPro
                      ? AppColors.accent
                      : AppColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: homeVm.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: homeVm.load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (_isImportingVideo) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.importingVideo,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.importingVideoHint,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _buildHeroCta(l10n),
                  const SizedBox(height: 16),
                  _buildStatsRow(l10n, homeVm),
                  if (homeVm.analyses.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    _buildTrendCard(l10n, homeVm.analyses),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.recentAnalysesTitle,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      if (homeVm.analyses.length >= 2)
                        GestureDetector(
                          onTap: () {
                            final onlyDemos =
                                homeVm.analyses.where((a) => !a.isDemo).isEmpty;
                            if (!monetization.isPro && !onlyDemos) {
                              context.push('/paywall');
                              return;
                            }
                            context.push('/compare');
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: AppColors.accent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!monetization.isPro &&
                                    homeVm.analyses.any((a) => !a.isDemo)) ...[
                                  const Icon(
                                    Icons.lock_rounded,
                                    size: 11,
                                    color: AppColors.accent,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                const Icon(
                                  Icons.compare_rounded,
                                  size: 13,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  l10n.compareButton,
                                  style: const TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (homeVm.analyses.isEmpty)
                    _buildEmptyState(l10n)
                  else
                    ...homeVm.analyses.map(
                      (shot) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _HistoryCard(
                          analysis: shot,
                          demoLabel: l10n.demoTag,
                          onTap: () => context.push('/analysis/${shot.id}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildHeroCta(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.24),
            AppColors.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.homeGreeting,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.analyzeSubtitle,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isImportingVideo ? null : _openAnalyzeSheet,
                  icon: const Icon(Icons.add_a_photo_rounded, size: 18),
                  label: Text(l10n.analyzeAShot),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: _runDemoShot,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow(AppLocalizations l10n, HomeViewModel homeVm) {
    return Row(
      children: [
        Expanded(
          child: _StatTile(
            label: l10n.shotsAnalyzed,
            value: '${homeVm.totalShots}',
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: l10n.avgFormScore,
            value: homeVm.totalShots == 0
                ? '--'
                : homeVm.avgFormScore.toStringAsFixed(0),
            color: AppColors.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: l10n.consistencyLabel,
            value: homeVm.totalShots == 0
                ? '--'
                : '${homeVm.avgConsistency.toStringAsFixed(0)}%',
            color: AppColors.accent,
          ),
        ),
      ],
    );
  }

  Widget _buildTrendCard(AppLocalizations l10n, List<ShotAnalysis> analyses) {
    final ordered = analyses.reversed.take(15).toList();
    final spots = ordered.asMap().entries.map((entry) {
      return FlSpot(
        entry.key.toDouble() + 1,
        entry.value.report.overallScore.toDouble(),
      );
    }).toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 20, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.scoreTrendTitle,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: LineChart(
              LineChartData(
                minX: 1,
                maxX: spots.length <= 1 ? 2 : spots.length.toDouble(),
                minY: 40,
                maxY: 100,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: 20,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.border,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        if (value.toInt() > spots.length) {
                          return const SizedBox.shrink();
                        }
                        return Text(
                          '#${value.toInt()}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10,
                          ),
                        );
                      },
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: 20,
                      getTitlesWidget: (value, meta) {
                        return Text(
                          '${value.toInt()}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: AppColors.accent,
                    barWidth: 3,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                        radius: 3.5,
                        color: AppColors.accent,
                        strokeWidth: 1.5,
                        strokeColor: AppColors.background,
                      ),
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      color: AppColors.accent.withValues(alpha: 0.14),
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

  Widget _buildEmptyState(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(
            Icons.insights_rounded,
            size: 44,
            color: AppColors.textMuted.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.emptyHistoryTitle,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.emptyHistoryBody,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _runDemoShot,
            icon: const Icon(Icons.play_arrow_rounded, color: AppColors.accent),
            label: Text(l10n.tryDemoShot),
          ),
        ],
      ),
    );
  }
}

enum _AnalyzeOption { gallery, camera, demo }

class _AnalysisProgress {
  final double value;
  final String label;

  const _AnalysisProgress(this.value, this.label);
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SheetOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final ShotAnalysis analysis;
  final String demoLabel;
  final VoidCallback onTap;

  const _HistoryCard({
    required this.analysis,
    required this.demoLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final score = analysis.report.overallScore;
    final scoreColor = score >= 85
        ? AppColors.accent
        : (score >= 70 ? AppColors.amber : AppColors.danger);
    final dateText = DateFormat('MMM d · HH:mm').format(analysis.createdAt);

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scoreColor.withValues(alpha: 0.14),
                  border: Border.all(
                    color: scoreColor.withValues(alpha: 0.65),
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$score',
                  style: TextStyle(
                    color: scoreColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            analysis.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (analysis.isDemo) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              demoLabel,
                              style: const TextStyle(
                                color: AppColors.amber,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      analysis.report.headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$dateText · Set ${analysis.metrics.setElbowAngle.toStringAsFixed(0)}° · Rel ${analysis.metrics.releaseExtensionAngle.toStringAsFixed(0)}°',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
