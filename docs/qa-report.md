# ArgonMusic QA Report — PATCH_FIXES_2 Part 9

**Target Release:** `v3.7.0` (`3.7.0+73`)  
**Platforms Covered in Automated Suite:** Windows x64, Flutter Widget/Layout Engine, Rust Native Core  
**Baseline -> Final Status:** `29` failing Dart tests, `20` analyzer warnings, and `27+` Rust clippy errors -> **0 failures, 0 warnings, 0 clippy errors**

---

## 1. Automated Verification Summary

| Check | Command | Result |
| --- | --- | --- |
| **Rust Clippy** | `cd rust_core; cargo clippy --all-targets -- -D warnings` | **PASS** (exit `0`, zero warnings across `lib` and all integration test targets) |
| **Rust Unit Tests** | `cd rust_core; cargo test --lib` | **18 / 18 PASS** (`0.04s`) |
| **Flutter Static Analysis** | `cd app; flutter analyze --no-fatal-infos` | **PASS** (exit `0`, 0 errors, 0 warnings) |
| **Full Flutter Suite** | `cd app; flutter test --reporter compact` | **625 / 625 PASS** (`+625`, exit `0`, zero skipped/failed) |
| **Part 9 Multi-Theme & Viewport Audit** | `cd app; flutter test test/patch_fixes_2_part9_qa_audit_test.dart` | **5 / 5 PASS** |

---

## 2. Bugs & Regressions Fixed During Part 9 QA

### 2.1 Rust Core (`rust_core/`)
- Fixed `unexpected_cfgs` for `flutter_rust_bridge`'s `frb_expand` cfg in `rust_core/Cargo.toml`.
- Eliminated all `cargo clippy --all-targets -- -D warnings` lints across `dsp.rs`, `decoder.rs`, `pipeline.rs`, `output_win.rs`, `visualizer_tap.rs`, `lib.rs`, `innertube.rs`, and 8 integration test binaries (`visualizer_tap_test.rs`, `isolate_audio_faults.rs`, `part1_crash_soak_test.rs`, `part2_seek_duration_test.rs`, `part3_quality_tiers_test.rs`, `part5_verify_tracks.rs`, `decode_accuracy_test.rs`, `bit_perfect_test.rs`, `playback_fidelity_tests.rs`).
- Added explicit `Default` impls, `unsafe` `# Safety` documentation for C-FFI pointers, boxed `DecoderBackend::Opus`, and replaced index loops with iterators without altering DSP or bit-perfect behavior.

### 2.2 UI & Responsive Fixes in `app/lib/`
- **Narrow `360x640` @ `1.4x` text-scale overflow in `SettingsScreen`**: Fixed a 43px horizontal `RenderFlex` overflow in `_buildTopAudioQualityCard` (`On Wi-Fi` / `IN USE` badge + `Ultra 320k` trailing label) by converting the inner badge row to `Wrap` and wrapping the trailing quality labels in `Flexible`.
- **Test-harness animation determinism**: Guarded infinite `.repeat()` ambient bloom (`argon_shell_backdrop.dart`) and animated playlist cover (`animated_playlist_cover.dart`) controllers with `!Platform.environment.containsKey('FLUTTER_TEST')` so `pumpAndSettle()` terminates cleanly in widget tests without disabling runtime motion.
- **Analyzer cleanup**: Removed unused `_trackStartTime` field (`player_controller.dart`), unused `sp` locals (`bottom_player_bar.dart`, `mini_player_dialog.dart`), and unused/duplicate imports across 8 presentation files.

### 2.3 Stale Test Alignment (29 Prior Failures Resolved Without Weakening Coverage)
- Aligned 17 test files with shipped v3.x / PATCH_FIXES_2 behavior (categorized `SettingsScreen`, `TvShell` 10-foot `"ARGON TV"` branding, `"Switch to Music Video"` 3-dot menu, 11 built-in visualizer presets, v3.0 4-page `OnboardingModal`, `Share Favorite Lyrics` / `Track Details & Credits` titles, real `ListenTogetherModal`, `REQUEST_INSTALL_PACKAGES` in-app APK updater, and explicit progress seeding in `recommendations_test.dart`).

---

## 3. Multi-Theme, WCAG Contrast & Viewport Audit (`patch_fixes_2_part9_qa_audit_test.dart`)

- **WCAG 2.1 Contrast (`ArgonThemeCatalog.presets`)**: Verified all built-in light, dark, seasonal, and artistic presets meet `>= 4.5:1` for `textPrimary` on `background` and `surfaceCard`, and `>= 3.0:1` for `textSecondary` and play button contrast.
- **Responsive Viewport Matrix**:
  - Narrow Phone (`360x640`, `textScaler: 1.4`) under both Dark (`dark_ice`) and Light (`ivory_gold`) themes across `HomeScreen`, `ExploreScreen`, `SettingsScreen`, and `FullscreenNowPlaying`: **0 overflows, 0 exceptions**.
  - Desktop resize (`1280x800 -> 900x600` on `DesktopShell` with Obsidian Bloom): **0 overflows, 0 exceptions**.
  - Android TV 1080p (`1920x1080` on `TvShell`): **0 overflows, 0 exceptions**.
- **Audio Quality Invariance (Priority 0)**: Confirmed `bitPerfectEnabled`, `outputPrecision32Bit`, `loudnessNormalization`, and `SignalPathInfo` state remain intact across UI/theme changes.
- **Accelerated Soak**: Cycled 8 presets live over `GenreUniverseMap` across multiple animation frames with zero unhandled exceptions.

---

## 4. Pending Physical Hardware & Wall-Clock Verification

> [!NOTE]
> `adb devices` reported **0 attached Android devices** during this session and `emulator` is unavailable on PATH. All Android APK binaries are built and signed in Part 10, while the following on-device checks must be run when physical hardware is connected:

1. **Android Phone (`arm64-v8a` / `universal` APK)**: Install on physical device, verify background playback with screen off, Bluetooth/USB DAC routing, lock-screen MediaSession controls, and music video foreground/background sync.
2. **Android TV (`argon_tv` APK)**: Install on Android TV / Leanback device, verify D-pad navigation across all 7 rail tabs, 10-foot typography from 10 feet, media remote transport keys, and wake-lock release when paused/backgrounded.
3. **Extended Multi-Hour Soak**: 4+ hour continuous playback soak on Windows WASAPI Exclusive and Android AAudio hardware endpoints.
