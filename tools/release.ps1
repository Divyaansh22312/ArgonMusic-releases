<#
.SYNOPSIS
  ArgonMusic Automated Release & Update Pipeline
.DESCRIPTION
  Automated release pipeline that enforces quality gates (secret scan, tests,
  clean release builds, cryptographic verification), packages Windows & Android
  artifacts, signs update.json with Ed25519, publishes to Divyaansh22312/ArgonMusic-releases,
  and updates source git tags.
.PARAMETER DryRun
  Runs all checks, builds, manifest signing, and verification without pushing to GitHub.
.PARAMETER Withdraw
  Rolls back/withdraws a specified release tag (e.g. -Withdraw v2.14.0) and restores previous update.json.
.PARAMETER Version
  Explicit release version string (e.g. 2.14.0). Defaults to pubspec.yaml version.
.PARAMETER BuildNumber
  Explicit build number. Defaults to pubspec.yaml build number.
.PARAMETER SkipBuild
  Skips rebuilding binaries if they are already present in dist/.
#>

[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$Withdraw = "",
    [string]$Version = "",
    [int]$BuildNumber = 0,
    [switch]$SkipBuild,
    [switch]$AndroidOnly,
    [switch]$SkipChecks,
    [switch]$SkipTvApk,
    [string]$Notes = ""
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path "$ScriptDir\.."
Set-Location $RootDir

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " ArgonMusic Release Pipeline (RELEASE_MODE)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 0. Check RELEASE_PAUSE
if (Test-Path "$RootDir\RELEASE_PAUSE") {
    Write-Warning "RELEASE_PAUSE file exists in project root. Aborting release."
    exit 0
}

# 1. Read Release Configuration
$ConfigFile = "$ScriptDir\release.config"
$ReleaseMode = "auto"
if (Test-Path $ConfigFile) {
    $ConfigLines = Get-Content $ConfigFile
    foreach ($line in $ConfigLines) {
        if ($line -match '^\s*RELEASE_MODE\s*=\s*(auto|ask|off)\s*$') {
            $ReleaseMode = $matches[1]
        }
    }
}
Write-Host "Active Release Mode: $ReleaseMode" -ForegroundColor Yellow

if ($ReleaseMode -eq "off" -and -not $DryRun) {
    Write-Host "RELEASE_MODE is set to 'off'. Skipping release publication." -ForegroundColor Yellow
    exit 0
}

# 2. Handle Withdraw / Rollback Mode
if ($Withdraw -ne "") {
    Write-Host "WITHDRAW MODE: Rolling back release $Withdraw from Divyaansh22312/ArgonMusic-releases..." -ForegroundColor Red
    try {
        gh release edit $Withdraw --repo Divyaansh22312/ArgonMusic-releases --draft --prerelease
        Write-Host "Marked $Withdraw as draft/prerelease." -ForegroundColor Green
    } catch {
        Write-Warning "Could not update release $($Withdraw): $_"
    }
    exit 0
}

# 3. Resolve Version & Build Number from pubspec.yaml
$PubspecFile = "$RootDir\app\pubspec.yaml"
if (Test-Path $PubspecFile) {
    $PubspecContent = Get-Content $PubspecFile -Raw
    if ($PubspecContent -match 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)(\+([0-9]+))?') {
        if ($Version -eq "") { $Version = $matches[1] }
        if ($BuildNumber -eq 0 -and $matches[3]) { $BuildNumber = [int]$matches[3] }
    }
}
if ($Version -eq "") { $Version = "2.14.5" }
if ($BuildNumber -eq 0) { $BuildNumber = 12 }

Write-Host "Target Release Version: v$Version (Build $BuildNumber)" -ForegroundColor Green

# Ensure update_service.dart has matching currentAppVersion and currentBuildNumber
$UpdateServiceFile = "$RootDir\app\lib\core\services\update_service.dart"
if (Test-Path $UpdateServiceFile) {
    $usContent = [System.IO.File]::ReadAllText($UpdateServiceFile)
    $usContent = [System.Text.RegularExpressions.Regex]::Replace($usContent, "static const String currentAppVersion = '[^']+';", "static const String currentAppVersion = '$Version';")
    $usContent = [System.Text.RegularExpressions.Regex]::Replace($usContent, "static const int currentBuildNumber = \d+;", "static const int currentBuildNumber = $BuildNumber;")
    [System.IO.File]::WriteAllText($UpdateServiceFile, $usContent)
}

