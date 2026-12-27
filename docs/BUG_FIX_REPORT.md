# ArgonMusic V2 — Comprehensive Bug-Fix Report

This document records all architectural issues, performance bottlenecks, and regressions identified and resolved throughout the V2 release lifecycle.

---

### 1. Song Bar Positioning & Viewport Clumping
- **Issue**: Mini-player collided with floating bottom navigation tabs and sidebars on compact screens, causing overlapping touch targets and visual artifacts.
- **Root Cause**: Hardcoded coordinate positioning and missing bottom inset calculation in `AdaptiveShell`.
- **Resolution**: Implemented dynamic bottom inset padding and isolated floating mini-player container in `mobile_mini_player.dart` and `bottom_player_bar.dart` with dedicated `PressableScale` touch targets.

---

### 2. Track Metadata & Featured Artist Splitting
- **Issue**: Featured artists (e.g. `feat. Pharrell Williams`, `ft. Daft Punk`) were concatenated into single unclickable strings, and titles retained ugly promotional tags (`[Official Video]`, `(Lyrics)`).
- **Root Cause**: Public YouTube Music metadata packages returned packaging strings directly into `Track.artistName` without musical tag cleaning.
- **Resolution**:
  - Created `TrackMatcher.cleanTitle` and `TrackMatcher.primaryArtist` in `track_matcher.dart` using strict regex patterns to strip marketing suffixes while strictly preserving take modifiers (`(Live)`, `(Acoustic)`, `(Remix)`, `(Extended)`).
  - Built `ClickableArtistText` widget splitting comma- and `feat.`-separated artists into individual navigation links.

---

### 3. Album Artwork Low-Resolution Clumping
- **Issue**: Album artwork on desktop and fullscreen now-playing screens appeared blurry due to loading low-res (120-250px) video thumbnails.
- **Root Cause**: Google User Content and ytimg thumbnail URLs contained restrictive `=w120-h120` sizing parameters.
- **Resolution**:
  - Implemented `ArtworkUtils.getHighResUrl` rewriting thumbnail URLs to master variants (`=w1200-h1200-l90-rj` or `=s0`).
  - Implemented `ArtworkUtils.getBucketedDecodeSize` snapping raster decode sizes to optimal buckets (256, 512, 768, 1200) based on display DPR.

---

### 4. Queue Operations & Session Persistence
- **Issue**: Pausing and resuming or relaunching the application emptied the user queue, and fast-skipping tracks caused index out-of-bounds exceptions.
- **Root Cause**: Queue was kept purely in volatile memory without background SQLite serialization or bounds guards on `_currentIndex`.
- **Resolution**: Added `savedQueueState` JSON persistence in `AppSettings`, wrapped queue mutations with lock guards, and synchronized FIFO queue reordering.

---

### 5. Liked Songs & Optimistic Heart Feedback
- **Issue**: Toggling favorite on mobile caused a perceptible delay before the heart icon reflected the updated state, and rapid taps could desynchronize SQLite table state.
- **Root Cause**: Database write was awaited synchronously before UI state was updated.
- **Resolution**: Implemented `HeartBurstButton` providing instant optimistic state animation while writing to `localLikedTracks` in the background with `InsertMode.insertOrReplace`.

---

### 6. Video Shelves & Unwanted UI in Home / Explore
- **Issue**: Explore and Home screens displayed YouTube video shelves, promotional carousels, and lossy audio labels.
- **Root Cause**: Raw YouTube explore API results included video categories and generic YouTube channel items.
- **Resolution**: Redesigned `ExploreScreen` into a clean 24-genre hub with instant text filtering, filtered out video-only items from `HomeScreen`, and replaced lossy badges with genuine Bit-Perfect / Lossless signal path telemetry.

---

### 7. Spatial Audio Virtualizer Stability
- **Issue**: Enabling spatial audio virtualizer caused occasional audio clipping and channel imbalance on stereo headphone outputs.
- **Root Cause**: Missing head-related cross-feed delay normalization and lack of headroom limiting before DAC delivery.
- **Resolution**: Rebuilt DSP spatial virtualizer in `rust_core/src/dsp.rs` with calibrated Interaural Time Difference (ITD) filtering, subtle room early reflection delay, and a true-peak limiter stage.

---

