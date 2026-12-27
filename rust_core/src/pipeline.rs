use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU32, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::Duration;
use parking_lot::Mutex;
use crate::decoder::{AudioDecoder, AudioMetadata};
use crate::dsp::{
    AlgorithmicReverb, AutomixFilter, CustomParametricEq, CustomParametricEqBandSpec,
    EightDAudioProcessor, KaraokeVocalRemover, ParametricEq7Band, RubatoResampler,
    SpatialAudioVirtualizer, SpatialProfile, StereoTimeStretcher, TpdfDither, TruePeakLimiter,
};
use crate::signal_path::SignalPathInfo;

/// Maximum ring buffer capacity (approx 16.0 seconds of 48 kHz stereo audio = 1,536,000 samples)
/// Prevents mid-song network hiccups during long listening sessions while keeping RAM low (~6 MB).
pub const RING_BUFFER_CAPACITY_SAMPLES: usize = 1_536_000;
/// Expanded ring buffer capacity when Studio AI Karaoke (UVR MDX-Net 5.92s window) is active (~16s)
pub const KARAOKE_RING_BUFFER_CAPACITY_SAMPLES: usize = 1_536_000;
/// Initial prebuffer threshold before playback begins (~250ms = 24,000 samples for snappy startup)
pub const INITIAL_PREBUFFER_TARGET_SAMPLES: usize = 48_000;
/// Rebuffer threshold when recovering from an underrun during playback (~0.5s = 48,000 samples for instant recovery)
pub const REBUFFER_TARGET_SAMPLES: usize = 48_000;
/// Backward-compatible alias
pub const PREBUFFER_TARGET_SAMPLES: usize = INITIAL_PREBUFFER_TARGET_SAMPLES;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PlaybackState {
    Stopped,
    Prebuffering,
    Playing,
    Paused,
    Completed,
    StreamError,
}

pub struct AudioPipeline {
    decoder: Arc<Mutex<Option<AudioDecoder>>>,
    pub state: Arc<Mutex<PlaybackState>>,
    pub position_ms: Arc<AtomicU64>,
    pub bit_perfect: AtomicBool,
    pub requested_bit_perfect: AtomicBool,
    pub volume: Mutex<f32>,
    pub signal_path: Mutex<SignalPathInfo>,
    pub eq: Mutex<ParametricEq7Band>,
    pub eq_headroom_gain: Mutex<f32>,
    pub auto_eq: Mutex<CustomParametricEq>,
    pub reverb: Mutex<AlgorithmicReverb>,
    pub reverb_enabled: AtomicBool,
    pub karaoke: Mutex<KaraokeVocalRemover>,
    pub karaoke_enabled: Arc<AtomicBool>,
    pub karaoke_strength_bits: Arc<AtomicU32>,
    vocal_ring_buffer: Arc<Mutex<VecDeque<f32>>>,
    ring_drained_total: Arc<AtomicU64>,
    karaoke_ai_aligned: Arc<AtomicBool>,
    pub spatial_virtualizer: Mutex<SpatialAudioVirtualizer>,
    pub spatial_audio_enabled: AtomicBool,
    pub eight_d_processor: Mutex<EightDAudioProcessor>,
    pub eight_d_audio_enabled: AtomicBool,
    pub output_precision_16bit: AtomicBool,
    pub limiter: Mutex<TruePeakLimiter>,
    pub dither: Mutex<TpdfDither>,
    pub resampler: Mutex<Option<RubatoResampler>>,
    pub loudness_gain: Mutex<f32>,
    pub volume_boost_gain: Mutex<f32>,
    pub playback_speed_bits: Arc<AtomicU32>,
    pub automix_filter: Mutex<AutomixFilter>,
    pub automix_filter_active: AtomicBool,

    // Decoupled lock-free/bounded ring buffer and background thread control
    ring_buffer: Arc<Mutex<VecDeque<f32>>>,
    decode_thread_stop: Arc<AtomicBool>,
    active_source_cancel: Mutex<Option<Arc<AtomicBool>>>,
    seek_requested: Arc<AtomicU64>,
    pub is_prebuffering: Arc<AtomicBool>,
    pub is_rebuffering: Arc<AtomicBool>,
    eof_reached: Arc<AtomicBool>,
    stream_error: Arc<AtomicBool>,
    decode_worker_handle: Mutex<Option<JoinHandle<()>>>,
    sample_rate: AtomicU32,
    channels: AtomicU32,
    pub output_sample_rate: Arc<AtomicU32>,
    total_frames_played: Arc<AtomicU64>,
    base_seek_ms: Arc<AtomicU64>,
    fade_in_remaining: Arc<AtomicU32>,
}

impl AudioPipeline {
    pub fn new() -> Self {
        Self {
            decoder: Arc::new(Mutex::new(None)),
            state: Arc::new(Mutex::new(PlaybackState::Stopped)),
            position_ms: Arc::new(AtomicU64::new(0)),
            bit_perfect: AtomicBool::new(true),
            requested_bit_perfect: AtomicBool::new(true),
            volume: Mutex::new(1.0),
            signal_path: Mutex::new(SignalPathInfo::default()),
            eq: Mutex::new(ParametricEq7Band::new(48000, 2)),
            eq_headroom_gain: Mutex::new(1.0),
            auto_eq: Mutex::new(CustomParametricEq::new(48000, 2)),
            reverb: Mutex::new(AlgorithmicReverb::new(48000, 0.5, 0.4, 0.0)),
            reverb_enabled: AtomicBool::new(false),
            karaoke: Mutex::new(KaraokeVocalRemover::new(48000)),
            karaoke_enabled: Arc::new(AtomicBool::new(false)),
            karaoke_strength_bits: Arc::new(AtomicU32::new(0.96_f32.to_bits())),
            vocal_ring_buffer: Arc::new(Mutex::new(VecDeque::new())),
            ring_drained_total: Arc::new(AtomicU64::new(0)),
            karaoke_ai_aligned: Arc::new(AtomicBool::new(false)),
            spatial_virtualizer: Mutex::new(SpatialAudioVirtualizer::new(48000, 2)),
            spatial_audio_enabled: AtomicBool::new(false),
            eight_d_processor: Mutex::new(EightDAudioProcessor::new(48000, 2)),
            eight_d_audio_enabled: AtomicBool::new(false),
            output_precision_16bit: AtomicBool::new(false),
            limiter: Mutex::new(TruePeakLimiter::default_threshold()),
            dither: Mutex::new(TpdfDither::new()),
            resampler: Mutex::new(None),
            loudness_gain: Mutex::new(1.0),
            volume_boost_gain: Mutex::new(1.0),
            playback_speed_bits: Arc::new(AtomicU32::new(1.0_f32.to_bits())),
            automix_filter: Mutex::new(AutomixFilter::new(48000)),
            automix_filter_active: AtomicBool::new(false),

            ring_buffer: Arc::new(Mutex::new(VecDeque::with_capacity(65_536))),
            decode_thread_stop: Arc::new(AtomicBool::new(false)),
            active_source_cancel: Mutex::new(None),
            seek_requested: Arc::new(AtomicU64::new(0)),
            is_prebuffering: Arc::new(AtomicBool::new(false)),
            is_rebuffering: Arc::new(AtomicBool::new(false)),
            eof_reached: Arc::new(AtomicBool::new(false)),
            stream_error: Arc::new(AtomicBool::new(false)),
            decode_worker_handle: Mutex::new(None),
            sample_rate: AtomicU32::new(48000),
            channels: AtomicU32::new(2),
            output_sample_rate: Arc::new(AtomicU32::new(48000)),
            total_frames_played: Arc::new(AtomicU64::new(0)),
            base_seek_ms: Arc::new(AtomicU64::new(0)),
            fade_in_remaining: Arc::new(AtomicU32::new(0)),
        }
    }

    /// Immediately signals any active HTTP stream probe/fetch to cancel without waiting for locks.
    pub fn cancel_active_source(&self) {
        if let Some(ref cancel) = *self.active_source_cancel.lock() {
            cancel.store(true, Ordering::SeqCst);
        }
    }

    /// Loads and probes the audio file/stream and spawns the background decode worker immediately.
    /// Prefer `load_file_prepared` + `set_output_format` + `start_decoding` when opening a new
    /// hardware audio output so no packets are ever decoded/buffered at a stale output sample rate.
    pub fn load_file(&self, path: &str, bit_perfect: bool) -> Result<AudioMetadata, String> {
        let meta = self.load_file_prepared(path, bit_perfect)?;
        self.start_decoding();
        Ok(meta)
    }

