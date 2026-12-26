import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/services/analysis_repository.dart';
import '../core/services/monetization_service.dart';
import '../features/home/home_viewmodel.dart';
import 'app_state.dart';
import 'l10n/app_localizations.dart';
import 'router.dart';
import 'theme.dart';

class ArcFormApp extends StatefulWidget {
  final AppSettingsViewModel settings;
  final MonetizationService monetization;
  final AnalysisRepository repository;

  const ArcFormApp({
    super.key,
    required this.settings,
    required this.monetization,
    required this.repository,
  });

  @override
  State<ArcFormApp> createState() => _ArcFormAppState();
}

class _ArcFormAppState extends State<ArcFormApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = buildAppRouter(
      hasSeenOnboarding: widget.settings.hasSeenOnboarding,
    );
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettingsViewModel>.value(
          value: widget.settings,
        ),
        ChangeNotifierProvider<MonetizationService>.value(
          value: widget.monetization,
        ),
        Provider<AnalysisRepository>.value(
          value: widget.repository,
        ),
        ChangeNotifierProvider<HomeViewModel>(
          create: (_) => HomeViewModel(repository: widget.repository)..load(),
        ),
      ],
      child: Consumer<AppSettingsViewModel>(
        builder: (context, settings, _) {
          return MaterialApp.router(
            title: 'ArcForm',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            locale: settings.localeOverride,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            routerConfig: _router,
          );
        },
      ),
    );
  }
}
