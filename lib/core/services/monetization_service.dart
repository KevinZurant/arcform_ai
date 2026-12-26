import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tracks free analysis quota and Pro entitlement state.
///
/// Local persistence powers the MVP without a backend. When shipping to the
/// App Store / Google Play, wire RevenueCat (`purchases_flutter`) at the
/// marked `TODO(revenuecat)` integration points.
class MonetizationService extends ChangeNotifier {
  static const int freeQuotaLimit = 3;
  static const String _keyIsPro = 'arcform_is_pro';
  static const String _keyUsedCount = 'arcform_free_analyses_used';

  bool _isPro = false;
  int _freeAnalysesUsed = 0;

  bool get isPro => _isPro;
  int get freeAnalysesUsed => _freeAnalysesUsed;
  int get remainingFreeAnalyses =>
      _isPro ? 999 : (freeQuotaLimit - _freeAnalysesUsed).clamp(0, freeQuotaLimit);
  bool get canAnalyze => _isPro || _freeAnalysesUsed < freeQuotaLimit;

  Future<void> load() async {
    // TODO(revenuecat): Initialize Purchases SDK and sync CustomerInfo.
    final prefs = await SharedPreferences.getInstance();
    _isPro = prefs.getBool(_keyIsPro) ?? false;
    _freeAnalysesUsed = prefs.getInt(_keyUsedCount) ?? 0;
    notifyListeners();
  }

  Future<void> consumeFreeQuota() async {
    if (_isPro) return;
    _freeAnalysesUsed++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyUsedCount, _freeAnalysesUsed);
    notifyListeners();
  }

  /// Activates Pro locally for MVP testing / previewing gated experiences.
  Future<void> unlockProDemo() async {
    // TODO(revenuecat): Replace with Purchases.purchasePackage(package).
    _isPro = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIsPro, true);
    notifyListeners();
  }

  /// Restores active store entitlements (returns whether Pro is active).
  Future<bool> restorePurchases() async {
    // TODO(revenuecat): Call Purchases.restorePurchases() and read entitlement.
    final prefs = await SharedPreferences.getInstance();
    _isPro = prefs.getBool(_keyIsPro) ?? false;
    notifyListeners();
    return _isPro;
  }

  Future<void> resetLocalState() async {
    _isPro = false;
    _freeAnalysesUsed = 0;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyIsPro);
    await prefs.remove(_keyUsedCount);
    notifyListeners();
  }
}
