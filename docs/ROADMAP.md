# ArcForm AI — Route A Product Roadmap

> Strategic pivot from raw angle-reporting tool to **Pro Archetype Matching + Broadcast Shot Arc + Viral 9:16 Reels** — validate organic pull on TikTok / IG Reels / Xiaohongshu before paying store fees or investing in heavy real-time CV.

## Branching & Release Workflow

Matches [`.github/workflows/ci.yml`](../.github/workflows/ci.yml):

- **`develop`** (and optional `feat/*` branches off `develop`): Day-to-day feature development. Pushing to `develop` runs `analyze-and-test` only (`flutter analyze --fatal-infos` + `flutter test`) — no macOS iOS build.
- **`main`**: Milestone releases only. Merging/pushing to `main` runs `analyze-and-test` → `ios-sideload-ipa` automatically and uploads the `ArcForm-unsigned-ipa` artifact for iPhone testing via Sideloadly.
- Manual `workflow_dispatch` remains available when an on-demand build is needed.

---

## Completed Foundation (v0.1 – v0.2)

- [x] Clean feature-first Flutter MVP (`arcform_ai`, Flutter 3.50.4 / Dart 3.14.4, zero codegen, `en` default + `zh` l10n).
- [x] Pure-Dart biomechanics engine (`GeometryMath`, `ShotPhaseDetector`, `ConsistencyCalculator`, `PoseSequenceSmoother.fillShortGaps`) + unit tests.
- [x] Pro Form Ghost overlay with sequence-wide median `ShooterProportions` and scale-adaptive HUD strokes.
- [x] Pre-shot running isolation (`ShotWindow`), windowed Set Point & Knee Load detection, muted `PRE-SHOT`/`POST-SHOT` wireframe, and `Loop Shot` / `Full Clip` playback toggle.
- [x] Slow-mo MP4 highlight export native bridges (Android Kotlin + iOS Swift inside `AppDelegate.swift`).
- [x] Universal OpenAI-compatible Supabase Edge Function adapter (`supabase/functions/analyze-shot/index.ts`), URL normalization, and Settings `Test Connection` UI.
- [x] Hardened native iOS `NativeVideoPicker` (`PHPickerViewController` + `UIImagePickerController`, UUID temp paths, coordinated stream copy fallback) and `NSMicrophoneUsageDescription` (commit `c5deeee`, awaiting real-iPhone verification).
- [x] GitHub Actions CI + macOS unsigned `.ipa` workflow (`analyze-and-test` on `develop`/`PR`, auto `ios-sideload-ipa` on `main`).
- [x] Static legal page drafts (`docs/legal/privacy.html`, `docs/legal/terms.html`).

---

## Route A Milestones (M1–M5)

| Milestone | Core Goal | Est. Effort | Primary Deliverable |
| --- | --- | --- | --- |
| **M1** | Pro Archetype Matcher | ~2 days | 6 shooting-style templates, similarity Hero card, switchable Ghost |
| **M2** | Ball Tracking & Shot Arc | ~3 days | Post-release ball tracker, RANSAC parabola fit, glowing broadcast arc |
| **M3** | Viral 9:16 Reels & Visual Paywall | ~2 days | 3-beat highlight MP4, 3 themes, Before/After split-screen, new paywall |
| **M4** | Zero-Cost Demand Validation Gate | 3–5 days | 3–5 real exported clips posted to TikTok / IG Reels / Xiaohongshu |
| **M5** | Commercial Launch Pack | 4–5 days | RevenueCat billing, store assets, hosted legal pages, App Store / Play submission |

### M1 — Pro Archetype Matcher & Hero Match Card
Turn abstract joint angles into an immediately shareable identity hook (e.g., *"86% Textbook Catch & Shoot · 1-Motion High Arc"*).

- [x] Define 6 copyright-safe shooting-style biomechanical templates (no trademarked player names in UI/store metadata):
  - *Quick-Release Sniper* (ultra-fast 1-motion)
  - *Textbook Catch & Shoot* (balanced 1-motion)
  - *High-Apex Classic* (elevated 2-motion)
  - *Elevated Release* (high release point over contests)
  - *Fluid Mid-Range* (smooth balanced rhythm)
  - *Deep-Range 1-Motion* (long-range leg-to-wrist transfer)
