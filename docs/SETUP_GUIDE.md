# ArcForm AI — Setup & Launch Guide (Windows, No Mac)

## 1. Install Flutter on Windows
You already have `git` and `winget` installed on this machine. Install Flutter using one of these options:

### Option A: Official Zip (Recommended, cleanest control)
1. Download the latest Flutter stable Windows zip from https://docs.flutter.dev/get-started/install/windows/mobile.
2. Extract to `C:\src\flutter` (avoid paths with spaces or Chinese characters).
3. Add `C:\src\flutter\bin` to your User `PATH`.
4. Open a **new** PowerShell window and run:
   ```powershell
   flutter --version
   flutter doctor
   ```

### Option B: Git Clone
```powershell
New-Item -ItemType Directory -Force -Path C:\src | Out-Null
git clone -b stable https://github.com/flutter/flutter.git C:\src\flutter
```
Add `C:\src\flutter\bin` to your User `PATH`, restart PowerShell, and confirm with `flutter doctor`.

---

## 2. Bootstrap `android/` and `ios/` Platforms
This repo intentionally keeps `native_bridges/` clean instead of committing partial Gradle/Xcode files. Once Flutter is installed, run:

```powershell
cd d:\zurant\arcform_ai
.\scripts\bootstrap_platforms.ps1
```
What the script does:
1. Generates clean `android/` and `ios/` runner folders using `flutter create` in a temp directory (using bundle ID `com.arcform.shotcoach`).
2. Copies them into `d:\zurant\arcform_ai` without overwriting `lib/`, `test/`, or `pubspec.yaml`.
3. Injects English permission strings into `ios/Runner/Info.plist`:
   - `NSCameraUsageDescription`
   - `NSPhotoLibraryUsageDescription`
   - `NSPhotoLibraryAddUsageDescription`

---

## 3. Native Video Frame Extractor (Already Wired)
Both native bridges are already wired into the generated runners so gallery/camera videos work out of the box:

- **Android:** `android/app/src/main/kotlin/com/arcform/arcform_ai/VideoFrameExtractor.kt`, registered inside `MainActivity.configureFlutterEngine()`.
- **iOS:** Included inside `ios/Runner/AppDelegate.swift` and registered inside `didInitializeImplicitFlutterEngine(_:)` (avoids fragile manual `.pbxproj` edits on Windows).

The reference templates remain in `native_bridges/` if you ever regenerate `android/` or `ios/` from scratch.

---

## 4. Run Tests & Verify Locally
```powershell
cd d:\zurant\arcform_ai
flutter pub get
flutter analyze
flutter test
```
To run on an attached Android phone or emulator:
```powershell
flutter run
```

---

## 5. Enable Cloud AI Coach (Supabase + Qwen-VL / DeepSeek / Gemini)
`supabase/functions/analyze-shot/index.ts` is a universal OpenAI-compatible adapter—switch models anytime via Supabase secrets without rebuilding the Flutter app:

1. Create a free project on **Supabase** (https://supabase.com).
2. Install Supabase CLI (`scoop install supabase` or `npm i -g supabase`) and deploy:
   ```powershell
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase functions deploy analyze-shot --no-verify-jwt
   ```
   *(Enable JWT verification / Supabase Auth before scaling publicly.)*
3. Pick **one** provider preset and run `supabase secrets set`:
   - **Qwen-VL (DashScope China):**
     ```powershell
     supabase secrets set AI_BASE_URL=https://dashscope.aliyuncs.com/compatible-mode/v1 AI_MODEL=qwen-vl-plus AI_SUPPORTS_VISION=true AI_API_KEY=your_key
     ```
   - **Qwen-VL (DashScope International / Overseas):**
     ```powershell
     supabase secrets set AI_BASE_URL=https://dashscope-intl.aliyuncs.com/compatible-mode/v1 AI_MODEL=qwen-vl-plus AI_SUPPORTS_VISION=true AI_API_KEY=your_key
     ```
   - **DeepSeek (text-only angles analysis):**
     ```powershell
     supabase secrets set AI_BASE_URL=https://api.deepseek.com/v1 AI_MODEL=deepseek-chat AI_SUPPORTS_VISION=false AI_API_KEY=your_key
     ```
   - **Gemini 3 Flash (default overseas vision coach):**
     ```powershell
     supabase secrets set AI_BASE_URL=https://generativelanguage.googleapis.com/v1beta/openai AI_MODEL=gemini-3-flash-preview AI_SUPPORTS_VISION=true AI_API_KEY=your_key
     ```
     *(For faster/cheaper calls, set `AI_MODEL=gemini-3.1-flash-lite`.)*
4. Open **ArcForm → Settings → Supabase Project URL** and paste `https://YOUR_PROJECT_REF.supabase.co` (or inject it via `--dart-define=SUPABASE_URL=...`).

---

## 6. Enable Real Subscriptions (RevenueCat)
1. Add `purchases_flutter` to `pubspec.yaml`.
2. Create products in App Store Connect & Google Play Console (`arcform_pro_monthly`, `arcform_pro_annual`).
3. Configure an Entitlement named `pro` in RevenueCat and map both products.
4. Replace the dev-mode handlers marked `// TODO(revenuecat)` inside `lib/core/services/monetization_service.dart`.

---

## 7. Build & Ship iOS Without a Local Mac
You can test and ship iOS completely from Windows using cloud macOS CI:
1. **Free sideload testing on your own iPhone (no \$99 account needed):** Follow [docs/IOS_SIDELOAD_GUIDE.md](IOS_SIDELOAD_GUIDE.md) — run `.github/workflows/ci.yml` (`ios-sideload-ipa` manual dispatch) to build `ArcForm-unsigned.ipa`, then install via Sideloadly on Windows.
2. **Signed TestFlight / App Store releases:** **Codemagic** (free 500 macOS build mins/month for individuals) handles App Store Connect API keys, automatic signing, and TestFlight uploads directly from your browser.
