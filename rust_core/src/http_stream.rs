use std::io::{Read, Seek, SeekFrom, Result as IoResult, Error as IoError, ErrorKind as IoErrorKind};
use std::sync::{Arc, OnceLock};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread::{self, JoinHandle};
use std::time::Duration;
use parking_lot::RwLock;
use reqwest::blocking::Client;
use symphonia::core::io::MediaSource;
use crate::playback_logger::log_playback;

/// Shared blocking HTTP client reused across all tracks so ArgonMusic never spawns
/// a fresh Tokio runtime + TLS session pool + worker threads per song play.
pub fn shared_http_client() -> Result<Client, String> {
    static SHARED_CLIENT: OnceLock<Client> = OnceLock::new();
    if let Some(c) = SHARED_CLIENT.get() {
        return Ok(c.clone());
    }
    let built = Client::builder()
        .timeout(Duration::from_secs(15))
        .connect_timeout(Duration::from_secs(6))
        .tcp_keepalive(Some(Duration::from_secs(15)))
        .pool_idle_timeout(Some(Duration::from_secs(20)))
        .tcp_nodelay(true)
        .pool_max_idle_per_host(4)
        .build()
        .map_err(|e| format!("Failed to create shared HTTP client for streaming: {e}"))?;
    let _ = SHARED_CLIENT.set(built.clone());
    Ok(SHARED_CLIENT.get().cloned().unwrap_or(built))
}

/// Initial sync chunk size for ultra-fast first-audio-frame startup (96 KB ≈ 4–5s of Opus/AAC)
const INITIAL_CHUNK_SIZE: usize = 96 * 1024;
/// Steady-state chunk size for background HTTP Range prefetch (768 KB for uninterrupted long-session & lossless FLAC streaming)
const CHUNK_SIZE: usize = 768 * 1024;
/// Maximum retry attempts for transient HTTP / network failures (quick stream recovery)
const MAX_RETRIES: usize = 5;

fn sleep_cancellable(ms: u64, cancel: Option<&Arc<AtomicBool>>, local_cancel: &Arc<AtomicBool>) -> bool {
    let mut rem = ms;
    while rem > 0 {
        if local_cancel.load(Ordering::Relaxed)
            || cancel.map(|f| f.load(Ordering::Relaxed)).unwrap_or(false)
        {
            return true;
        }
        let step = rem.min(25);
        std::thread::sleep(Duration::from_millis(step));
        rem -= step;
    }
    local_cancel.load(Ordering::Relaxed)
        || cancel.map(|f| f.load(Ordering::Relaxed)).unwrap_or(false)
}

pub type UrlResolverFn = Arc<dyn Fn() -> Result<String, String> + Send + Sync>;

struct PrefetchTask {
    start: u64,
    end: u64,
    handle: JoinHandle<IoResult<(Vec<u8>, Option<u64>, bool)>>,
}

