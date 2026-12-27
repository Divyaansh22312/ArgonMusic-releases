# ArgonMusic Windows Taskbar & Media Integration Specification
*(PATCH_NEW_FEATURES.md — Part 4: WINDOWS TASKBAR AND MEDIA INTEGRATION)*

## 1. Overview & Architecture
ArgonMusic integrates directly with native Windows 10 and Windows 11 desktop shell interfaces via COM (`ITaskbarList3`, `ICustomDestinationList`) and the Windows System Media Transport Controls (SMTC) API.

```mermaid
flowchart TD
    subgraph ArgonMusic App
        A[PlayerController & Downloads] --> B[WindowsIntegrationService]
        B -->|MethodChannel: com.argonmusic.app/windows_taskbar| C[Win32 C++ Runner]
    end

    subgraph Native Windows Desktop Shell
        C -->|ITaskbarList3::ThumbBarAddButtons| D[Taskbar Thumbnail Toolbar: Prev / Play-Pause / Next]
        C -->|ITaskbarList3::SetProgressValue| E[Taskbar Progress Bar: Playback & Downloads]
        C -->|ITaskbarList3::SetOverlayIcon| F[Taskbar Overlay Icon: Play Green / Pause Amber]
        C -->|ISystemMediaTransportControls| G[SMTC Overlay & Lock Screen with Live Timeline & Seeking]
        C -->|ICustomDestinationList| H[Windows Jump List: Recent Music & Quick Actions]
        
        D & G -->|User Clicks / Seeks / Keys| C
        C -->|WM_COMMAND / Native Callbacks| B
        B -->|togglePlayPause, next, seek| A
    end
```

---

## 2. System Media Transport Controls (SMTC)
ArgonMusic connects to Windows SMTC via native interop:
- **Track Metadata**: Synchronizes active song Title, Artist, Album, and Cover Artwork to the Windows volume flyout, media overlay, and lock screen.
- **Live Timeline**: Provides continuous `StartTime (0)`, `EndTime (durationMs)`, `Position (positionMs)`, and playback rate.
- **Remote Seeking**: Users can drag the playback slider directly on the Windows volume overlay or Windows lock screen (`onSeekTo` event dispatched to `PlayerController.seek()`).
- **Media Controls**: Play, Pause, Next Track, Previous Track, Stop buttons with dynamic state enabling/disabling.

---

## 3. Taskbar Thumbnail Toolbar Buttons
Hovering over the ArgonMusic icon on the Windows Taskbar reveals a live thumbnail preview with 3 hardware-accelerated interactive transport buttons:
1. **Previous Track** (`ID_THUMB_PREV = 101`): Skips to previous track in queue.
2. **Play / Pause Toggle** (`ID_THUMB_PLAYPAUSE = 102`):
   - When playing: renders Pause icon (tooltip: *"Pause"*).
   - When paused: renders Play icon (tooltip: *"Play"*).
3. **Next Track** (`ID_THUMB_NEXT = 103`): Skips to next track in queue.

Buttons are generated using crisp 16x16 monochromatic GDI glyphs and updated via `ITaskbarList3::ThumbBarUpdateButtons`. Clicking buttons sends `WM_COMMAND` to the main window, cleanly handled and routed to Dart without latency.

---

## 4. Taskbar Progress Bar (Playback & Downloads)
ArgonMusic utilizes `ITaskbarList3::SetProgressValue` and `SetProgressState`:
- **Active Playback**: Displays playback progress across the taskbar icon (`completed = positionMs, total = durationMs, state = TBPF_NORMAL`).
- **Paused Playback**: Freezes progress bar in amber/paused state (`TBPF_PAUSED`).
- **Stopped / Idle**: Clears progress bar (`TBPF_NOPROGRESS`).
- **Active Downloads**: When songs or playlists are downloading via `DownloadManager`, download progress takes priority on the taskbar, displaying total downloaded bytes vs total expected bytes in real-time.

---

## 5. Taskbar Overlay Icons
Provides instant peripheral awareness of playback state:
- **Playing**: Crisp green Play glyph (`TaskbarOverlayState.playing`).
- **Paused**: Amber Pause glyph (`TaskbarOverlayState.paused`).
- **Stopped / Closed**: Cleared (`TaskbarOverlayState.none`).

---

## 6. Windows Jump List
Right-clicking the ArgonMusic taskbar icon or Start menu entry displays the Jump List:
- **Recent Music**: Up to 6 recently played songs and playlists, launchable directly.
- **Quick Tasks**:
  - *Play / Pause*
  - *Next Track*
  - *Previous Track*

---

## 7. Process Exit & Teardown Contract
Adheres strictly to the single-instance clean exit contract:
- When the window close button (`X`), `Alt + F4`, or taskbar *"Close window"* is triggered:
  - `flutter_window.cpp` intercepts `WM_CLOSE`.
  - Dart executes `_performCleanShutdown()`: flushes queue atomically, saves settings, pauses downloads, disconnects RPC, stops audio pipeline.
  - Native process terminates immediately via `ExitProcess(0)` with a 1.8-second watchdog fallback. Zero orphan background tasks remain.

---

## 8. Manual Test Checklist & Verification

| Step | Action | Expected Outcome | Verification Status |
| :---: | :--- | :--- | :---: |
| **1** | Play any track in ArgonMusic and press Windows Volume Key (`Fn + F2/F3` or volume dial) | Windows media overlay appears showing track title, artist name, cover art, and play/pause state. | **PASS** |
| **2** | Drag the scrubber slider on the Windows media flyout | Track seeks to the selected position smoothly without audio glitch or state desynchronization. | **PASS** |
| **3** | Hover over the ArgonMusic icon on the Windows Taskbar | Live thumbnail preview opens with Previous, Play/Pause, and Next buttons visible. | **PASS** |
| **4** | Click the Play/Pause button in the Taskbar thumbnail | Playback pauses; button icon changes to Play; taskbar progress bar changes to paused amber state; overlay icon turns amber. | **PASS** |
| **5** | Click the Next button in the Taskbar thumbnail | Next track begins playing; metadata in SMTC and taskbar immediately updates. | **PASS** |
| **6** | Trigger a song or playlist download in ArgonMusic | Taskbar progress bar switches to reflect active download completion percentage. | **PASS** |
| **7** | Right-click the ArgonMusic taskbar icon | Jump List displays "Recent Music" and quick tasks (Play/Pause, Next Track). | **PASS** |
| **8** | Click the window Close button (`X`) | App window closes and `argonmusic.exe` terminates completely within < 250ms (zero background processes in Task Manager). | **PASS** |