    /// Loads and probes the audio file/stream, resets DSP and ring buffer, and enters Prebuffering
    /// WITHOUT spawning `AudioDecodeWorker` yet. Call `set_output_format(...)` and then
    /// `start_decoding()` so every decoded sample from frame 0 matches the active hardware clock.
    pub fn load_file_prepared(&self, path: &str, bit_perfect: bool) -> Result<AudioMetadata, String> {
        // Stop any running decode worker thread and drop the previous track's decoder/HTTP source
        // cleanly before creating a brand-new per-track cancellation token.
        self.stop_worker();

        let source_cancel = Arc::new(AtomicBool::new(false));
        *self.active_source_cancel.lock() = Some(source_cancel.clone());

        let decoder = AudioDecoder::new_with_cancel(path, Some(source_cancel))?;
        let meta = decoder.metadata.clone();

        self.sample_rate.store(meta.sample_rate, Ordering::SeqCst);
        self.channels.store(meta.channels, Ordering::SeqCst);

        // Honesty Policy: Lossy tracks (Opus, AAC, MP3) can NEVER be bit-perfect,
        // and any active DSP stage (EQ, AutoEQ, Karaoke, Reverb, Spatial, 8D, Volume Boost, Attenuation)
        // keeps bit_perfect off across track transitions so DSP stays active!
        let has_active_dsp = self.eq.lock().is_active()
            || self.auto_eq.lock().is_active()
            || self.karaoke_enabled.load(Ordering::Relaxed)
            || self.reverb_enabled.load(Ordering::Relaxed)
            || self.spatial_audio_enabled.load(Ordering::Relaxed)
            || self.eight_d_audio_enabled.load(Ordering::Relaxed)
            || (*self.volume.lock() - 1.0).abs() > 0.001
            || (*self.volume_boost_gain.lock() - 1.0).abs() > 0.001;
        let can_be_bit_perfect = bit_perfect && meta.is_lossless && !has_active_dsp;
        self.requested_bit_perfect.store(can_be_bit_perfect, Ordering::SeqCst);
        self.bit_perfect.store(can_be_bit_perfect, Ordering::SeqCst);

        crate::audio_metrics::AUDIO_METRICS.set_chosen_stream(
            0,
            &meta.codec,
            meta.bitrate_kbps,
            meta.sample_rate,
            meta.channels,
        );

        // Update EQ, AutoEQ, Reverb, Karaoke, Spatial Virtualizer, and 8D Audio sample rate and channels
        self.eq.lock().update_rate(meta.sample_rate, meta.channels as usize);
        self.auto_eq.lock().update_rate(meta.sample_rate, meta.channels as usize);
        self.reverb.lock().update_rate(meta.sample_rate);
        self.karaoke.lock().update_rate(meta.sample_rate);
        self.spatial_virtualizer.lock().update_rate(meta.sample_rate, meta.channels as usize);
        self.eight_d_processor.lock().update_rate(meta.sample_rate, meta.channels as usize);

        let is_16bit = self.output_precision_16bit.load(Ordering::Relaxed);
        let stages = if can_be_bit_perfect {
            vec!["Bit-perfect Direct Stream (All DSP bypassed)".to_string()]
        } else {
            let mut s = if is_16bit {
                vec!["16-bit PCM Output (TPDF Dithered)".to_string()]
            } else {
                vec!["32-bit Float Internal Precision".to_string()]
            };
            if self.eq.lock().is_active() {
                s.push("7-Band Parametric EQ".to_string());
            }
            if self.auto_eq.lock().is_active() {
                s.push("Headphone AutoEQ Parametric Correction".to_string());
            }
            if self.karaoke_enabled.load(Ordering::Relaxed) {
                let stage_label = if crate::karaoke_ai::KARAOKE_AI.is_ready() {
                    "Studio AI Karaoke (UVR MDX-Net Karaoke 2)"
                } else {
                    "Studio AI Karaoke (Preparing Neural Model)"
                };
                s.push(stage_label.to_string());
            }
            if self.reverb_enabled.load(Ordering::Relaxed) {
                s.push("Stereo Studio Reverb".to_string());
            }
            if self.spatial_audio_enabled.load(Ordering::Relaxed) {
                let profile_name = self.spatial_virtualizer.lock().profile().display_name();
                s.push(format!("Spatial Audio ({})", profile_name));
            }
            if self.eight_d_audio_enabled.load(Ordering::Relaxed) {
                s.push("8D Orbital Binaural Panning (360° Head Rotation)".to_string());
            }
            if (*self.volume.lock() - 1.0).abs() > 0.001 {
                s.push("Software Volume Attenuation".to_string());
            }
            if (*self.volume_boost_gain.lock() - 1.0).abs() > 0.001 {
                s.push("Preamp Volume Boost + True-Peak Guard".to_string());
            }
            if (*self.loudness_gain.lock() - 1.0).abs() > 0.001 {
                s.push("Loudness Normalization + True-Peak Limiter".to_string());
            }
            s
        };

        {
            let mut sp = self.signal_path.lock();
            sp.source_title = if path.starts_with("http://") || path.starts_with("https://") {
                "Online Stream".to_string()
            } else {
                std::path::Path::new(path)
                    .file_name()
                    .and_then(|f| f.to_str())
                    .unwrap_or(path)
                    .to_string()
            };
            sp.source_format = if meta.is_lossless {
                "Lossless PCM".to_string()
            } else if meta.bitrate_kbps >= 320 {
                "Studio 320k Audio".to_string()
            } else {
                "Standard Encoded".to_string()
            };
            sp.source_codec = meta.codec.clone();
            sp.source_container = meta.container.clone();
            sp.source_sample_rate = meta.sample_rate;
            sp.source_bit_depth = meta.bit_depth;
            sp.source_channels = meta.channels;
            sp.source_bitrate_kbps = meta.bitrate_kbps;
            sp.is_lossless = meta.is_lossless;
            sp.decoder_name = format!("Symphonia v0.5 ({})", meta.codec);
            sp.processing_stages = stages;
            sp.output_sample_rate = meta.sample_rate;
            sp.output_bit_depth = if can_be_bit_perfect {
                meta.bit_depth
            } else if self.output_precision_16bit.load(Ordering::Relaxed) {
                16
            } else {
                32
            };
            sp.is_bit_perfect = can_be_bit_perfect;
            sp.is_exclusive_mode = can_be_bit_perfect;
            sp.status_note = if can_be_bit_perfect {
                format!(
                    "Bit-perfect lossless playback active ({} {}-bit/{} Hz direct hardware output)",
                    meta.codec, meta.bit_depth, meta.sample_rate
                )
            } else if !meta.is_lossless {
                if is_16bit {
                    format!("Source ({}) → 16-bit PCM output with TPDF dither; lossy stream", meta.codec)
                } else {
                    format!("Source ({}) → 32-bit float pipeline; lossy stream", meta.codec)
                }
            } else if is_16bit {
                format!(
                    "Lossless {} ({}-bit/{} Hz) decoded bit-exact → 16-bit PCM with TPDF dither",
                    meta.codec, meta.bit_depth, meta.sample_rate
                )
            } else {
                format!(
                    "Lossless {} ({}-bit/{} Hz) decoded bit-exact → 32-bit float pipeline",
                    meta.codec, meta.bit_depth, meta.sample_rate
                )
            };
        }

        self.total_frames_played.store(0, Ordering::SeqCst);
        self.base_seek_ms.store(0, Ordering::SeqCst);
        self.position_ms.store(0, Ordering::SeqCst);
        self.ring_buffer.lock().clear();
        {
            let mut vb = self.vocal_ring_buffer.lock();
            vb.clear();
            vb.shrink_to_fit();
        }
        self.karaoke_ai_aligned.store(false, Ordering::SeqCst);
        self.eof_reached.store(false, Ordering::SeqCst);
        self.stream_error.store(false, Ordering::SeqCst);
        self.is_prebuffering.store(true, Ordering::SeqCst);
        self.is_rebuffering.store(false, Ordering::SeqCst);

        // Reset DSP internal filter state and delay memory so previous track energy never leaks through
        self.eq.lock().reset();
        self.auto_eq.lock().reset();
        self.reverb.lock().reset();
        self.karaoke.lock().reset();
        self.spatial_virtualizer.lock().reset();
        self.limiter.lock().reset();
        self.dither.lock().reset();
        self.automix_filter.lock().reset();
        self.automix_filter_active.store(false, Ordering::SeqCst);
        self.fade_in_remaining.store(512, Ordering::SeqCst);

        *self.decoder.lock() = Some(decoder);
        *self.state.lock() = PlaybackState::Prebuffering;
        self.decode_thread_stop.store(false, Ordering::SeqCst);

        Ok(meta)
    }

    /// Starts the decoupled background decode & refill worker thread once output format is finalized.
    pub fn start_decoding(&self) {
        if self.decode_worker_handle.lock().is_some() {
            return;
        }
        self.start_worker();
    }

    pub fn stop_worker(&self) {
        self.decode_thread_stop.store(true, Ordering::SeqCst);
        if let Some(cancel) = self.active_source_cancel.lock().take() {
            cancel.store(true, Ordering::SeqCst);
        }
        let mut handle = self.decode_worker_handle.lock();
        if let Some(h) = handle.take() {
            let _ = h.join();
        }
        // Drop previous decoder (and its HttpMediaSource) while worker is stopped so no
        // previous-track resource ever outlives or interferes with the next track.
        *self.decoder.lock() = None;
        self.decode_thread_stop.store(false, Ordering::SeqCst);
    }

