use std::collections::{HashMap, HashSet};
use std::env;
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use chrono::Utc;
use futures_util::{SinkExt, StreamExt};
use rand::distributions::Alphanumeric;
use rand::{thread_rng, Rng};
use serde_json::{json, Value};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{mpsc, RwLock};
use tokio_tungstenite::tungstenite::Message;

const MAX_MESSAGE_SIZE: usize = 32 * 1024; // 32 KB
const MAX_MESSAGES_PER_SEC: usize = 25;
const MAX_PEERS_PER_ROOM: usize = 50;
const ROOM_TTL_SECS: i64 = 600; // 10 minutes idle

fn now_ms() -> i64 {
    Utc::now().timestamp_millis()
}

fn now_sec() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or(Duration::ZERO)
        .as_secs() as i64
}

fn generate_room_code() -> String {
    let charset: &[u8] = b"23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
    let mut rng = thread_rng();
    let suffix: String = (0..4)
        .map(|_| {
            let idx = rng.gen_range(0..charset.len());
            charset[idx] as char
        })
        .collect();
    format!("ARGN-{}", suffix)
}

struct Peer {
    id: String,
    username: String,
    role: String, // "host", "dj", "listener"
    is_buffering: bool,
    tx: mpsc::UnboundedSender<Message>,
}

struct Room {
    code: String,
    host_peer_id: String,
    control_mode: String, // "hostOnly", "djsAndHost", "anyone"
    is_locked: bool,
    room_name: String,
    accent_hex: String,
    audio_quality: String, // "standard" | "high256" | "lossless"
    watch_video_mode: bool,
    #[allow(dead_code)]
    created_at: i64,
    last_activity: i64,
    peers: HashMap<String, Peer>,
    playback_state: Option<Value>,
    queue: Vec<Value>,
    skip_votes: HashSet<String>,
}

impl Room {
    fn new(code: String, host_peer_id: String) -> Self {
        let now = now_sec();
        Self {
            code,
            host_peer_id,
            control_mode: "hostOnly".to_string(),
            is_locked: false,
            room_name: "Argon Listening Room".to_string(),
            accent_hex: "#D4AF37".to_string(),
            audio_quality: "high256".to_string(),
            watch_video_mode: false,
            created_at: now,
            last_activity: now,
            peers: HashMap::new(),
            playback_state: None,
            queue: Vec::new(),
            skip_votes: HashSet::new(),
        }
    }

    fn touch(&mut self) {
        self.last_activity = now_sec();
    }

    fn to_room_state_json(&self) -> Value {
        let peers_json: Vec<Value> = self
            .peers
            .values()
            .map(|p| {
                json!({
                    "id": p.id,
                    "username": p.username,
                    "role": p.role,
                    "isBuffering": p.is_buffering,
                })
            })
            .collect();

        json!({
            "code": self.code,
            "hostPeerId": self.host_peer_id,
            "controlMode": self.control_mode,
            "isLocked": self.is_locked,
            "roomName": self.room_name,
            "accentHex": self.accent_hex,
            "audioQuality": self.audio_quality,
            "watchVideoMode": self.watch_video_mode,
            "peers": peers_json,
            "playbackState": self.playback_state,
            "queue": self.queue,
            "skipVotesCount": self.skip_votes.len(),
            "skipVotesTotal": self.peers.len(),
        })
    }

    fn broadcast(&self, val: &Value, exclude_peer_id: Option<&str>) {
        let msg_str = match serde_json::to_string(val) {
            Ok(s) => s,
            Err(_) => return,
        };
        for (peer_id, peer) in &self.peers {
            if let Some(excluded) = exclude_peer_id {
                if peer_id == excluded {
                    continue;
                }
            }
            let _ = peer.tx.send(Message::Text(msg_str.clone()));
        }
    }
}

struct RemoteSession {
    host_peer_id: String,
    peers: HashMap<String, mpsc::UnboundedSender<Message>>,
    last_activity: i64,
}

