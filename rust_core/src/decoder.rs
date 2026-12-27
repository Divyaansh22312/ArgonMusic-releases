use std::fs::File;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::AtomicBool;
use crate::http_stream::HttpMediaSource;
use symphonia::core::io::MediaSource;
use symphonia::core::audio::{AudioBufferRef, Signal};
use symphonia::core::codecs::{
    Decoder, DecoderOptions, CODEC_TYPE_AAC, CODEC_TYPE_ALAC, CODEC_TYPE_FLAC, CODEC_TYPE_MP3,
    CODEC_TYPE_NULL, CODEC_TYPE_OPUS, CODEC_TYPE_PCM_F32BE, CODEC_TYPE_PCM_F32LE,
    CODEC_TYPE_PCM_F64BE, CODEC_TYPE_PCM_F64LE, CODEC_TYPE_PCM_S16BE, CODEC_TYPE_PCM_S16LE,
    CODEC_TYPE_PCM_S24BE, CODEC_TYPE_PCM_S24LE, CODEC_TYPE_PCM_S32BE, CODEC_TYPE_PCM_S32LE,
    CODEC_TYPE_PCM_U8, CODEC_TYPE_VORBIS,
};
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;

#[derive(Debug, Clone)]
pub struct AudioMetadata {
    pub codec: String,
    pub container: String,
    pub is_lossless: bool,
    pub sample_rate: u32,
    pub bit_depth: u32,
    pub channels: u32,
    pub duration_ms: u64,
    pub bitrate_kbps: u32,
    pub delay_frames: u32,
    pub padding_frames: u32,
}

enum DecoderBackend {
    Symphonia(Box<dyn Decoder>),
    Opus(Box<opus_decoder::OpusDecoder>),
}

fn download_to_temp_file(url: &str, cancel_flag: Option<&Arc<AtomicBool>>) -> Result<std::path::PathBuf, String> {
    use std::io::{Read, Write};
    use std::hash::{Hash, Hasher};
    use std::sync::atomic::Ordering;

    if let Some(flag) = cancel_flag {
        if flag.load(Ordering::Relaxed) {
            return Err("Temp download cancelled".to_string());
        }
    }

    let client = crate::http_stream::shared_http_client()?;

    // Override per-request timeout to 45s so full lossless FLAC/WAV/ALAC fallback downloads
    // never time out prematurely under the 12s chunked-streaming default.
    let mut resp = client.get(url)
        .timeout(std::time::Duration::from_secs(45))
        .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
        .send()
        .map_err(|e| format!("Temp download send failed: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("Temp download HTTP error: {}", resp.status()));
    }

    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    url.hash(&mut hasher);
    let hash = hasher.finish();

    let temp_dir = crate::get_writable_temp_dir();
    let temp_path = temp_dir.join(format!("argon_stream_{:x}.tmp", hash));
    let mut file = File::create(&temp_path)
        .map_err(|e| format!("Failed to create temp stream file ({}): {e}", temp_path.display()))?;

    let mut buf = [0u8; 32768];
    loop {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                drop(file);
                let _ = std::fs::remove_file(&temp_path);
                return Err("Temp download cancelled".to_string());
            }
        }
        match resp.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                file.write_all(&buf[..n])
                    .map_err(|e| format!("Failed to write stream bytes to temp file: {e}"))?;
            }
            Err(e) => return Err(format!("Failed reading stream bytes to temp file: {e}")),
        }
    }
    file.flush().map_err(|e| format!("Failed to flush temp file: {e}"))?;

    Ok(temp_path)
}

fn detect_container_from_magic(header: &[u8]) -> Option<&'static str> {
    if header.len() >= 4 {
        if &header[0..4] == b"fLaC" {
            return Some("FLAC");
        }
        if header[0] == 0x1A && header[1] == 0x45 && header[2] == 0xDF && header[3] == 0xA3 {
            return Some("WEBM");
        }
        if &header[0..4] == b"OggS" {
            return Some("OGG");
        }
        if &header[0..4] == b"RIFF" {
            return Some("WAV");
        }
        if &header[0..3] == b"ID3" || (header[0] == 0xFF && (header[1] & 0xE0) == 0xE0) {
            return Some("MP3");
        }
    }
    if header.len() >= 8 && &header[4..8] == b"ftyp" {
        return Some("M4A");
    }
    None
}

