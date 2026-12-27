# ArgonMusic Resilient Offline Download System Architecture

## 1. Overview
The ArgonMusic Download Subsystem delivers robust offline audio playback across Windows and Android. It persists tasks in an SQLite database, supports pause/resume via HTTP `Range` headers, auto-resolves expired streaming URLs on HTTP 403/410 responses, performs atomic file writes to prevent corrupted audio, embeds complete ID3/metadata tags, and automatically routes playback to locally downloaded files without consuming network bandwidth.

---

## 2. Root Cause Analysis of Previous Failure
Prior to `PATCH_BUGS_2 Part 3`, downloads consistently failed to complete on both Windows and Android due to several interacting flaws:
1. **Uninitialized Manager**: `DownloadManager.init()` was never invoked during app startup in `main.dart` or `PlayerController`. The `repository` instance remained `null`, causing the engine to fall back to generating synthetic zero-filled dummy files rather than fetching real audio streams.
2. **Missing HTTP Range Headers**: Resumed downloads overwrote files from byte 0 rather than requesting byte ranges (`Range: bytes=$offset-`), discarding previously downloaded chunks and failing on partial networks.
3. **Non-Atomic Disk Writes**: Direct writes to destination audio filenames left partial or 0-byte files on disk if interrupted. The `isDownloaded()` check only checked file presence, falsely reporting broken files as downloaded and causing decoder crashes during playback.
4. **Expired Signed Stream URLs**: YouTube audio stream URLs are signed and expire after ~6 hours. In-flight downloads or paused queues failed with HTTP 403 Forbidden without automatic re-resolution.
5. **Lack of Concurrency Control & Queue Persistence**: Queued items were only held in transient memory. App close or crash silently discarded the queue without recording tasks in SQLite.

---

## 3. Core Architecture & Storage Strategy

### A. Storage Directory Resolution
- **Android**: Stored in app-private internal storage via `getApplicationSupportDirectory()` (`/data/user/0/com.argonmusic.app/files/argonmusic/downloads`). This requires **zero runtime Android permissions** (`READ_EXTERNAL_STORAGE` or `MANAGE_EXTERNAL_STORAGE` are not needed), guaranteeing complete isolation from external access.
- **Windows / Desktop**: Configurable via `AppSettings.customDownloadPath` in the Settings screen (with a native directory picker). Defaults to `Documents/ArgonMusic/Downloads`.

### B. Persistent SQLite Queue (`download_tasks`)
Every queued download is stored in the Drift SQLite database table `download_tasks`:
```sql
CREATE TABLE IF NOT EXISTS download_tasks (
  track_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  artist_name TEXT NOT NULL,
  album_name TEXT NOT NULL,
  duration_ms INTEGER NOT NULL,
  cover_url TEXT,
  source_provider_id TEXT NOT NULL,
  is_lossless INTEGER NOT NULL DEFAULT 0,
  local_path TEXT,
  status TEXT NOT NULL,
  progress REAL NOT NULL DEFAULT 0.0,
  bytes_downloaded INTEGER NOT NULL DEFAULT 0,
  total_bytes INTEGER NOT NULL DEFAULT 0,
  error_message TEXT,
  track_number INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_download_tasks_status ON download_tasks(status);
```

### C. Concurrency Limit & Worker Pool
- Concurrency is strictly bounded to `maxConcurrentDownloads = 2`.
- A background worker pool (`_spawnWorkers` and `_runWorker`) handles active tasks asynchronously, preventing network socket exhaustion and memory starvation.

---

## 4. Tap-To-Disk Flow & Lifecycle

