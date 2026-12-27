# Listen With Friends (Listen Together) Specification & Audit

## 1. Audit of Current "Listen Together" Implementation

### 1.1 Existing Implementation Details
The existing code in `app/lib/presentation/widgets/settings/listen_together_modal.dart` and `app/lib/core/settings/app_settings.dart` was inspected.

### 1.2 What Works
- **UI Presentation**: The modal dialog opens from Settings ("Listen Together" outlined button) and provides two tab views: "Host Session" and "Join Friend".
- **Clipboard Utility**: Allows the user to copy the displayed room code to the system clipboard.
- **Settings Persistence**: `_listenTogetherRoomCode` and `_listenTogetherActive` boolean flags are saved and loaded in `AppSettings`.

### 1.3 What Is Broken or Entirely Missing
1. **Zero Network Connectivity**:
   - There are **no network sockets** (WebSocket, WebRTC, UDP, or HTTP) anywhere in the application.
   - Toggling "Broadcast Playback State" modifies a boolean in memory/JSON; it does not broadcast any packets.
   - Entering a code in "Join Friend" merely sets a local string status message without making any network connection.
   - The UI displays a hardcoded disclaimer: `"Relay: Local Network WebSocket peer discovery active (port 44211)"`, but port 44211 is completely fictitious.
2. **Guessable & Non-Standard Room Codes**:
   - The room code was generated as `'ARG-' + (100 + rand.nextInt(900))`, yielding only 900 predictable numbers (e.g., `ARG-742`).
   - No 8+ character cryptographically secure unguessable room codes.
   - No invite links (e.g., `https://argonmusic.vercel.app/join/CODE` or `argonmusic://join/CODE`).
   - No QR code generation or rendering.
3. **Absence of Roles & Permissions**:
   - No distinction between `Host`, `DJ`, and `Listener`.
   - No host control over who can control playback or queue (`HostOnly`, `DJsAndHost`, `Anyone`).
   - No room locking, kicking, or host migration upon disconnect.
4. **No Playback Synchronization Engine**:
   - No clock-offset estimation (NTP-like 4-way ping/pong handshake).
   - No latency compensation.
   - No drift calculation or smooth playback rate nudging (0.98x - 1.02x) vs hard seek.
   - No mid-song join position calculation ($T_{\text{target}} = \text{AnchorPos} + (T_{\text{now}} - T_{\text{anchor}})$).
   - No buffering coordination ("Waiting for [Name]...").
   - No auto-reconnect with exponential backoff on socket drop.
5. **No Shared Queue & Vote-to-Skip**:
   - The queue is strictly local; listeners cannot see or suggest songs, and vote-to-skip is nonexistent.
6. **No Social & Presence Features**:
   - No participant roster (names, avatars, roles).
   - No real-time floating emoji reactions.
   - No text chat.
   - Discord RPC does not update with Listen Together party information.
7. **No Relay Service**:
   - No server exists in the repository. No Dockerfile, deployment instructions, or TTL management.

---

## 2. Architecture & Design of the Robust System

### 2.1 Topology
```
                         +-----------------------------+
                         |     Argon Relay Server      |
                         |   (WebSocket on VPS/Docker) |
                         +--------------+--------------+
                                        |
                 +----------------------+----------------------+
                 | (WSS)                | (WSS)                | (WSS)
                 v                      v                      v
        +----------------+     +----------------+     +----------------+
        |   Host Client  |     |   DJ Client    |     | Listener Client|
        | (Windows / PC) |     |   (Android)    |     | (Windows / PC) |
        +-------+--------+     +-------+--------+     +-------+--------+
                |                      |                      |
                v                      v                      v
        [Local Stream]         [Local Stream]         [Local Stream]
       (YouTube / Lossless)   (YouTube / Lossless)   (YouTube / Lossless)
```
- **Bit-Perfect Local Streaming**: No audio binary data is ever proxied or relayed. Each participant resolves and decodes their own stream locally using their own network and configured audio engine.
- If a track fails to resolve or is region-blocked on a participant's device, an inline warning is shown with a one-tap substitute or skip suggestion, preventing any playback crash or freeze.

