use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{SampleRate, Stream, StreamConfig};
use crate::pipeline::AudioPipeline;

#[allow(dead_code)]
enum OutputStreamHandle {
    Cpal(Stream),
    #[cfg(windows)]
    WasapiExclusive(wasapi_exclusive::WasapiExclusiveStream),
    #[cfg(target_os = "android")]
    AndroidAudioTrack(android_audio::AndroidAudioTrackStream),
}

#[derive(Debug, Clone)]
pub struct AudioOutputDeviceInfo {
    pub id: String,
    pub name: String,
    pub device_type: String,
    pub is_default: bool,
    pub is_active: bool,
}

fn classify_device_type(name: &str) -> String {
    let lower = name.to_lowercase();
    if lower.contains("bluetooth")
        || lower.contains("airpods")
        || lower.contains("buds")
        || lower.contains("wh-")
        || lower.contains("wf-")
        || lower.contains("bose")
        || lower.contains("jbl")
        || lower.contains("hands-free")
    {
        "bluetooth".to_string()
    } else if lower.contains("usb") || lower.contains("dac") || lower.contains("fiio") || lower.contains("ifi") {
        "usb".to_string()
    } else if lower.contains("headphone") || lower.contains("headset") || lower.contains("earphone") {
        "headphones".to_string()
    } else if lower.contains("hdmi")
        || lower.contains("displayport")
        || lower.contains("nvidia")
        || lower.contains("amd high definition")
        || lower.contains("monitor")
        || lower.contains("tv")
    {
        "hdmi".to_string()
    } else {
        "speaker".to_string()
    }
}

pub fn list_output_devices(selected_id: Option<&str>, active_device_name: Option<&str>) -> Vec<AudioOutputDeviceInfo> {
    let sel = selected_id.unwrap_or("default");
    let is_auto = sel.is_empty() || sel == "default";

    #[cfg(target_os = "android")]
    {
        let mut devices = vec![AudioOutputDeviceInfo {
            id: "default".to_string(),
            name: "System Default".to_string(),
            device_type: "default".to_string(),
            is_default: true,
            is_active: is_auto,
        }];
        let raw_list = android_audio::list_android_output_devices();
        for entry in raw_list {
            let parts: Vec<&str> = entry.splitn(3, '|').collect();
            if parts.len() == 3 {
                let id = parts[0].to_string();
                let name = parts[1].to_string();
                let dtype = parts[2].to_string();
                let active = (!is_auto && sel == id)
                    || (is_auto && active_device_name.map(|a| a.eq_ignore_ascii_case(&name)).unwrap_or(false));
                devices.push(AudioOutputDeviceInfo {
                    id,
                    name,
                    device_type: dtype,
                    is_default: false,
                    is_active: active,
                });
            }
        }
        devices
    }

    #[cfg(not(target_os = "android"))]
    {
        let host = cpal::default_host();
        let default_name = host
            .default_output_device()
            .and_then(|d| d.name().ok())
            .unwrap_or_default();

        let mut devices = vec![AudioOutputDeviceInfo {
            id: "default".to_string(),
            name: if default_name.is_empty() {
                "System Default".to_string()
            } else {
                format!("System Default ({default_name})")
            },
            device_type: "default".to_string(),
            is_default: true,
            is_active: is_auto,
        }];

        let mut seen = std::collections::HashSet::new();
        if let Ok(iter) = host.output_devices() {
            for dev in iter {
                if let Ok(name) = dev.name() {
                    let trimmed = name.trim().to_string();
                    if trimmed.is_empty() || !seen.insert(trimmed.clone()) {
                        continue;
                    }
                    let is_def = !default_name.is_empty() && trimmed == default_name;
                    let active = (!is_auto && sel == trimmed)
                        || (is_auto && active_device_name.map(|a| a == trimmed).unwrap_or(is_def));
                    devices.push(AudioOutputDeviceInfo {
                        id: trimmed.clone(),
                        name: trimmed.clone(),
                        device_type: classify_device_type(&trimmed),
                        is_default: is_def,
                        is_active: active,
                    });
                }
            }
        }
        devices
    }
}

pub struct AudioOutput {
    _stream: OutputStreamHandle,
    pub device_id: String,
    pub device_name: String,
    pub followed_default: bool,
    pub sample_rate: u32,
    pub channels: u32,
    pub is_bit_perfect: bool,
    pub invalidated: Arc<AtomicBool>,
    #[cfg(target_os = "android")]
    usb_generation_at_open: i32,
}

// cpal::Stream on Windows holds an internal WASAPI COM pointer which is safe to hold in a Mutex across threads
unsafe impl Send for AudioOutput {}
unsafe impl Sync for AudioOutput {}

impl AudioOutput {
    #[inline]
    pub fn is_invalidated_or_device_changed(&self) -> bool {
        #[cfg(target_os = "android")]
        {
            if self.invalidated.load(Ordering::Relaxed) {
                return true;
            }
            if self.usb_generation_at_open > 0
                && android_audio::get_usb_generation() != self.usb_generation_at_open
            {
                return true;
            }
            false
        }
        #[cfg(not(target_os = "android"))]
        {
            if self.invalidated.load(Ordering::Relaxed) {
                return true;
            }
            if self.followed_default {
                if let Some(def_name) = cpal::default_host()
                    .default_output_device()
                    .and_then(|d| d.name().ok())
                {
                    if !def_name.is_empty() && def_name != self.device_name {
                        return true;
                    }
                }
            }
            false
        }
    }

    pub fn start(
        pipeline: Arc<AudioPipeline>,
        target_sample_rate: u32,
        target_channels: u32,
        prefer_bit_perfect: bool,
    ) -> Result<Self, String> {
        Self::start_with_device(pipeline, target_sample_rate, target_channels, prefer_bit_perfect, None)
    }

    pub fn start_with_device(
        pipeline: Arc<AudioPipeline>,
        target_sample_rate: u32,
        _target_channels: u32,
        prefer_bit_perfect: bool,
        preferred_device_id: Option<&str>,
    ) -> Result<Self, String> {
        let normalized_pref = preferred_device_id
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "default");