type SharedRooms = Arc<RwLock<HashMap<String, Room>>>;
type SharedRemoteSessions = Arc<RwLock<HashMap<String, RemoteSession>>>;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let port = env::var("PORT").unwrap_or_else(|_| "8080".to_string());
    let addr: SocketAddr = format!("0.0.0.0:{}", port).parse()?;
    let listener = TcpListener::bind(&addr).await?;
    println!("[Argon Relay] Listening on ws://{}", addr);

    let rooms: SharedRooms = Arc::new(RwLock::new(HashMap::new()));
    let remote_sessions: SharedRemoteSessions = Arc::new(RwLock::new(HashMap::new()));

    // Periodic room & E2E remote session cleanup task (TTL = 10 mins idle)
    let cleanup_rooms = Arc::clone(&rooms);
    let cleanup_remotes = Arc::clone(&remote_sessions);
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(60)).await;
            let now = now_sec();
            let mut write_guard = cleanup_rooms.write().await;
            write_guard.retain(|code, room| {
                let is_alive = !room.peers.is_empty() || (now - room.last_activity < ROOM_TTL_SECS);
                if !is_alive {
                    println!("[Argon Relay] Room {} expired due to inactivity", code);
                }
                is_alive
            });
            drop(write_guard);
            let mut rem_guard = cleanup_remotes.write().await;
            rem_guard.retain(|_, s| !s.peers.is_empty() || (now - s.last_activity < ROOM_TTL_SECS));
        }
    });

    while let Ok((stream, peer_addr)) = listener.accept().await {
        let rooms_clone = Arc::clone(&rooms);
        let remotes_clone = Arc::clone(&remote_sessions);
        tokio::spawn(async move {
            if let Err(e) = handle_connection(stream, peer_addr, rooms_clone, remotes_clone).await {
                eprintln!("[Argon Relay] Connection error for {}: {}", peer_addr, e);
            }
        });
    }

    Ok(())
}