/// Standalone HTTP range fetcher that runs safely on background worker threads.
/// Returns `(bytes, discovered_total_len, server_supports_range)`.
fn fetch_range_static(
    client: &Client,
    url_arc: &Arc<RwLock<String>>,
    user_agent: &str,
    url_resolver: &Option<UrlResolverFn>,
    cancel_flag: &Option<Arc<AtomicBool>>,
    local_cancel: &Arc<AtomicBool>,
    start: u64,
    end: u64,
    current_total_len: Option<u64>,
) -> IoResult<(Vec<u8>, Option<u64>, bool)> {
    let mut attempt = 0;
    let mut backoff_ms = 75;
    let net_start = std::time::Instant::now();
    let mut total_len = current_total_len;

    loop {
        if local_cancel.load(Ordering::Relaxed)
            || cancel_flag.as_ref().map(|c| c.load(Ordering::Relaxed)).unwrap_or(false)
        {
            return Err(IoError::new(IoErrorKind::Interrupted, "HTTP stream fetch cancelled"));
        }
        attempt += 1;
        let current_url = url_arc.read().clone();
        let range_header = format!("bytes={}-{}", start, end);

        let req = client.get(&current_url)
            .header("User-Agent", user_agent)
            .header("Range", &range_header)
            .header("Accept", "*/*")
            .header("Accept-Encoding", "identity;q=1, *;q=0");

        match req.send() {
            Ok(resp) => {
                let status = resp.status();

                // If 403 Forbidden or 410 Gone: URL expired or session rotated, attempt re-resolve
                if (status.as_u16() == 403 || status.as_u16() == 410) && attempt <= MAX_RETRIES {
                    if let Some(ref resolver) = url_resolver {
                        log_playback("HTTP_STREAM_URL_EXPIRED", &format!("status={}, attempting re-resolve", status));
                        if let Ok(new_url) = resolver() {
                            log_playback("HTTP_STREAM_URL_REFRESHED", "Successfully obtained fresh stream URL");
                            *url_arc.write() = new_url;
                            if sleep_cancellable(backoff_ms, cancel_flag.as_ref(), local_cancel) {
                                return Err(IoError::new(IoErrorKind::Interrupted, "HTTP stream fetch cancelled"));
                            }
                            backoff_ms *= 2;
                            continue;
                        }
                    } else if attempt >= 2 {
                        // Without an inline URL resolver, retrying the same expired/forbidden URL
                        // 4 times wastes seconds per packet. Fail fast so PlayerController can
                        // re-resolve a fresh URL seamlessly at the exact playback position.
                        return Err(IoError::other(
                            format!("HTTP streaming request failed with status: {} (Range: {})", status, range_header)
                        ));
                    }
                }

                if status.as_u16() == 416 {
                    // Range past EOF: return empty chunk cleanly so reader signals EOF
                    return Ok((Vec::new(), total_len, true));
                }

                if status.is_success() || status.as_u16() == 206 {
                    let is_partial = status.as_u16() == 206;
                    let accept_ranges_bytes = resp
                        .headers()
                        .get("accept-ranges")
                        .and_then(|v| v.to_str().ok())
                        .map(|v| v.to_ascii_lowercase().contains("bytes"))
                        .unwrap_or(false);
                    // Discover total length from Content-Range or Content-Length header
                    if total_len.is_none() {
                        if let Some(cr) = resp.headers().get("content-range").and_then(|v| v.to_str().ok()) {
                            // Format: bytes start-end/total
                            if let Some(slash_idx) = cr.rfind('/') {
                                if let Ok(len) = cr[slash_idx + 1..].parse::<u64>() {
                                    total_len = Some(len);
                                }
                            }
                        } else if !is_partial {
                            if let Some(cl) = resp.headers().get("content-length").and_then(|v| v.to_str().ok()) {
                                if let Ok(len) = cl.parse::<u64>() {
                                    total_len = Some(len);
                                }
                            }
                        }
                    }

                    // Guard against servers ignoring Range and returning 200 OK with a full body:
                    // - If start == 0, read only the requested window.
                    // - If start > 0 and server ignored Range (200 OK), NEVER feed byte-0 header bytes
                    //   into the middle of the decoder! Skip up to `start` bytes (if reasonable) or error cleanly.
                    let expected_bytes = (end.saturating_sub(start) + 1) as usize;
                    let read_result: Result<Vec<u8>, std::io::Error> = if !is_partial && start == 0 {
                        let mut limited = Vec::with_capacity(expected_bytes.min(CHUNK_SIZE));
                        let mut taker = std::io::Read::take(resp, expected_bytes as u64);
                        std::io::Read::read_to_end(&mut taker, &mut limited).map(|_| limited)
                    } else if !is_partial && start > 0 {
                        if start <= 6 * 1024 * 1024 {
                            let mut resp_reader = resp;
                            let mut skip_rem = start;
                            let mut discard = [0u8; 16384];
                            let mut skip_err: Option<std::io::Error> = None;
                            while skip_rem > 0 {
                                let to_read = (skip_rem as usize).min(discard.len());
                                match std::io::Read::read(&mut resp_reader, &mut discard[..to_read]) {
                                    Ok(0) => break,
                                    Ok(n) => skip_rem -= n as u64,
                                    Err(e) => {
                                        skip_err = Some(e);
                                        break;
                                    }
                                }
                            }
                            if let Some(e) = skip_err {
                                Err(e)
                            } else if skip_rem > 0 {
                                Ok(Vec::new())
                            } else {
                                let mut limited = Vec::with_capacity(expected_bytes.min(CHUNK_SIZE));
                                let mut taker = std::io::Read::take(resp_reader, expected_bytes as u64);
                                std::io::Read::read_to_end(&mut taker, &mut limited).map(|_| limited)
                            }
                        } else {
                            Err(IoError::other("Origin ignored Range header on mid-stream request"))
                        }
                    } else {
                        resp.bytes()
                            .map(|b| b.to_vec())
                            .map_err(|e| IoError::other(format!("Failed reading stream bytes: {e}")))
                    };

                    match read_result {
                        Ok(bytes) => {
                            // If response was unexpectedly truncated early before EOF, retry
                            if bytes.len() < expected_bytes && attempt < MAX_RETRIES {
                                if let Some(total) = total_len {
                                    if start + (bytes.len() as u64) < total {
                                        if sleep_cancellable(backoff_ms, cancel_flag.as_ref(), local_cancel) {
                                            return Err(IoError::new(IoErrorKind::Interrupted, "HTTP stream fetch cancelled"));
                                        }
                                        backoff_ms *= 2;
                                        continue;
                                    }
                                }
                            }

                            let wait_ms = net_start.elapsed().as_millis() as u64;
                            let total = total_len.unwrap_or(0);
                            crate::audio_metrics::AUDIO_METRICS.record_network_chunk(bytes.len(), total, wait_ms, false, false);

                            // If the server returned 206 Partial Content, or the entire file fit inside
                            // this first chunk, range streaming is safe. If it returned 200 OK with more
                            // bytes remaining (even with Accept-Ranges header ignored), report false so
                            // decoder can fall back to temp-file streaming instead of aborting mid-FLAC.
                            let fits_in_single_chunk = total_len
                                .map(|t| start == 0 && (bytes.len() as u64) >= t)
                                .unwrap_or(false);
                            let supports_range = is_partial || fits_in_single_chunk || (accept_ranges_bytes && is_partial);

                            return Ok((bytes, total_len, supports_range));
                        }
                        Err(e) => {
                            if attempt >= MAX_RETRIES {
                                return Err(IoError::other(format!("Failed reading stream bytes: {e}")));
                            }
                        }
                    }
                } else if attempt >= MAX_RETRIES {
                    return Err(IoError::other(
                        format!("HTTP streaming request failed with status: {} (Range: {})", status, range_header)
                    ));
                }
            }
            Err(e) => {
                if attempt >= MAX_RETRIES {
                    return Err(IoError::new(IoErrorKind::ConnectionReset, format!("Network error fetching range {}: {e}", range_header)));
                }
            }
        }

        if sleep_cancellable(backoff_ms, cancel_flag.as_ref(), local_cancel) {
            return Err(IoError::new(IoErrorKind::Interrupted, "HTTP stream fetch cancelled"));
        }
        backoff_ms *= 2;
    }
}