        #[cfg(target_os = "android")]
        {
            let prefer_16bit = pipeline.output_precision_16bit.load(Ordering::Relaxed);
            if let Some(dev_id_str) = normalized_pref {
                if let Ok(dev_id_int) = dev_id_str.parse::<i32>() {
                    if dev_id_int > 0 {
                        let invalidated = Arc::new(AtomicBool::new(false));
                        if let Ok(routed) = android_audio::AndroidAudioTrackStream::start_for_device(
                            pipeline.clone(),
                            dev_id_int,
                            if target_sample_rate > 0 { target_sample_rate } else { 48000 },
                            2,
                            prefer_16bit,
                            invalidated.clone(),
                        ) {
                            let rate = routed.sample_rate;
                            let ch = routed.channels;
                            let dev_name = routed.device_name.clone();
                            let bits = pcm_encoding_bit_depth(routed.encoding);
                            let note = routed.diagnostic_note.clone();
                            let gen = routed.usb_generation;
                            crate::audio_metrics::AUDIO_METRICS.set_output_format(
                                &dev_name,
                                rate,
                                ch,
                                routed.buffer_frames.max(512) as u32,
                                false,
                            );
                            pipeline.set_output_format(rate, ch, false, &dev_name);
                            {
                                let mut sp = pipeline.signal_path.lock();
                                sp.output_bit_depth = bits;
                                sp.status_note = note;
                            }
                            return Ok(Self {
                                _stream: OutputStreamHandle::AndroidAudioTrack(routed),
                                device_id: dev_id_str.to_string(),
                                device_name: dev_name,
                                followed_default: false,
                                sample_rate: rate,
                                channels: ch,
                                is_bit_perfect: false,
                                invalidated,
                                usb_generation_at_open: gen,
                            });
                        }
                    }
                }
            }

            // 1. Try Android USB DAC Bit-Perfect AudioTrack first when a USB DAC is connected
            let source_bit_depth = pipeline.signal_path.lock().source_bit_depth;
            if prefer_bit_perfect && target_sample_rate > 0 {
                let invalidated = Arc::new(AtomicBool::new(false));
                if let Ok(usb_stream) = android_audio::AndroidAudioTrackStream::start(
                    pipeline.clone(),
                    target_sample_rate,
                    2,
                    source_bit_depth,
                    true,
                    invalidated.clone(),
                ) {
                    let rate = usb_stream.sample_rate;
                    let ch = usb_stream.channels;
                    let dev_name = usb_stream.device_name.clone();
                    let is_bp = usb_stream.is_bit_perfect;
                    let bits = pcm_encoding_bit_depth(usb_stream.encoding);
                    let note = usb_stream.diagnostic_note.clone();
                    let gen = usb_stream.usb_generation;
                    crate::audio_metrics::AUDIO_METRICS.set_output_format(
                        &dev_name,
                        rate,
                        ch,
                        usb_stream.buffer_frames.max(512) as u32,
                        is_bp,
                    );
                    pipeline.set_output_format(rate, ch, is_bp, &dev_name);
                    {
                        let mut sp = pipeline.signal_path.lock();
                        sp.output_bit_depth = bits;
                        sp.is_exclusive_mode = usb_stream.is_mixer_bypassed;
                        sp.status_note = note;
                    }
                    return Ok(Self {
                        _stream: OutputStreamHandle::AndroidAudioTrack(usb_stream),
                        device_id: "default".to_string(),
                        device_name: dev_name,
                        followed_default: true,
                        sample_rate: rate,
                        channels: ch,
                        is_bit_perfect: is_bp,
                        invalidated,
                        usb_generation_at_open: gen,
                    });
                }
            } else {
                android_audio::clear_preferred_mixer_attributes();
            }

            // 2. Primary Android Media AudioTrack (USAGE_MEDIA / CONTENT_TYPE_MUSIC / PERFORMANCE_MODE_NONE):
            // Routes through the full Android media audio path so volume, dynamics, OEM speaker/headphone
            // tuning, and 16-bit PCM vs 32-bit Float encoding match native media players (never attenuated
            // by AAudio/Oboe LowLatency fast-mixer).
            let invalidated = Arc::new(AtomicBool::new(false));
            if let Ok(media_stream) = android_audio::AndroidAudioTrackStream::start_default(
                pipeline.clone(),
                if target_sample_rate > 0 { target_sample_rate } else { 48000 },
                2,
                prefer_16bit,
                invalidated.clone(),
            ) {
                let rate = media_stream.sample_rate;
                let ch = media_stream.channels;
                let dev_name = media_stream.device_name.clone();
                let bits = pcm_encoding_bit_depth(media_stream.encoding);
                let note = media_stream.diagnostic_note.clone();
                let gen = media_stream.usb_generation;
                crate::audio_metrics::AUDIO_METRICS.set_output_format(
                    &dev_name,
                    rate,
                    ch,
                    media_stream.buffer_frames.max(512) as u32,
                    false,
                );
                pipeline.set_output_format(rate, ch, false, &dev_name);
                {
                    let mut sp = pipeline.signal_path.lock();
                    sp.output_bit_depth = bits;
                    sp.status_note = note;
                }
                return Ok(Self {
                    _stream: OutputStreamHandle::AndroidAudioTrack(media_stream),
                    device_id: "default".to_string(),
                    device_name: dev_name,
                    followed_default: true,
                    sample_rate: rate,
                    channels: ch,
                    is_bit_perfect: false,
                    invalidated,
                    usb_generation_at_open: gen,
                });
            }

            // 3. Secondary fallback: cpal/Oboe if Media AudioTrack ever fails
            return Self::start_inner(pipeline, target_sample_rate, _target_channels, prefer_bit_perfect, None);
        }
        #[cfg(not(target_os = "android"))]
        Self::start_inner(pipeline, target_sample_rate, _target_channels, prefer_bit_perfect, normalized_pref)
    }

    fn start_inner(
        pipeline: Arc<AudioPipeline>,
        target_sample_rate: u32,
        _target_channels: u32,
        prefer_bit_perfect: bool,
        preferred_device_id: Option<&str>,
    ) -> Result<Self, String> {
        let host = cpal::default_host();
        let mut followed_default = preferred_device_id.is_none();
        let device = if let Some(pref_name) = preferred_device_id {
            host.output_devices()
                .ok()
                .and_then(|mut devs| {
                    devs.find(|d| d.name().ok().map(|n| n.trim() == pref_name).unwrap_or(false))
                })
                .or_else(|| {
                    followed_default = true;
                    host.default_output_device()
                })
                .or_else(|| host.output_devices().ok().and_then(|mut devs| devs.next()))
        } else {
            host.default_output_device()
                .or_else(|| host.output_devices().ok().and_then(|mut devs| devs.next()))
        }
        .ok_or_else(|| "No audio output device available".to_string())?;

        let device_name = device.name().unwrap_or_else(|_| "Default Audio Device".to_string());
        let resolved_device_id = if followed_default {
            "default".to_string()
        } else {
            device_name.clone()
        };

        let default_config = device
            .default_output_config()
            .map_err(|e| format!("Failed to query default audio config: {e}"))?;

        let invalidated = Arc::new(AtomicBool::new(false));
        let mut actual_channels = 2u32;

        // 1. On Windows, when Bit-Perfect is enabled and a file sample rate is known
        // (and using the default device), try genuine WASAPI Exclusive mode.
        #[cfg(windows)]
        if prefer_bit_perfect && target_sample_rate > 0 && followed_default {
            match wasapi_exclusive::WasapiExclusiveStream::start(
                pipeline.clone(),
                target_sample_rate,
                actual_channels,
                invalidated.clone(),
            ) {
                Ok(ex_stream) => {
                    let rate = ex_stream.sample_rate;
                    let ch = ex_stream.channels;
                    let bits = ex_stream.valid_bits;
                    let container_bits = ex_stream.container_bits;
                    let is_float = ex_stream.is_float;
                    let period_frames = ex_stream.period_frames;
                    crate::audio_metrics::AUDIO_METRICS.log(
                        "WASAPI_EXCLUSIVE_OPENED",
                        &format!(
                            "device='{}', sample_rate={}Hz, channels={}, format={}/{} float={}, period={}",
                            device_name, rate, ch, bits, container_bits, is_float, period_frames
                        ),
                    );
                    crate::playback_logger::log_playback(
                        "AUDIO_OUTPUT_STREAM_GRANTED",
                        &format!(
                            "backend=WASAPI_EXCLUSIVE, device='{}', sample_rate={}Hz, channels={}, valid_bits={}, bit_perfect=true",
                            device_name, rate, ch, bits
                        ),
                    );
                    crate::audio_metrics::AUDIO_METRICS.set_output_format(
                        &device_name,
                        rate,
                        ch,
                        period_frames,
                        true,
                    );
                    pipeline.set_output_format(rate, ch, true, &device_name);
                    {
                        let mut sp = pipeline.signal_path.lock();
                        sp.output_bit_depth = bits as u32;
                        sp.status_note = format!(
                            "WASAPI Exclusive Bit-Perfect active ({} Hz • {}-bit direct to DAC)",
                            rate, bits
                        );
                    }
                    return Ok(Self {
                        _stream: OutputStreamHandle::WasapiExclusive(ex_stream),
                        device_id: resolved_device_id,
                        device_name,
                        followed_default,
                        sample_rate: rate,
                        channels: ch,
                        is_bit_perfect: true,
                        invalidated,
                    });
                }
                Err(ex_err) => {
                    crate::playback_logger::log_playback(
                        "WASAPI_EXCLUSIVE_FALLBACK",
                        &format!("Exclusive {}Hz unavailable ({}), falling back to Shared Mode", target_sample_rate, ex_err),
                    );
                }
            }
        }

        // 1b. On Android, when Bit-Perfect is enabled and a USB DAC is connected,
        // open a dedicated Android AudioTrack matching the DAC's AudioMixerAttributes
        // (MIXER_BEHAVIOR_BIT_PERFECT on API 34+, exact sample rate & integer PCM encoding)
        // instead of cpal/oboe's Shared f32 stream which gets routed into the OEM mixer (e.g. 384kHz).
        #[cfg(target_os = "android")]
        {
            let source_bit_depth = pipeline.signal_path.lock().source_bit_depth;
            if prefer_bit_perfect && target_sample_rate > 0 {
                match android_audio::AndroidAudioTrackStream::start(
                    pipeline.clone(),
                    target_sample_rate,
                    actual_channels,
                    source_bit_depth,
                    true,
                    invalidated.clone(),
                ) {
                    Ok(usb_stream) => {
                        let rate = usb_stream.sample_rate;
                        let ch = usb_stream.channels;
                        let dev_name = usb_stream.device_name.clone();
                        let is_bp = usb_stream.is_bit_perfect;
                        let bits = pcm_encoding_bit_depth(usb_stream.encoding);
                        let note = usb_stream.diagnostic_note.clone();
                        let gen = usb_stream.usb_generation;
                        crate::audio_metrics::AUDIO_METRICS.log(
                            "ANDROID_USB_AUDIOTRACK_OPENED",
                            &format!(
                                "device='{}', sample_rate={}Hz, channels={}, encoding={}, bit_depth={}, bit_perfect={}, note='{}'",
                                dev_name, rate, ch, usb_stream.encoding, bits, is_bp, note
                            ),
                        );
                        crate::playback_logger::log_playback(
                            "AUDIO_OUTPUT_STREAM_GRANTED",
                            &format!(
                                "backend=ANDROID_USB_AUDIOTRACK, device='{}', sample_rate={}Hz, channels={}, bit_depth={}, bit_perfect={}",
                                dev_name, rate, ch, bits, is_bp
                            ),
                        );
                        crate::audio_metrics::AUDIO_METRICS.set_output_format(
                            &dev_name,
                            rate,
                            ch,
                            usb_stream.buffer_frames.max(512) as u32,
                            is_bp,
                        );
                        pipeline.set_output_format(rate, ch, is_bp, &dev_name);
                        {
                            let mut sp = pipeline.signal_path.lock();
                            sp.output_bit_depth = bits;
                            sp.is_exclusive_mode = usb_stream.is_mixer_bypassed;
                            sp.status_note = note;
                        }
                        return Ok(Self {
                            _stream: OutputStreamHandle::AndroidAudioTrack(usb_stream),
                            device_id: "default".to_string(),
                            device_name: dev_name,
                            followed_default: true,
                            sample_rate: rate,
                            channels: ch,
                            is_bit_perfect: is_bp,
                            invalidated,
                            usb_generation_at_open: gen,
                        });
                    }
                    Err(err) => {
                        crate::playback_logger::log_playback(
                            "ANDROID_USB_AUDIOTRACK_FALLBACK",
                            &format!("Direct USB AudioTrack unavailable ({}), falling back to cpal/Oboe", err),
                        );
                    }
                }
            } else {
                android_audio::clear_preferred_mixer_attributes();
            }
        }

        let supported_configs = device
            .supported_output_configs()
            .map_err(|e| format!("Failed to query supported configs: {e}"))?;

        let mut matched_rate = false;
        if target_sample_rate > 0 {
            for range in supported_configs {
                if range.min_sample_rate().0 <= target_sample_rate
                    && range.max_sample_rate().0 >= target_sample_rate
                {
                    matched_rate = true;
                    break;
                }
            }
        }

        // In shared mode:
        // - On Android, when Bit-Perfect is enabled and the hardware supports the file's sample rate
        //   (e.g., USB DAC or Android 14+ Bit-Perfect mixer), request target_sample_rate instead of
        //   blindly opening at default_config (which can lock USB DACs at 384 kHz).
        // - Otherwise open at default_config.sample_rate() and let Rubato handle high-precision resampling.
        let mut actual_sample_rate = if prefer_bit_perfect && matched_rate && target_sample_rate > 0 {
            target_sample_rate
        } else {
            default_config.sample_rate().0
        };

        let mut is_bit_perfect = prefer_bit_perfect
            && matched_rate
            && target_sample_rate > 0
            && (actual_sample_rate == target_sample_rate)
            && !cfg!(any(windows, target_os = "android")); // Windows requires WASAPI Exclusive; Android requires verified USB AudioTrack bit-perfect above

        // On Android, cpal::BufferSize::Default permits AAudio/OpenSL to use optimal hardware burst sizes
        let preferred_buffer_size = cpal::BufferSize::Default;

        let mut config = StreamConfig {
            channels: actual_channels as u16,
            sample_rate: SampleRate(actual_sample_rate),
            buffer_size: preferred_buffer_size,
        };

        let pipe_clone = pipeline.clone();
        let make_err_fn = || {
            let inv = invalidated.clone();
            move |err| {
                inv.store(true, Ordering::SeqCst);
                crate::crash_handler::append_crash_log("AUDIO_STREAM_ERROR", &format!("{err}"));
                eprintln!("Audio stream error: {err}");
            }
        };

        // Honor the user's 16-bit PCM vs 32-bit Float output precision preference cleanly
        let prefer_16bit = pipeline.output_precision_16bit.load(Ordering::Relaxed);
        let actual_output_bits: u32;

        let build_i16_stream = |cfg: &StreamConfig, p_i16: Arc<AudioPipeline>| {
            device.build_output_stream(
                cfg,
                move |data: &mut [i16], _: &cpal::OutputCallbackInfo| {
                    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                        thread_local! {
                            static MMCSS_I16: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
                            static I16_SCRATCH: std::cell::RefCell<Vec<f32>> = const { std::cell::RefCell::new(Vec::new()) };
                        }
                        MMCSS_I16.with(|init| {
                            if !init.get() {
                                crate::audio_metrics::set_audio_thread_priority();
                                init.set(true);
                            }
                        });
                        I16_SCRATCH.with(|cell| {
                            let mut scratch = cell.borrow_mut();
                            if scratch.len() < data.len() {
                                scratch.resize(data.len(), 0.0);
                            }
                            let slice = &mut scratch[..data.len()];
                            p_i16.read_output_samples(slice);
                            for (dst, &src) in data.iter_mut().zip(slice.iter()) {
                                *dst = (src * 32768.0).round().clamp(-32768.0, 32767.0) as i16;
                            }
                            crate::audio_metrics::AUDIO_METRICS.write_output_pcm(slice);
                        });
                    }));
                },
                make_err_fn(),
                None,
            )
        };

        // Try building output stream with multi-level fallbacks across sample rates, channels, and sample formats
        let stream = if prefer_16bit {
            let p_clone = pipe_clone.clone();
            let mut i16_res = build_i16_stream(&config, p_clone.clone());
            if i16_res.is_err() && actual_sample_rate != default_config.sample_rate().0 {
                actual_sample_rate = default_config.sample_rate().0;
                config.sample_rate = SampleRate(actual_sample_rate);
                is_bit_perfect = false;
                i16_res = build_i16_stream(&config, p_clone.clone());
            }
            if i16_res.is_err() && config.channels != default_config.channels() {
                actual_channels = default_config.channels() as u32;
                config.channels = default_config.channels();
                i16_res = build_i16_stream(&config, p_clone.clone());
            }
            match i16_res {
                Ok(s) => {
                    actual_output_bits = 16;
                    s
                }
                Err(_) => {
                    // Fallback to f32 carrier (pipeline still quantizes + TPDF dithers to 16-bit PCM)
                    actual_output_bits = 16;
                    device
                        .build_output_stream(
                            &config,
                            move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                                    p_clone.read_output_samples(data);
                                    crate::audio_metrics::AUDIO_METRICS.write_output_pcm(data);
                                }));
                            },
                            make_err_fn(),
                            None,
                        )
                        .map_err(|e| format!("Failed to build 16-bit audio output stream: {e}"))?
                }
            }
        } else {
            let p_clone = pipe_clone.clone();
            let mut stream_res = device.build_output_stream(
                &config,
                {
                    let p = p_clone.clone();
                    move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                        let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                            thread_local! {
                                static MMCSS_INITIALIZED: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
                            }
                            MMCSS_INITIALIZED.with(|init| {
                                if !init.get() {
                                    crate::audio_metrics::set_audio_thread_priority();
                                    init.set(true);
                                }
                            });
                            p.read_output_samples(data);
                            crate::audio_metrics::AUDIO_METRICS.write_output_pcm(data);
                        }));
                    }
                },
                make_err_fn(),
                None,
            );

            // Fallback 1: Try device default sample rate if different
            if stream_res.is_err() && actual_sample_rate != default_config.sample_rate().0 {
                crate::playback_logger::log_playback(
                    "OUTPUT_STREAM_FALLBACK_DEFAULT_RATE",
                    &format!("Retrying with default sample rate: {}Hz", default_config.sample_rate().0)
                );
                actual_sample_rate = default_config.sample_rate().0;
                config.sample_rate = SampleRate(actual_sample_rate);
                is_bit_perfect = false;
                stream_res = device.build_output_stream(
                    &config,
                    {
                        let p = p_clone.clone();
                        move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                                p.read_output_samples(data);
                                crate::audio_metrics::AUDIO_METRICS.write_output_pcm(data);
                            }));
                        }
                    },
                    make_err_fn(),
                    None,
                );
            }

            // Fallback 2: Try device default channels if different (e.g. mono output endpoints)
            if stream_res.is_err() && config.channels != default_config.channels() {
                crate::playback_logger::log_playback(
                    "OUTPUT_STREAM_FALLBACK_DEFAULT_CHANNELS",
                    &format!("Retrying with default channels: {}", default_config.channels())
                );
                actual_channels = default_config.channels() as u32;
                config.channels = default_config.channels();
                stream_res = device.build_output_stream(
                    &config,
                    {
                        let p = p_clone.clone();
                        move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                                p.read_output_samples(data);
                                crate::audio_metrics::AUDIO_METRICS.write_output_pcm(data);
                            }));
                        }
                    },
                    make_err_fn(),
                    None,
                );
            }

            // Fallback 3: Try i16 stream format for hardware HALs that don't support f32 PCM
            if stream_res.is_err() {
                crate::playback_logger::log_playback(
                    "OUTPUT_STREAM_FALLBACK_I16",
                    "Device rejected f32 stream format, falling back to native i16 PCM output"
                );
                actual_output_bits = 16;
                match build_i16_stream(&config, p_clone.clone()) {
                    Ok(s) => s,
                    Err(e) => {
                        return Err(format!("Failed to build audio output stream across all fallbacks: {e}"));
                    }
                }
            } else {
                actual_output_bits = 32;
                stream_res.map_err(|e| format!("Failed to build audio output stream: {e}"))?
            }
        };

        crate::audio_metrics::AUDIO_METRICS.set_output_format(
            &device_name,
            actual_sample_rate,
            actual_channels,
            512, // nominal period frames
            is_bit_perfect,
        );
        // Set pipeline output format BEFORE starting hardware callbacks so frame 0 uses the exact output clock
        pipeline.set_output_format(actual_sample_rate, actual_channels, is_bit_perfect, &device_name);
        {
            let mut sp = pipeline.signal_path.lock();
            sp.output_bit_depth = actual_output_bits;
        }

        stream.play().map_err(|e| format!("Failed to play stream: {e}"))?;

        crate::audio_metrics::AUDIO_METRICS.log(
            "AUDIO_OUTPUT_STREAM_OPENED",
            &format!(
                "device='{}', sample_rate={}Hz, channels={}, buffer_size={:?}, bit_perfect={}",
                device_name, actual_sample_rate, actual_channels, config.buffer_size, is_bit_perfect
            ),
        );
        crate::playback_logger::log_playback(
            "AUDIO_OUTPUT_STREAM_GRANTED",
            &format!(
                "device='{}', sample_rate={}Hz, channels={}, buffer_size={:?}, bit_perfect={}",
                device_name, actual_sample_rate, actual_channels, config.buffer_size, is_bit_perfect
            ),
        );

        if !matched_rate && prefer_bit_perfect {
            pipeline.signal_path.lock().status_note = format!(
                "Hardware resampled: Device default is {}Hz (Source: {}Hz)",
                actual_sample_rate, target_sample_rate
            );
        } else if cfg!(target_os = "android") && prefer_bit_perfect && !is_bit_perfect {
            pipeline.signal_path.lock().status_note = format!(
                "Android audio mixer active at {}Hz (Connect a USB DAC with Bit-Perfect HAL for direct output)",
                actual_sample_rate
            );
        }

        Ok(Self {
            _stream: OutputStreamHandle::Cpal(stream),
            device_id: resolved_device_id,
            device_name,
            followed_default,
            sample_rate: actual_sample_rate,
            channels: actual_channels,
            is_bit_perfect,
            invalidated,
            #[cfg(target_os = "android")]
            usb_generation_at_open: android_audio::get_usb_generation(),
        })
    }
}

