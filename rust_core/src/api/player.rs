use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use lazy_static::lazy_static;
use parking_lot::Mutex;

static PLAYBACK_EPOCH: AtomicU64 = AtomicU64::new(0);
static PLAY_LOAD_MUTEX: Mutex<()> = Mutex::new(());
use crate::output_win::{AudioOutput, AudioOutputDeviceInfo, list_output_devices};
use crate::pipeline::{AudioPipeline, PlaybackState};
use crate::crash_handler::{catch_ffi, catch_ffi_val};
pub use crate::signal_path::SignalPathInfo;
pub use crate::output_win::AudioOutputDeviceInfo as AudioDeviceItem;

#[derive(Debug, Clone)]
pub struct TrackMetadata {
    pub codec: String,
    pub sample_rate: u32,
    pub bit_depth: u32,
    pub channels: u32,
    pub duration_ms: u64,
    pub bitrate_kbps: u32,
}

struct EngineContext {
    pipeline: Arc<AudioPipeline>,
    output: Mutex<Option<AudioOutput>>,
    selected_device_id: Mutex<String>,
    pending_next_track_device_id: Mutex<Option<String>>,
}

lazy_static! {
    static ref ENGINE: EngineContext = {
        let pipeline = Arc::new(AudioPipeline::new());
        EngineContext {
            pipeline,
            output: Mutex::new(None),
            selected_device_id: Mutex::new("default".to_string()),
            pending_next_track_device_id: Mutex::new(None),
        }
    };
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_audio_output_devices() -> Vec<AudioOutputDeviceInfo> {
    catch_ffi_val("list_audio_output_devices", Vec::new(), || {
        let sel = ENGINE.selected_device_id.lock().clone();
        let active_name = ENGINE
            .output
            .lock()
            .as_ref()
            .map(|o| o.device_name.clone());
        list_output_devices(Some(&sel), active_name.as_deref())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_selected_audio_output_device_id() -> String {
    catch_ffi_val("get_selected_audio_output_device_id", "default".to_string(), || {
        ENGINE.selected_device_id.lock().clone()
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_pending_audio_output_device_id() -> String {
    catch_ffi_val("get_pending_audio_output_device_id", String::new(), || {
        ENGINE
            .pending_next_track_device_id
            .lock()
            .clone()
            .unwrap_or_default()
    })
}

pub fn set_audio_output_device(device_id: String, switch_immediately: bool) -> Result<String, String> {
    catch_ffi("set_audio_output_device", || {
        let normalized = if device_id.trim().is_empty() {
            "default".to_string()
        } else {
            device_id.trim().to_string()
        };

        if !switch_immediately {
            // Queue device switch to take effect cleanly on the next song transition!
            *ENGINE.pending_next_track_device_id.lock() = Some(normalized.clone());
            crate::playback_logger::log_playback(
                "AUDIO_DEVICE_QUEUED_NEXT_TRACK",
                &format!("pending_device_id='{normalized}'"),
            );
            return Ok(format!("Queued for next song: {normalized}"));
        }

        // Immediate seamless live hot-swap while preserving AudioPipeline ring buffer & position
        *ENGINE.pending_next_track_device_id.lock() = None;
        *ENGINE.selected_device_id.lock() = normalized.clone();

        let mut out_guard = ENGINE.output.lock();
        if let Some(existing) = out_guard.as_ref() {
            let src_rate = ENGINE.pipeline.signal_path.lock().source_sample_rate;
            let sample_rate = if src_rate > 0 { src_rate } else { existing.sample_rate };
            let channels = existing.channels;
            let bit_perfect = ENGINE.pipeline.requested_bit_perfect.load(Ordering::Relaxed);
            let old_device = existing.device_name.clone();

            *out_guard = None; // Drop old stream cleanly
            match AudioOutput::start_with_device(
                ENGINE.pipeline.clone(),
                sample_rate,
                channels,
                bit_perfect,
                Some(&normalized),
            ) {
                Ok(new_out) => {
                    let new_name = new_out.device_name.clone();
                    crate::playback_logger::log_playback(
                        "AUDIO_DEVICE_LIVE_SWITCH",
                        &format!("Switched live from '{old_device}' to '{new_name}' (id='{normalized}')"),
                    );
                    *out_guard = Some(new_out);
                    return Ok(new_name);
                }
                Err(e) => {
                    crate::playback_logger::log_playback(
                        "AUDIO_DEVICE_LIVE_SWITCH_ERROR",
                        &format!("Failed switching to '{normalized}': {e}"),
                    );
                    // Recover back to system default so playback does not go silent
                    if let Ok(fallback) = AudioOutput::start_with_device(
                        ENGINE.pipeline.clone(),
                        sample_rate,
                        channels,
                        false,
                        None,
                    ) {
                        *out_guard = Some(fallback);
                    }
                    return Err(e);
                }
            }
        }

        Ok(normalized)
    })
}

pub fn check_audio_device_health() {
    let selected_id = ENGINE.selected_device_id.lock().clone();
    let mut out_guard = ENGINE.output.lock();
    if let Some(ref out) = *out_guard {
        if out.is_invalidated_or_device_changed() {
            let state = ENGINE.pipeline.state.lock().clone();
            if state == PlaybackState::Playing || state == PlaybackState::Prebuffering {
                let src_rate = ENGINE.pipeline.signal_path.lock().source_sample_rate;
                let sample_rate = if src_rate > 0 { src_rate } else { out.sample_rate };
                let channels = out.channels;
                let bit_perfect = ENGINE.pipeline.requested_bit_perfect.load(Ordering::Relaxed);
                let old_device = out.device_name.clone();

                *out_guard = None; // Drop invalid stream

                match AudioOutput::start_with_device(
                    ENGINE.pipeline.clone(),
                    sample_rate,
                    channels,
                    bit_perfect,
                    Some(&selected_id),
                ) {
                    Ok(new_out) => {
                        crate::playback_logger::log_playback(
                            "AUDIO_DEVICE_AUTO_SWITCH",
                            &format!("Switched endpoint from '{}' to '{}'", old_device, new_out.device_name)
                        );
                        *out_guard = Some(new_out);
                    }
                    Err(e) => {
                        crate::playback_logger::log_playback(
                            "AUDIO_DEVICE_SWITCH_ERROR",
                            &format!("Auto-switch error: {e}")
                        );
                    }
                }
            }
        }
    }
}

pub fn play_track(path: String, bit_perfect: bool) -> Result<TrackMetadata, String> {
    catch_ffi("play_track", || {
        let my_epoch = PLAYBACK_EPOCH.fetch_add(1, Ordering::SeqCst) + 1;
        // Silence active playback & abort any in-flight superseded HTTP probe immediately
        ENGINE.pipeline.pause();
        ENGINE.pipeline.cancel_active_source();

        let _load_guard = PLAY_LOAD_MUTEX.lock();
        if PLAYBACK_EPOCH.load(Ordering::SeqCst) != my_epoch {
            return Err("Cancelled by newer track selection".to_string());
        }

        crate::playback_logger::log_playback(
            "ENGINE_PLAY_TRACK_REQUEST",
            &format!("path={}, bit_perfect={}", crate::playback_logger::sanitize_url(&path), bit_perfect)
        );

        let pipeline = &ENGINE.pipeline;
        // Prepare decoder & clear ring buffer WITHOUT starting AudioDecodeWorker yet so zero
        // samples are decoded/resampled at a stale output_sample_rate before AudioOutput opens!
        let meta = match pipeline.load_file_prepared(&path, bit_perfect) {
            Ok(m) => {
                crate::playback_logger::log_playback(
                    "ENGINE_LOAD_FILE_SUCCESS",
                    &format!("codec={}, container={}, sample_rate={}Hz, channels={}, bit_depth={}", m.codec, m.container, m.sample_rate, m.channels, m.bit_depth)
                );
                m
            }
            Err(e) => {
                crate::playback_logger::log_playback(
                    "ENGINE_LOAD_FILE_ERROR",
                    &format!("path={}, error='{}'", crate::playback_logger::sanitize_url(&path), e)
                );
                return Err(e);
            }
        };

        if PLAYBACK_EPOCH.load(Ordering::SeqCst) != my_epoch {
            pipeline.stop();
            return Err("Cancelled by newer track selection".to_string());
        }

        // Promote any pending between-songs audio output device switch before starting the new track
        let mut device_switched_between_tracks = false;
        if let Some(pending_dev) = ENGINE.pending_next_track_device_id.lock().take() {
            *ENGINE.selected_device_id.lock() = pending_dev;
            device_switched_between_tracks = true;
        }
        let target_device_id = ENGINE.selected_device_id.lock().clone();

        // Start or reuse audio output device.
        // In Shared Mode (non-bit-perfect), keep reusing the already-open OS mixer stream across
        // 44.1kHz <-> 48kHz track switches instead of tearing down & re-opening hardware on every
        // song (Rubato resamples transparently to the active device rate, eliminating 100-400ms
        // clock re-sync stalls and slow-mo startup glitches!).
        let want_bit_perfect = bit_perfect && meta.is_lossless;
        let mut out_guard = ENGINE.output.lock();
        let need_new_stream = match out_guard.as_ref() {
            None => true,
            Some(existing) => {
                let rate_requires_reopen = (want_bit_perfect || existing.is_bit_perfect)
                    && existing.sample_rate != meta.sample_rate;
                device_switched_between_tracks
                    || existing.device_id != target_device_id
                    || existing.is_invalidated_or_device_changed()
                    || rate_requires_reopen
                    || existing.channels != meta.channels
                    || existing.is_bit_perfect != want_bit_perfect
            }
        };

        if need_new_stream {
            *out_guard = None; // Drop previous stream only when strictly necessary
            let output = match AudioOutput::start_with_device(
                pipeline.clone(),
                meta.sample_rate,
                meta.channels,
                want_bit_perfect,
                Some(&target_device_id),
            ) {
                Ok(out) => {
                    crate::playback_logger::log_playback(
                        "ENGINE_OUTPUT_START_SUCCESS",
                        &format!("sample_rate={}Hz, channels={}, bit_perfect={}", meta.sample_rate, meta.channels, bit_perfect)
                    );
                    out
                }
                Err(e) => {
                    crate::playback_logger::log_playback(
                        "ENGINE_OUTPUT_START_ERROR",
                        &format!("error='{}'", e)
                    );
                    return Err(e);
                }
            };
            *out_guard = Some(output);
        } else if let Some(existing) = out_guard.as_ref() {
            crate::playback_logger::log_playback(
                "ENGINE_OUTPUT_STREAM_REUSED",
                &format!("sample_rate={}Hz, channels={}, device={}", existing.sample_rate, existing.channels, existing.device_name)
            );
            pipeline.set_output_format(
                existing.sample_rate,
                existing.channels,
                existing.is_bit_perfect,
                &existing.device_name,
            );
        }

        // Output sample rate is now locked in; start background decode worker & begin playback
        pipeline.start_decoding();
        pipeline.play();
        crate::playback_logger::log_playback("ENGINE_PLAYBACK_STARTED", "state=playing");

        Ok(TrackMetadata {
            codec: meta.codec,
            sample_rate: meta.sample_rate,
            bit_depth: meta.bit_depth,
            channels: meta.channels,
            duration_ms: meta.duration_ms,
            bitrate_kbps: meta.bitrate_kbps,
        })
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn log_playback_event(step: String, details: String) {
    catch_ffi_val("log_playback_event", (), || {
        crate::playback_logger::log_playback(&step, &details);
    });
}

#[flutter_rust_bridge::frb(sync)]
pub fn pause_track() -> Result<(), String> {
    catch_ffi("pause_track", || {
        ENGINE.pipeline.pause();
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn resume_track() -> Result<(), String> {
    catch_ffi("resume_track", || {
        ENGINE.pipeline.play();
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn stop_track() -> Result<(), String> {
    catch_ffi("stop_track", || {
        PLAYBACK_EPOCH.fetch_add(1, Ordering::SeqCst);
        ENGINE.pipeline.stop();
        let mut out_guard = ENGINE.output.lock();
        *out_guard = None;
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn seek_track(position_ms: u64) -> Result<(), String> {
    catch_ffi("seek_track", || {
        ENGINE.pipeline.seek(position_ms)
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_audio_volume(volume: f64) -> Result<(), String> {
    catch_ffi("set_audio_volume", || {
        ENGINE.pipeline.set_volume(volume as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_playback_position_ms() -> u64 {
    catch_ffi_val("get_playback_position_ms", 0, || {
        ENGINE.pipeline.position_ms.load(std::sync::atomic::Ordering::Relaxed)
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_playback_state_string() -> String {
    catch_ffi_val("get_playback_state_string", "stopped".to_string(), || {
        let is_prebuf = ENGINE.pipeline.is_prebuffering.load(std::sync::atomic::Ordering::Relaxed);
        let state = ENGINE.pipeline.state.lock().clone();
        if state == PlaybackState::Completed {
            "completed".to_string()
        } else if state == PlaybackState::StreamError {
            "stream_error".to_string()
        } else if is_prebuf && state != PlaybackState::Stopped && state != PlaybackState::Paused {
            "buffering".to_string()
        } else {
            match state {
                PlaybackState::Playing => "playing".to_string(),
                PlaybackState::Prebuffering => "buffering".to_string(),
                PlaybackState::Paused => "paused".to_string(),
                PlaybackState::Stopped => "stopped".to_string(),
                PlaybackState::Completed => "completed".to_string(),
                PlaybackState::StreamError => "stream_error".to_string(),
            }
        }
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_signal_path_info() -> SignalPathInfo {
    catch_ffi_val("get_signal_path_info", SignalPathInfo::default(), || {
        ENGINE.pipeline.signal_path.lock().clone()
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_eq_gains(gains: Vec<f64>) -> Result<(), String> {
    catch_ffi("set_eq_gains", || {
        if gains.len() >= 7 {
            let mut g = [0.0f32; 7];
            for i in 0..7 {
                g[i] = gains[i] as f32;
            }
            ENGINE.pipeline.set_eq_gains(g);
        }
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_loudness_normalization(enabled: bool, target_lufs: f64) -> Result<(), String> {
    catch_ffi("set_loudness_normalization", || {
        let gain = if enabled {
            let diff = (target_lufs - (-14.0)) as f32;
            10.0_f32.powf(diff / 20.0)
        } else {
            1.0
        };
        ENGINE.pipeline.set_loudness_gain(gain);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_spatial_audio(enabled: bool) -> Result<(), String> {
    catch_ffi("set_spatial_audio", || {
        ENGINE.pipeline.set_spatial_audio(enabled);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_spatial_audio_profile(
    enabled: bool,
    mode: String,
    strength_percent: f64,
    room_size_percent: f64,
) -> Result<(), String> {
    catch_ffi("set_spatial_audio_profile", || {
        ENGINE.pipeline.set_spatial_audio_profile(
            enabled,
            &mode,
            strength_percent as f32,
            room_size_percent as f32,
        );
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_8d_audio(enabled: bool, speed_hz: f64) -> Result<(), String> {
    catch_ffi("set_8d_audio", || {
        ENGINE.pipeline.set_8d_audio(enabled, speed_hz as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_output_precision_16bit(is_16bit: bool) -> Result<(), String> {
    catch_ffi("set_output_precision_16bit", || {
        let prev = ENGINE.pipeline.output_precision_16bit.load(Ordering::Relaxed);
        ENGINE.pipeline.set_output_precision_16bit(is_16bit);
        if prev != is_16bit {
            // Reopen active shared output stream seamlessly so hardware encoding matches 16-bit vs 32-bit immediately
            let selected_id = ENGINE.selected_device_id.lock().clone();
            let mut out_guard = ENGINE.output.lock();
            if let Some(existing) = out_guard.as_ref() {
                if !existing.is_bit_perfect {
                    let sr = existing.sample_rate;
                    let ch = existing.channels;
                    *out_guard = None;
                    if let Ok(new_out) = AudioOutput::start_with_device(
                        ENGINE.pipeline.clone(),
                        sr,
                        ch,
                        false,
                        Some(&selected_id),
                    ) {
                        *out_guard = Some(new_out);
                    }
                }
            }
        }
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_volume_boost_db(boost_db: f64) -> Result<(), String> {
    catch_ffi("set_volume_boost_db", || {
        ENGINE.pipeline.set_volume_boost_db(boost_db as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_reverb(enabled: bool, room_size: f64, damping: f64, wet_mix: f64) -> Result<(), String> {
    catch_ffi("set_reverb", || {
        ENGINE.pipeline.set_reverb(enabled, room_size as f32, damping as f32, wet_mix as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_karaoke_mode(enabled: bool, strength: f64) -> Result<(), String> {
    catch_ffi("set_karaoke_mode", || {
        ENGINE.pipeline.set_karaoke_mode(enabled, strength as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_playback_speed(speed: f64) -> Result<(), String> {
    catch_ffi("set_playback_speed", || {
        ENGINE.pipeline.set_playback_speed(speed as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_automix_filter(mode: u32, intensity: f64) -> Result<(), String> {
    catch_ffi("set_automix_filter", || {
        ENGINE.pipeline.set_automix_filter(mode.min(3) as u8, intensity as f32);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_auto_eq_bands(
    enabled: bool,
    preamp_db: f64,
    freqs: Vec<f64>,
    gains: Vec<f64>,
    qs: Vec<f64>,
    filter_types: Vec<u32>,
) -> Result<(), String> {
    catch_ffi("set_auto_eq_bands", || {
        let count = freqs.len().min(gains.len()).min(qs.len()).min(filter_types.len());
        let mut specs = Vec::with_capacity(count);
        for i in 0..count {
            specs.push(crate::dsp::CustomParametricEqBandSpec {
                freq_hz: freqs[i] as f32,
                gain_db: gains[i] as f32,
                q: qs[i] as f32,
                filter_type: filter_types[i].min(5) as u8,
            });
        }
        ENGINE.pipeline.set_auto_eq_bands(enabled, preamp_db as f32, specs);
        Ok(())
    })
}

/// Decodes up to `max_seconds` of 20ms RMS energy envelopes from an audio file or HTTP URL.
fn extract_rms_envelope_20ms(url_or_path: &str, max_seconds: f32) -> Result<Vec<f32>, String> {
    let mut dec = crate::decoder::AudioDecoder::new(url_or_path)?;
    let sr = dec.metadata.sample_rate.max(8000) as usize;
    let ch = (dec.metadata.channels.max(1) as usize).min(8);
    let frame_samples = ((sr * 20) / 1000).max(160) * ch;
    let max_frames = (max_seconds * 50.0) as usize;
    let mut env = Vec::with_capacity(max_frames);
    let mut accum_sq = 0.0f64;
    let mut accum_n = 0usize;

    while env.len() < max_frames {
        match dec.next_samples_f32()? {
            Some(samples) => {
                for &s in &samples {
                    accum_sq += (s as f64) * (s as f64);
                    accum_n += 1;
                    if accum_n >= frame_samples {
                        env.push((accum_sq / accum_n as f64).sqrt() as f32);
                        accum_sq = 0.0;
                        accum_n = 0;
                        if env.len() >= max_frames {
                            break;
                        }
                    }
                }
            }
            None => break,
        }
    }
    Ok(env)
}

/// Computes acoustic time alignment offset (ms) between the active music audio stream and a
/// music video's audio stream using 20ms onset+RMS cross-correlation.
/// Returns `Ok(offset_ms)` where `video_pos = audio_pos + offset_ms`, or `Err` if low confidence.
pub fn compute_av_sync_offset_ms(audio_url: String, video_audio_url: String) -> Result<i64, String> {
    catch_ffi("compute_av_sync_offset_ms", || {
        let a_env = extract_rms_envelope_20ms(&audio_url, 55.0)?;
        let v_env = extract_rms_envelope_20ms(&video_audio_url, 115.0)?;
        let (offset_ms, confidence) = crate::dsp::align_envelopes_offset_ms(&a_env, &v_env, 20, 3500);
        if confidence >= 0.40 {
            Ok(offset_ms)
        } else {
            Err(format!("Low alignment confidence ({confidence:.2})"))
        }
    })
}

pub use crate::audio_metrics::AudioMetricsSnapshot;

#[flutter_rust_bridge::frb(sync)]
pub fn get_audio_metrics() -> AudioMetricsSnapshot {
    catch_ffi_val("get_audio_metrics", crate::audio_metrics::AUDIO_METRICS.get_snapshot(), || {
        crate::audio_metrics::AUDIO_METRICS.get_snapshot()
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_pcm_dump_enabled(enabled: bool) -> Result<String, String> {
    catch_ffi("set_pcm_dump_enabled", || {
        crate::audio_metrics::AUDIO_METRICS.set_pcm_dump(enabled)
    })
}