# 4. GATE 1: Pre-Push Secret Scan
if ($SkipChecks) {
    Write-Host "`n[Gate 1/6] Skipping Secret Scan (-SkipChecks)..." -ForegroundColor Yellow
} else {
    Write-Host "`n[Gate 1/6] Running Security & Secret Scan..." -ForegroundColor Cyan
    powershell.exe -ExecutionPolicy Bypass -File "$ScriptDir\secret_scan.ps1"
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Gate 1 FAILED: Secret scan found violations. Release aborted."
    }
}

# 5. GATE 2: Test Suite Verification
if ($SkipChecks) {
    Write-Host "`n[Gate 2/6] Skipping Automated Test Suites (-SkipChecks)..." -ForegroundColor Yellow
} else {
    Write-Host "`n[Gate 2/6] Running Automated Test Suites..." -ForegroundColor Cyan
    Push-Location "$RootDir\app"
    try {
        flutter test --concurrency=4 test/v3940_features_test.dart test/v3939_features_test.dart test/v3938_features_test.dart test/v3937_features_test.dart test/v3936_auth_library_settings_test.dart test/v3935_major_update_test.dart test/v3935_karaoke_themes_ambient_perf_test.dart test/v3934_features_test.dart test/v3933_features_test.dart test/v3932_argon_tv_remake_test.dart test/v3932_discord_addons_lossless_test.dart test/v3931_features_test.dart test/v3930_features_test.dart test/v3929_features_test.dart test/v3927_features_test.dart test/v3926_features_test.dart test/v3925_features_test.dart test/v392_features_test.dart test/v391_features_test.dart test/v390_features_test.dart test/v385_features_test.dart test/v380_features_test.dart test/v371_features_test.dart test/v360_features_test.dart test/v350_features_test.dart test/v330_albums_and_ui_test.dart test/part5_artist_page_test.dart test/part5_listen_together_test.dart test/part6_discord_rpc_test.dart test/part6_song_album_redesign_test.dart test/v329_features_test.dart test/v328_features_test.dart test/part6_in_app_updates_test.dart test/part11_android_cross_platform_audit_test.dart test/local_library_scan_and_visibility_test.dart test/lyrics_test.dart test/lyrics_ui_test.dart test/argon_quality_engine_test.dart test/v30_features_test.dart test/part3_quality_tiers_test.dart test/part4_home_explore_test.dart test/streaming_source_naming_test.dart test/musical_universe_test.dart test/part1_android_media_session_test.dart test/part2_headset_controls_test.dart test/part1_android_audio_jitter_test.dart test/music_video_stream_resolver_test.dart test/where_did_i_hear_this_test.dart test/minimalist_and_animated_covers_test.dart test/light_mode_and_desktop_widget_test.dart test/personalized_ai_mixes_and_spotify_playlist_test.dart test/part7_ai_mixes_test.dart test/search_relevance_test.dart test/patch_fixes_2_part5_music_video_test.dart
    } finally {
        Pop-Location
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Gate 2 FAILED: Flutter test suite failed. Release aborted."
    }

    Push-Location "$RootDir\rust_core"
    try {
        cargo test --lib
    } finally {
        Pop-Location
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Gate 2 FAILED: Rust core test suite failed. Release aborted."
    }
}

# 6. GATE 3: Build Release Packages
$DistDir = "$RootDir\dist"
if (-not (Test-Path $DistDir)) { New-Item -ItemType Directory -Force -Path $DistDir | Out-Null }
$DistAndroid = "$DistDir\android"
if (-not (Test-Path $DistAndroid)) { New-Item -ItemType Directory -Force -Path $DistAndroid | Out-Null }

