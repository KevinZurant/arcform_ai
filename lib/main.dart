import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'core/services/analysis_repository.dart';
import 'core/services/monetization_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0B0D10),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final settings = AppSettingsViewModel();
  final monetization = MonetizationService();
  final repository = AnalysisRepository();

  await Future.wait([
    settings.load(),
    monetization.load(),
    repository.init(),
  ]);

  runApp(
    ArcFormApp(
      settings: settings,
      monetization: monetization,
      repository: repository,
    ),
  );
}