/// Seekable HTTP streaming MediaSource for Symphonia with chunked Range requests,
/// bounded memory usage, exponential backoff, automatic URL re-resolution, and
/// zero-latency non-blocking asynchronous prefetching.
pub struct HttpMediaSource {
    url: Arc<RwLock<String>>,
    url_resolver: Option<UrlResolverFn>,
    cancel_flag: Option<Arc<AtomicBool>>,
    local_cancel: Arc<AtomicBool>,
    http_client: Client,
    user_agent: String,
    total_len: Option<u64>,
    cursor: u64,
    // Active chunk buffer
    buffer: Vec<u8>,
    buffer_start: u64,
    // Bounded read-ahead buffer (prefetched next chunk)
    read_ahead: Option<(u64, Vec<u8>)>,
    prefetch_task: Option<PrefetchTask>,
    last_range: Option<(u64, u64)>,
    supports_range: bool,
}

impl HttpMediaSource {
    pub fn new(initial_url: &str, user_agent: Option<&str>, url_resolver: Option<UrlResolverFn>) -> Result<Self, String> {
        Self::new_with_cancel(initial_url, user_agent, url_resolver, None)
    }

    pub fn new_with_cancel(
        initial_url: &str,
        user_agent: Option<&str>,
        url_resolver: Option<UrlResolverFn>,
        cancel_flag: Option<Arc<AtomicBool>>,
    ) -> Result<Self, String> {
        let ua = user_agent.unwrap_or(
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        ).to_string();

        let client = shared_http_client()?;

        // Extract content length from URL 'clen' query parameter if present
        let mut total_len = None;
        if let Ok(parsed) = url::Url::parse(initial_url) {
            for (k, v) in parsed.query_pairs() {
                if k == "clen" {
                    if let Ok(val) = v.parse::<u64>() {
                        total_len = Some(val);
                        break;
                    }
                }
            }
        }

        let mut source = Self {
            url: Arc::new(RwLock::new(initial_url.to_string())),
            url_resolver,
            cancel_flag,
            local_cancel: Arc::new(AtomicBool::new(false)),
            http_client: client,
            user_agent: ua,
            total_len,
            cursor: 0,
            buffer: Vec::new(),
            buffer_start: 0,
            read_ahead: None,
            prefetch_task: None,
            last_range: None,
            supports_range: true,
        };

        // Fetch initial chunk (bytes 0..CHUNK_SIZE-1) to populate buffer and discover total_len
        source.load_chunk(0)
            .map_err(|e| format!("Failed to initiate HTTP audio stream: {e}"))?;

        if source.buffer.is_empty() {
            return Err("Initial HTTP audio stream returned 0 bytes".to_string());
        }

        Ok(source)
    }

