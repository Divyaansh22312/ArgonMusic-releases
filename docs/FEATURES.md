# ArgonMusic V2 — Complete Feature Specification & User Guide

ArgonMusic is a high-fidelity, open-source audio streaming and local library management client built with Flutter and an in-process Rust audio engine (`flutter_rust_bridge` v2). Playback is direct and decentralized with zero middleman proxy servers.

---

## 1. Music Playback
- **Description**: Gapless, high-resolution direct-to-device audio streaming with instant playback response and Argon "Second Look" non-blocking source racing.
- **Platform Availability**: Windows Desktop, Android Phone & Tablet.
- **Relevant Settings**: `wiFiQuality`, `cellularQuality`, `preferLosslessCopy`, `bitPerfectEnabled`.
- **Known Limitations**: Live stream scrubbing is locked to real-time.

## 2. Mini-Player
- **Description**: Responsive docked player bar (desktop) and floating bottom card (mobile) with progress scrubbers, play/pause morphing animations, skip controls, and heart-burst like toggle.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `hideVolumeBar`, `playNextOnSwipe`.
- **Known Limitations**: Mobile mini-player collapses during full-screen modal sheets.

## 3. Now-Playing Screen
- **Description**: Immersive full-screen view featuring dynamic album art extraction, ambient radial canvas glow, synchronized lyric telemetry, real-time Bit-Perfect/Lossless signal path chip, and gesture dismissals (swipe down to dismiss, swipe left/right to skip).
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `fullscreenCoverArt`, `dynamicArtTheming`, `dynamicArtIntensity`.
- **Known Limitations**: High dynamic intensity can decrease battery performance on older GPU hardware.

## 4. Queue Management
- **Description**: Dynamic FIFO playback queue supporting manual reordering, individual track removal, swipe-to-remove, and insert-next capability.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `savedQueueState`, `dontRepeatCurrentSession`.
- **Known Limitations**: Reordering very large queues (>1,000 tracks) may briefly lag on low-end mobile devices.

## 5. Autoplay
- **Description**: Continues seamless music playback when the user queue exhausts by querying related catalog recommendations based on acoustic profile and primary artist.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `autoplay`.
- **Known Limitations**: Requires an active internet connection to query related tracks when playing cloud tracks.

## 6. Liked Songs
- **Description**: Instant SQLite-backed local favorites collection with optimistic heart-burst UI feedback and offline persistence.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `smartDownloadsLikedSongs`.
- **Known Limitations**: Local library tracks moved or deleted from disk remain marked as liked until database rescan.

## 7. Playlists
- **Description**: Create, rename, delete, and curate custom playlists. Supports adding tracks from search results, album views, and imported third-party files.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Storage & Library settings.
- **Known Limitations**: Playlist reordering is saved per session order index.

## 8. Home Screen
- **Description**: Curated music hub displaying "Made For You", "Trending", "New Releases", "Personalized Mixes", and quick-launch AI DJ Session banners.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `recentSearches`, `themeMode`.
- **Known Limitations**: Stale-while-revalidate cache displays cached shelves if offline.

## 9. Explore Screen
- **Description**: Clean visual genre browsing matrix with real-time text filter and zero cluttered promotional video shelves.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: None.
- **Known Limitations**: Requires network connectivity for full catalog explore feeds.

## 10. Genres
- **Description**: Comprehensive 24-genre catalog (Rock, Jazz, Hip-Hop, Classical, Ambient, Electronic, Metal, Indie, etc.) with personalized affinity tagging and onboarding taste profile selection.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `workOutGenres`, Taste Profile.
- **Known Limitations**: Onboarding genre selection requires at least 3 selections for optimal initial seeding.

## 11. Artists and Albums
- **Description**: Rich dedicated screens showcasing verified artist discography, top tracks, singles, EPs, album releases, and clickable featured artist credits (`ClickableArtistText`).
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `coverQuality`.
- **Known Limitations**: Artists with generic common names may occasionally return collated discographies from public metadata providers.

