# In-App Updates & Release Publishing Guide

## Overview
ArgonMusic incorporates a secure, user-consent-driven in-app update engine across Windows and Android.
Updates are **never** installed silently. The application strictly checks cryptographic Ed25519 signatures, verifies SHA-256 binary checksums, supports HTTP Range resumption, and prompts the user with release notes, download sizes, and three actionable choices:
- **"Update now"** (downloads, verifies checksums, and launches installer)
- **"Later"** (reminds again in 12 hours)
- **"Skip this version"** (suppresses automatic notifications for this release)

---

## 1. Cryptographic Key Management

ArgonMusic release manifests are signed using **Ed25519** (Edwards-curve Digital Signature Algorithm, RFC 8032).
The master public key is hardcoded into the application:
```text
7c91e1fad4cb6660894dd265d705e2b7fc8dd4f77517e702b49598ebc57e319f
```

### Generating a New Keypair (if rotating keys)
To generate a new Ed25519 keypair:
```bash
node -e "
const crypto = require('crypto');
const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
console.log('PUBLIC_KEY=' + publicKey.export({ type: 'spki', format: 'der' }).slice(-32).toString('hex'));
console.log('PRIVATE_KEY=' + privateKey.export({ type: 'pkcs8', format: 'der' }).slice(-32).toString('hex'));
"
```

### Backing Up the Ed25519 Private Key
> [!CAUTION]
> The private key must **NEVER** be committed to the Git repository or exposed publicly. Store it securely in:
> 1. An encrypted password manager (1Password, Bitwarden, KeePassXC).
> 2. An offline cold-storage USB drive (LUKS / BitLocker encrypted).
> 3. CI/CD Secret: `ARGON_UPDATE_PRIVATE_KEY`.

### Backing Up the Android Keystore
The Android APK must be signed with the same key for every release, or Android's package manager will refuse the update (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
1. Keystore location: `app/android/app/upload-keystore.jks` (or user release keystore).
2. Key alias: `upload` (or configured alias).
3. Back up the keystore file and passwords in your secure offline vault.

---

## 2. Release Build Steps

When preparing a release (e.g. `v2.13.0`):

### 1. Build Windows Binaries
```powershell
cd D:\ArgonMusic\app
flutter build windows --release

# Generate Inno Setup installer
iscc /Q /O"D:\ArgonMusic\dist" "D:\ArgonMusic\installers\windows\installer.iss"
```

### 2. Build Android Binaries
```powershell
cd D:\ArgonMusic\app
# Universal APK
flutter build apk --release

# Per-ABI split APKs
flutter build apk --split-per-abi --release

# Copy to dist/
Copy-Item "build\app\outputs\flutter-apk\app-release.apk" "D:\ArgonMusic\dist\ArgonMusic-v2.13.0-universal.apk"
Copy-Item "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "D:\ArgonMusic\dist\ArgonMusic-v2.13.0-arm64.apk"
```

---

## 3. Generating and Signing the Release Manifest

Use the release tool `tools/make_release_manifest`:

```powershell
# Set private key in environment or pass via --private-key
$env:ARGON_UPDATE_PRIVATE_KEY = "<YOUR_32_BYTE_HEX_PRIVATE_KEY>"

node tools/make_release_manifest.js `
  --dist-dir dist `
  --version 2.13.0 `
  --build-number 2 `
  --min-supported-version 2.0.0 `
  --notes "• Ultra-sharp HD artist discographies`n• Background playback service improvements`n• Bug fixes and stability enhancements" `
  --out dist/update.json
```

The tool will:
1. Scan `dist/` for `.exe`, `.zip`, and `.apk` files.
2. Compute accurate byte sizes and SHA-256 hashes.
3. Build the canonical manifest JSON.
4. Sign the manifest using Ed25519.
5. Verify the signature against the embedded public key before writing `dist/update.json`.

---

## 4. Publishing the Release

### 1. Upload Binaries to GitHub Releases
Create release `v2.13.0` on GitHub:
- Upload `ArgonMusic-Setup-x64-v2.13.0.exe`
- Upload `ArgonMusic-v2.13.0-Windows-x64-Portable.zip`
- Upload `ArgonMusic-v2.13.0-universal.apk`
- Upload `ArgonMusic-v2.13.0-arm64.apk`

### 2. Deploy Manifest to CDN
Upload `dist/update.json` to your hosted manifest URL:
- **Default CDN**: `https://argonmusic.vercel.app/update.json`
- Alternatively deploy to GitHub Pages or AWS CloudFront/S3 over HTTPS.

---

## 5. Client Verification & Rollout Behavior

1. **Deferred Background Check**:
   - 5 seconds after application startup (first interactive frame rendered), the app silently checks `update.json`.
   - Runs at most once every 12 hours.
   - If a new version is detected and not skipped, `UpdatePromptDialog` appears.
2. **Manual Check**:
   - User navigates to **Settings > About > Check for App Updates**.
   - Bypasses 12-hour throttle and prompts immediately.
3. **Download with Resume**:
   - Downloads strictly inside the app over HTTPS (following redirects up to 10 hops while keeping HTTPS-only enforcement and `Range` headers; loopback `http://127.0.0.1` permitted only for local automated tests).
   - Writes chunks to `argon_update_<version>.<ext>.part`, reports live percent, downloaded/total size, and transfer speed (B/s), supports cancelling at any time while keeping `.part` for HTTP `Range` resumption, and blocks downloads unless an Ed25519 manifest signature is valid when a manifest is supplied.
4. **Integrity Enforcement**:
   - SHA-256 hash is computed across the downloaded `.part` file and verified against the signed manifest before promoting the binary (`targetFile`).
   - Mismatches immediately delete the temporary file and abort with `UpdateVerificationException`.
5. **In-App Execution (No Automatic Browser Launches)**:
   - **Windows**: Launches the per-user Inno Setup installer (`PrivilegesRequired=lowest` / `asInvoker`) with `/SILENT /NORESTART /CLOSEAPPLICATIONS /CURRENTUSER` so it shows only a small progress window, requires zero UAC elevation, preserves user data, relaunches `argonmusic.exe` after completion, and exits the running process cleanly.
   - **Android**: Checks `canRequestPackageInstalls()` and verifies that the downloaded APK's signing certificate matches the currently installed app before calling Android's `PackageInstaller.Session` API from inside ArgonMusic (receiving session results via `UpdateInstallReceiver`). If `"Install unknown apps"` permission is missing, the dialog explains why, offers a direct button to open Android's per-app `ACTION_MANAGE_UNKNOWN_APP_SOURCES` settings page (`Allow in Settings`), informs the user that Android always presents its own final install confirmation prompt, and — only if permission is refused — reveals manual fallback options (`Copy download link` and a user-tapped `Open download page` button).