    /// Returns the already-buffered leading bytes of the stream (for container magic detection).
    pub fn peek_initial_bytes(&self) -> &[u8] {
        if self.buffer_start == 0 {
            &self.buffer
        } else {
            &[]
        }
    }

    /// Returns true if the upstream origin honored HTTP Range requests (206) or fit
    /// entirely inside the initial chunk. False means a large 200 OK non-Range stream
    /// where callers should fall back to temp-file download for reliable FLAC seeking.
    pub fn supports_range(&self) -> bool {
        self.supports_range
    }

    /// Fetches a specific byte range synchronously with retry backoff and URL refresh
    fn fetch_range(&mut self, start: u64, end: u64) -> IoResult<Vec<u8>> {
        let (bytes, disc_total, server_range_ok) = fetch_range_static(
            &self.http_client,
            &self.url,
            &self.user_agent,
            &self.url_resolver,
            &self.cancel_flag,
            &self.local_cancel,
            start,
            end,
            self.total_len,
        )?;
        if start == 0 {
            self.supports_range = server_range_ok;
        }
        if self.total_len.is_none() && disc_total.is_some() {
            self.total_len = disc_total;
        }
        self.last_range = Some((start, end));
        Ok(bytes)
    }

    /// Triggers asynchronous background download of the contiguous next chunk.
    /// Does NOT block the decode worker thread!
    fn trigger_prefetch(&mut self) {
        if let Some(ref c) = self.cancel_flag {
            if c.load(Ordering::Relaxed) {
                return;
            }
        }
        if self.prefetch_task.is_some() || self.read_ahead.is_some() {
            return;
        }

        let next_start = self.buffer_start + self.buffer.len() as u64;
        if let Some(total) = self.total_len {
            if next_start >= total {
                return;
            }
        }

        let mut next_end = next_start + CHUNK_SIZE as u64 - 1;
        if let Some(total) = self.total_len {
            if next_end >= total {
                next_end = total.saturating_sub(1);
            }
        }

        if next_start <= next_end {
            let client = self.http_client.clone();
            let url_arc = self.url.clone();
            let ua = self.user_agent.clone();
            let resolver = self.url_resolver.clone();
            let cancel = self.cancel_flag.clone();
            let local_cancel = self.local_cancel.clone();
            let tot = self.total_len;

            let handle = thread::Builder::new()
                .name("HttpPrefetch".to_string())
                .spawn(move || {
                    fetch_range_static(&client, &url_arc, &ua, &resolver, &cancel, &local_cancel, next_start, next_end, tot)
                });

            if let Ok(h) = handle {
                self.prefetch_task = Some(PrefetchTask {
                    start: next_start,
                    end: next_end,
                    handle: h,
                });
            }
        }
    }

    /// Loads chunk covering `offset` into active buffer and triggers asynchronous read-ahead
    fn load_chunk(&mut self, offset: u64) -> IoResult<()> {
        // 1. If an asynchronous prefetch task matches this offset, await its completion
        if let Some(task) = self.prefetch_task.take() {
            if offset >= task.start && offset <= task.end {
                match task.handle.join() {
                    Ok(Ok((data, disc_len, _))) => {
                        if self.total_len.is_none() && disc_len.is_some() {
                            self.total_len = disc_len;
                        }
                        self.read_ahead = Some((task.start, data));
                    }
                    Ok(Err(e)) => {
                        crate::playback_logger::log_playback("PREFETCH_ERROR", &format!("{e}"));
                    }
                    Err(_) => {
                        crate::playback_logger::log_playback("PREFETCH_PANIC", "Prefetch thread panicked");
                    }
                }
            }
        }

        // 2. Check if `offset` is inside prefetched read-ahead buffer
        if let Some((ra_start, ra_data)) = self.read_ahead.take() {
            let ra_end = ra_start + ra_data.len() as u64;
            if offset >= ra_start && offset < ra_end {
                self.buffer_start = ra_start;
                self.buffer = ra_data;
                // Instantly trigger non-blocking prefetch of the next chunk
                self.trigger_prefetch();
                return Ok(());
            }
        }

        // 3. Cache miss (e.g. initial start or after seek)
        let is_initial_open = offset == 0 && self.buffer.is_empty() && self.last_range.is_none();
        let req_len = if is_initial_open {
            INITIAL_CHUNK_SIZE as u64
        } else {
            CHUNK_SIZE as u64
        };
        let chunk_start = if is_initial_open {
            0
        } else {
            (offset / CHUNK_SIZE as u64) * CHUNK_SIZE as u64
        };
        let mut chunk_end = chunk_start + req_len - 1;
        if let Some(total) = self.total_len {
            if chunk_end >= total {
                chunk_end = total.saturating_sub(1);
            }
        }

        if chunk_start > chunk_end {
            self.buffer = Vec::new();
            self.buffer_start = chunk_start;
            return Ok(());
        }

        let data = self.fetch_range(chunk_start, chunk_end)?;
        self.buffer_start = chunk_start;
        self.buffer = data;

        // Trigger prefetch of the next contiguous chunk in background
        self.trigger_prefetch();

        Ok(())
    }