pub struct AudioDecoder {
    reader: Box<dyn FormatReader>,
    decoder: DecoderBackend,
    track_id: u32,
    pub metadata: AudioMetadata,
    frames_skipped: u32,
    target_skip_frames: u32,
    opus_buf: Vec<f32>,
}

impl AudioDecoder {
    pub fn new<P: AsRef<Path>>(path: P) -> Result<Self, String> {
        Self::new_with_cancel(path, None)
    }

    pub fn new_with_cancel<P: AsRef<Path>>(path: P, cancel_flag: Option<Arc<AtomicBool>>) -> Result<Self, String> {
        let raw_path = path.as_ref().to_string_lossy();
        let path_str = raw_path.trim().trim_matches('"').to_string();
        let (mss, file_len, container_ext) = if path_str.starts_with("http://") || path_str.starts_with("https://") {
            let matched_ua: Option<&str> = if path_str.contains("c=VISIONOS") {
                Some("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15")
            } else if path_str.contains("c=IOS") {
                Some("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)")
            } else if path_str.contains("c=ANDROID") {
                Some("com.google.android.youtube/20.10.38 (Linux; U; Android 14; en_US; Pixel 8) gzip")
            } else {
                None
            };
            let http_source_res = HttpMediaSource::new_with_cancel(&path_str, matched_ua, None, cancel_flag.clone());
            match http_source_res {
                Ok(http_source) if !http_source.supports_range() => {
                    drop(http_source);
                    crate::playback_logger::log_playback(
                        "HTTP_STREAM_NO_RANGE_TEMP_FALLBACK",
                        "Origin returned 200 OK without Range support; downloading to temp file for reliable lossless seeking",
                    );
                    let temp_path = download_to_temp_file(&path_str, cancel_flag.as_ref())?;
                    let mut file = File::open(&temp_path).map_err(|fe| format!("Failed to open temp file: {fe}"))?;
                    let len = file.metadata().map(|m| m.len()).unwrap_or(0);
                    let mut magic_buf = [0u8; 16];
                    let n = std::io::Read::read(&mut file, &mut magic_buf).unwrap_or(0);
                    let _ = std::io::Seek::seek(&mut file, std::io::SeekFrom::Start(0));
                    let ext = detect_container_from_magic(&magic_buf[..n])
                        .map(|s| s.to_string())
                        .unwrap_or_else(|| {
                            if path_str.contains("flac") {
                                "FLAC".to_string()
                            } else if path_str.contains("webm") {
                                "WEBM".to_string()
                            } else {
                                String::new()
                            }
                        });
                    (MediaSourceStream::new(Box::new(file), Default::default()), len, ext)
                }
                Ok(http_source) => {
                    let len = http_source.byte_len().unwrap_or(0);
                    let magic_ext = detect_container_from_magic(http_source.peek_initial_bytes());
                    let ext = if let Some(m) = magic_ext {
                        m.to_string()
                    } else if path_str.contains("webm") {
                        "WEBM".to_string()
                    } else if path_str.contains("mp3") {
                        "MP3".to_string()
                    } else if path_str.contains("flac") {
                        "FLAC".to_string()
                    } else if path_str.contains("m4a") || path_str.contains("mp4") {
                        "M4A".to_string()
                    } else {
                        String::new()
                    };
                    (MediaSourceStream::new(Box::new(http_source), Default::default()), len, ext)
                }
                Err(e) => {
                    if cancel_flag.as_ref().map(|f| f.load(std::sync::atomic::Ordering::Relaxed)).unwrap_or(false) {
                        return Err("HTTP stream load cancelled".to_string());
                    }
                    crate::playback_logger::log_playback("HTTP_STREAM_FALLBACK_TEMP_FILE", &format!("err={e}, downloading to temp file"));
                    let temp_path = download_to_temp_file(&path_str, cancel_flag.as_ref())?;
                    let mut file = File::open(&temp_path).map_err(|fe| format!("Failed to open temp file: {fe}"))?;
                    let len = file.metadata().map(|m| m.len()).unwrap_or(0);
                    let mut magic_buf = [0u8; 16];
                    let n = std::io::Read::read(&mut file, &mut magic_buf).unwrap_or(0);
                    let _ = std::io::Seek::seek(&mut file, std::io::SeekFrom::Start(0));
                    let ext = detect_container_from_magic(&magic_buf[..n])
                        .map(|s| s.to_string())
                        .unwrap_or_else(|| {
                            if path_str.contains("webm") { "WEBM".to_string() } else { String::new() }
                        });
                    (MediaSourceStream::new(Box::new(file), Default::default()), len, ext)
                }
            }
        } else {
            let file = File::open(path.as_ref()).map_err(|e| format!("Failed to open file: {e}"))?;
            let file_len = file.metadata().map(|m| m.len()).unwrap_or(0);
            let ext = path.as_ref()
                .extension()
                .and_then(|s| s.to_str())
                .unwrap_or("unknown")
                .to_uppercase();
            (MediaSourceStream::new(Box::new(file), Default::default()), file_len, ext)
        };

        let mut hint = Hint::new();
        if !container_ext.is_empty() && container_ext != "UNKNOWN" {
            hint.with_extension(&container_ext);
        }

        let probed_res = symphonia::default::get_probe()
            .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default());

