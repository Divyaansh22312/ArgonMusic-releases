pub mod decoder;
pub mod pipeline;
pub mod output_win;
pub mod signal_path;
pub mod innertube;
pub mod dsp;
#[cfg(feature = "frb")]
pub mod api;
pub mod playback_logger;
pub mod crash_handler;
pub mod http_stream;
pub mod audio_metrics;
pub mod visualizer_tap;
pub mod discord_rpc;
pub mod karaoke_ai;
#[cfg(feature = "frb")]
mod frb_generated;

#[cfg(target_os = "android")]
static ANDROID_INIT_ONCE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

static WRITABLE_CACHE_DIR: std::sync::OnceLock<std::path::PathBuf> = std::sync::OnceLock::new();

/// Returns a writable temp/cache directory on all platforms (Android's `std::env::temp_dir()`
/// points to `/data/local/tmp`, which is unwritable by apps and causes EACCES).
pub fn get_writable_temp_dir() -> std::path::PathBuf {
    if let Some(dir) = WRITABLE_CACHE_DIR.get() {
        let _ = std::fs::create_dir_all(dir);
        return dir.clone();
    }
    std::env::temp_dir()
}

#[cfg(target_os = "android")]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_MainActivity_initAndroidContext(
    env: jni::JNIEnv,
    class: jni::objects::JClass,
    context: jni::objects::JObject,
) {
    init_android_context_internal(env, class, context);
}

#[cfg(target_os = "android")]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_MainActivity_initAndroidContext(
    env: jni::JNIEnv,
    class: jni::objects::JClass,
    context: jni::objects::JObject,
) {
    init_android_context_internal(env, class, context);
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_MainActivity_nativeStopPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::stop_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_ArgonMediaService_nativeStopPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::stop_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_MainActivity_nativeStopPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::stop_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_ArgonMediaService_nativeStopPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::stop_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_ArgonMediaService_nativeResumePlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::resume_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_ArgonMediaService_nativePausePlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::pause_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_argonmusic_ArgonMediaService_nativeSeekPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
    position_ms: jni::sys::jlong,
) {
    let _ = crate::api::player::seek_track(position_ms.max(0) as u64);
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_ArgonMediaService_nativeResumePlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::resume_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_ArgonMediaService_nativePausePlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) {
    let _ = crate::api::player::pause_track();
}

#[cfg(all(target_os = "android", feature = "frb"))]
#[no_mangle]
pub unsafe extern "C" fn Java_com_argonmusic_app_ArgonMediaService_nativeSeekPlayback(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
    position_ms: jni::sys::jlong,
) {
    let _ = crate::api::player::seek_track(position_ms.max(0) as u64);
}

#[cfg(target_os = "android")]
unsafe fn init_android_context_internal(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    context: jni::objects::JObject,
) {
    if ANDROID_INIT_ONCE.swap(true, std::sync::atomic::Ordering::SeqCst) {
        return;
    }
    if let Ok(vm) = env.get_java_vm() {
        if let Ok(global_ref) = env.new_global_ref(&context) {
            let vm_ptr = vm.get_java_vm_pointer() as *mut std::ffi::c_void;
            let context_ptr = global_ref.as_raw() as *mut std::ffi::c_void;
            std::mem::forget(global_ref);
            ndk_context::initialize_android_context(vm_ptr, context_ptr);
            log::info!("Initialized ndk_context with JavaVM {:?} and Context {:?}", vm_ptr, context_ptr);
        }
    }
    // Cache Android app's writable cacheDir so Rust never writes to /data/local/tmp
    if let Ok(cache_dir_val) = env.call_method(&context, "getCacheDir", "()Ljava/io/File;", &[]) {
        if let Ok(cache_dir_obj) = cache_dir_val.l() {
            if let Ok(path_val) = env.call_method(&cache_dir_obj, "getAbsolutePath", "()Ljava/lang/String;", &[]) {
                if let Ok(path_obj) = path_val.l() {
                    let jstr = jni::objects::JString::from(path_obj);
                    let maybe_s: Option<String> = env.get_string(&jstr).ok().map(Into::into);
                    if let Some(s) = maybe_s {
                        if !s.is_empty() {
                            let _ = WRITABLE_CACHE_DIR.set(std::path::PathBuf::from(s));
                        }
                    }
                }
            }
        }
    }
    if env.exception_check().unwrap_or(false) {
        let _ = env.exception_clear();
    }
}