    /// Ensures bytes are available at `self.cursor`
    fn ensure_buffer(&mut self) -> IoResult<()> {
        let buf_end = self.buffer_start + self.buffer.len() as u64;
        if self.cursor >= self.buffer_start && self.cursor < buf_end {
            // Already in active buffer
            return Ok(());
        }

        // Outside active buffer: load chunk covering cursor
        self.load_chunk(self.cursor)
    }
}

impl Read for HttpMediaSource {
    fn read(&mut self, buf: &mut [u8]) -> IoResult<usize> {
        if buf.is_empty() {
            return Ok(0);
        }

        if let Some(total) = self.total_len {
            if self.cursor >= total {
                return Ok(0); // EOF
            }
        }

        self.ensure_buffer()?;

        if self.buffer.is_empty() {
            return Ok(0); // EOF
        }

        let offset_in_buf = (self.cursor - self.buffer_start) as usize;
        if offset_in_buf >= self.buffer.len() {
            return Ok(0);
        }

        let available = self.buffer.len() - offset_in_buf;
        let to_copy = buf.len().min(available);
        buf[..to_copy].copy_from_slice(&self.buffer[offset_in_buf..offset_in_buf + to_copy]);
        self.cursor += to_copy as u64;

        let rem_avail = available.saturating_sub(to_copy);
        crate::audio_metrics::AUDIO_METRICS.update_buffer_fill(rem_avail, CHUNK_SIZE * 2);

        // Pre-fetch next chunk immediately when not already prefetched so long playback sessions
        // never pause waiting on a network round-trip.
        if (offset_in_buf + to_copy) >= (self.buffer.len() / 4) {
            self.trigger_prefetch();
        }

        Ok(to_copy)
    }
}

impl Seek for HttpMediaSource {
    fn seek(&mut self, pos: SeekFrom) -> IoResult<u64> {
        let new_cursor = match pos {
            SeekFrom::Start(offset) => offset as i64,
            SeekFrom::Current(offset) => self.cursor as i64 + offset,
            SeekFrom::End(offset) => {
                let total = self.total_len.ok_or_else(|| {
                    IoError::new(IoErrorKind::InvalidInput, "Cannot seek from end without known total stream length")
                })?;
                total as i64 + offset
            }
        };

        if new_cursor < 0 {
            return Err(IoError::new(IoErrorKind::InvalidInput, "Attempted to seek to a negative position"));
        }

        let mut target = new_cursor as u64;
        if let Some(total) = self.total_len {
            if target > total {
                target = total;
            }
        }

        // Invalidate read-ahead if target falls outside active buffer and read-ahead
        let buf_end = self.buffer_start + self.buffer.len() as u64;
        let is_in_active = target >= self.buffer_start && target < buf_end;
        let is_in_ra = self.read_ahead.as_ref().map(|(s, d)| target >= *s && target < *s + d.len() as u64).unwrap_or(false);
        if !is_in_active && !is_in_ra {
            self.read_ahead = None;
            self.prefetch_task = None;
        }

        self.cursor = target;
        Ok(self.cursor)
    }
}

impl Drop for HttpMediaSource {
    fn drop(&mut self) {
        // Cancel ONLY this source's own prefetch worker; never poison the caller's
        // shared decode_thread_stop flag when falling back to temp-file streaming!
        self.local_cancel.store(true, Ordering::Relaxed);
        self.prefetch_task = None;
        self.read_ahead = None;
        self.buffer.clear();
        self.buffer.shrink_to_fit();
    }
}

impl MediaSource for HttpMediaSource {
    fn is_seekable(&self) -> bool {
        true
    }

    fn byte_len(&self) -> Option<u64> {
        self.total_len
    }
}
