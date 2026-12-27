<#
.SYNOPSIS
  Packages ArgonMusic Windows Release into a standalone portable ZIP archive.
.DESCRIPTION
  Bundles Flutter runtime, WASAPI exclusive Rust audio core (rust_core.dll),
  SQLite native engine, and creates a distributable ZIP (no Python, no backend).
#>

[CmdletBinding()]
param(
    [string]$Version = "2.14.5"
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path "$ScriptDir\..\.."
$ReleaseDir = "$RootDir\app\build\windows\x64\runner\Release"
$DistDir = "$RootDir\dist\windows"
$StagingName = "ArgonMusic-v$Version-Windows-x64-Portable"
$StagingDir = "$DistDir\$StagingName"
$ZipFile = "$DistDir\$StagingName.zip"
$ShaFile = "$ZipFile.sha256"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Building ArgonMusic Portable Package (v$Version)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Verify build files
if (-not (Test-Path "$ReleaseDir\argonmusic.exe")) {
    Write-Error "Release executable not found at $ReleaseDir\argonmusic.exe. Run 'flutter build windows --release' first."
}

# 2. Prepare staging directory
if (Test-Path $StagingDir) {
    Remove-Item -Recurse -Force $StagingDir
}
New-Item -ItemType Directory -Force -Path $StagingDir | Out-Null

# 3. Copy application files (excluding runtime cache and logs)
Write-Host "Copying core application files..." -ForegroundColor Green
Get-ChildItem -Path $ReleaseDir | Where-Object { $_.Name -notin @("webview_window_WebView2", "logs") } | ForEach-Object {
    Copy-Item $_.FullName -Destination $StagingDir -Recurse -Force
}

# 4. Add portable README
$ReadmeContent = @"
================================================================================
ArgonMusic — High-Fidelity Lossless Music Player (Portable Edition)
Version: $Version
Architecture: Windows x64
================================================================================

QUICK START:
1. Double-click 'argonmusic.exe' to launch the player.
2. For bit-perfect WASAPI Exclusive playback, navigate to Settings -> Audio Output
   and select your hardware DAC endpoint.
3. YouTube Music streaming is built directly into the native Rust core.
   No local server, no Python daemon, no port opened.

PORTABLE DATA STORAGE:
ArgonMusic stores local SQLite databases and caching in the local application
data directory (%LOCALAPPDATA%\com.argonmusic\argonmusic).

AUDIO SUPPORT:
- FLAC (up to 192kHz/24-bit bit-perfect via WASAPI Exclusive)
- WAV / PCM
- ALAC (Apple Lossless)
- MP3, AAC, OGG Vorbis, Opus
"@
Set-Content -Path "$StagingDir\README_PORTABLE.txt" -Value $ReadmeContent

# 5. Compress into ZIP archive
Write-Host "Compressing portable archive: $ZipFile" -ForegroundColor Green
if (Test-Path $ZipFile) {
    Remove-Item -Force $ZipFile
}
Compress-Archive -Path "$StagingDir\*" -DestinationPath $ZipFile -CompressionLevel Optimal

# 6. Generate SHA-256 Checksum
Write-Host "Generating SHA256 checksum..." -ForegroundColor Green
$Hash = (Get-FileHash -Path $ZipFile -Algorithm SHA256).Hash
Set-Content -Path $ShaFile -Value "$Hash  $StagingName.zip"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Portable build complete!" -ForegroundColor Cyan
Write-Host " Archive: $ZipFile" -ForegroundColor Yellow
Write-Host " SHA256:  $Hash" -ForegroundColor Yellow
Write-Host "==========================================================" -ForegroundColor Cyan