/// Cross-platform C FFI helper used by Story Studio to extract a stereo 16-bit WAV audio clip
/// starting from the exact `start_ms` pause position for `duration_ms`.
/// Returns 0 on success, negative error code on failure.
///
/// # Safety
/// `input_ptr` and `out_wav_ptr` must be valid, non-null NUL-terminated C strings.
#[no_mangle]
pub unsafe extern "C" fn argon_extract_wav_clip(
    input_ptr: *const std::ffi::c_char,
    out_wav_ptr: *const std::ffi::c_char,
    start_ms: u64,
    duration_ms: u64,
) -> i32 {
    use std::ffi::CStr;
    use std::io::Write;

    if input_ptr.is_null() || out_wav_ptr.is_null() {
        return -1;
    }
    let input_str = match CStr::from_ptr(input_ptr).to_str() {
        Ok(s) => s,
        Err(_) => return -2,
    };
    let out_str = match CStr::from_ptr(out_wav_ptr).to_str() {
        Ok(s) => s,
        Err(_) => return -3,
    };

    let mut decoder = match crate::decoder::AudioDecoder::new(input_str) {
        Ok(d) => d,
        Err(_) => return -4,
    };

    let sample_rate = decoder.metadata.sample_rate.max(8000);
    let max_frames = ((sample_rate as u64 * duration_ms.clamp(2000, 30000)) / 1000) as usize;
    let max_samples = max_frames * 2; // stereo interleaved

    let collect_from_decoder = |dec: &mut crate::decoder::AudioDecoder, skip_initial_samples: usize| -> Vec<i16> {
        let mut out_pcm = Vec::with_capacity(max_samples.min(sample_rate as usize * 32));
        let mut to_skip = skip_initial_samples;
        while out_pcm.len() < max_samples {
            match dec.next_samples_f32() {
                Ok(Some(chunk)) => {
                    if chunk.is_empty() {
                        continue;
                    }
                    let mut start_idx = 0usize;
                    if to_skip > 0 {
                        if chunk.len() <= to_skip {
                            to_skip -= chunk.len();
                            continue;
                        }
                        start_idx = to_skip;
                        to_skip = 0;
                    }
                    let take = (max_samples - out_pcm.len()).min(chunk.len() - start_idx);
                    for &s in &chunk[start_idx..start_idx + take] {
                        out_pcm.push((s.clamp(-1.0, 1.0) * 32767.0).round() as i16);
                    }
                }
                Ok(None) => break,
                Err(_) => break,
            }
        }
        out_pcm
    };

    let mut samples_i16 = if start_ms > 0 && decoder.seek_ms(start_ms).is_ok() {
        collect_from_decoder(&mut decoder, 0)
    } else {
        Vec::new()
    };

    // Fallback: if seek_ms returned Err or yielded 0 samples (common on streams without index
    // tables or coarse seek near packet boundaries), reopen cleanly and fast-forward PCM frames.
    if samples_i16.is_empty() {
        let mut fresh = match crate::decoder::AudioDecoder::new(input_str) {
            Ok(d) => d,
            Err(_) => return -4,
        };
        let skip_samples = if start_ms > 0 {
            ((sample_rate as u64 * start_ms) / 1000) as usize * 2
        } else {
            0
        };
        samples_i16 = collect_from_decoder(&mut fresh, skip_samples);
        // If start_ms exceeded track length cleanly, clamp and capture tail from start instead of failing
        if samples_i16.is_empty() && start_ms > 0 {
            if let Ok(mut tail_dec) = crate::decoder::AudioDecoder::new(input_str) {
                samples_i16 = collect_from_decoder(&mut tail_dec, 0);
            }
        }
    }

    if samples_i16.is_empty() {
        return -8;
    }

    let mut file = match std::fs::File::create(out_str) {
        Ok(f) => f,
        Err(_) => return -5,
    };

    let data_bytes = (samples_i16.len() * 2) as u32;
    let riff_size = data_bytes + 36;
    let byte_rate = sample_rate * 2 * 2;
    let block_align: u16 = 4;
    let bits_per_sample: u16 = 16;

    let mut hdr = Vec::with_capacity(44);
    hdr.extend_from_slice(b"RIFF");
    hdr.extend_from_slice(&riff_size.to_le_bytes());
    hdr.extend_from_slice(b"WAVE");
    hdr.extend_from_slice(b"fmt ");
    hdr.extend_from_slice(&16u32.to_le_bytes());
    hdr.extend_from_slice(&1u16.to_le_bytes()); // PCM
    hdr.extend_from_slice(&2u16.to_le_bytes()); // Stereo
    hdr.extend_from_slice(&sample_rate.to_le_bytes());
    hdr.extend_from_slice(&byte_rate.to_le_bytes());
    hdr.extend_from_slice(&block_align.to_le_bytes());
    hdr.extend_from_slice(&bits_per_sample.to_le_bytes());
    hdr.extend_from_slice(b"data");
    hdr.extend_from_slice(&data_bytes.to_le_bytes());

    if file.write_all(&hdr).is_err() {
        return -6;
    }

    let mut pcm_bytes = Vec::with_capacity(samples_i16.len() * 2);
    for s in &samples_i16 {
        pcm_bytes.extend_from_slice(&s.to_le_bytes());
    }
    if file.write_all(&pcm_bytes).is_err() || file.flush().is_err() {
        return -7;
    }
    0
}

