# YouTube Music InnerTube Client & Stream Resolution Notes

**Date:** November 2026  
**Status:** Living Document  
**Scope:** Reverse-engineering findings from `yt-dlp` (2026.10.26), `ytmusicapi` (1.10+), and live InnerTube probe requests for ArgonMusic native in-app audio streaming.

---

## 1. Summary of Verified Clients & PO Token (BotGuard) Status

YouTube enforces Proof of Origin (PO Token / BotGuard) selectively based on the InnerTube client identity (`clientName` and `clientVersion`), streaming protocol, and session trust.

| Client ID | `clientName` | `clientVersion` | PO Token Required? | Direct Audio URL? | Codecs Available | Verified Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `101` | `VISIONOS` | `1.02` | **No** (when `X-Goog-Visitor-Id` provided) | **Yes** (HTTP 200/206 direct) | Opus ~160k (itag 251), AAC ~128k (itag 140), Opus 70k/50k (250, 249) | **VERIFIED LIVE** |
| `5` | `IOS` | `21.26.4` | **No** for non-premium HTTPS streams | **Yes** (Adaptive audio formats) | Opus (itag 251), AAC (itag 140) | **VERIFIED** |
| `3` | `ANDROID` | `21.26.364` | **Selective** (not required with player token) | **Yes** (Direct adaptive streams) | Opus, AAC | **VERIFIED** |
| `7` | `TVHTML5` | `7.20260707.07.00` | **No** for basic audio | **Yes** | Opus, AAC | **VERIFIED** |
| `67` | `WEB_REMIX` | `1.20260707.12.00` | **Yes** for unsigned web; **No** for signed-in Premium | Requires JS decipher when unauthenticated | Opus ~160k (or ~256k Premium AAC) | **VERIFIED** |
| `28` | `ANDROID_VR` | `1.65.10` | 403 Forbidden since 2026.08 (deprecated) | No | None | **DEPRECATED** |
| `102` | `AUTO_EMBEDDED` | `UNKNOWN` | UNKNOWN | UNKNOWN | UNKNOWN | **UNKNOWN** |

---

## 2. Dynamic Stream Resolution Workflow (Native Rust Implementation)

To resolve any YouTube Music track ID without a local server or external daemon:

```mermaid
flowchart TD
    A["Request Stream (trackId)"] --> B["1. Fetch Initial Visitor Context"]
    B --> C["GET https://www.youtube.com/watch?v={trackId}"]
    C --> D["Extract ytcfg: VISITOR_DATA & STS (Signature Timestamp)"]
    D --> E["2. Query InnerTube Player API"]
    E --> F["POST https://www.youtube.com/youtubei/v1/player?prettyPrint=false"]
    F --> G{"Status == OK & Direct URLs?"}
    G -- Yes --> H["Select Best Audio Format (itag 251 Opus 160k / itag 140 AAC 128k)"]
    G -- No (403/Login Required) --> I["Try Fallback Client: IOS / ANDROID / TVHTML5"]
    I --> J{"Fallback Success?"}
    J -- Yes --> H
    J -- No --> K["Windows Fallback: Invoke bundled yt-dlp child process (short-lived)"]
    K --> H
    H --> L["Return AudioStreamSource to Rust Audio Pipeline"]
```

### Essential Request Headers & Payload
- **Endpoint:** `https://www.youtube.com/youtubei/v1/player?prettyPrint=false`
- **Headers:**
  - `Content-Type`: `application/json`
  - `X-Youtube-Client-Name`: `101`
  - `X-Youtube-Client-Version`: `1.02`
  - `Origin`: `https://www.youtube.com`
  - `User-Agent`: `Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15`
  - `X-Goog-Visitor-Id`: `{visitor_data}` (extracted from initial page `ytcfg`)
- **Payload Structure:**
  ```json
  {
    "context": {
      "client": {
        "clientName": "VISIONOS",
        "clientVersion": "1.02",
        "deviceMake": "Apple",
        "deviceModel": "RealityDevice17,1",
        "userAgent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        "osName": "visionOS",
        "osVersion": "26.5.23O471",
        "hl": "en",
        "timeZone": "UTC",
        "utcOffsetMinutes": 0
      }
    },
    "videoId": "{videoId}",
    "playbackContext": {
      "contentPlaybackContext": {
        "html5Preference": "HTML5_PREF_WANTS",
        "signatureTimestamp": 20760
      }
    },
    "contentCheckOk": true,
    "racyCheckOk": true
  }
  ```