#[cfg(windows)]
mod wasapi_exclusive {
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::thread::JoinHandle;
    use windows::core::GUID;
    use windows::Win32::Foundation::{CloseHandle, WAIT_OBJECT_0};
    use windows::Win32::Media::Audio::{
        AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED, AUDCLNT_SHAREMODE_EXCLUSIVE,
        AUDCLNT_STREAMFLAGS_EVENTCALLBACK, IAudioClient, IAudioRenderClient, IMMDevice,
        IMMDeviceEnumerator, MMDeviceEnumerator, WAVEFORMATEX, WAVEFORMATEXTENSIBLE,
        WAVEFORMATEXTENSIBLE_0, eConsole, eRender,
    };
    use windows::Win32::System::Com::{
        CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoUninitialize,
    };
    use windows::Win32::System::Threading::{CreateEventW, WaitForSingleObject};
    use crate::pipeline::AudioPipeline;

    const WAVE_FORMAT_EXTENSIBLE: u16 = 0xFFFE;
    const SPEAKER_FRONT_LEFT: u32 = 0x1;
    const SPEAKER_FRONT_RIGHT: u32 = 0x2;
    const KSDATAFORMAT_SUBTYPE_PCM: GUID =
        GUID::from_u128(0x00000001_0000_0010_8000_00aa00389b71);
    const KSDATAFORMAT_SUBTYPE_IEEE_FLOAT: GUID =
        GUID::from_u128(0x00000003_0000_0010_8000_00aa00389b71);

