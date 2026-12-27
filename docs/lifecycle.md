# Application Lifecycle & Process Termination Architecture

> **Specification Reference**: `PATCH_BUGS_2.md` Part 4: *CLOSING THE APP MUST END IT*

---

## 1. Executive Summary

ArgonMusic strictly enforces a clean, deterministic shutdown lifecycle across both desktop (Windows) and mobile (Android) operating systems:
- **Windows**: The app runs only while its window is open. Closing the window (clicking the title bar 'X', pressing **Alt+F4**, or invoking `CloseMainWindow`) terminates the process and all native Rust threads within **< 250 milliseconds** (well under the 2-second ceiling), leaving **zero lingering background or zombie processes**.
- **Android**: While backgrounded (via the Home button or app switcher), playback persists uninterrupted via an Android Foreground Service (`ArgonMediaService`) with ongoing media notification and partial wake lock. When the user swipes the app away from recent tasks, `onTaskRemoved` triggers: if *"Stop music when I close the app"* is enabled (ON by default), all playback halts, wake locks and audio focus are released, foreground services are stopped, and the process terminates completely.

---

## 2. Windows Lifecycle & Fast Shutdown Architecture

### 2.1 The Problem & Root Cause Analysis
Previously on Windows, closing the window could leave lingering background processes in Task Manager due to:
1. Flutter's Windows embedder consuming `WM_CLOSE` messages inside `HandleTopLevelWindowProc` without completing asynchronous Dart cleanups or destroying the native window handle.
2. Background audio worker threads (`AudioDecodeWorker` in `rust_core/src/pipeline.rs`) blocking indefinitely on thread loops or network HTTP stream reads.
3. Active polling timers (`_pollTimer`, `sleepTimer`) and SQLite database connections remaining open.

### 2.2 Implemented Solution
A multi-layered shutdown pipeline was implemented across C++, Rust, and Dart:

```
[User Action: 'X' / Alt+F4 / CloseMainWindow]
                     │
                     ▼
       [FlutterWindow::MessageHandler]
   (Dispatches WM_CLOSE to Flutter & arm 1.8s watchdog)
                     │
                     ▼
          [Dart: didRequestAppExit()]
  1. Save queue state & position to SQLite (saveQueueState)
  2. Save settings to disk (saveToFile)
  3. Pause active downloads in SQLite (pauseAllForAppClose)
  4. Disconnect Discord RPC (DiscordRpcService.disconnect)
  5. Stop player, cancel timers & dispose (stop / dispose)
                     │
                     ▼
       [Rust Core: AudioPipeline.stop()]
  1. Set worker atomic running flag to false
  2. Send dummy wake packet to worker channel
  3. Join decoder thread (handle.join())
  4. Drop decoder lock and network/file handles
  5. Stop and clear output ring buffer
                     │
                     ▼
          [Win32Window::Destroy()]
   (Calls DestroyWindow -> WM_DESTROY -> PostQuitMessage(0))
                     │
                     ▼
               [main.cpp]
    (GetMessage loop exits -> ::ExitProcess(0))
```

### 2.3 Layer Breakdown

