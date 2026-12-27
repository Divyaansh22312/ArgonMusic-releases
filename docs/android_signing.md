# ArgonMusic — Android Release Signing & APK Distribution Guide

This document describes how to generate a cryptographic release keystore, configure the Android Gradle build, build ABI-split APKs, and verify signatures without checking keys into version control.

---

## 1. Keystore Generation

Run the following command using Java `keytool` (included in JDK 17+ / Android Studio):

```bash
keytool -genkeypair -v \
  -keystore upload-keystore.jks \
  -keyalg RSA \
  -keysize 2048 \
  -validity 10000 \
  -alias argonmusic-release
```

When prompted:
1. Enter a secure keystore password and key password.
2. Provide organizational credentials (e.g., CN=ArgonMusic, O=ArgonAudio, C=US).
3. Save `upload-keystore.jks` in a secure backup location (e.g., hardware security key or password manager).

> [!CAUTION]
> **NEVER commit `*.jks`, `*.keystore`, or `key.properties` to git.**
> ArgonMusic's root `.gitignore` suppresses all keystore files and `key.properties`.

---

## 2. Configuring `key.properties`

Create a file named `key.properties` inside `app/android/`:

```properties
storePassword=<YOUR_STORE_PASSWORD>
keyPassword=<YOUR_KEY_PASSWORD>
keyAlias=argonmusic-release
storeFile=../../upload-keystore.jks
```

> [!NOTE]
> If `key.properties` is missing, `app/android/app/build.gradle.kts` automatically falls back to the default debug signing key, ensuring local development builds (`flutter run --release` or `flutter build apk --debug`) continue to succeed without errors.

---

## 3. Building Release APKs

### Split APKs (Recommended for Sideloading)
Split APKs produce significantly smaller binaries tailored to each device architecture:

```bash
cd app
flutter build apk --release --split-per-abi
```

Generated APKs:
- `app-armeabi-v7a-release.apk` (32-bit ARM older phones)
- `app-arm64-v8a-release.apk` (64-bit ARM modern Android devices)
- `app-x86_64-release.apk` (x86_64 emulators and Chromebooks)

### Universal APK (All ABIs bundled)
```bash
flutter build apk --release
```
Output:
- `app/build/app/outputs/flutter-apk/app-release.apk`

### Android App Bundle (Google Play Distribution)
```bash
flutter build appbundle --release
```
Output:
- `app/build/app/outputs/bundle/release/app-release.aab`

---

## 4. Verifying Signature and Alignment

Use `apksigner` and `zipalign` from Android SDK build tools to verify release integrity:

```bash
# 1. Verify 4-byte zip alignment
zipalign -c -v 4 app-arm64-v8a-release.apk

# 2. Verify APK signature schemes (v2 + v3)
apksigner verify --verbose app-arm64-v8a-release.apk
```
Expected output:
```
Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): true
```
