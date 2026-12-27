<#
.SYNOPSIS
  Builds and packages ArgonMusic Android release APKs into /dist/android/.
.DESCRIPTION
  Builds ABI-split APKs (arm64-v8a, armeabi-v7a, x86_64) plus universal release APK,
  copies artifacts to /dist/android/, and generates SHA-256 checksums.
#>

[CmdletBinding()]
param(
    [string]$Version = "2.14.5",
    [switch]$SkipTvApk,
    [switch]$TvOnly,
    [switch]$SkipGradleBuild
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path "$ScriptDir\..\.."
$AppDir = "$RootDir\app"
$FlutterApkDir = "$AppDir\build\app\outputs\flutter-apk"
$DistAndroidDir = "$RootDir\dist\android"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Packaging ArgonMusic Android Release APKs (v$Version)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# Ensure output directory exists
if (-not (Test-Path $DistAndroidDir)) {
    New-Item -ItemType Directory -Force -Path $DistAndroidDir | Out-Null
}

$MobileUniversalStage = "$FlutterApkDir\app-mobile-universal-release.apk"
$ArgonTvStage = "$FlutterApkDir\app-argon-tv-release.apk"

if (-not $SkipGradleBuild) {
# Clean old apk outputs before building
if (Test-Path $FlutterApkDir) {
    Remove-Item -Path "$FlutterApkDir\*.apk" -Force -ErrorAction SilentlyContinue
}

# 0. Rebuild Rust Core Android native libraries (librust_core.so) so FRB hashes always match Dart
Write-Host "Compiling rust_core Android native libraries (arm64-v8a, armeabi-v7a, x86_64)..." -ForegroundColor Green
if (-not $env:ANDROID_NDK_HOME) {
    $NdkDir = Get-ChildItem "D:\Android\Sdk\ndk" -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    if ($NdkDir) { $env:ANDROID_NDK_HOME = $NdkDir.FullName }
}
if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = "D:\Android\Sdk" }
Push-Location "$RootDir\rust_core"
try {
    & cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 -o "$AppDir\android\app\src\main\jniLibs" build --release
    if ($LASTEXITCODE -ne 0) {
        Write-Error "cargo ndk build failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

# 1. Build Split APKs & Universal APK (unless -TvOnly)
if (-not $TvOnly) {
    Write-Host "Building split APKs (arm64-v8a, armeabi-v7a, x86_64)..." -ForegroundColor Green
    Push-Location $AppDir
    try {
        & flutter build apk --release --split-per-abi --no-tree-shake-icons
        if ($LASTEXITCODE -ne 0) {
            Write-Error "flutter build apk --split-per-abi failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }

    # 2. Build Universal APK
    Write-Host "Building universal release APK..." -ForegroundColor Green
    Push-Location $AppDir
    try {
        & flutter build apk --release --no-tree-shake-icons
        if ($LASTEXITCODE -ne 0) {
            Write-Error "flutter build apk --release failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }

    # 2b. Stage Mobile Universal APK before building dedicated Android TV APK
    if (Test-Path "$FlutterApkDir\app-release.apk") {
        Copy-Item -Path "$FlutterApkDir\app-release.apk" -Destination $MobileUniversalStage -Force
    }
}

# 2c. Build Dedicated Android TV APK (argon_tv) unless -SkipTvApk
if (-not $SkipTvApk) {
    Write-Host "Building Android TV release APK (argon_tv)..." -ForegroundColor Green
    Push-Location $AppDir
    try {
        & flutter build apk --release --no-tree-shake-icons --dart-define=ARGON_TV=true
        if ($LASTEXITCODE -ne 0) {
            Write-Error "flutter build apk (argon_tv) failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
    if (Test-Path "$FlutterApkDir\app-release.apk") {
        Copy-Item -Path "$FlutterApkDir\app-release.apk" -Destination $ArgonTvStage -Force
    }
} else {
    Write-Host "Skipping Android TV APK (-SkipTvApk)." -ForegroundColor Yellow
}
} else {
    Write-Host "Skipping Gradle rebuild (-SkipGradleBuild); reusing staged APKs in $FlutterApkDir" -ForegroundColor Yellow
}

# 3. Copy, Align & Re-sign Artifacts with verified V1+V2+V3 Schemes
$Mappings = @()
if (-not $TvOnly) {
    $Mappings += @(
        @{ Source = "$FlutterApkDir\app-arm64-v8a-release.apk"; Dest = "$DistAndroidDir\ArgonMusic-v$Version-arm64-v8a.apk" },
        @{ Source = "$FlutterApkDir\app-armeabi-v7a-release.apk"; Dest = "$DistAndroidDir\ArgonMusic-v$Version-armeabi-v7a.apk" },
        @{ Source = "$FlutterApkDir\app-x86_64-release.apk"; Dest = "$DistAndroidDir\ArgonMusic-v$Version-x86_64.apk" },
        @{ Source = $MobileUniversalStage; Dest = "$DistAndroidDir\ArgonMusic-v$Version-universal.apk" }
    )
}
if (-not $SkipTvApk) {
    $Mappings += @{ Source = $ArgonTvStage; Dest = "$DistAndroidDir\ArgonMusic-v$Version-argon_tv.apk" }
}

$ApkSignerPath = "D:\Android\Sdk\build-tools\35.0.0\apksigner.bat"
if (-not (Test-Path $ApkSignerPath)) {
    $ApkSignerPath = (Get-ChildItem -Path "D:\Android\Sdk\build-tools" -Filter "apksigner.bat" -Recurse | Sort-Object FullName -Descending | Select-Object -First 1).FullName
}
$BuildToolsDir = if ($ApkSignerPath) { Split-Path -Parent $ApkSignerPath } else { "" }
$ZipAlignPath = if ($BuildToolsDir) { Join-Path $BuildToolsDir "zipalign.exe" } else { "" }
if (-not $ZipAlignPath -or -not (Test-Path $ZipAlignPath)) {
    $ZipAlignItem = Get-ChildItem -Path "D:\Android\Sdk\build-tools" -Filter "zipalign.exe" -Recurse -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($ZipAlignItem) { $ZipAlignPath = $ZipAlignItem.FullName }
}

if (-not $env:JAVA_HOME -or -not (Test-Path "$($env:JAVA_HOME)\bin\java.exe")) {
    $JbrDir = "C:\Program Files\Android\Android Studio\jbr"
    if (Test-Path "$JbrDir\bin\java.exe") {
        $env:JAVA_HOME = $JbrDir
        $env:PATH = "$JbrDir\bin;$env:PATH"
    }
}

$KeyPropsFile = "$AppDir\android\key.properties"
$StorePass = ""
if (Test-Path $KeyPropsFile) {
    $Lines = Get-Content $KeyPropsFile
    foreach ($line in $Lines) {
        if ($line.StartsWith("storePassword=")) {
            $StorePass = $line.Substring("storePassword=".Length).Trim()
        }
    }
}
$KeystorePath = "C:/Users/div/.argon/argon-release.keystore"

foreach ($map in $Mappings) {
    if (Test-Path $map.Source) {
        if (Test-Path "$($map.Dest).idsig") {
            Remove-Item -Path "$($map.Dest).idsig" -Force -ErrorAction SilentlyContinue
        }

        # Page-align APK BEFORE signing (required by Android 11+ & TV OEM installers)
        if ($ZipAlignPath -and (Test-Path $ZipAlignPath)) {
            $AlignedTmp = "$($map.Dest).aligned.tmp"
            if (Test-Path $AlignedTmp) { Remove-Item -Path $AlignedTmp -Force -ErrorAction SilentlyContinue }
            & $ZipAlignPath -p -f 4 $map.Source $AlignedTmp
            if ($LASTEXITCODE -ne 0) {
                Write-Error "zipalign failed for $($map.Source) with exit code $LASTEXITCODE"
            }
            Move-Item -Path $AlignedTmp -Destination $map.Dest -Force
        } else {
            Copy-Item -Path $map.Source -Destination $map.Dest -Force
        }

        # Enforce verified V1+V2+V3 signing so both modern Android and Android TV OEM PackageInstallers accept updates
        if ($ApkSignerPath -and (Test-Path $ApkSignerPath) -and $StorePass -and (Test-Path $KeystorePath)) {
            Write-Host "Signing $($map.Dest | Split-Path -Leaf) with V1+V2+V3 schemes..." -ForegroundColor Gray
            $PrevEap = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            try {
                $SignOut = (& $ApkSignerPath sign `
                    --ks $KeystorePath `
                    --ks-pass "pass:$StorePass" `
                    --ks-key-alias argonmusic `
                    --key-pass "pass:$StorePass" `
                    --min-sdk-version 21 `
                    --v1-signing-enabled true `
                    --v2-signing-enabled true `
                    --v3-signing-enabled true `
                    --v4-signing-enabled false `
                    $map.Dest 2>&1 | Out-String)
                $SignExit = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $PrevEap
            }
            if ($SignExit -ne 0) {
                Write-Error "apksigner failed for $($map.Dest) with exit code $SignExit`n$SignOut"
            }
            # Verify signature strictly (must pass V1, V2, and V3)
            $PrevEap = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            try {
                $VerifyOut = (& $ApkSignerPath verify --verbose --print-certs --min-sdk-version 21 $map.Dest 2>&1 | Out-String)
                $VerifyExit = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $PrevEap
            }
            if ($VerifyExit -ne 0) {
                Write-Error "apksigner verification failed for $($map.Dest) with exit code $VerifyExit`n$VerifyOut"
            }
            if ($VerifyOut -notmatch "Verified using v1 scheme.*true" -or $VerifyOut -notmatch "Verified using v2 scheme.*true" -or $VerifyOut -notmatch "Verified using v3 scheme.*true") {
                Write-Error "APK $($map.Dest) missing required V1+V2+V3 signature schemes:`n$VerifyOut"
            }
        } else {
            Write-Error "apksigner or release keystore missing; refusing to ship unverified APK."
        }

        $Hash = (Get-FileHash -Path $map.Dest -Algorithm SHA256).Hash
        $BaseName = Split-Path $map.Dest -Leaf
        Set-Content -Path "$($map.Dest).sha256" -Value "$Hash  $BaseName"
        Write-Host "Saved & Verified: $BaseName (SHA256: $Hash)" -ForegroundColor Yellow
    } else {
        Write-Warning "Source artifact not found: $($map.Source)"
    }
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Android packaging complete! Artifacts in /dist/android/" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