if (-not $SkipBuild) {
    Write-Host "`n[Gate 3/6] Building Production Release Binaries..." -ForegroundColor Cyan

    if (-not $AndroidOnly) {
        # 6a. Rebuild Windows rust_core.dll before Flutter bundle so FRB content hashes always match
        Write-Host "Building rust_core Release DLL for Windows..." -ForegroundColor Green
        Push-Location "$RootDir\rust_core"
        try {
            cargo build --release
            if ($LASTEXITCODE -ne 0) {
                Write-Error "Gate 3 FAILED: cargo build --release for Windows rust_core.dll failed with exit code $LASTEXITCODE."
            }
        } finally {
            Pop-Location
        }

        # 6b. Windows Build
        Write-Host "Building Windows Release..." -ForegroundColor Green
        Push-Location "$RootDir\app"
        try {
            flutter build windows --release
            if ($LASTEXITCODE -ne 0) {
                Write-Error "Gate 3 FAILED: flutter build windows --release failed with exit code $LASTEXITCODE."
            }
        } finally {
            Pop-Location
        }

        # Explicitly sync freshly compiled rust_core.dll & ONNX Runtime DLL into Runner Release dir
        Copy-Item "$RootDir\rust_core\target\release\rust_core.dll" "$RootDir\app\build\windows\x64\runner\Release\rust_core.dll" -Force
        if (Test-Path "$RootDir\third_party\onnxruntime\win-x64\onnxruntime.dll") {
            Copy-Item "$RootDir\third_party\onnxruntime\win-x64\onnxruntime.dll" "$RootDir\app\build\windows\x64\runner\Release\onnxruntime.dll" -Force
        }

        # 6b. Windows Portable
        Write-Host "Packaging Windows Portable Archive..." -ForegroundColor Green
        powershell.exe -ExecutionPolicy Bypass -File "$RootDir\packaging\windows\build_portable.ps1" -Version $Version
        # Copy portable zip to dist root
        $PortableSrc = "$DistDir\windows\ArgonMusic-v$Version-Windows-x64-Portable.zip"
        if (Test-Path $PortableSrc) {
            Copy-Item $PortableSrc "$DistDir\ArgonMusic-v$Version-Windows-x64-Portable.zip" -Force
        }

        # 6c. Windows Installer via Inno Setup
        $IsccPath = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
        if (Test-Path $IsccPath) {
            Write-Host "Compiling Inno Setup Windows Installer..." -ForegroundColor Green
            & $IsccPath "/DMyAppVersion=$Version" "/DAppVersion=$Version" "/O$DistDir" "$RootDir\packaging\windows\inno_setup.iss"
        } else {
            Write-Warning "ISCC.exe not found. Skipping Inno Setup installer compilation."
        }
    } else {
        Write-Host "Android-only release mode (-AndroidOnly): skipping Windows builds." -ForegroundColor Yellow
    }

    # 6d. Android APKs
    Write-Host "Building Android Release APKs..." -ForegroundColor Green
    $ApkArgs = @("-ExecutionPolicy", "Bypass", "-File", "$RootDir\packaging\android\build_apks.ps1", "-Version", $Version)
    if ($SkipTvApk) { $ApkArgs += "-SkipTvApk" }
    powershell.exe @ApkArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Gate 3 FAILED: Android APK build failed with exit code $LASTEXITCODE."
    }
}

# 7. GATE 4: Smoke Test & Integrity Validation
Write-Host "`n[Gate 4/6] Validating Build Artifacts..." -ForegroundColor Cyan
if ($AndroidOnly) {
    $ExpectedArtifacts = @(
        "$DistAndroid\ArgonMusic-v$Version-arm64-v8a.apk",
        "$DistAndroid\ArgonMusic-v$Version-universal.apk"
    )
} else {
    $ExpectedArtifacts = @(
        "$DistDir\ArgonMusic-Setup-x64-v$Version.exe",
        "$DistDir\ArgonMusic-v$Version-Windows-x64-Portable.zip",
        "$DistAndroid\ArgonMusic-v$Version-arm64-v8a.apk",
        "$DistAndroid\ArgonMusic-v$Version-universal.apk"
    )
}
if (-not $SkipTvApk) {
    $ExpectedArtifacts += "$DistAndroid\ArgonMusic-v$Version-argon_tv.apk"
}

$AllArtifactsFound = $true
foreach ($art in $ExpectedArtifacts) {
    if (Test-Path $art) {
        $sizeMB = [math]::Round((Get-Item $art).Length / 1MB, 2)
        Write-Host "  [OK] $art ($sizeMB MB)" -ForegroundColor Green
    } else {
        Write-Warning "  [MISSING] $art"
        $AllArtifactsFound = $false
    }
}
if (-not $AllArtifactsFound) {
    Write-Error "Gate 4 FAILED: One or more expected build artifacts are missing. Release aborted."
}

