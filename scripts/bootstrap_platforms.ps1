# Generates clean android/ and ios/ runner directories into this project
# without touching lib/, test/, docs/, or pubspec.yaml, and injects English
# App Store permission strings into ios/Runner/Info.plist.

$ErrorActionPreference = "Stop"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error "Flutter CLI was not found on PATH. Install Flutter first (see docs/SETUP_GUIDE.md)."
    exit 1
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("arcform_bootstrap_" + [Guid]::NewGuid().ToString("N"))

try {
    New-Item -ItemType Directory -Path $tempRoot | Out-Null
    Write-Host "Generating clean Android & iOS runners..." -ForegroundColor Cyan

    flutter create `
        --org com.arcform `
        --project-name arcform_ai `
        --platforms=android,ios `
        (Join-Path $tempRoot "runner")

    foreach ($platform in @("android", "ios")) {
        $src = Join-Path $tempRoot "runner\$platform"
        $dst = Join-Path $projectRoot $platform
        if (Test-Path $dst) {
            Write-Host "Skipping $platform (already exists)." -ForegroundColor Yellow
        } else {
            Copy-Item -Path $src -Destination $dst -Recurse
            Write-Host "Created $dst" -ForegroundColor Green
        }
    }

    # Inject English camera & photo-library descriptions for App Store review
    $plistPath = Join-Path $projectRoot "ios\Runner\Info.plist"
    if (Test-Path $plistPath) {
        $plist = Get-Content -Path $plistPath -Raw
        $entries = @(
            @{ Key = "NSCameraUsageDescription"; Value = "ArcForm needs camera access so you can record basketball shots for biomechanical analysis." },
            @{ Key = "NSPhotoLibraryUsageDescription"; Value = "ArcForm accesses your photo library so you can import shooting videos for pose analysis." },
            @{ Key = "NSPhotoLibraryAddUsageDescription"; Value = "ArcForm saves your analyzed diagnostic poster cards to your photo library." }
        )

        foreach ($entry in $entries) {
            if ($plist -notmatch $entry.Key) {
                $snippet = "`t<key>$($entry.Key)</key>`n`t<string>$($entry.Value)</string>`n</dict>"
                $plist = $plist -replace "</dict>\s*</plist>", "$snippet`n</plist>"
                Write-Host "Injected $($entry.Key) into Info.plist" -ForegroundColor Green
            }
        }
        Set-Content -Path $plistPath -Value $plist -NoNewline -Encoding UTF8
    }

    Write-Host ""
    Write-Host "Platform bootstrap complete! Next steps:" -ForegroundColor Cyan
    Write-Host "  1. Copy native_bridges/android/VideoFrameExtractor.kt into android/app/src/main/kotlin/com/arcform/shotcoach/ and register it in MainActivity.kt"
    Write-Host "  2. Copy native_bridges/ios/VideoFrameExtractor.swift into ios/Runner/ and register it in AppDelegate.swift"
    Write-Host "  3. Run: flutter pub get; flutter analyze; flutter test"
}
finally {
    if (Test-Path $tempRoot) {
        Remove-Item -Path $tempRoot -Recurse -Force
    }
}
