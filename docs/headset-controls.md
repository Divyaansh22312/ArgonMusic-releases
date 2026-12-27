# ArgonMusic Earphone, AirPods & Bluetooth Button Controls

## Architecture & Implementation Overview

ArgonMusic integrates deep hardware headset controls across Android and Windows via an active Android `MediaSession` and Win32 hardware media key message loops.

```mermaid
flowchart LR
    Earphones["Headset / AirPods / Car Stereo"] -->|KeyEvent / AVRCP| MBR["MediaButtonReceiver / MediaSession"]
    MBR -->|Intent / Binder| AMS["ArgonMediaService"]
    AMS -->|Multi-Tap Detector\n(350ms window)| Logic{"Tap Counter"}
    Logic -->|1 Tap| PlayPause["Toggle Play / Pause"]
    Logic -->|2 Taps| Next["Skip Next Track"]
    Logic -->|3 Taps| Prev["Skip Previous Track"]
    AMS -->|MethodChannel| Flutter["Flutter PlayerController"]
    Flutter -->|FFI| AudioCore["Rust Audio Engine (rust_core)"]
    Unplug["Headphones Unplugged / BT Disconnected"] -->|ACTION_AUDIO_BECOMING_NOISY| AutoPause["Instant Auto-Pause"]
```

---

## 1. Supported Key Codes & Events

The active `MediaSession` handles every media button event directly:
- `KEYCODE_MEDIA_PLAY` (126): Resumes playback.
- `KEYCODE_MEDIA_PAUSE` (127): Pauses playback.
- `KEYCODE_MEDIA_PLAY_PAUSE` (85): Toggles playback state.
- `KEYCODE_MEDIA_NEXT` (87): Skips to next track in queue.
- `KEYCODE_MEDIA_PREVIOUS` (88): Skips to previous track in queue.
- `KEYCODE_MEDIA_STOP` (86): Stops playback and removes foreground notification.
- `KEYCODE_MEDIA_FAST_FORWARD` (90): Seeks +10s forward.
- `KEYCODE_MEDIA_REWIND` (89): Seeks -10s backward.
- `KEYCODE_HEADSETHOOK` (79): Single-button remotes and wired in-line controls with multi-tap detection.

---

## 2. Multi-Tap Hook Detection Algorithm

For wired headsets, 3.5mm remotes, and Apple AirPods that send single `HEADSETHOOK` events:
- **Detection Window**: 350 ms debounce timer.
- **1 Tap**: Play / Pause toggle.
- **2 Taps**: Skip to Next Track.
- **3 Taps**: Skip to Previous Track.
- Subsequent rapid taps (>3) wrap to previous track for ergonomics.

Bluetooth earbuds (such as Galaxy Buds, Sony WF-1000XM5, Pixel Buds) that send explicit `KEYCODE_MEDIA_NEXT` and `KEYCODE_MEDIA_PREVIOUS` trigger navigation immediately without delay.

---

## 3. Disconnect & Audio Becoming Noisy Protection

A dynamic `BroadcastReceiver` listens for `AudioManager.ACTION_AUDIO_BECOMING_NOISY`:
- Triggered whenever 3.5mm headphones are physically unplugged or a Bluetooth connection drops.
- Automatically pauses playback immediately, preventing public audio blasting.
- Can be toggled in **Settings > Earphone & Bluetooth Buttons > Pause on Headphone Disconnect**.

---

## 4. In-App Interactive Button Tester

A live event tester is available under **Settings > Earphone & Bluetooth Buttons > Test Earphone & Bluetooth Buttons**:
- Displays incoming hardware events in real time with millisecond timestamps and key identifiers.
- Captures `KEYCODE_HEADSETHOOK`, multi-tap counts, AVRCP metadata requests, and audio noisy events.

---

## 5. Verification Checklist & ADB Commands

To verify media buttons via `adb` on any attached Android device:

```bash
# 1. Play/Pause toggle
adb shell input keyevent 85

# 2. Skip to next track
adb shell input keyevent 87

# 3. Skip to previous track
adb shell input keyevent 88

# 4. Wired Headset Hook (Single Tap = Play/Pause)
adb shell input keyevent 79

# 5. Wired Headset Hook (Double Tap = Skip Next)
adb shell "input keyevent 79 && sleep 0.15 && input keyevent 79"

# 6. Wired Headset Hook (Triple Tap = Skip Previous)
adb shell "input keyevent 79 && sleep 0.15 && input keyevent 79 && sleep 0.15 && input keyevent 79"

# 7. Fast Forward (+10s)
adb shell input keyevent 90

# 8. Rewind (-10s)
adb shell input keyevent 89
```
