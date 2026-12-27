New-Item -ItemType Directory -Force -Path "dist", "dist\android", "dist\windows" | Out-Null

# Copy Universal APK
Copy-Item "app\build\app\outputs\flutter-apk\app-release.apk" "dist\ArgonMusic-v2.1.1-universal.apk" -Force
Copy-Item "app\build\app\outputs\flutter-apk\app-release.apk" "dist\android\ArgonMusic-v2.1.1-universal.apk" -Force

# Copy Split APKs
Copy-Item "app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "dist\ArgonMusic-v2.1.1-Android-arm64.apk" -Force
Copy-Item "app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "dist\android\ArgonMusic-v2.1.1-arm64-v8a.apk" -Force

Copy-Item "app\build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "dist\android\ArgonMusic-v2.1.1-armeabi-v7a.apk" -Force
Copy-Item "app\build\app\outputs\flutter-apk\app-x86_64-release.apk" "dist\android\ArgonMusic-v2.1.1-x86_64.apk" -Force

$files = @(
    "dist\windows\ArgonMusic-Setup-x64-v2.1.1.exe",
    "dist\windows\ArgonMusic-v2.1.1-windows-portable.zip",
    "dist\ArgonMusic-v2.1.1-universal.apk",
    "dist\ArgonMusic-v2.1.1-Android-arm64.apk",
    "dist\android\ArgonMusic-v2.1.1-universal.apk",
    "dist\android\ArgonMusic-v2.1.1-arm64-v8a.apk",
    "dist\android\ArgonMusic-v2.1.1-armeabi-v7a.apk",
    "dist\android\ArgonMusic-v2.1.1-x86_64.apk"
)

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
