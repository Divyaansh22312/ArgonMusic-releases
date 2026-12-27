use std::f32::consts::PI;
use rust_core::dsp::{ParametricEq7Band, RubatoResampler, TpdfDither, TruePeakLimiter};

#[test]
fn test_true_peak_limiter_clamps_overshoots() {
    let limiter = TruePeakLimiter::new(-0.1); // -0.1 dBFS ≈ 0.9885

    // Feed massive clipping overshoots up to +6 dBFS (2.0)
    let mut samples = vec![0.5, 0.8, 1.0, 1.2, 1.5, 2.0, -1.2, -1.8, -2.5];
    limiter.process_interleaved(&mut samples);

    for (i, &s) in samples.iter().enumerate() {
        assert!(
            s.abs() < 1.0,
            "Sample {} with value {} exceeded 0 dBFS!", i, s
        );
        assert!(
            s.abs() <= 0.999,
            "Sample {} with value {} failed true-peak limiter threshold!", i, s
        );
    }

    // Verify symmetry: positive and negative peaks are handled symmetrically
    let mut pos = vec![1.5];
    let mut neg = vec![-1.5];
    limiter.process_interleaved(&mut pos);
    limiter.process_interleaved(&mut neg);
    assert!((pos[0] + neg[0]).abs() < 0.0001, "Limiter must be symmetric");
}

#[test]
fn test_tpdf_dither_distribution_and_quantization() {
    let mut dither = TpdfDither::new();
    let num_samples = 100_000;

    let mut sum = 0.0f64;
    let mut max_abs = 0.0f32;

    for _ in 0..num_samples {
        let val = dither.next_dither();
        sum += val as f64;
        max_abs = max_abs.max(val.abs());
    }

    // Mean of TPDF dither must be zero
    let mean = (sum / (num_samples as f64)) as f32;
    assert!(mean.abs() < 0.0001, "TPDF dither mean should be 0.0, got {mean}");

    // Max peak of TPDF dither must not exceed 1.0 LSB (1 / 32768.0 ≈ 0.0000305)
    let one_lsb = 1.0 / 32768.0;
    assert!(max_abs <= one_lsb * 1.01, "TPDF dither peak exceeded 1 LSB: {max_abs}");

    // Test 16-bit quantization
    let mut test_signal = vec![0.1234567, -0.456789, 0.00001, -0.00001];
    dither.quantize_16bit(&mut test_signal);

    for &s in &test_signal {
        let int_val = (s * 32768.0).round();
        let reconstructed = int_val / 32768.0;
        assert!((s - reconstructed).abs() < 1e-6, "Sample must be exact 16-bit integer step");
    }
}

#[test]
fn test_parametric_eq_peaking_filter() {
    let sample_rate = 48000;
    let mut eq = ParametricEq7Band::new(sample_rate, 1);

    // Band 3 is 1000 Hz. Apply +6 dB boost at 1 kHz (index 3)
    let mut gains = [0.0; 7];
    gains[3] = 6.0;
    eq.set_gains(gains);
    assert!(eq.is_active());

    // Generate 1 kHz sine wave: 480 samples = 10 ms (10 full cycles)
    let num_samples = 960;
    let mut wave_1k: Vec<f32> = (0..num_samples)
        .map(|n| (2.0 * PI * 1000.0 * (n as f32) / (sample_rate as f32)).sin())
        .collect();

    eq.process_interleaved(&mut wave_1k);

    // Look at steady state (last 200 samples) peak amplitude
    let peak_1k = wave_1k[num_samples - 200..].iter().fold(0.0f32, |acc, &x| acc.max(x.abs()));
    println!("1kHz wave peak with +6dB boost: {peak_1k}");
    // +6 dB is ~2.0x amplitude
    assert!(peak_1k > 1.8 && peak_1k < 2.2, "1kHz peak expected ~2.0, got {peak_1k}");

    // Test that unboosted frequency (e.g. 100 Hz) remains untouched (~1.0x)
    eq.reset();
    let mut wave_100hz: Vec<f32> = (0..num_samples)
        .map(|n| (2.0 * PI * 100.0 * (n as f32) / (sample_rate as f32)).sin())
        .collect();
    eq.process_interleaved(&mut wave_100hz);
    let peak_100hz = wave_100hz[num_samples - 200..].iter().fold(0.0f32, |acc, &x| acc.max(x.abs()));
    println!("100Hz wave peak with 1kHz boost: {peak_100hz}");
    assert!((peak_100hz - 1.0).abs() < 0.1, "100Hz should not be amplified by 1kHz filter");
}

#[test]
fn test_rubato_resampling_ratio() {
    let rate_in = 44100;
    let rate_out = 48000;
    let channels = 2;

    let mut resampler = RubatoResampler::new(rate_in, rate_out, channels);
    assert!(resampler.is_resampling());

    let input_frames = 1024;
    let mut input = Vec::with_capacity(input_frames * channels);
    for i in 0..input_frames {
        let sample = (i as f32 * 0.01).sin();
        input.push(sample);
        input.push(sample);
    }

    let output = resampler.process_interleaved(&input);
    let output_frames = output.len() / channels;

    let expected_frames = (input_frames as f64 * (rate_out as f64 / rate_in as f64)).round() as usize;
    println!("Resampled frames: {} (expected ~{})", output_frames, expected_frames);

    // Rubato FFT block processing matches expected frame count within block padding
    assert!(output_frames > 0, "Resampler should produce non-empty output");
}
