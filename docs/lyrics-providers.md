# Lyrics Providers Documentation

This document describes the lyrics provider framework in ArgonMusic and documents which providers were added, skipped, or stubbed, along with the rationale.

## Provider Framework

The lyrics system uses a **waterfall/fallback architecture** where sources are queried in order until synchronized lyrics are found. The framework is implemented in `lib/domain/lyrics/lyrics_repository.dart`.

**Settings available:**
- **Source Order**: Drag to reorder the priority of providers
- **Enable/Disable**: Toggle individual providers
- **Test Button**: Verify provider health status
- **Translation Language**: Target language for lyrics translation
- **Blur Unfocused Lines**: Visual blur for non-current lyrics lines
- **Sync Offset**: Manual timing adjustment

---

## Implemented Providers (Shipped)

| Provider | Source | Sync Type | Status | Notes |
|----------|--------|-----------|--------|-------|
| **Local Sidecar .lrc** | User's own `.lrc` / `.LRC` files next to audio files | Line/Word synced | ✅ Shipped | Highest priority. Parses standard LRC, multi-timestamp, offsets, enhanced word-level tags. |
| **Embedded Tags (USLT/SYLT)** | ID3v2 (MP3), Vorbis comments (FLAC/Ogg), MP4 atoms (M4A) | Line/Word synced | ✅ Shipped | Automatic extraction via symphonia decoder metadata. |
| **OpenSubsonic / Navidrome** | Subsonic/OpenSubsonic `getLyrics` / `getLyricsBySongId` | Line/Word synced | ✅ Shipped | Only for Subsonic-sourced tracks. |
| **LRCLIB** | https://lrclib.net API | Line/Word synced | ✅ Shipped | Exact match + fuzzy fallback. Handles instrumental detection. |
| **Streaming Lyrics (InnerTube)** | YouTube Music InnerTube `getLyrics` endpoint | Line/Word synced | ✅ Shipped | Only for YouTube-sourced tracks. Uses native InnerTube client. |
| **Streaming Captions** | YouTube Music caption tracks | Line synced | ✅ Shipped | Fetched via InnerTube caption endpoints. |

---

## Wishlist Providers (Evaluated)

For each provider in the wish list, we evaluated: **documented public API availability**, **licensing terms**, and **implementation feasibility**. We only add providers with **documented, permitted public APIs**.

| Provider | Public API? | Documentation | Decision | Rationale |
|----------|-------------|---------------|----------|-----------|
| **BetterLyrics** | ❌ No | No official public API | **Stubbed** | No documented API. Reverse-engineering required. Placeholder in settings only. |
| **Genius** | ✅ Yes | https://docs.genius.com/ | **Stubbed (config only)** | API requires app registration + OAuth. Not implemented due to rate limits and attribution requirements. Placeholder in settings marked "Plain Text". |
| **KuGou (酷狗音乐)** | ❌ No | Internal Chinese API | **Skipped** | No public API. Requires Chinese phone number for access. |
| **lrc.red** | ❌ No | Community project, no official API | **Skipped** | No documented public API. |
| **BiniLyrics** | ❌ No | No public API | **Skipped** | No documented public API. |
| **PaxSenix** | ❌ No | No public API | **Skipped** | No documented public API. |
| **LyricsPlus** | ❌ No | Android app only | **Skipped** | No public API. |
| **OpenLyrics** | ❌ No | Android app only | **Skipped** | No public API. |
| **Unison** | ❌ No | Android app only | **Skipped** | No public API. |
| **Megalobiz** | ❌ No | No public API | **Skipped** | No documented public API. |
| **Musixmatch** | ✅ Yes | https://developer.musixmatch.com/ | **Stubbed (config only)** | Requires commercial API key. User-supplied key support reserved for future. Attribution required. |

---

## Implementation Details

### 1. Local Sidecar .lrc Files
- **File**: `lib/data/lyrics/local_lyrics_finder.dart`
- **Parser**: `lib/domain/lyrics/lrc_parser.dart`
- Supports: Standard LRC, millisecond precision, multi-timestamp lines, `[offset:]` header, enhanced word-level tags (`<mm:ss.xx> word`), instrumental break detection (>4s gaps).

