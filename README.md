<div align="center">

<img src="docs/showcase/hero_banner.png" alt="ArgonMusic 3.9.0 — Bit-Perfect Rust Audio Core, Monochrome Lossless FLAC, Apple & BitChord UI, Fullscreen Music Videos across Windows, Android & Android TV." width="100%" />

<br />

# ArgonMusic

**A fast, distraction-free, ad-free Hi-Res music player for Windows, Android & Android TV — powered by a custom bit-perfect Rust audio engine.**

[![Latest Release](https://img.shields.io/github/v/release/Divyaansh22312/ArgonMusic-releases?label=Latest%20Release&color=a855f7&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Version](https://img.shields.io/badge/Version-v3.9.1-36C98A?style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%7C%20Android%20TV-1e293b?style=for-the-badge)](#downloads--installation)
[![Engine](https://img.shields.io/badge/Audio%20Core-Rust%20Bit--Perfect-059669?style=for-the-badge)](#audiophile-rust-audio-engine)
[![Privacy](https://img.shields.io/badge/Ads%20%26%20Tracking-Zero-0f172a?style=for-the-badge)](#about-argonmusic)
[![Website](https://img.shields.io/badge/Website-argonmusic.vercel.app-6366f1?style=for-the-badge)](https://argonmusic.vercel.app)

[About](#about-argonmusic) •
[Showcase](#showcase) •
[Features](#key-features) •
[Downloads](#downloads--installation) •
[Support](#support--links)

</div>

---

## About ArgonMusic

**ArgonMusic** is built for people who care deeply about how their music **sounds**, **looks**, and **feels**. Instead of wrapping a heavy web player in ads and trackers, ArgonMusic pairs a fluid **Flutter** interface (**Apple / BitChord UI**, dynamic album-tinted pages, and **Obsidian Bloom** themes) with an in-process **native Rust audio DSP engine** (`Symphonia` + `Rubato` + `WASAPI Exclusive` / `AAudio` / `USB DAC` + universal Android `AudioTrack` fallback).

Whether you are streaming Hi-Res **Monochrome Lossless FLAC** addons, connecting your self-hosted **Subsonic / Navidrome** server, or listening to local **24-bit FLAC / ALAC / WAV** libraries, ArgonMusic connects directly from your device with **zero middleman servers, zero ads, and zero telemetry**.

| Pillar | What It Means for You |
| :--- | :--- |
| **Pure Sound First** | Native Rust pipeline with Bit-Perfect WASAPI Exclusive / Android USB DAC / AAudio output, 32-bit float DSP, and live Signal Path inspection |
| **Monochrome Lossless FLAC** | Pre-configured Hi-Res FLAC addon plus 1-tap custom `.json` manifest addon installer and direct Addons search |
| **Apple / BitChord Fluid UI** | Frosted rounded cards, floating capsule nav, frameless high-res cover shelves, and full-bleed Album & Artist pages tinted from real artwork colors |
| **Windows, Android & TV Parity** | Desktop 60fps Live Stage & widgets on Windows; Gallery PNG Lyric Cards, fullscreen landscape Music Videos & home widgets on Android; full 10-foot parity on Android TV |
| **Verified Releases** | Every update manifest is cryptographically signed with **Ed25519** and verified with **SHA-256** checksums |

---

## Showcase

<p align="center">
  <img src="docs/showcase/ss1_ui_themes.png" alt="ArgonMusic 3.9.0 — Light Ivory, Obsidian Bloom, and Apple / BitChord UI Themes" width="49%" />
  <img src="docs/showcase/ss2_player_themes.png" alt="ArgonMusic 3.9.0 — Argon Glass, Kinetic Word-Synced Lyrics + Hi-Res FLAC, and Editorial Studio Now Playing" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/ss3_video_lyrics_tv.png" alt="ArgonMusic 3.9.0 — 1080p Fullscreen Landscape Music Videos, Gallery PNG Lyric Cards, and Android TV Parity" width="49%" />
  <img src="docs/showcase/ss4_widgets_desktop.png" alt="ArgonMusic 3.9.0 — Android Home Screen Widgets and 60fps Windows Live Desktop Stage" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/ss5_everything_else.png" alt="ArgonMusic 3.9.0 — Complete 10-Highlight Release Feature Grid" width="99%" />
</p>

---

## Key Features

### Audiophile Rust Audio Engine & Playback Reliability
- **Bit-Perfect Hardware Output**: Bypasses OS kernel mixers via **WASAPI Exclusive** (Windows), **Android USB DAC** bit-perfect mode, and **AAudio** low-latency paths, plus a rock-solid universal **Android `AudioTrack` fallback** for broad device compatibility.
- **Magic-Byte FLAC/WebM/Opus Decoding**: Extensionless lossless HTTP streams probe and decode cleanly in Rust with `Symphonia`, `Rubato` 256-tap sinc resampling, 32-bit float internal DSP, and optional 16-bit TPDF dither.
- **Parametric EQ, 3D Spatial & 8D Orbital**: 7-band parametric biquad equalizer (`60 Hz` – `15 kHz`), AutoEQ headphone profiles, binaural 3D Spatial crossfeed, 8D Orbital motion, and automatic bypass when Bit-Perfect mode is enabled.
- **Gapless, Crossfade & Normalization**: Sample-accurate gapless playback, album-aware crossfade (0–12s), skip silence, and **EBU R128** loudness normalization.
- **Argon Audio Lab** *(Pro DSP)*: Signal-chain node editor, live FFT spectrum & buffer/Xrun telemetry, custom WAV room convolution IR loader, blind **ABX** testing, and shareable JSON presets.

### Monochrome Lossless FLAC, Addons, Offline & Local Libraries
- **Monochrome Lossless FLAC Built-In**: Pre-configured Hi-Res FLAC addon (`org.monochrome.music`) with live health checks, verified track matching, and dedicated **Addons** tab search.
- **Custom `.json` Manifest Addons**: Paste any compatible addon `manifest.json` URL in Settings to install and toggle third-party lossless audio sources cleanly.
- **Multi-Source Playback & Offline Downloads**: Play local lossless files (`FLAC`, `ALAC`, `WAV`, `DSD`, `Opus`, `MP3`), connect **Subsonic / Navidrome** servers, or download tracks offline with embedded artwork & tags.

### Apple / BitChord UI, Fluid Animations, Cinematic Themes & Dynamic Cover Pages
- **Silky App-Wide Animations (Windows, Android & TV)**: GPU-composited slide/scale/fade page transitions, smooth Now Playing expand/collapse morphing, sliding Lyrics & Queue side panels, and fluid Android TV navigation & focus animations — optimized for smooth 60–120fps scrolling on Android with a lighter Rust release build.
- **12 Better Lyrics & ytm-rs Cinematic Mode Themes**: Choose from **Apple Music**, **ytm-rs**, **Material 3**, **Spicy**, **Spinning Record** (rotating vinyl album disc), **reCover** (full-bleed translucent cover art canvas), **Even Better Lyrics**, **Spotlight**, **Fluent Glass**, **Aurora Mesh**, **Noir Cinema**, and **Classic Focus** with adjustable **Translucent Cover Art** intensity and live synced lyrics.
- **Apple / BitChord UI & Duotone Genre Covers**: Frosted rounded cards, floating capsule navigation, 22px pill mini-player, frameless high-resolution artwork shelves, and color-washed editorial duotone mood & genre cards across Explore and Search.
- **Full-Bleed Dynamic Album, Playlist & Artist Pages**: High-resolution non-stretched cover artwork with automatic fallback chains, real dominant color extraction, full-bleed fading hero banners, and Apple Music–style **Featured Release** cards on Artist pages.
- **Themes Built for Every Mood**: **Obsidian Bloom** (`#071A14` + `#36C98A`), **Light Ivory**, **Midnight OLED**, **Argon Glass**, **Editorial Studio**, **Neon Synth**, **Twilight Pulse**, **Royal Aurum**, **Argon Festive**, and **Translucent Cover Art UI**.

### Fullscreen Landscape Music Videos, Synced Lyrics & Gallery PNG Cards
- **1080p Fullscreen & Landscape Music Videos on Every Platform**: Switch seamlessly between Song, Video, Visualizer, and Lyrics synced to the Rust audio master clock — featuring **Landscape/Portrait lock** on Android, native **Win32 borderless fullscreen** on Windows, **Widescreen Fill/Fit** toggle, and edge-to-edge video on Android TV.
- **Millisecond Word-Synced Lyrics & Kinetic Ambient Modes**: Karaoke-style word and line highlighting with smart automatic provider switching, plus 4 fullscreen kinetic displays (**Constellation Web**, **Kinetic Stack**, **Kinetic Stage**, **Echo Wave**).
- **Rich Shareable Cover Cards & Gallery PNG Studio**: Share songs, albums, playlists, artists, lyric cards, and Rewind slides directly to **WhatsApp**, **Instagram Stories** (native 1080×1920 compositor), and system Share Sheet with rendered cover-art PNG cards and clickable **`https://argonmusic.vercel.app`** links, or save crisp high-DPI PNGs directly to **Android Gallery (`Pictures/ArgonMusic`)** and **Windows Pictures**.

### AI Mixes, AI DJ, Year Rewind & Android TV Parity
- **Personalized Mixes, Prompt Mixes & HumSearch**: Curated mixes (*Daily Taste*, *Deep Focus*, *Energy Surge*, *Nightfall Chill*), Gemini natural-language Prompt Mixes, **AI DJ**, **HumSearch**, **Genre Universe Map**, and **17-Slide Year Rewind**.
- **Full Android TV / Google TV 10-Foot Parity (`argon_tv.apk`)**: Leanback D-pad interface with Personalized AI Mixes, Monochrome Lossless FLAC, 7-Band EQ presets, 3D Spatial & 8D Orbital DSP, Loudness Normalization, Sleep Timer, Signal Path Inspector, Argon Audio Lab, Ambient Kinetic Stage, Year Rewind, Smart Radio, and edge-to-edge Fullscreen Music Videos.
- **Windows Live Desktop Stage & Android Home Widgets**: 60fps borderless floating Windows desktop stage with Display Scale slider, Android **4×1 Bar / 3×1 Pill / 4×2 Stage / Live Synced Lyrics** widgets, **Listen Together**, and **Discord Rich Presence** on Windows & Android.

---

## Downloads & Installation

All official Windows, Android, and Android TV builds are published on the [**Releases page**](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest):

| Platform | Package | Notes |
| :--- | :--- | :--- |
| **Windows 10 / 11 (x64)** | `ArgonMusic-Setup-x64-v*.exe` | Recommended Inno Setup installer |
| **Windows 10 / 11 (x64)** | `ArgonMusic-v*-Windows-x64-Portable.zip` | Extract & run anywhere, no installation needed |
| **Android (API 26–36)** | `ArgonMusic-v*-arm64-v8a.apk` | Recommended for modern 64-bit Android phones |
| **Android (API 26–36)** | `ArgonMusic-v*-universal.apk` | Universal APK compatible with all Android ABIs |
| **Android TV / Google TV** | `ArgonMusic-v*-argon_tv.apk` | Dedicated 10-foot Leanback D-pad TV edition |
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