    pub struct WasapiExclusiveStream {
        stop_flag: Arc<AtomicBool>,
        handle: Option<JoinHandle<()>>,
        pub sample_rate: u32,
        pub channels: u32,
        pub valid_bits: u16,
        pub container_bits: u16,
        pub is_float: bool,
        pub period_frames: u32,
    }

    #[derive(Clone, Copy)]
    struct ReadyInfo {
        sample_rate: u32,
        channels: u32,
        valid_bits: u16,
        container_bits: u16,
        is_float: bool,
        period_frames: u32,
    }

    fn make_waveformat(
        sample_rate: u32,
        channels: u16,
        container_bits: u16,
        valid_bits: u16,
        is_float: bool,
    ) -> WAVEFORMATEXTENSIBLE {
        let block_align = channels * (container_bits / 8);
        let avg_bytes_per_sec = sample_rate * (block_align as u32);
        WAVEFORMATEXTENSIBLE {
            Format: WAVEFORMATEX {
                wFormatTag: WAVE_FORMAT_EXTENSIBLE,
                nChannels: channels,
                nSamplesPerSec: sample_rate,
                nAvgBytesPerSec: avg_bytes_per_sec,
                nBlockAlign: block_align,
                wBitsPerSample: container_bits,
                cbSize: 22,
            },
            Samples: WAVEFORMATEXTENSIBLE_0 {
                wValidBitsPerSample: valid_bits,
            },
            dwChannelMask: SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT,
            SubFormat: if is_float {
                KSDATAFORMAT_SUBTYPE_IEEE_FLOAT
            } else {
                KSDATAFORMAT_SUBTYPE_PCM
            },
        }
    }

