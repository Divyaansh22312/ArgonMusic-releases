# ArgonMusic API Notes — YouTube Music, Subsonic & LRCLIB

> **Document Version**: 1.0.0
> **Purpose**: Technical specification of external audio backends and lyrics services for ArgonMusic providers.

---

## 1. Subsonic & OpenSubsonic API

### 1.1 Protocol Overview
- **Base URI**: `http(s)://<server>:<port>/rest/<endpoint>.view`
- **Standard Parameters**:
  - `v`: Protocol version (`1.16.1` recommended for high compatibility).
  - `c`: Client name (`argonmusic`).
  - `f`: Format (`json`).
  - `u`: Username.
  - `t`: MD5 authentication token: `md5(password + salt)`.
  - `s`: Random per-request salt string.

### 1.2 Core Endpoints

| Endpoint | Method | Purpose | Key Parameters |
|---|---|---|---|
| `ping.view` | GET | Connectivity & Auth Check | Standard auth params |
| `getArtists.view` | GET | List all artists alphabetically | `musicFolderId` (optional) |
| `getArtist.view` | GET | Get artist albums & tracks | `id` (Artist ID) |
| `getAlbumList2.view` | GET | Browse albums by category | `type` (`recent`, `frequent`, `newest`, `starred`), `size`, `offset` |
| `getAlbum.view` | GET | Get album metadata & tracklist | `id` (Album ID) |
| `getSong.view` | GET | Get single track metadata | `id` (Song ID) |
| `search3.view` | GET | Multi-entity search | `query`, `songCount`, `albumCount`, `artistCount` |
| `stream.view` | GET | Audio binary stream | `id`, `format=raw` (bit-perfect bypass), `maxBitRate` (0 = source) |
| `getCoverArt.view` | GET | Cover image binary | `id`, `size` |
| `getStarred2.view` | GET | Starred / Favorited music | `musicFolderId` (optional) |
| `star.view` / `unstar.view` | GET | Toggle favorites | `id` (song), `albumId`, `artistId` |
| `getSimilarSongs2.view` | GET | Recommender / Radio seed | `id`, `count` |
| `getLyricsBySongId.view` | GET | OpenSubsonic structured lyrics | `id`, `enhanced=true` |

### 1.3 Lossless Streaming Path
To ensure lossless bit-perfect streaming from Subsonic servers (Navidrome, etc.):
```http
GET /rest/stream.view?id={songId}&format=raw&v=1.16.1&c=argonmusic&f=json&u={user}&t={token}&s={salt}
```
- Setting `format=raw` ensures the server sends the raw binary container (FLAC/ALAC/WAV) without ffmpeg transcoding.
- Response header `Content-Type: audio/flac` provides stream format for Symphonia direct demuxing.

---

## 2. YouTube Music / InnerTube API & Stream Extraction

### 2.1 Architecture
The YouTube Music provider runs directly within the in-process native Rust core (`rust_core/src/innertube.rs`).
- **Engine**: Pure-Rust asynchronous client using `reqwest` and `serde_json`. No local server, no Python daemon, no port opened.
- **Client type**: Multi-tier InnerTube client contexts (`VISIONOS 1.1.2`, `IOS 21.26.4`, `ANDROID_MUSIC 7.20.51`). VisionOS returns direct unthrottled streaming URLs without requiring PO tokens for both signed-in and guest sessions.
- **Streaming & Decoding**: `HttpMediaSource` (256 KB chunked HTTP Range requests) feeding pure-Rust `opus-decoder` (for WebM/Opus) and Symphonia AAC (for M4A/AAC).
- **Auto Re-resolve**: If HTTP 403 or 410 is returned, `HttpMediaSource` automatically invokes the Rust resolver callback to fetch a fresh signed URL and resumes playback transparently.

### 2.2 InnerTube Endpoints

| Operation | InnerTube Endpoint | Client Context | Notes |
|---|---|---|---|
| Home Feed | `/youtubei/v1/browse` | `browseId: "FEmusic_home"` | Carousels, mixes, quick picks |
| Search | `/youtubei/v1/search` | `query`, `params: filter` | Filter by songs, albums, artists |
| Watch / Radio | `/youtubei/v1/next` | `videoId`, `playlistId` | Radio track queue generation |
| Artist Page | `/youtubei/v1/browse` | `browseId: channelId` | Releases, top songs, related |
| Album Page | `/youtubei/v1/browse` | `browseId: albumBrowseId` | Full track listing & credits |
| Lyrics | `/youtubei/v1/browse` | `browseId: lyricsBrowseId` | Plain text lyrics (when available) |

### 2.3 Audio Quality & Stream Resolution with yt-dlp
> [!IMPORTANT]
> YouTube Music streams are **lossy only**. Opus ~160kbps (itag 251) and AAC 128-256kbps (itag 140/141). They must NEVER be marked as "Lossless" in ArgonMusic.

- **Audio-only format selection**:
  ```python
  ydl_opts = {
      'format': 'bestaudio[ext=webm]/bestaudio[ext=m4a]/bestaudio',
      'extract_flat': False,
      'noplaylist': True,
  }
  ```
- **Stream URL Expiration**: InnerTube CDN playback URLs have an `expire` UNIX timestamp parameter (~6 hours).
- **Auto Re-resolve**: If HTTP 403 Forbidden is returned by the audio stream reader, ArgonMusic automatically invalidates the cached URL and calls `backend.resolve_stream(track_id)` to acquire a fresh URL.

---

## 3. LRCLIB Lyrics API

### 3.1 Overview
- **Base URI**: `https://lrclib.net`
- **Authentication**: None required. Client identification via `User-Agent: ArgonMusic/1.0.0 (https://github.com/argonmusic/argonmusic)` header.
- **CORS**: Enabled by default.

### 3.2 Endpoints

#### 3.2.1 Exact Metadata Lookup
```http
GET /api/get?track_name={track}&artist_name={artist}&album_name={album}&duration={seconds}
```
- **Response**:
```json
{
  "id": 182741,
  "trackName": "Song Title",
  "artistName": "Artist",
  "albumName": "Album",
  "duration": 214,
  "instrumental": false,
  "plainLyrics": "Line 1\nLine 2",
  "syncedLyrics": "[00:12.34] Line 1\n[00:15.67] Line 2"
}
```

#### 3.2.2 Fuzzy Search
```http
GET /api/search?q={query}
```
Returns list of candidate lyrics records with match scoring.

---

## 4. LRC Format Specification

### 4.1 Standard (Line-Synchronized)
```text
[mm:ss.xx] Line lyric text
```
- `mm`: Minutes (2+ digits).
- `ss`: Seconds (2 digits, 00-59).
- `xx` / `xxx`: Centiseconds (10ms resolution) or Milliseconds.

### 4.2 Enhanced (Word-Synchronized / Syllable)
```text
[00:12.50] <00:12.50> First <00:12.90> word <00:13.40> synced
```
- Line-level bracket `[mm:ss.xx]` sets initial baseline.
- Word-level angle brackets `<mm:ss.xx>` set progressive highlight timing for karaoke sweeping effect.
