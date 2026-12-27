use std::collections::VecDeque;
use std::fs::{self, File, OpenOptions};
use std::io::{Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Instant;
use lazy_static::lazy_static;
use parking_lot::Mutex;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct AudioMetricsSnapshot {
    pub underruns_total: u64,
    pub underruns_per_minute: u32,
    pub ring_buffer_fill_pct: f32,
    pub ring_buffer_frames_available: usize,
    pub ring_buffer_capacity_frames: usize,
    pub last_decode_time_us: u64,
    pub avg_decode_time_us: u64,
    pub last_network_wait_ms: u64,
    pub avg_network_wait_ms: u64,
    pub bytes_fetched: u64,
    pub bytes_expected: u64,
    pub dropped_ranges_count: u64,
    pub duplicate_ranges_count: u64,
    pub callback_duration_us: u64,
    pub callback_deadline_us: u64,
    pub output_device: String,
    pub output_sample_rate: u32,
    pub output_channels: u32,
    pub output_period_size: u32,
    pub is_exclusive_mode: bool,
    pub chosen_itag: u32,
    pub chosen_codec: String,
    pub chosen_bitrate_kbps: u32,
    pub chosen_sample_rate: u32,
    pub chosen_channels: u32,
    pub pcm_dump_active: bool,
}

pub struct WavWriter {
    file: File,
    sample_rate: u32,
    channels: u16,
    total_samples: u32,
}

impl WavWriter {
    pub fn create<P: AsRef<Path>>(path: P, sample_rate: u32, channels: u16) -> std::io::Result<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let mut file = File::create(path_ref)?;
        // Write 44-byte placeholder header for IEEE 32-bit float WAV
        let placeholder = [0u8; 44];
        file.write_all(&placeholder)?;
        Ok(Self {
            file,
            sample_rate,
            channels: channels.max(1),
            total_samples: 0,
        })
    }

    pub fn write_samples(&mut self, samples: &[f32]) -> std::io::Result<()> {
        let mut bytes = Vec::with_capacity(samples.len() * 4);
        for &s in samples {
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        self.file.write_all(&bytes)?;
        self.total_samples += samples.len() as u32;
        Ok(())
    }

    pub fn finalize(&mut self) -> std::io::Result<()> {
        let data_len = self.total_samples * 4;
        let file_len = 36 + data_len;
        self.file.seek(SeekFrom::Start(0))?;

        let mut header = [0u8; 44];
        header[0..4].copy_from_slice(b"RIFF");
        header[4..8].copy_from_slice(&file_len.to_le_bytes());
        header[8..12].copy_from_slice(b"WAVE");
        header[12..16].copy_from_slice(b"fmt ");
        header[16..20].copy_from_slice(&16u32.to_le_bytes()); // Subchunk1Size = 16
        header[20..22].copy_from_slice(&3u16.to_le_bytes());  // AudioFormat 3 = IEEE Float
        header[22..24].copy_from_slice(&self.channels.to_le_bytes());
        header[24..28].copy_from_slice(&self.sample_rate.to_le_bytes());
        let byte_rate = self.sample_rate * (self.channels as u32) * 4;
        header[28..32].copy_from_slice(&byte_rate.to_le_bytes());
        let block_align = self.channels * 4;
        header[32..34].copy_from_slice(&block_align.to_le_bytes());
        header[34..36].copy_from_slice(&32u16.to_le_bytes()); // BitsPerSample = 32
        header[36..40].copy_from_slice(b"data");
        header[40..44].copy_from_slice(&data_len.to_le_bytes());

        self.file.write_all(&header)?;
        self.file.flush()?;
        Ok(())
    }
}

impl Drop for WavWriter {
    fn drop(&mut self) {
        let _ = self.finalize();
    }
}

struct WavDumper {
    active: bool,
    decoded_writer: Option<WavWriter>,
    output_writer: Option<WavWriter>,
}

pub struct AudioMetricsManager {
    // Atomic counters for lock-free recording in real-time callbacks
    underruns_total: AtomicU64,
    ring_buffer_frames_available: AtomicUsize,
    ring_buffer_capacity_frames: AtomicUsize,
    last_decode_time_us: AtomicU64,
    last_network_wait_ms: AtomicU64,
    bytes_fetched: AtomicU64,
    bytes_expected: AtomicU64,
    dropped_ranges_count: AtomicU64,
    duplicate_ranges_count: AtomicU64,
    callback_duration_us: AtomicU64,
    callback_deadline_us: AtomicU64,
    output_period_size: AtomicU32,
    output_sample_rate: AtomicU32,
    output_channels: AtomicU32,
    is_exclusive_mode: AtomicBool,
    chosen_itag: AtomicU32,
    chosen_bitrate_kbps: AtomicU32,
    chosen_sample_rate: AtomicU32,
    chosen_channels: AtomicU32,
    pcm_dump_active: AtomicBool,

    // Mutex-guarded state for rolling calculations & strings
    underrun_events: Mutex<VecDeque<Instant>>,
    decode_times: Mutex<VecDeque<u64>>,
    network_waits: Mutex<VecDeque<u64>>,
    output_device_name: Mutex<String>,
    chosen_codec_name: Mutex<String>,
    dumper: Mutex<WavDumper>,
    log_mutex: Mutex<()>,
}

lazy_static! {
    pub static ref AUDIO_METRICS: Arc<AudioMetricsManager> = Arc::new(AudioMetricsManager::new());
}

impl Default for AudioMetricsManager {
    fn default() -> Self {
        Self::new()
    }
}

impl AudioMetricsManager {
    pub fn new() -> Self {
        Self {
            underruns_total: AtomicU64::new(0),
            ring_buffer_frames_available: AtomicUsize::new(0),
            ring_buffer_capacity_frames: AtomicUsize::new(1),
            last_decode_time_us: AtomicU64::new(0),
            last_network_wait_ms: AtomicU64::new(0),
            bytes_fetched: AtomicU64::new(0),
            bytes_expected: AtomicU64::new(0),
            dropped_ranges_count: AtomicU64::new(0),
            duplicate_ranges_count: AtomicU64::new(0),
            callback_duration_us: AtomicU64::new(0),
            callback_deadline_us: AtomicU64::new(0),
            output_period_size: AtomicU32::new(0),
            output_sample_rate: AtomicU32::new(48000),
            output_channels: AtomicU32::new(2),
            is_exclusive_mode: AtomicBool::new(false),
            chosen_itag: AtomicU32::new(0),
            chosen_bitrate_kbps: AtomicU32::new(0),
            chosen_sample_rate: AtomicU32::new(48000),
            chosen_channels: AtomicU32::new(2),
            pcm_dump_active: AtomicBool::new(false),

            underrun_events: Mutex::new(VecDeque::new()),
            decode_times: Mutex::new(VecDeque::with_capacity(128)),
            network_waits: Mutex::new(VecDeque::with_capacity(64)),
            output_device_name: Mutex::new("Default Audio Device".to_string()),
            chosen_codec_name: Mutex::new("None".to_string()),
            dumper: Mutex::new(WavDumper {
                active: false,
                decoded_writer: None,
                output_writer: None,
            }),
            log_mutex: Mutex::new(()),
        }
    }

    pub fn record_underrun(&self) {
        let total = self.underruns_total.fetch_add(1, Ordering::SeqCst) + 1;
        let now = Instant::now();
        let upm = {
            let mut events = self.underrun_events.lock();
            events.push_back(now);
            // Evict events older than 60 seconds
            let window_limit = std::time::Duration::from_secs(60);
            while let Some(&front) = events.front() {
                if now.duration_since(front) > window_limit {
                    events.pop_front();
                } else {
                    break;
                }
            }
            events.len() as u32
        };

        let fill_pct = self.get_fill_pct();
        let cb_dur = self.callback_duration_us.load(Ordering::Relaxed);
        let cb_dead = self.callback_deadline_us.load(Ordering::Relaxed);

        self.log(
            "UNDERRUN",
            &format!(
                "total={}, per_minute={}, buffer_fill={:.1}%, cb_duration={}us, cb_deadline={}us",
                total, upm, fill_pct, cb_dur, cb_dead
            ),
        );
    }

    pub fn update_buffer_fill(&self, available: usize, capacity: usize) {
        self.ring_buffer_frames_available.store(available, Ordering::Relaxed);
        self.ring_buffer_capacity_frames.store(capacity.max(1), Ordering::Relaxed);
    }

    pub fn get_fill_pct(&self) -> f32 {
        let avail = self.ring_buffer_frames_available.load(Ordering::Relaxed);
        let cap = self.ring_buffer_capacity_frames.load(Ordering::Relaxed).max(1);
        ((avail as f64 / cap as f64) * 100.0).clamp(0.0, 100.0) as f32
    }

    pub fn record_decode_time(&self, time_us: u64) {
        self.last_decode_time_us.store(time_us, Ordering::Relaxed);
        let mut times = self.decode_times.lock();
        if times.len() >= 64 {
            times.pop_front();
        }
        times.push_back(time_us);
    }

    pub fn record_network_chunk(
        &self,
        chunk_bytes: usize,
        total_expected: u64,
        wait_ms: u64,
        is_duplicate: bool,
        is_dropped: bool,
    ) {
        self.bytes_fetched.fetch_add(chunk_bytes as u64, Ordering::Relaxed);
        if total_expected > 0 {
            self.bytes_expected.store(total_expected, Ordering::Relaxed);
        }
        self.last_network_wait_ms.store(wait_ms, Ordering::Relaxed);

        {
            let mut waits = self.network_waits.lock();
            if waits.len() >= 32 {
                waits.pop_front();
            }
            waits.push_back(wait_ms);
        }

        if is_duplicate {
            self.duplicate_ranges_count.fetch_add(1, Ordering::Relaxed);
        }
        if is_dropped {
            self.dropped_ranges_count.fetch_add(1, Ordering::Relaxed);
        }

        self.log(
            "NETWORK_CHUNK",
            &format!(
                "chunk_bytes={}, total_fetched={}, expected={}, wait_ms={}, dup={}, dropped={}",
                chunk_bytes,
                self.bytes_fetched.load(Ordering::Relaxed),
                self.bytes_expected.load(Ordering::Relaxed),
                wait_ms,
                self.duplicate_ranges_count.load(Ordering::Relaxed),
                self.dropped_ranges_count.load(Ordering::Relaxed),
            ),
        );
    }

    pub fn record_callback(&self, duration_us: u64, deadline_us: u64) {
        self.callback_duration_us.store(duration_us, Ordering::Relaxed);
        self.callback_deadline_us.store(deadline_us, Ordering::Relaxed);
    }

    pub fn set_output_format(
        &self,
        device_name: &str,
        sample_rate: u32,
        channels: u32,
        period_size: u32,
        is_exclusive: bool,
    ) {
        *self.output_device_name.lock() = device_name.to_string();
        self.output_sample_rate.store(sample_rate, Ordering::SeqCst);
        self.output_channels.store(channels, Ordering::SeqCst);
        self.output_period_size.store(period_size, Ordering::SeqCst);
        self.is_exclusive_mode.store(is_exclusive, Ordering::SeqCst);

        self.log(
            "OUTPUT_FORMAT",
            &format!(
                "device='{}', sample_rate={}Hz, channels={}, period_size={}, exclusive={}",
                device_name, sample_rate, channels, period_size, is_exclusive
            ),
        );
    }

    pub fn set_chosen_stream(
        &self,
        itag: u32,
        codec: &str,
        bitrate_kbps: u32,
        sample_rate: u32,
        channels: u32,
    ) {
        self.chosen_itag.store(itag, Ordering::SeqCst);
        *self.chosen_codec_name.lock() = codec.to_string();
        self.chosen_bitrate_kbps.store(bitrate_kbps, Ordering::SeqCst);
        self.chosen_sample_rate.store(sample_rate, Ordering::SeqCst);
        self.chosen_channels.store(channels, Ordering::SeqCst);

        self.log(
            "STREAM_FORMAT_CHOSEN",
            &format!(
                "itag={}, codec={}, bitrate={}kbps, sample_rate={}Hz, channels={}",
                itag, codec, bitrate_kbps, sample_rate, channels
            ),
        );
    }

    pub fn set_pcm_dump(&self, enabled: bool) -> Result<String, String> {
        let mut dumper = self.dumper.lock();
        if enabled {
            let sr = self.output_sample_rate.load(Ordering::Relaxed);
            let ch = self.output_channels.load(Ordering::Relaxed) as u16;

            let dec_path = find_log_dir().join("dump_decoded.wav");
            let out_path = find_log_dir().join("dump_output.wav");

            let dec_writer = WavWriter::create(&dec_path, sr, ch)
                .map_err(|e| format!("Failed to create dump_decoded.wav: {e}"))?;
            let out_writer = WavWriter::create(&out_path, sr, ch)
                .map_err(|e| format!("Failed to create dump_output.wav: {e}"))?;

            dumper.decoded_writer = Some(dec_writer);
            dumper.output_writer = Some(out_writer);
            dumper.active = true;
            self.pcm_dump_active.store(true, Ordering::SeqCst);

            self.log("PCM_DUMP_ENABLED", &format!("decoded={}, output={}", dec_path.display(), out_path.display()));
            Ok(format!("PCM dump enabled: writing to {}", dec_path.display()))
        } else {
            if let Some(mut w) = dumper.decoded_writer.take() {
                let _ = w.finalize();
            }
            if let Some(mut w) = dumper.output_writer.take() {
                let _ = w.finalize();
            }
            dumper.active = false;
            self.pcm_dump_active.store(false, Ordering::SeqCst);

            self.log("PCM_DUMP_DISABLED", "Dumps finalized and written to logs/");
            Ok("PCM dump finalized and saved to logs/".to_string())
        }
    }

    pub fn write_decoded_pcm(&self, samples: &[f32]) {
        if self.pcm_dump_active.load(Ordering::Relaxed) {
            let mut dumper = self.dumper.lock();
            if let Some(w) = dumper.decoded_writer.as_mut() {
                let _ = w.write_samples(samples);
            }
        }
    }

    pub fn write_output_pcm(&self, samples: &[f32]) {
        if self.pcm_dump_active.load(Ordering::Relaxed) {
            let mut dumper = self.dumper.lock();
            if let Some(w) = dumper.output_writer.as_mut() {
                let _ = w.write_samples(samples);
            }
        }
    }

    pub fn get_snapshot(&self) -> AudioMetricsSnapshot {
        let now = Instant::now();
        let upm = {
            let mut events = self.underrun_events.lock();
            let window_limit = std::time::Duration::from_secs(60);
            while let Some(&front) = events.front() {
                if now.duration_since(front) > window_limit {
                    events.pop_front();
                } else {
                    break;
                }
            }
            events.len() as u32
        };

        let avg_dec = {
            let times = self.decode_times.lock();
            if times.is_empty() {
                0
            } else {
                times.iter().sum::<u64>() / times.len() as u64
            }
        };

        let avg_net = {
            let waits = self.network_waits.lock();
            if waits.is_empty() {
                0
            } else {
                waits.iter().sum::<u64>() / waits.len() as u64
            }
        };

        AudioMetricsSnapshot {
            underruns_total: self.underruns_total.load(Ordering::Relaxed),
            underruns_per_minute: upm,
            ring_buffer_fill_pct: self.get_fill_pct(),
            ring_buffer_frames_available: self.ring_buffer_frames_available.load(Ordering::Relaxed),
            ring_buffer_capacity_frames: self.ring_buffer_capacity_frames.load(Ordering::Relaxed),
            last_decode_time_us: self.last_decode_time_us.load(Ordering::Relaxed),
            avg_decode_time_us: avg_dec,
            last_network_wait_ms: self.last_network_wait_ms.load(Ordering::Relaxed),
            avg_network_wait_ms: avg_net,
            bytes_fetched: self.bytes_fetched.load(Ordering::Relaxed),
            bytes_expected: self.bytes_expected.load(Ordering::Relaxed),
            dropped_ranges_count: self.dropped_ranges_count.load(Ordering::Relaxed),
            duplicate_ranges_count: self.duplicate_ranges_count.load(Ordering::Relaxed),
            callback_duration_us: self.callback_duration_us.load(Ordering::Relaxed),
            callback_deadline_us: self.callback_deadline_us.load(Ordering::Relaxed),
            output_device: self.output_device_name.lock().clone(),
            output_sample_rate: self.output_sample_rate.load(Ordering::Relaxed),
            output_channels: self.output_channels.load(Ordering::Relaxed),
            output_period_size: self.output_period_size.load(Ordering::Relaxed),
            is_exclusive_mode: self.is_exclusive_mode.load(Ordering::Relaxed),
            chosen_itag: self.chosen_itag.load(Ordering::Relaxed),
            chosen_codec: self.chosen_codec_name.lock().clone(),
            chosen_bitrate_kbps: self.chosen_bitrate_kbps.load(Ordering::Relaxed),
            chosen_sample_rate: self.chosen_sample_rate.load(Ordering::Relaxed),
            chosen_channels: self.chosen_channels.load(Ordering::Relaxed),
            pcm_dump_active: self.pcm_dump_active.load(Ordering::Relaxed),
        }
    }

    pub fn log(&self, category: &str, details: &str) {
        let _guard = self.log_mutex.lock();
        let log_path = find_log_dir().join("audio.log");
        let timestamp = chrono_timestamp();
        let line = format!("[{}] [{}] {}\n", timestamp, category, details);

        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&log_path) {
            let _ = f.write_all(line.as_bytes());
        }
    }
}