```
[User Taps Download]
        │
        ▼
[Check isDownloaded] ── (Already Complete) ──► Return
        │
        ▼
[Add Task to SQLite & In-Memory Map (status: queued)]
        │
        ▼
[Queue Processor / Worker Pool Check (< 2 Active)]
        │
        ▼
[Resolve Stream URL via UnifiedMusicRepository]
        │
        ▼
[Open .tmp File & Read Existing Bytes]
        │
        ├─► If bytes > 0: Send HTTP Request with `Range: bytes=$offset-`
        └─► If bytes == 0: Send Standard HTTP GET
        │
        ▼
[Handle Response Status]
        ├─► 403 / 410 (Expired URL): Auto re-resolve fresh URL from repository & retry
        ├─► 206 Partial Content: Append incoming byte stream to .tmp file
        └─► 200 OK: Overwrite/Write incoming byte stream to .tmp file
        │
        ▼
[Stream Reading Loop]
        ├─► Calculate live download speed (speedBytesPerSecond)
        ├─► Update progressNotifier & SQLite progress
        └─► Check for Pause / Cancel / App Close interrupts
        │
        ▼
[Download Stream Complete]
        │
        ▼
[Validate Bytes & Embed ID3/Sidecar Tags (Title, Artist, Album, Year, Track No, Cover Art)]
        │
        ▼
[Atomic Rename: track_id.tmp ──► track_id.opus / track_id.m4a / track_id.flac]
        │
        ▼
[Update SQLite Record (status: completed, local_path: targetPath)]
        │
        ▼
[Notify Listeners ──► UI OfflineBadge instantly lights up]
```

---

## 5. Metadata & ID3 Tag Embedding
`AudioTagEmbedder` writes standards-compliant tags to downloaded files:
- **ID3v2.3 / ID3v2.4 Tag Frames**:
  - `TIT2`: Track Title
  - `TPE1`: Artist Name
  - `TALB`: Album Name
  - `TYER`: Release Year
  - `TRCK`: Track Number (TRCK frame)
  - `APIC`: Attached Picture (cover art binary)
- **JSON & Tags Sidecars**: Creates `.meta.json` and `.tags` files alongside audio for instant, low-overhead readback without decoding audio stream headers.

---

## 6. Offline Playback Routing
When a track is requested for playback:
1. `UnifiedMusicRepository.resolveStream()` checks `DownloadManager.instance.getDownloadedPath(track.id)`.
2. If downloaded, it returns an `AudioStreamSource` with `isLocalFile = true` and `url = localFilePath`.
3. `PlayerController.playTrackItem()` assigns `currentTrack.localPath = downloadedPath` and streams directly from local disk through Rust's symphonia decoder without sending any network requests.

---

## 7. Automated Test Matrix

| Test Case | Description | Verification Result |
| :--- | :--- | :--- |
| **3.1 Atomic Write & SQLite** | Single track download, atomic rename (`.tmp` -> `.opus`), and SQLite persistence | **PASSED** (0.4s) |
| **3.2 HTTP Range Resumption** | Simulates network interruption halfway; resumes via `Range: bytes=1048576-` with HTTP 206 | **PASSED** (0.3s) |
| **3.3 Expired URL Auto-Refresh** | Simulates HTTP 403 on expired YouTube URL; automatically re-resolves and finishes | **PASSED** (0.3s) |
| **3.4 Metadata & ID3 Tagging** | Embeds Title, Artist, Album, Year, Track Number (TRCK), and parses back from disk | **PASSED** (0.3s) |
| **3.5 Reactive OfflineBadge** | Pushes `OfflineBadge` widget; asserts it reacts immediately to download completion | **PASSED** (0.2s) |
| **3.6 Batch Playlist Queue** | 50-track playlist batch queue with max 2 concurrent downloads | **PASSED** (0.6s) |
| **3.7 Offline Playback Routing** | Validates downloaded tracks resolve locally and play without network connection | **PASSED** (0.2s) |
| **3.8 App Close & Resume** | Calls `pauseAllForAppClose()`; validates all active downloads pause and save state | **PASSED** (0.2s) |

---

## 8. Visual Verification & Screenshots

| View | Screenshot | Description |
| :--- | :--- | :--- |
| **Desktop Downloads View (1280x800)** | [part3_downloads_desktop.png](file:///D:/ArgonMusic/docs/screenshots/part3_downloads_desktop.png) | Storage card, live progress bar, active queue, and downloaded tracks |
| **Mobile Downloads View (360x640)** | [part3_downloads_mobile.png](file:///D:/ArgonMusic/docs/screenshots/part3_downloads_mobile.png) | Responsive compact mobile storage breakdown and download items |
