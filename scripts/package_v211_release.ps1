New-Item -ItemType Directory -Force -Path "dist", "dist\android", "dist\windows" | Out-Null

# Copy Windows Setup Installer
if (Test-Path "dist\windows\ArgonMusic-Setup-x64-v2.11.exe") {
    Copy-Item "dist\windows\ArgonMusic-Setup-x64-v2.11.exe" "dist\ArgonMusic-Setup-x64-v2.11.exe" -Force
}

# Copy Windows Portable Zip
if (Test-Path "dist\windows\ArgonMusic-v2.11-windows-portable.zip") {
    Copy-Item "dist\windows\ArgonMusic-v2.11-windows-portable.zip" "dist\ArgonMusic-v2.11-windows-portable.zip" -Force
}

# Copy Universal APK
if (Test-Path "app\build\app\outputs\flutter-apk\app-release.apk") {
    Copy-Item "app\build\app\outputs\flutter-apk\app-release.apk" "dist\ArgonMusic-v2.11-universal.apk" -Force
    Copy-Item "app\build\app\outputs\flutter-apk\app-release.apk" "dist\android\ArgonMusic-v2.11-universal.apk" -Force
}

# Copy Split APKs
if (Test-Path "app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk") {
    Copy-Item "app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "dist\ArgonMusic-v2.11-Android-arm64.apk" -Force
    Copy-Item "app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "dist\android\ArgonMusic-v2.11-arm64-v8a.apk" -Force
}

if (Test-Path "app\build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk") {
    Copy-Item "app\build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "dist\android\ArgonMusic-v2.11-armeabi-v7a.apk" -Force
}

if (Test-Path "app\build\app\outputs\flutter-apk\app-x86_64-release.apk") {
    Copy-Item "app\build\app\outputs\flutter-apk\app-x86_64-release.apk" "dist\android\ArgonMusic-v2.11-x86_64.apk" -Force
}

$files = @(
    "dist\windows\ArgonMusic-Setup-x64-v2.11.exe",
    "dist\windows\ArgonMusic-v2.11-windows-portable.zip",
    "dist\ArgonMusic-Setup-x64-v2.11.exe",
    "dist\ArgonMusic-v2.11-windows-portable.zip",
    "dist\ArgonMusic-v2.11-universal.apk",
    "dist\ArgonMusic-v2.11-Android-arm64.apk",
    "dist\android\ArgonMusic-v2.11-universal.apk",
    "dist\android\ArgonMusic-v2.11-arm64-v8a.apk",
    "dist\android\ArgonMusic-v2.11-armeabi-v7a.apk",
    "dist\android\ArgonMusic-v2.11-x86_64.apk"
)

Write-Host "================== DISTRIBUTION PACKAGES (v2.11) =================="
foreach ($f in $files) {
    if (Test-Path $f) {
        $item = Get-Item $f
        $hash = (Get-FileHash -Algorithm SHA256 $f).Hash
        $sizeMb = [math]::Round($item.Length / 1MB, 2)
        Write-Output "$($item.Name) | Size: $($sizeMb) MB ($($item.Length) bytes) | SHA256: $hash"
    } else {
        Write-Output "MISSING: $f"
    }
}
