use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use std::path::PathBuf;
use std::fs;

#[cfg(target_os = "windows")]
use windows::Win32::Security::Cryptography::{CryptProtectData, CryptUnprotectData, CRYPT_INTEGER_BLOB};
#[cfg(target_os = "windows")]
use windows::Win32::Foundation::{LocalFree, HLOCAL};
#[cfg(target_os = "windows")]
use windows::core::PCWSTR;
use parking_lot::RwLock;
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha1::Sha1;
use sha2::{Digest, Sha256};
use crate::playback_logger::{log_playback, sanitize_url};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InnerTubeTrack {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_ms: u64,
    pub thumbnail_url: String,
    pub is_explicit: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InnerTubeShelf {
    pub title: String,
    pub items: Vec<InnerTubeTrack>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InnerTubeGenreItem {
    pub title: String,
    pub browse_id: String,
    pub params: String,
    pub category: String,
    pub thumbnail_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InnerTubeCategoryPage {
    pub header_title: String,
    pub hero_thumbnail: Option<String>,
    pub shelves: Vec<InnerTubeShelf>,
    pub related_chips: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StreamResolutionResult {
    pub url: String,
    pub codec: String,
    pub container: String,
    pub bitrate_kbps: u32,
    pub sample_rate: u32,
    pub duration_ms: u64,
    pub is_direct: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExtractorConfig {
    pub version: u32,
    pub primary_client_name: String,
    pub primary_client_version: String,
    pub primary_client_id: String,
    pub primary_user_agent: String,
    pub fallback_client_name: String,
    pub fallback_client_version: String,
    pub fallback_client_id: String,
    pub fallback_user_agent: String,
    pub signature_timestamp: u64,
}

impl Default for ExtractorConfig {
    fn default() -> Self {
        Self {
            version: 1,
            primary_client_name: "VISIONOS".to_string(),
            primary_client_version: "1.02".to_string(),
            primary_client_id: "101".to_string(),
            primary_user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15".to_string(),
            fallback_client_name: "ANDROID".to_string(),
            fallback_client_version: "21.26.364".to_string(),
            fallback_client_id: "3".to_string(),
            fallback_user_agent: "com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip".to_string(),
            signature_timestamp: 20760,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SignedExtractorConfig {
    pub config: ExtractorConfig,
    pub signature: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineHealthStatus {
    pub status: String, // "OK", "Degraded", "Broken"
    pub details: String,
    pub version: u32,
    pub active_client: String,
}

pub struct InnerTubeClient {
    http: reqwest::blocking::Client,
    cookies: RwLock<Option<String>>,
    sapisid: RwLock<Option<String>>,
    config: RwLock<ExtractorConfig>,
    cached_visitor_data: RwLock<Option<String>>,
    last_stream_ok: RwLock<Option<bool>>,
    last_stream_error: RwLock<Option<String>>,
}

lazy_static::lazy_static! {
    pub static ref YTM_CLIENT: Arc<InnerTubeClient> = Arc::new(InnerTubeClient::new());
}

fn get_run_page_type(run: &Value) -> &str {
    run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/browseEndpointContextMusicConfig/pageType")
        .or_else(|| run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/musicBrowseEndpointContextSupportedConfigs/browseEndpointPageType"))
        .and_then(|v| v.as_str())
        .unwrap_or("")
}

impl InnerTubeClient {
    pub fn new() -> Self {
        let http = reqwest::blocking::Client::builder()
            .timeout(std::time::Duration::from_secs(12))
            .connect_timeout(std::time::Duration::from_secs(4))
            .tcp_nodelay(true)
            .tcp_keepalive(Some(std::time::Duration::from_secs(20)))
            .pool_max_idle_per_host(6)
            .build()
            .unwrap_or_else(|_| reqwest::blocking::Client::new());

        Self {
            http,
            cookies: RwLock::new(None),
            sapisid: RwLock::new(None),
            config: RwLock::new(ExtractorConfig::default()),
            cached_visitor_data: RwLock::new(None),
            last_stream_ok: RwLock::new(None),
            last_stream_error: RwLock::new(None),
        }
    }

    pub fn set_auth_cookies(&self, cookie_header: &str) {
        let mut guard = self.cookies.write();
        *guard = Some(cookie_header.to_string());

        // Extract __Secure-3PAPISID, __Secure-1PAPISID, or SAPISID
        if let Ok(re) = Regex::new(r"(?:__Secure-3PAPISID|__Secure-1PAPISID|SAPISID)\s*=\s*([^;\s]+)") {
            if let Some(caps) = re.captures(cookie_header) {
                let mut sapisid_guard = self.sapisid.write();
                *sapisid_guard = Some(caps.get(1).map_or("", |m| m.as_str().trim()).to_string());
            }
        }
    }

    pub fn clear_auth(&self) {
        *self.cookies.write() = None;
        *self.sapisid.write() = None;
    }

    pub fn is_authenticated(&self) -> bool {
        self.sapisid.read().is_some()
    }

    fn generate_auth_header(&self, origin: &str) -> Option<String> {
        let sapisid = self.sapisid.read().clone()?;
        let now_sec = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        let to_hash = format!("{} {} {}", now_sec, sapisid, origin);
        let mut hasher = Sha1::new();
        hasher.update(to_hash.as_bytes());
        let hash = format!("{:x}", hasher.finalize());

        Some(format!("SAPISIDHASH {}_{}", now_sec, hash))
    }

    pub fn compute_signature(payload: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(b"argonmusic-innertube-signing-salt-2026:");
        hasher.update(payload.as_bytes());
        format!("{:x}", hasher.finalize())
    }

    /// Resolves direct audio stream for a track ID with requested quality tier
    pub fn resolve_stream(&self, video_id: &str, quality_tier: Option<&str>) -> Result<StreamResolutionResult, String> {
        let res = self.resolve_stream_inner(video_id, quality_tier);
        match &res {
            Ok(_) => {
                *self.last_stream_ok.write() = Some(true);
                *self.last_stream_error.write() = None;
            }
            Err(err) => {
                *self.last_stream_ok.write() = Some(false);
                *self.last_stream_error.write() = Some(err.clone());
            }
        }
        res
    }

    fn resolve_stream_inner(&self, video_id: &str, quality_tier: Option<&str>) -> Result<StreamResolutionResult, String> {
        let has_cookies = self.cookies.read().is_some();
        let has_auth = self.generate_auth_header("https://www.youtube.com").is_some();
        log_playback(
            "RESOLVE_STREAM_START",
            &format!("video_id={}, quality_tier={:?}, signed_in={}, has_cookies={}", video_id, quality_tier, has_auth, has_cookies)
        );

        let cfg = self.config.read().clone();

        // Step 1: Acquire visitorData cleanly via InnerTube visitor_id API (avoids EU/carrier HTML consent walls)
        let mut visitor_data = self.cached_visitor_data.read().clone().unwrap_or_default();
        let mut sts: u64 = cfg.signature_timestamp;

        if visitor_data.is_empty() {
            let vid_payload = json!({
                "context": {
                    "client": {
                        "clientName": "IOS",
                        "clientVersion": "20.10.4",
                        "hl": "en",
                        "gl": "US"
                    }
                }
            });
            if let Ok(vid_resp) = self.http
                .post("https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false")
                .header("Content-Type", "application/json")
                .header("X-Youtube-Client-Name", "5")
                .header("X-Youtube-Client-Version", "20.10.4")
                .header("User-Agent", "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)")
                .json(&vid_payload)
                .send()
            {
                if let Ok(v) = vid_resp.json::<Value>() {
                    if let Some(vd) = v.pointer("/responseContext/visitorData").and_then(|x| x.as_str()) {
                        if !vd.is_empty() {
                            visitor_data = vd.to_string();
                            *self.cached_visitor_data.write() = Some(vd.to_string());
                        }
                    }
                }
            }
        }

        if visitor_data.is_empty() {
            let watch_url = format!("https://www.youtube.com/watch?v={}", video_id);
            if let Ok(page_resp) = self.http.get(&watch_url)
                .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
                .send()
            {
                let page_text = page_resp.text().unwrap_or_default();
                if let Ok(ytcfg_re) = Regex::new(r"ytcfg\.set\s*\(\s*(\{.+?\})\s*\)\s*;") {
                    if let Some(caps) = ytcfg_re.captures(&page_text) {
                        if let Some(json_str) = caps.get(1) {
                            if let Ok(v) = serde_json::from_str::<Value>(json_str.as_str()) {
                                if let Some(vd) = v.get("VISITOR_DATA").and_then(|x| x.as_str()) {
                                    visitor_data = vd.to_string();
                                    *self.cached_visitor_data.write() = Some(vd.to_string());
                                }
                                if let Some(s) = v.get("STS").and_then(|x| x.as_u64()) {
                                    sts = s;
                                }
                            }
                        }
                    }
                }
            }
        }

        let player_url = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false";

        // Step 2: Try Primary client (default VISIONOS client 101) FIRST —
        // reliably delivers direct unencrypted Opus/AAC streams that stream 100% to EOF without
        // PO-token mid-track 403 blocks (unlike IOS/ANDROID which reject range requests after 512 KB).
        // Try authenticated first (for Premium 256k / age-restricted tracks), then retry anonymously
        // if auth cookies are stale or challenged.
        let visionos_attempts: &[bool] = if has_cookies || has_auth { &[true, false] } else { &[false] };
        for &use_auth in visionos_attempts {
            let mut client_obj = json!({
                "clientName": cfg.primary_client_name,
                "clientVersion": cfg.primary_client_version,
                "deviceMake": "Apple",
                "deviceModel": "RealityDevice17,1",
                "userAgent": cfg.primary_user_agent,
                "osName": "visionOS",
                "osVersion": "26.5.23O471",
                "hl": "en",
                "timeZone": "UTC",
                "utcOffsetMinutes": 0
            });
            if !visitor_data.is_empty() {
                if let Some(map) = client_obj.as_object_mut() {
                    map.insert("visitorData".to_string(), json!(visitor_data));
                }
            }
            let primary_payload = json!({
                "context": {
                    "client": client_obj
                },
                "videoId": video_id,
                "playbackContext": {
                    "contentPlaybackContext": {
                        "html5Preference": "HTML5_PREF_WANTS",
                        "signatureTimestamp": sts
                    }
                },
                "contentCheckOk": true,
                "racyCheckOk": true
            });

            let mut primary_req = self.http.post(player_url)
                .header("Content-Type", "application/json")
                .header("X-Youtube-Client-Name", &cfg.primary_client_id)
                .header("X-Youtube-Client-Version", &cfg.primary_client_version)
                .header("Origin", "https://www.youtube.com")
                .header("User-Agent", &cfg.primary_user_agent);

            if !visitor_data.is_empty() {
                primary_req = primary_req.header("X-Goog-Visitor-Id", &visitor_data);
            }
            if use_auth {
                if let Some(ref cookies) = *self.cookies.read() {
                    primary_req = primary_req.header("Cookie", cookies);
                }
                if let Some(auth) = self.generate_auth_header("https://www.youtube.com") {
                    primary_req = primary_req.header("Authorization", auth);
                }
            }

            match primary_req.json(&primary_payload).send() {
                Ok(resp) => {
                    let status = resp.status();
                    if let Ok(res) = resp.json::<Value>() {
                        let playability = res.pointer("/playabilityStatus/status").and_then(|v| v.as_str()).unwrap_or("UNKNOWN");
                        let reason = res.pointer("/playabilityStatus/reason").and_then(|v| v.as_str()).unwrap_or("none");
                        let adaptive = res.pointer("/streamingData/adaptiveFormats").and_then(|v| v.as_array());
                        let progressive = res.pointer("/streamingData/formats").and_then(|v| v.as_array());
                        let num_formats = adaptive.map(|a| a.len()).unwrap_or(0);
                        let audio_count = adaptive.map(|a| a.iter().filter(|f| f.get("mimeType").and_then(|m| m.as_str()).map(|s| s.starts_with("audio/")).unwrap_or(false)).count()).unwrap_or(0);
                        let direct_count = adaptive.map(|a| a.iter().filter(|f| f.get("url").is_some()).count()).unwrap_or(0);
                        let cipher_count = adaptive.map(|a| a.iter().filter(|f| f.get("signatureCipher").is_some() || f.get("cipher").is_some()).count()).unwrap_or(0);

                        log_playback("RESOLVE_PRIMARY_CLIENT", &format!(
                            "client=VISIONOS, auth={}, http={}, playability={}, reason='{}', adaptive_formats={}, audio_formats={}, direct_urls={}, cipher_urls={}, needs_signature_or_po_token={}",
                            use_auth, status, playability, reason, num_formats, audio_count, direct_count, cipher_count, (cipher_count > 0 && direct_count == 0)
                        ));

                        if playability != "OK" {
                            eprintln!("[InnerTube] Primary player (auth={}) playability: {}, reason: {:?}", use_auth, playability, res.pointer("/playabilityStatus/reason"));
                            *self.cached_visitor_data.write() = None;
                        }
                        let fallback_dur_ms = Self::extract_video_details_duration(&res);
                        if let Some(formats) = adaptive {
                            if let Some(result) = Self::select_audio_format(formats, quality_tier, fallback_dur_ms) {
                                log_playback("RESOLVE_FORMAT_CHOSEN", &format!(
                                    "client=VISIONOS(auth={}), codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, is_direct={}, url={}",
                                    use_auth, result.codec, result.container, result.bitrate_kbps, result.sample_rate, result.is_direct, sanitize_url(&result.url)
                                ));
                                return Ok(result);
                            }
                        }
                        if let Some(prog) = progressive {
                            if let Some(result) = Self::select_progressive_fallback(prog, fallback_dur_ms) {
                                return Ok(result);
                            }
                        }
                    } else {
                        log_playback("RESOLVE_PRIMARY_CLIENT", &format!("client=VISIONOS, auth={}, http={}, json_parse_error", use_auth, status));
                    }
                }
                Err(e) => {
                    log_playback("RESOLVE_PRIMARY_CLIENT", &format!("client=VISIONOS, auth={}, network_error='{}'", use_auth, e));
                    eprintln!("[InnerTube] Primary req (auth={}) error: {}", use_auth, e);
                }
            }
        }

        // Step 3: Try ANDROID_VR client (Client 28) - direct unthrottled audio URLs without cipher/PO token
        let mut vr_client_obj = json!({
            "clientName": "ANDROID_VR",
            "clientVersion": "1.60.19",
            "deviceMake": "Oculus",
            "deviceModel": "Quest 3",
            "userAgent": "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            "osName": "Android",
            "osVersion": "12L",
            "androidSdkVersion": 32,
            "hl": "en",
            "gl": "US"
        });
        if !visitor_data.is_empty() {
            if let Some(map) = vr_client_obj.as_object_mut() {
                map.insert("visitorData".to_string(), json!(visitor_data));
            }
        }
        let vr_payload = json!({
            "context": {
                "client": vr_client_obj
            },
            "videoId": video_id,
            "playbackContext": {
                "contentPlaybackContext": {
                    "html5Preference": "HTML5_PREF_WANTS",
                    "signatureTimestamp": sts
                }
            },
            "contentCheckOk": true,
            "racyCheckOk": true
        });

        let mut vr_req = self.http.post(player_url)
            .header("Content-Type", "application/json")
            .header("X-Youtube-Client-Name", "28")
            .header("X-Youtube-Client-Version", "1.60.19")
            .header("User-Agent", "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip");

        if !visitor_data.is_empty() {
            vr_req = vr_req.header("X-Goog-Visitor-Id", &visitor_data);
        }
        if let Some(ref cookies) = *self.cookies.read() {
            vr_req = vr_req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://www.youtube.com") {
            vr_req = vr_req.header("Authorization", auth);
        }

        match vr_req.json(&vr_payload).send() {
            Ok(resp) => {
                let status = resp.status();
                if let Ok(res) = resp.json::<Value>() {
                    let playability = res.pointer("/playabilityStatus/status").and_then(|v| v.as_str()).unwrap_or("UNKNOWN");
                    let reason = res.pointer("/playabilityStatus/reason").and_then(|v| v.as_str()).unwrap_or("none");
                    let adaptive = res.pointer("/streamingData/adaptiveFormats").and_then(|v| v.as_array());
                    let num_formats = adaptive.map(|a| a.len()).unwrap_or(0);
                    let audio_count = adaptive.map(|a| a.iter().filter(|f| f.get("mimeType").and_then(|m| m.as_str()).map(|s| s.starts_with("audio/")).unwrap_or(false)).count()).unwrap_or(0);
                    let direct_count = adaptive.map(|a| a.iter().filter(|f| f.get("url").is_some()).count()).unwrap_or(0);

                    log_playback("RESOLVE_ANDROID_VR_CLIENT", &format!(
                        "client=ANDROID_VR, http={}, playability={}, reason='{}', adaptive_formats={}, audio_formats={}, direct_urls={}",
                        status, playability, reason, num_formats, audio_count, direct_count
                    ));

                    let fallback_dur_ms = Self::extract_video_details_duration(&res);
                    if let Some(formats) = adaptive {
                        if let Some(result) = Self::select_audio_format(formats, quality_tier, fallback_dur_ms) {
                            log_playback("RESOLVE_FORMAT_CHOSEN", &format!(
                                "client=ANDROID_VR, codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, is_direct={}, url={}",
                                result.codec, result.container, result.bitrate_kbps, result.sample_rate, result.is_direct, sanitize_url(&result.url)
                            ));
                            return Ok(result);
                        }
                    }
                } else {
                    log_playback("RESOLVE_ANDROID_VR_CLIENT", &format!("client=ANDROID_VR, http={}, json_parse_error", status));
                }
            }
            Err(e) => {
                log_playback("RESOLVE_ANDROID_VR_CLIENT", &format!("client=ANDROID_VR, network_error='{}'", e));
                eprintln!("[InnerTube] ANDROID_VR req error: {}", e);
            }
        }

        // Step 3.5: Try IOS_MUSIC client (client 26) against music.youtube.com
        let ios_music_payload = json!({
            "context": {
                "client": {
                    "clientName": "IOS_MUSIC",
                    "clientVersion": "7.21",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "userAgent": "com.google.ios.youtubemusic/7.21 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                    "osName": "iOS",
                    "osVersion": "18.3.2",
                    "hl": "en",
                    "gl": "US",
                    "visitorData": visitor_data
                }
            },
            "videoId": video_id,
            "contentCheckOk": true,
            "racyCheckOk": true
        });
        let mut ios_music_req = self.http
            .post("https://music.youtube.com/youtubei/v1/player?prettyPrint=false")
            .header("Content-Type", "application/json")
            .header("X-Youtube-Client-Name", "26")
            .header("X-Youtube-Client-Version", "7.21")
            .header("User-Agent", "com.google.ios.youtubemusic/7.21 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)");
        if !visitor_data.is_empty() {
            ios_music_req = ios_music_req.header("X-Goog-Visitor-Id", &visitor_data);
        }
        if let Some(ref cookies) = *self.cookies.read() {
            ios_music_req = ios_music_req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            ios_music_req = ios_music_req.header("Authorization", auth);
        }
        if let Ok(resp) = ios_music_req.json(&ios_music_payload).send() {
            if let Ok(res) = resp.json::<Value>() {
                let fallback_dur_ms = Self::extract_video_details_duration(&res);
                if let Some(formats) = res.pointer("/streamingData/adaptiveFormats").and_then(|v| v.as_array()) {
                    if let Some(result) = Self::select_audio_format(formats, quality_tier, fallback_dur_ms) {
                        log_playback("RESOLVE_FORMAT_CHOSEN", &format!(
                            "client=IOS_MUSIC, codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, is_direct={}, url={}",
                            result.codec, result.container, result.bitrate_kbps, result.sample_rate, result.is_direct, sanitize_url(&result.url)
                        ));
                        return Ok(result);
                    }
                }
            }
        }

        // Step 3.8: Try IOS client (client 5) as secondary fallback only if VISIONOS/ANDROID_VR/IOS_MUSIC failed
        let ios_payload = json!({
            "context": {
                "client": {
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "userAgent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                    "osName": "iOS",
                    "osVersion": "18.3.2",
                    "hl": "en",
                    "gl": "US",
                    "visitorData": visitor_data
                }
            },
            "videoId": video_id,
            "playbackContext": {
                "contentPlaybackContext": {
                    "html5Preference": "HTML5_PREF_WANTS",
                    "signatureTimestamp": sts
                }
            },
            "contentCheckOk": true,
            "racyCheckOk": true
        });

        let mut ios_req = self.http.post(player_url)
            .header("Content-Type", "application/json")
            .header("X-Youtube-Client-Name", "5")
            .header("X-Youtube-Client-Version", "20.10.4")
            .header("User-Agent", "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)");
        if !visitor_data.is_empty() {
            ios_req = ios_req.header("X-Goog-Visitor-Id", &visitor_data);
        }
        if let Some(ref cookies) = *self.cookies.read() {
            ios_req = ios_req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://www.youtube.com") {
            ios_req = ios_req.header("Authorization", auth);
        }

        match ios_req.json(&ios_payload).send() {
            Ok(resp) => {
                let status = resp.status();
                if let Ok(res) = resp.json::<Value>() {
                    let playability = res.pointer("/playabilityStatus/status").and_then(|v| v.as_str()).unwrap_or("UNKNOWN");
                    let reason = res.pointer("/playabilityStatus/reason").and_then(|v| v.as_str()).unwrap_or("none");
                    let adaptive = res.pointer("/streamingData/adaptiveFormats").and_then(|v| v.as_array());
                    let progressive = res.pointer("/streamingData/formats").and_then(|v| v.as_array());
                    let num_formats = adaptive.map(|a| a.len()).unwrap_or(0);
                    let audio_count = adaptive.map(|a| a.iter().filter(|f| f.get("mimeType").and_then(|m| m.as_str()).map(|s| s.starts_with("audio/")).unwrap_or(false)).count()).unwrap_or(0);
                    let direct_count = adaptive.map(|a| a.iter().filter(|f| f.get("url").is_some()).count()).unwrap_or(0);

                    log_playback("RESOLVE_IOS_CLIENT", &format!(
                        "client=IOS, http={}, playability={}, reason='{}', adaptive_formats={}, audio_formats={}, direct_urls={}",
                        status, playability, reason, num_formats, audio_count, direct_count
                    ));

                    let fallback_dur_ms = Self::extract_video_details_duration(&res);
                    if let Some(formats) = adaptive {
                        if let Some(result) = Self::select_audio_format(formats, quality_tier, fallback_dur_ms) {
                            log_playback("RESOLVE_FORMAT_CHOSEN", &format!(
                                "client=IOS, codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, is_direct={}, url={}",
                                result.codec, result.container, result.bitrate_kbps, result.sample_rate, result.is_direct, sanitize_url(&result.url)
                            ));
                            return Ok(result);
                        }
                    }
                    if let Some(prog) = progressive {
                        if let Some(result) = Self::select_progressive_fallback(prog, fallback_dur_ms) {
                            return Ok(result);
                        }
                    }
                } else {
                    log_playback("RESOLVE_IOS_CLIENT", &format!("client=IOS, http={}, json_parse_error", status));
                }
            }
            Err(e) => {
                log_playback("RESOLVE_IOS_CLIENT", &format!("client=IOS, network_error='{}'", e));
                eprintln!("[InnerTube] iOS req error: {}", e);
            }
        }

        // Step 4: Try Fallback client (default ANDROID client 3)
        let fallback_payload = json!({
            "context": {
                "client": {
                    "clientName": cfg.fallback_client_name,
                    "clientVersion": cfg.fallback_client_version,
                    "userAgent": cfg.fallback_user_agent,
                    "osName": "Android",
                    "osVersion": "11",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "videoId": video_id,
            "playbackContext": {
                "contentPlaybackContext": {
                    "html5Preference": "HTML5_PREF_WANTS",
                    "signatureTimestamp": sts
                }
            },
            "contentCheckOk": true,
            "racyCheckOk": true
        });

        let mut fallback_req = self.http.post(player_url)
            .header("Content-Type", "application/json")
            .header("X-Youtube-Client-Name", &cfg.fallback_client_id)
            .header("X-Youtube-Client-Version", &cfg.fallback_client_version)
            .header("User-Agent", &cfg.fallback_user_agent);

        if let Some(ref cookies) = *self.cookies.read() {
            fallback_req = fallback_req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://www.youtube.com") {
            fallback_req = fallback_req.header("Authorization", auth);
        }

        match fallback_req.json(&fallback_payload).send()
        {
            Ok(resp) => {
                let status = resp.status();
                if let Ok(res) = resp.json::<Value>() {
                    let playability = res.pointer("/playabilityStatus/status").and_then(|v| v.as_str()).unwrap_or("UNKNOWN");
                    let reason = res.pointer("/playabilityStatus/reason").and_then(|v| v.as_str()).unwrap_or("none");
                    let adaptive = res.pointer("/streamingData/adaptiveFormats").and_then(|v| v.as_array());
                    let num_formats = adaptive.map(|a| a.len()).unwrap_or(0);
                    let audio_count = adaptive.map(|a| a.iter().filter(|f| f.get("mimeType").and_then(|m| m.as_str()).map(|s| s.starts_with("audio/")).unwrap_or(false)).count()).unwrap_or(0);
                    let direct_count = adaptive.map(|a| a.iter().filter(|f| f.get("url").is_some()).count()).unwrap_or(0);

                    log_playback("RESOLVE_ANDROID_CLIENT", &format!(
                        "client=ANDROID, http={}, playability={}, reason='{}', adaptive_formats={}, audio_formats={}, direct_urls={}",
                        status, playability, reason, num_formats, audio_count, direct_count
                    ));

                    let fallback_dur_ms = Self::extract_video_details_duration(&res);
                    if let Some(formats) = adaptive {
                        if let Some(result) = Self::select_audio_format(formats, quality_tier, fallback_dur_ms) {
                            log_playback("RESOLVE_FORMAT_CHOSEN", &format!(
                                "client=ANDROID, codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, is_direct={}, url={}",
                                result.codec, result.container, result.bitrate_kbps, result.sample_rate, result.is_direct, sanitize_url(&result.url)
                            ));
                            return Ok(result);
                        }
                    }
                }
            }
            Err(e) => {
                log_playback("RESOLVE_ANDROID_CLIENT", &format!("client=ANDROID, network_error='{}'", e));
            }
        }

        // Step 4: Windows short-lived child process fallback if native requests were challenged
        #[cfg(target_os = "windows")]
        {
            log_playback("RESOLVE_CLI_FALLBACK_ATTEMPT", &format!("video_id={}", video_id));
            if let Ok(res) = Self::resolve_via_cli_fallback(video_id) {
                log_playback("RESOLVE_CLI_FALLBACK_SUCCESS", &format!(
                    "codec={}, container={}, bitrate={}kbps, url={}",
                    res.codec, res.container, res.bitrate_kbps, sanitize_url(&res.url)
                ));
                return Ok(res);
            }
        }

        log_playback("RESOLVE_STREAM_ERROR", &format!("video_id={}, error='All clients exhausted; could not resolve playable audio stream'", video_id));
        Err(format!("Could not resolve playable audio stream for video '{}'", video_id))
    }

    pub fn extract_video_details_duration(res: &Value) -> u64 {
        if let Some(sec_val) = res.pointer("/videoDetails/lengthSeconds") {
            if let Some(s) = sec_val.as_str() {
                if let Ok(sec) = s.parse::<u64>() {
                    return sec * 1000;
                }
            } else if let Some(sec) = sec_val.as_u64() {
                return sec * 1000;
            }
        }
        0
    }

    pub fn select_audio_format(formats: &[Value], quality_tier: Option<&str>, fallback_duration_ms: u64) -> Option<StreamResolutionResult> {
        // Collect candidate audio formats (filter out all video streams strictly)
        // Collect candidate audio formats (filter out all video streams strictly)
        let mut audio_formats: Vec<&Value> = formats.iter().filter(|f| {
            let mime = f.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            mime.starts_with("audio/") && f.get("url").and_then(|v| v.as_str()).is_some()
        }).collect();

        if audio_formats.is_empty() {
            return None;
        }

        // Sort by bitrate ascending
        audio_formats.sort_by_key(|f| {
            f.get("bitrate").and_then(|v| v.as_u64()).unwrap_or(0)
        });

        // Log all available audio formats
        for f in &audio_formats {
            let itag = f.get("itag").and_then(|v| v.as_u64()).unwrap_or(0);
            let mime = f.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            let br = f.get("bitrate").and_then(|v| v.as_u64()).unwrap_or(0) / 1000;
            let sr = f.get("audioSampleRate").and_then(|v| v.as_str()).unwrap_or("");
            crate::audio_metrics::AUDIO_METRICS.log(
                "AVAILABLE_AUDIO_FORMAT",
                &format!("itag={}, mime={}, bitrate={}kbps, rate={}Hz", itag, mime, br, sr)
            );
        }

        let tier = quality_tier.unwrap_or("high").to_lowercase();
        let selected = match tier.as_str() {
            "low" => {
                // Pick lowest bitrate audio stream (e.g. itag 249 ~50 kbps, Data Saver)
                audio_formats.first().copied()
            }
            "normal" => {
                // Legacy normal: ~75 kbps (e.g. itag 250)
                audio_formats.iter().copied().min_by_key(|f| {
                    let br = f.get("bitrate").and_then(|v| v.as_i64()).unwrap_or(0);
                    (br - 75_000).abs()
                })
            }
            "medium" => {
                // Medium tier: ~128 kbps AAC (itag 140) preferred for balanced compatibility, else closest ~130 kbps
                audio_formats
                    .iter()
                    .copied()
                    .find(|f| f.get("itag").and_then(|v| v.as_u64()) == Some(140))
                    .or_else(|| {
                        audio_formats.iter().copied().min_by_key(|f| {
                            let br = f.get("bitrate").and_then(|v| v.as_i64()).unwrap_or(0);
                            (br - 130_000).abs()
                        })
                    })
            }
            "high" => {
                // High tier: fast HQ stream up to 256 kbps (prefer 160-256k Opus/AAC)
                audio_formats.iter().copied()
                    .filter(|f| {
                        let ch = f.get("audioChannels").and_then(|v| v.as_i64()).unwrap_or(2);
                        ch >= 2
                    })
                    .max_by_key(|f| {
                        let itag = f.get("itag").and_then(|v| v.as_i64()).unwrap_or(0);
                        let br = f.get("bitrate").and_then(|v| v.as_i64()).unwrap_or(0);
                        let capped_br = br.min(256_000);
                        let opus_bonus = if itag == 251 || itag == 774 { 15_000 } else { 0 };
                        capped_br + opus_bonus
                    })
                    .or_else(|| audio_formats.last().copied())
            }
            _ => {
                // Ultra / Lossless fallback: highest-bitrate studio stream (256k Premium Opus itag 774 / 256k AAC / 160k+ Opus)
                audio_formats.iter().copied()
                    .filter(|f| {
                        let ch = f.get("audioChannels").and_then(|v| v.as_i64()).unwrap_or(2);
                        ch >= 2
                    })
                    .max_by_key(|f| {
                        let itag = f.get("itag").and_then(|v| v.as_i64()).unwrap_or(0);
                        let br = f.get("bitrate").and_then(|v| v.as_i64()).unwrap_or(0);
                        let premium_bonus = if itag == 774 || itag == 141 { 20_000 } else { 0 };
                        br + premium_bonus
                    })
                    .or_else(|| audio_formats.last().copied())
            }
        }?;

        let chosen_itag = selected.get("itag").and_then(|v| v.as_u64()).unwrap_or(0);
        let chosen_mime = selected.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
        let chosen_bitrate = selected.get("bitrate").and_then(|v| v.as_u64()).unwrap_or(0) / 1000;
        let chosen_sr = selected.get("audioSampleRate").and_then(|v| v.as_str()).unwrap_or("48000");

        crate::audio_metrics::AUDIO_METRICS.log(
            "CHOSEN_AUDIO_FORMAT",
            &format!("tier='{}', itag={}, mime={}, bitrate={}kbps, rate={}Hz", tier, chosen_itag, chosen_mime, chosen_bitrate, chosen_sr)
        );
        crate::playback_logger::log_playback(
            "TIER_FORMAT_SELECTED",
            &format!("tier='{}', itag={}, bitrate={}kbps, mime={}", tier, chosen_itag, chosen_bitrate, chosen_mime)
        );

        let url = selected.get("url")?.as_str()?.to_string();
        let mime = selected.get("mimeType")?.as_str()?.to_string();
        let bitrate = selected.get("bitrate").and_then(|v| v.as_u64()).unwrap_or(160_000) as u32 / 1000;
        let sample_rate = selected.get("audioSampleRate")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<u32>().ok())
            .unwrap_or(48000);
        let mut duration_ms = selected.get("approxDurationMs")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0);

        if duration_ms == 0 {
            duration_ms = fallback_duration_ms;
        }

        if duration_ms == 0 {
            if let Ok(parsed) = url::Url::parse(&url) {
                for (k, v) in parsed.query_pairs() {
                    if k == "dur" {
                        if let Ok(sec) = v.parse::<f64>() {
                            let ms = (sec * 1000.0) as u64;
                            if ms > 0 {
                                duration_ms = ms;
                                break;
                            }
                        }
                    }
                }
            }
        }

        let (codec, container) = if mime.contains("opus") {
            ("Opus".to_string(), "WebM".to_string())
        } else if mime.contains("mp4a") {
            ("AAC".to_string(), "M4A".to_string())
        } else {
            ("Audio".to_string(), "Stream".to_string())
        };

        let itag = selected.get("itag").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
        crate::audio_metrics::AUDIO_METRICS.set_chosen_stream(itag, &codec, bitrate, sample_rate, 2);

        Some(StreamResolutionResult {
            url,
            codec,
            container,
            bitrate_kbps: bitrate,
            sample_rate,
            duration_ms,
            is_direct: true,
        })
    }

    pub fn select_best_audio_format(formats: &[Value]) -> Option<StreamResolutionResult> {
        Self::select_audio_format(formats, None, 0)
    }

    pub fn select_progressive_fallback(formats: &[Value], fallback_duration_ms: u64) -> Option<StreamResolutionResult> {
        for f in formats {
            let mime = f.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            if !mime.contains("mp4") {
                continue;
            }
            if let Some(url) = f.get("url").and_then(|v| v.as_str()) {
                if !url.is_empty() {
                    let dur_ms = f.get("approxDurationMs")
                        .and_then(|v| v.as_str())
                        .and_then(|s| s.parse::<u64>().ok())
                        .unwrap_or(fallback_duration_ms);
                    return Some(StreamResolutionResult {
                        url: url.to_string(),
                        codec: "AAC".to_string(),
                        container: "M4A".to_string(),
                        bitrate_kbps: 128,
                        sample_rate: 44100,
                        duration_ms: dur_ms,
                        is_direct: true,
                    });
                }
            }
        }
        None
    }

    #[cfg(target_os = "windows")]
    fn resolve_via_cli_fallback(video_id: &str) -> Result<StreamResolutionResult, String> {
        use std::process::Command;

        let yt_dlp_cmd = if std::path::Path::new("yt-dlp.exe").exists() {
            "yt-dlp.exe"
        } else {
            "yt-dlp"
        };

        let output = Command::new(yt_dlp_cmd)
            .args([
                "-j",
                "-f", "ba",
                "--no-warnings",
                &format!("https://music.youtube.com/watch?v={}", video_id),
            ])
            .output()
            .map_err(|e| format!("Child process fallback failed: {}", e))?;

        if !output.status.success() {
            return Err("Fallback process failed".to_string());
        }

        let out_str = String::from_utf8_lossy(&output.stdout);
        let v: Value = serde_json::from_str(&out_str).map_err(|e| e.to_string())?;

        Ok(StreamResolutionResult {
            url: v["url"].as_str().unwrap_or("").to_string(),
            codec: if v["acodec"].as_str().unwrap_or("").contains("opus") { "Opus".to_string() } else { "AAC".to_string() },
            container: "WebM".to_string(),
            bitrate_kbps: v["abr"].as_u64().unwrap_or(160) as u32,
            sample_rate: v["asr"].as_u64().unwrap_or(48000) as u32,
            duration_ms: (v["duration"].as_f64().unwrap_or(0.0) * 1000.0) as u64,
            is_direct: true,
        })
    }

    /// Search YouTube Music tracks (Songs filter + Top Result card + fallback + relevance ranking)
    pub fn search(&self, query: &str) -> Result<Vec<InnerTubeTrack>, String> {
        let allows_variants = query_allows_variants(query);
        let cleaned_query = clean_song_search_query(query);
        let effective_query = if cleaned_query.is_empty() {
            query.trim().to_string()
        } else {
            cleaned_query
        };

        let mut tracks: Vec<InnerTubeTrack> = Vec::new();
        let mut seen_ids = std::collections::HashSet::new();
        let mut seen_keys = std::collections::HashSet::new();

        // 1. Primary search: Use official YTM Songs filter ("EgWKAQIIAWoMEAMQBBAJEAoQBRAV")
        // unless user explicitly requested a remix/live/cover/video variant.
        if !allows_variants {
            if let Ok(res) = self.execute_search_request(&effective_query, Some("EgWKAQIIAWoMEAMQBBAJEAoQBRAV")) {
                Self::collect_search_tracks(&res, allows_variants, &mut tracks, &mut seen_ids, &mut seen_keys);
            }
        }

        // 2. Always query Top Result + unfiltered search as well: many indie/YouTube-only
        // songs and official music videos do not appear in the strict Songs filter (or
        // sit below 5+ unrelated tracks with the same title).
        if let Ok(res) = self.execute_search_request(&effective_query, None) {
            Self::collect_search_tracks(&res, allows_variants, &mut tracks, &mut seen_ids, &mut seen_keys);
        }

        // 3. Fallback to the raw query if cleaning changed it and results are still sparse.
        if tracks.len() < 5 && effective_query != query.trim() {
            if let Ok(res) = self.execute_search_request(query.trim(), None) {
                Self::collect_search_tracks(&res, allows_variants, &mut tracks, &mut seen_ids, &mut seen_keys);
            }
        }

        // 4. Re-rank tracks so exact title + artist matches (e.g. "101 by raihan rahee")
        // always rise above random remixes, covers, or partial matches.
        rank_search_tracks(&mut tracks, &effective_query, allows_variants);

        Ok(tracks)
    }

    fn execute_search_request(&self, query: &str, params: Option<&str>) -> Result<Value, String> {
        let url = "https://music.youtube.com/youtubei/v1/search?prettyPrint=false";
        let mut payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "query": query
        });
        if let Some(p) = params {
            payload["params"] = json!(p);
        }

        // Privacy guarantee: NEVER attach user Google/YouTube Cookies or SAPISIDHASH
        // Authorization to InnerTube /search calls so in-app searches and background
        // recommendation seeds ("lofi", "Daft Punk", etc.) NEVER pollute the user's
        // YouTube search history. Authenticated headers remain used for library/home.
        let req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com");

        let resp = req.json(&payload).send()
            .map_err(|e| format!("InnerTube search request failed: {}", e))?;

        if !resp.status().is_success() {
            return Err(format!("InnerTube search HTTP error: {}", resp.status()));
        }

        resp.json::<Value>()
            .map_err(|e| format!("Failed to parse InnerTube JSON: {}", e))
    }

    fn collect_search_tracks(
        res: &Value,
        allows_variants: bool,
        tracks: &mut Vec<InnerTubeTrack>,
        seen_ids: &mut std::collections::HashSet<String>,
        seen_keys: &mut std::collections::HashSet<String>,
    ) {
        let contents = res.pointer("/contents/tabbedSearchResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
            .and_then(|v| v.as_array());

        let Some(sections) = contents else {
            return;
        };

        let mut push_if_valid = |track: InnerTubeTrack| {
            if track.id.is_empty() || !seen_ids.insert(track.id.clone()) {
                return;
            }
            if track.artist.trim().is_empty() || is_date_or_views_or_type(&track.artist) {
                return;
            }
            if track.duration_ms > 0 && (track.duration_ms < 30_000 || track.duration_ms > 900_000) {
                return;
            }
            if is_disallowed_content_title(&track.title) {
                return;
            }
            if !allows_variants {
                let canonical_key = format!(
                    "{}:{}",
                    normalize_track_title(&track.title),
                    normalize_artist_name(&track.artist)
                );
                if !seen_keys.insert(canonical_key) {
                    return;
                }
            }
            tracks.push(track);
        };

        for section in sections {
            // A. Top Result card (musicCardShelfRenderer) - often holds the primary song match
            if let Some(card) = section.get("musicCardShelfRenderer") {
                if let Some(track) = Self::parse_card_shelf_renderer(card) {
                    push_if_valid(track);
                }
                if let Some(sub_items) = card.get("contents").and_then(|v| v.as_array()) {
                    for item in sub_items {
                        if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                            if let Some(track) = Self::parse_list_item_renderer(renderer) {
                                push_if_valid(track);
                            }
                        }
                    }
                }
            }

            // B. Standard filtered search results live under musicShelfRenderer/contents
            if let Some(items) = section.pointer("/musicShelfRenderer/contents").and_then(|v| v.as_array()) {
                for item in items {
                    if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                        if let Some(track) = Self::parse_list_item_renderer(renderer) {
                            push_if_valid(track);
                        }
                    }
                }
            }

            // C. Unfiltered results also place items under itemSectionRenderer/contents
            if let Some(items) = section.pointer("/itemSectionRenderer/contents").and_then(|v| v.as_array()) {
                for item in items {
                    if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                        if let Some(track) = Self::parse_list_item_renderer(renderer) {
                            push_if_valid(track);
                        }
                    }
                }
            }
        }
    }

    fn parse_card_shelf_renderer(card: &Value) -> Option<InnerTubeTrack> {
        let title = card.pointer("/title/runs/0/text")?.as_str()?.trim().to_string();
        if title.is_empty() || is_disallowed_content_title(&title) {
            return None;
        }

        let video_id = card.pointer("/title/runs/0/navigationEndpoint/watchEndpoint/videoId")
            .or_else(|| card.pointer("/onTap/watchEndpoint/videoId"))
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if video_id.is_empty() {
            return None;
        }

        let mut artist_parts: Vec<String> = Vec::new();
        let mut album = String::new();
        let mut duration_ms = 0u64;

        if let Some(runs) = card.pointer("/subtitle/runs").and_then(|v| v.as_array()) {
            for run in runs {
                let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                if text.is_empty() || is_separator_or_bullet(text) {
                    continue;
                }
                let lower = text.to_lowercase();
                if lower == "episode" || lower == "podcast" || lower == "playlist" || lower == "profile" {
                    return None;
                }
                if let Some(d) = parse_duration_string(text) {
                    if duration_ms == 0 {
                        duration_ms = d;
                    }
                    continue;
                }
                if is_date_or_views_or_type(text) {
                    continue;
                }
                let ptype = get_run_page_type(run);
                if ptype == "MUSIC_PAGE_TYPE_ALBUM" {
                    if album.is_empty() {
                        album = text.to_string();
                    }
                } else if !artist_parts.contains(&text.to_string()) {
                    artist_parts.push(text.to_string());
                }
            }
        }

        let thumb = card.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails/0/url")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        Some(InnerTubeTrack {
            id: video_id,
            title,
            artist: artist_parts.join(", "),
            album,
            duration_ms,
            thumbnail_url: thumb,
            is_explicit: false,
        })
    }

    /// Fetches Home Feed shelves
    pub fn get_home(&self) -> Result<Vec<InnerTubeShelf>, String> {
        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": "FEmusic_home"
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("InnerTube home request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;
        let mut shelves = Vec::new();

        let sections = res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
            .and_then(|v| v.as_array());

        if let Some(sections_arr) = sections {
            for s in sections_arr {
                let carousel = s.get("musicCarouselShelfRenderer");
                if let Some(c) = carousel {
                    let title = c.pointer("/header/musicCarouselShelfBasicHeaderRenderer/title/runs/0/text")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Featured")
                        .to_string();

                    let mut items = Vec::new();
                    if let Some(contents) = c.get("contents").and_then(|v| v.as_array()) {
                        for item in contents {
                            let track_opt = if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                                Self::parse_list_item_renderer(renderer)
                            } else if let Some(two_row) = item.get("musicTwoRowItemRenderer") {
                                Self::parse_two_row_renderer(two_row)
                            } else {
                                None
                            };

                            if let Some(track) = track_opt {
                                if !track.artist.trim().is_empty()
                                    && !is_date_or_views_or_type(&track.artist)
                                    && !is_disallowed_content_title(&track.title)
                                    && (track.duration_ms == 0 || (track.duration_ms >= 50_000 && track.duration_ms <= 720_000))
                                {
                                    items.push(track);
                                }
                            }
                        }
                    }

                    if !items.is_empty() {
                        shelves.push(InnerTubeShelf { title, items });
                    }
                }
            }
        }

        Ok(shelves)
    }

    /// Fetches Explore Feed shelves (New releases, charts, moods & genres)
    pub fn get_explore(&self) -> Result<Vec<InnerTubeShelf>, String> {
        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": "FEmusic_explore"
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("InnerTube explore request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;
        let mut shelves = Vec::new();

        let sections = res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
            .and_then(|v| v.as_array());

        if let Some(sections_arr) = sections {
            for s in sections_arr {
                let carousel = s.get("musicCarouselShelfRenderer");
                if let Some(c) = carousel {
                    let title = c.pointer("/header/musicCarouselShelfBasicHeaderRenderer/title/runs/0/text")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Explore")
                        .to_string();

                    let mut items = Vec::new();
                    if let Some(contents) = c.get("contents").and_then(|v| v.as_array()) {
                        for item in contents {
                            let track_opt = if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                                Self::parse_list_item_renderer(renderer)
                            } else if let Some(two_row) = item.get("musicTwoRowItemRenderer") {
                                Self::parse_two_row_renderer(two_row)
                            } else {
                                None
                            };

                            if let Some(track) = track_opt {
                                if !track.artist.trim().is_empty()
                                    && !is_date_or_views_or_type(&track.artist)
                                    && !is_disallowed_content_title(&track.title)
                                    && (track.duration_ms == 0 || (track.duration_ms >= 50_000 && track.duration_ms <= 720_000))
                                {
                                    items.push(track);
                                }
                            }
                        }
                    }

                    if !items.is_empty() {
                        shelves.push(InnerTubeShelf { title, items });
                    }
                }
            }
        }

        Ok(shelves)
    }

    /// Fetches YouTube Music moods and genres browse items (FEmusic_moods_and_genres)
    pub fn get_moods_and_genres(&self) -> Result<Vec<InnerTubeGenreItem>, String> {
        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": "FEmusic_moods_and_genres"
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("InnerTube moods and genres request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;
        let mut genre_items = Vec::new();

        let sections = res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
            .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents"));

        let regional_keywords = [
            "hindi", "punjabi", "tamil", "telugu", "bengali", "marathi", "gujarati",
            "bhojpuri", "devotional", "ghazal", "sufi", "bollywood", "malayalam",
            "kannada", "haryanvi", "assamese", "odia", "carnatic", "hindustani",
            "indian", "arabic", "african"
        ];

        if let Some(sec_arr) = sections.and_then(|v| v.as_array()) {
            for sec in sec_arr {
                let header = sec.pointer("/gridRenderer/header/gridHeaderRenderer/title/runs/0/text")
                    .or_else(|| sec.pointer("/musicCarouselShelfRenderer/header/musicCarouselShelfBasicHeaderRenderer/title/runs/0/text"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("");

                let is_mood_section = header.to_lowercase().contains("mood") || header.to_lowercase().contains("moment");

                let items = sec.pointer("/gridRenderer/items")
                    .or_else(|| sec.pointer("/musicCarouselShelfRenderer/contents"));

                if let Some(items_arr) = items.and_then(|v| v.as_array()) {
                    for item in items_arr {
                        let title = item.pointer("/musicNavigationButtonRenderer/buttonText/runs/0/text")
                            .or_else(|| item.pointer("/musicTwoRowItemRenderer/title/runs/0/text"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_string();

                        if title.is_empty() {
                            continue;
                        }

                        let browse_id = item.pointer("/musicNavigationButtonRenderer/clickCommand/browseEndpoint/browseId")
                            .or_else(|| item.pointer("/musicTwoRowItemRenderer/navigationEndpoint/browseEndpoint/browseId"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("FEmusic_moods_and_genres_category")
                            .to_string();

                        let params = item.pointer("/musicNavigationButtonRenderer/clickCommand/browseEndpoint/params")
                            .or_else(|| item.pointer("/musicTwoRowItemRenderer/navigationEndpoint/browseEndpoint/params"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string();

                        let thumbnail_url = item.pointer("/musicTwoRowItemRenderer/thumbnailRenderer/musicThumbnailRenderer/thumbnail/thumbnails/0/url")
                            .and_then(|v| v.as_str())
                            .map(|s| s.to_string());

                        let title_lower = title.to_lowercase();
                        let category = if is_mood_section {
                            "Moods and activities".to_string()
                        } else if regional_keywords.iter().any(|k| title_lower.contains(k)) {
                            "Languages and regions".to_string()
                        } else {
                            "All genres".to_string()
                        };

                        genre_items.push(InnerTubeGenreItem {
                            title,
                            browse_id,
                            params,
                            category,
                            thumbnail_url,
                        });
                    }
                }
            }
        }

        Ok(genre_items)
    }

    /// Fetches YouTube Music category page by params (FEmusic_moods_and_genres_category)
    pub fn get_genre_category_page(&self, params: &str) -> Result<InnerTubeCategoryPage, String> {
        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": "FEmusic_moods_and_genres_category",
            "params": params
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("InnerTube genre category request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;

        let header_title = res.pointer("/header/musicHeaderRenderer/title/runs/0/text")
            .or_else(|| res.pointer("/header/musicDetailHeaderRenderer/title/runs/0/text"))
            .and_then(|v| v.as_str())
            .unwrap_or("Genre")
            .to_string();

        let mut hero_thumbnail = None;
        let mut shelves = Vec::new();
        let related_chips = Vec::new();

        let sections = res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
            .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents"));

        if let Some(sec_arr) = sections.and_then(|v| v.as_array()) {
            for sec in sec_arr {
                // Shelf title
                let title = sec.pointer("/musicCarouselShelfRenderer/header/musicCarouselShelfBasicHeaderRenderer/title/runs/0/text")
                    .or_else(|| sec.pointer("/musicShelfRenderer/title/runs/0/text"))
                    .or_else(|| sec.pointer("/gridRenderer/header/gridHeaderRenderer/title/runs/0/text"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();

                let contents = sec.pointer("/musicCarouselShelfRenderer/contents")
                    .or_else(|| sec.pointer("/musicShelfRenderer/contents"))
                    .or_else(|| sec.pointer("/gridRenderer/items"));

                if let Some(items_arr) = contents.and_then(|v| v.as_array()) {
                    let mut items = Vec::new();
                    for item in items_arr {
                        let track_opt = if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                            Self::parse_list_item_renderer(renderer)
                        } else if let Some(two_row) = item.get("musicTwoRowItemRenderer") {
                            Self::parse_two_row_renderer(two_row)
                        } else {
                            None
                        };

                        if let Some(track) = track_opt {
                            if hero_thumbnail.is_none() && !track.thumbnail_url.is_empty() {
                                hero_thumbnail = Some(track.thumbnail_url.clone());
                            }
                            items.push(track);
                        }
                    }

                    if !items.is_empty() {
                        let shelf_name = if title.is_empty() { "Featured".to_string() } else { title };
                        shelves.push(InnerTubeShelf {
                            title: shelf_name,
                            items,
                        });
                    }
                }
            }
        }

        // If hero_thumbnail is still None, try header thumbnail
        if hero_thumbnail.is_none() {
            if let Some(thumbs) = res.pointer("/header/musicDetailHeaderRenderer/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails").and_then(|v| v.as_array()) {
                if let Some(last) = thumbs.last().and_then(|t| t.get("url")).and_then(|v| v.as_str()) {
                    hero_thumbnail = Some(last.to_string());
                }
            }
        }

        Ok(InnerTubeCategoryPage {
            header_title,
            hero_thumbnail,
            shelves,
            related_chips,
        })
    }

    /// Fetches Related recommendations for a track ID
    pub fn get_related(&self, video_id: &str) -> Result<Vec<InnerTubeTrack>, String> {
        let url = "https://music.youtube.com/youtubei/v1/next?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "videoId": video_id,
            "playlistId": format!("RDAMVM{}", video_id)
        });

        let resp = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
            .header("Origin", "https://music.youtube.com")
            .json(&payload)
            .send()
            .map_err(|e| format!("InnerTube next request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;
        let mut related = Vec::new();

        if let Some(panel) = res.pointer("/contents/singleColumnMusicWatchNextResultsRenderer/tabbedRenderer/watchNextTabbedResultsRenderer/tabs/0/tabRenderer/content/musicQueueRenderer/content/playlistPanelRenderer/contents")
            .and_then(|v| v.as_array())
        {
            for item in panel {
                if let Some(renderer) = item.get("playlistPanelVideoRenderer") {
                    let title = renderer.pointer("/title/runs/0/text")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let artist = renderer.pointer("/longBylineText/runs/0/text")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let vid = renderer.get("videoId")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();

                    let duration_ms = renderer.pointer("/lengthText/runs/0/text")
                        .or_else(|| renderer.pointer("/lengthText/simpleText"))
                        .and_then(|v| v.as_str())
                        .and_then(parse_duration_string)
                        .unwrap_or(0);

                    let thumb = renderer.pointer("/thumbnail/thumbnails/0/url")
                        .or_else(|| renderer.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails/0/url"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();

                    let mut album = renderer.pointer("/longBylineText/runs/2/text")
                        .or_else(|| renderer.pointer("/shortBylineText/runs/2/text"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    if is_separator_or_bullet(&album) || album.to_lowercase() == "streaming" || is_date_or_views_or_type(&album) || album.ends_with("views") || album.ends_with("plays") {
                        album.clear();
                    }

                    if !vid.is_empty() && !title.is_empty() {
                        if vid == video_id {
                            continue;
                        }
                        if is_disallowed_content_title(&title) || is_disallowed_content_title(&artist) {
                            continue;
                        }
                        if duration_ms > 0 && !(45_000..=900_000).contains(&duration_ms) {
                            continue;
                        }
                        related.push(InnerTubeTrack {
                            id: vid,
                            title,
                            artist,
                            album,
                            duration_ms,
                            thumbnail_url: thumb,
                            is_explicit: false,
                        });
                    }
                }
            }
        }

        Ok(related)
    }

    /// Like or unlike a track on YouTube Music
    pub fn like_track(&self, video_id: &str, is_like: bool) -> Result<bool, String> {
        if !self.is_authenticated() {
            return Err("User is not signed in to YouTube Music".to_string());
        }

        let endpoint = if is_like {
            "https://music.youtube.com/youtubei/v1/like/like?prettyPrint=false"
        } else {
            "https://music.youtube.com/youtubei/v1/like/removelike?prettyPrint=false"
        };

        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "target": {
                "videoId": video_id
            }
        });

        let mut req = self.http.post(endpoint)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
            .header("Origin", "https://music.youtube.com");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("Like request failed: {}", e))?;

        Ok(resp.status().is_success())
    }

    /// Fetches user's saved/liked tracks from YouTube Music
    pub fn get_library(&self) -> Result<Vec<InnerTubeTrack>, String> {
        if !self.is_authenticated() {
            return Ok(Vec::new());
        }

        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": "FEmusic_liked_videos"
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com")
            .header("Referer", "https://music.youtube.com/")
            .header("X-Origin", "https://music.youtube.com")
            .header("X-Goog-AuthUser", "0");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("Library request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;
        let mut tracks = Vec::new();

        if let Some(contents) = res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicPlaylistShelfRenderer/contents")
            .and_then(|v| v.as_array())
        {
            for item in contents {
                if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                    if let Some(track) = Self::parse_list_item_renderer(renderer) {
                        tracks.push(track);
                    }
                }
            }
        }

        Ok(tracks)
    }

    /// Browses an album, playlist, or artist page by browseId and extracts all real tracks
    pub fn browse_album_or_playlist(&self, browse_id: &str) -> Result<Vec<InnerTubeTrack>, String> {
        let url = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false";
        let payload = json!({
            "context": {
                "client": {
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260707.12.00",
                    "hl": "en",
                    "gl": "US"
                }
            },
            "browseId": browse_id
        });

        let mut req = self.http.post(url)
            .header("Content-Type", "application/json")
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
            .header("Origin", "https://music.youtube.com")
            .header("Referer", "https://music.youtube.com/")
            .header("X-Origin", "https://music.youtube.com")
            .header("X-Goog-AuthUser", "0");

        if let Some(ref cookies) = *self.cookies.read() {
            req = req.header("Cookie", cookies);
        }
        if let Some(auth) = self.generate_auth_header("https://music.youtube.com") {
            req = req.header("Authorization", auth);
        }

        let resp = req.json(&payload).send()
            .map_err(|e| format!("Browse request failed: {}", e))?;

        let res: Value = resp.json().map_err(|e| e.to_string())?;

        // Extract album/playlist header metadata (artist, title, thumbnail) for backfilling
        let mut header_artist = String::new();
        let mut header_title = String::new();
        let mut header_thumb = String::new();

        let header = res.pointer("/contents/twoColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicResponsiveHeaderRenderer")
            .or_else(|| res.pointer("/header/musicResponsiveHeaderRenderer"))
            .or_else(|| res.pointer("/header/musicDetailHeaderRenderer"));

        if let Some(h) = header {
            if let Some(t) = h.pointer("/title/runs/0/text").and_then(|v| v.as_str()) {
                header_title = t.to_string();
            }
            if let Some(a) = h.pointer("/straplineTextOne/runs/0/text").and_then(|v| v.as_str()) {
                header_artist = a.to_string();
            } else if let Some(runs) = h.pointer("/subtitle/runs").and_then(|v| v.as_array()) {
                for run in runs {
                    if let Some(page_type) = run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/browseEndpointContextMusicConfig/pageType").and_then(|v| v.as_str()) {
                        if page_type == "MUSIC_PAGE_TYPE_ARTIST" {
                            if let Some(t) = run.get("text").and_then(|v| v.as_str()) {
                                header_artist = t.to_string();
                                break;
                            }
                        }
                    }
                }
            }
            if let Some(thumbs) = h.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails").and_then(|v| v.as_array()) {
                if let Some(last_thumb) = thumbs.last().and_then(|t| t.get("url")).and_then(|v| v.as_str()) {
                    header_thumb = last_thumb.to_string();
                }
            }
        }

        let mut tracks = Vec::new();

        // Support multi-shelf browse responses (such as FEmusic_history and categories)
        let sections = res.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents")
            .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents"))
            .or_else(|| res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents"));

        let is_album_browse = browse_id.starts_with("MPRE") || browse_id.contains("OLAK") || browse_id.contains("album");

        if let Some(sec_array) = sections.and_then(|v| v.as_array()) {
            for sec in sec_array {
                let items = sec.pointer("/musicShelfRenderer/contents")
                    .or_else(|| sec.pointer("/musicPlaylistShelfRenderer/contents"));
                if let Some(contents) = items.and_then(|v| v.as_array()) {
                    for item in contents {
                        if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                            if let Some(mut track) = Self::parse_list_item_renderer(renderer) {
                                if is_disallowed_content_title(&track.title) || is_disallowed_content_title(&track.artist) {
                                    continue;
                                }
                                if track.artist.is_empty() && !header_artist.is_empty() {
                                    track.artist = header_artist.clone();
                                }
                                if is_album_browse && track.album.is_empty() && !header_title.is_empty() {
                                    track.album = header_title.clone();
                                }
                                if track.thumbnail_url.is_empty() && !header_thumb.is_empty() {
                                    track.thumbnail_url = header_thumb.clone();
                                }
                                tracks.push(track);
                            }
                        }
                    }
                }
            }
        }

        // Fallback to single-shelf contents if sections was empty
        if tracks.is_empty() {
            let shelf_contents = res.pointer("/contents/twoColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicPlaylistShelfRenderer/contents")
                .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicShelfRenderer/contents"))
                .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents/0/musicShelfRenderer/contents"))
                .or_else(|| res.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents/0/musicPlaylistShelfRenderer/contents"))
                .or_else(|| res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicPlaylistShelfRenderer/contents"))
                .or_else(|| res.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicShelfRenderer/contents"));

            if let Some(contents) = shelf_contents.and_then(|v| v.as_array()) {
                for item in contents {
                    if let Some(renderer) = item.get("musicResponsiveListItemRenderer") {
                        if let Some(mut track) = Self::parse_list_item_renderer(renderer) {
                            if is_disallowed_content_title(&track.title) || is_disallowed_content_title(&track.artist) {
                                continue;
                            }
                            if track.artist.is_empty() && !header_artist.is_empty() {
                                track.artist = header_artist.clone();
                            }
                            if is_album_browse && track.album.is_empty() && !header_title.is_empty() {
                                track.album = header_title.clone();
                            }
                            if track.thumbnail_url.is_empty() && !header_thumb.is_empty() {
                                track.thumbnail_url = header_thumb.clone();
                            }
                            tracks.push(track);
                        }
                    }
                }
            }
        }

        Ok(tracks)
    }

    /// Returns cached/non-blocking health status of the native music extraction engine.
    /// Never blocks the UI thread with synchronous probe requests.
    pub fn get_engine_status(&self) -> EngineHealthStatus {
        let cfg = self.config.read().clone();
        match *self.last_stream_ok.read() {
            Some(true) | None => EngineHealthStatus {
                status: "OK".to_string(),
                details: format!("Operational via native {} client (v{})", cfg.primary_client_name, cfg.primary_client_version),
                version: cfg.version,
                active_client: cfg.primary_client_name,
            },
            Some(false) => {
                let err = self.last_stream_error.read().clone().unwrap_or_else(|| "Stream challenge encountered".to_string());
                EngineHealthStatus {
                    status: "Degraded".to_string(),
                    details: format!("Primary extraction challenged: {}. Active fallback {}.", err, cfg.fallback_client_name),
                    version: cfg.version,
                    active_client: cfg.fallback_client_name,
                }
            }
        }
    }

    /// Applies a signed remote extractor configuration update with automatic rollback on health-test failure
    pub fn apply_extractor_config(&self, signed_json: &str) -> Result<String, String> {
        let update: SignedExtractorConfig = serde_json::from_str(signed_json)
            .map_err(|e| format!("Invalid signed extractor config: {}", e))?;

        // 1. Verify cryptographic signature
        let payload_str = serde_json::to_string(&update.config).map_err(|e| e.to_string())?;
        let expected_hash = Self::compute_signature(&payload_str);
        if expected_hash != update.signature {
            return Err("Signature verification failed: unauthorized or tampered engine configuration".to_string());
        }

        // 2. Backup current config
        let old_config = self.config.read().clone();
        *self.config.write() = update.config.clone();

        // 3. Health-test stream resolution
        match self.resolve_stream("dQw4w9WgXcQ", None) {
            Ok(_) => Ok(format!(
                "Music engine updated successfully to v{} ({})",
                update.config.version, update.config.primary_client_name
            )),
            Err(err) => {
                // Auto rollback
                *self.config.write() = old_config;
                Err(format!(
                    "Health-test failed ({}); automatically rolled back to previous config",
                    err
                ))
            }
        }
    }

    /// Fetches and applies a remote extractor config from an HTTPS endpoint
    pub fn update_music_engine(&self, remote_url: Option<String>) -> Result<String, String> {
        let url = remote_url.unwrap_or_else(|| {
            "https://raw.githubusercontent.com/argonmusic/releases/main/extractor_config.json".to_string()
        });

        let resp = self.http.get(&url).send()
            .map_err(|e| format!("Failed to reach update server: {}", e))?;

        if !resp.status().is_success() {
            return Err(format!("Update server returned HTTP status {}", resp.status()));
        }

        let text = resp.text().map_err(|e| e.to_string())?;
        self.apply_extractor_config(&text)
    }

    fn parse_list_item_renderer(r: &Value) -> Option<InnerTubeTrack> {
        let music_video_type = r.pointer("/navigationEndpoint/watchEndpoint/watchEndpointMusicSupportedConfigs/watchEndpointMusicConfig/musicVideoType")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if music_video_type.contains("PODCAST") || music_video_type.contains("EPISODE") {
            return None;
        }

        let cols = r.get("flexColumns")?.as_array()?;
        // Reject episodes/podcasts/profiles masquerading in unfiltered shelves
        for col in cols.iter().skip(1) {
            if let Some(runs) = col.pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs").and_then(|v| v.as_array()) {
                for run in runs {
                    let t = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim().to_lowercase();
                    if t == "episode" || t == "podcast" || t == "profile" {
                        return None;
                    }
                }
            }
        }
        let title = cols.first()?
            .pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")?
            .as_str()?
            .to_string();

        if is_disallowed_content_title(&title) {
            return None;
        }

        let mut artist_parts: Vec<String> = Vec::new();
        let mut album = String::new();
        let mut duration_ms = 0u64;

        // 1. Try to extract duration from fixedColumns
        if let Some(fixed_cols) = r.get("fixedColumns").and_then(|v| v.as_array()) {
            for col in fixed_cols {
                if let Some(runs) = col.pointer("/musicResponsiveListItemFixedColumnRenderer/text/runs").and_then(|v| v.as_array()) {
                    for run in runs {
                        if let Some(text) = run.get("text").and_then(|v| v.as_str()) {
                            if let Some(d) = parse_duration_string(text) {
                                duration_ms = d;
                                break;
                            }
                        }
                    }
                }
                if duration_ms == 0 {
                    if let Some(text) = col.pointer("/musicResponsiveListItemFixedColumnRenderer/text/simpleText").and_then(|v| v.as_str()) {
                        if let Some(d) = parse_duration_string(text) {
                            duration_ms = d;
                        }
                    }
                }
                if duration_ms == 0 {
                    if let Some(label) = col.pointer("/musicResponsiveListItemFixedColumnRenderer/text/accessibility/accessibilityData/label").and_then(|v| v.as_str()) {
                        if let Some(d) = parse_duration_string(label) {
                            duration_ms = d;
                        }
                    }
                }
                if duration_ms > 0 { break; }
            }
        }

        // 2. Try to extract duration from lengthText if not yet found
        if duration_ms == 0 {
            if let Some(text) = r.pointer("/lengthText/runs/0/text").and_then(|v| v.as_str()) {
                if let Some(d) = parse_duration_string(text) {
                    duration_ms = d;
                }
            } else if let Some(text) = r.pointer("/lengthText/simpleText").and_then(|v| v.as_str()) {
                if let Some(d) = parse_duration_string(text) {
                    duration_ms = d;
                }
            }
        }

        // 3. Parse flex columns
        if cols.len() >= 3 {
            // Dedicated multi-column layout (playlist, album, artist songs):
            // Column 1 is strictly artists
            if let Some(runs) = cols[1].pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs").and_then(|v| v.as_array()) {
                for run in runs {
                    let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                    if text.is_empty() || is_separator_or_bullet(text) {
                        continue;
                    }
                    if duration_ms == 0 {
                        if let Some(d) = parse_duration_string(text) {
                            duration_ms = d;
                            continue;
                        }
                    }
                    let ptype = get_run_page_type(run);
                    if (ptype == "MUSIC_PAGE_TYPE_ARTIST" || ptype == "MUSIC_PAGE_TYPE_USER_CHANNEL" || (!is_date_or_views_or_type(text) && parse_duration_string(text).is_none()))
                        && !artist_parts.contains(&text.to_string())
                    {
                        artist_parts.push(text.to_string());
                    }
                }
            }

            // Column 2 onwards contains album, plays/views, and duration
            for col in cols.iter().skip(2) {
                if let Some(runs) = col.pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs").and_then(|v| v.as_array()) {
                    for run in runs {
                        let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                        if text.is_empty() || is_separator_or_bullet(text) {
                            continue;
                        }
                        if duration_ms == 0 {
                            if let Some(d) = parse_duration_string(text) {
                                duration_ms = d;
                                continue;
                            }
                        }
                        let ptype = get_run_page_type(run);
                        if ptype == "MUSIC_PAGE_TYPE_ALBUM" {
                            if album.is_empty() {
                                album = text.to_string();
                            }
                        } else if album.is_empty() && !is_date_or_views_or_type(text) && parse_duration_string(text).is_none() && !text.ends_with("plays") && !text.ends_with("views") {
                            album = text.to_string();
                        }
                    }
                }
                if duration_ms == 0 {
                    if let Some(text) = col.pointer("/musicResponsiveListItemFlexColumnRenderer/text/simpleText").and_then(|v| v.as_str()) {
                        if let Some(d) = parse_duration_string(text) {
                            duration_ms = d;
                        }
                    }
                }
            }
        } else {
            // Combined byline (search results with 2 flex columns):
            for col in cols.iter().skip(1) {
                if let Some(runs) = col.pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs").and_then(|v| v.as_array()) {
                    for run in runs {
                        let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                        if text.is_empty() || is_separator_or_bullet(text) {
                            continue;
                        }
                        if duration_ms == 0 {
                            if let Some(d) = parse_duration_string(text) {
                                duration_ms = d;
                                continue;
                            }
                        }
                        let ptype = get_run_page_type(run);
                        if ptype == "MUSIC_PAGE_TYPE_ARTIST" || ptype == "MUSIC_PAGE_TYPE_USER_CHANNEL" {
                            if !artist_parts.contains(&text.to_string()) {
                                artist_parts.push(text.to_string());
                            }
                        } else if ptype == "MUSIC_PAGE_TYPE_ALBUM" && album.is_empty() {
                            album = text.to_string();
                        }
                    }

                    // Fallback for artist if empty
                    if artist_parts.is_empty() {
                        for run in runs {
                            let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                            if text.is_empty() || is_separator_or_bullet(text) || is_date_or_views_or_type(text) || parse_duration_string(text).is_some() {
                                continue;
                            }
                            artist_parts.push(text.to_string());
                            break;
                        }
                    }

                    // Fallback for album if empty
                    if album.is_empty() && !artist_parts.is_empty() {
                        let mut found_artist = false;
                        for run in runs {
                            let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                            if text.is_empty() || is_separator_or_bullet(text) || is_date_or_views_or_type(text) || parse_duration_string(text).is_some() {
                                continue;
                            }
                            let ptype = get_run_page_type(run);
                            if ptype == "MUSIC_PAGE_TYPE_ARTIST" || ptype == "MUSIC_PAGE_TYPE_USER_CHANNEL" {
                                continue;
                            }
                            if !found_artist {
                                if artist_parts.iter().any(|a| a == text) {
                                    found_artist = true;
                                }
                            } else {
                                album = text.to_string();
                                break;
                            }
                        }
                    }
                }
            }
        }

        let artist = if artist_parts.is_empty() {
            String::new()
        } else {
            artist_parts.join(", ")
        };

        if is_separator_or_bullet(&album) || album == "Streaming" || album.to_lowercase() == "playlist" || album.to_lowercase() == "album" {
            album = String::new();
        }

        // Subtitle check for duration fallback
        if duration_ms == 0 {
            if let Some(subtitle_runs) = r.pointer("/subtitle/runs").and_then(|v| v.as_array()) {
                for run in subtitle_runs {
                    if let Some(text) = run.get("text").and_then(|v| v.as_str()) {
                        if let Some(d) = parse_duration_string(text) {
                            duration_ms = d;
                            break;
                        }
                    }
                }
            }
            if duration_ms == 0 {
                if let Some(text) = r.pointer("/subtitle/simpleText").and_then(|v| v.as_str()) {
                    if let Some(d) = parse_duration_string(text) {
                        duration_ms = d;
                    }
                }
            }
        }

        let mut video_id = r.pointer("/playlistItemData/videoId")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        if video_id.is_empty() {
            video_id = cols.first()?
                .pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs/0/navigationEndpoint/watchEndpoint/videoId")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
        }

        if video_id.is_empty() {
            return None;
        }

        let thumb = r.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails/0/url")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        Some(InnerTubeTrack {
            id: video_id,
            title,
            artist,
            album,
            duration_ms,
            thumbnail_url: thumb,
            is_explicit: false,
        })
    }

    fn parse_two_row_renderer(r: &Value) -> Option<InnerTubeTrack> {
        let title = r.pointer("/title/runs/0/text")?.as_str()?.to_string();
        let mut artist = String::new();
        let mut duration_ms = 0u64;

        if let Some(runs) = r.pointer("/subtitle/runs").and_then(|v| v.as_array()) {
            for run in runs {
                let page_type = run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/musicBrowseEndpointContextSupportedConfigs/browseEndpointPageType")
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                if text.is_empty() || is_separator_or_bullet(text) {
                    continue;
                }
                if let Some(d) = parse_duration_string(text) {
                    if duration_ms == 0 {
                        duration_ms = d;
                    }
                    continue;
                }
                if (page_type == "MUSIC_PAGE_TYPE_ARTIST" || page_type == "MUSIC_PAGE_TYPE_USER_CHANNEL")
                    && artist.is_empty()
                {
                    artist = text.to_string();
                }
            }
            if artist.is_empty() {
                for run in runs {
                    let text = run.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
                    if text.is_empty() || is_separator_or_bullet(text) || is_date_or_views_or_type(text) {
                        continue;
                    }
                    if let Some(d) = parse_duration_string(text) {
                        if duration_ms == 0 {
                            duration_ms = d;
                        }
                        continue;
                    }
                    artist = text.to_string();
                    break;
                }
            }
        }
        if duration_ms == 0 {
            if let Some(text) = r.pointer("/subtitle/simpleText").and_then(|v| v.as_str()) {
                if let Some(d) = parse_duration_string(text) {
                    duration_ms = d;
                }
            }
        }

        let video_id = r.pointer("/navigationEndpoint/watchEndpoint/videoId")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        if video_id.is_empty() {
            return None;
        }

        let thumb = r.pointer("/thumbnailRenderer/musicThumbnailRenderer/thumbnail/thumbnails/0/url")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        Some(InnerTubeTrack {
            id: video_id,
            title,
            artist,
            album: "".to_string(),
            duration_ms,
            thumbnail_url: thumb,
            is_explicit: false,
        })
    }
}

impl Default for InnerTubeClient {
    fn default() -> Self {
        Self::new()
    }
}

pub fn parse_duration_string(s: &str) -> Option<u64> {
    let s = s.trim();
    if s.is_empty() {
        return None;
    }
    let lower = s.to_lowercase();
    if lower == "live" || lower.starts_with("live ") || lower.ends_with(" live") {
        return None;
    }

    // Check "X minutes, Y seconds" format from accessibility labels
    if lower.contains("min") || lower.contains("sec") || lower.contains("hour") {
        let mut total_sec = 0u64;
        let mut cur_num = 0u64;
        for word in lower.split_whitespace() {
            let clean_num: String = word.chars().filter(|c| c.is_ascii_digit()).collect();
            if let Ok(n) = clean_num.parse::<u64>() {
                cur_num = n;
            }
            if word.starts_with("hour") || word.starts_with("hr") {
                total_sec += cur_num * 3600;
                cur_num = 0;
            } else if word.starts_with("min") {
                total_sec += cur_num * 60;
                cur_num = 0;
            } else if word.starts_with("sec") {
                total_sec += cur_num;
                cur_num = 0;
            }
        }
        if total_sec >= 10 {
            return Some(total_sec * 1000);
        }
    }

    // Extract time token (e.g. from "• 3:25" or "Song • 3:25" or "3:25")
    let token = s.split_whitespace().find(|part| {
        let clean = part.trim_matches(|c: char| !c.is_ascii_digit() && c != ':');
        clean.contains(':') && clean.chars().all(|c| c.is_ascii_digit() || c == ':')
    }).map(|part| part.trim_matches(|c: char| !c.is_ascii_digit() && c != ':'))
      .unwrap_or(s);

    let parts: Vec<&str> = token.split(':').collect();
    let ms = if parts.len() == 2 {
        let mins = parts[0].trim().parse::<u64>().ok()?;
        let secs = parts[1].trim().parse::<u64>().ok()?;
        if secs >= 60 {
            return None;
        }
        Some((mins * 60 + secs) * 1000)
    } else if parts.len() == 3 {
        let hours = parts[0].trim().parse::<u64>().ok()?;
        let mins = parts[1].trim().parse::<u64>().ok()?;
        let secs = parts[2].trim().parse::<u64>().ok()?;
        if mins >= 60 || secs >= 60 {
            return None;
        }
        Some((hours * 3600 + mins * 60 + secs) * 1000)
    } else {
        None
    }?;

    // Discard absurdly short preview/probe snippets (< 10 seconds) so erroneous 0:03 tags are never parsed as song durations
    if ms < 10000 {
        return None;
    }
    Some(ms)
}

pub fn is_separator_or_bullet(s: &str) -> bool {
    let t = s.trim();
    t.is_empty()
        || t == "•"
        || t == "·"
        || t == "|"
        || t == "/"
        || t == "-"
        || t == "–"
        || t == "—"
        || t == "&"
        || t == "+"
        || t == ","
        || t.eq_ignore_ascii_case("and")
        || t.eq_ignore_ascii_case("feat")
        || t.eq_ignore_ascii_case("feat.")
        || t.eq_ignore_ascii_case("ft")
        || t.eq_ignore_ascii_case("ft.")
        || t.eq_ignore_ascii_case("with")
}

pub fn is_date_or_views_or_type(s: &str) -> bool {
    let t = s.trim().to_lowercase();
    if t.is_empty() {
        return true;
    }
    if t == "song"
        || t == "video"
        || t == "single"
        || t == "ep"
        || t == "album"
        || t == "artist"
        || t == "playlist"
        || t == "episode"
        || t == "podcast"
        || t == "profile"
    {
        return true;
    }
    if t.ends_with(" views") || t.ends_with(" view") || t.ends_with(" plays") || t.ends_with(" play") {
        return true;
    }
    if t.ends_with(" ago") || t == "yesterday" || t == "today" {
        return true;
    }
    if t.len() == 4 && t.chars().all(|c| c.is_ascii_digit()) {
        return true;
    }
    false
}

pub fn query_allows_variants(query: &str) -> bool {
    let q = query.to_lowercase();
    q.contains("live")
        || q.contains("sped up")
        || q.contains("slowed")
        || q.contains("remix")
        || q.contains("version")
        || q.contains("mix")
        || q.contains("acoustic")
        || q.contains("cover")
        || q.contains("lyric")
        || q.contains("lyrics")
        || q.contains("instrumental")
        || q.contains("karaoke")
}

pub fn is_disallowed_content_title(title: &str) -> bool {
    let lower = title.to_lowercase();
    lower.contains("8 hour")
        || lower.contains("8-hour")
        || lower.contains("10 hour")
        || lower.contains("10-hour")
        || lower.contains("12 hour")
        || lower.contains("1 hour")
        || lower.contains("1-hour")
        || lower.contains("2 hour")
        || lower.contains("2-hour")
        || lower.contains("3 hour")
        || lower.contains("hours of")
        || lower.contains("full album")
        || lower.contains("podcast")
        || lower.contains("episode")
        || lower.contains("ep.")
        || lower.contains("bayan")
        || lower.contains("wazifa")
        || lower.contains("sermon")
        || lower.contains("khutbah")
        || lower.contains("lecture")
        || lower.contains("audiobook")
        || lower.contains("talk show")
        || lower.contains("interview")
        || lower.contains("full episode")
        || lower.contains("surah")
        || lower.contains("dua for")
        || lower.contains("tafsir")
        || lower.contains("quran recitation")
        || lower.contains("relaxing music mix")
        || lower.contains("study music mix")
        || lower.contains("deep focus mix")
        || lower.contains("non stop")
        || lower.contains("non-stop")
        || lower.contains("jukebox")
        || lower.contains("live stream")
        || lower.contains("looped")
        || lower.contains("loop ")
        || lower.ends_with(" loop")
        || lower.contains("1080p")
        || lower.contains("4k video")
}

pub fn strip_variant_annotations(title: &str) -> String {
    let mut result = String::new();
    let mut in_paren = false;
    let mut paren_buf = String::new();
    let mut paren_open_char = '(';

    for c in title.chars() {
        if !in_paren {
            if c == '(' || c == '[' {
                in_paren = true;
                paren_open_char = c;
                paren_buf.clear();
            } else {
                result.push(c);
            }
        } else {
            let matching_close = if paren_open_char == '(' { ')' } else { ']' };
            if c == matching_close {
                in_paren = false;
                let inside_lower = paren_buf.to_lowercase();
                let is_variant = inside_lower.contains("official")
                    || inside_lower.contains("video")
                    || inside_lower.contains("audio")
                    || inside_lower.contains("live")
                    || inside_lower.contains("sped up")
                    || inside_lower.contains("slowed")
                    || inside_lower.contains("remix")
                    || inside_lower.contains("lyric")
                    || inside_lower.contains("visualizer")
                    || inside_lower.contains("deluxe")
                    || inside_lower.contains("bonus")
                    || inside_lower.contains("remaster")
                    || inside_lower.contains("karaoke")
                    || inside_lower.contains("tribute");
                if !is_variant {
                    result.push(paren_open_char);
                    result.push_str(&paren_buf);
                    result.push(c);
                }
            } else {
                paren_buf.push(c);
            }
        }
    }
    if in_paren {
        result.push(paren_open_char);
        result.push_str(&paren_buf);
    }

    let mut s = result.trim().to_string();
    let lower = s.to_lowercase();
    let trailing_patterns = [
        "- live",
        "- audio",
        "- visualizer",
        "- lyric video",
        "- official audio",
        "- official video",
        "- official music video",
    ];
    for pat in &trailing_patterns {
        if lower.ends_with(pat) {
            let new_len = s.len() - pat.len();
            s.truncate(new_len);
            break;
        }
    }

    s.trim().to_string()
}

fn fold_latin_char(c: char) -> char {
    match c {
        'á' | 'à' | 'â' | 'ä' | 'ã' | 'å' | 'ā' | 'ă' | 'ą' => 'a',
        'é' | 'è' | 'ê' | 'ë' | 'ē' | 'ĕ' | 'ė' | 'ę' | 'ě' => 'e',
        'í' | 'ì' | 'î' | 'ï' | 'ĩ' | 'ī' | 'ĭ' | 'į' | 'ı' => 'i',
        'ó' | 'ò' | 'ô' | 'ö' | 'õ' | 'ø' | 'ō' | 'ŏ' | 'ő' => 'o',
        'ú' | 'ù' | 'û' | 'ü' | 'ũ' | 'ū' | 'ŭ' | 'ů' | 'ű' | 'ų' => 'u',
        'ñ' | 'ń' | 'ņ' | 'ň' => 'n',
        'ç' | 'ć' | 'ĉ' | 'ċ' | 'č' => 'c',
        'ś' | 'ŝ' | 'ş' | 'š' => 's',
        'ź' | 'ż' | 'ž' => 'z',
        'ý' | 'ÿ' | 'ŷ' => 'y',
        'ł' | 'ĺ' | 'ļ' | 'ľ' => 'l',
        _ => c,
    }
}

fn strip_featured_parens(title: &str) -> String {
    let mut result = String::new();
    let mut in_paren = false;
    let mut paren_buf = String::new();
    let mut paren_open_char = '(';
    for c in title.chars() {
        if !in_paren {
            if c == '(' || c == '[' {
                in_paren = true;
                paren_open_char = c;
                paren_buf.clear();
            } else {
                result.push(c);
            }
        } else {
            let matching_close = if paren_open_char == '(' { ')' } else { ']' };
            if c == matching_close {
                in_paren = false;
                let inside_lower = paren_buf.trim().to_lowercase();
                let is_feat = inside_lower.starts_with("feat")
                    || inside_lower.starts_with("ft.")
                    || inside_lower.starts_with("ft ")
                    || inside_lower.starts_with("with ");
                if !is_feat {
                    result.push(paren_open_char);
                    result.push_str(&paren_buf);
                    result.push(c);
                }
            } else {
                paren_buf.push(c);
            }
        }
    }
    if in_paren {
        result.push(paren_open_char);
        result.push_str(&paren_buf);
    }
    result
}

/// Maps stylised characters between/within letters (!->i, 0->o, 3->e, 1->i, $->s, @->a)
/// while keeping pure-digit tokens (e.g. "295") intact.
pub fn normalize_track_title_stylised(title: &str) -> String {
    let stripped = strip_featured_parens(&strip_variant_annotations(title));
    let mut out_tokens: Vec<String> = Vec::new();
    for raw_tok in stripped.split_whitespace() {
        let lower_tok: String = raw_tok.to_lowercase().chars().map(fold_latin_char).collect();
        let is_pure_digits = lower_tok.chars().any(|c| c.is_ascii_digit())
            && !lower_tok.chars().any(|c| c.is_ascii_alphabetic() || matches!(c, '!' | '@' | '$' | '|'));
        if is_pure_digits {
            let digits: String = lower_tok.chars().filter(|c| c.is_alphanumeric()).collect();
            if !digits.is_empty() {
                out_tokens.push(digits);
            }
            continue;
        }
        let has_letter_or_sym = lower_tok.chars().any(|c| c.is_ascii_alphabetic() || matches!(c, '!' | '@' | '$' | '|'));
        let mut buf = String::new();
        for ch in lower_tok.chars() {
            if ch.is_ascii_alphabetic() {
                buf.push(ch);
            } else if has_letter_or_sym {
                match ch {
                    '!' | '¡' | '|' | '1' => buf.push('i'),
                    '0' => buf.push('o'),
                    '3' => buf.push('e'),
                    '$' | '5' => buf.push('s'),
                    '@' | '4' => buf.push('a'),
                    '7' | '+' => buf.push('t'),
                    c if c.is_alphanumeric() => buf.push(c),
                    _ => {}
                }
            } else if ch.is_alphanumeric() {
                buf.push(ch);
            }
        }
        if !buf.is_empty() {
            out_tokens.push(buf);
        }
    }
    out_tokens.join(" ")
}

pub fn normalize_track_title(title: &str) -> String {
    let stripped = strip_variant_annotations(title);
    stripped
        .to_lowercase()
        .chars()
        .map(fold_latin_char)
        .filter(|c| c.is_alphanumeric() || c.is_whitespace())
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn normalize_artist_name(artist: &str) -> String {
    artist
        .to_lowercase()
        .chars()
        .map(fold_latin_char)
        .filter(|c| c.is_alphanumeric() || c.is_whitespace())
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(target_os = "windows")]
pub fn encrypt_bytes(data: &[u8]) -> Result<Vec<u8>, String> {
    let data_in = CRYPT_INTEGER_BLOB {
        cbData: data.len() as u32,
        pbData: data.as_ptr() as *mut u8,
    };
    let mut data_out = CRYPT_INTEGER_BLOB::default();

    unsafe {
        CryptProtectData(
            &data_in,
            PCWSTR::null(),
            None,
            None,
            None,
            0,
            &mut data_out,
        ).map_err(|e| format!("CryptProtectData failed: {}", e))?;

        let slice = std::slice::from_raw_parts(data_out.pbData, data_out.cbData as usize);
        let result = slice.to_vec();
        let _ = LocalFree(HLOCAL(data_out.pbData as _));
        Ok(result)
    }
}

#[cfg(not(target_os = "windows"))]
pub fn encrypt_bytes(data: &[u8]) -> Result<Vec<u8>, String> {
    Ok(data.iter().map(|b| b ^ 0x5A).collect())
}

#[cfg(target_os = "windows")]
pub fn decrypt_bytes(data: &[u8]) -> Result<Vec<u8>, String> {
    let data_in = CRYPT_INTEGER_BLOB {
        cbData: data.len() as u32,
        pbData: data.as_ptr() as *mut u8,
    };
    let mut data_out = CRYPT_INTEGER_BLOB::default();

    unsafe {
        CryptUnprotectData(
            &data_in,
            None,
            None,
            None,
            None,
            0,
            &mut data_out,
        ).map_err(|e| format!("CryptUnprotectData failed: {}", e))?;

        let slice = std::slice::from_raw_parts(data_out.pbData, data_out.cbData as usize);
        let result = slice.to_vec();
        let _ = LocalFree(HLOCAL(data_out.pbData as _));
        Ok(result)
    }
}

#[cfg(not(target_os = "windows"))]
pub fn decrypt_bytes(data: &[u8]) -> Result<Vec<u8>, String> {
    Ok(data.iter().map(|b| b ^ 0x5A).collect())
}

fn get_auth_file_path() -> PathBuf {
    #[cfg(target_os = "android")]
    {
        for candidate in &[
            "/data/user/0/com.argonmusic.app/files",
            "/data/data/com.argonmusic.app/files",
        ] {
            let p = PathBuf::from(candidate);
            if p.exists() {
                return p.join("auth_session.dat");
            }
        }
        let mut p = std::env::temp_dir();
        p.push("argonmusic");
        let _ = fs::create_dir_all(&p);
        p.join("auth_session.dat")
    }
    #[cfg(not(target_os = "android"))]
    {
        let base = std::env::var("LOCALAPPDATA")
            .or_else(|_| std::env::var("APPDATA"))
            .unwrap_or_else(|_| ".".to_string());
        let mut path = PathBuf::from(base);
        path.push("com.argonmusic");
        path.push("argonmusic");
        let _ = fs::create_dir_all(&path);
        path.push("auth_session.dat");
        path
    }
}

pub fn save_encrypted_auth(auth_json: &str) -> Result<(), String> {
    let encrypted = encrypt_bytes(auth_json.as_bytes())?;
    let path = get_auth_file_path();
    fs::write(&path, encrypted).map_err(|e| format!("Failed to write auth file: {}", e))
}

pub fn load_encrypted_auth() -> Result<Option<String>, String> {
    let path = get_auth_file_path();
    if !path.exists() {
        return Ok(None);
    }
    let data = fs::read(&path).map_err(|e| format!("Failed to read auth file: {}", e))?;
    if data.is_empty() {
        return Ok(None);
    }
    let decrypted = decrypt_bytes(&data)?;
    let text = String::from_utf8(decrypted).map_err(|e| format!("Invalid UTF-8 in auth session: {}", e))?;
    Ok(Some(text))
}

pub fn clean_song_search_query(query: &str) -> String {
    let trimmed = query.trim();
    if trimmed.is_empty() || query_allows_variants(trimmed) {
        return trimmed.to_string();
    }
    let lower = trimmed.to_lowercase();
    let mut current = trimmed.to_string();
    const TRAILING_NOISE: &[&str] = &[
        " full song",
        " audio song",
        " mp3 song",
        " song",
        " songs",
        " audio",
        " mp3",
    ];
    for suffix in TRAILING_NOISE {
        if lower.ends_with(suffix) && current.len() > suffix.len() {
            let prefix = current[..current.len() - suffix.len()].trim();
            if prefix.len() >= 3 {
                current = prefix.to_string();
                break;
            }
        }
    }

    // Strip connector words like "by" (e.g. "101 by raihan rahee" -> "101 raihan rahee")
    // so YouTube Music matches title + artist without requiring "by" in metadata.
    let tokens: Vec<&str> = current.split_whitespace().collect();
    if tokens.len() >= 3 {
        let filtered: Vec<&str> = tokens
            .iter()
            .copied()
            .filter(|t| !t.eq_ignore_ascii_case("by"))
            .collect();
        if filtered.len() >= 2 && filtered.len() < tokens.len() {
            current = filtered.join(" ");
        }
    }

    current
}

pub fn rank_search_tracks(tracks: &mut Vec<InnerTubeTrack>, query: &str, allows_variants: bool) {
    let norm_query = normalize_track_title(query);
    let styl_query = normalize_track_title_stylised(query);
    if norm_query.is_empty() || tracks.len() <= 1 {
        return;
    }
    let raw_tokens: Vec<&str> = styl_query.split_whitespace().collect();
    let meaningful_tokens: Vec<&str> = raw_tokens
        .iter()
        .copied()
        .filter(|t| !matches!(*t, "by" | "feat" | "ft" | "featuring" | "with"))
        .collect();
    let q_tokens = if meaningful_tokens.is_empty() {
        raw_tokens
    } else {
        meaningful_tokens
    };

    let mut indexed: Vec<(usize, i32, InnerTubeTrack)> = tracks
        .drain(..)
        .enumerate()
        .map(|(orig_idx, track)| {
            let norm_title = normalize_track_title(&track.title);
            let styl_title = normalize_track_title_stylised(&track.title);
            let norm_artist = normalize_artist_name(&track.artist);
            let title_lower = track.title.to_lowercase();
            let mut score: i32 = 0;

            if norm_title == norm_query || styl_title == styl_query {
                score += 1200;
            } else if styl_title.starts_with(&format!("{} ", styl_query))
                || norm_title.starts_with(&format!("{} ", norm_query))
            {
                score += 750;
            } else if format!(" {} ", styl_title).contains(&format!(" {} ", styl_query)) {
                score += 500;
            } else if styl_title.contains(&styl_query) || norm_title.contains(&norm_query) {
                score += 320;
            }

            if !q_tokens.is_empty() {
                let title_words: Vec<&str> = styl_title.split_whitespace().collect();
                let combined = format!("{} {}", styl_title, norm_artist);
                let combined_words: Vec<&str> = combined.split_whitespace().collect();

                let title_matches = q_tokens
                    .iter()
                    .filter(|tok| title_words.iter().any(|w| w == *tok))
                    .count();
                let combined_matches = q_tokens
                    .iter()
                    .filter(|tok| {
                        combined_words.iter().any(|w| w == *tok)
                            || (tok.len() >= 3 && combined.contains(**tok))
                    })
                    .count();

                if title_matches == q_tokens.len() {
                    score += 260;
                } else {
                    score += (title_matches as i32) * 55;
                }
                if combined_matches == q_tokens.len() {
                    score += 500;
                } else {
                    score += (combined_matches as i32) * 60;
                }
            }

            if !allows_variants {
                const VARIANT_NOISE: &[&str] = &[
                    "karaoke",
                    "ringtone",
                    "dance video",
                    "dance choreography",
                    "choreography",
                    "tribute",
                    "8d audio",
                    "slowed",
                    "reverb",
                    "remix",
                    "cover",
                    "mashup",
                    "jhankar",
                    "lofi",
                    "lo-fi",
                    "sped up",
                ];
                if VARIANT_NOISE.iter().any(|n| title_lower.contains(n)) {
                    score -= 350;
                } else if title_lower.contains("official video")
                    || title_lower.contains("official music video")
                    || title_lower.contains("music video")
                {
                    // Mild tie-breaker so pure audio/song versions win when both exist,
                    // while music-video-only songs still rank highly.
                    score -= 25;
                }
            }

            (orig_idx, score, track)
        })
        .collect();

    // Preserve original InnerTube popularity order on ties
    indexed.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    *tracks = indexed.into_iter().map(|(_, _, t)| t).collect();
}

pub fn delete_encrypted_auth() -> Result<(), String> {
    let path = get_auth_file_path();
    if path.exists() {
        let _ = fs::remove_file(&path);
    }
    Ok(())
}

#[cfg(test)]
mod search_tests {
    use super::*;

    #[test]
    fn test_clean_song_search_query_strips_trailing_song() {
        assert_eq!(clean_song_search_query("tere liye song"), "tere liye");
        assert_eq!(clean_song_search_query("tere liye full song"), "tere liye");
        assert_eq!(clean_song_search_query("song"), "song");
        assert_eq!(clean_song_search_query("tere liye remix"), "tere liye remix");
    }

    #[test]
    fn test_collect_search_tracks_extracts_top_card_and_music_shelf_skips_episodes() {
        let payload = serde_json::json!({
            "contents": {
                "tabbedSearchResultsRenderer": {
                    "tabs": [{
                        "tabRenderer": {
                            "content": {
                                "sectionListRenderer": {
                                    "contents": [
                                        {
                                            "musicCardShelfRenderer": {
                                                "title": {
                                                    "runs": [{
                                                        "text": "Tere Liye",
                                                        "navigationEndpoint": { "watchEndpoint": { "videoId": "5U5Ru0nTiUM" } }
                                                    }]
                                                },
                                                "subtitle": {
                                                    "runs": [
                                                        { "text": "Song" },
                                                        { "text": " • " },
                                                        { "text": "Atif Aslam, Shreya Ghoshal" },
                                                        { "text": " • " },
                                                        { "text": "4:40" }
                                                    ]
                                                }
                                            }
                                        },
                                        {
                                            "musicShelfRenderer": {
                                                "contents": [
                                                    {
                                                        "musicResponsiveListItemRenderer": {
                                                            "playlistItemData": { "videoId": "ep1" },
                                                            "flexColumns": [
                                                                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Random Podcast Talk" }] } } },
                                                                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Episode" }, { "text": " • " }, { "text": "Host" }] } } }
                                                            ]
                                                        }
                                                    },
                                                    {
                                                        "musicResponsiveListItemRenderer": {
                                                            "playlistItemData": { "videoId": "8m1E-RF3Yz4" },
                                                            "flexColumns": [
                                                                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Tere Liye" }] } } },
                                                                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Lata Mangeshkar & Roop Kumar Rathod" }, { "text": " • " }, { "text": "5:32" }] } } }
                                                            ]
                                                        }
                                                    }
                                                ]
                                            }
                                        }
                                    ]
                                }
                            }
                        }
                    }]
                }
            }
        });

        let mut tracks = Vec::new();
        let mut seen_ids = std::collections::HashSet::new();
        let mut seen_keys = std::collections::HashSet::new();
        InnerTubeClient::collect_search_tracks(&payload, false, &mut tracks, &mut seen_ids, &mut seen_keys);

        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].id, "5U5Ru0nTiUM");
        assert_eq!(tracks[0].title, "Tere Liye");
        assert_eq!(tracks[1].id, "8m1E-RF3Yz4");
    }

    #[test]
    fn test_rank_search_tracks_puts_exact_song_above_random_variants() {
        let mut tracks = vec![
            InnerTubeTrack {
                id: "var1".into(),
                title: "Tere Liye - Dance Mix Choreography".into(),
                artist: "Bollywood Hits".into(),
                album: "".into(),
                duration_ms: 200000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
            InnerTubeTrack {
                id: "other1".into(),
                title: "Banda Tere Liye".into(),
                artist: "Ajay Jayanthi".into(),
                album: "".into(),
                duration_ms: 210000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
            InnerTubeTrack {
                id: "main1".into(),
                title: "Tere Liye".into(),
                artist: "Atif Aslam, Shreya Ghoshal & Sachin Gupta".into(),
                album: "Prince".into(),
                duration_ms: 280000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
        ];

        rank_search_tracks(&mut tracks, "tere liye", false);
        assert_eq!(tracks[0].id, "main1");
        assert_eq!(tracks[1].id, "other1");
        assert_eq!(tracks[2].id, "var1");
    }

    #[test]
    fn test_title_by_artist_and_official_video_ranking() {
        assert_eq!(clean_song_search_query("101 by raihan rahee"), "101 raihan rahee");
        assert!(!is_disallowed_content_title("101 (Official Music Video)"));

        let mut tracks = vec![
            InnerTubeTrack {
                id: "other_101".into(),
                title: "101".into(),
                artist: "Someone Else".into(),
                album: "".into(),
                duration_ms: 190000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
            InnerTubeTrack {
                id: "raihan_101".into(),
                title: "101 (Official Music Video)".into(),
                artist: "Raihan Rahee".into(),
                album: "".into(),
                duration_ms: 210000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
        ];

        let cleaned = clean_song_search_query("101 by raihan rahee");
        rank_search_tracks(&mut tracks, &cleaned, false);
        assert_eq!(tracks[0].id, "raihan_101");
    }

    #[test]
    fn test_stylised_fein_normalization_and_ranking() {
        assert_eq!(normalize_track_title_stylised("FE!N (feat. Playboi Carti)"), "fein");
        assert_eq!(normalize_track_title_stylised("s!ck0 m0de"), "sicko mode");
        assert_eq!(normalize_track_title_stylised("295"), "295");

        let mut tracks = vec![
            InnerTubeTrack {
                id: "indian_parody".into(),
                title: "FEIN But Its South Indian Song".into(),
                artist: "M Pavanjay".into(),
                album: "".into(),
                duration_ms: 150000,
                thumbnail_url: "".into(),
                is_explicit: false,
            },
            InnerTubeTrack {
                id: "travis_fein".into(),
                title: "FE!N (feat. Playboi Carti)".into(),
                artist: "Travis Scott".into(),
                album: "UTOPIA".into(),
                duration_ms: 192000,
                thumbnail_url: "".into(),
                is_explicit: true,
            },
        ];
        rank_search_tracks(&mut tracks, "fein", false);
        assert_eq!(tracks[0].id, "travis_fein");
    }
}
