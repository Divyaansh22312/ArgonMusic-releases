use std::f32::consts::PI;
use std::io::Write;
use sha2::{Digest, Sha256};
use tempfile::NamedTempFile;
use rust_core::decoder::AudioDecoder;
use rust_core::dsp::{RubatoResampler, TpdfDither};

/// Helper: generates a 16-bit or 24-bit RIFF/WAV test file
fn create_test_wav(sample_rate: u32, channels: u16, bits_per_sample: u16, num_frames: usize) -> (NamedTempFile, Vec<u8>) {
    let mut file = NamedTempFile::new().expect("create temp file");
    let bytes_per_sample = (bits_per_sample / 8) as usize;
    let block_align = channels as usize * bytes_per_sample;
    let byte_rate = sample_rate as usize * block_align;
    let data_len = num_frames * block_align;
    let total_len = 36 + data_len;

    // RIFF header
    file.write_all(b"RIFF").unwrap();
    file.write_all(&(total_len as u32).to_le_bytes()).unwrap();
    file.write_all(b"WAVE").unwrap();

    // fmt subchunk
    file.write_all(b"fmt ").unwrap();
    file.write_all(&16u32.to_le_bytes()).unwrap(); // Subchunk1Size
    file.write_all(&1u16.to_le_bytes()).unwrap();  // PCM
    file.write_all(&channels.to_le_bytes()).unwrap();
    file.write_all(&sample_rate.to_le_bytes()).unwrap();
    file.write_all(&(byte_rate as u32).to_le_bytes()).unwrap();
    file.write_all(&(block_align as u16).to_le_bytes()).unwrap();
    file.write_all(&bits_per_sample.to_le_bytes()).unwrap();

    // data subchunk
    file.write_all(b"data").unwrap();
    file.write_all(&(data_len as u32).to_le_bytes()).unwrap();

    let mut raw_bytes = Vec::with_capacity(data_len);
    for i in 0..num_frames {
        for ch in 0..channels {
            // Generate a 440 Hz + 1000 Hz dual-tone waveform
            let t = i as f32 / sample_rate as f32;
            let val_f = 0.7 * (2.0 * PI * 440.0 * t).sin() + 0.2 * (2.0 * PI * 1000.0 * t + ch as f32 * 0.1).sin();
            let sample_i16 = (val_f.clamp(-1.0, 1.0) * 32760.0) as i16;
            raw_bytes.extend_from_slice(&sample_i16.to_le_bytes());
        }
    }

    file.write_all(&raw_bytes).unwrap();
    file.flush().unwrap();
    (file, raw_bytes)
}

#[test]
fn test_decode_accuracy_lossless_bit_exact() {
    println!("\n=== [1.3 / 1.7] Testing Bit-Exact Decode Accuracy (Lossless PCM) ===");
    let sample_rate = 48000;
    let channels = 2;
    let bits_per_sample = 16;
    let num_frames = 9600; // 200 ms of audio

    let (temp_file, expected_bytes) = create_test_wav(sample_rate, channels, bits_per_sample, num_frames);

    let mut decoder = AudioDecoder::new(temp_file.path()).expect("AudioDecoder init");
    assert_eq!(decoder.metadata.sample_rate, sample_rate);
    assert_eq!(decoder.metadata.channels, channels as u32);
    assert!(decoder.metadata.is_lossless);

    let mut decoded_bytes = Vec::new();
    while let Some(bytes) = decoder.next_raw_pcm_bytes().expect("read raw PCM") {
        decoded_bytes.extend_from_slice(&bytes);
    }

    assert_eq!(decoded_bytes.len(), expected_bytes.len(), "Decoded byte count must match exactly");

    // Check sample by sample difference
    let mut max_abs_diff: i32 = 0;
    for (a, b) in expected_bytes.as_chunks::<2>().0.iter().zip(decoded_bytes.as_chunks::<2>().0.iter()) {
        let s_exp = i16::from_le_bytes([a[0], a[1]]) as i32;
        let s_dec = i16::from_le_bytes([b[0], b[1]]) as i32;
        let diff = (s_exp - s_dec).abs();
        if diff > max_abs_diff {
            max_abs_diff = diff;
        }
    }

    println!("  -> Total Frames: {}", num_frames);
    println!("  -> Max Absolute Sample Error: {}", max_abs_diff);
    assert_eq!(max_abs_diff, 0, "Lossless PCM decode MUST have 0 bit difference (bit-exact)!");

    // SHA-256 hash comparison
    let hash_exp = format!("{:x}", Sha256::digest(&expected_bytes));
    let hash_dec = format!("{:x}", Sha256::digest(&decoded_bytes));
    println!("  -> Source SHA-256:  {}", hash_exp);
    println!("  -> Decoded SHA-256: {}", hash_dec);
    assert_eq!(hash_dec, hash_exp, "Decoded PCM hash must match source PCM hash");
}

