# ArgonMusic Release & Update Pipeline Guide

## Overview

ArgonMusic features an automated, zero-touch in-app update pipeline. When a new version passes all quality gates, it is published to [`Divyaansh22312/ArgonMusic/releases`](https://github.com/Divyaansh22312/ArgonMusic/releases). Installed desktop and mobile apps check the signed [`update.json`](https://raw.githubusercontent.com/Divyaansh22312/ArgonMusic/main/dist/update.json) manifest and prompt the user to update.

---

## 1. One-Time Setup

1. **GitHub CLI Authentication**:
   ```powershell
   gh auth login
   ```
2. **Update Signing Key**:
   The Ed25519 update signing private key is kept OUTSIDE the project in:
   `$env:USERPROFILE\.argon\update_signing.key`
   The matching embedded master public key in `UpdateService` is:
   `7c91e1fad4cb6660894dd265d705e2b7fc8dd4f77517e702b49598ebc57e319f`
3. **Android Signing Keystore**:
   Kept in `%USERPROFILE%\.android\debug.keystore` (or custom keystore referenced in `key.properties`).
   **CRITICAL**: Never delete or replace the keystore. Replacing the key will cause Android package signature mismatch errors (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`) on user devices.

---

## 2. How to Run a Release

The release tool runs automatically after completing tasks when `RELEASE_MODE = auto` in `tools/release.config`.

### Manual Release Commands:
```powershell
# 1. Dry run (verifies tests, builds, checksums, and signs manifest without uploading):
powershell -ExecutionPolicy Bypass -File tools/release.ps1 -DryRun

# 2. Production release (builds, verifies, signs, publishes to GitHub, and tags repo):
powershell -ExecutionPolicy Bypass -File tools/release.ps1

# 3. Release with explicit version:
powershell -ExecutionPolicy Bypass -File tools/release.ps1 -Version "2.14.0" -BuildNumber 7

# 4. Skip build (if binaries were already built in dist/):
powershell -ExecutionPolicy Bypass -File tools/release.ps1 -SkipBuild
```

---

## 3. How to Verify a Published Release

1. **Manifest Availability**:
   Visit: `https://raw.githubusercontent.com/Divyaansh22312/ArgonMusic/main/dist/update.json`
2. **Signature & Hash Verification**:
   The in-app updater automatically downloads the manifest, computes the SHA-256 hash of the canonical JSON payload, and verifies the Ed25519 signature before presenting the update dialog.
3. **In-App Check**:
   Open ArgonMusic > Settings > Check for Updates (or wait for the automatic check on launch).

---

## 4. Backing Up Secrets & Keys (Outside Project)

Ensure these files outside `D:\ArgonMusic` are safely backed up to an encrypted drive:
- Update Signing Key: `$env:USERPROFILE\.argon\update_signing.key`
- Android Keystore: `%USERPROFILE%\.android\debug.keystore`
- GitHub Token: Stored securely in Windows Credential Manager (`gh auth status`).

---

## 5. Rollback Procedure (Bad Release)

If a published version exhibits a critical defect:

```powershell
# 1. Withdraw the bad release (marks release as pre-release / draft):
powershell -ExecutionPolicy Bypass -File tools/release.ps1 -Withdraw "v2.14.0"

# 2. Or publish a hotfix version:
# Bump version in pubspec.yaml to v2.14.1, commit, and run:
powershell -ExecutionPolicy Bypass -File tools/release.ps1 -Version "2.14.1"
```
Installed apps will immediately recognize `v2.14.1` as higher than `v2.14.0` and prompt users to update cleanly.
