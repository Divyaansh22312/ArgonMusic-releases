# ArgonMusic Feature Inventory — v3.9.34 (2026-12-16)

## Core Audio Engine (`rust_core` + `AndroidAudioBridge.kt`)
- Native Rust streaming decoder (Symphonia FLAC/WAV/ALAC/Opus/AAC/MP3/OGG + cancellable HTTP range prefetch + 500ms prebuffer + non-Range temp-file fallback).
- Android primary `Android Media AudioTrack` (`USAGE_MEDIA`, `CONTENT_TYPE_MUSIC`, max gain staging) + USB DAC Bit-Perfect Direct path; Windows WASAPI Shared/Exclusive.
- Truthful 16-bit PCM vs 32-bit Float output selection with live hot-reopen & accurate Signal Path reporting.
- DSP chain (zero overhead when bypassed): 7-Band Parametric EQ, AutoEQ Headphone Correction (23 built-in models + fuzzy Bluetooth/USB/wired auto-detect), Limiter-protected Volume Boost (0..+6 dB), Stereo Freeverb Reverb (6 presets + room/wet controls), 3-Band Mid/Side Karaoke Vocal Remover, Spatial Audio Virtualizer, Crossfade, ReplayGain, and 32-tap/64× BlackmanHarris2 Rubato resampler.

## Music Video & Lyrics
- 3-layer automatic Music Video A/V Sync (`segmentMap` -> SponsorBlock `music_offtopic` -> Rust acoustic envelope cross-correlation) + 650ms PLL lock (`±4%` speed glide).
- Up to 4K (`2160p`) / 2K (`1440p`) adaptive music video playback.
- Synced & word-level lyrics with StarMaker-style Karaoke pop-out animation (including synthetic word timing for line-synced songs), translations/romanization, guitar chords, and Minimalist `"Feel the bass..."` instrumental gap indicator.

## Discovery, Library, Personalization & Addons
- **Home**: Personalized greeting (`userDisplayName`), Jump Back In, Previously Listened, Made for You, Quick Studio Tools bar, Mixes For You (shifted from removed Mixes tab), and live Playlists & Mixes shelves.
- **Explore**: Interactive Mood Mixes & Playlists tabs (`Chill`, `Energize`, `Commute`, `Focus`, `Workout`, `Romance`, `Party`, `Feel Good`, `Sad`, `Sleep`), Genre Explorer, Languages & Regions, Guess The Track.
- **Library & Playlists**: Direct Import Playlist button in Playlists tab, Smart Playlists, Local Folders, Offline Downloads, cover-art-derived full-bleed color backgrounds in `DetailScreen`.
- **Content Filtering**: Hide AI-generated songs via AiSList (`aisloplist.com`, CC BY-NC 4.0) with ETag caching.
- **Deep Links**: Android `ACTION_VIEW` & `ACTION_SEND` + Windows CLI support for YouTube Music, YouTube, `youtu.be`, and Spotify song/playlist/album links.
- **Lossless Sources & Addons**: User-authenticated **Tidal Lossless** & **Qobuz Hi-Res** sign-in (with entitlement verification), drag-reorderable Playback Provider Order, Local Lossless matching, OpenSubsonic/Navidrome, Internet Archive Open FLAC, custom manifest JSON addons.
- **UX & Polish**: Startup logo pop-in animation, Username -> Terms & Conditions -> Permissions -> Vibe onboarding, Auto Day/Night theme (07:00–19:00), background-resume fade-in animation, streamlined 3-dots menus, Settings footer (GitHub, Website, Reddit), Listen Together with Live Chat, Discord RPC (Windows), and ArgonMusic TV Edition (`argon_tv.apk`).
