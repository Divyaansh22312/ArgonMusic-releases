use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use parking_lot::Mutex;
use lazy_static::lazy_static;

lazy_static! {
    static ref LOG_MUTEX: Mutex<()> = Mutex::new(());
}

fn find_log_path() -> PathBuf {
    let candidates = [
        PathBuf::from("logs/playback.log"),
        PathBuf::from("../logs/playback.log"),
        PathBuf::from("../../logs/playback.log"),
    ];

    for c in &candidates {
        if let Some(parent) = c.parent() {
            if parent.exists() {
                return c.clone();
            }
        }
    }

    // Default to creating logs directory in current directory
    let _ = fs::create_dir_all("logs");
    PathBuf::from("logs/playback.log")
}

pub fn log_playback(step: &str, details: &str) {
    let _guard = LOG_MUTEX.lock();
    let path = find_log_path();

    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }

    let timestamp = chrono_timestamp();
    let line = format!("[{}] [{}] {}\n", timestamp, step, details);

    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&path) {
        let _ = file.write_all(line.as_bytes());
    } else {
        // Fallback when installed in a read-only directory (e.g. Program Files)
        let fallback = crate::get_writable_temp_dir().join("argon_playback.log");
        if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&fallback) {
            let _ = file.write_all(line.as_bytes());
        }
    }

    eprintln!("[PlaybackLog] [{}] {}", step, details);
}

/// Sanitize URL to remove sensitive signatures, tokens, and cookies
pub fn sanitize_url(raw_url: &str) -> String {
    if let Ok(parsed) = url::Url::parse(raw_url) {
        let host = parsed.host_str().unwrap_or("unknown");
        let path = parsed.path();
        let query_pairs: Vec<String> = parsed.query_pairs()
            .map(|(k, v)| {
                if k == "sig" || k == "signature" || k == "s" || k == "pot" || k == "key" || k == "token" {
                    format!("{}=[REDACTED]", k)
                } else if v.len() > 40 {
                    format!("{}=[TRUNCATED:{}]", k, v.len())
                } else {
                    format!("{}={}", k, v)
                }
            })
            .collect();
        format!("{}://{}{}?{} (len={})", parsed.scheme(), host, path, query_pairs.join("&"), raw_url.len())
    } else {
        if raw_url.len() > 60 {
            format!("{}... (len={})", &raw_url[..40], raw_url.len())
        } else {
            raw_url.to_string()
        }
    }
}

fn chrono_timestamp() -> String {
    // Generate ISO-like UTC timestamp without heavy chrono dep
    use std::time::SystemTime;
    let now = SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let sec = now % 60;
    let min = (now / 60) % 60;
    let hour = (now / 3600) % 24;
    format!("{:02}:{:02}:{:02} UTC", hour, min, sec)
}