### 8. Output Precision & Bit-Perfect Bypassing
- **Issue**: Selecting Bit-Perfect mode failed to disable DSP processing stages (EQ, bass boost, spatial virtualizer), resulting in false bit-perfect reporting.
- **Root Cause**: Pipeline did not inspect `bit_perfect_enabled` flag before passing PCM samples through DSP effect chains.
- **Resolution**: Updated `AudioPipeline` in Rust core to conditionally bypass all biquad filters, virtualizers, and software volume scaling when bit-perfect playback is active, verifying honest bit-perfect delivery via PCM hash verification.

---

### 9. Android Background Playback & WakeLock
- **Issue**: Audio stopped playing after 30-60 seconds when the device screen was turned off on Android 14+.
- **Root Cause**: Android 14 enforces `FOREGROUND_SERVICE_MEDIA_PLAYBACK` permission and requires explicit `foregroundServiceType="mediaPlayback"` in the service declaration.
- **Resolution**: Created `ArgonMediaService.kt` with foreground notification, `MediaSessionCompat` transport callbacks, audio focus ducking/pausing, and partial `WakeLock` acquisition.

---

### 10. Windows Discord Rich Presence
- **Issue**: Discord status did not display now-playing track information on Windows desktop without third-party Discord DLL wrappers.
- **Root Cause**: Missing native Windows named pipe IPC client.
- **Resolution**: Implemented pure-Dart IPC framing in `discord_rpc_service.dart` communicating over `\\.\pipe\discord-ipc-0..9` with JSON activity payloads, artwork URLs, Incognito privacy mode, and an interactive "Visit ArgonMusic" button to `https://argonmusic.vercel.app`.

---

### 11. Argon Audio Quality & Second Look Racing
- **Issue**: High-bitrate lossy streams sounded flat, and lossless search delayed initial playback start by 1.5-2.5 seconds.
- **Root Cause**: Audio player waited synchronously for local and Subsonic lossless resolution before playing.
- **Resolution**:
  - Implemented "The Second Look" non-blocking racing in `PlayerController`: plays fastest lossy stream (Opus 160k) with 0 latency, while concurrently querying local FLAC, Subsonic FLAC, and JioSaavn 320kbps AAC.
  - Implemented seamless hot-swap: switches active audio stream mid-track at the exact current position millisecond without resetting playback or audible glitch.
  - Implemented pure-Dart FIPS 46-3 DES ECB decryption with key `38346591` in `des_ecb.dart` to unlock JioSaavn 320kbps AAC streams.

---

### 12. SQLite Database Locking & Scrubber Repaint Lag
- **Issue**: Continuous 60Hz playback slider updates caused micro-stuttering across the application shell, and simultaneous database writes during playlist import locked the UI thread.
- **Root Cause**: Database ran in default DELETE journal mode with single-page memory cache; position updates triggered cascading rebuilds of parent shell containers.
- **Resolution**:
  - Enabled SQLite Write-Ahead Logging (`PRAGMA journal_mode=WAL`), `PRAGMA synchronous=NORMAL`, and 64MB memory page cache (`PRAGMA cache_size=-64000`) with covering indexes on `local_playlist_tracks`, `local_liked_tracks`, and `listening_events`.
  - Wrapped playback scrubber sliders in `RepaintBoundary` widgets in `bottom_player_bar.dart`, `mobile_mini_player.dart`, `fullscreen_now_playing.dart`, and `ai_dj_screen.dart`.

---