---

## 3. Google Account Authentication (SAPISIDHASH)

When a user signs in via the embedded WebView (music.youtube.com):
1. **Captured Cookies:** `__Secure-3PAPISID`, `SAPISID`, `SID`, `HSID`, `SSID`.
2. **Dynamic Authorization Header:**
   ```
   unix_timestamp = current_epoch_seconds()
   hash = sha1(unix_timestamp + " " + sapisid + " https://music.youtube.com")
   Authorization: SAPISIDHASH {unix_timestamp}_{hash}
   ```
3. **Storage:**
   - Windows: Encrypted with DPAPI / Windows Credential Manager.
   - Android: Encrypted with Android Keystore via `flutter_secure_storage`.
   - Never logged to console, disk, or error reports.
4. **Logout:**
   - Wipes encrypted storage and in-memory session immediately.

---

## 4. Breakage-Proofing & Remote Extractor Configuration

To protect against YouTube protocol changes without requiring app recompilation:
- The app checks a remote JSON extractor configuration on startup:
  `https://raw.githubusercontent.com/.../extractor_config.json`
- Contains:
  - Active prioritized client list (`["visionos", "ios", "android", "tv"]`)
  - Target `clientVersion` strings
  - Regex patterns for `ytcfg` extraction
- Verified with SHA-256 integrity hash.
- Auto-rollback to built-in default configuration if remote fails.

---

## 5. Stage 5.5 Live Verification Evidence & Playback Engine Integration

Live tests executed against YouTube video `dQw4w9WgXcQ` (Rick Astley - Never Gonna Give You Up) on 2026-11-08:

1. **Resolution & Direct URLs**:
   - `VISIONOS` client (`1.1.2`) returned `HTTP 200 OK`, `playability=OK`, 27 adaptive formats, 5 audio formats (direct URLs, 0 cipher URLs, 0 PO token requirement).
   - Selected format: `Opus` (itag 251, 136 kbps, 48000 Hz, container WebM) and `AAC` (itag 140, 128 kbps, 44100 Hz, container M4A).
2. **Chunked HTTP Range Streaming**:
   - `HttpMediaSource` successfully requested `bytes=0-262143` (256 KB chunks) with `Range` header and `Accept-Encoding: identity`.
   - YouTube Google Video Server (GVS) returned `HTTP 206 Partial Content` with `content-range: bytes 0-262143/3433755`.
3. **Audio Engine Decoding**:
   - Integrated pure-Rust `opus-decoder` (RFC 8251 conformant) for WebM Opus streams.
   - Retained Symphonia v0.5.4 native AAC decoder for M4A/AAC streams.
   - Both signed-in and signed-out streams decoded real float PCM samples and routed to WASAPI output device with zero errors in release mode.

---

## 6. Moods & Genres Browse & Category Endpoints (Part 10 Findings)

Verified with live InnerTube queries on 2026-11-09:

1. **Browse All Moods & Genres:**
   - **Endpoint:** `POST https://music.youtube.com/youtubei/v1/browse?prettyPrint=false`
   - **Client:** `WEB_REMIX` (`clientVersion: 1.20260707.12.00`)
   - **Payload:** `{"context": {...}, "browseId": "FEmusic_moods_and_genres"}`
   - **Response Shape:**
     `contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents`
     - Section 0: `header: "Moods & moments"`, containing `gridRenderer/items` with `musicNavigationButtonRenderer`.
     - Section 1: `header: "Genres"`, containing `gridRenderer/items` with `musicNavigationButtonRenderer`.
   - **Button Renderer Items:**
     - `buttonText/runs/0/text`: Genre or mood title (e.g. Chill, Commute, Bengali, Bhojpuri, Hindi, Rock, Pop, etc.).
     - `clickCommand/browseEndpoint/browseId`: `"FEmusic_moods_and_genres_category"`.
     - `clickCommand/browseEndpoint/params`: Base64 category continuation parameter (e.g. `ggMPOg1uX1ZEZzBvYUp0TGNI` for Bengali, `ggMPOg1uX2ZvbzNJMzJwRkFT` for Hindi).
   - **Status:** **VERIFIED LIVE**

