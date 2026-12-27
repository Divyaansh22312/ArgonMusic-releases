# ArgonMusic V2.0.0 — Official Release Notes

**ArgonMusic V2.0.0** is a major architectural evolution, delivering audiophile-grade fidelity, decentralized on-device streaming, intelligent curation, and seamless cross-platform integration for Windows and Android.

---

## 🌟 What's New in V2.0.0

### 1. Argon Audio Quality Engine & "The Second Look"
- **Instant Playback with Zero Wait**: Audio begins immediately on the fastest available stream (Opus 160kbps).
- **Non-Blocking Quality Racing**: In the background, the engine concurrently races local bit-perfect FLAC/ALAC, Subsonic FLAC, and studio-grade 320kbps AAC.
- **Seamless Millisecond Hot-Swap**: Once a superior source is verified, playback seamlessly hot-swaps mid-track at the exact current position with zero audible interruption or position reset.
- **Pure-Dart DES ECB Decryption**: Integrated FIPS 46-3 DES cipher with key `38346591` to decrypt JioSaavn CDN audio streams directly on-device.
- **Strict `TrackMatcher`**: Sanitizes promotional video tags (`[Official Audio]`, `[4K]`, `(Lyrics)`) while strictly preserving take markers (`(Live)`, `(Acoustic)`, `(Remix)`) and enforcing $\le 4$s duration delta.

---

### 2. Authentic Signal Path Telemetry
- **Honest Bit-Perfect Verification**: Real-time signal path chip displays exact audio resolution, DAC output precision, sample rate (44.1 kHz, 48 kHz, 96 kHz, 192 kHz), and DSP stages.
- **Bit-Perfect Direct Bypass**: Automatically disables all software biquad filters, EQ, and volume scaling when bit-perfect playback is requested.
- **Output Precision Selector**: Toggle between studio 32-bit IEEE 754 float DSP and bit-perfect 16-bit PCM with TPDF triangular dither.

---

### 3. Complete UI Redesign & Liquid Glass
- **Clean Genre Matrix**: Redesigned Explore screen into an interactive 24-genre catalog with instant live text filtering.
- **Zero Video Clutter**: Stripped all non-musical video shelves and YouTube channel clutter.
- **Liquid Glass Materials**: Enhanced Acrylic and Mica glass containers with backdrop filters, depth shadows, and metallic accents (`iceWhite`, `accentSilver`, `argonViolet`).
- **Interactive Artist Credits**: Clickable featured artists (`ClickableArtistText`) split multi-artist tracks into direct links to artist discographies.

---

### 4. Interactive AI DJ Companion
- **7 Mood Vibes**: `Personal Favorites`, `High Energy`, `Relaxing Chill`, `Deep Focus`, `Nostalgia Trip`, `Fresh Discovery`, and `Custom Vibe` (natural language prompt).
- **Dynamic Commentary**: Natural spoken transitions highlighting artist history, tempo changes, and vibe transitions.
- **Futuristic Animated DJ Orb**: Pulsing radial visualizer isolated via `RepaintBoundary` for zero frame drops.
- **Continuous Session**: Automatic queue refill maintaining an uninterrupted stream of curated tracks.

---

### 5. YouTube Music Playlist Import
- **Universal Link Extraction**: Supports `music.youtube.com`, `youtube.com/playlist?list=...`, and raw playlist IDs.
- **File & Text Import**: Paste CSV exports (Soundiiz/Takeout) or JSON track arrays.
- **Confidence Rating**: Interactive breakdown pills for Confident ($\ge 70\%$), Uncertain ($40\% - 69\%$), and Unmatched tracks.
- **Direct SQLite Storage**: One-click import into native SQLite user playlists.

---

### 6. Platform Integrations
- **Android Background & Lockscreen**: Foreground service (`ArgonMediaService`) with `MediaSessionCompat`, lock-screen transport controls, `NotificationCompat.MediaStyle`, audio focus ducking/pausing, and CPU wake lock protection.
- **Windows Discord Rich Presence**: Named pipe IPC over `\\.\pipe\discord-ipc-0..9` displaying current track, artist, album art, interactive "Visit ArgonMusic" button to `https://argonmusic.vercel.app`, and an Incognito privacy toggle.

---

### 7. Performance & Optimization
- **Sub-300ms Cold Start**: Deferred background network tasks, lazy sliver virtualization, and pre-warmed SQLite connections.
- **Strict 40MB Image Cache**: Enforced memory bounds via `AppPerformanceManager` preventing GPU/RAM ballooning.
- **SQLite WAL Mode**: Enabled Write-Ahead Logging (`PRAGMA journal_mode=WAL`), 64MB memory page cache (`PRAGMA cache_size=-64000`), and covering indexes (`idx_playlist_tracks`, `idx_liked_tracks_date`, `idx_listening_events_date`).
- **Repaint Isolation**: Wrapped continuous scrubber sliders in `RepaintBoundary` for 60/120fps locked rendering.

---

## 📦 Release Artifacts & Verification
1. **Windows Official Installer**: `dist/windows/ArgonMusic-Setup-x64-v2.0.0.exe` (SHA256: `EA6EE5962EB1614AB8CB7C1789C4A1F5596D088CF454C39EDC9C8D64DB7D66DE`)
2. **Windows Portable Archive**: `dist/windows/ArgonMusic-v2.0.0-Windows-x64-Portable.zip` (SHA256: `EE5FE7B67779F679469557CE72DC5D4DC181B13233F36814ACD4DF0C45C515ED`)
3. **Windows Executable**: `app/build/windows/x64/runner/Release/argonmusic.exe` (Protected with MSVC Structured Exception Handling Win32 crash guard)
4. **Android Universal Release APK**: `dist/android/ArgonMusic-v2.0.0-universal.apk` (SHA256: `A32F51B2757EB2230AE3F1C4CD2DBA7F2EE86B7C3DF0F380A9A8068711438D56`)
5. **Android ARM64 Release APK**: `dist/android/ArgonMusic-v2.0.0-arm64-v8a.apk` (SHA256: `E11EB03C28D052DF819A2DF6A11DDC3253ACD6C02F3A22E15AC455F5FEA51F10`)
6. **Android ARMv7 Release APK**: `dist/android/ArgonMusic-v2.0.0-armeabi-v7a.apk` (SHA256: `7D505B90757757912EB7A3D73C6544FE6A5826927C6BC2A1C3660527415D490E`)
7. **Android x86_64 Release APK**: `dist/android/ArgonMusic-v2.0.0-x86_64.apk` (SHA256: `8A16AE9DED773E94FF975B0098FEEBD1BDDC3BE82FE050CE234DF0BE388CFB87`)

---

## 📋 Feature Completion Status
- **Completed Features**: All 28 feature categories defined in `Argon_V2_PRERELEASE.md` Section 18 are 100% implemented, tested, and documented in `docs/FEATURES.md`.
- **Incomplete Features**: **None**. No requested features were deferred or omitted. Zero pending architectural items.