async fn handle_connection(
    stream: TcpStream,
    _peer_addr: SocketAddr,
    rooms: SharedRooms,
    remote_sessions: SharedRemoteSessions,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Respond to plain HTTP health checks (Render / Fly.io / Railway) without failing WebSocket handshake
    let mut peek_buf = [0u8; 512];
    if let Ok(n) = stream.peek(&mut peek_buf).await {
        let header_str = String::from_utf8_lossy(&peek_buf[..n]);
        let is_ws_upgrade = header_str
            .to_ascii_lowercase()
            .contains("upgrade: websocket");
        if !is_ws_upgrade && (header_str.starts_with("GET /healthz") || header_str.starts_with("GET / ") || header_str.starts_with("HEAD ")) {
            use tokio::io::AsyncWriteExt;
            let mut stream = stream;
            let body = "ok";
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                body.len(),
                body
            );
            let _ = stream.write_all(resp.as_bytes()).await;
            let _ = stream.shutdown().await;
            return Ok(());
        }
    }

    let ws_stream = tokio_tungstenite::accept_async(stream).await?;
    let (mut ws_sink, mut ws_stream) = ws_stream.split();

    let (peer_tx, mut peer_rx) = mpsc::unbounded_channel::<Message>();
    let peer_id: String = {
        let mut rng = thread_rng();
        (0..12).map(|_| rng.sample(Alphanumeric) as char).collect()
    };

    // Forward outbound messages from channel to WebSocket
    tokio::spawn(async move {
        while let Some(msg) = peer_rx.recv().await {
            if ws_sink.send(msg).await.is_err() {
                break;
            }
        }
    });

    let mut current_room_code: Option<String> = None;
    let mut current_remote_sid: Option<String> = None;
    let mut rate_window_sec = now_sec();
    let mut messages_in_window = 0;

    while let Some(msg_result) = ws_stream.next().await {
        let msg = match msg_result {
            Ok(m) => m,
            Err(_) => break,
        };

        match msg {
            Message::Text(text) => {
                if text.len() > MAX_MESSAGE_SIZE {
                    let _ = peer_tx.send(Message::Text(
                        json!({"type": "error", "message": "Message exceeds size limit"}).to_string(),
                    ));
                    continue;
                }

                // Rate limiting
                let current_sec = now_sec();
                if current_sec == rate_window_sec {
                    messages_in_window += 1;
                    if messages_in_window > MAX_MESSAGES_PER_SEC {
                        let _ = peer_tx.send(Message::Text(
                            json!({"type": "error", "message": "Rate limit exceeded"}).to_string(),
                        ));
                        continue;
                    }
                } else {
                    rate_window_sec = current_sec;
                    messages_in_window = 1;
                }

                let parsed: Value = match serde_json::from_str(&text) {
                    Ok(v) => v,
                    Err(_) => {
                        let _ = peer_tx.send(Message::Text(
                            json!({"type": "error", "message": "Invalid JSON payload"}).to_string(),
                        ));
                        continue;
                    }
                };

                let msg_type = parsed.get("type").and_then(|t| t.as_str()).unwrap_or("");

                match msg_type {
                    "ping" => {
                        let client_ts = parsed.get("clientTimestamp").and_then(|t| t.as_i64()).unwrap_or(0);
                        let pong = json!({
                            "type": "pong",
                            "clientTimestamp": client_ts,
                            "serverTimestamp": now_ms(),
                        });
                        let _ = peer_tx.send(Message::Text(pong.to_string()));
                    }

                    "create_room" => {
                        let username = parsed
                            .get("username")
                            .and_then(|u| u.as_str())
                            .unwrap_or("Host")
                            .to_string();

                        let code = {
                            let mut write_guard = rooms.write().await;
                            let mut c = generate_room_code();
                            while write_guard.contains_key(&c) {
                                c = generate_room_code();
                            }
                            let mut room = Room::new(c.clone(), peer_id.clone());
                            room.peers.insert(
                                peer_id.clone(),
                                Peer {
                                    id: peer_id.clone(),
                                    username: username.clone(),
                                    role: "host".to_string(),
                                    is_buffering: false,
                                    tx: peer_tx.clone(),
                                },
                            );
                            let room_state = room.to_room_state_json();
                            write_guard.insert(c.clone(), room);

                            let reply = json!({
                                "type": "room_joined",
                                "roomCode": c,
                                "peerId": peer_id,
                                "role": "host",
                                "roomState": room_state,
                            });
                            let _ = peer_tx.send(Message::Text(reply.to_string()));
                            c
                        };
                        current_room_code = Some(code);
                    }

                    "join_room" => {
                        let req_code = parsed
                            .get("roomCode")
                            .and_then(|c| c.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_uppercase();
                        let username = parsed
                            .get("username")
                            .and_then(|u| u.as_str())
                            .unwrap_or("Listener")
                            .to_string();

                        let mut write_guard = rooms.write().await;
                        if let Some(room) = write_guard.get_mut(&req_code) {
                            if room.is_locked {
                                let _ = peer_tx.send(Message::Text(
                                    json!({"type": "error", "message": "Room is locked by host"}).to_string(),
                                ));
                                continue;
                            }
                            if room.peers.len() >= MAX_PEERS_PER_ROOM {
                                let _ = peer_tx.send(Message::Text(
                                    json!({"type": "error", "message": "Room is full (max 50 peers)"}).to_string(),
                                ));
                                continue;
                            }

                            let role = if room.peers.is_empty() {
                                room.host_peer_id = peer_id.clone();
                                "host".to_string()
                            } else {
                                "listener".to_string()
                            };

                            let new_peer_json = json!({
                                "id": peer_id.clone(),
                                "username": username.clone(),
                                "role": role.clone(),
                                "isBuffering": false,
                            });

                            // Notify existing peers
                            room.broadcast(
                                &json!({
                                    "type": "peer_joined",
                                    "peer": new_peer_json,
                                }),
                                Some(&peer_id),
                            );

                            room.peers.insert(
                                peer_id.clone(),
                                Peer {
                                    id: peer_id.clone(),
                                    username: username.clone(),
                                    role: role.clone(),
                                    is_buffering: false,
                                    tx: peer_tx.clone(),
                                },
                            );
                            room.touch();

                            let reply = json!({
                                "type": "room_joined",
                                "roomCode": req_code,
                                "peerId": peer_id,
                                "role": role,
                                "roomState": room.to_room_state_json(),
                            });
                            let _ = peer_tx.send(Message::Text(reply.to_string()));
                            current_room_code = Some(req_code);
                        } else {
                            let _ = peer_tx.send(Message::Text(
                                json!({"type": "error", "message": "Room not found"}).to_string(),
                            ));
                        }
                    }

                    "leave_room" => {
                        if let Some(ref code) = current_room_code {
                            handle_peer_leave(&peer_id, code, &rooms).await;
                            current_room_code = None;
                        }
                    }

                    "sync_playback" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                let can_control = match room.peers.get(&peer_id) {
                                    Some(p) => match room.control_mode.as_str() {
                                        "anyone" => true,
                                        "djsAndHost" => p.role == "host" || p.role == "dj",
                                        _ => p.role == "host",
                                    },
                                    None => false,
                                };

                                if can_control {
                                    if let Some(state) = parsed.get("state") {
                                        room.playback_state = Some(state.clone());
                                        room.touch();
                                        room.broadcast(
                                            &json!({
                                                "type": "playback_state",
                                                "state": state,
                                            }),
                                            Some(&peer_id),
                                        );
                                    }
                                }
                            }
                        }
                    }

                    "buffering" => {
                        if let Some(ref code) = current_room_code {
                            let is_buf = parsed.get("isBuffering").and_then(|b| b.as_bool()).unwrap_or(false);
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                if let Some(p) = room.peers.get_mut(&peer_id) {
                                    p.is_buffering = is_buf;
                                }
                                let any_buffering = room.peers.values().any(|p| p.is_buffering);
                                let play_at = if !any_buffering { Some(now_ms() + 400) } else { None };

                                room.broadcast(
                                    &json!({
                                        "type": "buffering_state",
                                        "peerId": peer_id,
                                        "isBuffering": is_buf,
                                        "allReady": !any_buffering,
                                        "playAtServerMs": play_at,
                                    }),
                                    None,
                                );
                            }
                        }
                    }

                    "queue_update" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                let can_control = match room.peers.get(&peer_id) {
                                    Some(p) => match room.control_mode.as_str() {
                                        "anyone" => true,
                                        "djsAndHost" => p.role == "host" || p.role == "dj",
                                        _ => p.role == "host",
                                    },
                                    None => false,
                                };

                                if can_control {
                                    if let Some(tracks) = parsed.get("tracks").and_then(|t| t.as_array()) {
                                        room.queue = tracks.clone();
                                        room.touch();
                                        room.broadcast(
                                            &json!({
                                                "type": "queue_state",
                                                "tracks": room.queue,
                                            }),
                                            Some(&peer_id),
                                        );
                                    }
                                }
                            }
                        }
                    }

                    "suggest_track" => {
                        if let Some(ref code) = current_room_code {
                            let read_guard = rooms.read().await;
                            if let Some(room) = read_guard.get(code) {
                                if let Some(track) = parsed.get("track") {
                                    let username = room.peers.get(&peer_id).map(|p| p.username.as_str()).unwrap_or("Someone");
                                    room.broadcast(
                                        &json!({
                                            "type": "track_suggested",
                                            "fromPeerId": peer_id,
                                            "username": username,
                                            "track": track,
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    "vote_skip" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                let vote = parsed.get("vote").and_then(|v| v.as_bool()).unwrap_or(true);
                                if vote {
                                    room.skip_votes.insert(peer_id.clone());
                                } else {
                                    room.skip_votes.remove(&peer_id);
                                }

                                let total_peers = room.peers.len();
                                let votes = room.skip_votes.len();
                                let is_host = room.host_peer_id == peer_id;
                                let threshold_met = (votes * 2 >= total_peers && total_peers > 0) || is_host;

                                room.broadcast(
                                    &json!({
                                        "type": "skip_vote_update",
                                        "votes": votes,
                                        "required": (total_peers + 1) / 2,
                                        "thresholdMet": threshold_met,
                                    }),
                                    None,
                                );

                                if threshold_met {
                                    room.skip_votes.clear();
                                    room.broadcast(
                                        &json!({
                                            "type": "skip_triggered",
                                            "byPeerId": peer_id,
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    "reaction" => {
                        if let Some(ref code) = current_room_code {
                            let read_guard = rooms.read().await;
                            if let Some(room) = read_guard.get(code) {
                                let emoji = parsed.get("emoji").and_then(|e| e.as_str()).unwrap_or("❤️");
                                let username = room.peers.get(&peer_id).map(|p| p.username.as_str()).unwrap_or("User");
                                room.broadcast(
                                    &json!({
                                        "type": "reaction_broadcast",
                                        "fromPeerId": peer_id,
                                        "username": username,
                                        "emoji": emoji,
                                        "timestamp": now_ms(),
                                    }),
                                    None,
                                );
                            }
                        }
                    }

                    "chat_message" => {
                        if let Some(ref code) = current_room_code {
                            let read_guard = rooms.read().await;
                            if let Some(room) = read_guard.get(code) {
                                let text = parsed.get("text").and_then(|t| t.as_str()).unwrap_or("").trim();
                                if !text.is_empty() && text.len() <= 500 {
                                    let username = room.peers.get(&peer_id).map(|p| p.username.as_str()).unwrap_or("User");
                                    room.broadcast(
                                        &json!({
                                            "type": "chat_broadcast",
                                            "fromPeerId": peer_id,
                                            "username": username,
                                            "text": text,
                                            "timestamp": now_ms(),
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    "set_role" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                if room.host_peer_id == peer_id {
                                    let target_id = parsed.get("targetPeerId").and_then(|p| p.as_str()).unwrap_or("");
                                    let new_role = parsed.get("role").and_then(|r| r.as_str()).unwrap_or("listener");
                                    if let Some(target) = room.peers.get_mut(target_id) {
                                        target.role = new_role.to_string();
                                        room.broadcast(
                                            &json!({
                                                "type": "peer_role_updated",
                                                "peerId": target_id,
                                                "role": new_role,
                                            }),
                                            None,
                                        );
                                    }
                                }
                            }
                        }
                    }

                    "set_control_mode" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                if room.host_peer_id == peer_id {
                                    let mode = parsed.get("mode").and_then(|m| m.as_str()).unwrap_or("hostOnly");
                                    room.control_mode = mode.to_string();
                                    room.broadcast(
                                        &json!({
                                            "type": "control_mode_updated",
                                            "mode": mode,
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    "lock_room" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                if room.host_peer_id == peer_id {
                                    let locked = parsed.get("locked").and_then(|l| l.as_bool()).unwrap_or(false);
                                    room.is_locked = locked;
                                    room.broadcast(
                                        &json!({
                                            "type": "room_lock_updated",
                                            "isLocked": locked,
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    "kick_peer" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                if room.host_peer_id == peer_id {
                                    let target_id = parsed.get("targetPeerId").and_then(|p| p.as_str()).unwrap_or("");
                                    if target_id != peer_id {
                                        if let Some(kicked) = room.peers.remove(target_id) {
                                            let _ = kicked.tx.send(Message::Text(
                                                json!({"type": "kicked", "reason": "Removed by host"}).to_string(),
                                            ));
                                            room.broadcast(
                                                &json!({
                                                    "type": "peer_left",
                                                    "peerId": target_id,
                                                    "reason": "kicked",
                                                }),
                                                None,
                                            );
                                        }
                                    }
                                }
                            }
                        }
                    }

                    "update_room_meta" => {
                        if let Some(ref code) = current_room_code {
                            let mut write_guard = rooms.write().await;
                            if let Some(room) = write_guard.get_mut(code) {
                                let is_host = room.host_peer_id == peer_id;
                                if is_host {
                                    if let Some(name) = parsed.get("roomName").and_then(|v| v.as_str()) {
                                        let trimmed = name.trim();
                                        if !trimmed.is_empty() && trimmed.len() <= 60 {
                                            room.room_name = trimmed.to_string();
                                        }
                                    }
                                    if let Some(hex) = parsed.get("accentHex").and_then(|v| v.as_str()) {
                                        if hex.starts_with('#') && hex.len() <= 9 {
                                            room.accent_hex = hex.to_string();
                                        }
                                    }
                                    if let Some(q) = parsed.get("audioQuality").and_then(|v| v.as_str()) {
                                        if matches!(q, "standard" | "high256" | "lossless") {
                                            room.audio_quality = q.to_string();
                                        }
                                    }
                                    if let Some(vm) = parsed.get("watchVideoMode").and_then(|v| v.as_bool()) {
                                        room.watch_video_mode = vm;
                                    }
                                    room.touch();
                                    room.broadcast(
                                        &json!({
                                            "type": "room_meta_updated",
                                            "roomName": room.room_name,
                                            "accentHex": room.accent_hex,
                                            "audioQuality": room.audio_quality,
                                            "watchVideoMode": room.watch_video_mode,
                                        }),
                                        None,
                                    );
                                }
                            }
                        }
                    }

                    // E2E Encrypted Phone Remote channel (relay forwards ONLY opaque ciphertext)
                    "remote_host_register" => {
                        let sid = parsed
                            .get("sessionId")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_string();
                        if sid.len() >= 6 && sid.len() <= 64 {
                            let mut guard = remote_sessions.write().await;
                            let entry = guard.entry(sid.clone()).or_insert_with(|| RemoteSession {
                                host_peer_id: peer_id.clone(),
                                peers: HashMap::new(),
                                last_activity: now_sec(),
                            });
                            entry.host_peer_id = peer_id.clone();
                            entry.peers.insert(peer_id.clone(), peer_tx.clone());
                            entry.last_activity = now_sec();
                            current_remote_sid = Some(sid.clone());
                            let _ = peer_tx.send(Message::Text(
                                json!({
                                    "type": "remote_host_ready",
                                    "sessionId": sid,
                                    "peerId": peer_id,
                                })
                                .to_string(),
                            ));
                        }
                    }

                    "remote_join" => {
                        let sid = parsed
                            .get("sessionId")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_string();
                        let mut guard = remote_sessions.write().await;
                        if let Some(session) = guard.get_mut(&sid) {
                            if session.peers.len() < 12 {
                                session.peers.insert(peer_id.clone(), peer_tx.clone());
                                session.last_activity = now_sec();
                                current_remote_sid = Some(sid.clone());
                                let _ = peer_tx.send(Message::Text(
                                    json!({
                                        "type": "remote_joined",
                                        "sessionId": sid,
                                        "peerId": peer_id,
                                    })
                                    .to_string(),
                                ));
                            }
                        } else {
                            let _ = peer_tx.send(Message::Text(
                                json!({
                                    "type": "remote_error",
                                    "message": "Remote session not found or offline",
                                })
                                .to_string(),
                            ));
                        }
                    }

                    "remote_cipher" => {
                        if let Some(ref sid) = current_remote_sid {
                            let mut guard = remote_sessions.write().await;
                            if let Some(session) = guard.get_mut(sid) {
                                session.last_activity = now_sec();
                                let forwarded = json!({
                                    "type": "remote_cipher",
                                    "sessionId": sid,
                                    "fromPeerId": peer_id,
                                    "nonce": parsed.get("nonce").cloned().unwrap_or(Value::Null),
                                    "ciphertext": parsed.get("ciphertext").cloned().unwrap_or(Value::Null),
                                    "mac": parsed.get("mac").cloned().unwrap_or(Value::Null),
                                    "seq": parsed.get("seq").cloned().unwrap_or(Value::Null),
                                })
                                .to_string();
                                let target_peer = parsed.get("toPeerId").and_then(|v| v.as_str());
                                for (pid, tx) in &session.peers {
                                    if pid == &peer_id {
                                        continue;
                                    }
                                    if let Some(target) = target_peer {
                                        if pid != target {
                                            continue;
                                        }
                                    }
                                    let _ = tx.send(Message::Text(forwarded.clone()));
                                }
                            }
                        }
                    }

                    _ => {}
                }
            }
            Message::Close(_) => break,
            _ => {}
        }
    }

    // Clean disconnect
    if let Some(ref code) = current_room_code {
        handle_peer_leave(&peer_id, code, &rooms).await;
    }
    if let Some(ref sid) = current_remote_sid {
        let mut guard = remote_sessions.write().await;
        if let Some(session) = guard.get_mut(sid) {
            session.peers.remove(&peer_id);
            if session.host_peer_id == peer_id {
                let notice = json!({"type": "remote_host_offline", "sessionId": sid}).to_string();
                for tx in session.peers.values() {
                    let _ = tx.send(Message::Text(notice.clone()));
                }
            }
        }
    }

    Ok(())
}

async fn handle_peer_leave(peer_id: &str, room_code: &str, rooms: &SharedRooms) {
    let mut write_guard = rooms.write().await;
    if let Some(room) = write_guard.get_mut(room_code) {
        room.peers.remove(peer_id);
        room.skip_votes.remove(peer_id);
        room.touch();

        room.broadcast(
            &json!({
                "type": "peer_left",
                "peerId": peer_id,
                "reason": "disconnected",
            }),
            None,
        );

        // Host migration if host left
        if room.host_peer_id == peer_id && !room.peers.is_empty() {
            if let Some(next_host_id) = room.peers.keys().next().cloned() {
                room.host_peer_id = next_host_id.clone();
                if let Some(new_host) = room.peers.get_mut(&next_host_id) {
                    new_host.role = "host".to_string();
                }
                println!("[Argon Relay] Host migrated to {} in room {}", next_host_id, room_code);
                room.broadcast(
                    &json!({
                        "type": "host_migrated",
                        "newHostPeerId": next_host_id,
                    }),
                    None,
                );
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_generate_room_code_format() {
        let code = generate_room_code();
        assert!(code.starts_with("ARGN-"));
        assert_eq!(code.len(), 9);
        let suffix = &code[5..];
        for ch in suffix.chars() {
            assert!("23456789ABCDEFGHJKLMNPQRSTUVWXYZ".contains(ch));
        }
    }

    #[test]
    fn test_room_state_serialization() {
        let mut room = Room::new("ARGN-TEST".to_string(), "host-123".to_string());
        let (tx, _rx) = mpsc::unbounded_channel();
        room.peers.insert(
            "host-123".to_string(),
            Peer {
                id: "host-123".to_string(),
                username: "HostUser".to_string(),
                role: "host".to_string(),
                is_buffering: false,
                tx,
            },
        );
        let state = room.to_room_state_json();
        assert_eq!(state["code"], "ARGN-TEST");
        assert_eq!(state["hostPeerId"], "host-123");
        assert_eq!(state["peers"].as_array().unwrap().len(), 1);
    }
}
