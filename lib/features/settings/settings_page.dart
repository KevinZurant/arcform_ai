import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/l10n/app_localizations.dart';
import '../../app/theme.dart';
import '../../core/models/shooting_hand.dart';
import '../../core/services/monetization_service.dart';
import '../home/home_viewmodel.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: context.read<AppSettingsViewModel>().supabaseUrl,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _saveSupabaseUrl() async {
    final l10n = AppLocalizations.of(context);
    await context
        .read<AppSettingsViewModel>()
        .setSupabaseUrl(_urlController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.saved)),
    );
  }

  Future<void> _confirmClearAll() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(l10n.clearAllConfirmTitle),
        content: Text(l10n.clearAllConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.delete,
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await context.read<HomeViewModel>().clearAll();
      if (!mounted) return;
      await context.read<AppSettingsViewModel>().resetAll();
      if (!mounted) return;
      await context.read<MonetizationService>().resetLocalState();
      _urlController.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.dataCleared)),
      );
    }
  }

  void _showLegal(String title, String body) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title),
        content: Text(
          body,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = context.watch<AppSettingsViewModel>();
    final monetization = context.watch<MonetizationService>();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          _SectionLabel(l10n.sectionTraining),
          _SettingsCard(
            children: [
              ListTile(
                title: Text(l10n.shootingHandLabel),
                trailing: SegmentedButton<ShootingHand>(
                  segments: [
                    ButtonSegment(
                      value: ShootingHand.right,
                      label: Text(l10n.rightHand),
                    ),
                    ButtonSegment(
                      value: ShootingHand.left,
                      label: Text(l10n.leftHand),
                    ),
                  ],
                  selected: {settings.shootingHand},
                  onSelectionChanged: (selection) {
                    settings.setShootingHand(selection.first);
                  },
                ),
              ),
              const Divider(),
              ListTile(
                title: Text(l10n.languageLabel),
                trailing: DropdownButton<String>(
                  value: settings.localeOverride?.languageCode ?? 'system',
                  dropdownColor: AppColors.surfaceElevated,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: 'system',
                      child: Text(l10n.langSystem),
                    ),
                    const DropdownMenuItem(
                      value: 'en',
                      child: Text('English'),
                    ),
                    const DropdownMenuItem(
                      value: 'zh',
                      child: Text('中文'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null || value == 'system') {
                      settings.setLocaleOverride(null);
                    } else {
                      settings.setLocaleOverride(Locale(value));
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SectionLabel(l10n.sectionAiEngine),
          _SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          settings.isCloudAiConfigured
                              ? Icons.cloud_done_rounded
                              : Icons.memory_rounded,
                          color: settings.isCloudAiConfigured
                              ? AppColors.accent
                              : AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            settings.isCloudAiConfigured
                                ? l10n.aiEngineCloud
                                : l10n.aiEngineLocal,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _urlController,
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        labelText: l10n.supabaseUrlLabel,
                        hintText: l10n.supabaseUrlHint,
                        helperText: l10n.supabaseUrlHelper,
                        helperMaxLines: 2,
                        filled: true,
                        fillColor: AppColors.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton(
                        onPressed: _saveSupabaseUrl,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(96, 40),
                        ),
                        child: Text(l10n.save),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SectionLabel(l10n.sectionSubscription),
          _SettingsCard(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.workspace_premium_rounded,
                  color: AppColors.primary,
                ),
                title: Text(l10n.managePro),
                subtitle: Text(
                  monetization.isPro
                      ? l10n.proActiveBanner
                      : l10n.freeLeftBadge(monetization.remainingFreeAnalyses),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/paywall'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.restart_alt_rounded,
                  color: AppColors.textSecondary,
                ),
                title: Text(l10n.resetDemoPro),
                onTap: () => monetization.resetLocalState(),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SectionLabel(l10n.sectionData),
          _SettingsCard(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_rounded,
                  color: AppColors.danger,
                ),
                title: Text(
                  l10n.clearAllData,
                  style: const TextStyle(color: AppColors.danger),
                ),
                subtitle: Text(l10n.clearAllDataSub),
                onTap: _confirmClearAll,
              ),
              const Divider(),
              ListTile(
                title: Text(l10n.privacyPolicy),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showLegal(
                  l10n.privacyPolicy,
                  l10n.legalPlaceholderNote,
                ),
              ),
              const Divider(),
              ListTile(
                title: Text(l10n.termsOfUse),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showLegal(
                  l10n.termsOfUse,
                  l10n.legalPlaceholderNote,
                ),
              ),
              const Divider(),
              ListTile(
                title: Text(l10n.versionLabel),
                trailing: const Text(
                  '1.0.0',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(children: children),
    );
  }
}