- [x] Pure-Dart multi-dimensional matcher scoring Set Elbow, Release Elbow, Knee Load, Torso Lean, **Release Height Ratio** (wrist relative to head/crown), and **Release Tempo** (Set → Release duration), returning Top 1 match %, style tag, ranked alternates, and the #1 fix to reach 90%+.
- [x] Upgrade Analysis Detail first fold into a **Hero Match Card** + 4-dimension comparison bars + prominent export CTA, with interactive Ghost switching across all 6 archetypes.
- [x] Pass matched archetype and key delta into the Cloud AI prompt (`supabase/functions/analyze-shot/index.ts`) for sharper coaching context.
- [x] Unit tests covering archetype scoring, determinism, and edge cases.

### M2 — Ball Release Tracking & Glowing Broadcast Arc
Add the visual "wow" moment missing from skeleton-only analysis: an ESPN-style glowing parabola leaving the fingertips with launch telemetry.

- [ ] Track the basketball in a bounded post-release ROI window (0.8–1.5s after `Release` frame) using frame-differencing motion detection + orange/high-contrast circularity scoring (lightweight on-device, no heavy YOLO model required for v1).
- [ ] Apply **RANSAC parabolic curve fitting** ($y = a t^2 + b t + c$): 4–6 clean detections produce a smooth, jitter-free flight curve plus **Launch Angle (°)** and **Release Tempo (s)**.
- [ ] Graceful fallback when backlit or clipped out-of-frame: draw a subtle dashed vector from final wrist velocity labeled `EST. ARC` (never render erratic false tracks).
- [ ] Render multi-layer glowing neon arc inside `PoseHudPainter` synced to playback progress, and reuse the same renderer inside highlight export.

### M3 — Viral 9:16 Broadcast Reel, Before/After Split-Screen & Visual Paywall
Create genuine social currency and shift monetization from commoditized text tips to high-perceived-value visual features.

- [ ] Upgrade `HighlightVideoExporter` to a **3-beat 9:16 broadcast reel**:
  1. Slow-motion `ShotWindow` with skeleton/archetype ghost + progressive glowing shot arc;
  2. `0.9s` darkened freeze-frame at `Release` with broadcast stat callout (`ARC 47° · REL 0.43s · 86% MATCH`);
  3. `1.2s` end-card with match %, overall score, and clean brand mark.
- [ ] Add 3 selectable reel visual themes (*Broadcast Orange*, *Cyber Cyan*, *Minimal Black & Gold*).
- [ ] Add **Before / After Split-Screen Comparison**: pick any 2 saved analyses and play them side-by-side aligned on their `Release` frame.
- [ ] Restructure paywall around visual & progression privileges (not locked AI text):
  - **Free:** 3 analyses/week, Top 1 archetype match, watermarked 540p reel export, basic coaching tips.
  - **Pro (`$4.99/wk` or `$29.99/yr`, 3-day free trial):** unlimited analyses, watermark-free 1080p broadcast reels + all 3 themes, all 6 switchable archetype ghosts, synced Before/After split-screen comparison.

### M4 — Zero-Cost Organic Demand Validation Gate
Do **not** spend money on Apple Developer (`$99/yr`), Google Play (`$25`), or paid ads until organic content proves real pull.

- [ ] Film 3–5 real shooting clips on device (verify `NativeVideoPicker` + camera crash fix from `c5deeee` on iPhone first).
- [ ] Export finished reels directly from ArcForm and post to TikTok / IG Reels / Xiaohongshu.
- [ ] **Go criteria (proceed to M5):** Viewers organically ask *"What app is this?" / "Link?"*, or save/share rates clearly beat baseline basketball clips.
- [ ] **Pivot criteria:** After 5–8 posts with zero organic intent, iterate on the visual hook or pause before incurring store/billing costs.

### M5 — Commercial Launch Pack (Post-M4 Go Only)
- [ ] Replace local mock billing in `MonetizationService` with RevenueCat (`purchases_flutter`).
- [ ] Finalize app icon, splash screen, and English App Store / Google Play screenshots.
- [ ] Host `docs/legal/privacy.html` and `docs/legal/terms.html` (replace placeholder `support@arcform.app`) and link from Settings & Paywall.
- [ ] Add authentication / rate limiting to `supabase/functions/analyze-shot`.
- [ ] Merge milestone to `main`, enroll in Apple Developer & Google Play Console, and submit v1.0.

---

## Post-M5 Backlog (Route B & Expansion)
- Hands-free tripod session mode: on-device hoop + ball detection, automatic make/miss counter, voice cues, and auto-cut made-shot highlight reels.
- 14-day guided shot-fix program with scheduled Day 1 vs. Day 14 split-screen check-ins.
- Multi-sport templates (golf swing, tennis serve, barbell squat) reusing `lib/core/geometry/` + AI coach pipeline.
