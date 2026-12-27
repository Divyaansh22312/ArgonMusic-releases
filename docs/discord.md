# ArgonMusic Discord Rich Presence Architecture & Audit

## 1. Root Cause of Previous Issues

### Why Discord showed `"Listening to Youtube Music"`
1. The default Discord Application ID (`1474703271959465994`) configured in `rust_core/src/discord_rpc.rs` and `app/lib/domain/services/discord_rpc_service.dart` resolves on Discord's public RPC metadata endpoint (`GET https://discord.com/api/v10/applications/1474703271959465994/rpc`) to an application named `"Youtube Music"`.
2. In `app/lib/domain/services/discord_rpc_service.dart`, the Windows IPC code previously stripped the `"name"` key (`final ipcActivity = Map<String, dynamic>.from(activity)..remove('name');`) before sending `SET_ACTIVITY`, forcing Discord to fall back to the application's Developer Portal name (`"Youtube Music"`).
3. Live verification against Discord Desktop (`\\.\pipe\discord-ipc-0`) confirmed that Discord's local IPC `SET_ACTIVITY` **accepts** `"name": "ArgonMusic"` together with `"type": 2` (Listening), `"status_display_type": 0`, `"timestamps"`, external HTTPS `"assets"`, and `"buttons"`, returning `"evt": null` and `"data": {"name": "ArgonMusic", "type": 2, "buttons": ["ArgonMusic Website"], "metadata": {"button_urls": ["https://argonmusic.vercel.app"]}, ...}`.

### Why the `"ArgonMusic Website"` button was missing / not visible
1. On Android, the removed unofficial Gateway implementation (`discord_android_gateway.dart`) explicitly deleted `buttons` (`cloned.remove('buttons')`) because Gateway OP 3 rejects IPC-style `{label, url}` buttons.
2. On Windows, Discord Desktop intentionally hides your own Rich Presence buttons when viewing your own profile (only a second account or a friend viewing your profile sees and can click them).
3. Additionally, `small_image` previously referenced unuploaded asset keys (`'play'`/`'pause'`), and `sendTestActivity()` pointed to `https://argonmusic.vercel.app/logo.png` (which returned `200 text/html` instead of an image). The verified PNG logo URL `https://argonmusic.vercel.app/apple-touch-icon.png` (`200 image/png`) and cover fallback `https://argonmusic.vercel.app/og-cover.png` (`200 image/png`) are now used and confirmed proxied cleanly by Discord to `mp:external/...`.

---

## 2. Removal of Android User-Token Method & Security Migration

Earlier versions of ArgonMusic connected to Discord on Android by injecting JavaScript into an embedded WebView (`discord_login_dialog.dart`) to capture the user's Discord account token, storing it as `discordAndroidToken` in `settings.json`, and connecting to Discord's Gateway WebSocket (`discord_android_gateway.dart`) as that user.

This violates Discord's Terms of Service (user-token automation / self-botting), risks account suspension, and creates a severe credential-storage risk.

### Remediation Implemented
- **Deleted** `app/lib/domain/services/discord_android_gateway.dart` and `app/lib/presentation/widgets/settings/discord_login_dialog.dart`.
- **Removed** all `discordAndroidToken` fields, setters, getters, serialization, and Gateway UI strings.
- **Startup Token-Wipe Migration**: `AppSettings.init()` runs `AppSettings.stripLegacyDiscordTokenKeys(map)` on every launch. If `settings.json` contains `discordAndroidToken` (or related legacy keys), the key is immediately removed and `settings.json` is rewritten and flushed to disk without it.
- **User Advisory**: Release notes prominently advise any user who previously signed into Discord inside ArgonMusic on Android to **change their Discord password**, which immediately invalidates all previously issued session tokens.

---

## 3. Official Android Rich Presence Research

### Does Discord offer an official HTTP REST / OAuth2 API for Rich Presence?
**No.** Discord's developer documentation confirms there is **no HTTP REST API endpoint** for setting or updating user Rich Presence (`SET_ACTIVITY` / `UpdateRichPresence`). Rich Presence is only exposed via:
1. **Desktop Local IPC** (`\\.\pipe\discord-ipc-0..9` on Windows, Unix domain sockets on macOS/Linux) — used by ArgonMusic on Windows Desktop.
2. **Discord Embedded App SDK** — only for web Activities running inside Discord's iframe.
3. **Discord Social SDK** (v1.10+ GA for Android 7.0+).