### 2.2 Room Codes & Invite Links
- **Room Code**: Cryptographically random 8-character alphanumeric string formatted as `ARGN-XXXX` or `XXXX-XXXX` (using unambiguous characters `23456789ABCDEFGHJKLMNPQRSTUVWXYZ`, avoiding `0, O, 1, I, L`).
- **Invite Links**:
  - Web landing URL: `https://argonmusic.vercel.app/join/<CODE>`
  - Deep link scheme: `argonmusic://join/<CODE>`
- **QR Code**: Embedded vector QR code rendered cleanly in-app for cross-device mobile scanning.

### 2.3 Roles & Permissions
1. **Host**:
   - Creates the session.
   - Controls permission mode:
     - `HostOnly`: Only Host can play, pause, seek, skip, and reorder queue.
     - `DJsAndHost`: Host and designated DJs can control.
     - `Anyone`: Any listener can trigger playback controls.
   - Can promote/demote listeners to/from DJ.
   - Can kick participants, lock the room (prevent new joins), and terminate the session.
   - **Host Migration**: If the host disconnects, the earliest joined active participant is promoted to Host automatically.
2. **DJ**:
   - Can play/pause/seek/skip and add/reorder queue tracks when `DJsAndHost` mode is active.
3. **Listener**:
   - Synchronizes playback passively.
   - Can submit track suggestions (or add to queue if allowed).
   - Can vote to skip current track (auto-skips when $\ge 50\%$ active listeners vote or when Host votes).
   - Can send real-time emoji reactions and text chat messages.

---

## 3. High-Precision Playback Synchronization Engine

### 3.1 NTP Clock Offset Estimation
To synchronize across devices with differing system clocks, each client periodically exchanges ping/pong messages with the relay:
1. Client sends ping with local timestamp $t_0$.
2. Server stamps receive timestamp $t_1$ and transmits reply at $t_2$.
3. Client receives pong at local timestamp $t_3$.

$$\text{RTT} = (t_3 - t_0) - (t_2 - t_1)$$
$$\text{Clock Offset } \theta = \frac{(t_1 - t_0) + (t_2 - t_3)}{2}$$

The client applies an exponential moving average (or minimum-RTT filter) over recent samples:
$$T_{\text{server}} = T_{\text{local}} + \theta$$

### 3.2 Monotonic Playback State Versioning
Each playback state update contains:
- `track`: Full metadata (id, title, artist, album, duration, coverUrl).
- `anchorPositionMs`: Position of the track at the anchor time.
- `anchorServerTimestampMs`: Server epoch timestamp when playback was anchored.
- `isPlaying`: Boolean.
- `playbackRate`: Target playback speed (default 1.0).
- `version`: Monotonically increasing sequence number ($v > v_{\text{current}}$). Stale out-of-order packets are discarded.

Target position at any local wall-clock moment $T_{\text{localNow}}$:
$$\text{TargetPos} = \begin{cases} \text{anchorPositionMs} + (T_{\text{localNow}} + \theta - \text{anchorServerTimestampMs}) \times \text{playbackRate}, & \text{if } \text{isPlaying} \\ \text{anchorPositionMs}, & \text{if paused} \end{cases}$$

### 3.3 3-Tier Drift Compensation
Let $\Delta = \text{ActualLocalPosition} - \text{TargetPos}$:
- **Tier 1 — Deadband ($|\Delta| \le 25\text{ms}$)**:
  Imperceptible to human ear; playback rate remains at 1.0x.
- **Tier 2 — Micro-Slew Nudge ($25\text{ms} < |\Delta| \le 1500\text{ms}$)**:
  - If client is behind ($\Delta < -25\text{ms}$): temporarily nudge playback speed to $1.025\times$.
  - If client is ahead ($\Delta > +25\text{ms}$): temporarily nudge playback speed to $0.975\times$.
  - Once $|\Delta| \le 15\text{ms}$, restore playback speed to $1.0\times$.
  - This eliminates audible pops, clicks, or pitch shifts while restoring sub-frame synchronization.
- **Tier 3 — Hard Seek ($|\Delta| > 1500\text{ms}$)**:
  Directly seeks local player to $\text{TargetPos}$ and continues.