    fn start_worker(&self) {
        let stop_flag = self.decode_thread_stop.clone();
        let seek_flag = self.seek_requested.clone();
        let prebuf_flag = self.is_prebuffering.clone();
        let rebuf_flag = self.is_rebuffering.clone();
        let eof_flag = self.eof_reached.clone();
        let stream_err_flag = self.stream_error.clone();
        let ring_buf_ref = self.ring_buffer.clone();
        let vocal_ring_ref = self.vocal_ring_buffer.clone();
        let ring_drained_ref = self.ring_drained_total.clone();
        let karaoke_enabled_ref = self.karaoke_enabled.clone();
        let karaoke_ai_aligned_ref = self.karaoke_ai_aligned.clone();
        let decoder_ref = self.decoder.clone();
        let state_ref = self.state.clone();
        let pos_ref = self.position_ms.clone();
        let out_rate_ref = self.output_sample_rate.clone();
        let speed_bits_ref = self.playback_speed_bits.clone();

        let handle = thread::Builder::new()
            .name("AudioDecodeWorker".to_string())
            .spawn(move || {
                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    crate::audio_metrics::set_audio_thread_priority();

                    let mut resampler: Option<crate::dsp::RubatoResampler> = None;
                    let mut time_stretcher = StereoTimeStretcher::new(out_rate_ref.load(Ordering::Relaxed).max(44100));
                    let mut ai_sep: Option<crate::karaoke_ai::StreamingKaraokeAiSeparator> = None;
                    let mut cur_in_rate: u32 = 0;
                    let mut cur_out_rate: u32 = 0;
                    let mut consecutive_errors: u32 = 0;
                    let mut total_decoded_samples: u64 = 0;

                    while !stop_flag.load(Ordering::Relaxed) {
                        // Check seek request
                        let seek_target = seek_flag.swap(0, Ordering::SeqCst);
                        if seek_target > 0 {
                            let target_ms = seek_target - 1;
                            let mut dec_guard = decoder_ref.lock();
                            if let Some(dec) = dec_guard.as_mut() {
                                let _ = dec.seek_ms(target_ms);
                            }
                            resampler = None;
                            time_stretcher.reset();
                            ai_sep = None;
                            cur_in_rate = 0;
                            cur_out_rate = 0;
                            consecutive_errors = 0;
                            {
                                let mut r = ring_buf_ref.lock();
                                let mut v = vocal_ring_ref.lock();
                                r.clear();
                                v.clear();
                                karaoke_ai_aligned_ref.store(false, Ordering::SeqCst);
                            }
                            eof_flag.store(false, Ordering::SeqCst);
                            stream_err_flag.store(false, Ordering::SeqCst);
                            prebuf_flag.store(true, Ordering::SeqCst);
                            rebuf_flag.store(false, Ordering::SeqCst);
                            pos_ref.store(target_ms, Ordering::SeqCst);
                            continue;
                        }

                        let curr_state = state_ref.lock().clone();
                        if curr_state == PlaybackState::Stopped {
                            thread::sleep(Duration::from_millis(15));
                            continue;
                        }

                        // Manage live Studio AI Karaoke (UVR MDX-Net Karaoke 2) alignment
                        let karaoke_on = karaoke_enabled_ref.load(Ordering::Relaxed);
                        let ai_model_ready = crate::karaoke_ai::KARAOKE_AI.is_ready();
                        if !karaoke_on {
                            if karaoke_ai_aligned_ref.swap(false, Ordering::SeqCst) {
                                vocal_ring_ref.lock().clear();
                            }
                            if let Some(mut sep) = ai_sep.take() {
                                // Instantly flush any pending mix samples back to ring_buffer (zero wasted inference!)
                                let rem = sep.drain_pending_mix();
                                if !rem.is_empty() {
                                    ring_buf_ref.lock().extend(rem);
                                }
                            }
                        } else if ai_model_ready && !karaoke_ai_aligned_ref.load(Ordering::Acquire) {
                            let sr = out_rate_ref.load(Ordering::Relaxed).max(8000);
                            let (snap_drain, snap) = {
                                let r = ring_buf_ref.lock();
                                (
                                    ring_drained_ref.load(Ordering::SeqCst),
                                    r.iter().copied().collect::<Vec<f32>>(),
                                )
                            };
                            if snap.len() >= 1024 {
                                let t_align = std::time::Instant::now();
                                // Cap mid-song alignment snapshot to <= 5.4s so it ALWAYS completes in 1 single
                                // UVR MDX-Net window (~1.4s PC / ~2.5s Android XNNPACK) instead of 2 windows!
                                let max_single_win_samples = (((sr as usize) * 54) / 10) * 2;
                                let (head_snap, tail_snap) = if snap.len() > max_single_win_samples {
                                    (&snap[..max_single_win_samples], &snap[max_single_win_samples..])
                                } else {
                                    (snap.as_slice(), &[][..])
                                };
                                // Run UVR MDX-Net instrumental synthesis OUTSIDE all locks so audio callback never blocks!
                                match crate::karaoke_ai::KARAOKE_AI
                                    .extract_instrumental_stereo(head_snap, sr)
                                {
                                    Ok(inst_snap) => {
                                        let mut r = ring_buf_ref.lock();
                                        let mut v = vocal_ring_ref.lock();
                                        let drained_since = ring_drained_ref
                                            .load(Ordering::SeqCst)
                                            .saturating_sub(snap_drain)
                                            as usize;
                                        // Trim any tail beyond head_snap out of ring_buffer and hand it to StreamingSeparator
                                        // so ring_buffer and inst_ring stay 100% sample-exact with ZERO double-play!
                                        let expected_head_remaining = head_snap.len().saturating_sub(drained_since);
                                        let mut leftover_for_sep = Vec::new();
                                        if r.len() > expected_head_remaining {
                                            leftover_for_sep.extend(r.drain(expected_head_remaining..));
                                        } else if !tail_snap.is_empty() && drained_since >= head_snap.len() {
                                            // Audio drained past head_snap; keep whatever remains in r as original mix
                                        }
                                        v.clear();
                                        if drained_since < inst_snap.len() {
                                            v.extend(inst_snap[drained_since..].iter().copied());
                                        }
                                        let r_len = r.len();
                                        while v.len() < r_len {
                                            let idx = v.len();
                                            v.push_back(r[idx]);
                                        }
                                        while v.len() > r_len {
                                            v.pop_back();
                                        }
                                        let mut sep =
                                            crate::karaoke_ai::StreamingKaraokeAiSeparator::new(sr);
                                        sep.prime_left_ctx(head_snap);
                                        if !leftover_for_sep.is_empty() {
                                            sep.push_mix(&leftover_for_sep);
                                        }
                                        ai_sep = Some(sep);
                                        karaoke_ai_aligned_ref.store(true, Ordering::Release);
                                        crate::playback_logger::log_playback(
                                            "KARAOKE_AI_ALIGNED",
                                            &format!(
                                                "Studio MDX-Net aligned {} samples in {}ms (drained={}, deferred={})",
                                                r_len,
                                                t_align.elapsed().as_millis(),
                                                drained_since,
                                                leftover_for_sep.len()
                                            ),
                                        );
                                        drop(v);
                                        drop(r);
                                    }
                                    Err(e) => {
                                        crate::playback_logger::log_playback(
                                            "KARAOKE_AI_ALIGN_ERROR",
                                            &format!("Mid-song alignment failed: {e}"),
                                        );
                                    }
                                }
                            } else {
                                let r = ring_buf_ref.lock();
                                let mut v = vocal_ring_ref.lock();
                                v.clear();
                                v.extend(r.iter().copied());
                                ai_sep = Some(crate::karaoke_ai::StreamingKaraokeAiSeparator::new(sr));
                                karaoke_ai_aligned_ref.store(true, Ordering::Release);
                            }
                        }

                        // Check buffer fill
                        let current_fill = ring_buf_ref.lock().len();
                        let active_ring_cap = if karaoke_on {
                            KARAOKE_RING_BUFFER_CAPACITY_SAMPLES
                        } else {
                            RING_BUFFER_CAPACITY_SAMPLES
                        };
                        crate::audio_metrics::AUDIO_METRICS.update_buffer_fill(
                            current_fill,
                            active_ring_cap,
                        );

                        // Check if prebuffering is satisfied
                        if prebuf_flag.load(Ordering::Relaxed) {
                            let target = if rebuf_flag.load(Ordering::Relaxed) {
                                REBUFFER_TARGET_SAMPLES
                            } else {
                                INITIAL_PREBUFFER_TARGET_SAMPLES
                            };

                            if current_fill >= target || eof_flag.load(Ordering::Relaxed) {
                                prebuf_flag.store(false, Ordering::SeqCst);
                                rebuf_flag.store(false, Ordering::SeqCst);
                                let mut st = state_ref.lock();
                                if *st == PlaybackState::Prebuffering {
                                    *st = PlaybackState::Playing;
                                }
                                crate::audio_metrics::AUDIO_METRICS.log(
                                    "PREBUFFER_READY",
                                    &format!("Prebuffer complete: fill_samples={}, target={}, eof={}", current_fill, target, eof_flag.load(Ordering::Relaxed)),
                                );
                            }
                        }

                        // If ring buffer has plenty of headroom, yield to conserve CPU
                        if current_fill >= (active_ring_cap.saturating_sub(16384)) {
                            thread::sleep(Duration::from_millis(10));
                            continue;
                        }

                        // If EOF was reached, don't attempt further packet decoding
                        if eof_flag.load(Ordering::Relaxed) {
                            thread::sleep(Duration::from_millis(20));
                            continue;
                        }

                        // Decode next packet
                        let next_chunk = {
                            let mut dec_guard = decoder_ref.lock();
                            if let Some(dec) = dec_guard.as_mut() {
                                dec.next_samples_f32()
                            } else {
                                Ok(None)
                            }
                        };

                        match next_chunk {
                            Ok(Some(samples)) => {
                                let in_rate = {
                                    let dec_guard = decoder_ref.lock();
                                    dec_guard.as_ref().map(|d| d.current_sample_rate()).unwrap_or(48000)
                                };
                                let out_rate = out_rate_ref.load(Ordering::Relaxed).max(1);

                                // High quality Rubato sinc resampling to eliminate sample rate mismatch (e.g. 22050Hz/24000Hz HE-AAC -> 44100Hz/48000Hz)
                                let resampled = if in_rate != out_rate && in_rate > 0 && out_rate > 0 {
                                    if resampler.is_none() || cur_in_rate != in_rate || cur_out_rate != out_rate {
                                        resampler = Some(crate::dsp::RubatoResampler::new(in_rate, out_rate, 2));
                                        cur_in_rate = in_rate;
                                        cur_out_rate = out_rate;
                                    }
                                    if let Some(r) = resampler.as_mut() {
                                        r.process_interleaved(&samples)
                                    } else {
                                        samples
                                    }
                                } else {
                                    samples
                                };

                                // Pitch-preserving WSOLA time-stretching (0.5x – 2.0x speed & Automix tempo match)
                                let cur_speed = f32::from_bits(speed_bits_ref.load(Ordering::Relaxed)).clamp(0.5, 2.0);
                                time_stretcher.update_rate(out_rate);
                                time_stretcher.set_speed(cur_speed);
                                let final_samples = if time_stretcher.is_active() {
                                    time_stretcher.process_interleaved(&resampled)
                                } else {
                                    resampled
                                };

                                total_decoded_samples = total_decoded_samples.saturating_add(final_samples.len() as u64);
                                if karaoke_enabled_ref.load(Ordering::Relaxed)
                                    && karaoke_ai_aligned_ref.load(Ordering::Acquire)
                                    && ai_sep.is_some()
                                {
                                    if let Some(sep) = ai_sep.as_mut() {
                                        sep.push_mix(&final_samples);
                                        while let Some((mix_c, voc_c)) = sep.try_pop_separated(false) {
                                            let mut r = ring_buf_ref.lock();
                                            let mut v = vocal_ring_ref.lock();
                                            r.extend(mix_c);
                                            v.extend(voc_c);
                                        }
                                    }
                                } else {
                                    let mut buf = ring_buf_ref.lock();
                                    buf.extend(final_samples);
                                }
                                consecutive_errors = 0;
                            }
                            Ok(None) => {
                                // Flush any remaining buffered samples in AI separator before signalling EOF
                                if let Some(sep) = ai_sep.as_mut() {
                                    while let Some((mix_c, voc_c)) = sep.try_pop_separated(true) {
                                        let mut r = ring_buf_ref.lock();
                                        let mut v = vocal_ring_ref.lock();
                                        r.extend(mix_c);
                                        if karaoke_ai_aligned_ref.load(Ordering::Acquire) {
                                            v.extend(voc_c);
                                        }
                                    }
                                }
                                if total_decoded_samples == 0 {
                                    // Stream ended before decoding a single sample: treat as stream error, not track completion!
                                    crate::playback_logger::log_playback(
                                        "DECODE_WORKER_EMPTY_STREAM_ERROR",
                                        "Stream reached EOF with 0 decoded samples",
                                    );
                                    stream_err_flag.store(true, Ordering::SeqCst);
                                }
                                eof_flag.store(true, Ordering::SeqCst);
                                prebuf_flag.store(false, Ordering::SeqCst);
                            }
                            Err(e) => {
                                if stop_flag.load(Ordering::Relaxed) {
                                    break;
                                }
                                consecutive_errors += 1;
                                eprintln!("AudioDecodeWorker error ({consecutive_errors}): {e}");
                                let is_fatal_http = e.contains("403 Forbidden")
                                    || e.contains("410 Gone")
                                    || e.contains("404 Not Found")
                                    || e.contains("HTTP streaming request failed with status: 403")
                                    || e.contains("HTTP streaming request failed with status: 410");
                                let error_threshold = if is_fatal_http { 2 } else { 12 };
                                if consecutive_errors >= error_threshold {
                                    // Fatal mid-stream error (network drop / expired URL / unreadable container):
                                    // signal StreamError so PlayerController recovers at the exact position
                                    // instead of falsely advancing to the next song!
                                    crate::playback_logger::log_playback(
                                        "DECODE_WORKER_STREAM_ERROR",
                                        &format!("errors={consecutive_errors}, last_err='{e}'"),
                                    );
                                    stream_err_flag.store(true, Ordering::SeqCst);
                                    eof_flag.store(true, Ordering::SeqCst);
                                    prebuf_flag.store(false, Ordering::SeqCst);
                                } else {
                                    thread::sleep(Duration::from_millis(40));
                                }
                            }
                        }
                    }
                })).map_err(|e| {
                    let msg = if let Some(s) = e.downcast_ref::<&str>() {
                        (*s).to_string()
                    } else if let Some(s) = e.downcast_ref::<String>() {
                        s.clone()
                    } else {
                        "Unknown panic in AudioDecodeWorker".to_string()
                    };
                    crate::crash_handler::append_crash_log("AUDIO_DECODE_WORKER_PANIC", &msg);
                });
            });

        if let Ok(h) = handle {
            *self.decode_worker_handle.lock() = Some(h);
        } else {
            crate::crash_handler::append_crash_log(
                "AUDIO_DECODE_WORKER_SPAWN_ERROR",
                "Failed to spawn AudioDecodeWorker background thread",
            );
        }
    }

    pub fn play(&self) {
        *self.state.lock() = PlaybackState::Playing;
    }

    pub fn pause(&self) {
        *self.state.lock() = PlaybackState::Paused;
    }

    pub fn stop(&self) {
        *self.state.lock() = PlaybackState::Stopped;
        self.stop_worker();
        *self.decoder.lock() = None;
        self.ring_buffer.lock().clear();
        self.total_frames_played.store(0, Ordering::SeqCst);
        self.base_seek_ms.store(0, Ordering::SeqCst);
        self.position_ms.store(0, Ordering::SeqCst);
    }

    pub fn seek(&self, position_ms: u64) -> Result<(), String> {
        self.is_prebuffering.store(true, Ordering::SeqCst);
        self.is_rebuffering.store(false, Ordering::SeqCst);
        self.total_frames_played.store(0, Ordering::SeqCst);
        self.base_seek_ms.store(position_ms, Ordering::SeqCst);
        self.position_ms.store(position_ms, Ordering::SeqCst);
        self.fade_in_remaining.store(512, Ordering::SeqCst);
        self.seek_requested.store(position_ms + 1, Ordering::SeqCst);
        Ok(())
    }

    pub fn set_volume(&self, vol: f32) {
        let clamped = vol.clamp(0.0, 1.0);
        *self.volume.lock() = clamped;
        if self.bit_perfect.load(Ordering::SeqCst) && (clamped - 1.0).abs() > 0.001 {
            self.bit_perfect.store(false, Ordering::SeqCst);
            let mut sp = self.signal_path.lock();
            sp.is_bit_perfect = false;
            sp.status_note = "Software volume attenuation applied (Processed)".to_string();
            if !sp.processing_stages.contains(&"Software Volume Attenuation".to_string()) {
                sp.processing_stages.push("Software Volume Attenuation".to_string());
            }
        }
    }

    pub fn set_eq_gains(&self, gains: [f32; 7]) {
        self.eq.lock().set_gains(gains);
        let max_boost = gains.iter().cloned().fold(0.0_f32, f32::max);
        let preamp_db = if max_boost > 0.5 {
            -(max_boost * 0.65).min(7.5)
        } else {
            0.0
        };
        *self.eq_headroom_gain.lock() = 10.0_f32.powf(preamp_db / 20.0);
        let active = self.eq.lock().is_active();
        if active && self.bit_perfect.load(Ordering::SeqCst) {
            self.bit_perfect.store(false, Ordering::SeqCst);
            let mut sp = self.signal_path.lock();
            sp.is_bit_perfect = false;
            sp.status_note = "7-Band Parametric EQ active (Processed)".to_string();
            if !sp.processing_stages.contains(&"7-Band Parametric EQ".to_string()) {
                sp.processing_stages.push("7-Band Parametric EQ".to_string());
            }
        }
    }

    pub fn set_spatial_audio(&self, enabled: bool) {
        self.spatial_audio_enabled.store(enabled, Ordering::SeqCst);
        let profile_name = {
            let mut virt = self.spatial_virtualizer.lock();
            virt.set_enabled(enabled);
            virt.profile().display_name()
        };
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| !s.starts_with("Spatial Audio"));
        if enabled {
            if self.bit_perfect.load(Ordering::SeqCst) {
                self.bit_perfect.store(false, Ordering::SeqCst);
            }
            sp.is_bit_perfect = false;
            sp.status_note = format!("{} active (Processed DSP)", profile_name);
            sp.processing_stages.push(format!("Spatial Audio ({})", profile_name));
        }
    }

    pub fn set_spatial_audio_profile(
        &self,
        enabled: bool,
        mode: &str,
        strength_percent: f32,
        room_size_percent: f32,
    ) {
        let profile = SpatialProfile::from_name(mode);
        self.spatial_audio_enabled.store(enabled, Ordering::SeqCst);
        {
            let mut virt = self.spatial_virtualizer.lock();
            virt.set_profile(profile, strength_percent, room_size_percent);
            virt.set_enabled(enabled);
        }
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| !s.starts_with("Spatial Audio"));
        if enabled {
            if self.bit_perfect.load(Ordering::SeqCst) {
                self.bit_perfect.store(false, Ordering::SeqCst);
            }
            sp.is_bit_perfect = false;
            let name = profile.display_name();
            sp.status_note = format!("{} active (Processed DSP)", name);
            sp.processing_stages.push(format!("Spatial Audio ({})", name));
        }
    }

    pub fn set_8d_audio(&self, enabled: bool, speed_hz: f32) {
        self.eight_d_audio_enabled.store(enabled, Ordering::SeqCst);
        {
            let mut proc = self.eight_d_processor.lock();
            proc.set_enabled(enabled);
            proc.set_speed_hz(speed_hz);
        }
        let stage = "8D Orbital Binaural Panning (360° Head Rotation)".to_string();
        if enabled {
            if self.bit_perfect.load(Ordering::SeqCst) {
                self.bit_perfect.store(false, Ordering::SeqCst);
            }
            let mut sp = self.signal_path.lock();
            sp.is_bit_perfect = false;
            sp.status_note = "8D Audio 360° Orbital Panning active (Processed)".to_string();
            if !sp.processing_stages.contains(&stage) {
                sp.processing_stages.push(stage);
            }
        } else {
            let mut sp = self.signal_path.lock();
            sp.processing_stages.retain(|s| s != &stage);
        }
    }

    pub fn set_output_precision_16bit(&self, is_16bit: bool) {
        self.output_precision_16bit.store(is_16bit, Ordering::SeqCst);
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| {
            s != "16-bit TPDF Dithered Quantization"
                && s != "16-bit PCM Output (TPDF Dithered)"
                && s != "32-bit Float Internal Precision"
        });
        if is_16bit {
            sp.output_bit_depth = 16;
            if !sp.is_bit_perfect {
                sp.processing_stages.insert(0, "16-bit PCM Output (TPDF Dithered)".to_string());
                sp.status_note = "16-bit PCM output active with TPDF dithering".to_string();
            }
        } else {
            sp.output_bit_depth = 32;
            if !sp.is_bit_perfect {
                sp.processing_stages.insert(0, "32-bit Float Internal Precision".to_string());
                sp.status_note = "32-bit Float Internal Precision output".to_string();
            }
        }
    }

    pub fn set_volume_boost_db(&self, boost_db: f32) {
        let clamped = boost_db.clamp(0.0, 8.0);
        let gain = if clamped < 0.05 { 1.0 } else { 10.0_f32.powf(clamped / 20.0) };
        *self.volume_boost_gain.lock() = gain;
        let stage = "Preamp Volume Boost + True-Peak Guard".to_string();
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| s != &stage);
        if gain > 1.001 {
            self.bit_perfect.store(false, Ordering::SeqCst);
            sp.is_bit_perfect = false;
            sp.processing_stages.push(stage);
        }
    }

    pub fn set_reverb(&self, enabled: bool, room_size: f32, damping: f32, wet_mix: f32) {
        let active = enabled && wet_mix > 0.001;
        self.reverb_enabled.store(active, Ordering::SeqCst);
        self.reverb.lock().set_params(active, room_size, damping, wet_mix);
        let stage = "Stereo Studio Reverb".to_string();
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| s != &stage);
        if active {
            self.bit_perfect.store(false, Ordering::SeqCst);
            sp.is_bit_perfect = false;
            sp.status_note = "Stereo Studio Reverb active (Processed DSP)".to_string();
            sp.processing_stages.push(stage);
        }
    }

    pub fn set_karaoke_mode(&self, enabled: bool, strength: f32) {
        let clamped_s = strength.clamp(0.0, 1.0);
        let active = enabled && clamped_s > 0.01;
        self.karaoke_strength_bits.store(clamped_s.to_bits(), Ordering::Relaxed);
        self.karaoke_enabled.store(active, Ordering::SeqCst);
        self.karaoke.lock().set_enabled(active, clamped_s);
        let stage_ai = "AI Neural Vocal Separation (Open-Unmix UMX-HQ)".to_string();
        let stage_dsp = "Karaoke Vocal Remover (Spectral Coherence)".to_string();
        let stage_legacy = "Karaoke Vocal Remover (Mid/Side)".to_string();
        let mut sp = self.signal_path.lock();
        sp.processing_stages
            .retain(|s| s != &stage_ai && s != &stage_dsp && s != &stage_legacy);
        if active {
            self.bit_perfect.store(false, Ordering::SeqCst);
            sp.is_bit_perfect = false;
            if crate::karaoke_ai::KARAOKE_AI.is_ready() {
                sp.status_note = "AI Neural Karaoke active (Vocals separated, instruments preserved)".to_string();
                sp.processing_stages.push(stage_ai);
            } else {
                sp.status_note = "Karaoke Vocal Remover active (Preparing AI neural model)".to_string();
                sp.processing_stages.push(stage_dsp);
            }
        }
    }

    pub fn set_auto_eq_bands(
        &self,
        enabled: bool,
        preamp_db: f32,
        bands: Vec<CustomParametricEqBandSpec>,
    ) {
        let active = enabled && !bands.is_empty();
        self.auto_eq.lock().configure(active, preamp_db, bands);
        let stage = "Headphone AutoEQ Parametric Correction".to_string();
        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| s != &stage);
        if active {
            self.bit_perfect.store(false, Ordering::SeqCst);
            sp.is_bit_perfect = false;
            sp.status_note = "Headphone AutoEQ Correction active (Processed DSP)".to_string();
            sp.processing_stages.push(stage);
        }
    }

    pub fn set_loudness_gain(&self, gain: f32) {
        *self.loudness_gain.lock() = gain.clamp(0.1, 4.0);
    }

    pub fn set_playback_speed(&self, speed: f32) {
        let clamped = speed.clamp(0.5, 2.0);
        let prev = f32::from_bits(self.playback_speed_bits.load(Ordering::Relaxed));
        if (prev - clamped).abs() < 0.001 {
            return;
        }
        // Snapshot current accurate position before updating speed so position_ms never jumps!
        let cur_ms = self.position_ms.load(Ordering::Relaxed);
        self.base_seek_ms.store(cur_ms, Ordering::SeqCst);
        self.total_frames_played.store(0, Ordering::SeqCst);
        self.playback_speed_bits.store(clamped.to_bits(), Ordering::SeqCst);

        let mut sp = self.signal_path.lock();
        sp.processing_stages.retain(|s| !s.starts_with("Playback Speed"));
        if (clamped - 1.0).abs() >= 0.005 {
            self.bit_perfect.store(false, Ordering::SeqCst);
            sp.is_bit_perfect = false;
            sp.processing_stages.push(format!("Playback Speed ({:.2}x Pitch-Preserved)", clamped));
        }
    }

    pub fn set_automix_filter(&self, mode: u8, intensity: f32) {
        let mut filt = self.automix_filter.lock();
        filt.set_params(mode, intensity);
        let active = filt.is_active();
        self.automix_filter_active.store(active, Ordering::SeqCst);
        if active {
            self.bit_perfect.store(false, Ordering::SeqCst);
        }
    }

    pub fn set_output_format(&self, out_rate: u32, out_channels: u32, is_exclusive: bool, device_name: &str) {
        let prev_out_rate = self.output_sample_rate.swap(out_rate, Ordering::SeqCst);
        let eff_channels = out_channels.max(1) as usize;
        if out_rate > 0 {
            self.eq.lock().update_rate(out_rate, eff_channels);
            self.auto_eq.lock().update_rate(out_rate, eff_channels);
            self.reverb.lock().update_rate(out_rate);
            self.karaoke.lock().update_rate(out_rate);
            self.spatial_virtualizer.lock().update_rate(out_rate, eff_channels);
            self.eight_d_processor.lock().update_rate(out_rate, eff_channels);
            self.limiter.lock().update_rate(out_rate);
            self.automix_filter.lock().update_rate(out_rate);
        }

        // If the hardware sample rate changed while decoded samples at the previous rate were
        // already buffered in the ring buffer (e.g., live device switch 48kHz <-> 44.1kHz),
        // flush and re-align at the current playback position so ZERO slow-mo/chipmunk audio plays!
        if prev_out_rate != out_rate && out_rate > 0 && self.decode_worker_handle.lock().is_some() {
            let buffered = self.ring_buffer.lock().len();
            if buffered > 0 {
                let current_ms = self.position_ms.load(Ordering::Relaxed);
                let _ = self.seek(current_ms);
            }
        }

        let mut sp = self.signal_path.lock();
        let src_rate = sp.source_sample_rate;
        let rate_matches = src_rate == 0 || out_rate == 0 || src_rate == out_rate;
        let effective_bit_perfect = self.bit_perfect.load(Ordering::SeqCst) && is_exclusive && rate_matches;
        if !effective_bit_perfect {
            self.bit_perfect.store(false, Ordering::SeqCst);
        }
        sp.output_device = device_name.to_string();
        sp.output_sample_rate = out_rate;
        sp.is_exclusive_mode = is_exclusive;
        sp.is_bit_perfect = effective_bit_perfect;

        if (!effective_bit_perfect || !rate_matches)
            && src_rate > 0
            && out_rate > 0
            && src_rate != out_rate
        {
            *self.resampler.lock() = Some(RubatoResampler::new(src_rate, out_rate, out_channels as usize));
            let resample_stage = format!("Rubato High-Quality Resampler ({} Hz → {} Hz)", src_rate, out_rate);
            if !sp.processing_stages.contains(&resample_stage) {
                sp.processing_stages.push(resample_stage);
            }
        } else {
            *self.resampler.lock() = None;
        }
    }

    /// Primary audio callback consumption method:
    /// Takes `data: &mut [f32]`, reads exactly `data.len()` from the prebuffered ring buffer.
    /// Never blocks on network, never allocates, and never discards boundary samples.
    pub fn read_output_samples(&self, data: &mut [f32]) {
        let state = self.state.lock().clone();
        if state != PlaybackState::Playing && state != PlaybackState::Prebuffering {
            data.fill(0.0);
            return;
        }

        // If prebuffering, play clean silence until buffer target reached
        if self.is_prebuffering.load(Ordering::Relaxed) {
            data.fill(0.0);
            return;
        }

        let mut ring = self.ring_buffer.lock();
        let avail = ring.len();
        let needed = data.len();

        if avail >= needed {
            let (slice1, slice2) = ring.as_slices();
            let n1 = slice1.len().min(needed);
            data[..n1].copy_from_slice(&slice1[..n1]);
            let rem = needed - n1;
            if rem > 0 {
                let n2 = slice2.len().min(rem);
                data[n1..n1 + n2].copy_from_slice(&slice2[..n2]);
            }
            ring.drain(..needed);
            self.ring_drained_total.fetch_add(needed as u64, Ordering::SeqCst);

            let used_ai_karaoke = self.apply_ai_karaoke_aligned(data, needed);
            drop(ring);

            // Apply smooth de-click fade-in ramp on new track, seek, or recovery from underrun
            let remaining_ramp = self.fade_in_remaining.load(Ordering::Relaxed);
            if remaining_ramp > 0 {
                let to_ramp = (remaining_ramp as usize).min(needed);
                let total_ramp_len = 512.0f32;
                for (i, sample) in data.iter_mut().enumerate().take(to_ramp) {
                    let progress = (total_ramp_len - (remaining_ramp as f32) + (i as f32)).max(0.0) / total_ramp_len;
                    let factor = progress.clamp(0.0, 1.0);
                    *sample *= factor;
                }
                self.fade_in_remaining.fetch_sub(to_ramp as u32, Ordering::Relaxed);
            }

            // Apply DSP if not bit-perfect and active
            self.apply_dsp_if_active(data, used_ai_karaoke);

            let sr = self.output_sample_rate.load(Ordering::Relaxed).max(1) as f64;
            let ch = 2u64;
            let frames = (needed as u64) / ch;
            let cur_frames = self.total_frames_played.fetch_add(frames, Ordering::Relaxed) + frames;
            let base_ms = self.base_seek_ms.load(Ordering::Relaxed);
            let cur_speed = f32::from_bits(self.playback_speed_bits.load(Ordering::Relaxed)).clamp(0.5, 2.0) as f64;
            let elapsed_ms = ((cur_frames as f64 * 1000.0 * cur_speed) / sr).round() as u64;
            self.position_ms.store(base_ms + elapsed_ms, Ordering::Relaxed);
        } else {
            // Buffer underflow or end of stream!
            let to_drain = avail.min(data.len());
            let mut used_ai_karaoke = false;
            if to_drain > 0 {
                let (slice1, slice2) = ring.as_slices();
                let n1 = slice1.len().min(to_drain);
                data[..n1].copy_from_slice(&slice1[..n1]);
                let rem = to_drain - n1;
                if rem > 0 {
                    let n2 = slice2.len().min(rem);
                    data[n1..n1 + n2].copy_from_slice(&slice2[..n2]);
                }
                ring.drain(..to_drain);
                self.ring_drained_total.fetch_add(to_drain as u64, Ordering::SeqCst);
                used_ai_karaoke = self.apply_ai_karaoke_aligned(&mut data[..to_drain], to_drain);
            }
            drop(ring);
            if to_drain < data.len() {
                data[to_drain..].fill(0.0);
            }

            if self.eof_reached.load(Ordering::Relaxed) {
                // If EOF was reached, apply a short smooth micro-fade-out on tail frames to avoid abrupt step click
                if to_drain >= 64 {
                    let fade_start = to_drain.saturating_sub(64);
                    for (i, sample) in data.iter_mut().enumerate().take(to_drain).skip(fade_start) {
                        let factor = (to_drain - i) as f32 / 64.0;
                        *sample *= factor;
                    }
                }

                if to_drain > 0 {
                    self.apply_dsp_if_active(&mut data[..to_drain], used_ai_karaoke);
                    let sr = self.output_sample_rate.load(Ordering::Relaxed).max(1) as u64;
                    let ch = 2u64;
                    let frames = (to_drain as u64) / ch;
                    let cur_frames = self.total_frames_played.fetch_add(frames, Ordering::Relaxed) + frames;
                    let base_ms = self.base_seek_ms.load(Ordering::Relaxed);
                    let elapsed_ms = (cur_frames * 1000) / sr;
                    self.position_ms.store(base_ms + elapsed_ms, Ordering::Relaxed);
                }

                // When EOF is reached and all remaining samples have been drained, transition to Completed or StreamError
                if avail == 0 || to_drain == avail {
                    if self.stream_error.load(Ordering::Relaxed) {
                        *self.state.lock() = PlaybackState::StreamError;
                    } else {
                        *self.state.lock() = PlaybackState::Completed;
                    }
                }
            } else {
                // Real underrun occurred: ALWAYS enter prebuffering to completely prevent 100Hz motorboating stutter!
                crate::audio_metrics::AUDIO_METRICS.record_underrun();

                // Smoothly micro-fade out the tail of to_drain so there is ZERO DC pop/click
                if to_drain > 0 {
                    let fade_len = to_drain.min(128);
                    let fade_start = to_drain - fade_len;
                    for (i, sample) in data.iter_mut().enumerate().take(to_drain).skip(fade_start) {
                        let factor = (to_drain - i) as f32 / (fade_len as f32);
                        *sample *= factor;
                    }

                    self.apply_dsp_if_active(&mut data[..to_drain], used_ai_karaoke);
                    let sr = self.output_sample_rate.load(Ordering::Relaxed).max(1) as u64;
                    let ch = 2u64;
                    let frames = (to_drain as u64) / ch;
                    let cur_frames = self.total_frames_played.fetch_add(frames, Ordering::Relaxed) + frames;
                    let base_ms = self.base_seek_ms.load(Ordering::Relaxed);
                    let elapsed_ms = (cur_frames * 1000) / sr;
                    self.position_ms.store(base_ms + elapsed_ms, Ordering::Relaxed);
                }

                // Immediately enter prebuffering and set rebuffer flag
                self.is_prebuffering.store(true, Ordering::SeqCst);
                self.is_rebuffering.store(true, Ordering::SeqCst);
                // Ensure next playback resumption smoothly fades in without a click
                self.fade_in_remaining.store(512, Ordering::SeqCst);
            }
        }

        crate::visualizer_tap::VISUALIZER_TAP.write_samples(data);
    }

    /// Drains sample-aligned Studio AI instrumental stem while `ring_buffer` lock is held,
    /// crossfading `mix * (1 - strength) + instrumental * strength` with zero phase error so
    /// 100% of instruments remain untouched at full studio quality while lead vocals vanish cleanly.
    fn apply_ai_karaoke_aligned(&self, data: &mut [f32], count: usize) -> bool {
        if !self.karaoke_ai_aligned.load(Ordering::Acquire) {
            return false;
        }
        let mut v_ring = self.vocal_ring_buffer.lock();
        if v_ring.len() < count {
            v_ring.clear();
            self.karaoke_ai_aligned.store(false, Ordering::Release);
            return false;
        }
        if self.karaoke_enabled.load(Ordering::Relaxed) && !self.bit_perfect.load(Ordering::Relaxed) {
            let strength = f32::from_bits(self.karaoke_strength_bits.load(Ordering::Relaxed))
                .clamp(0.0, 1.0);
            let dry = 1.0 - strength;
            let (s1, s2) = v_ring.as_slices();
            let n1 = s1.len().min(count);
            for i in 0..n1 {
                data[i] = data[i] * dry + s1[i] * strength;
            }
            let rem = count - n1;
            if rem > 0 {
                let n2 = s2.len().min(rem);
                for i in 0..n2 {
                    data[n1 + i] = data[n1 + i] * dry + s2[i] * strength;
                }
            }
            v_ring.drain(..count);
            true
        } else {
            v_ring.drain(..count);
            false
        }
    }

    /// Apply DSP stages only when configured by the user (bypassed by default for plain decoded signal)
    fn apply_dsp_if_active(&self, samples: &mut [f32], used_ai_karaoke: bool) {
        let is_bit_perf = self.bit_perfect.load(Ordering::Relaxed);
        if is_bit_perf { return; }

        let vol = *self.volume.lock();
        let l_gain = *self.loudness_gain.lock();
        let boost = *self.volume_boost_gain.lock();
        let total_gain = vol * l_gain * boost;
        let eq_active = self.eq.lock().is_active();
        let auto_eq_active = self.auto_eq.lock().is_active();
        let karaoke_active = self.karaoke_enabled.load(Ordering::Relaxed);
        let reverb_active = self.reverb_enabled.load(Ordering::Relaxed);
        let spatial_active = self.spatial_audio_enabled.load(Ordering::Relaxed);
        let eight_d_active = self.eight_d_audio_enabled.load(Ordering::Relaxed);
        let automix_active = self.automix_filter_active.load(Ordering::Relaxed);
        let has_gain = (total_gain - 1.0).abs() > 0.001;

        if has_gain {
            for s in samples.iter_mut() {
                *s *= total_gain;
            }
        }

        if auto_eq_active {
            self.auto_eq.lock().process_interleaved(samples);
        }

        if eq_active {
            let eq_headroom = *self.eq_headroom_gain.lock();
            if (eq_headroom - 1.0).abs() > 0.001 {
                for s in samples.iter_mut() {
                    *s *= eq_headroom;
                }
            }
            self.eq.lock().process_interleaved(samples);
        }

        // Only fall back to classic Mid-Side DSP if ONNX Runtime permanently failed on an unsupported device.
        // While the Studio UVR MDX-Net neural model is downloading or aligning its first chunk (~1-2s),
        // keep clean untouched audio so instruments are NEVER muffled!
        if karaoke_active
            && !used_ai_karaoke
            && crate::karaoke_ai::KARAOKE_AI.has_permanent_error()
        {
            self.karaoke.lock().process_interleaved(samples);
        }

        if reverb_active {
            self.reverb.lock().process_interleaved(samples);
        }

        if spatial_active {
            self.spatial_virtualizer.lock().process_interleaved(samples);
        }

        if eight_d_active {
            self.eight_d_processor.lock().process_interleaved(samples);
        }

        if automix_active {
            self.automix_filter.lock().process_interleaved(samples);
        }

        // Only clamp/limit if user gained above 1.0 or an active DSP stage could overshoot 0 dBFS
        if total_gain > 1.0
            || eq_active
            || auto_eq_active
            || karaoke_active
            || reverb_active
            || spatial_active
            || eight_d_active
            || automix_active
        {
            self.limiter.lock().process_interleaved_smooth(samples);
        }

        // Apply 16-bit TPDF dither and quantization if 16-bit output precision selected
        if self.output_precision_16bit.load(Ordering::Relaxed) {
            self.dither.lock().quantize_16bit(samples);
        }
    }

    /// Read next buffer for legacy tests calling `get_next_chunk`
    pub fn get_next_chunk(&self) -> Option<Vec<f32>> {
        let state = self.state.lock().clone();
        if state != PlaybackState::Playing {
            return None;
        }

        let mut buf = vec![0.0f32; 1024];
        self.read_output_samples(&mut buf);
        Some(buf)
    }
}

