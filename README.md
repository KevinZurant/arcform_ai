# ArcForm AI

**ArcForm** is an overseas-first, AI-powered basketball shot analyzer & coach built with Flutter.
Instead of fighting outdoor real-time camera tracking and heat throttling, ArcForm focuses on a fast, high-retention 30-second loop:

1. **Import or Record** a 3–10s shooting clip.
2. **Offline Biomechanics Pipeline** extracts frames, runs on-device ML Kit Accurate Pose Detection, and automatically detects **Set Point**, **Release**, and **Follow-Through**.
3. **Slow-Mo Skeleton HUD** lets players scrub frame-by-frame at `0.25x / 0.5x / 1.0x` with glowing shooting-arm tracking, angle protractor arcs, and torso vertical reference line.
4. **AI Coach Diagnostic Report** delivers a structured score, shot-style classification (One-Motion vs. Two-Motion), strengths, priority fixes, and targeted drills.
5. **Shareable Poster Card** exports an NBA-style diagnostic snapshot ready for TikTok, Instagram Reels, or Xiaohongshu.

## Works Out of the Box (No Backend Key Required)
- Includes a **built-in biomechanically realistic Demo Shot** so users (and reviewers) can experience the full slow-mo HUD, AI report, history tracking, and share card immediately.
- Uses a deterministic **LocalRuleBasedCoachService** by default. When ready for production, deploy `supabase/functions/analyze-shot/index.ts` and configure the Supabase URL to switch seamlessly to **Gemini 2.5 Flash**.

## Architecture Highlights
- **Feature-first** layout under `lib/features/` with clean separation from `lib/core/`.
- **Pure-Dart geometry & phase detection** under `lib/core/geometry/` (zero ML Kit / `dart:io` imports) so all biomechanics math is unit-testable on any OS.
- **Zero code generation** — no `build_runner`, `*.g.dart`, or `flutter_gen`. Typed Dart `AppLocalizations` supports English (default) and Chinese.
- **Clean native bridges** in `native_bridges/` (Kotlin `VideoFrameExtractor.kt` and Swift `VideoFrameExtractor.swift`) plus `scripts/bootstrap_platforms.ps1` to generate `android/` and `ios/` runners cleanly once Flutter is installed.

## Quickstart (Windows, No Mac Required)
See [docs/SETUP_GUIDE.md](docs/SETUP_GUIDE.md) for the complete walkthrough.

```powershell
# 1. Install Flutter SDK on Windows (or download zip)
# 2. Generate clean android/ & ios/ runners + English Info.plist permissions
.\scripts\bootstrap_platforms.ps1

# 3. Install dependencies, analyze, and run unit tests
flutter pub get
flutter analyze
flutter test
```

## Documentation
- [docs/PRODUCT_SPEC.md](docs/PRODUCT_SPEC.md) — MVP scope, 3-keyframe pipeline, AI JSON contract, monetization & compliance.
- [docs/ROADMAP.md](docs/ROADMAP.md) — 2-week overseas launch plan.
- [docs/SETUP_GUIDE.md](docs/SETUP_GUIDE.md) — Windows setup, Supabase + Gemini deployment, RevenueCat wiring, and macOS cloud builds for iOS.