## 12. Music Recommendations
- **Description**: On-device multi-factor recommendation engine combining listening history events, skipped track penalties, genre weights, and artist affinity seeds.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Taste Profile modal, Replay statistics.
- **Known Limitations**: Needs at least 5 played tracks to build initial statistical confidence.

## 13. AI DJ Session
- **Description**: Autonomous conversational music companion offering 7 mood vibes (`favorites`, `energetic`, `chill`, `focus`, `nostalgia`, `discover`, `custom`), interactive spoken transition commentary, futuristic animated DJ orb, and dynamic queue replenishment.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Custom vibe natural language prompt.
- **Known Limitations**: Custom vibe mode generates search queries from natural language text; highly abstract queries may yield broader musical interpretations.

## 14. Audio Engine
- **Description**: Native Rust audio pipeline powered by Symphonia decoders, Rodio streaming output, and Rubato sample rate conversion, integrated via `flutter_rust_bridge`.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `outputPrecision32Bit`, `bitPerfectEnabled`, `preferLosslessCopy`.
- **Known Limitations**: Platform audio device switching during active playback triggers automatic stream re-route.

## 15. Output Precision
- **Description**: Switch between studio-grade 32-bit IEEE 754 floating-point DSP processing and bit-perfect 16-bit integer PCM output with TPDF triangular dither.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `outputPrecision32Bit`.
- **Known Limitations**: Hardware DAC must natively accept 32-bit float packets to bypass OS kernel mixing.

## 16. Equalizer (EQ)
- **Description**: 10-band parametric biquad equalizer with $\pm12\text{ dB}$ per-band gain controls, pre-gain normalization, bass & treble shelving filters, and built-in genre presets (Acoustic, Bass Boost, Classical, Electronic, Rock, Vocal).
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `eqEnabled`, `eqGains`, `eqPreset`, `bassGain`, `trebleGain`.
- **Known Limitations**: Equalizer is automatically bypassed when Bit-Perfect mode is active to preserve pristine source integrity.

## 17. Stereo & Spatial Audio
- **Description**: Real-time binaural spatial audio virtualizer using head-related cross-feed delay network and subtle room ambience simulation for immersive headphone listening.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `spatialAudio`.
- **Known Limitations**: Spatial virtualization is designed primarily for headphones and should be disabled on multi-speaker surround setups.

## 18. Music Sources & Hierarchy
- **Description**: Multi-tiered catalog resolver prioritizing:
  1. Local Library (Bit-perfect FLAC/ALAC)
  2. Subsonic / Navidrome Self-Hosted Servers
  3. Studio 320kbps AAC (JioSaavn CDN via pure-Dart DES ECB cipher)
  4. High-Bitrate Opus 160kbps (YouTube Music CDN)
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `sourcesOrder`, `localLibraryEnabled`, `subsonicEnabled`, `youtubeEnabled`.
- **Known Limitations**: Subsonic server access requires valid URL, username, and token.

## 19. Synchronized Lyrics
- **Description**: Real-time syllable and line-synced lyric viewer powered by LRCLIB and embedded ID3 tags, with smooth auto-scroll and unfocused line blurring.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `syncedLyrics`, `blurUnfocusedLyrics`.
- **Known Limitations**: Instrumental and obscure indie tracks may not have community-synced LRC files.

## 20. Downloads & Offline Playback
- **Description**: Encrypted on-device caching of audio streams with automatic disk cleanup when cache reaches user-configured threshold.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `songCacheLimitMb`, `downloadWifiOnly`, `cachedSongsFolder`.
- **Known Limitations**: Offline playback requires tracks to have been previously downloaded or cached.

## 21. Account Management
- **Description**: Google / YouTube Music sign-in via OAuth2 / PKCE for library synchronization, accompanied by complete session wiping on sign-out and guest mode support.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Account sign-in/out buttons in Settings.
- **Known Limitations**: Guest mode does not sync user-curated cloud playlists.

## 22. Discord Rich Presence
- **Description**: Windows desktop Discord RPC over local named pipes (`\\.\pipe\discord-ipc-0..9`), displaying live track title, artist, album art, playback status, and an interactive "Visit ArgonMusic" button to `https://argonmusic.vercel.app`.
- **Platform Availability**: Windows Desktop.
- **Relevant Settings**: `discordRichPresence`, `discordRpcHideDetails` (Incognito mode).
- **Known Limitations**: Discord desktop app must be running locally on the same user session.

