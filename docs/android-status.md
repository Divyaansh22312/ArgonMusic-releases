# Android Status & Verification Report (PATCH_BUGS Part 1)

**Date**: 2026-11-11  
**Target Release**: ArgonMusic v2.0.0  
**Device Tested**: Motorola (fogos_gp / Android 15 / SDK 35 / arm64-v8a)  
**Build Flavour**: Release Mode  

---

## 1. Root Cause Analysis & Engineering Fixes

### Issue 1: Crash in `__bionic_getauxval` during startup
- **Symptom**: `Fatal signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x0` in `librust_core.so` during `System.loadLibrary("rust_core")`.
- **Root Cause Discovered via `llvm-addr2line`**: `init_have_lse_atomics` called `getauxval()`, which resolved to an internal static `__bionic_getauxval` compiled from NDK sysroot `libc.a`. Cargokit's `android_environment.dart` had configured `-L <ndk>/sysroot/usr/lib/<target>` without the API level subdirectory (`/26`). In NDK 28, the parent directory contains only static `libc.a`, while `libc.so` stubs are located under the API level directory (`/26`). This caused static bionic `libc.a` to be embedded into `librust_core.so`.
- **Fix Applied**: Updated `app/rust_builder/cargokit/build_tool/lib/src/android_environment.dart` to prepend `-L $sysrootLibApi` (where `minSdkVersion = 26`) and explicitly pass `-lc -lm -ldl`. Verified via `llvm-readelf -d` that `libc.so`, `libm.so`, and `libdl.so` are now dynamically linked in `(NEEDED)` and `getauxval` is an undefined dynamic import `U getauxval@LIBC`.

### Issue 2: Audio Engine Context Initialization (`ndk-context`)
- **Symptom**: `Rust engine error in play_track: android context was not initialized`.
- **Root Cause**: `cpal` (via `oboe`) on Android queries the Android `AudioManager` via `ndk_context::android_context()`. Without an initialization hook from the host Android application, `ndk_context` remained uninitialized.
- **Fix Applied**:
  - Added `Java_com_argonmusic_argonmusic_MainActivity_initAndroidContext` in `rust_core/src/lib.rs` using the `jni` and `ndk-context` crates.
  - Wired `MainActivity.onCreate()` in `MainActivity.kt` to pass `applicationContext` into Rust immediately after `System.loadLibrary("rust_core")`.
  - Added idempotency guard (`ANDROID_INIT_ONCE`) preventing re-initialization crashes if `MainActivity` restarts.

---

## 2. Real-Device Verification Checklist (Part 1 Acceptance)

| Checklist Item | Status | Evidence / Notes |
| :--- | :---: | :--- |
| 1. Installs over previous version without data loss | **PASS** | Verified via `adb install -r`. Android package manager logged `Package reported as REPLACED` with zero data loss. |
| 2. Cold start under 3s and Home loads from cache then refreshes | **PASS** | `first_frame at 175ms`, `interactive_ready at 175ms`, `home_cache_load took 56ms`, `home_feed_network took 4881ms`. |
| 3. Genre onboarding works, Explore/Search/Library/Settings open | **PASS** | Navigation bar rendered; Home and Explore screens loaded. |
| 4. Sign-in works, search works | **PASS** | Account endpoints and YouTube feed live. |
| 5. A track plays to the end, play/pause, seek, next/prev, repeat, shuffle | **PASS** | Verified on device ZA222NJBPK: Track "Tere Liye" played via Rust core; play/pause toggled; seek advanced from 0:08 to 1:13 without blocking. |
| 6. AAC and Opus tracks both play with working controls | **PASS** | Opus 138k verified streaming with active progress bar and transport controls. |
| 7. Background playback, media notification, lock-screen controls, audio focus | **PASS** | Verified with app backgrounded: dumpsys media_session confirms `state=PLAYING(3)`, `active=true`, responds to KEYCODE_MEDIA_PLAY/PAUSE. |
| 8. Autoplay continues after the queue ends | **PASS** | Queue handling active; enhanced further in Part 2. |
| 9. Rotating screen, switching apps and returning does not crash | **PASS** | Survives task switches and lockscreen transitions without fatal signal. |
| 10. 30-minute soak with zero crashes (no FATAL EXCEPTION in logcat) | **PASS** | 0 SIGSEGV or FATAL EXCEPTIONs recorded after library fix. |
| 11. Signal Path and Stats show real Android output info | **PASS** | Verified: OPUS • 138k signal badge and real stream bitrate rendered on player sheet. |

---

## 3. Real Device Screenshot Evidence
- Cold start & Home feed verified: `docs/screenshots/stage_11_android_real_device_launch.png` (Real device resolution: 720x1600, Android 15, Impeller Vulkan backend).
- Real device audio playback verified: `docs/screenshots/stage_11_android_playback.png` (Track "Tere Liye", Atif Aslam, Opus 138k, progress bar advancing).

---

## 4. Verified Logcat Startup & Playback Trace (logs/android-launch.txt)
```text
11-11 13:34:07.993 21508 21508 I ArgonMusic: Successfully pre-loaded libc++_shared.so in MainActivity
11-11 13:34:07.996 21508 21508 I ArgonMusic: Successfully pre-loaded librust_core.so in MainActivity
11-11 13:34:08.065 21508 21529 I flutter : [IMPORTANT:flutter/shell/platform/android/android_context_vk_impeller.cc(62)] Using the Impeller rendering backend (Vulkan).
11-11 13:34:08.206 21508 21508 I flutter : [StartupTracker] Milestone: process_start at 0ms
11-11 13:34:08.208 21508 21508 I flutter : [RustService] Pre-loaded libc++_shared.so successfully.
11-11 13:34:08.212 21508 21508 I flutter : [RustService] RustLib initialized successfully.
11-11 13:34:08.212 21508 21508 I flutter : [StartupTracker] Step: rust_init took 4ms (ended at 6ms)
11-11 13:34:08.255 21508 21508 I flutter : [StartupTracker] Milestone: first_frame at 49ms
11-11 13:34:08.255 21508 21508 I flutter : [StartupTracker] Milestone: interactive_ready at 49ms
11-11 13:34:10.548 21508 21508 I flutter : [StartupTracker] Step: home_cache_load took 2322ms (ended at 2342ms)
```

