<#
.SYNOPSIS
  Packages ArgonMusic Windows Release into a Microsoft Store-ready MSIX package.
.DESCRIPTION
  Bundles the Flutter Windows Release build, Rust audio core (rust_core.dll),
  generated Store logo assets, and AppxManifest.xml into an .msix package using
  Windows SDK makeappx.exe.

  Microsoft Store automatically re-signs uploaded .msix packages with Microsoft's
  trusted root certificate at $0 cost for individual developers (eliminating
  Windows Defender SmartScreen warnings universally).
.PARAMETER Version
  Package version (3-part or 4-part, e.g. 3.2.6 or 3.2.6.0). Defaults to app/pubspec.yaml.
.PARAMETER PackageName
  Partner Center Identity Name (e.g. 12345YourName.ArgonMusic).
.PARAMETER Publisher
  Partner Center Identity Publisher CN (e.g. CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX).
.PARAMETER PublisherDisplayName
  Human-readable publisher name shown in Windows / Store.
.EXAMPLE
  .\packaging\windows\build_msix.ps1
.EXAMPLE
  .\packaging\windows\build_msix.ps1 -PackageName "12345Divyaansh.ArgonMusic" -Publisher "CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX"
#>

[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$PackageName = "Divyaansh22312.ArgonMusic",
    [string]$Publisher = "CN=00000000-0000-0000-0000-000000000000",
    [string]$PublisherDisplayName = "ArgonMusic Project"
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path "$ScriptDir\..\.."
$ReleaseDir = "$RootDir\app\build\windows\x64\runner\Release"
$DistDir = "$RootDir\dist\windows"
$LogoSource = "$RootDir\app\assets\images\logo.png"

# 1. Resolve version from pubspec.yaml if not specified
if ([string]::IsNullOrWhiteSpace($Version)) {
    $PubspecFile = "$RootDir\app\pubspec.yaml"
    if (Test-Path $PubspecFile) {
        $PubspecContent = Get-Content $PubspecFile -Raw
        if ($PubspecContent -match 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)') {
            $Version = $matches[1]
        }
    }
}
if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = "3.2.6"
}

$VersionParts = $Version.Split('.')
if ($VersionParts.Count -eq 3) {
    $MsixVersion = "$Version.0"
} elseif ($VersionParts.Count -eq 4) {
    $MsixVersion = $Version
} else {
    Write-Error "Invalid version '$Version'. Expected MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH.REVISION."
}

# 2. Verify release build and logo exist
if (-not (Test-Path "$ReleaseDir\argonmusic.exe")) {
    Write-Error "Release executable not found at $ReleaseDir\argonmusic.exe. Run 'flutter build windows --release' first."
}
if (-not (Test-Path $LogoSource)) {
    Write-Error "Logo image not found at $LogoSource."
}

# 3. Locate Windows SDK makeappx.exe
$MakeAppx = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makeappx.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending |
    Select-Object -First 1 -ExpandProperty FullName
if (-not $MakeAppx) {
    $MakeAppx = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\App Certification Kit\makeappx.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $MakeAppx) {
    Write-Error "makeappx.exe not found. Install the Windows 10/11 SDK."
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Building ArgonMusic MSIX Package (v$MsixVersion)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "Using makeappx: $MakeAppx" -ForegroundColor Gray

# 4. Prepare staging directory
if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
}
$StagingDir = "$DistDir\msix_staging_v$Version"
$AssetsDir = "$StagingDir\Assets"
$MsixOutput = "$DistDir\ArgonMusic-v$Version-x64.msix"
$ShaOutput = "$MsixOutput.sha256"

if (Test-Path $StagingDir) {
    Remove-Item -Recurse -Force $StagingDir
}
New-Item -ItemType Directory -Force -Path $AssetsDir | Out-Null

# 5. Copy release application files (excluding runtime WebView2 cache and logs)
Write-Host "Copying release binaries and Flutter assets..." -ForegroundColor Green
Get-ChildItem -Path $ReleaseDir | Where-Object { $_.Name -notin @("webview_window_WebView2", "logs") } | ForEach-Object {
    Copy-Item $_.FullName -Destination $StagingDir -Recurse -Force
}

# 6. Generate MSIX visual assets from logo.png
Write-Host "Generating MSIX visual tile assets..." -ForegroundColor Green
Add-Type -AssemblyName System.Drawing

function New-ResizedTile {
    param(
        [string]$SourcePath,
        [string]$OutPath,
        [int]$Width,
        [int]$Height
    )
    $src = [System.Drawing.Image]::FromFile($SourcePath)
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gfx.Clear([System.Drawing.Color]::Transparent)
        $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $gfx.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $gfx.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        $pad = [int]([Math]::Round([Math]::Min($Width, $Height) * 0.10))
        $targetSize = [Math]::Min($Width, $Height) - (2 * $pad)
        $x = [int](($Width - $targetSize) / 2)
        $y = [int](($Height - $targetSize) / 2)
        $gfx.DrawImage($src, $x, $y, $targetSize, $targetSize)
        $bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $gfx.Dispose()
        $bmp.Dispose()
        $src.Dispose()
    }
}