## 23. YouTube Music Playlist Import
- **Description**: Imports playlists via link (`music.youtube.com`, `youtube.com/playlist?list=...`), playlist ID, CSV text (Soundiiz/TuneMyMusic/Takeout), or JSON text, mapping to catalog tracks with fuzzy confidence rating and SQLite export.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Import dialog accessible in Settings and Library.
- **Known Limitations**: Very long playlists (>500 tracks) may take 10-15 seconds to fuzzy-match against streaming APIs.

## 24. Android Platform Features
- **Description**: Android Foreground Service (`ArgonMediaService`) with `MediaSessionCompat`, lock-screen transport controls, `NotificationCompat.MediaStyle`, system audio focus management (ducking on alerts, pausing on phone calls), and CPU wake lock protection.
- **Platform Availability**: Android (API 26 to 34+).
- **Relevant Settings**: Android System Notification settings.
- **Known Limitations**: Aggressive battery saver modes on certain vendor skins (MIUI, ColorOS) may require disabling battery optimization for continuous 24/7 background playback.

## 25. Windows Platform Features
- **Description**: Windows Acrylic & Mica liquid glass effects, Discord Rich Presence named pipes, custom title bar with window controls, WASAPI exclusive mode support, and keyboard media keys integration.
- **Platform Availability**: Windows 10 & 11 (64-bit).
- **Relevant Settings**: `liquidGlass`, `highPerformanceMode`.
- **Known Limitations**: Windows 10 versions prior to build 19041 do not support Mica backdrop blur.

## 26. Settings & Customization
- **Description**: Clean organized settings matrix covering Display & Performance, Audio Quality, Playback & DAC, Integrations, Downloads, Lyrics, Local Music, Storage, and Data Export/Import.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: Search bar in Settings with keyword routing.
- **Known Limitations**: Changing audio balance or hardware output devices during active playback resets buffer position.

## 27. Privacy & Security
- **Description**: Decentralized client architecture with zero analytics telemetry, zero middleman tracking proxies, on-device encrypted token storage, Discord Incognito mode, and clean session wipe on sign-out.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `discordRpcHideDetails`.
- **Known Limitations**: None.

## 28. Performance & Optimization
- **Description**: Sub-300ms application cold start, 40MB raster image memory budget, SQLite WAL mode with 64MB memory page cache, prepared statement caching, and isolated `RepaintBoundary` widgets on continuous playback scrubbers.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `highPerformanceMode`, `reduceMotion`, `reduceTransparency`.
- **Known Limitations**: None.

## 29. Google Gemini AI Features
- **Description**: Deep music intelligence powered by Google Gemini API (`gemini-3.8-flash`, `gemini-3.5-flash-lite`, `gemini-4-hydrogen`):
  1. **Gemini Track Insights**: Multimodal musical analysis dialog dissecting lyrical stories, symbolic narrative, acoustic mood radar (Energy, Valence, Acousticness, Danceability), and artist/production lore.
  2. **Dynamic AI DJ Banter**: Contextual radio host transitions, introducing upcoming tracks with artist trivia and smooth musical transitions matching the listening vibe.
  3. **Natural Language Prompt Mix**: Transforms freeform, evocative descriptions (e.g. "rainy Tokyo cafe 1988") into structured playlist recipes with optimized catalog search queries.
  4. **Settings Management**: In-app API key configuration, model selection dropdown, live connectivity test, and individual feature toggles with zero-crash offline heuristic fallback.
- **Platform Availability**: Windows Desktop, Android.
- **Relevant Settings**: `geminiApiKey`, `geminiModel`, `geminiAiDjEnabled`, `geminiInsightsEnabled`, `geminiPromptMixEnabled`.
- **Known Limitations**: Requires user-provided Gemini API key (free tier available at `aistudio.google.com`) or `GEMINI_API_KEY` environment variable; offline mode gracefully falls back to deterministic heuristics.
