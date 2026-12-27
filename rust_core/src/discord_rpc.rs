use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use parking_lot::Mutex;
use lazy_static::lazy_static;

const DEFAULT_CLIENT_ID: &str = "1581743299931414630";
const MAX_IPC_PAYLOAD_BYTES: usize = 65536;

pub struct DiscordRpcManager {
    pipe: Mutex<Option<File>>,
    client_id: Mutex<String>,
    last_status: Mutex<String>,
}

lazy_static! {
    static ref DISCORD_RPC: DiscordRpcManager = DiscordRpcManager {
        pipe: Mutex::new(None),
        client_id: Mutex::new(DEFAULT_CLIENT_ID.to_string()),
        last_status: Mutex::new("DISCONNECTED".to_string()),
    };
}

/// Connects to the local Discord client over Windows Named Pipe IPC
pub fn connect(client_id: Option<String>) -> bool {
    #[cfg(windows)]
    {
        let mut pipe_guard = DISCORD_RPC.pipe.lock();
        if pipe_guard.is_some() {
            *DISCORD_RPC.last_status.lock() = "CONNECTED".to_string();
            return true;
        }

        let cid = client_id.unwrap_or_else(|| DISCORD_RPC.client_id.lock().clone());
        if cid.trim().is_empty() {
            *DISCORD_RPC.last_status.lock() = "MISSING_APP_ID".to_string();
            return false;
        }
        *DISCORD_RPC.client_id.lock() = cid.clone();

        let mut any_pipe_found = false;
        let mut last_err = String::new();

        for i in 0..10 {
            let pipe_path = format!(r"\\.\pipe\discord-ipc-{}", i);
            match OpenOptions::new().read(true).write(true).open(&pipe_path) {
                Err(e) => {
                    // Don't print if not found, only if error on pipe 0
                    if i == 0 {
                        eprintln!("[DiscordRpc] Open pipe 0 failed: {:?}", e);
                    }
                    if e.raw_os_error() != Some(2) {
                        last_err = format!("OS error {:?}", e);
                    }
                }
                Ok(mut file) => {
                    any_pipe_found = true;
                    eprintln!("[DiscordRpc] Successfully opened {}", pipe_path);
                    // Handshake Opcode 0
                    let handshake_json = format!(r#"{{"v":1,"client_id":"{}"}}"#, cid);
                    let json_bytes = handshake_json.as_bytes();

                    let mut header = [0u8; 8];
                    header[0..4].copy_from_slice(&0u32.to_le_bytes()); // Opcode 0
                    header[4..8].copy_from_slice(&(json_bytes.len() as u32).to_le_bytes());

                    if let Err(e) = file.write_all(&header) {
                        eprintln!("[DiscordRpc] Failed to write header: {:?}", e);
                        last_err = format!("Write header failed: {:?}", e);
                        continue;
                    }
                    if let Err(e) = file.write_all(json_bytes) {
                        eprintln!("[DiscordRpc] Failed to write json: {:?}", e);
                        last_err = format!("Write json failed: {:?}", e);
                        continue;
                    }
                    if let Err(e) = file.flush() {
                        eprintln!("[DiscordRpc] Failed to flush: {:?}", e);
                        last_err = format!("Flush failed: {:?}", e);
                        continue;
                    }

                    // Check pipe readiness non-blockingly via PeekNamedPipe before reading
                    use std::os::windows::io::AsRawHandle;
                    let handle = file.as_raw_handle();
                    let mut bytes_avail = 0u32;
                    let mut ready = false;
                    for _attempt in 0..15 {
                        unsafe {
                            extern "system" {
                                fn PeekNamedPipe(
                                    hNamedPipe: *mut std::ffi::c_void,
                                    lpBuffer: *mut u8,
                                    nBufferSize: u32,
                                    lpBytesRead: *mut u32,
                                    lpTotalBytesAvail: *mut u32,
                                    lpBytesLeftThisMessage: *mut u32,
                                ) -> i32;
                            }
                            let ret = PeekNamedPipe(handle as _, std::ptr::null_mut(), 0, std::ptr::null_mut(), &mut bytes_avail, std::ptr::null_mut());
                            if ret != 0 {
                                if bytes_avail >= 8 {
                                    eprintln!("[DiscordRpc] PeekNamedPipe ready with {} bytes", bytes_avail);
                                    ready = true;
                                    break;
                                }
                            } else {
                                eprintln!("[DiscordRpc] PeekNamedPipe failed: OS error {}", std::io::Error::last_os_error());
                                break;
                            }
                        }
                        std::thread::sleep(std::time::Duration::from_millis(50));
                    }
                    if !ready {
                        eprintln!("[DiscordRpc] Pipe not ready after waiting (bytes_avail={})", bytes_avail);
                        last_err = "Pipe response timeout".to_string();
                        continue;
                    }

                    // Read handshake response with safe bounds
                    let mut resp_header = [0u8; 8];
                    if let Err(e) = file.read_exact(&mut resp_header) {
                        eprintln!("[DiscordRpc] Failed to read resp_header: {:?}", e);
                        last_err = format!("Read header failed: {:?}", e);
                        continue;
                    }

                    let resp_op = u32::from_le_bytes(resp_header[0..4].try_into().unwrap_or([0; 4]));
                    let resp_len = u32::from_le_bytes(resp_header[4..8].try_into().unwrap_or([0; 4])) as usize;
                    eprintln!("[DiscordRpc] resp_op={}, resp_len={}", resp_op, resp_len);

                    if resp_len > MAX_IPC_PAYLOAD_BYTES {
                        eprintln!("[DiscordRpc] resp_len > MAX_IPC_PAYLOAD_BYTES");
                        last_err = "Response too large".to_string();
                        continue;
                    }

                    let mut resp_payload = vec![0u8; resp_len];
                    if let Err(e) = file.read_exact(&mut resp_payload) {
                        eprintln!("[DiscordRpc] Failed to read payload: {:?}", e);
                        last_err = format!("Read payload failed: {:?}", e);
                        continue;
                    }

                    let resp_str = String::from_utf8_lossy(&resp_payload);
                    eprintln!("[DiscordRpc] Handshake response: {}", resp_str);
                    if resp_op == 1 && resp_str.contains("READY") {
                        eprintln!("[DiscordRpc] Connected to Discord pipe {} with client {}", pipe_path, cid);
                        *DISCORD_RPC.last_status.lock() = "CONNECTED".to_string();
                        *pipe_guard = Some(file);
                        return true;
                    } else {
                        last_err = format!("Unexpected response: {}", resp_str);
                    }
                }
            }
        }

        if !any_pipe_found {
            *DISCORD_RPC.last_status.lock() = "DISCORD_NOT_RUNNING".to_string();
        } else {
            *DISCORD_RPC.last_status.lock() = format!("ERROR: {}", last_err);
        }
        false
    }
    #[cfg(not(windows))]
    {
        let _ = client_id;
        *DISCORD_RPC.last_status.lock() = "NOT_SUPPORTED".to_string();
        false
    }
}

/// Returns the current Discord RPC status string
pub fn get_status() -> String {
    DISCORD_RPC.last_status.lock().clone()
}

/// Updates the rich presence activity
pub fn set_activity(activity_json: &str) -> bool {
    #[cfg(windows)]
    {
        let mut pipe_guard = DISCORD_RPC.pipe.lock();
        if pipe_guard.is_none() {
            drop(pipe_guard);
            if !connect(None) {
                return false;
            }
            pipe_guard = DISCORD_RPC.pipe.lock();
        }

        let file = match pipe_guard.as_mut() {
            Some(f) => f,
            None => return false,
        };

        let pid = std::process::id();
        let nonce = format!("{}", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_micros()).unwrap_or(0));
        let frame_payload = format!(
            r#"{{"cmd":"SET_ACTIVITY","args":{{"pid":{},"activity":{}}},"nonce":"{}"}}"#,
            pid, activity_json, nonce
        );
        eprintln!("[DiscordRpc] SET_ACTIVITY frame: {}", frame_payload);
        let json_bytes = frame_payload.as_bytes();

        let mut header = [0u8; 8];
        header[0..4].copy_from_slice(&1u32.to_le_bytes()); // Opcode 1 = FRAME
        header[4..8].copy_from_slice(&(json_bytes.len() as u32).to_le_bytes());

        if file.write_all(&header).is_err() || file.write_all(json_bytes).is_err() || file.flush().is_err() {
            *pipe_guard = None; // Invalidate broken pipe
            *DISCORD_RPC.last_status.lock() = "DISCORD_NOT_RUNNING".to_string();
            return false;
        }

        // Drain and inspect response frame to catch ERROR replies or broken pipes
        use std::os::windows::io::AsRawHandle;
        let handle = file.as_raw_handle();
        let mut bytes_avail = 0u32;
        for _ in 0..8 {
            unsafe {
                extern "system" {
                    fn PeekNamedPipe(
                        hNamedPipe: *mut std::ffi::c_void,
                        lpBuffer: *mut u8,
                        nBufferSize: u32,
                        lpBytesRead: *mut u32,
                        lpTotalBytesAvail: *mut u32,
                        lpBytesLeftThisMessage: *mut u32,
                    ) -> i32;
                }
                let ok_peek = PeekNamedPipe(
                    handle as _,
                    std::ptr::null_mut(),
                    0,
                    std::ptr::null_mut(),
                    &mut bytes_avail,
                    std::ptr::null_mut(),
                );
                if ok_peek == 0 {
                    *pipe_guard = None;
                    *DISCORD_RPC.last_status.lock() = "DISCORD_NOT_RUNNING".to_string();
                    return false;
                }
                if bytes_avail >= 8 {
                    break;
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(8));
        }

        if bytes_avail >= 8 {
            let mut resp_header = [0u8; 8];
            if file.read_exact(&mut resp_header).is_ok() {
                let resp_len =
                    u32::from_le_bytes(resp_header[4..8].try_into().unwrap_or([0; 4])) as usize;
                if resp_len > 0 && resp_len <= MAX_IPC_PAYLOAD_BYTES {
                    let mut resp_body = vec![0u8; resp_len];
                    if file.read_exact(&mut resp_body).is_ok() {
                        let body = String::from_utf8_lossy(&resp_body);
                        eprintln!("[DiscordRpc] IPC SET_ACTIVITY reply: {}", body);
                        if body.contains(r#""evt":"ERROR""#) {
                            *DISCORD_RPC.last_status.lock() = format!("ERROR: {}", body);
                            return false;
                        }
                    }
                }
            }
        }

        *DISCORD_RPC.last_status.lock() = "CONNECTED".to_string();
        true
    }
    #[cfg(not(windows))]
    {
        let _ = activity_json;
        false
    }
}

/// Clears the active Discord presence
pub fn clear_activity() -> bool {
    #[cfg(windows)]
    {
        let mut pipe_guard = DISCORD_RPC.pipe.lock();
        let file = match pipe_guard.as_mut() {
            Some(f) => f,
            None => return false,
        };

        let pid = std::process::id();
        let nonce = format!("{}", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_micros()).unwrap_or(0));
        let frame_payload = format!(
            r#"{{"cmd":"SET_ACTIVITY","args":{{"pid":{},"activity":null}},"nonce":"{}"}}"#,
            pid, nonce
        );
        let json_bytes = frame_payload.as_bytes();

        let mut header = [0u8; 8];
        header[0..4].copy_from_slice(&1u32.to_le_bytes()); // Opcode 1
        header[4..8].copy_from_slice(&(json_bytes.len() as u32).to_le_bytes());

        if file.write_all(&header).is_err() || file.write_all(json_bytes).is_err() || file.flush().is_err() {
            *pipe_guard = None;
            *DISCORD_RPC.last_status.lock() = "DISCORD_NOT_RUNNING".to_string();
            return false;
        }

        true
    }
    #[cfg(not(windows))]
    {
        false
    }
}

/// Disconnects from Discord named pipe
pub fn disconnect() {
    let mut pipe_guard = DISCORD_RPC.pipe.lock();
    *pipe_guard = None;
    *DISCORD_RPC.last_status.lock() = "DISCONNECTED".to_string();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_connect_discord() {
        let connected = connect(None);
        println!("Connected to Discord: {}", connected);
        if connected {
            let activity = r#"{"name":"ArgonMusic","type":2,"status_display_type":0,"details":"Testing Discord Presence","state":"ArgonMusic Team","buttons":[{"label":"ArgonMusic Website","url":"https://argonmusic.vercel.app"}]}"#;
            let set_res = set_activity(activity);
            println!("Set activity result: {}", set_res);
            assert!(set_res);
            let _ = clear_activity();
            disconnect();
        }
    }
}