        let reader = match probed_res {
            Ok(probed) => probed.format,
            Err(e) if path_str.starts_with("http://") || path_str.starts_with("https://") => {
                if cancel_flag.as_ref().map(|f| f.load(std::sync::atomic::Ordering::Relaxed)).unwrap_or(false) {
                    return Err("HTTP stream probe cancelled".to_string());
                }
                crate::playback_logger::log_playback("PROBE_FAILED_TEMP_FALLBACK", &format!("probe err={e}, downloading to temp file"));
                let temp_path = download_to_temp_file(&path_str, cancel_flag.as_ref())?;
                let mut file = File::open(&temp_path).map_err(|fe| format!("Failed to open temp file: {fe}"))?;
                let mut magic_buf = [0u8; 16];
                let n = std::io::Read::read(&mut file, &mut magic_buf).unwrap_or(0);
                let _ = std::io::Seek::seek(&mut file, std::io::SeekFrom::Start(0));
                let mut fallback_hint = Hint::new();
                if let Some(m) = detect_container_from_magic(&magic_buf[..n]) {
                    fallback_hint.with_extension(m);
                }
                let file_mss = MediaSourceStream::new(Box::new(file), Default::default());
                symphonia::default::get_probe()
                    .format(&fallback_hint, file_mss, &FormatOptions::default(), &MetadataOptions::default())
                    .map_err(|e2| format!("Unsupported format after temp download: {e2}"))?
                    .format
            }
            Err(e) => return Err(format!("Unsupported format: {e}")),
        };

        let track = reader
            .tracks()
            .iter()
            .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
            .ok_or_else(|| "No supported audio track found".to_string())?;

        let track_id = track.id;
        let codec_params = track.codec_params.clone();

        let mut sample_rate = codec_params.sample_rate.unwrap_or(44100);
        // Opus (RFC 6716) always decodes natively at 48000 Hz even if container OpusHead records
        // an original 44100 Hz input sample rate.
        if codec_params.codec == CODEC_TYPE_OPUS {
            sample_rate = 48000;
        }
        // HE-AAC with SBR (Spectral Band Replication) signals half-rate base container (22050/24000)
        // but decodes at double sampling rate (44100/48000). Pre-scale to prevent 2x playback speed.
        if codec_params.codec == CODEC_TYPE_AAC && sample_rate < 32000 && sample_rate > 0 {
            sample_rate *= 2;
        }
        let channels = codec_params.channels.map(|c| c.count() as u32).unwrap_or(2);
        let bit_depth = codec_params.bits_per_sample.unwrap_or(16);
        let delay_frames = codec_params.delay.unwrap_or(0);
        let padding_frames = codec_params.padding.unwrap_or(0);

        let is_http_stream = path_str.starts_with("http://") || path_str.starts_with("https://");
        let is_flac_or_pcm = codec_params.codec == CODEC_TYPE_FLAC
            || codec_params.codec == CODEC_TYPE_ALAC
            || matches!(
                codec_params.codec,
                CODEC_TYPE_PCM_S16LE
                    | CODEC_TYPE_PCM_S16BE
                    | CODEC_TYPE_PCM_S24LE
                    | CODEC_TYPE_PCM_S24BE
                    | CODEC_TYPE_PCM_S32LE
                    | CODEC_TYPE_PCM_S32BE
                    | CODEC_TYPE_PCM_F32LE
                    | CODEC_TYPE_PCM_F32BE
            );