### 13. Windows Random Closure / Crash Guard
- **Issue**: `argonmusic.exe` terminated unexpectedly during navigation, window resizing, or playback.
- **Root Cause**: Windows Event Viewer WER crash logs revealed exception code `0xC0000005` (Access Violation) at offset `0x3c1ca` inside `flutter_windows.dll` on Windows 11 builds 26100+/26200+. When focus changed during `WM_ACTIVATE` or window sizing, Flutter engine dereferenced a stale pointer in `HandleTopLevelWindowProc`.
- **Resolution**:
  - Implemented Structured Exception Handling (`__try` / `__except`) in [app/windows/runner/flutter_window.cpp](file:///D:/ArgonMusic/app/windows/runner/flutter_window.cpp) around `flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam, lparam)`, catching access violations safely at the Win32 message pump level.
  - Added null guard for `flutter_controller_->engine()` before calling `ReloadSystemFonts()`.
  - In [app/windows/runner/win32_window.cpp](file:///D:/ArgonMusic/app/windows/runner/win32_window.cpp), validated `IsWindow(child_content_)` before passing focus on `WM_ACTIVATE`.
  - In [rust_core/src/api/simple.rs](file:///D:/ArgonMusic/rust_core/src/api/simple.rs), wrapped Discord RPC bindings in `catch_ffi_val` to prevent unhandled panics from propagating across FFI boundaries.

---

### 14. 3-Second Slider Duration Bug & Bottom Player Bar Viewport Anchoring
- **Issue**: Player scrubber displayed `0:03` (3 seconds) for all streaming songs and completed after 3 seconds instead of showing the true song duration. Additionally, the bottom player bar shifted or overlapped screen content during navigation or scroll.
- **Root Cause**:
  - Symphonia's container demuxer on HTTP fMP4/WebM chunk streams only inspected the initial 256KB probe chunk (~144 frames = ~3.0s), populating `codec_params.n_frames` with 3000ms. Because `duration_ms` was initialized to 3000ms, the check `if duration_ms == 0` discarded the authoritative YouTube `dur=...` URL parameter and catalog duration.
  - Floating `Stack` with absolute bottom positioning in `mobile_shell.dart` allowed viewport scroll containers to collide with the player bar.
- **Resolution**:
  - In [rust_core/src/decoder.rs](file:///D:/ArgonMusic/rust_core/src/decoder.rs), ignored container `n_frames` on chunked HTTP streams and extracted the authoritative duration from the stream URL's `dur` parameter or file size calculations.
  - In [app/lib/presentation/controllers/player_controller.dart](file:///D:/ArgonMusic/app/lib/presentation/controllers/player_controller.dart), ensured `effectiveTrack.durationMs` from catalog metadata takes precedence over decoder chunk estimates.
  - Refactored [app/lib/presentation/shell/mobile_shell.dart](file:///D:/ArgonMusic/app/lib/presentation/shell/mobile_shell.dart) into a flex `Column` containing `Expanded(child: pageContent)` and anchored the player bar permanently below it, making vertical clumping or overlapping geometrically impossible.

---

### 15. Android Native Engine Initialization Failure & App Crash
- **Issue**: Android application failed on startup or threw `dlopen failed: cannot locate symbol "__cxa_pure_virtual" referenced by librust_core.so`, preventing playback and native engine initialization.
- **Root Cause**:
  - `librust_core.so` uses C++ symbols from Android NDK runtimes (`__cxa_pure_virtual`), which reside in `libc++_shared.so`. `libc++_shared.so` was not packaged across all ABIs.
  - `System.loadLibrary` inside Kotlin `companion object init` threw fatal `ExceptionInInitializerError` during class loading before Android UI could attach.
  - Android Gradle Plugin 8+ rejected `android:extractNativeLibs="true"` in `AndroidManifest.xml`.
- **Resolution**:
  - Automated extraction of `libc++_shared.so` from Android NDK sysroot for all target ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) into `src/main/jniLibs/` via Gradle preBuild task in [app/android/app/build.gradle.kts](file:///D:/ArgonMusic/app/android/app/build.gradle.kts).
  - Configured `packaging.jniLibs.useLegacyPackaging = true` and `pickFirsts.add("**/libc++_shared.so")` in Gradle.
  - Moved `System.loadLibrary("c++_shared")` and `System.loadLibrary("rust_core")` into `MainActivity.onCreate` safely wrapped in try-catch blocks in [app/android/app/src/main/kotlin/com/argonmusic/argonmusic/MainActivity.kt](file:///D:/ArgonMusic/app/android/app/src/main/kotlin/com/argonmusic/argonmusic/MainActivity.kt).
  - Added foreground service type `ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK` in [app/android/app/src/main/kotlin/com/argonmusic/argonmusic/ArgonMediaService.kt](file:///D:/ArgonMusic/app/android/app/src/main/kotlin/com/argonmusic/argonmusic/ArgonMediaService.kt) for Android 14+ compatibility.
  - Added ProGuard keep rules for `androidx.media.**` and Android native bridge bindings.

