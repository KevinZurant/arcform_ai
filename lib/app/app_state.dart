import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/shooting_hand.dart';
import '../core/services/ai_coach_service.dart';

/// Persists global user preferences (shooting hand, locale, onboarding flag,
/// and optional Supabase Edge Function URL).
class AppSettingsViewModel extends ChangeNotifier {
  static const String _keyHand = 'arcform_shooting_hand';
  static const String _keyLocale = 'arcform_locale_override';
  static const String _keyOnboarding = 'arcform_has_seen_onboarding';
  static const String _keySupabaseUrl = 'arcform_supabase_url';

  ShootingHand _shootingHand = ShootingHand.right;
  Locale? _localeOverride;
  bool _hasSeenOnboarding = false;
  String _supabaseUrl = const String.fromEnvironment('SUPABASE_URL');

  ShootingHand get shootingHand => _shootingHand;
  Locale? get localeOverride => _localeOverride;
  bool get hasSeenOnboarding => _hasSeenOnboarding;
  String get supabaseUrl => _supabaseUrl;
  bool get isCloudAiConfigured => _supabaseUrl.trim().isNotEmpty;

  /// Returns the active [AiCoachService]. Uses Gemini via Supabase Edge
  /// Function when configured, otherwise falls back cleanly to local rules.
  AiCoachService createCoachService() {
    if (isCloudAiConfigured) {
      return CloudGeminiCoachService(
        supabaseUrl: _supabaseUrl,
        anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
      );
    }
    return LocalRuleBasedCoachService();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _shootingHand = ShootingHand.fromApiValue(prefs.getString(_keyHand));
    final savedLocale = prefs.getString(_keyLocale);
    if (savedLocale != null && savedLocale.isNotEmpty) {
      _localeOverride = Locale(savedLocale);
    }
    _hasSeenOnboarding = prefs.getBool(_keyOnboarding) ?? false;
    final storedUrl = prefs.getString(_keySupabaseUrl);
    if (storedUrl != null) {
      _supabaseUrl = storedUrl;
    }
    notifyListeners();
  }

  Future<void> setShootingHand(ShootingHand hand) async {
    _shootingHand = hand;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHand, hand.apiValue);
    notifyListeners();
  }

  Future<void> setLocaleOverride(Locale? locale) async {
    _localeOverride = locale;
    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove(_keyLocale);
    } else {
      await prefs.setString(_keyLocale, locale.languageCode);
    }
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    _hasSeenOnboarding = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyOnboarding, true);
    notifyListeners();
  }

  Future<void> setSupabaseUrl(String url) async {
    _supabaseUrl = normalizeSupabaseBaseUrl(url);
    final prefs = await SharedPreferences.getInstance();
    if (_supabaseUrl.isEmpty) {
      await prefs.remove(_keySupabaseUrl);
    } else {
      await prefs.setString(_keySupabaseUrl, _supabaseUrl);
    }
    notifyListeners();
  }

  Future<void> resetAll() async {
    _shootingHand = ShootingHand.right;
    _localeOverride = null;
    _supabaseUrl = '';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyHand);
    await prefs.remove(_keyLocale);
    await prefs.remove(_keySupabaseUrl);
    notifyListeners();
  }
}