### Evaluation of the Discord Social SDK on Android
| Aspect | Official Requirement / Finding | Fit for ArgonMusic |
|---|---|---|
| **Platform support** | Android 7.0+ (NDK / C++ native `.so` + Android `.aar` wrapper) | Technically possible via JNI/C++ |
| **Auth / Scopes** | Standard OAuth2 PKCE with `openid` + `sdk.social_layer_presence` and mobile deep link `discord-APP_ID:/authorize/callback`, or direct local RPC when the official Discord Android app is installed (Social SDK v1.10+) | Official & safe (no password/token capture) |
| **Activity Types & Buttons** | `discordpp::ActivityTypes::Listening = 2`, `Activity::AddButton()` (since SDK v1.2, up to 2 URL buttons) | Matches music player payload |
| **Distribution & Licensing** | **Proprietary closed-source SDK** governed by Discord Social SDK Terms; explicitly tailored to **video games**; requires registering a Discord Team, enabling Social SDK in Developer Portal, and manually downloading non-redistributable native binaries from the Developer Portal | **Not practical / not redistributable** for an open-build music player without proprietary game-SDK onboarding and manual binary distribution |

### Decision for Android & TV
- **Android (phone/tablet)**: Because Discord provides no open REST API and the Discord Social SDK is a proprietary game-focused binary SDK requiring Developer Portal team enrollment and manual closed-source binary integration, ArgonMusic **disables Discord Rich Presence on Android** and shows an honest explanation in **Settings → Account & Integrations**. ArgonMusic will never use unofficial user-token methods.
- **Android TV**: Discord Rich Presence is hidden completely in TV mode.

---

## 4. Windows Local IPC Payload Specification

ArgonMusic communicates over Windows Named Pipes (`\\.\pipe\discord-ipc-0`..`9`) in `rust_core/src/discord_rpc.rs` using opcode `0` (handshake) and opcode `1` (`SET_ACTIVITY` frame).

### Verified Live Payload
```json
{
  "name": "ArgonMusic",
  "type": 2,
  "status_display_type": 0,
  "details": "<Song Title (2..128 chars)>",
  "state": "<Artist(s) (2..128 chars)>",
  "assets": {
    "large_image": "<https:// track cover or https://argonmusic.vercel.app/og-cover.png>",
    "large_text": "<Album Name or ArgonMusic (2..128 chars)>",
    "small_image": "https://argonmusic.vercel.app/apple-touch-icon.png",
    "small_text": "Playing • ArgonMusic"
  },
  "buttons": [
    {
      "label": "ArgonMusic Website",
      "url": "https://argonmusic.vercel.app"
    }
  ],
  "timestamps": {
    "start": 1797176918,
    "end": 1797177098
  }
}
```

### Live Discord Desktop IPC Acknowledgement (`\\.\pipe\discord-ipc-0`)
Observed directly against running Discord Desktop (`phoenix-2.0.101321`):
- `evt`: `null` (accepted without error)
- `data.name`: `"ArgonMusic"`
- `data.type`: `2` (Listening)
- `data.status_display_type`: `0`
- `data.assets.large_image`: proxied `mp:external/...`
- `data.assets.small_image`: proxied `mp:external/.../https/argonmusic.vercel.app/apple-touch-icon.png`
- `data.buttons`: `["ArgonMusic Website"]`
- `data.metadata.button_urls`: `["https://argonmusic.vercel.app"]`

### Lifecycle & Settings
- Reconnects automatically if Discord Desktop restarts or closes the pipe.
- Clears activity (`activity: null`) when playback stops, when paused with **Hide While Paused** enabled, or when ArgonMusic closes.
- Honours **Show Website Button**, **Hide While Paused**, **Incognito Mode**, and **Custom Application ID** (for advanced users who create their own Discord Developer Portal application).
- Note: Renaming application `1474703271959465994` to `ArgonMusic` in the Discord Developer Portal (or entering your own `ArgonMusic` Application ID) is still recommended for icon consistency in Discord's application directory, while `"name": "ArgonMusic"` guarantees every listener's card displays **"Listening to ArgonMusic"** immediately.