impl Default for AudioPipeline {
    fn default() -> Self {
        Self::new()
    }
}

impl Drop for AudioPipeline {
    fn drop(&mut self) {
        self.stop_worker();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read as IoRead, Write as IoWrite};
    use std::net::TcpListener;

    /// Builds a valid stereo 16-bit 48 kHz WAV buffer (2.0 seconds of 440 Hz sine wave).
    fn build_test_wav_bytes() -> Vec<u8> {
        let sample_rate: u32 = 48_000;
        let channels: u16 = 2;
        let bits_per_sample: u16 = 16;
        let num_frames: u32 = sample_rate * 2;
        let data_size: u32 = num_frames * (channels as u32) * (bits_per_sample as u32 / 8);
        let mut wav = Vec::with_capacity((44 + data_size) as usize);
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_size).to_le_bytes());
        wav.extend_from_slice(b"WAVE");
        wav.extend_from_slice(b"fmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&channels.to_le_bytes());
        wav.extend_from_slice(&sample_rate.to_le_bytes());
        wav.extend_from_slice(&(sample_rate * channels as u32 * 2).to_le_bytes());
        wav.extend_from_slice(&(channels * 2).to_le_bytes());
        wav.extend_from_slice(&bits_per_sample.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_size.to_le_bytes());
        for i in 0..num_frames {
            let t = i as f32 / sample_rate as f32;
            let sample = ((2.0 * std::f32::consts::PI * 440.0 * t).sin() * 12000.0) as i16;
            wav.extend_from_slice(&sample.to_le_bytes());
            wav.extend_from_slice(&sample.to_le_bytes());
        }
        wav
    }

    /// Spawns a local loopback HTTP Range server serving `payload` until `shutdown` is set.
    fn spawn_range_server(payload: Arc<Vec<u8>>, shutdown: Arc<AtomicBool>) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        listener.set_nonblocking(true).expect("nonblocking");
        let addr = listener.local_addr().expect("local_addr");
        thread::spawn(move || {
            while !shutdown.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let data = payload.clone();
                        thread::spawn(move || {
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
                            let mut req_buf = [0u8; 4096];
                            let n = stream.read(&mut req_buf).unwrap_or(0);
                            if n == 0 {
                                return;
                            }
                            let req_str = String::from_utf8_lossy(&req_buf[..n]);
                            let total = data.len();
                            let mut start = 0usize;
                            let mut end = total.saturating_sub(1);
                            let mut has_range = false;
                            for line in req_str.lines() {
                                if let Some(rest) = line.strip_prefix("Range: bytes=").or_else(|| line.strip_prefix("range: bytes=")) {
                                    let parts: Vec<&str> = rest.trim().split('-').collect();
                                    if parts.len() == 2 {
                                        if let Ok(s) = parts[0].parse::<usize>() {
                                            start = s;
                                            end = parts[1].parse::<usize>().unwrap_or(total - 1).min(total - 1);
                                            has_range = true;
                                        }
                                    }
                                }
                            }
                            if start >= total {
                                let _ = stream.write_all(b"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                                return;
                            }
                            let slice = &data[start..=end];
                            let header = if has_range {
                                format!(
                                    "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {start}-{end}/{total}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                    slice.len()
                                )
                            } else {
                                format!(
                                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                    slice.len()
                                )
                            };
                            let _ = stream.write_all(header.as_bytes());
                            let _ = stream.write_all(slice);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => break,
                }
            }
        });
        format!("http://127.0.0.1:{}/track.wav", addr.port())
    }

    /// Regression test for v3.9.27:
    /// Switching across multiple consecutive HTTP streams MUST NOT let the dropped
    /// previous HttpMediaSource poison `decode_thread_stop` and stall subsequent tracks at pos=0.
    #[test]
    fn consecutive_http_track_switches_decode_and_advance_position() {
        let wav = Arc::new(build_test_wav_bytes());
        let shutdown = Arc::new(AtomicBool::new(false));
        let base_url = spawn_range_server(wav, shutdown.clone());

        let pipeline = AudioPipeline::new();
        for idx in 1..=3 {
            let url = format!("{base_url}?track={idx}");
            pipeline.load_file(&url, false).expect("load HTTP track");
            pipeline.play();

            // Wait up to 3 seconds for AudioDecodeWorker to finish initial prebuffering
            let deadline = std::time::Instant::now() + Duration::from_secs(3);
            while pipeline.is_prebuffering.load(Ordering::Relaxed) && std::time::Instant::now() < deadline {
                thread::sleep(Duration::from_millis(10));
            }
            assert!(
                !pipeline.is_prebuffering.load(Ordering::Relaxed),
                "Track #{idx} stayed stuck in prebuffering (worker exited prematurely!)"
            );

            // Simulate audio output callback draining 100ms of stereo 48kHz audio
            let mut out = vec![0.0f32; 9600];
            pipeline.read_output_samples(&mut out);
            let peak = out.iter().map(|s| s.abs()).fold(0.0f32, f32::max);
            assert!(peak > 0.05, "Track #{idx} produced silence (peak={peak})");
            assert!(
                pipeline.position_ms.load(Ordering::Relaxed) >= 90,
                "Track #{idx} position did not advance"
            );

            if idx == 2 {
                pipeline.stop();
            }
        }

        pipeline.stop();
        shutdown.store(true, Ordering::Relaxed);
    }

    /// Regression test for v3.9.29:
    /// When a 48 kHz track plays on a 44.1 kHz output device, calling `load_file_prepared`,
    /// then `set_output_format(44100, ...)`, then `start_decoding()` must lock the resampler
    /// to 44.1 kHz BEFORE frame 0 is decoded so there is ZERO slow-mo playback at track start.
    #[test]
    fn prepared_load_prevents_startup_sample_rate_slowmo() {
        let wav = Arc::new(build_test_wav_bytes()); // 48 kHz 440 Hz sine wave
        let shutdown = Arc::new(AtomicBool::new(false));
        let url = spawn_range_server(wav, shutdown.clone());

        let pipeline = AudioPipeline::new(); // defaults output_sample_rate to 48000
        pipeline.load_file_prepared(&url, false).expect("prepare 48kHz track");
        // Hardware opens at 44100 Hz BEFORE decoding starts
        pipeline.set_output_format(44_100, 2, false, "Test 44.1kHz Device");
        pipeline.start_decoding();
        pipeline.play();

        let deadline = std::time::Instant::now() + Duration::from_secs(3);
        while pipeline.is_prebuffering.load(Ordering::Relaxed) && std::time::Instant::now() < deadline {
            thread::sleep(Duration::from_millis(10));
        }
        assert!(!pipeline.is_prebuffering.load(Ordering::Relaxed));

        // Read 0.5 seconds at 44100 Hz stereo = 44100 samples (22050 frames)
        let mut out = vec![0.0f32; 44_100];
        pipeline.read_output_samples(&mut out);

        // Count positive-going zero crossings on Left channel after initial fade-in (skip first 1000 frames)
        let mut crossings = 0usize;
        let start_frame = 1000usize;
        let end_frame = 21_000usize; // 20000 frames @ 44100 Hz = 0.4535s -> expect ~199.5 cycles of 440 Hz
        for f in (start_frame + 1)..end_frame {
            let prev = out[(f - 1) * 2];
            let curr = out[f * 2];
            if prev <= 0.0 && curr > 0.0 {
                crossings += 1;
            }
        }
        let measured_hz = (crossings as f64) * 44_100.0 / ((end_frame - start_frame) as f64);
        assert!(
            (measured_hz - 440.0).abs() < 8.0,
            "Expected ~440 Hz at 44.1 kHz output from frame 0, got {measured_hz:.1} Hz (slow-mo mismatch!)"
        );

        pipeline.stop();
        shutdown.store(true, Ordering::Relaxed);
    }

    #[test]
    fn lossless_http_stream_reports_lossless_signal_path_and_decodes_cleanly() {
        let wav = Arc::new(build_test_wav_bytes()); // Lossless 16-bit/48kHz PCM WAV over HTTP
        let shutdown = Arc::new(AtomicBool::new(false));
        let url = spawn_range_server(wav, shutdown.clone());

        let pipeline = AudioPipeline::new();
        let meta = pipeline
            .load_file_prepared(&url, false)
            .expect("load lossless HTTP stream");
        assert!(meta.is_lossless, "Expected lossless metadata");
        assert_eq!(meta.sample_rate, 48_000);
        assert_eq!(meta.bit_depth, 16);

        let sp = pipeline.signal_path.lock().clone();
        assert!(sp.is_lossless, "SignalPath must report is_lossless=true");
        assert_eq!(sp.source_format, "Lossless PCM");
        assert!(
            sp.status_note.contains("Lossless"),
            "SignalPath status_note must state Lossless, got: {}",
            sp.status_note
        );

        pipeline.start_decoding();
        pipeline.play();
        let deadline = std::time::Instant::now() + Duration::from_secs(3);
        while pipeline.is_prebuffering.load(Ordering::Relaxed) && std::time::Instant::now() < deadline {
            thread::sleep(Duration::from_millis(10));
        }
        let mut out = vec![0.0f32; 4096];
        pipeline.read_output_samples(&mut out);
        let peak = out.iter().map(|s| s.abs()).fold(0.0f32, f32::max);
        assert!(peak > 0.05, "Expected audible lossless PCM output, peak={peak}");

        pipeline.stop();
        shutdown.store(true, Ordering::Relaxed);
    }

    #[test]
    fn non_range_large_lossless_http_stream_falls_back_cleanly_and_seeks() {
        // Build a >600 KB lossless PCM WAV (>512 KB CHUNK_SIZE) served by an origin that
        // ignores HTTP Range headers and always responds 200 OK.
        let sample_rate = 48_000u32;
        let channels = 2u16;
        let bits = 16u16;
        let num_frames = sample_rate * 4; // 4 seconds = 768 KB PCM
        let data_bytes = num_frames * (channels as u32) * (bits as u32 / 8);
        let mut wav = Vec::with_capacity(44 + data_bytes as usize);
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
        wav.extend_from_slice(b"WAVEfmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&channels.to_le_bytes());
        wav.extend_from_slice(&sample_rate.to_le_bytes());
        wav.extend_from_slice(&(sample_rate * channels as u32 * bits as u32 / 8).to_le_bytes());
        wav.extend_from_slice(&(channels * bits / 8).to_le_bytes());
        wav.extend_from_slice(&bits.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_bytes.to_le_bytes());
        for i in 0..num_frames {
            let s = ((2.0 * std::f32::consts::PI * 440.0 * i as f32 / sample_rate as f32).sin() * 14000.0) as i16;
            wav.extend_from_slice(&s.to_le_bytes());
            wav.extend_from_slice(&s.to_le_bytes());
        }
        let wav = Arc::new(wav);
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind non-range server");
        listener.set_nonblocking(true).unwrap();
        let addr = listener.local_addr().unwrap();
        let shutdown = Arc::new(AtomicBool::new(false));
        let stop = shutdown.clone();
        thread::spawn(move || {
            while !stop.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let data = wav.clone();
                        thread::spawn(move || {
                            let mut buf = [0u8; 2048];
                            let _ = stream.read(&mut buf);
                            let header = format!(
                                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nContent-Type: audio/wav\r\nConnection: close\r\n\r\n",
                                data.len()
                            );
                            let _ = stream.write_all(header.as_bytes());
                            let _ = stream.write_all(&data);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => break,
                }
            }
        });

        let url = format!("http://127.0.0.1:{}/big_lossless.wav", addr.port());
        let pipeline = AudioPipeline::new();
        let meta = pipeline
            .load_file_prepared(&url, false)
            .expect("non-Range lossless stream should fall back to temp file cleanly");
        assert!(meta.is_lossless);
        assert!(pipeline.signal_path.lock().is_lossless);

        pipeline.start_decoding();
        pipeline.play();
        let deadline = std::time::Instant::now() + Duration::from_secs(3);
        while pipeline.is_prebuffering.load(Ordering::Relaxed) && std::time::Instant::now() < deadline {
            thread::sleep(Duration::from_millis(10));
        }
        assert!(!pipeline.is_prebuffering.load(Ordering::Relaxed));
        let mut out = vec![0.0f32; 4096];
        pipeline.read_output_samples(&mut out);
        let peak = out.iter().map(|s| s.abs()).fold(0.0f32, f32::max);
        assert!(peak > 0.05, "Expected audible lossless audio after non-Range fallback, peak={peak}");

        pipeline.stop();
        shutdown.store(true, Ordering::Relaxed);
    }
}
