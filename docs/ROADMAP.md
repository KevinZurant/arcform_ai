# ArcForm AI — 2-Week Overseas MVP Roadmap

## Week 1: Foundation, Video Pipeline & HUD
- [x] **Day 1:** Create clean Flutter project architecture, docs, rules, theme, l10n (`en`/`zh`), and routing.
- [x] **Day 2:** Pure-Dart biomechanics engine (`GeometryMath`, `ShotPhaseDetector`, `ConsistencyCalculator`) + unit tests.
- [x] **Day 3:** Built-in `DemoShotFactory`, upgraded `PoseHudPainter`, slow-mo playback workspace, and AI report UI.
- [ ] **Day 4:** Install Flutter on Windows, run `scripts/bootstrap_platforms.ps1`, copy `native_bridges/android/VideoFrameExtractor.kt` into `android/`, test on an Android device.
- [ ] **Day 5:** Film 5 real shooting clips (side view & 45° angle) and tune `ShotPhaseDetector` thresholds against real ML Kit poses.
- [ ] **Day 6–7:** Polish shareable Diagnostic Poster Card and test posting 3 real breakdown clips to TikTok / Reels / Xiaohongshu to validate demand.

## Week 2: Cloud AI, Monetization & Store Submission
- [ ] **Day 8–9:** Create free Supabase project, set `GEMINI_API_KEY`, deploy `supabase/functions/analyze-shot`, and switch default `AiCoachService` to `CloudGeminiCoachService`.
- [ ] **Day 10:** Integrate RevenueCat (`purchases_flutter`) with `$6.99/mo` and `$29.99/yr (3-day trial)` offerings.
- [ ] **Day 11:** Host static Privacy Policy & Terms of Use pages (e.g., GitHub Pages / Cloudflare Pages) and update URLs in Settings & Paywall.
- [ ] **Day 12:** Push repo to GitHub, run macOS GitHub Actions / Codemagic build to verify iOS compilation without a local Mac.
- [ ] **Day 13:** Enroll in Apple Developer Program (`$99/yr`) & Google Play Console (`$25`), configure app icons, splash screen, and store screenshots.
- [ ] **Day 14:** Submit v1.0 to TestFlight / App Store Review & Google Play Internal Testing.

## Post-MVP Backlog (v1.1+)
- Burned-in slow-motion MP4 export with skeleton HUD overlay (`AVAssetWriter` / `MediaCodec`).
- Side-by-side comparison mode (your shot vs. saved best shot / pro template).
- Automatic ball & rim detection for hands-free make/miss tracking.
- Multi-sport templates (golf swing, tennis serve, barbell squat) reusing the same `core/geometry` + AI Coach engine.
