# ArgonMusic Fully Customisable Keyboard Shortcuts
*(PATCH_NEW_FEATURES.md — Part 3: FULLY CUSTOMISABLE KEYBOARD SHORTCUTS)*

## 1. Overview & Architecture
ArgonMusic includes a centralized, event-driven keyboard shortcuts engine (`AppShortcutManager`). Every keybinding across playback, audio/DSP, navigation, and modal views is fully rebindable, verifiable against conflicts, persistable across app launches, and exportable/importable as JSON.

```mermaid
flowchart TD
    A[Hardware Keyboard Event] --> B{Typing in TextField?}
    B -->|Yes| C{Dedicated Media Key?}
    C -->|Yes: Next/Prev/Stop/PlayPause| D[Dispatch Media Action]
    C -->|No: Text/Space/Letter| E[Pass to Input Field - No Action]
    B -->|No| F[Match Against Active Shortcuts]
    F -->|Match Found| G{Handled by Active Shell?}
    G -->|Yes: Fullscreen/Nav/Modal/CheatSheet| H[Shell UI State Update]
    G -->|No: Play/Pause/Volume/Seek| I[Direct Controller Action]
    F -->|No Match| J[Ignored]
```

---

## 2. Configurable Shortcut Actions & Default Bindings

All default keybindings maintain 100% backward compatibility with previous ArgonMusic releases:

### A. Playback Actions
| Action ID | Action Title | Default Key | Description |
| :--- | :--- | :--- | :--- |
| `play_pause` | **Play / Pause** | `Space` / `MediaPlayPause` / `K` | Toggle playback or pause |
| `next_track` | **Next Track** | `Ctrl + Right Arrow` / `MediaNext` / `Ctrl + N` | Skip to next track in queue |
| `previous_track` | **Previous Track** | `Ctrl + Left Arrow` / `MediaPrev` | Skip to previous track in queue |
| `stop` | **Stop Playback** | `Ctrl + .` / `MediaStop` | Stop audio and reset position to 0 |
| `seek_forward_5s` | **Seek Forward 5s** | `Right Arrow` | Skip forward 5 seconds |
| `seek_backward_5s` | **Seek Backward 5s** | `Left Arrow` | Rewind 5 seconds |
| `seek_forward_10s` | **Seek Forward 10s** | `L` | Skip forward 10 seconds |
| `seek_backward_10s` | **Seek Backward 10s** | `J` | Rewind 10 seconds |
| `speed_up` | **Speed Up (+0.25x)** | `Ctrl + =` | Increment playback speed multiplier |
| `speed_down` | **Speed Down (-0.25x)** | `Ctrl + -` | Decrement playback speed multiplier |
| `speed_reset` | **Reset Speed (1.0x)** | `Shift + R` | Reset speed to default 1.0x |

### B. Audio & DSP Actions
| Action ID | Action Title | Default Key | Description |
| :--- | :--- | :--- | :--- |
| `volume_up` | **Volume Up (+5%)** | `Up Arrow` | Increase master audio volume by 5% |
| `volume_down` | **Volume Down (-5%)** | `Down Arrow` | Decrease master audio volume by 5% |
| `mute` | **Mute / Unmute** | `M` | Toggle audio mute state |
| `like_track` | **Like / Favorite Track** | `Alt + L` / `H` | Toggle active track in Liked Songs |

### C. Navigation & Shell Actions
| Action ID | Action Title | Default Key | Description |
| :--- | :--- | :--- | :--- |
| `search` | **Search Focus** | `Ctrl + F` / `/` | Navigate to search and focus input |
| `settings` | **Open Settings** | `Ctrl + ,` | Open application settings |
| `home` | **Go to Home** | `Ctrl + H` | Navigate to discovery home feed |
| `toggle_queue` | **Toggle Queue Panel** | `Q` | Open or close queue sidebar |

### D. Views & Modals Actions
| Action ID | Action Title | Default Key | Description |
| :--- | :--- | :--- | :--- |
| `fullscreen_player` | **Fullscreen Player** | `F11` / `F` | Toggle immersive hero Now Playing view |
| `mini_player` | **Mini Player Dialog** | `P` | Launch compact desktop mini-player |
| `lyrics` | **Toggle Lyrics Panel** | `Ctrl + L` | Toggle synced lyrics sidebar |
| `sleep_timer` | **Sleep Timer Modal** | `S` | Open sleep timer duration picker |
| `theme_switch` | **Switch Theme** | `Ctrl + T` | Toggle between Dark and Light mode |
| `visualizer` | **Toggle Visualizer** | `V` | Launch real-time audio spectrum view |
| `bookmarks` | **Bookmarks** | `B` | Bookmark current track timestamp |
| `cheat_sheet` | **Shortcuts Cheat Sheet** | `Shift + /` (`?`) | Open quick reference shortcuts modal |
| `close_modal` | **Close Modal / Fullscreen** | `Esc` | Dismiss open dialogs or fullscreen |

