<div align="center">

<img src="docs/showcase/hero_banner.png" alt="ArgonMusic v3.9.35 — Windows Desktop Seamless Glide Sidebar & Clean Home, Timepiece Clockwork Dial, and Neon Verse Kinetic Ambient Display across Windows, Android & Android TV." width="100%" />

<br />

# ArgonMusic

**A fast, distraction-free, ad-free music player for Windows, Android & Android TV — powered by a custom native Rust audio engine.**

[![Latest Release](https://img.shields.io/github/v/release/Divyaansh22312/ArgonMusic-releases?label=Latest%20Release&color=a855f7&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest)
[![Total Downloads](https://img.shields.io/github/downloads/Divyaansh22312/ArgonMusic-releases/total?label=Total%20Downloads&color=f59e0b&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
[![GitHub Stars](https://img.shields.io/github/stars/Divyaansh22312/ArgonMusic-releases?label=Stars&color=eab308&style=for-the-badge)](https://github.com/Divyaansh22312/ArgonMusic-releases/stargazers)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%7C%20Android%20TV-1e293b?style=for-the-badge)](#downloads--installation)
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

**ArgonMusic** is built for people who care deeply about how their music **sounds**, **looks**, and **feels**. Instead of wrapping a heavy web player in ads and trackers, ArgonMusic pairs a fluid **Flutter** interface (**Editorial Studio**, **Minimalist Focus**, **Argon Glass**, **Redesigned Vinyl Turntable**, and **Obsidian Bloom / Royal Aurum / Light Ivory** themes) with an in-process **native Rust audio DSP engine** (`Symphonia` + `Rubato` sinc resampling + `WASAPI Exclusive` / `USB DAC` / native `Android Media AudioTrack`).

Whether you are streaming through built-in addons, connecting your self-hosted **Subsonic / Navidrome** server, or listening to your local audio library, ArgonMusic runs directly on your device with **zero middleman servers, zero ads, and zero telemetry**.

| Pillar | What It Means for You |
| :--- | :--- |
| **Pure Sound First** | Native Rust pipeline with WASAPI Exclusive / Android USB DAC / native mixer-aligned Android output, live & between-songs output device switching, 32-bit float DSP, true 16-bit/32-bit output toggle, and limiter-protected Volume Boost |
| **Spatial DSP, Reverb & Karaoke** | 6 real-time 64-bit biquad & HRTF spatial profiles (**Dolby Atmos**, **Dolby Resonance**, **Dirac Live**, **DTS:X**, **Meridian**, **THX**), 8-comb **Stereo Studio Reverb**, 1024-pt **STFT Karaoke Vocal Cut**, clip-free 7-Band EQ, and 23-model **Headphone AutoEQ** |
| **Synced 1080p/4K Music Videos** | Official Music Videos locked to the Rust audio master clock with piecewise SponsorBlock skit skipping, acoustic A/V beat alignment, live subtitle lyrics, and smooth Windows, Android & Android TV playback |
| **Redesigned Stages & Kinetic Modes** | Blended translucent **Vinyl Turntable** plinth (`33⅓ RPM`), seamless glide-merged sidebar & clean Home, **Timepiece** clockwork dial, **Neon Verse** kinetic flow, **Chromatic Drift** prism split, and **Obsidian Bloom / Prism Glass / Light Ivory** themes |
| **Windows, Android & TV Remake** | Full cross-platform parity — Desktop AI DJ & Live Stage, Android Home Widgets & Lyric Story Studio, and a rebuilt **10-Foot Android TV Edition** with dual Minimalist & Editorial modes |
| **Verified Releases** | Every release manifest (`update.json`) is cryptographically signed with **Ed25519** and verified against **SHA-256** checksums |

---

## Community & Release Stats

> Thank you to everyone testing, sharing feedback, and listening on ArgonMusic across Windows, Android, and Android TV!

| Metric | Count |
| :--- | :--- |
| **Total GitHub Downloads** | **1,339+** across **59 releases** *(live count in badge above)* |
| **Android Mobile Installs** | **888+** APK downloads (`arm64-v8a`, `universal`, `armeabi-v7a`, `x86_64`) |
| **Windows Desktop Installs** | **262+** Setup Installer & Portable ZIP downloads |
| **Android TV Installs** | **65+** dedicated 10-foot Leanback TV Edition downloads |
| **Latest Build** | **v3.9.35 (Build 102)** — Ed25519-signed & SHA-256 verified |

---

## Showcase

*All screenshots below are real, unedited captures from ArgonMusic **v3.9.35** running live on Windows, Android, and Android TV.*

<p align="center">
  <img src="docs/showcase/feature_11_shell_home.png" alt="ArgonMusic v3.9.35 — Seamless Glide Sidebar, Clean Home Canvas & Personalized Made for You Mixes" width="49%" />
  <img src="docs/showcase/feature_2_kinetic_ambient.png" alt="ArgonMusic v3.9.35 — Three New Kinetic Ambient Displays: Timepiece Clockwork Dial, Neon Verse & Chromatic Drift" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_13_android_experience.png" alt="ArgonMusic v3.9.35 Android Edition — Clean Home, Explore Mood Mixes, Library & Import, and Studio Audio Settings" width="49%" />
  <img src="docs/showcase/feature_14_android_ambient.png" alt="ArgonMusic v3.9.35 Android Kinetic Ambient Modes — Neon Verse, Chromatic Drift, Constellation Web & Kinetic Stage" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_1_now_playing.png" alt="ArgonMusic v3.9.35 — Ambient-Blended Vinyl Turntable, Word-Synced Fullscreen Lyrics with Karaoke & Live Argon Glass on Android" width="49%" />
  <img src="docs/showcase/feature_12_lyric_search_library.png" alt="ArgonMusic v3.9.35 — Advanced Lyric Search Across Windows & Android and Upgraded PC Library & Playlists" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_5_motion_lyrics_settings.png" alt="ArgonMusic v3.9.35 — Rust Audio & Lossless Endpoint Switcher, Calibrated Spring Motion & Configurable Track Swipe Gestures" width="49%" />
  <img src="docs/showcase/feature_3_audio_dsp.png" alt="ArgonMusic — Rust Audio Core: 7-Band Parametric EQ, Stereo Studio Reverb, Karaoke Vocal Cut & 6 Acoustic Spatial DSP Profiles" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_4_themes.png" alt="ArgonMusic — Themes & Custom Palettes: Light Ivory, Royal Aurum, and Obsidian Bloom" width="49%" />
  <img src="docs/showcase/feature_6_explore_tv.png" alt="ArgonMusic — Interactive Genre Universe Map and Rebuilt Android TV 10-Foot Leanback Edition" width="49%" />
</p>
<p align="center">
  <img src="docs/showcase/feature_8_video_moods.png" alt="ArgonMusic — Synced 1080p Music Videos with Live Subtitles and Explore Mood Mixes & Playlists" width="49%" />
  <img src="docs/showcase/feature_9_audio_lab_devices.png" alt="ArgonMusic — Argon Audio Lab Pro DSP Workbench and Live / Between-Songs Audio Output Switcher" width="49%" />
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
- **Clip-Free 7-Band Parametric EQ, Stereo Reverb & Karaoke Vocal Cut**: 14 listener presets with automatic EQ headroom compensation and smooth true-peak limiting (punchy bass with zero distortion), limiter-protected **Volume Boost (0 to +6 dB)**, 8-comb **Stereo Freeverb Studio Reverb** (`Off`, `Room`, `Studio`, `Concert Hall`, `Cathedral`, `Plate`), and real-time 1024-pt **STFT Spectral Karaoke Vocal Remover** (~10ms latency).
- **Headphone Sound Correction (AutoEQ)**: 23 built-in headphone & IEM correction profiles wired directly into Rust parametric biquads with optional Bluetooth/USB/wired device auto-detection.
- **Argon Audio Lab** *(Pro DSP)*: Reorderable signal-chain workbench, live FFT spectrum & loudness telemetry, Bauer headphone crossfeed, custom WAV room convolution IR loader, blind **ABX** testing, and JSON preset import/export.
- **Gapless, Crossfade & Normalization**: Sample-accurate gapless playback, album-aware crossfade (0–12s), skip silence, and **EBU R128** loudness normalization.

### Synced 1080p/4K Music Videos, Word-Synced Lyrics & Kinetic Ambient
- **Acoustic-Synced Music Videos**: Switch seamlessly between Cover, Lyrics, Visualizer, and official **1080p/4K Music Videos** locked to the Rust audio master clock — with piecewise **SponsorBlock** intro/skit skipping, Rust acoustic envelope A/V alignment, live subtitle lyrics, **Landscape/Portrait lock** on Android, native **Win32 borderless fullscreen** on Windows, and edge-to-edge playback on Android TV.
- **16 Pluggable Ordered Lyrics Providers & 7 Kinetic Ambient Modes**: Word-by-word synced lyrics (`Argon Word Sync`, `YouLyPlus`, `BetterLyrics`, `LRCLIB`, `lrc.red`, `Musixmatch`, and more) with waterfall priority ordering, plus 7 fullscreen kinetic ambient stages including the new **Timepiece** (revolving clockwork gear dial & orbital lyrics), **Neon Verse** (drifting geometry, neon spring words & floating pill mini-player), and **Chromatic Drift** (spectral blooms & optical cyan/magenta split), alongside **Constellation Web**, **Kinetic Stage**, **Kinetic Stack**, and **Echo Wave**.
- **Argon Lyric Story Studio & High-DPI Cover Sharing**: Render customizable Square (1:1), Post (4:5), and Story (9:16) lyric and cover cards with direct **`https://argonmusic.vercel.app`** links for **Instagram Stories**, **WhatsApp**, system Share Sheet, or direct **Gallery PNG** export.

### Editorial Studio, Redesigned Vinyl Mode & Living-Room TV Remake
- **Ambient-Blended Vinyl Turntable Stage**: Translucent tinted studio turntable plinth seamlessly integrated into the ambient album backdrop with feathered radial bloom, spinning LP label, `33⅓ RPM` indicator, pivoting tonearm, horizontal transport controls, and frosted live lyric bar.
- **Seamless Glide Sidebar & Clean Home**: Smooth collapsible rail merged directly into the Home canvas without clutter, paired with taste-driven **Made for You** mixes and upgraded PC playlists with inline `"Add Songs"` and instant sidebar sync.
- **Refined Themes & Spring Motion**: **Obsidian Bloom** (`#071A14` + `#36C98A`), **Light Ivory**, **Royal Aurum**, **Chesterfield**, **Aurora**, **Seigaiha**, **Riso**, **Argon Festive**, custom JSON themes, **Auto Day/Night** switching, calibrated **Spring Motion** pace controls, and configurable **Track Swipe Gestures**.
- **Rebuilt Android TV Edition (`argon_tv.apk`)**: Two complete 10-foot experiences in one app — **Minimalist Focus** and **Editorial Studio** — with instant remote mode switching (`F2` / Info), Personalized Mixes right on Home, encrypted LAN **Phone-to-TV QR Pairing**, Voice Search, Kinetic Ambient displays, and 4K Music Videos.

### Discovery, Playlists, Addons & Local Libraries
- **Advanced Lyric Search**: Dedicated **Lyrics** search tab across Windows & Android matching remembered lyric phrases directly to songs with exact and fuzzy ranking.
- **Home Mixes, AI DJ & Explore Moods**: Personalized **Jump Back In**, **Made for You**, **Argon AI DJ**, **HumSearch**, interactive **Explore Mood Mixes** (`Chill`, `Energize`, `Commute`, `Focus`, `Workout`, `Romance`, `Party`, `Feel Good`, `Sad`, `Sleep`), and pan/zoom **Genre & Musical Universe** maps.
- **One-Tap Playlist Import & Local/Server Playback**: Import external playlists or `.m3u` files directly from Library, browse local music folders, connect **Subsonic / Navidrome** servers, install custom `.json` manifest addons, open music links via Android **Deep Links**, and optionally filter AI-generated tracks via the community **AiSList** blocklist.
- **Desktop & Mobile Companions**: 60fps Windows Live Desktop Stage, Android **Home Screen & Live Synced Lyrics Widgets**, **Car Mode**, **Listen Together** rooms with live chat, and **Discord Rich Presence** on Windows.

---

## Downloads & Installation

All official Windows, Android, and Android TV builds are published on the [**Releases page**](https://github.com/Divyaansh22312/ArgonMusic-releases/releases/latest):

| Platform | Package | Notes |
| :--- | :--- | :--- |
| **Windows 10 / 11 (x64)** | `ArgonMusic-Setup-x64-v3.9.35.exe` | Recommended Inno Setup installer |
| **Windows 10 / 11 (x64)** | `ArgonMusic-v3.9.35-Windows-x64-Portable.zip` | Extract & run anywhere, no installation needed |
| **Android (API 26–36)** | `ArgonMusic-v3.9.35-arm64-v8a.apk` | Recommended for modern 64-bit Android phones |
| **Android (API 26–36)** | `ArgonMusic-v3.9.35-universal.apk` | Universal APK compatible with all Android ABIs |
| **Android TV / Google TV** | `ArgonMusic-v3.9.35-argon_tv.apk` | Dedicated 10-foot Leanback D-pad TV edition |
| **Android (Other ABIs)** | `armeabi-v7a.apk` / `x86_64.apk` | Legacy 32-bit ARM and emulator/x86_64 builds |

### Security & Integrity
- Release manifests (`update.json`) are cryptographically signed with **Ed25519**.
- All binaries are published with **SHA-256** verification hashes (`SHA256SUMS`).

---

## Disclaimer & Non-Affiliation

> **Independent Project Notice:** ArgonMusic is an independent, unofficial, non-commercial personal music player built for audio playback and educational research. **ArgonMusic is NOT affiliated with, authorized, maintained, sponsored, or endorsed by Google LLC, YouTube, YouTube Music, Alphabet Inc., Spotify AB, Apple Inc., Tidal, Qobuz, Deezer, Discord Inc., Last.fm, Shazam, Dolby Laboratories, DTS, Dirac Research, Meridian Audio, THX Ltd., or any other third-party platform, streaming service, or brand.** All trademarks, artwork, lyrics, and logos belong to their respective owners. ArgonMusic does not host or distribute copyrighted media; users are solely responsible for compliance with applicable copyright laws and third-party terms of service.

---

## Support & Links

- **Website**: [argonmusic.vercel.app](https://argonmusic.vercel.app)
- **Latest Releases**: [GitHub Releases](https://github.com/Divyaansh22312/ArgonMusic-releases/releases)
- **Changelog**: [CHANGELOG.md](CHANGELOG.md)
- **Support Development**: Scan or open [Donate_UPI.jpeg](Donate_UPI.jpeg) to support ArgonMusic development.