    impl WasapiExclusiveStream {
        pub fn start(
            pipeline: Arc<AudioPipeline>,
            target_sample_rate: u32,
            channels: u32,
            invalidated: Arc<AtomicBool>,
        ) -> Result<Self, String> {
            let stop_flag = Arc::new(AtomicBool::new(false));
            let stop_clone = stop_flag.clone();
            let (tx, rx) = std::sync::mpsc::sync_channel::<Result<ReadyInfo, String>>(1);

            let join = std::thread::Builder::new()
                .name("argon_wasapi_ex".to_string())
                .spawn(move || {
                    unsafe {
                        let co_hr = CoInitializeEx(None, COINIT_MULTITHREADED);
                        let should_uninit = co_hr.is_ok();

                        let init_res = (|| -> Result<(ReadyInfo, IAudioClient, IAudioRenderClient, windows::Win32::Foundation::HANDLE), String> {
                            let enumerator: IMMDeviceEnumerator =
                                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                                    .map_err(|e| format!("CoCreateInstance MMDeviceEnumerator: {e}"))?;
                            let device: IMMDevice = enumerator
                                .GetDefaultAudioEndpoint(eRender, eConsole)
                                .map_err(|e| format!("GetDefaultAudioEndpoint: {e}"))?;

                            let mut audio_client: IAudioClient = device
                                .Activate(CLSCTX_ALL, None)
                                .map_err(|e| format!("Activate IAudioClient: {e}"))?;

                            // Candidate exclusive hardware formats at target_sample_rate
                            let ch = channels.max(1) as u16;
                            let candidates: &[(u16, u16, bool)] = &[
                                (32, 32, true),
                                (32, 32, false),
                                (32, 24, false),
                                (16, 16, false),
                            ];

                            let mut chosen: Option<(WAVEFORMATEXTENSIBLE, u16, u16, bool)> = None;
                            for &(container, valid, is_float) in candidates {
                                let wf = make_waveformat(target_sample_rate, ch, container, valid, is_float);
                                let hr = audio_client.IsFormatSupported(
                                    AUDCLNT_SHAREMODE_EXCLUSIVE,
                                    &wf.Format as *const WAVEFORMATEX,
                                    None,
                                );
                                if hr.0 == 0 {
                                    chosen = Some((wf, container, valid, is_float));
                                    break;
                                }
                            }

                            let (wf, container_bits, valid_bits, is_float) = chosen.ok_or_else(|| {
                                format!("Hardware endpoint does not expose {}Hz exclusive format", target_sample_rate)
                            })?;

                            let mut default_period: i64 = 0;
                            let mut min_period: i64 = 0;
                            let _ = audio_client.GetDevicePeriod(Some(&mut default_period), Some(&mut min_period));
                            let mut hns_period = default_period.max(min_period).max(100_000); // >=10ms

                            let mut init_result = audio_client.Initialize(
                                AUDCLNT_SHAREMODE_EXCLUSIVE,
                                AUDCLNT_STREAMFLAGS_EVENTCALLBACK,
                                hns_period,
                                hns_period,
                                &wf.Format as *const WAVEFORMATEX,
                                None,
                            );

                            if let Err(ref e) = init_result {
                                if e.code() == AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED {
                                    let frames = audio_client.GetBufferSize().unwrap_or(480);
                                    hns_period = ((10_000_000.0 * (frames as f64) / (target_sample_rate as f64)) + 0.5) as i64;
                                    audio_client = device
                                        .Activate(CLSCTX_ALL, None)
                                        .map_err(|e2| format!("Re-activate IAudioClient: {e2}"))?;
                                    init_result = audio_client.Initialize(
                                        AUDCLNT_SHAREMODE_EXCLUSIVE,
                                        AUDCLNT_STREAMFLAGS_EVENTCALLBACK,
                                        hns_period,
                                        hns_period,
                                        &wf.Format as *const WAVEFORMATEX,
                                        None,
                                    );
                                }
                            }

                            init_result.map_err(|e| format!("IAudioClient::Initialize exclusive: {e}"))?;

                            let event = CreateEventW(None, false, false, None)
                                .map_err(|e| format!("CreateEventW: {e}"))?;
                            if let Err(e) = audio_client.SetEventHandle(event) {
                                let _ = CloseHandle(event);
                                return Err(format!("SetEventHandle: {e}"));
                            }

                            let buffer_frames = audio_client
                                .GetBufferSize()
                                .map_err(|e| format!("GetBufferSize: {e}"))?;
                            let render_client: IAudioRenderClient = audio_client
                                .GetService()
                                .map_err(|e| format!("GetService IAudioRenderClient: {e}"))?;

                            // Pre-fill initial silent buffer before Start()
                            if let Ok(ptr) = render_client.GetBuffer(buffer_frames) {
                                let total_bytes = (buffer_frames as usize) * (ch as usize) * ((container_bits / 8) as usize);
                                std::ptr::write_bytes(ptr, 0, total_bytes);
                                let _ = render_client.ReleaseBuffer(buffer_frames, 0);
                            }

                            audio_client
                                .Start()
                                .map_err(|e| format!("IAudioClient::Start: {e}"))?;

                            Ok((
                                ReadyInfo {
                                    sample_rate: target_sample_rate,
                                    channels: ch as u32,
                                    valid_bits,
                                    container_bits,
                                    is_float,
                                    period_frames: buffer_frames,
                                },
                                audio_client,
                                render_client,
                                event,
                            ))
                        })();

                        match init_res {
                            Err(e) => {
                                let _ = tx.send(Err(e));
                                if should_uninit {
                                    CoUninitialize();
                                }
                            }
                            Ok((info, audio_client, render_client, event)) => {
                                crate::audio_metrics::set_audio_thread_priority();
                                let period_frames = info.period_frames;
                                let ch = info.channels as usize;
                                let container_bits = info.container_bits;
                                let is_float = info.is_float;
                                let _ = tx.send(Ok(info));

                                let mut scratch = vec![0.0f32; (period_frames as usize) * ch];
                                while !stop_clone.load(Ordering::Relaxed) {
                                    let wait = WaitForSingleObject(event, 120);
                                    if stop_clone.load(Ordering::Relaxed) {
                                        break;
                                    }
                                    if wait != WAIT_OBJECT_0 {
                                        continue;
                                    }
                                    match render_client.GetBuffer(period_frames) {
                                        Ok(ptr) => {
                                            pipeline.read_output_samples(&mut scratch);
                                            crate::audio_metrics::AUDIO_METRICS.write_output_pcm(&scratch);

                                            if is_float && container_bits == 32 {
                                                let dst = std::slice::from_raw_parts_mut(ptr as *mut f32, scratch.len());
                                                dst.copy_from_slice(&scratch);
                                            } else if !is_float && container_bits == 32 {
                                                let dst = std::slice::from_raw_parts_mut(ptr as *mut i32, scratch.len());
                                                let mask: i32 = if info.valid_bits == 24 { !0xFF_i32 } else { !0_i32 };
                                                for (d, &s) in dst.iter_mut().zip(scratch.iter()) {
                                                    let scaled = (s.clamp(-1.0, 1.0) as f64 * 2147483647.0).round() as i32;
                                                    *d = scaled & mask;
                                                }
                                            } else {
                                                let dst = std::slice::from_raw_parts_mut(ptr as *mut i16, scratch.len());
                                                for (d, &s) in dst.iter_mut().zip(scratch.iter()) {
                                                    *d = (s.clamp(-1.0, 1.0) * 32767.0).round() as i16;
                                                }
                                            }

                                            if let Err(err) = render_client.ReleaseBuffer(period_frames, 0) {
                                                let _ = err;
                                                invalidated.store(true, Ordering::SeqCst);
                                                break;
                                            }
                                        }
                                        Err(_) => {
                                            invalidated.store(true, Ordering::SeqCst);
                                            break;
                                        }
                                    }
                                }

                                let _ = audio_client.Stop();
                                drop(render_client);
                                drop(audio_client);
                                let _ = CloseHandle(event);
                                if should_uninit {
                                    CoUninitialize();
                                }
                            }
                        }
                    }
                })
                .map_err(|e| format!("Failed to spawn WASAPI exclusive thread: {e}"))?;

            let info = rx
                .recv()
                .map_err(|_| "WASAPI exclusive thread terminated before init".to_string())??;

            Ok(Self {
                stop_flag,
                handle: Some(join),
                sample_rate: info.sample_rate,
                channels: info.channels,
                valid_bits: info.valid_bits,
                container_bits: info.container_bits,
                is_float: info.is_float,
                period_frames: info.period_frames,
            })
        }
    }

    impl Drop for WasapiExclusiveStream {
        fn drop(&mut self) {
            self.stop_flag.store(true, Ordering::SeqCst);
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
        }
    }
}

#[allow(dead_code)]
const ANDROID_ENCODING_PCM_16BIT: i32 = 2;
#[allow(dead_code)]
const ANDROID_ENCODING_PCM_FLOAT: i32 = 4;
#[allow(dead_code)]
const ANDROID_ENCODING_PCM_24BIT_PACKED: i32 = 21;
#[allow(dead_code)]
const ANDROID_ENCODING_PCM_32BIT: i32 = 22;

#[allow(dead_code)]
fn pcm_encoding_bit_depth(encoding: i32) -> u32 {
    match encoding {
        ANDROID_ENCODING_PCM_16BIT => 16,
        ANDROID_ENCODING_PCM_24BIT_PACKED => 24,
        ANDROID_ENCODING_PCM_32BIT | ANDROID_ENCODING_PCM_FLOAT => 32,
        _ => 16,
    }
}

#[allow(dead_code)]
fn pcm_encoding_bytes_per_sample(encoding: i32) -> usize {
    match encoding {
        ANDROID_ENCODING_PCM_16BIT => 2,
        ANDROID_ENCODING_PCM_24BIT_PACKED => 3,
        ANDROID_ENCODING_PCM_32BIT | ANDROID_ENCODING_PCM_FLOAT => 4,
        _ => 2,
    }
}

#[allow(dead_code)]
fn pack_f32_to_pcm_bytes(samples: &[f32], encoding: i32, out: &mut [u8]) -> usize {
    match encoding {
        ANDROID_ENCODING_PCM_24BIT_PACKED => {
            let mut idx = 0usize;
            for &s in samples {
                let v = (s * 8_388_608.0).round().clamp(-8_388_608.0, 8_388_607.0) as i32;
                out[idx] = (v & 0xFF) as u8;
                out[idx + 1] = ((v >> 8) & 0xFF) as u8;
                out[idx + 2] = ((v >> 16) & 0xFF) as u8;
                idx += 3;
            }
            idx
        }
        ANDROID_ENCODING_PCM_32BIT => {
            let mut idx = 0usize;
            for &s in samples {
                let v = (s as f64 * 2_147_483_648.0)
                    .round()
                    .clamp(-2_147_483_648.0, 2_147_483_647.0) as i32;
                out[idx..idx + 4].copy_from_slice(&v.to_le_bytes());
                idx += 4;
            }
            idx
        }
        ANDROID_ENCODING_PCM_FLOAT => {
            let mut idx = 0usize;
            for &s in samples {
                let v = s.clamp(-1.0, 1.0);
                out[idx..idx + 4].copy_from_slice(&v.to_le_bytes());
                idx += 4;
            }
            idx
        }
        _ => {
            let mut idx = 0usize;
            for &s in samples {
                let v = (s * 32_768.0).round().clamp(-32_768.0, 32_767.0) as i16;
                out[idx..idx + 2].copy_from_slice(&v.to_le_bytes());
                idx += 2;
            }
            idx
        }
    }
}