### 3.4 Buffering Coordination ("Waiting for...")
- When any participant starts loading audio or seeks, they transmit `{"type": "buffering", "isBuffering": true}`.
- If enabled by the room, the host pauses playback and all clients display `"Waiting for [Name]..."`.
- When all participants report `isBuffering: false` (or a 4.0s timeout expires to protect against slow peers), the host issues a scheduled start:
  $$T_{\text{playAt}} = T_{\text{serverNow}} + 400\text{ms}$$
  All clients resume simultaneously when the clock reaches $T_{\text{playAt}}$.

---

## 4. Shared Queue & Vote-to-Skip

1. **Queue State Sync**: The host's queue is broadcasted to the room on change.
2. **Track Suggestions**: Listeners submit tracks. Depending on the room's policy, the track is either added directly or placed in a "Suggested" shelf for the Host/DJ to accept with one click.
3. **Vote to Skip**:
   - Any participant can toggle their skip vote.
   - When the vote count reaches $\ge 50\%$ of active listeners, the current track is skipped automatically.
   - If the Host votes skip, it skips immediately.

---

## 5. Social, Reactions, Chat & Discord Presence

1. **Participant Roster**: Live list showing name, avatar badge, role (Host, DJ, Listener), ping latency, and buffering status.
2. **Live Reactions**: Participants can tap quick emojis (`❤️`, `🔥`, `👏`, `🎵`, `🕺`, `🎉`, `😴`). Floating animated reaction bubbles appear across the screen for 2.5 seconds.
3. **In-Room Chat**: Integrated real-time text chat with participant timestamps.
4. **Discord Rich Presence**:
   - When enabled in Settings (`listenTogetherDiscordPresence`), Discord RPC updates with:
     - `state`: `"Listening together with X friends"`
     - `details`: Track Title — Artist
     - `party`: `{"id": roomCode, "size": [participantCount, 50]}`

---

## 6. Wire Protocol Specification

All communication between clients and the relay server uses JSON-encoded WebSocket text frames.

### 6.1 Client to Server Messages
| Type | Payload Fields | Description |
|---|---|---|
| `ping` | `{"clientTimestamp": number}` | NTP time sync ping |
| `create_room` | `{"username": string, "settings": {...}}` | Create a new room with a random 8-char code |
| `join_room` | `{"roomCode": string, "username": string}` | Join an existing room |
| `leave_room` | `{}` | Leave current room |
| `sync_playback` | `{"track": Track, "anchorPositionMs": number, "isPlaying": bool, "playbackRate": number, "version": number}` | Broadcast playback state |
| `buffering` | `{"isBuffering": bool}` | Broadcast participant buffering state |
| `queue_update` | `{"tracks": Track[], "version": number}` | Broadcast new queue state |
| `suggest_track` | `{"track": Track}` | Submit track suggestion |
| `vote_skip` | `{"vote": bool}` | Cast or retract skip vote |
| `reaction` | `{"emoji": string}` | Send live emoji reaction |
| `chat_message` | `{"text": string}` | Send chat message |
| `set_role` | `{"targetPeerId": string, "role": "dj"\|"listener"}` | Host sets participant role |
| `set_control_mode` | `{"mode": "hostOnly"\|"djsAndHost"\|"anyone"}` | Host changes control policy |
| `lock_room` | `{"locked": bool}` | Host locks/unlocks room |
| `kick_peer` | `{"targetPeerId": string}` | Host kicks participant |

### 6.2 Server to Client Messages
| Type | Payload Fields | Description |
|---|---|---|
| `pong` | `{"clientTimestamp": number, "serverTimestamp": number}` | NTP reply with server time |
| `room_joined` | `{"roomCode": string, "peerId": string, "role": string, "roomState": RoomState}` | Join confirmation & initial room snapshot |
| `peer_joined` | `{"peer": PeerInfo}` | Notification of newly joined peer |
| `peer_left` | `{"peerId": string, "reason": string}` | Notification of peer departure |
| `host_migrated` | `{"newHostPeerId": string}` | New host assigned after old host left |
| `playback_state` | `{"state": PlaybackSyncState}` | Synchronized playback state |
| `buffering_state` | `{"peerId": string, "isBuffering": bool, "allReady": bool, "playAtServerMs": number?}` | Buffering coordination event |
| `queue_state` | `{"tracks": Track[], "version": number}` | Synchronized queue |
| `skip_vote_update` | `{"votes": number, "required": number, "voters": string[]}` | Skip vote tally |
| `reaction_broadcast` | `{"fromPeerId": string, "username": string, "emoji": string}` | Reaction bubble trigger |
| `chat_broadcast` | `{"fromPeerId": string, "username": string, "text": string, "timestamp": number}` | Chat message broadcast |
| `error` | `{"code": string, "message": string}` | Error notification (e.g. room full, locked) |

