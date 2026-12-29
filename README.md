<div align="center">

<img src="docs/showcase/hero_banner.png" alt="ArgonMusic v3.9.37 — Default Dark (Gold) Desktop Home, Redesigned Vinyl Turntable Stage with Live Synced Lyrics, and Reimagined Argon TV Editorial Studio Edition." width="100%" />

<br />

# ArgonMusic

**A fast, distraction-free, ad-free music player for Windows, Linux, Android & Android TV — powered by a custom native Rust audio engine.**

[![Latest Release](https://img.shields.io/github/v/release/Divyaansh22312/ArgonMusic-releases?label=Latest%20Release&color=a855f7&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Total Downloads](https://img.shields.io/github/downloads/Divyaansh22312/ArgonMusic-releases/total?label=Total%20Downloads&color=f59e0b&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
[![GitHub Stars](https://img.shields.io/github/stars/Divyaansh22312/ArgonMusic-releases?label=Stars&color=eab308&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/stargazers)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg?style=for-the-badge)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Linux%20%7C%20Android%20%7C%20Android%20TV-1e293b?style=for-the-badge)](#downloads--installation)
[![Engine](https://img.shields.io/badge/Audio%20Core-Rust%20DSP%20Engine-059669?style=for-the-badge)](#audiophile-rust-audio-engine--playback)
[![Privacy](https://img.shields.io/badge/Ads%20%26%20Tracking-Zero-0f172a?style=for-the-badge)](#about-argonmusic)
[![Website](https://img.shields.io/badge/Website-argonmusic.vercel.app-6366f1?style=for-the-badge)](https://argonmusic.vercel.app)

[About](#about-argonmusic) •
[Community Stats](#community--release-stats) •
[Showcase](#showcase) •
[Features](#key-features) •
[Downloads](#downloads--installation) •
[Support](#support--links)

</div>

---

## About ArgonMusic

**ArgonMusic** is built for people who care deeply about how their music **sounds**, **looks**, and **feels**. Instead of wrapping a heavy web player in ads and trackers, ArgonMusic pairs a fluid **Flutter** interface (**Dark Gold** default studio theme, **Editorial Studio**, **Minimalist Focus**, **Argon Glass**, **Redesigned Vinyl Turntable Stage**, and **Argon Flow** parallax collections) with an in-process **native Rust audio DSP engine** (`Symphonia` + `Rubato` sinc resampling + `WASAPI Exclusive` / `USB DAC` / native `Android Media AudioTrack`).

Whether you are streaming through built-in addons, syncing your playlists and liked songs with one-click Google Sign-In, connecting your self-hosted **Subsonic / Navidrome** server, or listening to your local audio library, ArgonMusic runs directly on your device with **zero middleman servers, zero ads, and zero telemetry**.

| Pillar | What It Means for You |
| :--- | :--- |
| **Pure Sound First** | Native Rust pipeline with WASAPI Exclusive / Android USB DAC / native mixer-aligned Android output, live & between-songs output device switching, 32-bit float DSP, true 16-bit/32-bit output toggle, hybrid disk/memory song caching, and limiter-protected Volume Boost |
| **Spatial DSP, Reverb & Studio AI Karaoke** | 6 real-time 64-bit biquad & HRTF spatial profiles (**Dolby Atmos**, **Dolby Resonance**, **Dirac Live**, **DTS:X**, **Meridian**, **THX**), 8-comb **Stereo Studio Reverb**, on-device **UVR-MDX-NET Karaoke 2** neural vocal separation, clip-free 7-Band EQ, and 23-model **Headphone AutoEQ** |
| **Redesigned Vinyl Stage & Argon Flow** | Full-bleed **Vinyl Turntable Stage** with concentric grooves, silver pivoting tonearm, right-hand synced lyrics & floating frosted glass dock; **PS5-style opening animation**; **Argon Flow** scroll-driven parallax blur headers; and a **360° HSV Collection Customiser** |
| **Anywhere E2E Phone Remote & Listen Together** | Scan a QR code & verify a 4-digit SAS code for **256-bit end-to-end encrypted Phone Remote** control over any network, plus upgraded **Listen Together** rooms with quality tiers, custom room themes, live chat, and synchronized **Watch Music Video Together** |
| **Synced 1080p/4K Music Videos & Kinetic Ambient** | Official Music Videos locked to the Rust audio master clock with piecewise SponsorBlock skit skipping, acoustic A/V beat alignment, and 7 fullscreen kinetic ambient stages (**Timepiece**, **Neon Verse**, **Chromatic Drift**, **Constellation Web**, and more) |
| **Reimagined Argon TV & Verified Releases** | Rebuilt **10-Foot Android TV Edition** (`argon_tv.apk`) with Editorial Studio & Minimalist modes, spotlight hero, 10-foot Vinyl stage & Phone Remote QR pairing — every release manifest (`update.json`) is **Ed25519-signed** and **SHA-256 verified** |

---

## Community & Release Stats

> **Thank you for 2,000+ Downloads!** Thank you to everyone testing, sharing feedback, and listening on ArgonMusic across Windows, Linux, Android, and Android TV!

| Metric | Count |
| :--- | :--- |
| **Total GitHub Downloads** | **2,055+** across **64 releases** *(live count in badge above)* |
| **Platforms Supported** | **Windows (x64)**, **Linux (x86_64 `.deb` & `.tar.gz`)**, **Android (API 26–36)**, **Android TV** |
| **Android Verified Perf** | **261 ms** first frame · **199.7 MB** idle PSS · **253.6 MB** active playback PSS |
| **Latest Build** | **v3.9.41 (Build 108 — 2K Downloads Year-End Special)** — Open-Source (GPL-3.0), Ed25519-signed & SHA-256 verified |

---

## Showcase

*All screenshots below are real, unedited captures from ArgonMusic **v3.9.41** and recent builds running live on Windows, Android, and Android TV.*

<p align="center">
  <img src="docs/showcase/v3.9.41_windows_home.png" alt="ArgonMusic v3.9.41 — Windows Desktop Release with Party DJ Tab, Ambient Studio & Taskbar Widget Controls, and Clean Home Canvas" width="58%" />
  <img src="docs/showcase/v3.9.41_android_home.png" alt="ArgonMusic v3.9.41 — Fast, Decluttered Android Home with 6-Tab Navigation & 261ms Cold First Frame" width="22%" />
</p>
<p align="center">
  <img src="docs/showcase/v3.9.41_android_party_dj.png" alt="ArgonMusic v3.9.41 — REA-Engineered Party DJ, Shaadi Mode & New Year's Eve Countdown in Holo Funk Theme" width="49%" />
  <img src="docs/showcase/v3.9.41_android_holo_funk.png" alt="ArgonMusic v3.9.41 — Holo Funk Iridescent Cylindrical Theme on Android 15 (219 MB PSS RAM)" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/v3.9.41_android_explore.png" alt="ArgonMusic v3.9.41 — Explore Mood Mixes & Genres on Android 15" width="32%" />
  <img src="docs/showcase/v3.9.40_android_3dot.png" alt="ArgonMusic — Android Redesigned 3-Dot Track Menu & Quick-Add" width="32%" />
</p>
<p align="center">
  <img src="docs/showcase/v3.9.40_android_landscape.png" alt="ArgonMusic v3.9.40 — Minimalist Phone Landscape Mode with Feathered Artwork, Live Word-Synced Lyrics & Real-Time Translation" width="49%" />
  <img src="docs/showcase/v3.9.40_android_ambient.png" alt="ArgonMusic v3.9.40 — Ambient Display & Glowing 4-Edge Perimeter Light on Android 15" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_11_shell_home.png" alt="ArgonMusic — Default Dark (Gold) Theme, Seamless Glide Sidebar, Clean Home Canvas & Widened Explore Mood Mixes" width="49%" />
  <img src="docs/showcase/feature_1_now_playing.png" alt="ArgonMusic v3.9.37 — Redesigned Vinyl Now Playing Stage with Live Synced Lyrics & 10-Foot TV Vinyl Stage with Rust DSP Telemetry" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_15_argon_flow_customizer.png" alt="ArgonMusic v3.9.37 — Argon Flow Progressive Parallax Blur Headers & Collection Customiser with 360° HSV Colour Picker Wheel" width="49%" />
  <img src="docs/showcase/feature_16_remote_listen_together.png" alt="ArgonMusic v3.9.37 — Anywhere 256-bit E2E Encrypted Phone Remote (QR & SAS) & Upgraded Listen Together with Watch MV Together & Live Chat" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_6_explore_tv.png" alt="ArgonMusic v3.9.37 — Reimagined Argon TV 10-Foot Edition with Dual Editorial Studio & Minimalist Spotlight Modes" width="49%" />
  <img src="docs/showcase/feature_5_motion_lyrics_settings.png" alt="ArgonMusic v3.9.37 — Calmer Windows Settings, One-Click Google Sign-In, Automatic Library Sync & Discord Rich Presence" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_2_kinetic_ambient.png" alt="ArgonMusic — Three Signature Kinetic Ambient Displays: Timepiece Clockwork Dial, Neon Verse & Chromatic Drift" width="49%" />
  <img src="docs/showcase/feature_14_android_ambient.png" alt="ArgonMusic Android Kinetic Ambient Modes — Neon Verse, Chromatic Drift, Constellation Web & Kinetic Stage" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_13_android_experience.png" alt="ArgonMusic Android Edition — Clean Home, Explore Mood Mixes, Library & Import, and Studio Audio Settings" width="49%" />
  <img src="docs/showcase/feature_12_lyric_search_library.png" alt="ArgonMusic — Advanced Lyric Search Across Windows & Android and Upgraded PC Library & Playlists" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_3_audio_dsp.png" alt="ArgonMusic — Rust Audio Core: 7-Band Parametric EQ, Stereo Studio Reverb, Karaoke Vocal Cut & 6 Acoustic Spatial DSP Profiles" width="49%" />
  <img src="docs/showcase/feature_9_audio_lab_devices.png" alt="ArgonMusic — Argon Audio Lab Pro DSP Workbench and Live / Between-Songs Audio Output Switcher" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_4_themes.png" alt="ArgonMusic — Themes & Custom Palettes: Light Ivory, Royal Aurum, and Obsidian Bloom" width="49%" />
  <img src="docs/showcase/feature_8_video_moods.png" alt="ArgonMusic — Synced 1080p Music Videos with Live Subtitles and Explore Mood Mixes & Playlists" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_10_library_share.png" alt="ArgonMusic — Library & One-Tap Playlist Import, Argon Lyric Story Card Studio, and High-DPI Cover Share Studio" width="49%" />
  <img src="docs/showcase/feature_7_minimalist_cinematic.png" alt="ArgonMusic — Minimalist Artwork Focus, Live Word-Synced Lyrics, and Dual Minimalist/Editorial TV Mode Chooser" width="49%" />
</p>

---

## Key Features

### Audiophile Rust Audio Engine & Playback
- **Direct Hardware Output & Live Device Switching**: Native Rust playback via **WASAPI Exclusive** (Windows), **Android USB DAC**, and mixer-aligned **Android Media AudioTrack** with true hot-reopenable **16-bit PCM / 32-bit Float** precision. Switch speakers, headphones, Bluetooth, or USB DACs **live mid-song** or **queued cleanly between songs** without restarting playback.
- **6 Real-Time Acoustic Spatial DSP Profiles**: Open-DSP 64-bit biquad voicing, ITD crossfeed, Mid/Side soundstage scaling, and damped early-reflection chambers for **Dolby Atmos**, **Dolby Resonance**, **Dirac Live**, **DTS:X**, **Meridian**, and **THX**, alongside classic Binaural 3D HRTF and 8D Orbital audio.
- **Studio AI Karaoke, Stereo Reverb & Clip-Free 7-Band EQ**: On-device **UVR-MDX-NET Karaoke 2** neural complex-STFT vocal separation with live vocal-level blending, 14 EQ presets with automatic headroom compensation and smooth true-peak limiting, limiter-protected **Volume Boost (0 to +6 dB)**, and 8-comb **Stereo Freeverb Studio Reverb** (`Off`, `Room`, `Studio`, `Concert Hall`, `Cathedral`, `Plate`).
- **Headphone Sound Correction (AutoEQ)**: 23 built-in headphone & IEM correction profiles wired directly into Rust parametric biquads with optional Bluetooth/USB/wired device auto-detection.
- **Argon Audio Lab** *(Pro DSP)*: Reorderable signal-chain workbench, live FFT spectrum & loudness telemetry, Bauer headphone crossfeed, custom WAV room convolution IR loader, blind **ABX** testing, and JSON preset import/export.
- **Fast Startup, Predictive Caching & Normalization**: Hybrid memory + persistent disk LRU audio caching (4-hour URL TTL + automatic next-2 track prefetching), sample-accurate gapless playback, album-aware crossfade (0–12s), skip silence, and **EBU R128** loudness normalization.

### Redesigned Vinyl Stage, Argon Flow, Collection Customiser & Dark Gold UI
- **Redesigned Full-Bleed Vinyl Now Playing Stage**: Blurred full-bleed album art backdrop, spinning matte-black LP with concentric grooves & circular cover label, pivoting metallic tonearm, right-hand synced lyrics with three-dot (`• • •`) instrumental pulse, centered serif typography, and a frosted floating bottom dock with enlarged desktop volume slider and smooth `ArgonNowPlayingOverlayTransition`.
- **PS5-Style Opening Animation & Default Dark (Gold) Theme**: Cinematic golden concentric shockwave launch splash with specular glare across the Argon emblem, paired with **Dark (Gold)** promoted as the default studio theme alongside **Prism Glass**, **Obsidian Bloom**, **Light Ivory**, **Royal Aurum**, **Chesterfield**, **Aurora**, **Seigaiha**, **Riso**, **Argon Festive**, custom JSON themes, and **Auto Day/Night** switching.
- **Argon Flow & 360° Collection Customiser**: Scroll-driven parallax artwork and progressive Gaussian blur headers across Mixes, Liked Music, Most Played Songs, and Local Folders — plus a **360° HSV Colour Picker Wheel**, **Artwork Maker/Picker** (custom gradients, icons, or local images), and collapsible floating orb customiser on albums and playlists.
- **Seamless Glide Sidebar, Clean Home & Calmer Windows Settings**: Clutter-free Home canvas (no Trending shelf clutter), widened **Explore Mood Mixes** starting with dedicated **Chill Mixes**, streamlined Windows Settings, and calibrated **Spring Motion** physics & configurable **Track Swipe Gestures**.

### Anywhere E2E Phone Remote, Upgraded Listen Together & Reimagined Argon TV
- **Anywhere E2E-Encrypted Phone Remote**: Pair any phone by scanning a QR code and approving once (verified with a **4-digit SAS code** and **256-bit E2E encryption**) to control play/pause, skip, seek, volume, catalog search, and live synced lyrics over LAN or any remote network.
- **Upgraded Listen Together Rooms**: Host or join synchronized rooms with selectable audio quality tiers (`Standard`, `High 256k Opus`, `Lossless`), custom room themes, vote-to-skip, persistent **Live Room Chat & Emoji Reactions**, and a synchronized **Watch Music Video Together** stage.
- **Reimagined Android TV Edition (`argon_tv.apk`)**: Dual 10-foot experiences in one app — **Editorial Studio** (Cover Story hero & numbered rotation) and **Minimalist Focus** (crossfading spotlight hero & Personalized Mixes) — with instant remote switching (`F2`), smoothly expanding left rail, **10-Foot Vinyl + Synced Lyrics Stage**, Voice Search, 4K Music Videos, and direct **Phone Remote QR Pairing**.

### Synced 1080p/4K Music Videos, Word-Synced Lyrics & Kinetic Ambient
- **Acoustic-Synced Music Videos**: Switch seamlessly between Cover, Lyrics, Visualizer, and official **1080p/4K Music Videos** locked to the Rust audio master clock — with piecewise **SponsorBlock** intro/skit skipping, Rust acoustic envelope A/V alignment, live subtitle lyrics, **Landscape/Portrait lock** on Android, native **Win32 borderless fullscreen** on Windows, and Intel Arc/Iris Xe crash-safe decoding.
- **16 Pluggable Ordered Lyrics Providers & 7 Kinetic Ambient Modes**: Word-by-word synced lyrics (`Argon Word Sync`, `YouLyPlus`, `BetterLyrics`, `LRCLIB`, `lrc.red`, `Musixmatch`, and more) with waterfall priority ordering, plus 7 fullscreen kinetic ambient stages (**Timepiece**, **Neon Verse**, **Chromatic Drift**, **Constellation Web**, **Kinetic Stage**, **Kinetic Stack**, and **Echo Wave**).
- **Argon Lyric Story Studio & High-DPI Cover Sharing**: Render customizable Square (1:1), Post (4:5), and Story (9:16) lyric and cover cards with direct **`https://argonmusic.vercel.app`** links for **Instagram Stories**, **WhatsApp**, system Share Sheet, or direct **Gallery PNG** export.

### Discovery, One-Click Sync, Addons & Local Libraries
- **Smooth Google Sign-In & Automatic Library Sync**: One-click Google Sign-In across Windows, Android, and DAPs (such as Fiio JM21) with automatic, idempotent SQLite sync for your **playlists**, **saved albums**, and **liked songs** — without duplicating or deleting local playlists or downloads.
- **Advanced Lyric Search & Discovery**: Dedicated **Lyrics** search tab across Windows & Android matching remembered lyric phrases directly to songs, alongside **Jump Back In**, **Made for You**, **Argon AI DJ**, **HumSearch**, and widened **Explore Mood Mixes** (`Chill`, `Energize`, `Commute`, `Focus`, `Workout`, `Romance`, `Party`, `Feel Good`, `Sad`, `Sleep`).
- **One-Tap Playlist Import & Local/Server Playback**: Import external playlists or `.m3u` files directly from Library, browse local music folders, connect **Subsonic / Navidrome** servers, install custom `.json` manifest addons, open music links via Android **Deep Links**, and optionally filter AI-generated tracks via the community **AiSList** blocklist.
- **Desktop & Mobile Companions**: 60fps Windows Live Desktop Stage, Android **Home Screen, Ambient Display & Live Synced Lyrics Widgets**, **Car Mode**, and **Discord Rich Presence** on Windows.

---

## Downloads & Installation

All official Windows, Linux, Android, and Android TV builds are published on the [**Releases page**](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest):

| Platform | Package | Notes |
| :--- | :--- | :--- |
| **Windows 10 / 11 (x64)** | `ArgonMusic-Setup-x64-v3.9.41.exe` | Recommended Inno Setup installer |
| **Windows 10 / 11 (x64)** | `ArgonMusic-v3.9.41-Windows-x64-Portable.zip` | Extract & run anywhere, no installation needed |
| **Linux (x86_64)** | `ArgonMusic-v3.9.41-linux-amd64.deb` | Full desktop parity Debian/Ubuntu installer |
| **Linux (x86_64)** | `ArgonMusic-v3.9.41-linux-x86_64.tar.gz` | Portable Linux bundle with native `librust_core.so` |
| **Android (API 26–36)** | `ArgonMusic-v3.9.41-arm64-v8a.apk` | Recommended for modern 64-bit Android phones |
| **Android (API 26–36)** | `ArgonMusic-v3.9.41-universal.apk` | Universal APK compatible with all Android ABIs |
| **Android TV / Google TV** | `ArgonMusic-v3.9.41-argon_tv.apk` | Dedicated 10-foot Leanback D-pad TV edition |
| **Android (Other ABIs)** | `armeabi-v7a.apk` / `x86_64.apk` | Legacy 32-bit ARM and emulator/x86_64 builds |

### Security & Integrity
- Release manifests (`update.json`) are cryptographically signed with **Ed25519**.
- All binaries are published with **SHA-256** verification hashes (`SHA256SUMS`).

---

## License

ArgonMusic is free and open-source software licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [LICENSE](LICENSE) for full details.

---

## Disclaimer & Non-Affiliation

> **Independent Project Notice:** ArgonMusic is an independent, unofficial, non-commercial personal music player built for audio playback and educational research. **ArgonMusic is NOT affiliated with, authorized, maintained, sponsored, or endorsed by Google LLC, YouTube, YouTube Music, Alphabet Inc., Spotify AB, Apple Inc., Tidal, Qobuz, Deezer, Discord Inc., Last.fm, Shazam, Dolby Laboratories, DTS, Dirac Research, Meridian Audio, THX Ltd., or any other third-party platform, streaming service, or brand.** All trademarks, artwork, lyrics, and logos belong to their respective owners. ArgonMusic does not host or distribute copyrighted media; users are solely responsible for compliance with applicable copyright laws and third-party terms of service.

---

## Support & Links

- **Website**: [argonmusic.vercel.app](https://argonmusic.vercel.app)
- **Latest Releases**: [GitHub Releases](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
- **Changelog**: [CHANGELOG.md](CHANGELOG.md)
- **Support Development**: Scan or open [Donate_UPI.jpeg](Donate_UPI.jpeg) to support ArgonMusic development.