#[cfg(target_os = "android")]
mod android_audio {
    use std::mem::ManuallyDrop;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, OnceLock};
    use std::thread::JoinHandle;
    use jni::objects::{GlobalRef, JClass, JIntArray, JObject, JString, JValue};
    use jni::sys::{jint, JNI_FALSE, JNI_TRUE};
    use jni::JavaVM;
    use crate::pipeline::AudioPipeline;
    use super::{pack_f32_to_pcm_bytes, pcm_encoding_bytes_per_sample};

    static BRIDGE_CLASS: OnceLock<GlobalRef> = OnceLock::new();

    fn get_vm_and_context() -> Result<(JavaVM, ManuallyDrop<JObject<'static>>), String> {
        let ctx = ndk_context::android_context();
        if ctx.vm().is_null() || ctx.context().is_null() {
            return Err("Android context not initialized".to_string());
        }
        let vm = unsafe { JavaVM::from_raw(ctx.vm().cast()) }
            .map_err(|e| format!("JavaVM::from_raw error: {e}"))?;
        let ctx_obj = ManuallyDrop::new(unsafe { JObject::from_raw(ctx.context().cast()) });
        Ok((vm, ctx_obj))
    }

    fn get_bridge_class<'a>(
        env: &mut jni::JNIEnv<'a>,
        ctx_obj: &JObject<'_>,
    ) -> Result<&'static GlobalRef, String> {
        if let Some(cached) = BRIDGE_CLASS.get() {
            return Ok(cached);
        }
        let class_loader = env
            .call_method(ctx_obj, "getClassLoader", "()Ljava/lang/ClassLoader;", &[])
            .map_err(|e| format!("getClassLoader failed: {e}"))?
            .l()
            .map_err(|e| format!("getClassLoader object failed: {e}"))?;
        let cls_name = env
            .new_string("com.argonmusic.argonmusic.AndroidAudioBridge")
            .map_err(|e| format!("new_string failed: {e}"))?;
        let cls_obj = env
            .call_method(
                &class_loader,
                "loadClass",
                "(Ljava/lang/String;)Ljava/lang/Class;",
                &[JValue::Object(&cls_name)],
            )
            .map_err(|e| format!("loadClass AndroidAudioBridge failed: {e}"))?
            .l()
            .map_err(|e| format!("loadClass object failed: {e}"))?;
        let global = env
            .new_global_ref(&cls_obj)
            .map_err(|e| format!("new_global_ref failed: {e}"))?;
        let _ = BRIDGE_CLASS.set(global);
        BRIDGE_CLASS
            .get()
            .ok_or_else(|| "Failed caching AndroidAudioBridge class".to_string())
    }

    pub fn clear_preferred_mixer_attributes() {
        let Ok((vm, ctx_obj)) = get_vm_and_context() else {
            return;
        };
        let Ok(mut env) = vm.attach_current_thread() else {
            return;
        };
        let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
            return;
        };
        let cls = <&JClass>::from(bridge.as_obj());
        let _ = env.call_static_method(
            cls,
            "clearPreferredMixerAttributes",
            "(Landroid/content/Context;)V",
            &[JValue::Object(&*ctx_obj)],
        );
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
        }
    }

    pub fn list_android_output_devices() -> Vec<String> {
        let Ok((vm, ctx_obj)) = get_vm_and_context() else {
            return Vec::new();
        };
        let Ok(mut env) = vm.attach_current_thread() else {
            return Vec::new();
        };
        let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
            return Vec::new();
        };
        let cls = <&JClass>::from(bridge.as_obj());
        let res = env.call_static_method(
            cls,
            "listOutputDevices",
            "(Landroid/content/Context;)[Ljava/lang/String;",
            &[JValue::Object(&*ctx_obj)],
        );
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return Vec::new();
        }
        let Ok(val) = res else {
            return Vec::new();
        };
        let Ok(arr_obj) = val.l() else {
            return Vec::new();
        };
        let arr = jni::objects::JObjectArray::from(arr_obj);
        let len = env.get_array_length(&arr).unwrap_or(0);
        let mut out = Vec::with_capacity(len.max(0) as usize);
        for i in 0..len {
            if let Ok(elem) = env.get_object_array_element(&arr, i) {
                let js = JString::from(elem);
                let parsed: Option<String> = env.get_string(&js).ok().map(|s| s.into());
                if let Some(s) = parsed {
                    out.push(s);
                }
            }
        }
        out
    }

    pub fn get_usb_generation() -> i32 {
        let Ok((vm, ctx_obj)) = get_vm_and_context() else {
            return 0;
        };
        let Ok(mut env) = vm.attach_current_thread() else {
            return 0;
        };
        let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
            return 0;
        };
        let cls = <&JClass>::from(bridge.as_obj());
        let res = env.call_static_method(
            cls,
            "getUsbGeneration",
            "(Landroid/content/Context;)I",
            &[JValue::Object(&*ctx_obj)],
        );
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return 0;
        }
        res.ok().and_then(|v| v.i().ok()).unwrap_or(0)
    }

    pub struct AndroidAudioTrackStream {
        handle: i32,
        stop_flag: Arc<AtomicBool>,
        thread: Option<JoinHandle<()>>,
        pub device_name: String,
        pub diagnostic_note: String,
        pub sample_rate: u32,
        pub channels: u32,
        pub encoding: i32,
        pub is_bit_perfect: bool,
        pub is_mixer_bypassed: bool,
        pub buffer_frames: i32,
        pub usb_generation: i32,
    }

    impl AndroidAudioTrackStream {
        pub fn is_tv_device() -> bool {
            let Ok((vm, ctx_obj)) = get_vm_and_context() else {
                return false;
            };
            let Ok(mut env) = vm.attach_current_thread() else {
                return false;
            };
            let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
                return false;
            };
            let cls = <&JClass>::from(bridge.as_obj());
            let res = env.call_static_method(
                cls,
                "isTvDevice",
                "(Landroid/content/Context;)Z",
                &[JValue::Object(&*ctx_obj)],
            );
            if env.exception_check().unwrap_or(false) {
                let _ = env.exception_clear();
                return false;
            }
            res.ok().and_then(|v| v.z().ok()).unwrap_or(false)
        }

        pub fn start(
            pipeline: Arc<AudioPipeline>,
            target_sample_rate: u32,
            target_channels: u32,
            source_bit_depth: u32,
            prefer_bit_perfect: bool,
            invalidated: Arc<AtomicBool>,
        ) -> Result<Self, String> {
            let (vm, ctx_obj) = get_vm_and_context()?;
            let mut env = vm
                .attach_current_thread()
                .map_err(|e| format!("JNI attach error: {e}"))?;
            let bridge = get_bridge_class(&mut env, &ctx_obj)?;
            let cls = <&JClass>::from(bridge.as_obj());

            let arr_obj = env
                .call_static_method(
                    cls,
                    "openUsbAudioTrack",
                    "(Landroid/content/Context;IIIZ)[I",
                    &[
                        JValue::Object(&*ctx_obj),
                        JValue::Int(target_sample_rate as jint),
                        JValue::Int(target_channels as jint),
                        JValue::Int(source_bit_depth as jint),
                        JValue::Bool(if prefer_bit_perfect { JNI_TRUE } else { JNI_FALSE }),
                    ],
                )
                .map_err(|e| {
                    if env.exception_check().unwrap_or(false) {
                        let _ = env.exception_clear();
                    }
                    format!("openUsbAudioTrack call failed: {e}")
                })?
                .l()
                .map_err(|e| format!("openUsbAudioTrack return failed: {e}"))?;

            let arr = JIntArray::from(arr_obj);
            let mut info = [0i32; 8];
            env.get_int_array_region(&arr, 0, &mut info)
                .map_err(|e| format!("get_int_array_region failed: {e}"))?;

            let handle = info[0];
            if handle <= 0 {
                return Err("No USB DAC AudioTrack available".to_string());
            }

            let sample_rate = info[1].max(8000) as u32;
            let channels = info[2].max(1) as u32;
            let encoding = info[3];
            let is_bit_perfect = info[4] == 1;
            let is_mixer_bypassed = info[5] == 1;
            let buffer_frames = info[6];
            let usb_generation = info[7];

            let get_str = |env: &mut jni::JNIEnv<'_>, method: &str, default: &str| -> String {
                env.call_static_method(
                    cls,
                    method,
                    "(I)Ljava/lang/String;",
                    &[JValue::Int(handle)],
                )
                .ok()
                .and_then(|v| v.l().ok())
                .and_then(|o| {
                    let js = JString::from(o);
                    env.get_string(&js).ok().map(|s| s.into())
                })
                .unwrap_or_else(|| default.to_string())
            };

            let device_name = get_str(&mut env, "getTrackDeviceName", "USB DAC");
            let diagnostic_note = get_str(&mut env, "getTrackDiagnosticNote", "");

            let played = env
                .call_static_method(cls, "playTrack", "(I)Z", &[JValue::Int(handle)])
                .map_err(|e| format!("playTrack call failed: {e}"))?
                .z()
                .unwrap_or(false);
            if !played {
                let _ = env.call_static_method(
                    cls,
                    "releaseTrack",
                    "(ILandroid/content/Context;Z)V",
                    &[
                        JValue::Int(handle),
                        JValue::Object(&*ctx_obj),
                        JValue::Bool(JNI_TRUE),
                    ],
                );
                return Err("AudioTrack.play() failed".to_string());
            }

            let stop_flag = Arc::new(AtomicBool::new(false));
            let stop_clone = stop_flag.clone();
            let inv_clone = invalidated;
            let pipe_clone = pipeline.clone();

            // Set output format BEFORE starting the audio thread so frame 0 uses exact hardware rate
            pipeline.set_output_format(sample_rate, channels, is_bit_perfect, &device_name);

            let join = std::thread::Builder::new()
                .name("argon_android_usb_audio".to_string())
                .spawn(move || {
                    crate::audio_metrics::set_audio_thread_priority();

                    let Ok((vm, ctx_obj)) = get_vm_and_context() else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let Ok(mut env) = vm.attach_current_thread() else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let cls = <&JClass>::from(bridge.as_obj());

                    let frames_per_chunk = ((sample_rate as usize) / 50).clamp(512, 4096);
                    let total_samples = frames_per_chunk * (channels as usize);
                    let bytes_per_sample = pcm_encoding_bytes_per_sample(encoding);
                    let mut f32_buf = vec![0.0f32; total_samples];
                    let mut pcm_bytes = vec![0u8; total_samples * bytes_per_sample];

                    let direct_buf = match unsafe {
                        env.new_direct_byte_buffer(pcm_bytes.as_mut_ptr(), pcm_bytes.len())
                    } {
                        Ok(b) => b,
                        Err(_) => {
                            inv_clone.store(true, Ordering::SeqCst);
                            return;
                        }
                    };
                    let global_buf = match env.new_global_ref(&direct_buf) {
                        Ok(g) => g,
                        Err(_) => {
                            inv_clone.store(true, Ordering::SeqCst);
                            return;
                        }
                    };
                    drop(direct_buf);

                    let mut iter_count: u32 = 0;
                    while !stop_clone.load(Ordering::Relaxed) {
                        pipe_clone.read_output_samples(&mut f32_buf);
                        crate::audio_metrics::AUDIO_METRICS.write_output_pcm(&f32_buf);

                        let byte_len = pack_f32_to_pcm_bytes(&f32_buf, encoding, &mut pcm_bytes);
                        let res = env.call_static_method(
                            cls,
                            "writeTrack",
                            "(ILjava/nio/ByteBuffer;I)I",
                            &[
                                JValue::Int(handle),
                                JValue::Object(global_buf.as_obj()),
                                JValue::Int(byte_len as jint),
                            ],
                        );

                        if env.exception_check().unwrap_or(false) {
                            let _ = env.exception_clear();
                            inv_clone.store(true, Ordering::SeqCst);
                            break;
                        }

                        match res {
                            Ok(val) => {
                                let written = val.i().unwrap_or(-1);
                                if written < 0 {
                                    inv_clone.store(true, Ordering::SeqCst);
                                    break;
                                }
                                if written == 0 {
                                    std::thread::sleep(std::time::Duration::from_millis(15));
                                }
                            }
                            Err(_) => {
                                inv_clone.store(true, Ordering::SeqCst);
                                break;
                            }
                        }

                        iter_count = iter_count.wrapping_add(1);
                        if iter_count % 40 == 0 && !stop_clone.load(Ordering::Relaxed) {
                            let still_valid = env
                                .call_static_method(
                                    cls,
                                    "isUsbTrackValid",
                                    "(I)Z",
                                    &[JValue::Int(handle)],
                                )
                                .ok()
                                .and_then(|v| v.z().ok())
                                .unwrap_or(true);
                            if !still_valid {
                                inv_clone.store(true, Ordering::SeqCst);
                                break;
                            }
                        }
                    }
                })
                .map_err(|e| format!("Failed spawning Android USB audio thread: {e}"))?;

            Ok(Self {
                handle,
                stop_flag,
                thread: Some(join),
                device_name,
                diagnostic_note,
                sample_rate,
                channels,
                encoding,
                is_bit_perfect,
                is_mixer_bypassed,
                buffer_frames,
                usb_generation,
            })
        }

        pub fn start_default(
            pipeline: Arc<AudioPipeline>,
            target_sample_rate: u32,
            target_channels: u32,
            prefer_16bit: bool,
            invalidated: Arc<AtomicBool>,
        ) -> Result<Self, String> {
            Self::start_with_kotlin_method(
                pipeline,
                None,
                target_sample_rate,
                target_channels,
                prefer_16bit,
                invalidated,
            )
        }

        pub fn start_for_device(
            pipeline: Arc<AudioPipeline>,
            device_id: i32,
            target_sample_rate: u32,
            target_channels: u32,
            prefer_16bit: bool,
            invalidated: Arc<AtomicBool>,
        ) -> Result<Self, String> {
            Self::start_with_kotlin_method(
                pipeline,
                Some(device_id),
                target_sample_rate,
                target_channels,
                prefer_16bit,
                invalidated,
            )
        }

        fn start_with_kotlin_method(
            pipeline: Arc<AudioPipeline>,
            device_id: Option<i32>,
            target_sample_rate: u32,
            target_channels: u32,
            prefer_16bit: bool,
            invalidated: Arc<AtomicBool>,
        ) -> Result<Self, String> {
            let (vm, ctx_obj) = get_vm_and_context()?;
            let mut env = vm
                .attach_current_thread()
                .map_err(|e| format!("JNI attach error: {e}"))?;
            let bridge = get_bridge_class(&mut env, &ctx_obj)?;
            let cls = <&JClass>::from(bridge.as_obj());
            let j_pref16 = if prefer_16bit { JNI_TRUE } else { JNI_FALSE };

            let arr_obj = if let Some(dev_id) = device_id {
                env.call_static_method(
                    cls,
                    "openAudioTrackForDevice",
                    "(Landroid/content/Context;IIIZ)[I",
                    &[
                        JValue::Object(&*ctx_obj),
                        JValue::Int(dev_id as jint),
                        JValue::Int(target_sample_rate as jint),
                        JValue::Int(target_channels as jint),
                        JValue::Bool(j_pref16),
                    ],
                )
            } else {
                env.call_static_method(
                    cls,
                    "openDefaultAudioTrack",
                    "(Landroid/content/Context;IIZ)[I",
                    &[
                        JValue::Object(&*ctx_obj),
                        JValue::Int(target_sample_rate as jint),
                        JValue::Int(target_channels as jint),
                        JValue::Bool(j_pref16),
                    ],
                )
            }
                .map_err(|e| {
                    if env.exception_check().unwrap_or(false) {
                        let _ = env.exception_clear();
                    }
                    format!("openAudioTrack call failed: {e}")
                })?
                .l()
                .map_err(|e| format!("openAudioTrack return failed: {e}"))?;

            let arr = JIntArray::from(arr_obj);
            let mut info = [0i32; 8];
            env.get_int_array_region(&arr, 0, &mut info)
                .map_err(|e| format!("get_int_array_region failed: {e}"))?;

            let handle = info[0];
            if handle <= 0 {
                return Err("Default Android AudioTrack unavailable".to_string());
            }

            let sample_rate = info[1].max(8000) as u32;
            let channels = info[2].max(1) as u32;
            let encoding = info[3];
            let buffer_frames = info[6];
            let usb_generation = info[7];

            let get_str = |env: &mut jni::JNIEnv<'_>, method: &str, default: &str| -> String {
                env.call_static_method(
                    cls,
                    method,
                    "(I)Ljava/lang/String;",
                    &[JValue::Int(handle)],
                )
                .ok()
                .and_then(|v| v.l().ok())
                .and_then(|o| {
                    let js = JString::from(o);
                    env.get_string(&js).ok().map(|s| s.into())
                })
                .unwrap_or_else(|| default.to_string())
            };

            let device_name = get_str(&mut env, "getTrackDeviceName", "Android Audio");
            let diagnostic_note = get_str(&mut env, "getTrackDiagnosticNote", "");

            let played = env
                .call_static_method(cls, "playTrack", "(I)Z", &[JValue::Int(handle)])
                .map_err(|e| format!("playTrack call failed: {e}"))?
                .z()
                .unwrap_or(false);
            if !played {
                let _ = env.call_static_method(
                    cls,
                    "releaseTrack",
                    "(ILandroid/content/Context;Z)V",
                    &[
                        JValue::Int(handle),
                        JValue::Object(&*ctx_obj),
                        JValue::Bool(JNI_FALSE),
                    ],
                );
                return Err("Default AudioTrack.play() failed".to_string());
            }

            let stop_flag = Arc::new(AtomicBool::new(false));
            let stop_clone = stop_flag.clone();
            let inv_clone = invalidated;
            let pipe_clone = pipeline.clone();

            // Set output format BEFORE starting the audio thread so frame 0 uses exact hardware rate
            pipeline.set_output_format(sample_rate, channels, false, &device_name);

            let join = std::thread::Builder::new()
                .name("argon_android_default_audio".to_string())
                .spawn(move || {
                    crate::audio_metrics::set_audio_thread_priority();

                    let Ok((vm, ctx_obj)) = get_vm_and_context() else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let Ok(mut env) = vm.attach_current_thread() else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) else {
                        inv_clone.store(true, Ordering::SeqCst);
                        return;
                    };
                    let cls = <&JClass>::from(bridge.as_obj());

                    let frames_per_chunk = ((sample_rate as usize) / 50).clamp(512, 4096);
                    let total_samples = frames_per_chunk * (channels as usize);
                    let bytes_per_sample = pcm_encoding_bytes_per_sample(encoding);
                    let mut f32_buf = vec![0.0f32; total_samples];
                    let mut pcm_bytes = vec![0u8; total_samples * bytes_per_sample];

                    let direct_buf = match unsafe {
                        env.new_direct_byte_buffer(pcm_bytes.as_mut_ptr(), pcm_bytes.len())
                    } {
                        Ok(b) => b,
                        Err(_) => {
                            inv_clone.store(true, Ordering::SeqCst);
                            return;
                        }
                    };
                    let global_buf = match env.new_global_ref(&direct_buf) {
                        Ok(g) => g,
                        Err(_) => {
                            inv_clone.store(true, Ordering::SeqCst);
                            return;
                        }
                    };
                    drop(direct_buf);

                    while !stop_clone.load(Ordering::Relaxed) {
                        pipe_clone.read_output_samples(&mut f32_buf);
                        crate::audio_metrics::AUDIO_METRICS.write_output_pcm(&f32_buf);

                        let byte_len = pack_f32_to_pcm_bytes(&f32_buf, encoding, &mut pcm_bytes);
                        let res = env.call_static_method(
                            cls,
                            "writeTrack",
                            "(ILjava/nio/ByteBuffer;I)I",
                            &[
                                JValue::Int(handle),
                                JValue::Object(global_buf.as_obj()),
                                JValue::Int(byte_len as jint),
                            ],
                        );

                        if env.exception_check().unwrap_or(false) {
                            let _ = env.exception_clear();
                            inv_clone.store(true, Ordering::SeqCst);
                            break;
                        }

                        match res {
                            Ok(val) => {
                                let written = val.i().unwrap_or(-1);
                                if written < 0 {
                                    inv_clone.store(true, Ordering::SeqCst);
                                    break;
                                }
                                if written == 0 {
                                    std::thread::sleep(std::time::Duration::from_millis(15));
                                }
                            }
                            Err(_) => {
                                inv_clone.store(true, Ordering::SeqCst);
                                break;
                            }
                        }
                    }
                })
                .map_err(|e| format!("Failed spawning Android default audio thread: {e}"))?;

            Ok(Self {
                handle,
                stop_flag,
                thread: Some(join),
                device_name,
                diagnostic_note,
                sample_rate,
                channels,
                encoding,
                is_bit_perfect: false,
                is_mixer_bypassed: false,
                buffer_frames,
                usb_generation,
            })
        }
    }

    impl Drop for AndroidAudioTrackStream {
        fn drop(&mut self) {
            self.stop_flag.store(true, Ordering::SeqCst);
            if let Ok((vm, ctx_obj)) = get_vm_and_context() {
                if let Ok(mut env) = vm.attach_current_thread() {
                    if let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) {
                        let cls = <&JClass>::from(bridge.as_obj());
                        let _ = env.call_static_method(
                            cls,
                            "stopTrack",
                            "(I)V",
                            &[JValue::Int(self.handle)],
                        );
                        if env.exception_check().unwrap_or(false) {
                            let _ = env.exception_clear();
                        }
                    }
                }
            }
            if let Some(h) = self.thread.take() {
                let _ = h.join();
            }
            if let Ok((vm, ctx_obj)) = get_vm_and_context() {
                if let Ok(mut env) = vm.attach_current_thread() {
                    if let Ok(bridge) = get_bridge_class(&mut env, &ctx_obj) {
                        let cls = <&JClass>::from(bridge.as_obj());
                        let _ = env.call_static_method(
                            cls,
                            "releaseTrack",
                            "(ILandroid/content/Context;Z)V",
                            &[
                                JValue::Int(self.handle),
                                JValue::Object(&*ctx_obj),
                                JValue::Bool(JNI_TRUE),
                            ],
                        );
                        if env.exception_check().unwrap_or(false) {
                            let _ = env.exception_clear();
                        }
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod android_pcm_pack_tests {
    use super::*;

    #[test]
    fn pack_16bit_roundtrip_bit_exact() {
        let samples = [-1.0f32, -0.5, 0.0, 0.5, 32767.0 / 32768.0];
        let mut out = vec![0u8; samples.len() * 2];
        let n = pack_f32_to_pcm_bytes(&samples, ANDROID_ENCODING_PCM_16BIT, &mut out);
        assert_eq!(n, 10);
        assert_eq!(i16::from_le_bytes([out[0], out[1]]), -32768);
        assert_eq!(i16::from_le_bytes([out[2], out[3]]), -16384);
        assert_eq!(i16::from_le_bytes([out[4], out[5]]), 0);
        assert_eq!(i16::from_le_bytes([out[6], out[7]]), 16384);
        assert_eq!(i16::from_le_bytes([out[8], out[9]]), 32767);
    }

    #[test]
    fn pack_24bit_packed_le_roundtrip() {
        let samples = [-1.0f32, 0.0, 8_388_607.0 / 8_388_608.0];
        let mut out = vec![0u8; samples.len() * 3];
        let n = pack_f32_to_pcm_bytes(&samples, ANDROID_ENCODING_PCM_24BIT_PACKED, &mut out);
        assert_eq!(n, 9);
        // -8388608 = 0x800000 in 24-bit signed LE: [0x00, 0x00, 0x80]
        assert_eq!(&out[0..3], &[0x00, 0x00, 0x80]);
        assert_eq!(&out[3..6], &[0x00, 0x00, 0x00]);
        // +8388607 = 0x7FFFFF in 24-bit signed LE: [0xFF, 0xFF, 0x7F]
        assert_eq!(&out[6..9], &[0xFF, 0xFF, 0x7F]);
    }

    #[test]
    fn pack_32bit_le_roundtrip() {
        let samples = [-1.0f32, 0.0, 1.0];
        let mut out = vec![0u8; samples.len() * 4];
        let n = pack_f32_to_pcm_bytes(&samples, ANDROID_ENCODING_PCM_32BIT, &mut out);
        assert_eq!(n, 12);
        assert_eq!(i32::from_le_bytes([out[0], out[1], out[2], out[3]]), i32::MIN);
        assert_eq!(i32::from_le_bytes([out[4], out[5], out[6], out[7]]), 0);
        assert_eq!(i32::from_le_bytes([out[8], out[9], out[10], out[11]]), i32::MAX);
    }
}
