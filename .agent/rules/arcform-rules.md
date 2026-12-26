# ArcForm AI — Engineering Rules (Vibe Coding)

## 1. Architecture & Layering
- **Feature-first structure:** UI lives in `lib/features/<feature>/`; shared domain models, geometry, and services live in `lib/core/`.
- **Pure-Dart core:** Files under `lib/core/geometry/` and `lib/core/models/` MUST NOT import `google_mlkit_pose_detection`, `flutter/material.dart`, `material_ui`, or `dart:io`. This guarantees fast cross-platform unit tests.
- **Zero codegen:** Do NOT introduce `build_runner`, `freezed`, `json_serializable`, or `flutter_gen`. Keep JSON mapping and `AppLocalizations` as plain typed Dart.

## 2. Coding Standards (Dart 3.5+ / Flutter 3.24+)
- Follow `analysis_options.yaml` (`strict-casts`, `strict-inference`, `strict-raw-types`, `prefer_const_constructors`, `prefer_single_quotes`).
- Never use deprecated APIs: use `.withValues(alpha: x)` instead of `.withOpacity(x)`, `ColorScheme.surface` instead of `ColorScheme.background`, and `package:material_ui/material_ui.dart` / `package:cupertino_ui/cupertino_ui.dart` instead of deprecated Flutter 3.47+ `flutter/material.dart` imports.
- Use `const` constructors wherever possible and avoid `print()` (use `debugPrint()`).
- Always check landmark visibility (`likelihood >= threshold`) before computing angles or drawing keyframe callouts.

## 3. Product, Security & Localization
- **English-first overseas UI:** Every user-visible string MUST live in `lib/app/l10n/app_localizations.dart` (`en` default + `zh`). Do not hardcode copy directly in widgets.
- **No client-side secrets:** NEVER embed Gemini, OpenAI, or Supabase service-role keys in Dart code. Route AI calls through `supabase/functions/analyze-shot/index.ts`.
- **Graceful offline fallback:** `CloudGeminiCoachService` must fall back to `LocalRuleBasedCoachService` if no backend URL is configured or the network fails.
- **App Store compliance:** Keep paywall pricing, trial terms, Restore Purchases, Privacy Policy, Terms of Use, and local data deletion flows intact.

## 4. State & Navigation
- Use `provider` (`ChangeNotifier`) + `go_router`.
- Keep async UI work guarded with `mounted` / `context.mounted`.
