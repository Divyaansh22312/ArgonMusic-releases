<div align="center">

<img src="docs/showcase/hero_banner.png" alt="ArgonMusic — Windows Desktop Studio Home, Argon Glass Full-Bleed Now Playing, and Vinyl Turntable Mode across Windows, Android & Android TV." width="100%" />

<br />

# ArgonMusic

**A fast, distraction-free, ad-free Hi-Res music player for Windows, Android & Android TV — powered by a custom bit-perfect Rust audio engine.**

[![Latest Release](https://img.shields.io/github/v/release/Divyaansh22312/ArgonMusic-releases?label=Latest%20Release&color=a855f7&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Version](https://img.shields.io/badge/Version-v3.9.31-36C98A?style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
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

**ArgonMusic** is built for people who care deeply about how their music **sounds**, **looks**, and **feels**. Instead of wrapping a heavy web player in ads and trackers, ArgonMusic pairs a fluid **Flutter** interface (**Editorial Studio**, **Argon Fluid** dynamic album-tinted pages, and **Obsidian Bloom** themes) with an in-process **native Rust audio DSP engine** (`Symphonia` + `Rubato` + `WASAPI Exclusive` / `AAudio` / `USB DAC` + universal Android `AudioTrack` fallback).

Whether you are streaming Hi-Res **Monochrome Lossless FLAC** addons, connecting your self-hosted **Subsonic / Navidrome** server, or listening to local **24-bit FLAC / ALAC / WAV** libraries, ArgonMusic connects directly from your device with **zero middleman servers, zero ads, and zero telemetry**.

| Pillar | What It Means for You |
| :--- | :--- |
| **Pure Sound First** | Native Rust pipeline with Bit-Perfect WASAPI Exclusive / Android USB DAC / AAudio output, live & between-songs audio device switching, 32-bit float DSP, and live Signal Path inspection |
| **6 Acoustic Spatial DSP Profiles** | Real-time 64-bit biquad & HRTF soundstage profiles for **Dolby Atmos**, **Dolby Resonance**, **Dirac Live**, **DTS:X**, **Meridian**, and **THX**, plus 14 practical listener Equalizer templates |
| **Monochrome Lossless FLAC** | Pre-configured Hi-Res FLAC addon plus 1-tap custom `.json` manifest addon installer and direct Addons search |
| **Editorial Studio & Argon Fluid UI** | Magazine-style Editorial Studio home layout, refined serif/sans typography, subtle hardware-composited micro-animations, glowing progress bar, and full-bleed Album & Artist pages tinted from real artwork colors |
| **Windows, Android & TV Parity** | Stall-resistant 1080p Music Videos, 60fps Windows Live Stage & widgets, Gallery PNG Lyric Cards & home widgets on Android, and full 10-foot parity on Android TV |
| **Verified Releases** | Every update manifest is cryptographically signed with **Ed25519** and verified with **SHA-256** checksums |

---

## Showcase

<p align="center">
  <img src="docs/showcase/feature_1_now_playing.png" alt="ArgonMusic — Now Playing Stages: Argon Glass, Vinyl Turntable, and Editorial Studio" width="49%" />
  <img src="docs/showcase/feature_2_kinetic_ambient.png" alt="ArgonMusic — Kinetic Ambient & Word-Synced Motion: Constellation Web and Kinetic Stage" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_3_audio_dsp.png" alt="ArgonMusic — Bit-Perfect Rust Audio Core: 7-Band Parametric Equalizer and 6 Acoustic Spatial DSP Profiles" width="49%" />
  <img src="docs/showcase/feature_4_themes.png" alt="ArgonMusic — Themes & Custom Palettes: Light Ivory, Royal Aurum, and Obsidian Bloom" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_5_motion_lyrics_settings.png" alt="ArgonMusic — Spring Motion Controls, Track Swipe Gestures, Lyrics Stage Animations & 11+ Providers" width="49%" />
  <img src="docs/showcase/feature_6_explore_tv.png" alt="ArgonMusic — Interactive Genre Universe Map and Android TV 10-Foot Leanback UI" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_7_minimalist_cinematic.png" alt="ArgonMusic — Minimalist Artwork Focus Mode and Cinematic Focus Mode with Live Synced Lyrics" width="49%" />
  <img src="docs/showcase/feature_8_ai_mixes_rewind.png" alt="ArgonMusic — Personalized AI Mixes, Natural-Language Prompt Mixes, and Year Rewind Story" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_9_audio_lab_devices.png" alt="ArgonMusic — Argon Audio Lab Pro DSP Pipeline and Live / Between-Songs Audio Output Switcher" width="49%" />
  <img src="docs/showcase/feature_10_car_mode_share.png" alt="ArgonMusic — Distraction-Free Car Mode and High-DPI Cover & Story Share Card Studio" width="49%" />
</p>

---

## Key Features

### Audiophile Rust Audio Engine & Playback Reliability
- **Bit-Perfect Hardware Output & Live Device Switching**: Bypasses OS kernel mixers via **WASAPI Exclusive** (Windows), **Android USB DAC** bit-perfect mode, and **AAudio** low-latency paths (with universal Android `AudioTrack` fallback). Switch speakers, headphones, Bluetooth, or USB DACs **live mid-song** or **queued cleanly between songs** without restarting playback.
- **Magic-Byte FLAC/WebM/Opus Decoding & Mid-Track Recovery**: Extensionless lossless HTTP streams probe and decode cleanly in Rust with `Symphonia`, `Rubato` 256-tap sinc resampling, 32-bit float internal DSP, cancellable HTTP range fetches, and automatic mid-track stall recovery.
- **6 Real-Time Acoustic Spatial DSP Profiles**: Open-DSP 64-bit biquad voicing, ITD crossfeed, Mid/Side soundstage scaling, and damped early-reflection chambers for **Dolby Atmos**, **Dolby Resonance**, **Dirac Live**, **DTS:X**, **Meridian**, and **THX**, alongside classic Binaural HRTF and 8D Orbital audio (automatically bypassed in Bit-Perfect mode).
- **Practical 7-Band Parametric EQ & Tone Controls**: 14 listener-first presets (**Flat**, **More Bass**, **Less Bass**, **Deep Sub-Bass**, **More Treble**, **Less Treble**, **More Vocal**, **Less Vocal**, **Bass & Treble**, **Warm & Smooth**, **Bright & Airy**, **Late Night**, **Podcast / Speech**, **Studio Monitor**) plus live Bass/Treble tone trims and AutoEQ headphone profiles.
- **Gapless, Crossfade, Playlist Loop & Normalization**: Sample-accurate gapless playback, clean playlist looping (Repeat All), album-aware crossfade (0–12s), skip silence, and **EBU R128** loudness normalization.
- **Argon Audio Lab** *(Pro DSP)*: Signal-chain node editor, live FFT spectrum & buffer/Xrun telemetry, custom WAV room convolution IR loader, blind **ABX** testing, and shareable JSON presets.

### Monochrome Lossless FLAC, Addons, Offline & Local Libraries
- **Monochrome Lossless FLAC Built-In**: Pre-configured Hi-Res FLAC addon (`org.monochrome.music`) with live health checks, verified track matching, and dedicated **Addons** tab search.
- **Custom `.json` Manifest Addons**: Paste any compatible addon `manifest.json` URL in Settings to install and toggle third-party lossless audio sources cleanly.
- **Multi-Source Playback & Offline Downloads**: Play local lossless files (`FLAC`, `ALAC`, `WAV`, `DSD`, `Opus`, `MP3`), connect **Subsonic / Navidrome** servers, or download tracks offline with embedded artwork & tags.

### Editorial Studio, Argon Fluid UI, Subtle Micro-Animations & Dynamic Cover Pages
- **Editorial Studio Magazine Home & Typography Overhaul**: Curated magazine-style Home layout with folio masthead, asymmetrical cover-story hero spread, oversized artwork, and numbered galleries — pairing distinctive editorial display serif headings with clean sans-serif content and tabular timecodes while honoring every user theme.
- **Subtle, Premium Micro-Animations (All Honoring Reduce Motion)**: Smooth morphing Play/Pause icon, gentle 3D hover tilt on album cards, refined heart scale-and-fill like animation, smooth sliding active navigation indicators, fluid lifted queue drag-reordering, animated volume waveform feedback, album-art-inspired skeleton shimmers, glowing thin timeline scrubber, and smooth 320ms theme color interpolation across the UI.
- **12 Cinematic Focus Mode Themes**: Choose from **Studio Glass**, **ytm-rs**, **Material 3**, **Spicy**, **Spinning Record** (rotating vinyl album disc), **reCover** (full-bleed translucent cover art canvas), **Even Better Lyrics**, **Spotlight**, **Fluent Glass**, **Aurora Mesh**, **Noir Cinema**, and **Classic Focus** with adjustable **Translucent Cover Art** intensity and live synced lyrics.
- **Argon Fluid UI & Duotone Genre Covers**: Frosted rounded cards, floating capsule navigation, 22px pill mini-player, frameless high-resolution artwork shelves, color-washed editorial duotone mood & genre cards, and strictly A–Z organized Settings.
- **Full-Bleed Dynamic Album, Playlist & Artist Pages**: High-resolution non-stretched cover artwork with automatic fallback chains, real dominant color extraction, full-bleed fading hero banners, and prominent **Featured Release** cards on Artist pages.
- **Themes Built for Every Mood**: **Obsidian Bloom** (`#071A14` + `#36C98A`), **Light Ivory**, **Midnight OLED**, **Argon Glass**, **Editorial Studio**, **Neon Synth**, **Twilight Pulse**, **Royal Aurum**, **Argon Festive**, and **Translucent Cover Art UI**.

### Smooth 1080p Music Videos, Synced Lyrics & Gallery PNG Cards
- **Stall-Resistant 1080p Fullscreen & Landscape Music Videos**: Switch seamlessly between Song, Video, Visualizer, and Lyrics synced to the Rust audio master clock — with explicit seek synchronization, gentle anti-stutter drift tracking, automatic stall & stream-failover recovery, **Landscape/Portrait lock** on Android, native **Win32 borderless fullscreen** on Windows, **Widescreen Fill/Fit** toggle, and edge-to-edge video on Android TV.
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

## Disclaimer & Non-Affiliation

> **Independent Project Notice:** ArgonMusic is an independent, unofficial, non-commercial personal music player built for audio playback and educational research. **ArgonMusic is NOT affiliated with, authorized, maintained, sponsored, or endorsed by Google LLC, YouTube, YouTube Music, Alphabet Inc., Spotify AB, Apple Inc., Tidal, Qobuz, Deezer, Discord Inc., Last.fm, Shazam, Dolby Laboratories, DTS, Dirac Research, Meridian Audio, THX Ltd., or any other third-party platform, streaming service, or brand.** All trademarks, artwork, lyrics, and logos belong to their respective owners. ArgonMusic does not host or distribute copyrighted media; users are solely responsible for compliance with applicable copyright laws and third-party terms of service. See [Terms of Service](tos.md) for full details.

---

## Support & Links

- **Website**: [argonmusic.vercel.app](https://argonmusic.vercel.app)
- **Latest Releases**: [GitHub Releases](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
- **Changelog**: [CHANGELOG.md](CHANGELOG.md)
- **Support Development**: Scan or open [donate_upi.jpeg](app/assets/images/donate_upi.jpeg) to support ArgonMusic development.
