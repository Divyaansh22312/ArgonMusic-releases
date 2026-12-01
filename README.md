<div align="center">

<img src="docs/showcase/hero_banner.png" alt="ArgonMusic — Pure sound, zero ads. Built for Windows & Android." width="100%" />

<br />

# ArgonMusic

**A fast, distraction-free, ad-free music player for Windows & Android — powered by a custom Rust audio engine.**

[![Latest Release](https://img.shields.io/github/v/release/Divyaansh22312/ArgonMusic-releases?label=Latest%20Release&color=a855f7&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Version](https://img.shields.io/badge/Version-v3.5.0-36C98A?style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%7C%20Android%20TV-1e293b?style=for-the-badge)](#downloads--installation)
[![Engine](https://img.shields.io/badge/Audio%20Core-Rust%20Bit--Perfect-059669?style=for-the-badge)](#audiophile-rust-audio-engine)
[![Privacy](https://img.shields.io/badge/Ads%20%26%20Tracking-Zero-0f172a?style=for-the-badge)](#about-argonmusic)
[![Website](https://img.shields.io/badge/Website-argonmusic.vercel.app-6366f1?style=for-the-badge)](https://argonmusic.vercel.app)

[About](#about-argonmusic) •
[Screenshots](#screenshots) •
[Features](#key-features) •
[Downloads](#downloads--installation) •
[Support](#support--links)

</div>

---

## About ArgonMusic

**ArgonMusic** is built for people who care deeply about how their music **sounds**, **looks**, and **feels**. Instead of wrapping a heavy web player in ads and trackers, ArgonMusic pairs a responsive **Flutter** interface with an in-process **native Rust audio DSP engine** (`Symphonia` + `Rubato` + `WASAPI Exclusive` / `AAudio`).

Whether you are streaming online, syncing your self-hosted **Subsonic / Navidrome** server, or listening to local **24-bit FLAC / ALAC / WAV** libraries, ArgonMusic connects directly from your device with **zero middleman servers, zero ads, and zero telemetry**.

| Pillar | What It Means for You |
| :--- | :--- |
| **Pure Sound First** | Native Rust pipeline with Bit-Perfect WASAPI Exclusive / AAudio output, 32-bit float DSP, and live Signal Path inspection |
| **Zero Ads, Zero Tracking** | 100% free with no ads, no analytics telemetry, and on-device listening history |
| **Stream + Local + Offline** | Online catalog streaming, local lossless playback, Subsonic/Navidrome support, and offline downloads with embedded art & tags |
| **Windows & Android Native** | Tailored desktop split-screen & floating desktop widgets on Windows; foreground media session, Car Mode & home widgets on Android |
| **Verified Releases** | Every update manifest is cryptographically signed with **Ed25519** and verified with **SHA-256** checksums |

---

## Screenshots

<p align="center">
  <img src="docs/showcase/ss1_bit_perfect_no_ads.png" alt="Free and zero ads — Bit-Perfect Rust Audio Engine" width="24%" />
  <img src="docs/showcase/ss2_ai_mixes_discovery.png" alt="AI Mixes and HumSearch" width="24%" />
  <img src="docs/showcase/ss3_lyrics_video_story.png" alt="Word-Synced Lyrics, 1080p Music Videos and Story Studio" width="24%" />
  <img src="docs/showcase/ss4_themes_audio_lab.png" alt="Signature Themes and Argon Audio Lab" width="24%" />
</p>

---

## Key Features

### Audiophile Rust Audio Engine
- **Bit-Perfect Hardware Output**: Bypasses OS kernel mixers via **WASAPI Exclusive** (Windows) and **AAudio** low-latency paths (Android), verified in real time by the **Audio Signal Path** inspector.
- **32-Bit Float & TPDF Dither**: IEEE 754 floating-point internal DSP with optional 16-bit TPDF triangular dither and **Rubato** 256-tap sinc resampling.
- **Parametric EQ & AutoEQ**: 7-band parametric biquad equalizer (`60 Hz` – `15 kHz`) with genre presets, AutoEQ headphone profiles, and automatic bypass when Bit-Perfect mode is enabled.
- **3D Spatial Audio**: Binaural crossfeed delay network, room reflection modeling, and headphone virtualizer.
- **Gapless, Crossfade & Normalization**: Sample-accurate gapless playback, album-aware crossfade (0–12s), skip silence, and **EBU R128** loudness normalization.
- **Argon Audio Lab** *(Only for Professionals)*: Signal-chain node editor, live FFT spectrum & buffer/Xrun telemetry, custom WAV room convolution IR loader, blind **ABX** testing, and shareable JSON presets.

### Stream, Offline & Local Lossless
- **Multi-Source Playback**: Play local lossless files (`FLAC`, `ALAC`, `WAV`, `DSD`, `Opus`, `MP3`), connect **Subsonic / Navidrome** servers, or stream online directly.
- **Offline Downloads**: Download tracks with embedded cover art and metadata tags, smart cache limits, and Wi-Fi-only safeguards.
- **Playlist Import & Splitter**: Import playlists from links, CSV, or JSON with fuzzy track matching, and split oversized playlists by artist, genre, duration, or track count.

### AI Mixes, AI DJ & Smart Discovery
- **Personalized AI Mixes**: Distinct curated mixes (*Daily Taste Mix*, *Deep Focus Flow*, *Energy Surge Mix*, *Nightfall Chill*, *Time-of-Day*, and *Sleep Wind-Down*) plus **Natural Language Prompt Mixes** powered by **Google Gemini** (e.g., *"Rainy Tokyo midnight lo-fi"*).
- **AI DJ Session**: Interactive mood-based DJ companion with spoken track transitions across 7 vibes.
- **HumSearch**: Hum or whistle a melody into your microphone to match songs in your library.
- **Explore, Genre Explorer & Guess The Track**: Trace interactive genre-to-artist maps, test your ears in the **Guess The Track** audio quiz, and rediscover **Forgotten Gems**.

### Music Videos, Synced Lyrics & Creative Sharing
- **Official 1080p / 720p & Fullscreen Music Videos**: Switch seamlessly between Song, Video (with edge-to-edge Fullscreen & transport scrubber), Visualizer, and Lyrics inside Now Playing with micro-synced audio handoff.
- **Millisecond Word-Synced Lyrics**: Karaoke-style word and line highlighting powered by **TTML**, **LRCLIB**, and embedded ID3 tags — with matching smooth expressive animations across **Android & Windows** plus an animated under-title Minimalist ticker.
- **HoloDeck 3D, Live Covers & Pixel Shift**: Gyroscope-tilted 3D artwork with spring physics, looping **Live Animated Cover Arts**, and tile-shattering **Pixel Shift** transitions.
- **Argon Story Studio & QR Connect**: Export 9:16 animated lyric-video stories (`.mp4`) with mood tags and QR badges directly to Instagram Stories, or beam tracks and playlists across devices with **Argon QR Connect**.

### Signature Themes & Personal Space
- **Themes Built for Every Mood**: **Obsidian Bloom** (`#071A14` + `#36C98A` animated botanical forest canopy & emerald glow), **Midnight OLED**, **Argon**, **Neon Synth**, **Twilight Pulse**, **Royal Gold**, **Light Ivory**, **Liquid Glass**, and **Cinematic Focus Mode** — with matching Android notification & lock-screen tinting.
- **Personal Music Space**: **Argon Identity**, **Argon Replay** (skip-filtered active listening insights), **Music Diary**, **Monthly Music Story**, **Album Relationship Scores**, and **Argon Achievements**.

### Native Windows, Android & Android TV Extras
- **Android TV / Google TV 10-Foot Edition**: Native Leanback launcher & D-pad focus UI for Home, Top-Result Search, Artist Albums, Library, Now Playing Stage + Live Lyrics, Music Videos, and Bit-Perfect DAC settings.
- **Listen Together**: Synced real-time group listening sessions over public MetroProto WebSocket relay or nearby Wi-Fi LAN discovery.
- **Windows Desktop Widgets**: Floating borderless overlays for animated 3-line synced lyrics, rotating vinyl + 360° radial visualizer, and orbital Now Playing hub.
- **Discord Rich Presence**: Live listening status on **both Windows & Android** (Gateway v10 + resume) with Incognito toggle.
- **Android Home Widgets, Car Mode & Sleep Timer**: 3 Material home screen widgets (**4x1 Bar**, **3x1 Pill**, **4x2 Stage**), oversized **Car Mode** controls, headset double-tap play/pause support, and **Gentle Fade** sleep timer.

---

## Downloads & Installation

All official Windows and Android builds are published on the [**Releases page**](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest):

| Platform | Package | Notes |
| :--- | :--- | :--- |
| **Windows 10 / 11 (x64)** | `ArgonMusic-Setup-x64-v*.exe` | Recommended Inno Setup installer |
| **Windows 10 / 11 (x64)** | `ArgonMusic-v*-Windows-x64-Portable.zip` | Extract & run anywhere, no installation needed |
| **Android (API 26–36)** | `ArgonMusic-v*-arm64-v8a.apk` | Recommended for modern 64-bit Android phones |
| **Android (API 26–36)** | `ArgonMusic-v*-universal.apk` | Universal APK compatible with all Android ABIs |
| **Android (Other ABIs)** | `armeabi-v7a.apk` / `x86_64.apk` | Legacy 32-bit ARM and emulator/x86_64 builds |

### Security & Integrity
- Release manifests (`update.json`) are cryptographically signed with **Ed25519**.
- All binaries are published with **SHA-256** verification hashes (`SHA256SUMS`).

---

## Support & Links

- **Website**: [argonmusic.vercel.app](https://argonmusic.vercel.app)
- **Latest Releases**: [GitHub Releases](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
- **Changelog**: [CHANGELOG.md](CHANGELOG.md)
- **Support Development**: Scan or open [donate_upi.jpeg](app/assets/images/donate_upi.jpeg) to support ArgonMusic development.