        let mut duration_ms = if is_http_stream && !is_flac_or_pcm {
            // For chunked lossy HTTP streams (WebM/MP4), container n_frames may represent only the
            // probed initial fragment; for FLAC/WAV/ALAC STREAMINFO headers, n_frames is exact.
            0
        } else if let Some(n_frames) = codec_params.n_frames {
            (n_frames * 1000) / (sample_rate as u64)
        } else {
            0
        };

        let (codec_name, is_lossless) = match codec_params.codec {
            CODEC_TYPE_FLAC => ("FLAC".to_string(), true),
            CODEC_TYPE_ALAC => ("ALAC".to_string(), true),
            CODEC_TYPE_PCM_S16LE
            | CODEC_TYPE_PCM_S16BE
            | CODEC_TYPE_PCM_S24LE
            | CODEC_TYPE_PCM_S24BE
            | CODEC_TYPE_PCM_S32LE
            | CODEC_TYPE_PCM_S32BE
            | CODEC_TYPE_PCM_F32LE
            | CODEC_TYPE_PCM_F32BE
            | CODEC_TYPE_PCM_F64LE
            | CODEC_TYPE_PCM_F64BE
            | CODEC_TYPE_PCM_U8 => ("PCM".to_string(), true),
            CODEC_TYPE_OPUS => ("Opus".to_string(), false),
            CODEC_TYPE_AAC => ("AAC".to_string(), false),
            CODEC_TYPE_VORBIS => ("Vorbis".to_string(), false),
            CODEC_TYPE_MP3 => ("MP3".to_string(), false),
            other => (format!("{:?}", other), false),
        };

        let mut explicit_bitrate_kbps: Option<u32> = None;

        if let Ok(parsed) = url::Url::parse(&path_str) {
            let mut itag_val: Option<u32> = None;
            let mut clen_val: Option<f64> = None;
            let mut dur_val: Option<f64> = None;

            for (k, v) in parsed.query_pairs() {
                if k == "dur" {
                    if let Ok(sec) = v.parse::<f64>() {
                        dur_val = Some(sec);
                        if sec >= 15.0 {
                            duration_ms = (sec * 1000.0) as u64;
                        }
                    }
                } else if k == "clen" {
                    if let Ok(bytes) = v.parse::<f64>() {
                        clen_val = Some(bytes);
                    }
                } else if k == "itag" {
                    if let Ok(it) = v.parse::<u32>() {
                        itag_val = Some(it);
                    }
                } else if k == "bitrate" {
                    if let Ok(br) = v.parse::<u64>() {
                        if br > 1000 {
                            explicit_bitrate_kbps = Some((br / 1000) as u32);
                        } else if br > 0 {
                            explicit_bitrate_kbps = Some(br as u32);
                        }
                    }
                }
            }

            if explicit_bitrate_kbps.is_none() {
                if let (Some(clen), Some(dur)) = (clen_val, dur_val) {
                    if dur > 0.0 {
                        let calc_kbps = ((clen * 8.0) / (dur * 1000.0)) as u32;
                        if calc_kbps > 0 && calc_kbps <= 500 {
                            explicit_bitrate_kbps = Some(calc_kbps);
                        }
                    }
                }
            }

            if explicit_bitrate_kbps.is_none() {
                if let Some(it) = itag_val {
                    explicit_bitrate_kbps = match it {
                        251 => Some(160),
                        250 => Some(70),
                        249 => Some(50),
                        140 => Some(128),
                        139 => Some(48),
                        _ => None,
                    };
                }
            }

            if explicit_bitrate_kbps.is_none() {
                if path_str.contains("_320.") || path_str.contains("_320k") || path_str.contains("320kbps") {
                    explicit_bitrate_kbps = Some(320);
                } else if path_str.contains("_160.") || path_str.contains("_160k") || path_str.contains("160kbps") {
                    explicit_bitrate_kbps = Some(160);
                } else if path_str.contains("_96.") || path_str.contains("_96k") {
                    explicit_bitrate_kbps = Some(96);
                } else if path_str.contains("_48.") || path_str.contains("_48k") {
                    explicit_bitrate_kbps = Some(48);
                }
            }
        }

