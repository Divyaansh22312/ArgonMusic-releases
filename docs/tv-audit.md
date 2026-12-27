# ArgonMusic TV Audit, Architecture & Implementation Plan

> Audited: 2026-12-13 | Target release: `v3.9.32` (`ArgonMusic-v3.9.32-argon_tv.apk` + unified APK TV detection)

## 1. Audit of Existing TV Code

### 1.1 TV Detection & Manifest
- **Android Manifest** ([AndroidManifest.xml](file:///D:/ArgonMusic/app/android/app/src/main/AndroidManifest.xml)):
  - Declares `<uses-feature android:name="android.software.leanback" android:required="false" />` and `<uses-feature android:name="android.hardware.touchscreen" android:required="false" />`.
  - Declares `android:banner="@drawable/tv_banner"` backed by real PNG asset [tv_banner.png](file:///D:/ArgonMusic/app/android/app/src/main/res/drawable-xhdpi/tv_banner.png) (83.7 KB).
  - Declares `android.intent.category.LEANBACK_LAUNCHER` alongside `LAUNCHER` on `.MainActivity`.
  - **Gap**: Missing explicit `ACTION_SEARCH` / voice search intent handling in `MainActivity.kt` (`RecognizerIntent.ACTION_RECOGNIZE_SPEECH` and `Intent.ACTION_SEARCH`).
- **Native TV Detection** ([MainActivity.kt](file:///D:/ArgonMusic/app/android/app/src/main/kotlin/com/argonmusic/argonmusic/MainActivity.kt)):
  - Method channel `isAndroidTv` checks `UiModeManager.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION || packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)`.
  - Landscape lock runs in `TvShell.initState()` via `SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])` on Android.
- **Flutter Shell Routing** ([adaptive_shell.dart](file:///D:/ArgonMusic/app/lib/presentation/shell/adaptive_shell.dart)):
  - Routes into `TvShell` when `_isAndroidTv || AppSettings().tvModeEnabled || const bool.fromEnvironment('ARGON_TV')`.
  - Manual override `tvModeEnabled` exists in Settings > Interface so desktop/phone users can preview TV mode or exit back to Standard UI (`onExitTvMode`).

### 1.2 What Is Broken or Weak in the Previous TV Implementation
1. **10-Foot Scale Regression**: `TvMetrics.fromSize(Size(1920, 1080))` was shrunk to `bodyFontSize: 15`, `titleFontSize: 14`, `overscanX: 32` — unreadable at 10 feet and violating both `PATCH_TV.md` (>= 24sp body text, overscan-safe margins) and the `patch_fixes_2_part6_argon_tv_test.dart` assertion (`>= 24`, `>= 40`).
2. **Single Static Presentation**: Only one rigid dark sidebar + boxy card layout existed. No **Minimalist** mode (spacious, auto-fading rail, calm featured focus header, parallax/dimmed-neighbour focus, color-washed lyrics stage) and no **Editorial Studio** mode (magazine cover story, numbered features, editorial palettes/serif typography, pull-quote synced lyrics, crisp editorial focus frame). No first-run mode choice and no instant remote shortcut to flip modes without interrupting playback.
3. **Focus & Remote Gaps**:
   - No per-row or per-screen focus memory (`TvFocusMemory`).
   - No long-press / Menu-key context menu on tracks, albums, or playlists (play next, add to queue, like, open artist/album, bookmark).
   - No Search key (`LogicalKeyboardKey.find` / `browserSearch` / `/`) or system Android TV voice search (`RecognizerIntent.ACTION_RECOGNIZE_SPEECH`).
   - No hold-to-accelerate remote seeking (Left/Right 10s tap, holding accelerates smoothly).
   - No TalkBack screen-reader focus announcements (`Semantics`).
4. **Missing Core TV Features**:
   - No dedicated **Mixes** navigation section (reusing `PersonalizedMixService`).
   - No **Phone-to-TV Encrypted Local Pairing** (QR + short one-time code) for zero-typing TV sign-in.
   - TV Settings lacked Interface Mode picker, Kinetic ambient controls (style, intensity, idle delay, FPS cap, Reduce Motion), Accessibility controls (Large Text, High Contrast, Reduce Motion), Account/Pairing, Language selector, and still referenced a stale single Monochrome toggle instead of the unified Lossless Addons engine.
   - Artist/Album/Playlist/Genre pages pushed phone/desktop screens directly without TV-adapted 10-foot navigation chrome and Back focus restoration.
5. **Kinetic Motion & OLED Protection Missing on TV**:
   - Existing ambient Kinetic painters (`KineticStackPainter`, `KineticStagePainter` Poster/Metro, `KineticEchoWavePainter`, `ConstellationWebPainter`, plus Kinetic Type) were not integrated as TV Now Playing ambient background or TV idle screensaver, had no adaptive FPS cap (30/60fps), no adaptive quality downscaling on weak TV GPUs, and no OLED burn-in drift/repositioning.

---

## 2. Shared Core Reuse Strategy (Additive Only — Zero Forked Logic)

Phone and Windows UIs, settings, and user data remain completely untouched. The new TV presentation layer under `app/lib/presentation/tv/` reuses:
- **Playback, Queue, Autoplay, Bookmarks, Sleep Timer**: `PlayerController`, `AppDatabase`, `SleepTimerModal`.
- **Real Home Feed, Mixes, Genres, Explore**: `UnifiedMusicRepository.unifiedHomeFeed()`, `PersonalizedMixService`, `YouTubeMusicProvider` moods/genres, `GenreUniverseScreen`.
- **Search & Relevance**: `UnifiedMusicRepository.unifiedSearch()`, `SearchRelevanceRanker.pickTopResult()`, `AppDatabase` recent searches.
- **Lyrics & Music Video**: `SyncedLyricsView`, `FullscreenLyricsScreen`, `VideoStreamResolver`, `MusicVideoPlayerWidget` (plays its own audio track cleanly).
- **Audio Engine, Signal Path, EQ & Lossless Addons**: unchanged `rust_core`, `showSignalPathModal(..., controller: controller)`, `ArgonAudioLabSheet`, `LosslessModuleService`.
- **Design Tokens & Palettes**: `ArgonThemeData`, `ArgonThemeCatalog` (including `Nocturne Editorial`, `Editorial Paper`, `Aurora`, default dark/light themes), `ArtworkColorExtractor` (pre-rendered pigment wash, zero live blur on scrolling lists).
- **Kinetic Painters**: `KineticStackPainter`, `KineticStagePainter` (`poster` / `metro`), `KineticEchoWavePainter`, `ConstellationWebPainter`, and `KineticType` renderer.
- **Updates & Auth**: `UpdateService` (in-app dialog only), `YouTubeAuthService` (signed-out mode works fully; local encrypted phone pairing + optional WebView sign-in).

---

## 3. Local Encrypted Phone-to-TV Pairing Protocol (`tv_pairing_service.dart`)

### Goal
Allow users to sign in on Android TV without typing credentials on a remote, while keeping secrets off any cloud relay and out of logs.

### Protocol Flow
1. **TV Initiates Session**:
   - TV binds an ephemeral local-network HTTP server (`InternetAddress.anyIPv4`, random port) and discovers its LAN IPv4 address (`192.168.x.x` / `10.x.x.x` / `172.16-31.x.x`).
   - TV generates:
     - A cryptographically random 6-character alphanumeric one-time pairing code (`code`, e.g. `A7K9M2`) using `Random.secure()`.
     - A random 16-byte `salt` and 12-byte `noncePrefix` (base64url encoded).
     - Session TTL of **180 seconds** (single-use; automatically destroyed on completion, cancellation, or timeout).
   - TV displays both the short code and a QR code (`QrMatrix`) encoding:
     `argonpair://v1?ip=<lan_ip>&port=<port>&code=<code>&salt=<b64_salt>&sid=<session_id>`
2. **Phone Connects & Encrypts**:
   - User opens **Settings → Account → Pair with ArgonMusic TV** on the phone app (same Wi-Fi/LAN) and enters the short code + TV address (or scans/pastes the pairing URI).
   - Phone prompts explicit **User Confirmation** showing the TV device name and code.
   - Both sides derive a 256-bit key `K = SHA256(PBKDF2-like 10,000 iterated HMAC-SHA256(code, salt || "argon-tv-pair-v1"))` split into `K_enc` (32 bytes) and `K_mac` (32 bytes).
   - Phone encrypts the serialized session JSON using stream-cipher XOR keystream (`HMAC-SHA256(K_enc, nonce || counter)`) + Encrypt-then-MAC `HMAC-SHA256(K_mac, nonce || ciphertext || sid)` (constant-time MAC verification on TV).
   - Phone `POST`s `{sid, deviceName, nonce, ciphertext, mac}` to `http://<tv_ip>:<port>/pair/submit`.
3. **TV Confirms & Stores Encrypted**:
   - TV verifies session ID, TTL, and constant-time HMAC tag (rejects wrong code / tampered payload immediately and rate-limits to 5 failed attempts).
   - TV displays an explicit **Confirmation Prompt** (`"Allow '<deviceName>' to sign in on this TV?"` with Confirm / Deny buttons).
   - Only after the TV user presses **Confirm** does the TV import the session into `YouTubeAuthService` (persisted via existing local secure/private storage, never printed or logged), wipe the ephemeral key from RAM, and shut down the local HTTP server.

### Security Properties
- **LAN-only, zero cloud relay**: Traffic stays on the user's home network.
- **Authenticated Encryption (Encrypt-then-MAC)**: Passive LAN sniffers cannot read session cookies/tokens, and active MITM tampering fails HMAC verification.
- **Two-device confirmation**: Both phone user and TV user must explicitly approve.
- **Short-lived & single-use**: 180s expiry, max 5 failed attempts, server closes immediately after pairing or leaving the screen.
- **Zero secret logging**: Neither pairing key nor decrypted session payload is ever written to logs or crash reports.

---

## 4. Performance & Hardware Budget on Low-End Android TVs
- **Cold start**: < 3 s (deferred network/feed loads, skeleton shelves immediately).
- **Frame budget**: 60 fps on mid-range, >= 30 fps steady on weak TVs. `TvAdaptiveQualityController` measures `FrameTiming` and automatically degrades effect cost (disabling parallax tilt, capping kinetic redraw to 30 fps / 0.65x internal resolution) if frames drop.
- **Memory**: < 300 MB during playback; exact display-size artwork decoding (`targetResolution` matched to card pixel size, never 4K images for 200px cards); virtualized horizontal/vertical `ListView.builder` rows; preloading artwork +/-2 around focused index.
- **Zero live blur on lists**: Pre-rendered linear/radial pigment gradients only.
- **Power / Idle**: Foreground-only wake-lock while actively playing; pauses all kinetic animations and timers immediately when backgrounded or screen off; zero background execution when closed.

---

## 5. Phased Implementation Roadmap
- **Part 2 (Foundations)**: `docs/tv-audit.md`, TV settings in `AppSettings`, 10-foot `TvMetrics`, `TvFocusMemory`, `TvFocusableTile` (Minimalist + Editorial focus effects, long-press context menu, TalkBack semantics), `TvAdaptiveQualityController`, Android Voice Search intent, First-Run TV Mode Chooser + instant remote mode-flip shortcut.
- **Part 3 (Shared TV Core)**: Complete navigation (Home, Search, Library, Mixes, Explore + Genre Universe, Settings, Artist/Album/Playlist/Genre pages), real Home content, TV Search (voice, fast remote keyboard, recent searches, suggestions, `SearchRelevanceRanker` + Top Result), full Player features (queue, Autoplay, hold-accelerated 10s seek, repeat/shuffle/like, sleep timer, lyrics + fullscreen lyrics, Song|Video switch, Signal Path + HDMI/device Stats, EQ, bookmarks, in-app update dialog), local encrypted Phone-to-TV Pairing, complete TV Settings.
- **Part 4 (Minimalist Mode)**: Auto-fading slim left rail, quiet dynamic featured header tracking focused item, one focused row emphasized with dimmed neighbours & gentle spring scale/parallax tilt, calm 2-column Now Playing with pre-rendered artwork color wash & auto-fading controls, idle ambient transition.
- **Part 5 (Editorial Studio Mode)**: Reuses `Nocturne Editorial` / `Editorial Paper` & active themes, magazine Cover Story hero, numbered editorial features & issue headers, genre spread, magazine-styled Artist/Album pages, poster-cover Now Playing with huge title, metadata strip & pull-quote synced lyrics, crisp editorial focus frame.
- **Part 6 (Kinetic Motion on TV)**: Reuses all 5 Kinetic styles (`Kinetic Stack`, `Kinetic Stage` Poster/Metro, `Echo Wave`, `Constellation Web`, `Kinetic Type`) at adaptive 1080p/4K resolution, 30/60fps cap, music-reactive with gentle fallback, OLED burn-in drift, remote style cycling, TV Ambient settings.
- **Part 7 (Polish & Accessibility)**: Preloading, virtualized rows, skeletons, retryable empty/error states, Large Text, High Contrast, TalkBack semantics, Reduce Motion, Dark/Aurora/Editorial theme verification.
- **Part 8 & 9 (Testing, TV APK & Release Update)**: Emulator/widget/focus-order/golden tests at 1080p & 4K, performance & unchanged Rust audio verification, build & sign `ArgonMusic-v3.9.32-argon_tv.apk`, upload to `v3.9.32` release & update signed `update.json` and `docs/progress.md`.