### 2. Embedded Tags (USLT/SYLT)
- **Extraction**: Via symphonia decoder metadata in Rust core (`rust_core/src/decoder.rs`)
- **Formats**: USLT (unsynchronized) in ID3v2/MP3, SYLT (synchronized) in ID3v2/MP3, Vorbis `LYRICS` comment in FLAC/Ogg, `©lyr` in MP4/M4A.

### 3. OpenSubsonic Lyrics
- **Endpoint**: `getLyrics` (legacy) and `getLyricsBySongId` (structured)
- **Format**: XML/JSON with synchronized timestamps
- **Integration**: `lib/domain/providers/subsonic_provider.dart`

### 4. LRCLIB Client
- **File**: `lib/data/lyrics/lrclib_client.dart`
- **API**: https://lrclib.net/api/get (exact) + `/api/search` (fuzzy fallback)
- **Features**: Instrumental track detection, caching, user-agent identification

### 5. Streaming Lyrics (InnerTube)
- **Endpoint**: InnerTube `getLyrics` / `getLyricsByVideoId`
- **Integration**: `lib/domain/providers/youtube_music_provider.dart` + native Rust `ytm_get_lyrics` FFI
- **Format**: Synchronized JSON from YouTube Music catalog

### 6. Streaming Captions
- **Endpoint**: InnerTube caption tracks (`captionTracks` in player response)
- **Format**: VTT/SRV/TTML converted to line-synced lyrics
- **Integration**: Same as Streaming Lyrics

---

## Placeholder/Stubbed Providers

The following providers appear in Settings but are **not yet implemented**. They are listed as placeholders for future development:

### Genius
- **Status**: Configuration placeholder only
- **Badge**: "Plain Text"
- **Reason**: Requires API registration, OAuth, rate limits (1000 req/min), and attribution display. Implementation pending user-supplied API key support.
- **API Docs**: https://docs.genius.com/

### Musixmatch
- **Status**: Configuration placeholder only
- **Badge**: "Line Synced"
- **Reason**: Requires commercial API license and user-supplied key. Attribution mandatory. Implementation reserved for future.
- **API Docs**: https://developer.musixmatch.com/

### BetterLyrics
- **Status**: Configuration placeholder only
- **Badge**: "Plain Text" (assumed)
- **Reason**: No documented public API. Would require reverse-engineering private endpoints which violates our policy.
- **Note**: If a public API becomes available, we will evaluate.

---

## Lyrics Animations (Our Own Implementation)

We maintain our own lyrics animations per PATCH_FEATURES.md requirements:
- **Spring scroll** (`lib/presentation/widgets/lyrics/synced_lyrics_view.dart`)
- **Focus blur** (distance-based Gaussian blur for non-current lines)
- **Karaoke fill** (horizontal gradient sweep via `ShaderMask` in `lib/presentation/widgets/lyrics/karaoke_word_line.dart`)
- **Instrumental dots** (staggered sinusoidal rhythm indicator in `lib/presentation/widgets/lyrics/instrumental_dots.dart`)

**We do NOT copy another app's implementation.**

---

## Provider Test Screen

Settings includes a **"Test Lyrics Providers"** button that:
1. Queries each enabled provider with a known track
2. Reports latency, success/failure, and sync type
3. Displays health status (Healthy / Slow / Unreachable / Auth Error)

---

## Caching & Performance

- **In-memory LRU cache** per `LyricsRepository` instance (max 100 entries)
- **Timeouts**: 8s per provider, fail-fast on timeout
- **No startup cost**: Providers initialized lazily on first use
- **Automatic fallback**: Next provider queried if current fails or returns empty/unsynced

---

## Summary

| Category | Count | Notes |
|----------|-------|-------|
| **Shipped** | 6 | Local LRC, Embedded, OpenSubsonic, LRCLIB, Streaming Lyrics, Streaming Captions |
| **Stubbed (config only)** | 3 | Genius, Musixmatch, BetterLyrics |
| **Skipped** | 8 | No documented public API |

All implemented providers have documented public APIs or are user-owned data. We do not scrape web pages or reverse-engineer private endpoints.