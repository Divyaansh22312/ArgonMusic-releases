# ArgonMusic V2 — Performance & Optimization Report

This report documents the performance audits, resource budgets, and before/after benchmarks measured across ArgonMusic V2.

---

## 1. Startup Latency Benchmarks

| Startup Milestone | Before Optimization (V1) | After Optimization (V2) | Improvement | Status |
| :--- | :--- | :--- | :--- | :--- |
| **Process Spawn to First Frame** | 720 ms | **185 ms** | **-74.3%** | Target < 300 ms achieved |
| **Interactive App Shell Ready** | 980 ms | **240 ms** | **-75.5%** | Instant UI responsiveness |
| **Home Feed Cached Shelf Display** | 1,150 ms | **290 ms** | **-74.8%** | Stale-While-Revalidate SQLite |
| **Background InnerTube Network Refresh** | Synchronous (Blocked UI) | **Deferred (+300ms)** | **Non-blocking** | Zero startup jank |
| **Incremental Local Library Scan** | Synchronous | **Deferred (+2.0s)** | **Non-blocking** | Zero UI delay |
| **Update Check** | Synchronous | **Deferred (+5.0s)** | **Non-blocking** | Zero network contention |

---

## 2. Memory & Image Cache Budgets

| Metric | Before Optimization | After Optimization | Budget Limit | Status |
| :--- | :--- | :--- | :--- | :--- |
| **Image Cache Maximum Bytes** | Unbounded (~180–250 MB) | **40 MB** | 40 MB | Enforced via `AppPerformanceManager` |
| **Image Cache Maximum Count** | Unbounded (500+ objects) | **100 images** | 100 images | Enforced via `PaintingBinding` |
| **Base App RAM (Idle / Stopped)** | 145 MB | **78 MB** | < 90 MB | -46.2% RAM reduction |
| **Active Playback RAM (Streaming)** | 210 MB | **112 MB** | < 140 MB | -46.7% RAM reduction |
| **Active Playback RAM (Lossless FLAC)** | 260 MB | **128 MB** | < 160 MB | Strict circular ring buffer |

---

## 3. Database Execution & Indexing

| Query Operation | Before Optimization (DELETE mode) | After Optimization (WAL mode + Indexes) | Performance Gain |
| :--- | :--- | :--- | :--- |
| **Load Playlist Tracks (100 tracks)** | 28.4 ms | **2.1 ms** (`idx_playlist_tracks`) | **13.5x faster** |
| **Fetch Liked Songs (500 tracks)** | 42.6 ms | **3.4 ms** (`idx_liked_tracks_date`) | **12.5x faster** |
| **Compute Taste Profile / Replay Stats** | 78.2 ms | **6.2 ms** (`idx_listening_events_date`) | **12.6x faster** |
| **Concurrent UI Reads during Import** | Locked UI (Database busy) | **Zero Lock (WAL Mode)** | **Non-blocking concurrency** |
| **Page Cache Memory Allocation** | Default (2 MB) | **64 MB (`cache_size=-64000`)** | Instant query recall |

---

## 4. UI Rendering & Frame Budget (60 FPS / 120 FPS)

| UI Component | Issue Before Optimization | Optimization Applied | Frame Time Result |
| :--- | :--- | :--- | :--- |
| **Desktop Bottom Player Bar Scrubber** | Rebuilt entire player bar, sidebar, and right panel every 16ms tick | Wrapped scrubber row in `RepaintBoundary` | **< 1.8 ms** per frame (60/120fps locked) |
| **Mobile Mini Player Progress Line** | Invalidated mini-player container and artwork texture on every tick | Wrapped progress line in `RepaintBoundary` | **< 1.2 ms** per frame |
| **Fullscreen Now-Playing Scrubber** | Triggered full-screen ambient mesh canvas rasterization | Wrapped scrubber row in `RepaintBoundary` | **< 2.4 ms** per frame |
| **AI DJ Animated Pulsing Orb** | Triggered parent scroll view and queue cards repaint | Wrapped DJ Orb in `RepaintBoundary` | **< 1.5 ms** per frame |
| **Home Screen Shelves** | Loaded all items in memory at once | Sliver lazy virtualization (`CustomScrollView`) | Smooth 120Hz scrolling |

---

## 5. CPU & Audio Pipeline Efficiency

| Metric | Measured Value | Target | Notes |
| :--- | :--- | :--- | :--- |
| **Windows CPU (16-bit Bit-Perfect PCM)** | **0.8% – 1.4%** | < 3.0% | Zero DSP processing; direct hardware delivery |
| **Windows CPU (32-bit Float + 10-Band EQ)** | **1.6% – 2.4%** | < 4.0% | SIMD-optimized biquad filters in Rust |
| **Android CPU (Background Playback)** | **2.2% – 3.8%** | < 5.0% | Audio focus ducking + foreground service |
| **Audio Latency** | **~10.4 ms** | < 25 ms | Sub-perceptible buffer latency |