---

## 3. Conflict Detection & Rebinding System
When configuring keybindings in `SettingsScreen > Shortcuts`:
1. The user selects **"Rebind"** on any action.
2. An interactive dialog captures keystrokes via `HardwareKeyboard`.
3. The engine verifies if any other action is already mapped to the desired combination.
4. If a conflict exists:
   - Surfaces a warning: *"The shortcut '[KeyCombo]' is already bound to '[Action Title]'."*
   - Gives the user explicit choices: **"Try Another"** or **"Override & Reassign"**.
   - Overriding frees the existing binding and assigns it to the new target without corrupting state.
5. Users can reset individual shortcuts or use **"Reset All to Defaults"**.

---

## 4. Scope Handling & Text-Field Typing Guard
A critical design requirement is that single-key shortcuts (such as `Space`, `M`, `L`, `J`, `F`, `Q`) must never intercept normal typing when an input field has focus.
- `AppShortcutManager.isTypingInTextField()` inspects `FocusManager.instance.primaryFocus`.
- If an `EditableText` has focus:
  - Text input (characters, spaces, arrows) is passed directly to the text field.
  - Dedicated hardware media keys (`mediaPlayPause`, `mediaTrackNext`, `mediaTrackPrevious`, `mediaStop`) continue to operate seamlessly in the background.
- When focus leaves the text field, app-wide shortcuts instantly resume.

---

## 5. Android & Cross-Platform Hardware Keyboard Support
Hardware keyboard handling is registered at both shell levels:
- `DesktopShell` for Windows, macOS, and Linux desktop workstations.
- `MobileShell` for Android tablets and smartphones with physical Bluetooth or USB keyboards attached.
Both shells delegate to the unified `AppShortcutManager.instance.handleKeyEvent(...)` pipeline.

---

## 6. Windows Global Hotkeys Scope
When enabled via Settings > Shortcuts (**"System-Wide Global Hotkeys (Windows)"**), system media transport controls (SMTC) and global key hooks allow media transport actions (Play/Pause, Next, Previous, Stop, Mute) to trigger even when ArgonMusic is minimized or running behind other windows.

---

## 7. JSON Import & Export Schema
Shortcuts can be backed up or transferred across devices via standard JSON:
```json
{
  "schema": "ArgonMusic.Shortcuts.v1",
  "exportedAt": "2026-11-19T14:45:00.000Z",
  "shortcuts": {
    "play_pause": {
      "keyId": 32,
      "keyLabel": "Space",
      "isCtrl": false,
      "isAlt": false,
      "isShift": false,
      "isMeta": false
    },
    "next_track": {
      "keyId": 8589934638,
      "keyLabel": "Right Arrow",
      "isCtrl": true,
      "isAlt": false,
      "isShift": false,
      "isMeta": false
    }
  }
}
```

---

## 8. Verification & Test Suite
Automated regression tests in [app/test/part3_shortcuts_test.dart](file:///D:/ArgonMusic/app/test/part3_shortcuts_test.dart) cover:
1. **Default Keybindings Verification**: Asserts exact factory keys and backward compatibility.
2. **Rebinding & Reset-to-Default**: Rebinds to custom combinations and verifies individual restoration.
3. **Conflict Detection & Override**: Asserts duplicate bindings throw `StateError` on standard rebind and succeed when `overrideConflict = true`.
4. **Settings Persistence Roundtrip**: Verifies JSON serialization and deserialization via `AppSettings`.
5. **JSON Schema Import/Export**: Verifies export format and clean roundtrip import.
6. **Scope Handling & Text-Field Typing**: Asserts typing Space or 'M' into an active `TextField` does not trigger playback/mute, while media keys remain functional.
7. **UI Dialogs & Search Filtering**: Asserts `ShortcutsManagerDialog` filters actions by query and category.
8. **Cheat Sheet Modal**: Asserts all 4 categories and key pill badges render upon `?` trigger.