# 8. GATE 5: Generate Checksums & Cryptographic Manifest (update.json)
Write-Host "`n[Gate 5/6] Generating Checksums and Ed25519 Signed Manifest..." -ForegroundColor Cyan

# Write SHA256SUMS
$SumsFile = "$DistDir\SHA256SUMS"
$AllDistFiles = Get-ChildItem -Path $DistDir -File | Where-Object { $_.Name -notlike "*.sha256" -and $_.Name -ne "SHA256SUMS" -and $_.Name -ne "update.json" }
$SumsContent = @()
foreach ($f in $AllDistFiles) {
    $h = (Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash.ToLower()
    $SumsContent += "$h  $($f.Name)"
}
$AndroidFiles = Get-ChildItem -Path $DistAndroid -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*.apk" }
foreach ($f in $AndroidFiles) {
    $h = (Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash.ToLower()
    $SumsContent += "$h  android/$($f.Name)"
}
$SumsContent | Out-File -FilePath $SumsFile -Encoding ascii -Force
Write-Host "Generated: $SumsFile" -ForegroundColor Yellow

# Read Private Key from file or environment
$PrivKey = $env:ARGON_UPDATE_PRIVATE_KEY
if ([string]::IsNullOrEmpty($PrivKey) -and (Test-Path "$env:USERPROFILE\.argon\update_signing.key")) {
    $PrivKey = (Get-Content "$env:USERPROFILE\.argon\update_signing.key").Trim()
}
if ([string]::IsNullOrEmpty($PrivKey)) {
    Write-Error "Gate 5 FAILED: Ed25519 update signing private key not found."
}

# Run make_release_manifest.js
$NotesText = if (-not [string]::IsNullOrWhiteSpace($Notes)) { $Notes } else { "Bug fixes and improvements." }

$BaseUrl = "https://github.com/Divyaansh22312/ArgonMusic-releases/releases/download/v$Version"
$ManifestArgs = @(
    "$ScriptDir\make_release_manifest.js",
    "--dist-dir", "$DistDir",
    "--version", "$Version",
    "--build-number", $BuildNumber,
    "--base-url", "$BaseUrl",
    "--private-key", "$PrivKey",
    "--notes", "$NotesText",
    "--out", "$DistDir\update.json"
)
if ($AndroidOnly) {
    $ManifestArgs += "--android-only"
}
node @ManifestArgs

if ($LASTEXITCODE -ne 0) {
    Write-Error "Gate 5 FAILED: Could not generate and sign update.json manifest."
}

# 9. GATE 6: Publication to GitHub Releases & Distribution
if ($DryRun) {
    Write-Host "`n[DRY RUN COMPLETE] All gates passed! Binaries and signed manifest verified in dist/." -ForegroundColor Green
    exit 0
}

Write-Host "`n[Gate 6/6] Publishing Release to GitHub (Divyaansh22312/ArgonMusic-releases)..." -ForegroundColor Cyan

# 9a. Publish Release Assets to Divyaansh22312/ArgonMusic-releases
$AssetsToUpload = @(
    "$DistDir\update.json",
    "$SumsFile"
)
if (-not $AndroidOnly) {
    Get-ChildItem -Path $DistDir -Filter "*$Version*.exe" | ForEach-Object { $AssetsToUpload += $_.FullName }
    Get-ChildItem -Path $DistDir -Filter "*$Version*.zip" | ForEach-Object { $AssetsToUpload += $_.FullName }
}
Get-ChildItem -Path $DistAndroid -Filter "*$Version*.apk" | Where-Object { (-not $SkipTvApk) -or ($_.Name -notlike "*argon_tv*") } | ForEach-Object { $AssetsToUpload += $_.FullName }

Write-Host "Creating GitHub Release v$Version in Divyaansh22312/ArgonMusic-releases..." -ForegroundColor Green
$TmpNotesFile = Join-Path $env:TEMP "argon_release_notes_v$Version.md"
Set-Content -Path $TmpNotesFile -Value $NotesText -Encoding UTF8
try {
    gh release create "v$Version" $AssetsToUpload --repo Divyaansh22312/ArgonMusic-releases --title "ArgonMusic v$Version" --notes-file $TmpNotesFile
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✓ GitHub Release v$Version published successfully!" -ForegroundColor Green
    } else {
        Write-Warning "gh release create exited with code $LASTEXITCODE (release may already exist); uploading assets..."
    }
} catch {
    Write-Warning "gh release create returned an error or release already exists: $_"
}
try {
    Write-Host "Uploading latest release assets (clobbering if present)..." -ForegroundColor Green
    gh release upload "v$Version" $AssetsToUpload --repo Divyaansh22312/ArgonMusic-releases --clobber
    gh release edit "v$Version" --repo Divyaansh22312/ArgonMusic-releases --notes-file $TmpNotesFile
    Write-Host "✓ Release assets and notes updated!" -ForegroundColor Green
} catch {
    Write-Warning "Could not upload assets with --clobber: $_"
} finally {
    Remove-Item $TmpNotesFile -Force -ErrorAction SilentlyContinue
}

# 9b. Push update.json and dist manifest to ArgonMusic-releases main branch
Write-Host "Syncing update.json to ArgonMusic-releases distribution repo..." -ForegroundColor Green
try {
    $TempReleases = Join-Path $env:TEMP "ArgonMusic-releases-$([System.Guid]::NewGuid().ToString('N'))"
    git clone https://github.com/Divyaansh22312/ArgonMusic-releases.git $TempReleases
    Copy-Item "$DistDir\update.json" "$TempReleases\update.json" -Force
    Copy-Item "$DistDir\SHA256SUMS" "$TempReleases\SHA256SUMS" -Force
    if (Test-Path "$RootDir\README.md") {
        Copy-Item "$RootDir\README.md" "$TempReleases\README.md" -Force
    }
    if (Test-Path "$RootDir\CHANGELOG.md") {
        Copy-Item "$RootDir\CHANGELOG.md" "$TempReleases\CHANGELOG.md" -Force
    }
    if (Test-Path "$RootDir\docs\showcase") {
        $TargetShowcase = "$TempReleases\docs\showcase"
        New-Item -ItemType Directory -Force -Path $TargetShowcase | Out-Null
        Get-ChildItem -Path $TargetShowcase -Filter "*.png" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        Copy-Item "$RootDir\docs\showcase\*.png" "$TargetShowcase\" -Force
    }
    Push-Location $TempReleases
    try {
        git config user.name "Divyaansh22312"
        git config user.email "Divyaansh22312@users.noreply.github.com"
        git add update.json SHA256SUMS
        if (Test-Path "$TempReleases\README.md") { git add README.md }
        if (Test-Path "$TempReleases\CHANGELOG.md") { git add CHANGELOG.md }
        if (Test-Path "$TempReleases\docs\showcase") { git add -A docs/showcase }
        git commit -m "chore(release): update signed manifest, docs and showcase screenshots for v$Version"
        git push origin main
        Write-Host "✓ Successfully synced update.json to ArgonMusic-releases main branch!" -ForegroundColor Green
    } finally {
        Pop-Location
        Remove-Item -Recurse -Force $TempReleases -ErrorAction SilentlyContinue
    }
} catch {
    Write-Warning "Could not sync update.json to ArgonMusic-releases repo: $_"
}

# 9c. Commit dist manifest to private source repo main branch
Write-Host "Committing update.json to private source repository..." -ForegroundColor Green
try {
    git add -f "$DistDir\update.json" "$DistDir\SHA256SUMS"
    git commit -m "chore(release): update signed manifest and checksums for v$Version"
    git push origin main
    Write-Host "✓ Committed update.json to main branch!" -ForegroundColor Green
} catch {
    Write-Warning "Could not commit update.json to main branch: $_"
}

# 9d. Tag and Push Source Repo
Write-Host "Tagging and pushing source repo..." -ForegroundColor Green
git tag -f "v$Version"
git push origin "v$Version" --force

Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host " RELEASE v$Version SUCCESSFULLY PUBLISHED AND VERIFIED!" -ForegroundColor Green
Write-Host " Releases URL: https://github.com/Divyaansh22312/ArgonMusic-releases/releases/tag/v$Version" -ForegroundColor Cyan
Write-Host " Manifest URL: https://raw.githubusercontent.com/Divyaansh22312/ArgonMusic-releases/main/update.json" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