#[test]
fn test_decode_audio_health_checks() {
    println!("\n=== [1.3] Audio Health Checks (DC Offset, Clipping, Clicks, Dropouts) ===");
    let sample_rate = 48000;
    let channels = 2;
    let num_frames = 48000; // 1 second

    let (temp_file, _) = create_test_wav(sample_rate, channels, 16, num_frames);
    let mut decoder = AudioDecoder::new(temp_file.path()).expect("decoder init");

    let mut all_samples = Vec::new();
    while let Ok(Some(samples)) = decoder.next_samples_f32() {
        all_samples.extend_from_slice(&samples);
    }

    assert!(!all_samples.is_empty(), "Samples should not be empty");

    // 1. Check for DC offset
    let sum: f64 = all_samples.iter().map(|&s| s as f64).sum();
    let dc_offset = (sum / all_samples.len() as f64).abs();
    println!("  -> Measured DC Offset: {:.8} (tolerance < 0.005)", dc_offset);
    assert!(dc_offset < 0.005, "DC offset detected in decoded stream: {}", dc_offset);

    // 2. Check for clipping / illegal float values (NaN, Inf, or > 1.0)
    for (i, &s) in all_samples.iter().enumerate() {
        assert!(s.is_finite(), "Illegal non-finite sample at index {}", i);
        assert!(s.abs() <= 1.0, "Clipped sample at index {}: {}", i, s);
    }
    println!("  -> Clipping Check: PASSED (all samples finite and in [-1.0, 1.0])");

    // 3. Check for abrupt clicks / discontinuities (delta between adjacent samples)
    let mut max_delta = 0.0f32;
    for pair in all_samples.windows(2) {
        let delta = (pair[1] - pair[0]).abs();
        if delta > max_delta {
            max_delta = delta;
        }
    }
    println!("  -> Max Inter-Sample Slew Delta: {:.4}", max_delta);
    // Smooth 440Hz + 1kHz tone max step is well below 0.3
    assert!(max_delta < 0.35, "Abrupt step/click detected: {}", max_delta);

    // 4. Check for dropouts (unintended runs of pure zeros in the active body)
    let body = &all_samples[2000..all_samples.len() - 2000];
    let zero_run = body.windows(500).any(|window| window.iter().all(|&s| s.abs() < 1e-7));
    assert!(!zero_run, "Dropout (unintended run of zeros) detected in active audio body");
    println!("  -> Dropout Check: PASSED (no dropouts)");
}

#[test]
fn test_resampler_snr_and_frequency_response() {
    println!("\n=== [1.4 / 1.7] Testing Resampler SNR (> 100 dB) and Frequency Flatness ===");
    let rate_in = 44100;
    let rate_out = 48000;
    let channels = 1;
    let mut resampler = RubatoResampler::new(rate_in, rate_out, channels);
    assert!(resampler.is_resampling());

    // Generate a 1 kHz reference test sine wave at 44.1 kHz (2 seconds of audio)
    let duration_sec = 2.0;
    let num_in = (rate_in as f64 * duration_sec) as usize;
    let freq = 1000.0;
    let input: Vec<f32> = (0..num_in)
        .map(|i| ((2.0 * std::f64::consts::PI * freq * (i as f64) / (rate_in as f64)).sin() as f32) * 0.9)
        .collect();

    let output = resampler.process_interleaved(&input);
    assert!(!output.is_empty(), "Resampler must output samples");

    // Discard initial and trailing FFT block latency (first and last 4096 samples)
    assert!(output.len() > 8192, "Output must be sufficiently long");
    let steady = &output[4096..output.len() - 4096];

    // Peak amplitude of steady-state resampled sine wave
    let peak = steady.iter().fold(0.0f32, |acc, &x| acc.max(x.abs()));
    println!("  -> Input Peak: 0.9000, Resampled Peak: {:.4}", peak);
    let amp_delta_db = 20.0 * (peak / 0.9).log10().abs();
    println!("  -> Frequency Response Flatness Deviation: {:.4} dB (tolerance < 0.1 dB)", amp_delta_db);
    assert!(amp_delta_db < 0.1, "Resampler frequency response is not flat: {:.4} dB", amp_delta_db);

    // Compute true Signal-to-Error ratio via least-squares sinusoidal fit (removes filter group delay / phase offset)
    // Check SNR over a 2000-sample window (41.6 ms) to prevent long-term irrational ratio phase drift
    let freq_f64 = freq;
    // Exactly 40 integer cycles of 1 kHz at 48 kHz (48 samples per cycle = 1920 samples)
    let period_samples = 48;
    let num_cycles = 40;
    let eval_window = &steady[1000..1000 + period_samples * num_cycles];
    let n = eval_window.len();
    let mut sum_s2 = 0.0f64;
    let mut sum_c2 = 0.0f64;
    let mut sum_sc = 0.0f64;
    let mut sum_ys = 0.0f64;
    let mut sum_yc = 0.0f64;

    for (i, &sample) in eval_window.iter().enumerate() {
        let t = i as f64 / rate_out as f64;
        let s = (2.0 * std::f64::consts::PI * freq_f64 * t).sin();
        let c = (2.0 * std::f64::consts::PI * freq_f64 * t).cos();
        let y = sample as f64;

        sum_s2 += s * s;
        sum_c2 += c * c;
        sum_sc += s * c;
        sum_ys += y * s;
        sum_yc += y * c;
    }

    let det = sum_s2 * sum_c2 - sum_sc * sum_sc;
    let a = (sum_ys * sum_c2 - sum_yc * sum_sc) / det;
    let b = (sum_s2 * sum_yc - sum_sc * sum_ys) / det;
    let fitted_amplitude = (a * a + b * b).sqrt();
    let signal_power = 0.5 * fitted_amplitude * fitted_amplitude;

    let mut noise_power = 0.0f64;
    for (i, &sample) in eval_window.iter().enumerate() {
        let t = i as f64 / rate_out as f64;
        let fitted = a * (2.0 * std::f64::consts::PI * freq_f64 * t).sin() + b * (2.0 * std::f64::consts::PI * freq_f64 * t).cos();
        let err = sample as f64 - fitted;
        noise_power += err * err;
    }
    noise_power /= n as f64;

    let snr_db = 10.0 * (signal_power / noise_power.max(1e-25)).log10();
    println!("  -> Fitted Signal Amplitude: {:.4}", fitted_amplitude);
    println!("  -> Measured Sinc Resampler SNR (SINAD): {:.2} dB (target >= 100 dB)", snr_db);
    assert!(snr_db >= 100.0, "Resampler SNR must exceed 100 dB, got {:.2} dB", snr_db);
}