### 6.3 Security, Privacy & Limits
- **Privacy**: Only track metadata (title, artist, album, duration), playback timestamps, display names, and chat/reactions are transmitted. No IP logs, user identifiers, or private data stored.
- **Payload Size Limits**: Max 32 KB per message; oversized frames rejected.
- **Rate Limiting**: Max 25 messages per second per client connection.
- **Room Limits**: Max 50 participants per room. Inactive rooms auto-destroyed after 10 minutes of zero active participants (TTL).

---

## 7. Standalone Relay Server & Deployment Guide

The relay server is located in `relay/` as a lightweight, memory-efficient Rust server using Tokio and Axum/Tungstenite (under 10MB RAM usage).

### 7.1 Running Locally with Cargo
```powershell
cd relay
cargo run --release
```
Listens on `0.0.0.0:8080` (WebSocket endpoint: `ws://127.0.0.1:8080/ws`).

### 7.2 Docker Deployment
```bash
docker build -t argon-listen-relay ./relay
docker run -d -p 8080:8080 --name argon-relay --restart unless-stopped argon-listen-relay
```

### 7.3 Deploying to a Cloud VPS / Host
Because Vercel serverless functions terminate short-lived connections and do not keep long-lived WebSockets, the relay is hosted on any persistent container host or VPS:
1. **Fly.io**:
   ```bash
   cd relay
   fly launch --no-deploy
   fly deploy
   ```
2. **Railway / Render**:
   - Create a new Web Service pointing to the `relay` directory.
   - Set start command to `./argon-listen-relay` or let Dockerfile build automatically.
   - Expose port `8080`.
3. **VPS with Caddy (Automatic TLS)**:
   ```caddyfile
   relay.yourdomain.com {
       reverse_proxy 127.0.0.1:8080
   }
   ```
   In ArgonMusic Settings > Listen Together, enter: `wss://relay.yourdomain.com/ws`.

---

## 8. Two-Device Manual Test Checklist

- [ ] **Create Room**: Start a room on Device 1 (Windows). Confirm 8-character unguessable code (e.g., `ARGN-XXXX`) is displayed along with a working QR code and copyable invite link.
- [ ] **Join Room**: On Device 2 (Android / second Windows instance), enter the code or paste the deep link. Confirm peer list on both devices updates with names and avatar indicators.
- [ ] **NTP Clock Sync**: Observe network RTT and clock offset reported in room nerd stats (should stabilize within < 10ms error).
- [ ] **Synchronized Play / Pause**: Press Play on Host. Verify both devices begin playback simultaneously without perceptible delay. Press Pause; verify both pause immediately.
- [ ] **Seek Sync**: Seek to 01:30 on Host. Device 2 should catch up within 100ms.
- [ ] **Smooth Drift Slew**: While playing, introduce slight artificial drift on one device. Confirm the player smoothly nudges rate ($1.025\times$ or $0.975\times$) until aligned, with no audio pitch distortion.
- [ ] **Buffering Coordination**: Pause on Device 2 while buffering. Observe Device 1 displaying `"Waiting for..."`, and resume synchronously once ready.
- [ ] **Vote to Skip**: Cast skip vote on Device 2. Vote counter increments. Cast on Host; track skips immediately.
- [ ] **Live Reactions & Chat**: Tap ❤️ and 🔥 on Device 1. Confirm floating emojis burst on Device 2. Send text chat; verify immediate delivery.
- [ ] **Host Migration**: Close the app on Host. Verify Device 2 automatically takes over as Host without terminating the room.
- [ ] **Lock Room**: Enable "Lock Room" on Host. Verify third device attempting to join receives room locked error.
