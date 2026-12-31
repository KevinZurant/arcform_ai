import 'package:go_router/go_router.dart';

import '../features/analysis_detail/analysis_detail_page.dart';
import '../features/comparison/shot_compare_page.dart';
import '../features/home/home_page.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/paywall/paywall_page.dart';
import '../features/settings/settings_page.dart';

GoRouter buildAppRouter({required bool hasSeenOnboarding}) {
  return GoRouter(
    initialLocation: hasSeenOnboarding ? '/' : '/onboarding',
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingPage(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const HomePage(),
      ),
      GoRoute(
        path: '/analysis/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return AnalysisDetailPage(analysisId: id);
        },
      ),
      GoRoute(
        path: '/paywall',
        builder: (context, state) => const PaywallPage(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: '/compare',
        builder: (context, state) => ShotComparePage(
          initialLeftId: state.uri.queryParameters['leftId'],
          initialRightId: state.uri.queryParameters['rightId'],
        ),
      ),
    ],
  );
}