fn find_log_dir() -> PathBuf {
    let candidates = [
        PathBuf::from("logs"),
        PathBuf::from("../logs"),
        PathBuf::from("../../logs"),
    ];

    for c in &candidates {
        if c.exists() && c.is_dir() {
            return c.clone();
        }
    }

    let default_dir = PathBuf::from("logs");
    let _ = fs::create_dir_all(&default_dir);
    default_dir
}

fn chrono_timestamp() -> String {
    use std::time::SystemTime;
    let now = SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default();
    let secs = now.as_secs();
    let millis = now.subsec_millis();
    let sec = secs % 60;
    let min = (secs / 60) % 60;
    let hour = (secs / 3600) % 24;
    format!("{:02}:{:02}:{:02}.{:03} UTC", hour, min, sec, millis)
}

#[cfg(target_os = "windows")]
pub fn set_audio_thread_priority() {
    use windows::core::w;
    use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};

    unsafe {
        if let Ok(module) = LoadLibraryW(w!("avrt.dll")) {
            let proc = GetProcAddress(module, windows::core::s!("AvSetMmThreadCharacteristicsW"));
            if let Some(func) = proc {
                type AvSetMmThreadCharacteristicsWFn = unsafe extern "system" fn(
                    windows::core::PCWSTR,
                    *mut u32,
                ) -> windows::Win32::Foundation::HANDLE;
                let set_chars: AvSetMmThreadCharacteristicsWFn = std::mem::transmute(func);
                let mut task_index = 0u32;
                let handle = set_chars(w!("Pro Audio"), &mut task_index);
                if !handle.is_invalid() {
                    AUDIO_METRICS.log(
                        "MMCSS_PRIORITY",
                        &format!("Registered thread with MMCSS 'Pro Audio', task_index={}", task_index),
                    );
                }
            }
        }
    }
}

#[cfg(target_os = "android")]
pub fn set_audio_thread_priority() {
    unsafe {
        // THREAD_PRIORITY_AUDIO nice level (-16) for real-time Linux/Android audio scheduler
        libc::setpriority(libc::PRIO_PROCESS, 0, -16);
    }
}

#[cfg(not(any(target_os = "windows", target_os = "android")))]
pub fn set_audio_thread_priority() {}