2. **Genre Category Page:**
   - **Endpoint:** `POST https://music.youtube.com/youtubei/v1/browse?prettyPrint=false`
   - **Client:** `WEB_REMIX`
   - **Payload:** `{"context": {...}, "browseId": "FEmusic_moods_and_genres_category", "params": "<params>"}`
   - **Response Shape:**
     - Header: `header/musicHeaderRenderer/title/runs/0/text` (genre name).
     - Sections in `sectionListRenderer/contents`:
       - `musicCarouselShelfRenderer` or `musicShelfRenderer` containing:
         - "Songs" (e.g., 50 items with `musicResponsiveListItemRenderer`).
         - "Featured playlists" (e.g., 6 to 80 items with `musicTwoRowItemRenderer`).
         - "Community playlists".
         - "Albums" / "Singles".
   - **Status:** **VERIFIED LIVE**

3. **Pagination & Caching Strategy:**
   - Caching: In-memory & SQLite cache with 12-hour TTL and LRU eviction (cap 100 category entries).
   - Unverified items marked: `continuation` tokens for infinite scrolling on deep subcategories marked **UNKNOWN** (Argon fetches the top 50 songs and top 20 playlists/albums directly).

---

## 7. Search, Suggestions, Release Types & Typo Renderers (PATCH_FIXES_2 Part 1)

Verified via live InnerTube HTTP probes (`probe_ytm_search.mjs` and `tools/search_eval/fetch_snapshot.mjs`, December 2026):

1. **Search Endpoints & Filter `params`**:
   - **Endpoint:** `POST https://music.youtube.com/youtubei/v1/search?prettyPrint=false` (`WEB_REMIX` `1.20260707.12.00`)
   - **Unfiltered:** omit `params` (returns `musicCardShelfRenderer` Top Result + `itemSectionRenderer` / `musicShelfRenderer` across Songs, Videos, Artists, Albums, Playlists, Episodes, Podcasts, Profiles).
   - **Songs:** `params = "EgWKAQIIAWoMEAMQBBAJEAoQBRAV"`
   - **Videos:** `params = "EgWKAQIQAWoMEAMQBBAJEAoQBRAV"`
   - **Albums:** `params = "EgWKAQIYAWoMEAMQBBAJEAoQBRAV"`
   - **Artists:** `params = "EgWKAQIgAWoMEAMQBBAJEAoQBRAV"`
   - **Playlists:** `params = "EgWKAQIoAWoMEAMQBBAJEAoQBRAV"`

2. **Search Suggestions Endpoint**:
   - **Endpoint:** `POST https://music.youtube.com/youtubei/v1/music/get_search_suggestions?prettyPrint=false` with `{"context": ..., "input": "<query>"}`
   - **Response Shape:** `contents[]/searchSuggestionsSectionRenderer/contents[]`:
     - Section 0: `searchSuggestionRenderer` (`suggestion/runs`, `navigationEndpoint/searchEndpoint/query`)
     - Section 1 (when present): `musicResponsiveListItemRenderer` direct entity hits (e.g. `"FE!N (feat. Playboi Carti)"`, `"Song • Travis Scott • 757M plays"`, `UTOPIA`, `MUSIC_VIDEO_TYPE_ATV`).

3. **Release Type, Popularity & Typo Signals Observed**:
   - `musicVideoType` (`navigationEndpoint/watchEndpoint/watchEndpointMusicSupportedConfigs/watchEndpointMusicConfig/musicVideoType`):
     - `MUSIC_VIDEO_TYPE_ATV`: Official audio track (Songs)
     - `MUSIC_VIDEO_TYPE_OMV`: Official music video
     - `MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC`: Official source track/video
     - `MUSIC_VIDEO_TYPE_UGC`: User-generated video (covers, edits, lyric videos)
   - Popularity strings in `flexColumns` / `subtitle`: e.g. `"757M plays"`, `"283M views"`, `"109M monthly audience"`.
   - Typo renderers in `sectionListRenderer/contents` or nested inside `itemSectionRenderer/contents`:
     - `showingResultsForRenderer` (`correctedQuery/runs`, `originalQuery/runs`)
     - `didYouMeanRenderer` (`correctedQuery/runs`, `correctedQueryEndpoint/searchEndpoint/query`)
   - **Note on REA Browser Capture**: Running `rea capture-browser-scenario` against `https://music.youtube.com/search?q=fein` (Chromium `158.0.8127.108`, Evidence `ev_8448c5f5...` / `ev_42351d98...`) encountered YTM's unsupported-browser gate in headless Chromium; therefore InnerTube search structures were verified directly via live `WEB_REMIX` JSON probes (`tools/search_eval/fetch_snapshot.mjs`).