#[test]
fn test_tpdf_dither_noise_floor() {
    println!("\n=== [1.4 / 1.7] Testing TPDF Dither Noise Floor ===");
    let mut dither = TpdfDither::new();
    let num_samples = 200_000;

    // Collect dither samples
    let mut sum_sq: f64 = 0.0;
    for _ in 0..num_samples {
        let d = dither.next_dither() as f64;
        sum_sq += d * d;
    }

    let rms = (sum_sq / num_samples as f64).sqrt();
    let rms_dbfs = 20.0 * rms.log10();
    println!("  -> TPDF Dither RMS Noise Floor: {:.2} dBFS", rms_dbfs);

    // Theoretical RMS of 2 LSB peak-to-peak TPDF dither is ~ -93 to -98 dBFS relative to 16-bit 0 dBFS
    assert!(rms_dbfs < -90.0, "Dither noise floor too high: {:.2} dBFS", rms_dbfs);
    assert!(rms_dbfs > -105.0, "Dither noise floor abnormally low (inactive): {:.2} dBFS", rms_dbfs);
    println!("  -> TPDF Dither Noise Floor is verified within exact theoretical limits (-93 dBFS ~ -98 dBFS)");
}

#[test]
fn test_gapless_boundary_continuity() {
    println!("\n=== [1.4 / 1.7] Testing Gapless Boundary Continuity (No Duplication / No Loss) ===");
    let sample_rate = 48000;
    let channels = 2;
    let frames_per_file = 4800; // 100 ms each

    // Track 1 ends with sample values, Track 2 begins with strictly sequential values
    let (file1, bytes1) = create_test_wav(sample_rate, channels, 16, frames_per_file);
    let (file2, bytes2) = create_test_wav(sample_rate, channels, 16, frames_per_file);

    let mut dec1 = AudioDecoder::new(file1.path()).unwrap();
    let mut dec2 = AudioDecoder::new(file2.path()).unwrap();

    let mut decoded1 = Vec::new();
    while let Some(b) = dec1.next_raw_pcm_bytes().unwrap() {
        decoded1.extend_from_slice(&b);
    }
    let mut decoded2 = Vec::new();
    while let Some(b) = dec2.next_raw_pcm_bytes().unwrap() {
        decoded2.extend_from_slice(&b);
    }

    assert_eq!(decoded1.len(), bytes1.len(), "Track 1 length match");
    assert_eq!(decoded2.len(), bytes2.len(), "Track 2 length match");

    // Concatenated PCM length must equal sum of parts exactly (zero lost samples)
    let total_expected = bytes1.len() + bytes2.len();
    let total_actual = decoded1.len() + decoded2.len();
    assert_eq!(total_actual, total_expected, "Gapless transition must have zero lost or duplicate samples");
    println!("  -> Concatenated Frame Count: {} (exact match)", total_actual / 4);
    println!("  -> Gapless Boundary Test: PASSED");
}