/// Initializes / downloads the MIT Open-Unmix UMX-HQ AI Karaoke ONNX model in the background
/// inside `models_dir_ptr`. Safe to call repeatedly; returns 0 immediately once spawned or ready.
///
/// # Safety
/// `models_dir_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn argon_karaoke_ai_prepare(models_dir_ptr: *const std::ffi::c_char) -> i32 {
    use std::ffi::CStr;
    if models_dir_ptr.is_null() {
        return -1;
    }
    let dir = match CStr::from_ptr(models_dir_ptr).to_str() {
        Ok(s) if !s.trim().is_empty() => s.trim().to_string(),
        _ => return -2,
    };
    if crate::karaoke_ai::KARAOKE_AI.is_ready() || crate::karaoke_ai::KARAOKE_AI.is_downloading() {
        return 0;
    }
    let _ = std::thread::Builder::new()
        .name("KaraokeAiModelPrep".to_string())
        .spawn(move || {
            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                if let Err(e) = crate::karaoke_ai::KARAOKE_AI.ensure_model_ready(&dir) {
                    crate::playback_logger::log_playback("KARAOKE_AI_PREP_ERROR", &e);
                }
            }));
        });
    0
}

/// Writes the current AI Karaoke engine status string (`"ready"`, `"downloading:<pct>"`,
/// `"not_downloaded"`, or `"error:<msg>"`) into `out_buf`. Returns written byte length.
///
/// # Safety
/// `out_buf` must be valid for `cap` writable bytes.
#[no_mangle]
pub unsafe extern "C" fn argon_karaoke_ai_status(
    out_buf: *mut std::ffi::c_char,
    cap: usize,
) -> i32 {
    if out_buf.is_null() || cap == 0 {
        return -1;
    }
    let status = crate::karaoke_ai::KARAOKE_AI.status();
    let bytes = status.as_bytes();
    let copy_len = bytes.len().min(cap - 1);
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_buf as *mut u8, copy_len);
    *(out_buf.add(copy_len)) = 0;
    copy_len as i32
}

/// Immediately releases the loaded ONNX Runtime karaoke session to reclaim memory.
#[no_mangle]
pub unsafe extern "C" fn argon_karaoke_ai_unload() -> i32 {
    crate::karaoke_ai::KARAOKE_AI.unload_model();
    0
}

#[cfg(test)]
mod story_clip_tests {
    use super::argon_extract_wav_clip;
    use std::ffi::CString;
    use std::io::Write;

    #[test]
    fn extract_wav_clip_starts_from_paused_offset() {
        let dir = std::env::temp_dir();
        let in_path = dir.join("argon_test_story_in.wav");
        let out_path = dir.join("argon_test_story_out.wav");

        let sr = 44100u32;
        let total_frames = sr as usize * 4; // 4 seconds
        let data_bytes = (total_frames * 4) as u32;
        let mut f = std::fs::File::create(&in_path).unwrap();
        f.write_all(b"RIFF").unwrap();
        f.write_all(&(data_bytes + 36).to_le_bytes()).unwrap();
        f.write_all(b"WAVEfmt ").unwrap();
        f.write_all(&16u32.to_le_bytes()).unwrap();
        f.write_all(&1u16.to_le_bytes()).unwrap();
        f.write_all(&2u16.to_le_bytes()).unwrap();
        f.write_all(&sr.to_le_bytes()).unwrap();
        f.write_all(&(sr * 4).to_le_bytes()).unwrap();
        f.write_all(&4u16.to_le_bytes()).unwrap();
        f.write_all(&16u16.to_le_bytes()).unwrap();
        f.write_all(b"data").unwrap();
        f.write_all(&data_bytes.to_le_bytes()).unwrap();

        // First 2 seconds: quiet (+500), last 2 seconds: loud (+12000)
        let mut buf = Vec::with_capacity(total_frames * 4);
        for i in 0..total_frames {
            let amp: i16 = if i < (sr as usize * 2) { 500 } else { 12000 };
            buf.extend_from_slice(&amp.to_le_bytes());
            buf.extend_from_slice(&amp.to_le_bytes());
        }
        f.write_all(&buf).unwrap();
        drop(f);

        let c_in = CString::new(in_path.to_str().unwrap()).unwrap();
        let c_out = CString::new(out_path.to_str().unwrap()).unwrap();
        let rc = unsafe { argon_extract_wav_clip(c_in.as_ptr(), c_out.as_ptr(), 2200, 2000) };
        assert_eq!(rc, 0, "argon_extract_wav_clip should succeed cleanly");

        let out_bytes = std::fs::read(&out_path).unwrap();
        assert!(out_bytes.len() > 44 + 44100 * 4, "should extract >= 1s of WAV PCM");
        let first_sample = i16::from_le_bytes([out_bytes[44], out_bytes[45]]);
        assert!(first_sample.abs() > 8000, "should start in loud 2.2s section, got {first_sample}");

        let _ = std::fs::remove_file(in_path);
        let _ = std::fs::remove_file(out_path);
    }
}