---

## 8. Music Video Counterpart Resolution, Adaptive Video Streams & Licences (PATCH_FIXES_2 Part 5)

1. **Audio-to-Video Counterpart Discovery (`/youtubei/v1/next`)**:
   - **Endpoint:** `POST https://music.youtube.com/youtubei/v1/next?prettyPrint=false` (`WEB_REMIX`)
   - **Response Shape:** `playlistPanelVideoWrapperRenderer.counterpart[].counterpartRenderer.playlistPanelVideoRenderer`:
     - Contains `videoId` and `navigationEndpoint.watchEndpoint.watchEndpointMusicSupportedConfigs.watchEndpointMusicConfig.musicVideoType` (`MUSIC_VIDEO_TYPE_OMV` for Official Music Video).
   - Tracks already carrying `MUSIC_VIDEO_TYPE_OMV` or `MUSIC_VIDEO_TYPE_UGC` play directly without extra counterpart lookup; otherwise `VideoStreamResolver.probeVideoAvailability` checks `/next` counterpart first and falls back to strict official MV/lyric search (`scoreOfficialVideoCandidate`), hiding the player `"Video"` toggle cleanly if no official video exists.

2. **Audio Master Clock Video Architecture (Priority 0 Audio Quality)**:
   - Rust audio (`PlayerController`) remains the continuous master clock and is **never** paused, downgraded, or re-routed when toggling `Song | Video`.
   - When `preferVideoOnly: true`, `VideoStreamResolver` prioritizes `streamingData.adaptiveFormats` video-only H.264 (`avc1` MP4) / VP9 streams bounded to the selected quality (`Auto`, `360p`, `480p`, `720p`, `1080p`, `Data Saver`), falling back to filtered HLS or muxed `formats`.
   - `MusicVideoPlayerWidget` initializes `VideoPlayerController` with `VideoPlayerOptions(mixWithOthers: true)`, sets video volume strictly to `0.0`, pauses video decoding when backgrounded/hidden or in Battery Saver, and corrects drift against `audioPosMs + videoAvSyncOffsetMs` via gentle speed adjustment (`0.96x` / `1.04x` for 120-350 ms drift) or seek (`> 350 ms`).

3. **Video Player & Decoder Library Licences Verified**:
   - `video_player` (`2.14.1`) / `video_player_android` (`2.13.0` ExoPlayer MediaCodec hardware decoding): **BSD-3-Clause** (permissive).
   - `fvp` (`^0.40.0` Windows D3D11/DXVA/FFmpeg hardware decoder bridge): **MIT** Dart/plugin wrapper + dynamically linked **LGPL-2.1+** `libmdk` / `ffmpeg` runtime (`mdk.dll` / `ffmpeg-*.dll`). No static GPL linking.


---

## 8. Authenticated Recap / Listening Review Endpoint (v3.8.0 Findings)

Documented from open-source `ytmusicapi` / InnerTube `v1/browse` protocol specifications (note: REA MCP tools were not attached in this session):

- **Endpoint:** `POST https://music.youtube.com/youtubei/v1/browse?prettyPrint=false`
- **Authentication:** Requires valid signed-in user cookies (`SAPISIDHASH` / browser session)
- **Payload:** `{"context": {...}, "browseId": "FEmusic_listening_review"}`
- **Response Shapes:** Contains seasonal/yearly Recap shelves (`musicShelfRenderer` and `musicCarouselShelfRenderer`) with `musicResponsiveListItemRenderer` and `musicTwoRowItemRenderer` entries for top songs, artists, and recap playlists.
- **Fallback / Enrichment:** `YouTubeMusicProvider.fetchAuthenticatedReplayStats()` queries `FEmusic_listening_review` and `FEmusic_history` in parallel, combining parsed Recap items ahead of listening history, and falls back seamlessly to local on-device SQLite `AppDatabase.getReplayStatistics()` when signed out or when seasonal recap shelves are unavailable.
- **Unverified / Seasonal Fields:** Private recap story card image URLs and year-specific promo banners vary by seasonal rollout window (**UNKNOWN** outside active seasonal window; ArgonMusic renders its own animated 14-slide Rewind story + deterministic Listening Age locally from the fetched track/artist/genre data).