New-ResizedTile -SourcePath $LogoSource -OutPath "$AssetsDir\StoreLogo.png" -Width 50 -Height 50
New-ResizedTile -SourcePath $LogoSource -OutPath "$AssetsDir\Square44x44Logo.png" -Width 44 -Height 44
New-ResizedTile -SourcePath $LogoSource -OutPath "$AssetsDir\Square150x150Logo.png" -Width 150 -Height 150
New-ResizedTile -SourcePath $LogoSource -OutPath "$AssetsDir\Wide310x150Logo.png" -Width 310 -Height 150

# 7. Write AppxManifest.xml
$EscapedPackageName = [System.Security.SecurityElement]::Escape($PackageName)
$EscapedPublisher = [System.Security.SecurityElement]::Escape($Publisher)
$EscapedPublisherDisplay = [System.Security.SecurityElement]::Escape($PublisherDisplayName)

$ManifestXml = @"
<?xml version="1.0" encoding="utf-8"?>
<Package
  xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
  xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
  xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
  IgnorableNamespaces="uap rescap">

  <Identity
    Name="$EscapedPackageName"
    Publisher="$EscapedPublisher"
    Version="$MsixVersion"
    ProcessorArchitecture="x64" />

  <Properties>
    <DisplayName>ArgonMusic</DisplayName>
    <PublisherDisplayName>$EscapedPublisherDisplay</PublisherDisplayName>
    <Logo>Assets\StoreLogo.png</Logo>
  </Properties>

  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.26100.0" />
  </Dependencies>

  <Resources>
    <Resource Language="en-us" />
  </Resources>

  <Applications>
    <Application
      Id="ArgonMusic"
      Executable="argonmusic.exe"
      EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements
        DisplayName="ArgonMusic"
        Square150x150Logo="Assets\Square150x150Logo.png"
        Square44x44Logo="Assets\Square44x44Logo.png"
        Description="ArgonMusic — Bit-Perfect Lossless Music Player"
        BackgroundColor="#09090F">
        <uap:DefaultTile Wide310x150Logo="Assets\Wide310x150Logo.png" />
      </uap:VisualElements>
      <Extensions>
        <uap:Extension Category="windows.fileTypeAssociation">
          <uap:FileTypeAssociation Name="argonmusicaudio">
            <uap:DisplayName>ArgonMusic Audio File</uap:DisplayName>
            <uap:SupportedFileTypes>
              <uap:FileType>.flac</uap:FileType>
              <uap:FileType>.wav</uap:FileType>
              <uap:FileType>.alac</uap:FileType>
              <uap:FileType>.mp3</uap:FileType>
              <uap:FileType>.m4a</uap:FileType>
              <uap:FileType>.ogg</uap:FileType>
              <uap:FileType>.opus</uap:FileType>
              <uap:FileType>.aac</uap:FileType>
            </uap:SupportedFileTypes>
          </uap:FileTypeAssociation>
        </uap:Extension>
      </Extensions>
    </Application>
  </Applications>

  <Capabilities>
    <Capability Name="internetClient" />
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
"@

Set-Content -Path "$StagingDir\AppxManifest.xml" -Value $ManifestXml -Encoding UTF8

# 8. Package into MSIX
if (Test-Path $MsixOutput) {
    Remove-Item -Force $MsixOutput
}
Write-Host "Running makeappx pack..." -ForegroundColor Green
& $MakeAppx pack /o /d $StagingDir /p $MsixOutput
if ($LASTEXITCODE -ne 0) {
    Write-Error "makeappx pack failed with exit code $LASTEXITCODE."
}

# Clean up staging folder after successful pack
Remove-Item -Recurse -Force $StagingDir -ErrorAction SilentlyContinue

# 9. Generate SHA-256 Checksum
$Hash = (Get-FileHash -Path $MsixOutput -Algorithm SHA256).Hash
$MsixFileName = Split-Path $MsixOutput -Leaf
Set-Content -Path $ShaOutput -Value "$Hash  $MsixFileName"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " MSIX build complete!" -ForegroundColor Green
Write-Host " Package: $MsixOutput" -ForegroundColor Yellow
Write-Host " SHA256:  $Hash" -ForegroundColor Yellow
if ($Publisher -eq "CN=00000000-0000-0000-0000-000000000000") {
    Write-Host " NOTE: Using placeholder Publisher CN. Before uploading to Microsoft Partner Center," -ForegroundColor Yellow
    Write-Host "       re-run with -PackageName and -Publisher from Partner Center -> Product Identity." -ForegroundColor Yellow
}
Write-Host "==========================================================" -ForegroundColor Cyan