        let bitrate_kbps = if let Some(br) = explicit_bitrate_kbps {
            br
        } else if duration_ms > 0 && file_len > 0 {
            let calc = ((file_len * 8) / duration_ms) as u32;
            if !is_lossless && calc > 500 {
                // Safeguard against chunk-duration or raw-bits anomaly (e.g. "Opus 6814k")
                if codec_name == "Opus" { 160 } else { 128 }
            } else {
                calc
            }
        } else if file_len > 0 {
            if codec_name == "Opus" { 160 } else if codec_name == "AAC" { 130 } else { 128 }
        } else {
            if !is_lossless {
                if codec_name == "Opus" { 160 } else if codec_name == "AAC" { 130 } else { 128 }
            } else {
                (sample_rate * bit_depth * channels) / 1000
            }
        };

        let bitrate_kbps = if bitrate_kbps == 0 {
            if is_lossless { 1411 } else if codec_name == "Opus" { 160 } else { 130 }
        } else {
            bitrate_kbps
        };

        if duration_ms == 0 && file_len > 0 && bitrate_kbps > 0 {
            let calc = (file_len * 8) / (bitrate_kbps as u64);
            if calc > 10000 {
                duration_ms = calc;
            }
        }

        let decoder = if codec_params.codec == CODEC_TYPE_OPUS {
            let opus_dec = opus_decoder::OpusDecoder::new(sample_rate, channels as usize)
                .map_err(|e| format!("Failed to create Opus decoder: {e}"))?;
            DecoderBackend::Opus(Box::new(opus_dec))
        } else {
            let sym_dec = symphonia::default::get_codecs()
                .make(&codec_params, &DecoderOptions::default())
                .map_err(|e| format!("Failed to create decoder: {e}"))?;
            DecoderBackend::Symphonia(sym_dec)
        };

        let metadata = AudioMetadata {
            codec: codec_name,
            container: container_ext,
            is_lossless,
            sample_rate,
            bit_depth,
            channels,
            duration_ms,
            bitrate_kbps,
            delay_frames,
            padding_frames,
        };