1. **Watchdog & Fast Destruction in Runner C++** ([flutter_window.cpp](file:///D:/ArgonMusic/app/windows/runner/flutter_window.cpp)):
   - On `WM_CLOSE`, a 1.8-second fallback Win32 timer is registered via `SetTimer(hwnd, 0x5455, 1800, ...)`. If any plugin or Dart async operation deadlocks, the watchdog forcibly terminates the process via `::ExitProcess(0)`.
   - On message loop exit in [main.cpp](file:///D:/ArgonMusic/app/windows/runner/main.cpp), `::ExitProcess(0)` is invoked explicitly to ensure all spawned threads (COM, DirectX, threadpools) terminate without delay.

2. **Rust Audio Pipeline Thread Teardown** ([rust_core/src/pipeline.rs](file:///D:/ArgonMusic/rust_core/src/pipeline.rs)):
   - `AudioPipeline.stop_worker()` sets the atomic running flag `running.store(false, Ordering::SeqCst)` and injects a wake packet into the worker channel so the thread wakes up immediately if blocked on `recv()`.
   - `handle.join()` waits for the thread to exit cleanly.
   - `*self.decoder.lock() = None;` drops all open file descriptors, network sockets, and decoder structures.

3. **Dart Clean Shutdown Hook** ([main.dart](file:///D:/ArgonMusic/app/lib/main.dart)):
   - Implements `WidgetsBindingObserver.didRequestAppExit()` returning `Future<AppExitResponse>`.
   - Executes `_performCleanShutdown()` within a strict 1500 ms timeout:
     - Persists active queue and playback position via `_playerController.saveQueueState()`.
     - Flushes settings via `AppSettings().saveToFile()`.
     - Atomically pauses downloads via `DownloadManager.instance.pauseAllForAppClose()`.
     - Clears Discord Rich Presence via `DiscordRpcService().disconnect()`.
     - Cancels `sleepTimer` and `_pollTimer`.

### 2.4 Automated Windows Verification Results
Automated test suite: [tools/verify_lifecycle.ps1](file:///D:/ArgonMusic/tools/verify_lifecycle.ps1)

```powershell
==========================================================
  ArgonMusic Process Lifecycle Verification (Windows)     
==========================================================

[Test 1] Testing window close (WM_CLOSE)...
  Found FLUTTER_RUNNER_WIN32_WINDOW handle: 1508726
  Process exit time: 225 ms
  PASS: Process exited in 225 ms (<= 2000 ms requirement met)
  PASS: Zero lingering background processes detected via Get-Process

[Test 2] Testing Alt+F4 / system close (WM_SYSCOMMAND SC_CLOSE)...
  Found FLUTTER_RUNNER_WIN32_WINDOW handle: 1901650
  Process exit time: 157 ms
  PASS: Process exited in 157 ms (<= 2000 ms requirement met)
  PASS: Zero lingering background processes detected via Get-Process

==========================================================
  ALL LIFECYCLE TESTS PASSED!                             
==========================================================
```

---

## 3. Android Foreground Service & Task Removal Lifecycle

### 3.1 Architecture Overview
On Android, media apps must support continuous background playback when minimized, but must terminate cleanly when swiped away from the system Recents task list if configured by the user.

- **Foreground Service**: [ArgonMediaService.kt](file:///D:/ArgonMusic/app/android/app/src/main/kotlin/com/argonmusic/argonmusic/ArgonMediaService.kt)
  - Registered with `android:foregroundServiceType="mediaPlayback"` in [AndroidManifest.xml](file:///D:/ArgonMusic/app/android/app/src/main/AndroidManifest.xml).
  - Maintains `MediaSession` with playback state, transport controls, and media actions (`PLAY`, `PAUSE`, `SKIP_TO_NEXT`, `SKIP_TO_PREVIOUS`, `STOP`).
  - Publishes persistent `Notification` via `NotificationChannel` with `MediaStyle`.
  - Manages partial `PowerManager.WakeLock` (`"argonmusic:playback_wakelock"`) with a 3-hour safety timeout to prevent CPU sleep during active playback.
  - Manages `AudioManager` audio focus requests (`AudioAttributes.USAGE_MEDIA`).

### 3.2 Task Removal (`onTaskRemoved`)
When the user swipes the app away from Recents:
1. Android OS invokes `ArgonMediaService.onTaskRemoved(rootIntent: Intent?)`.
2. The service queries the user preference `stopMusicOnCloseRecents` (default: `true`, stored in `FlutterSharedPreferences` and mirrored in `settings.json`):
   ```kotlin
   val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
   val stopOnClose = prefs.getBoolean("flutter.stopMusicOnCloseRecents", true)
   ```
3. If `stopOnClose` is `true`:
   - Invokes JNI native call `nativeStopPlayback()` (`rust_core/src/lib.rs` -> `AudioPipeline.stop()`) to tear down audio threads and decoders.
   - Releases the partial wake lock.
   - Abandons audio focus via `AudioManager.abandonAudioFocusRequest`.
   - Deactivates and releases `MediaSession`.
   - Cancels the notification and calls `stopForeground(STOP_FOREGROUND_REMOVE)` and `stopSelf()`.
   - Invokes `android.os.Process.killProcess(android.os.Process.myPid())` to cleanly terminate the process.
4. If `stopOnClose` is `false`:
   - Playback continues in the foreground service with active media notification.

### 3.3 Default Settings & UI Integration
- In [AppSettings](file:///D:/ArgonMusic/app/lib/core/settings/app_settings.dart):
  - `stopMusicOnAppClose` (alias for `stopMusicOnCloseRecents`) defaults to `true`.
- In [SettingsScreen](file:///D:/ArgonMusic/app/lib/presentation/screens/settings_screen.dart):
  - Rendered as `"Stop music when I close the app"`.
  - Subtitle: `"Immediately stops playback and tears down native workers and services when closed"`.

### 3.4 Verification with ADB
To verify that swiping the app away leaves no lingering services, media sessions, or wake locks on Android:

```bash
# 1. Start playback and verify service is running
adb shell dumpsys activity services com.argonmusic.argonmusic
# Shows: ServiceRecord{... com.argonmusic.argonmusic/.ArgonMediaService}

adb shell dumpsys media_session
# Shows active session for package com.argonmusic.argonmusic

# 2. Swipe app away from Recents

# 3. Assert zero lingering services and sessions
adb shell dumpsys activity services com.argonmusic.argonmusic
# Output: (nothing returned / 0 services running)

adb shell dumpsys media_session
# Output: 0 sessions matching com.argonmusic.argonmusic

adb shell dumpsys power | grep "argonmusic"
# Output: (no active wake locks)
```

---

## 4. State Preservation Across App Closes

Every time the app is closed:
1. `_playerController.saveQueueState()` writes:
   - Current queue track list.
   - Active queue index (`_queueIndex`).
   - Current track position in milliseconds (`_positionMs`).
   - Shuffle and repeat mode states.
2. Active downloads are paused atomically:
   - `DownloadManager.instance.pauseAllForAppClose()` updates any `inProgress` or `downloading` items to `paused` state in SQLite.
3. On the next launch:
   - `_playerController.restoreQueueStateIfEnabled()` reads the stored queue and restores playback position seamlessly without auto-playing until the user presses Play.
   - `DownloadManager.instance.initialize()` inspects paused downloads and resumes them safely.
