# ArcForm AI — Product Specification (MVP v1.0)

## 1. Product Vision
**ArcForm** is an overseas-first mobile app (iOS & Android) that turns any short smartphone basketball shooting clip into pro-level biomechanical feedback, slow-motion skeleton playback, an AI coach diagnostic report, and a shareable social poster card.

**Target Audience:** Amateur hoopers, high school / college players, parents of youth athletes, and basketball trainers in English-speaking markets (US, Canada, UK, Australia, EU) plus bilingual Chinese users.

## 2. Core User Loop (MVP v1.0)
1. **Onboarding (3 slides)** → includes a prominent **"Try Demo Shot"** action so new users experience the full report within 10 seconds without filming first.
2. **Analyze a Shot** → Pick from gallery, record a new clip (3–10s), or load the built-in Demo Shot.
3. **Offline 3-Keyframe Pipeline**:
   - Extract frames at `15 FPS` (capped at `10s`) via native platform channel (`VideoFrameExtractor`).
   - Run ML Kit Pose Detection in `PoseDetectionMode.single` + `PoseDetectionModel.accurate`.
   - Convert ML Kit poses into pure-Dart `PoseFrame` objects.
   - Run `ShotPhaseDetector` to locate:
     - **Set Point (`setPointIndex`)**: wrist elevated/rising with deepest elbow flexion (`< 125°`) prior to release.
     - **Release (`releaseIndex`)**: wrist above shoulder at peak extension / rapid opening (`>= 135°`).
     - **Follow-Through (`followThroughIndex`)**: `200–350ms` post-release.
4. **Slow-Mo HUD Playback** → `0.25x / 0.5x / 1.0x` playback, manual frame scrubber, `SET / REL / FT` quick jumps, glowing shooting-arm skeleton, elbow & knee protractor arcs, and vertical torso reference line.
5. **AI Coach Diagnostic Report**:
   - Uses `LocalRuleBasedCoachService` offline by default (deterministic biomechanics rules in `en` and `zh`).
   - Switches cleanly to `CloudGeminiCoachService` (Supabase Edge Function → Gemini 3 Flash / Qwen-VL / DeepSeek) when a Supabase project URL is configured.
6. **Shareable Diagnostic Poster Card** → NBA-style `RepaintBoundary` card showing release skeleton HUD, score ring, 4 key metrics, AI headline, and subtle `Analyzed with ArcForm AI` branding. Save to Photos or share via native Share Sheet.
7. **History & Consistency Tracking** → Persisted locally via `sqflite` (`arcform.db`), showing form score trends (`fl_chart`) and Gaussian consistency score against recent shots.

## 3. Biomechanical Benchmarks
| Metric | Ideal Range | Notes |
| :--- | :--- | :--- |
| Set Point Elbow Angle | `80° – 110°` | Too closed (< 75°) crowds the shot; too open (> 115°) loses snap power |
| Release Extension | `155° – 178°` | Near-full extension maximizes arc and soft touch |
| Knee Bend (Gather/Set) | `115° – 145°` | Balanced power base; > 160° means shooting mostly with arms |
| Torso Lean at Release | `0° – 12°` | Upright vertical transfer avoids drifting forward or fading early |
| Shot Tempo (Set → Release) | `<= 420ms` = One-Motion | `> 420ms` = Two-Motion |

## 4. AI Coach JSON Contract (`AiCoachReport`)
Both `LocalRuleBasedCoachService` and `supabase/functions/analyze-shot/index.ts` conform to:
```json
{
  "overallScore": 84,
  "headline": "Clean base and release—minor extension upside",
  "shotStyleSummary": "One-Motion (310 ms from set to release)",
  "strengths": ["Strong set-point elbow pocket at 94°", "Balanced knee load at 128°"],
  "improvements": ["Extend fully through release to push past 160°", "Keep torso slightly quieter at release"],
  "drills": [
    {
      "title": "Close-Range Form Shooting",
      "duration": "5 min · 30 makes",
      "instructions": "Stand 5 ft from the rim, hold follow-through until the ball hits the net."
    }
  ],
  "proBenchmarkNote": "Compared against modern high-release shooting ranges (80–110° set, 155–178° release).",
  "source": "gemini"
}
```
Allowed `source` values: `"local"` or `"gemini"`.

## 5. Monetization Strategy
- **Free Tier:** 3 full shot analyses (built-in Demo Shot does NOT consume quota).
- **ArcForm Pro Monthly:** `$6.99 / month`.
- **ArcForm Pro Annual (Recommended):** `$29.99 / year` with **3-day free trial**.
- **Pro Unlocks:** Unlimited analyses, AI Vision Coach (Gemini 2.5 Flash), watermark-free HD card/video exports (roadmap), full history trends.
- **Integration Path:** `MonetizationService` currently tracks quota locally via `SharedPreferences` and marks exact hooks for **RevenueCat (`purchases_flutter`)**.

## 6. App Store & Play Store Compliance Checklist
- [x] English-first permissions copy injected via `scripts/bootstrap_platforms.ps1`.
- [x] Paywall displays recurring pricing, trial duration, cancellation note, `Restore Purchases`, `Terms of Use`, and `Privacy Policy`.
- [x] Settings includes clear local data deletion (`Clear All Data` / account-free privacy model).
- [ ] Replace placeholder Terms/Privacy URLs with hosted HTTPS pages before store submission.
- [ ] If adding cloud login later, implement **Sign in with Apple** and server-side account deletion.
- [ ] Connect real RevenueCat API keys and live App Store Connect / Play Console products.
