# ArgonMusic System Architecture

> **Document Version**: 1.0.0
> **Application Package**: `com.argonmusic.app`
> **Target Platforms**: Windows Desktop (x64) and Android APK (ARM64 / ARMv7 / x86_64)

---

## 1. System Overview

ArgonMusic is a cross-platform music player that combines a Spotify-like liquid glass dark UX with a bit-perfect lossless audio path, synced word-level lyrics, intelligent sleep timer fade-outs, and local-first AI music recommendations.

```
┌──────────────────────────────────────────────────────────────┐
│                    ArgonMusic Flutter UI                     │
│  (True-Black OLED • Liquid Glass Tokens • Spotify Shell)     │
└──────────────┬───────────────────────────────┬───────────────┘
               │ (Riverpod & Drift SQLite)     │ (flutter_rust_bridge)
               ▼                               ▼
    ┌────────────────────┐          ┌───────────────────────┐
    │  Unified Provider  │          │   Rust Audio Core     │
    │     Interface      │          │   (symphonia/rubato)  │
    └────┬─────┬─────┬───┘          └───────────┬───────────┘
         │     │     │                          │
   ┌─────┘     │     └─────┐            ┌───────┴───────┐
   ▼           ▼           ▼            ▼               ▼
Local      Subsonic     Native Rust WASAPI Excl.   Oboe / AAudio
Library    (Lossless)   InnerTube   (Windows DAC)  (Android DAC)
Files      Streaming    Client
```

---

## 2. Core Subsystems

### 2.1 Presentation & UI Layer (Flutter)
- **Design Tokens**: True-black (`#000000`), Argon violet (`#9D4EDD`), Argon cyan (`#00F5D4`).
- **Glass Container**: Real-time Gaussian backdrop blur (`sigma: 20–40`), 1px translucent inner highlight border, specular light gradients.
- **Adaptive Shell**:
  - **Desktop (Windows)**: 3-pane resizable layout (Sidebar, Center feed/tracklist, Now Playing & Signal Path right sidebar), system tray integration, mini-player window, global keyboard media shortcuts.
  - **Mobile (Android)**: Floating bottom pill navigation, draggable velocity-aware mini-player with shared-element hero transition to full player.

### 2.2 Audio Core (Rust `rust_core`)
- Integrated via `flutter_rust_bridge` (v2) and Cargokit.
- **Decoding Engine**: `symphonia` for bit-perfect decoding of FLAC, ALAC, WAV, MP3, AAC, OGG, and OPUS.
- **Windows Audio Path**: WASAPI Exclusive mode (event-driven) supporting per-track sample rate and bit-depth hardware switching.
- **Android Audio Path**: Oboe / AAudio exclusive mode with direct USB DAC output and background audio playback via `audio_service`.
- **Bit-Perfect Mode**: Bypasses all software resampling, dithering, software volume, EQ, and normalization.
- **Signal Path Inspector**: Provides live introspection of every stage between the file container and the output audio DAC.

### 2.3 Music Providers Subsystem
The application defines a unified `MusicProvider` interface:
1. `LocalLibraryProvider`: Scans local storage directories, parses audio metadata (tags, covers), supports hi-res formats.
2. `SubsonicProvider`: Connects to self-hosted music servers (Navidrome, Jellyfin). Requests `format=raw` for bit-perfect uncompressed streaming.
3. `YouTubeMusicProvider`: Native in-process InnerTube client via Rust FFI (`rust_core`). Resolves unthrottled VisionOS/iOS direct streams, decodes WebM/Opus and AAC, and streams via chunked HTTP range requests. No local server or Python sidecar.

### 2.4 Persistence & Local AI
- **Database**: Drift / SQLite storing tracks, playlists, playback history, play completion rates, skip timestamps, and like signals.
- **Local Recommender**: On-device candidate generation, item embeddings, and lightweight ranking model prioritizing user privacy without external telemetry.