        Ok(Self {
            reader,
            decoder,
            track_id,
            metadata,
            frames_skipped: 0,
            target_skip_frames: delay_frames,
            opus_buf: vec![0.0f32; 5760 * channels.max(2) as usize],
        })
    }

    /// Read and decode the next packet into interleaved 32-bit float samples with pre-skip trimming
    pub fn next_samples_f32(&mut self) -> Result<Option<Vec<f32>>, String> {
        loop {
            let packet = match self.reader.next_packet() {
                Ok(packet) => packet,
                Err(SymphoniaError::IoError(e))
                    if e.kind() == std::io::ErrorKind::UnexpectedEof =>
                {
                    return Ok(None);
                }
                Err(SymphoniaError::ResetRequired) => {
                    match &mut self.decoder {
                        DecoderBackend::Symphonia(d) => d.reset(),
                        DecoderBackend::Opus(d) => d.reset(),
                    }
                    continue;
                }
                Err(SymphoniaError::DecodeError(e)) => {
                    eprintln!("Warning: packet demux decode error: {e}");
                    continue;
                }
                Err(e) => return Err(format!("Error reading packet: {e}")),
            };

            if packet.track_id() != self.track_id {
                continue;
            }

            match &mut self.decoder {
                DecoderBackend::Opus(opus_dec) => {
                    let channels = self.metadata.channels.max(1) as usize;
                    let max_samples = 5760 * channels;
                    if self.opus_buf.len() < max_samples {
                        self.opus_buf.resize(max_samples, 0.0);
                    }
                    let dec_start = std::time::Instant::now();
                    match opus_dec.decode_float(&packet.data, &mut self.opus_buf[..max_samples], false) {
                        Ok(samples_per_channel) => {
                            let dec_time_us = dec_start.elapsed().as_micros() as u64;
                            crate::audio_metrics::AUDIO_METRICS.record_decode_time(dec_time_us);
                            let total_samples = samples_per_channel * channels;

                            // Always normalize to stereo (2 channels)
                            let mut interleaved = if channels == 1 {
                                let mut stereo = Vec::with_capacity(total_samples * 2);
                                for &s in &self.opus_buf[..total_samples] {
                                    stereo.push(s);
                                    stereo.push(s);
                                }
                                stereo
                            } else {
                                self.opus_buf[..total_samples].to_vec()
                            };

                            // Pre-skip frame trimming for true gapless playback (e.g. Opus pre-skip)
                            if self.target_skip_frames > 0 && self.frames_skipped < self.target_skip_frames {
                                let available_frames = interleaved.len() / 2;
                                let still_to_skip = (self.target_skip_frames - self.frames_skipped) as usize;

                                if available_frames <= still_to_skip {
                                    self.frames_skipped += available_frames as u32;
                                    continue; // Skip entire packet
                                } else {
                                    let skip_samples = (still_to_skip * 2).min(interleaved.len());
                                    interleaved.drain(0..skip_samples);
                                    self.frames_skipped = self.target_skip_frames;
                                }
                            }

                            crate::audio_metrics::AUDIO_METRICS.write_decoded_pcm(&interleaved);
                            return Ok(Some(interleaved));
                        }
                        Err(e) => {
                            crate::audio_metrics::AUDIO_METRICS.log("DECODE_PACKET_ERROR", &format!("Opus decode error: {e}, concealed by skipping bad frame"));
                            eprintln!("Warning: Opus decode error: {e}");
                            continue;
                        }
                    }
                }
                DecoderBackend::Symphonia(sym_dec) => {
                    let dec_start = std::time::Instant::now();
                    match sym_dec.decode(&packet) {
                        Ok(decoded) => {
                            let dec_time_us = dec_start.elapsed().as_micros() as u64;
                            crate::audio_metrics::AUDIO_METRICS.record_decode_time(dec_time_us);

                            let dec_spec = decoded.spec();
                            let actual_rate = dec_spec.rate;
                            if actual_rate > 0 && self.metadata.sample_rate != actual_rate {
                                self.metadata.sample_rate = actual_rate;
                            }

                            let mut interleaved = Vec::new();
                            match decoded {
                                AudioBufferRef::F32(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    if n_channels == 1 {
                                        for frame in 0..n_frames {
                                            let s = buf.chan(0)[frame];
                                            interleaved.push(s);
                                            interleaved.push(s);
                                        }
                                    } else if n_channels == 2 {
                                        for frame in 0..n_frames {
                                            interleaved.push(buf.chan(0)[frame]);
                                            interleaved.push(buf.chan(1)[frame]);
                                        }
                                    } else {
                                        for frame in 0..n_frames {
                                            let l = buf.chan(0)[frame] + 0.707 * buf.chan(2.min(n_channels - 1))[frame];
                                            let r = buf.chan(1)[frame] + 0.707 * buf.chan(2.min(n_channels - 1))[frame];
                                            interleaved.push(l);
                                            interleaved.push(r);
                                        }
                                    }
                                }
                                AudioBufferRef::S16(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    if n_channels == 1 {
                                        for frame in 0..n_frames {
                                            let s = buf.chan(0)[frame] as f32 / 32768.0;
                                            interleaved.push(s);
                                            interleaved.push(s);
                                        }
                                    } else if n_channels == 2 {
                                        for frame in 0..n_frames {
                                            interleaved.push(buf.chan(0)[frame] as f32 / 32768.0);
                                            interleaved.push(buf.chan(1)[frame] as f32 / 32768.0);
                                        }
                                    } else {
                                        for frame in 0..n_frames {
                                            let l = (buf.chan(0)[frame] as f32 / 32768.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame] as f32 / 32768.0);
                                            let r = (buf.chan(1)[frame] as f32 / 32768.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame] as f32 / 32768.0);
                                            interleaved.push(l);
                                            interleaved.push(r);
                                        }
                                    }
                                }
                                AudioBufferRef::S24(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    if n_channels == 1 {
                                        for frame in 0..n_frames {
                                            let s = buf.chan(0)[frame].0 as f32 / 8388608.0;
                                            interleaved.push(s);
                                            interleaved.push(s);
                                        }
                                    } else if n_channels == 2 {
                                        for frame in 0..n_frames {
                                            interleaved.push(buf.chan(0)[frame].0 as f32 / 8388608.0);
                                            interleaved.push(buf.chan(1)[frame].0 as f32 / 8388608.0);
                                        }
                                    } else {
                                        for frame in 0..n_frames {
                                            let l = (buf.chan(0)[frame].0 as f32 / 8388608.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame].0 as f32 / 8388608.0);
                                            let r = (buf.chan(1)[frame].0 as f32 / 8388608.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame].0 as f32 / 8388608.0);
                                            interleaved.push(l);
                                            interleaved.push(r);
                                        }
                                    }
                                }
                                AudioBufferRef::S32(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    if n_channels == 1 {
                                        for frame in 0..n_frames {
                                            let s = buf.chan(0)[frame] as f32 / 2147483648.0;
                                            interleaved.push(s);
                                            interleaved.push(s);
                                        }
                                    } else if n_channels == 2 {
                                        for frame in 0..n_frames {
                                            interleaved.push(buf.chan(0)[frame] as f32 / 2147483648.0);
                                            interleaved.push(buf.chan(1)[frame] as f32 / 2147483648.0);
                                        }
                                    } else {
                                        for frame in 0..n_frames {
                                            let l = (buf.chan(0)[frame] as f32 / 2147483648.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame] as f32 / 2147483648.0);
                                            let r = (buf.chan(1)[frame] as f32 / 2147483648.0) + 0.707 * (buf.chan(2.min(n_channels - 1))[frame] as f32 / 2147483648.0);
                                            interleaved.push(l);
                                            interleaved.push(r);
                                        }
                                    }
                                }
                                AudioBufferRef::U8(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    if n_channels == 1 {
                                        for frame in 0..n_frames {
                                            let s = (buf.chan(0)[frame] as f32 - 128.0) / 128.0;
                                            interleaved.push(s);
                                            interleaved.push(s);
                                        }
                                    } else if n_channels == 2 {
                                        for frame in 0..n_frames {
                                            interleaved.push((buf.chan(0)[frame] as f32 - 128.0) / 128.0);
                                            interleaved.push((buf.chan(1)[frame] as f32 - 128.0) / 128.0);
                                        }
                                    } else {
                                        for frame in 0..n_frames {
                                            let l = ((buf.chan(0)[frame] as f32 - 128.0) / 128.0) + 0.707 * ((buf.chan(2.min(n_channels - 1))[frame] as f32 - 128.0) / 128.0);
                                            let r = ((buf.chan(1)[frame] as f32 - 128.0) / 128.0) + 0.707 * ((buf.chan(2.min(n_channels - 1))[frame] as f32 - 128.0) / 128.0);
                                            interleaved.push(l);
                                            interleaved.push(r);
                                        }
                                    }
                                }
                                _ => {
                                    return Err("Unsupported audio sample buffer format".to_string());
                                }
                            }

                            // Pre-skip frame trimming for true gapless playback (always stereo = 2 ch)
                            if self.target_skip_frames > 0 && self.frames_skipped < self.target_skip_frames {
                                let ch_count = 2usize;
                                let available_frames = interleaved.len() / ch_count;
                                let still_to_skip = (self.target_skip_frames - self.frames_skipped) as usize;

                                if available_frames <= still_to_skip {
                                    self.frames_skipped += available_frames as u32;
                                    continue; // Skip entire packet
                                } else {
                                    let skip_samples = (still_to_skip * ch_count).min(interleaved.len());
                                    interleaved.drain(0..skip_samples);
                                    self.frames_skipped = self.target_skip_frames;
                                }
                            }

                            crate::audio_metrics::AUDIO_METRICS.write_decoded_pcm(&interleaved);
                            return Ok(Some(interleaved));
                        }
                        Err(SymphoniaError::DecodeError(e)) => {
                            eprintln!("Warning: decode error: {e}");
                            continue;
                        }
                        Err(SymphoniaError::ResetRequired) => {
                            sym_dec.reset();
                            continue;
                        }
                        Err(e) => {
                            eprintln!("Warning: packet decode error concealed: {e}");
                            continue;
                        }
                    }
                }
            }
        }
    }

    /// Read raw PCM bytes decoded bit-perfectly (native integer format)
    pub fn next_raw_pcm_bytes(&mut self) -> Result<Option<Vec<u8>>, String> {
        loop {
            let packet = match self.reader.next_packet() {
                Ok(packet) => packet,
                Err(SymphoniaError::IoError(e))
                    if e.kind() == std::io::ErrorKind::UnexpectedEof =>
                {
                    return Ok(None);
                }
                Err(SymphoniaError::ResetRequired) => {
                    match &mut self.decoder {
                        DecoderBackend::Symphonia(d) => d.reset(),
                        DecoderBackend::Opus(d) => d.reset(),
                    }
                    continue;
                }
                Err(SymphoniaError::DecodeError(e)) => {
                    eprintln!("Warning: packet demux decode error: {e}");
                    continue;
                }
                Err(e) => return Err(format!("Error reading packet: {e}")),
            };

            if packet.track_id() != self.track_id {
                continue;
            }

            match &mut self.decoder {
                DecoderBackend::Opus(opus_dec) => {
                    let channels = self.metadata.channels.max(1) as usize;
                    let mut pcm_i16 = vec![0i16; 5760 * channels];
                    match opus_dec.decode(&packet.data, &mut pcm_i16, false) {
                        Ok(samples_per_channel) => {
                            let total_samples = samples_per_channel * channels;
                            let mut bytes = Vec::with_capacity(total_samples * 2);
                            for sample in &pcm_i16[..total_samples] {
                                bytes.extend_from_slice(&sample.to_le_bytes());
                            }
                            return Ok(Some(bytes));
                        }
                        Err(e) => {
                            eprintln!("Opus raw decode warning: {e}");
                            continue;
                        }
                    }
                }
                DecoderBackend::Symphonia(sym_dec) => {
                    match sym_dec.decode(&packet) {
                        Ok(decoded) => {
                            let mut bytes = Vec::new();
                            match decoded {
                                AudioBufferRef::S16(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    for frame in 0..n_frames {
                                        for ch in 0..n_channels {
                                            bytes.extend_from_slice(&buf.chan(ch)[frame].to_le_bytes());
                                        }
                                    }
                                }
                                AudioBufferRef::S24(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    for frame in 0..n_frames {
                                        for ch in 0..n_channels {
                                            let val = buf.chan(ch)[frame].0;
                                            let b = val.to_le_bytes();
                                            bytes.push(b[0]);
                                            bytes.push(b[1]);
                                            bytes.push(b[2]);
                                        }
                                    }
                                }
                                AudioBufferRef::S32(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    for frame in 0..n_frames {
                                        for ch in 0..n_channels {
                                            bytes.extend_from_slice(&buf.chan(ch)[frame].to_le_bytes());
                                        }
                                    }
                                }
                                AudioBufferRef::F32(buf) => {
                                    let n_frames = buf.frames();
                                    let n_channels = buf.spec().channels.count();
                                    for frame in 0..n_frames {
                                        for ch in 0..n_channels {
                                            bytes.extend_from_slice(&buf.chan(ch)[frame].to_le_bytes());
                                        }
                                    }
                                }
                                _ => return Err("Format not supported for bit-perfect byte dump".into()),
                            }
                            return Ok(Some(bytes));
                        }
                        Err(SymphoniaError::DecodeError(e)) => {
                            eprintln!("Warning: raw decode error: {e}");
                            continue;
                        }
                        Err(SymphoniaError::ResetRequired) => {
                            sym_dec.reset();
                            continue;
                        }
                        Err(e) => {
                            eprintln!("Warning: packet raw decode error concealed: {e}");
                            continue;
                        }
                    }
                }
            }
        }
    }

    pub fn seek_ms(&mut self, position_ms: u64) -> Result<(), String> {
        let time = symphonia::core::units::Time::from(position_ms as f64 / 1000.0);
        self.reader
            .seek(SeekMode::Coarse, SeekTo::Time { time, track_id: Some(self.track_id) })
            .map_err(|e| format!("Seek failed: {e}"))?;
        match &mut self.decoder {
            DecoderBackend::Symphonia(d) => d.reset(),
            DecoderBackend::Opus(d) => d.reset(),
        }
        Ok(())
    }

    pub fn current_sample_rate(&self) -> u32 {
        self.metadata.sample_rate
    }
}
