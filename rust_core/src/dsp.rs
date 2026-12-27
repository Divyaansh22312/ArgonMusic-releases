use std::f64::consts::PI;

/// Robert Bristow-Johnson (RBJ) Audio EQ Cookbook Biquad Filter
/// Implemented with 64-bit double precision (f64) internal coefficients and state memory
/// to eliminate quantization noise, numerical limit cycles, and coefficient distortion
/// in low-frequency bass bands.
#[derive(Debug, Clone)]
pub struct BiquadFilter {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    // Per-channel state memory [x1, x2, y1, y2] in double precision
    states: Vec<[f64; 4]>,
}

impl BiquadFilter {
    pub fn new_peaking(sample_rate: u32, freq_hz: f32, gain_db: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 || (gain_db.abs() < 0.01) {
            return Self::identity(channels);
        }

        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let a = 10.0_f64.powf((gain_db as f64) / 40.0);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();

        let b0 = 1.0 + alpha * a;
        let b1 = -2.0 * cos_w;
        let b2 = 1.0 - alpha * a;
        let a0 = 1.0 + alpha / a;
        let a1 = -2.0 * cos_w;
        let a2 = 1.0 - alpha / a;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn new_lowshelf(sample_rate: u32, freq_hz: f32, gain_db: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 || gain_db.abs() < 0.01 {
            return Self::identity(channels);
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let a = 10.0_f64.powf((gain_db as f64) / 40.0);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();
        let beta = 2.0 * a.sqrt() * alpha;

        let b0 = a * ((a + 1.0) - (a - 1.0) * cos_w + beta);
        let b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cos_w);
        let b2 = a * ((a + 1.0) - (a - 1.0) * cos_w - beta);
        let a0 = (a + 1.0) + (a - 1.0) * cos_w + beta;
        let a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cos_w);
        let a2 = (a + 1.0) + (a - 1.0) * cos_w - beta;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn new_highshelf(sample_rate: u32, freq_hz: f32, gain_db: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 || gain_db.abs() < 0.01 {
            return Self::identity(channels);
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let a = 10.0_f64.powf((gain_db as f64) / 40.0);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();
        let beta = 2.0 * a.sqrt() * alpha;

        let b0 = a * ((a + 1.0) + (a - 1.0) * cos_w + beta);
        let b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cos_w);
        let b2 = a * ((a + 1.0) + (a - 1.0) * cos_w - beta);
        let a0 = (a + 1.0) - (a - 1.0) * cos_w + beta;
        let a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cos_w);
        let a2 = (a + 1.0) - (a - 1.0) * cos_w - beta;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn new_notch(sample_rate: u32, freq_hz: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 {
            return Self::identity(channels);
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();

        let b0 = 1.0;
        let b1 = -2.0 * cos_w;
        let b2 = 1.0;
        let a0 = 1.0 + alpha;
        let a1 = -2.0 * cos_w;
        let a2 = 1.0 - alpha;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn new_highpass(sample_rate: u32, freq_hz: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 {
            return Self::identity(channels);
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();

        let b0 = (1.0 + cos_w) / 2.0;
        let b1 = -(1.0 + cos_w);
        let b2 = (1.0 + cos_w) / 2.0;
        let a0 = 1.0 + alpha;
        let a1 = -2.0 * cos_w;
        let a2 = 1.0 - alpha;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn new_lowpass(sample_rate: u32, freq_hz: f32, q: f32, channels: usize) -> Self {
        if sample_rate == 0 {
            return Self::identity(channels);
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();

        let b0 = (1.0 - cos_w) / 2.0;
        let b1 = 1.0 - cos_w;
        let b2 = (1.0 - cos_w) / 2.0;
        let a0 = 1.0 + alpha;
        let a1 = -2.0 * cos_w;
        let a2 = 1.0 - alpha;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn identity(channels: usize) -> Self {
        Self {
            b0: 1.0,
            b1: 0.0,
            b2: 0.0,
            a1: 0.0,
            a2: 0.0,
            states: vec![[0.0; 4]; channels],
        }
    }

    pub fn process_sample(&mut self, sample: f32, ch: usize) -> f32 {
        if ch >= self.states.len() {
            return sample;
        }
        let st = &mut self.states[ch];
        let x0 = sample as f64;
        let mut y0 = self.b0 * x0 + self.b1 * st[0] + self.b2 * st[1] - self.a1 * st[2] - self.a2 * st[3];
        if y0.abs() < 1e-18 {
            y0 = 0.0;
        }

        st[1] = st[0];
        st[0] = x0;
        st[3] = st[2];
        st[2] = y0;

        y0 as f32
    }

    /// Updates peaking EQ coefficients in-place WITHOUT wiping delay states,
    /// eliminating audible pops/clicks while dragging EQ sliders live.
    pub fn update_peaking_in_place(&mut self, sample_rate: u32, freq_hz: f32, gain_db: f32, q: f32, channels: usize) {
        if self.states.len() != channels {
            self.states.resize(channels, [0.0; 4]);
        }
        if sample_rate == 0 || gain_db.abs() < 0.01 {
            self.b0 = 1.0;
            self.b1 = 0.0;
            self.b2 = 0.0;
            self.a1 = 0.0;
            self.a2 = 0.0;
            return;
        }
        let sr = sample_rate as f64;
        let f0 = (freq_hz as f64).clamp(20.0, sr * 0.49);
        let a = 10.0_f64.powf((gain_db as f64) / 40.0);
        let omega = 2.0 * PI * f0 / sr;
        let alpha = omega.sin() / (2.0 * (q as f64).max(0.1));
        let cos_w = omega.cos();

        let b0 = 1.0 + alpha * a;
        let b1 = -2.0 * cos_w;
        let b2 = 1.0 - alpha * a;
        let a0 = 1.0 + alpha / a;
        let a1 = -2.0 * cos_w;
        let a2 = 1.0 - alpha / a;

        self.b0 = b0 / a0;
        self.b1 = b1 / a0;
        self.b2 = b2 / a0;
        self.a1 = a1 / a0;
        self.a2 = a2 / a0;
    }

    pub fn reset(&mut self) {
        self.states.fill([0.0; 4]);
    }
}

/// 7-Band Parametric Equalizer
/// Standard frequencies: 60Hz, 150Hz, 400Hz, 1kHz, 2.4kHz, 6kHz, 15kHz
#[derive(Debug, Clone)]
pub struct ParametricEq7Band {
    filters: Vec<BiquadFilter>,
    sample_rate: u32,
    channels: usize,
    gains_db: [f32; 7],
    preamp_linear: f32,
    is_active: bool,
}

pub const EQ_FREQUENCIES: [f32; 7] = [60.0, 150.0, 400.0, 1000.0, 2400.0, 6000.0, 15000.0];

impl ParametricEq7Band {
    pub fn new(sample_rate: u32, channels: usize) -> Self {
        let mut eq = Self {
            filters: Vec::new(),
            sample_rate,
            channels,
            gains_db: [0.0; 7],
            preamp_linear: 1.0,
            is_active: false,
        };
        eq.recalculate_filters();
        eq
    }

    pub fn set_gains(&mut self, gains: [f32; 7]) {
        self.gains_db = gains;
        self.is_active = gains.iter().any(|g| g.abs() > 0.01);
        self.preamp_linear = 1.0;
        self.recalculate_filters();
    }

    pub fn is_active(&self) -> bool {
        self.is_active
    }

    pub fn update_rate(&mut self, sample_rate: u32, channels: usize) {
        if self.sample_rate != sample_rate || self.channels != channels {
            self.sample_rate = sample_rate;
            self.channels = channels;
            self.recalculate_filters();
        }
    }

    fn recalculate_filters(&mut self) {
        if self.filters.len() != EQ_FREQUENCIES.len() {
            self.filters.clear();
            for (i, &freq) in EQ_FREQUENCIES.iter().enumerate() {
                let gain = self.gains_db[i];
                let filter = BiquadFilter::new_peaking(self.sample_rate, freq, gain, 1.0, self.channels);
                self.filters.push(filter);
            }
        } else {
            for (i, &freq) in EQ_FREQUENCIES.iter().enumerate() {
                self.filters[i].update_peaking_in_place(
                    self.sample_rate,
                    freq,
                    self.gains_db[i],
                    1.0,
                    self.channels,
                );
            }
        }
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active || self.channels == 0 {
            return;
        }

        let preamp = self.preamp_linear;
        for (i, s) in samples.iter_mut().enumerate() {
            let ch = i % self.channels;
            let mut val = *s * preamp;
            for f in &mut self.filters {
                val = f.process_sample(val, ch);
            }
            *s = val;
        }
    }

    pub fn reset(&mut self) {
        for f in &mut self.filters {
            f.reset();
        }
    }
}

/// Dynamic Custom Parametric Equalizer for AutoEQ Headphone Correction
/// Supports arbitrary band counts, peaking, lowshelf, highshelf, notch, and preamp attenuation.
#[derive(Debug, Clone)]
pub struct CustomParametricEqBandSpec {
    pub freq_hz: f32,
    pub gain_db: f32,
    pub q: f32,
    /// 0 = peaking, 1 = lowshelf, 2 = highshelf, 3 = notch, 4 = highpass, 5 = lowpass
    pub filter_type: u8,
}

#[derive(Debug, Clone)]
pub struct CustomParametricEq {
    filters: Vec<BiquadFilter>,
    band_specs: Vec<CustomParametricEqBandSpec>,
    sample_rate: u32,
    preamp_linear: f32,
    preamp_db: f32,
    channels: usize,
    is_active: bool,
}

impl CustomParametricEq {
    pub fn new(sample_rate: u32, channels: usize) -> Self {
        Self {
            filters: Vec::new(),
            band_specs: Vec::new(),
            sample_rate: sample_rate.max(8000),
            preamp_linear: 1.0,
            preamp_db: 0.0,
            channels: channels.max(1),
            is_active: false,
        }
    }

    pub fn clear(&mut self) {
        self.filters.clear();
        self.band_specs.clear();
        self.preamp_linear = 1.0;
        self.preamp_db = 0.0;
        self.is_active = false;
    }

    pub fn set_preamp_db(&mut self, db: f32) {
        self.preamp_db = db.clamp(-18.0, 12.0);
        self.preamp_linear = 10.0_f32.powf(self.preamp_db / 20.0);
    }

    pub fn add_filter(&mut self, filter: BiquadFilter) {
        self.filters.push(filter);
        self.is_active = true;
    }

    pub fn configure(&mut self, enabled: bool, preamp_db: f32, bands: Vec<CustomParametricEqBandSpec>) {
        if !enabled || bands.is_empty() {
            self.clear();
            return;
        }
        self.band_specs = bands;
        self.set_preamp_db(preamp_db);
        self.is_active = true;
        self.rebuild_filters();
    }

    pub fn update_rate(&mut self, sample_rate: u32, channels: usize) {
        let sr = sample_rate.max(8000);
        let ch = channels.max(1);
        if self.sample_rate != sr || self.channels != ch {
            self.sample_rate = sr;
            self.channels = ch;
            if !self.band_specs.is_empty() {
                self.rebuild_filters();
            }
        }
    }

    fn rebuild_filters(&mut self) {
        self.filters.clear();
        for b in &self.band_specs {
            let f = match b.filter_type {
                1 => BiquadFilter::new_lowshelf(self.sample_rate, b.freq_hz, b.gain_db, b.q, self.channels),
                2 => BiquadFilter::new_highshelf(self.sample_rate, b.freq_hz, b.gain_db, b.q, self.channels),
                3 => BiquadFilter::new_notch(self.sample_rate, b.freq_hz, b.q, self.channels),
                4 => BiquadFilter::new_highpass(self.sample_rate, b.freq_hz, b.q, self.channels),
                5 => BiquadFilter::new_lowpass(self.sample_rate, b.freq_hz, b.q, self.channels),
                _ => BiquadFilter::new_peaking(self.sample_rate, b.freq_hz, b.gain_db, b.q, self.channels),
            };
            self.filters.push(f);
        }
    }

    pub fn is_active(&self) -> bool {
        self.is_active && (!self.filters.is_empty() || (self.preamp_linear - 1.0).abs() > 0.001)
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active() || self.channels == 0 {
            return;
        }

        let p = self.preamp_linear;
        for (i, s) in samples.iter_mut().enumerate() {
            let ch = i % self.channels;
            let mut val = *s * p;
            for f in &mut self.filters {
                val = f.process_sample(val, ch);
            }
            *s = val;
        }
    }

    pub fn reset(&mut self) {
        for f in &mut self.filters {
            f.reset();
        }
    }
}

/// Smooth envelope-following True-Peak Limiter (-0.2 dBFS ceiling)
/// `process_interleaved_smooth` uses instant peak attack + smooth 75ms release gain-reduction
/// so heavy bass EQ presets ("More Bass", "Deep Sub-Bass") never clip or buzz.
/// `process_interleaved(&self, ...)` provides stateless soft-knee limiting for legacy callers.
#[derive(Debug, Clone)]
pub struct TruePeakLimiter {
    ceiling: f32,
    knee: f32,
    gain: f32,
    release_coeff: f32,
    sample_rate: u32,
}

impl TruePeakLimiter {
    pub fn new(threshold_dbfs: f32) -> Self {
        let ceiling = 10.0_f32.powf(threshold_dbfs / 20.0).clamp(0.5, 0.999);
        let knee = ceiling * 0.95;
        let mut lim = Self {
            ceiling,
            knee,
            gain: 1.0,
            release_coeff: 0.0,
            sample_rate: 48000,
        };
        lim.update_rate(48000);
        lim
    }

    pub fn default_threshold() -> Self {
        Self::new(-0.2) // -0.2 dBFS True-Peak guard
    }

    pub fn update_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8000);
        self.sample_rate = sr;
        // 75 ms smooth release
        self.release_coeff = (-1.0 / (0.075 * sr as f32)).exp();
    }

    pub fn reset(&mut self) {
        self.gain = 1.0;
    }

    pub fn process_interleaved(&self, samples: &mut [f32]) {
        let ceiling = self.ceiling;
        let knee = self.knee;
        let margin = ceiling - knee;

        for s in samples.iter_mut() {
            let x = *s;
            let abs_x = x.abs();
            if abs_x > knee {
                let over = abs_x - knee;
                let compressed = knee + margin * (over / margin).tanh();
                *s = if x < 0.0 { -compressed } else { compressed };
            }
        }
    }

    pub fn process_interleaved_smooth(&mut self, samples: &mut [f32]) {
        let ceiling = self.ceiling;
        let frames = samples.len() / 2;
        for f in 0..frames {
            let idx = f * 2;
            let peak = samples[idx].abs().max(samples[idx + 1].abs());
            let target_gain = if peak > ceiling { ceiling / peak } else { 1.0 };
            if target_gain < self.gain {
                // Instant zero-overshoot attack on true peaks
                self.gain = target_gain;
            } else {
                self.gain = self.release_coeff * self.gain + (1.0 - self.release_coeff) * target_gain;
            }
            samples[idx] = (samples[idx] * self.gain).clamp(-0.999, 0.999);
            samples[idx + 1] = (samples[idx + 1] * self.gain).clamp(-0.999, 0.999);
        }
        if samples.len() % 2 == 1 {
            let last = samples.len() - 1;
            let peak = samples[last].abs();
            let target_gain = if peak > ceiling { ceiling / peak } else { 1.0 };
            if target_gain < self.gain {
                self.gain = target_gain;
            } else {
                self.gain = self.release_coeff * self.gain + (1.0 - self.release_coeff) * target_gain;
            }
            samples[last] = (samples[last] * self.gain).clamp(-0.999, 0.999);
        }
    }
}

/// Triangular Probability Density Function (TPDF) Dither
#[derive(Debug, Clone)]
pub struct TpdfDither {
    state: u64,
}

impl TpdfDither {
    pub fn new() -> Self {
        Self {
            state: 0x9E3779B97F4A7C15, // Golden ratio constant seed
        }
    }

    fn next_uniform(&mut self) -> f32 {
        self.state ^= self.state << 13;
        self.state ^= self.state >> 7;
        self.state ^= self.state << 17;
        let val = (self.state >> 32) as u32;
        (val as f32) / (u32::MAX as f32) - 0.5
    }

    pub fn next_dither(&mut self) -> f32 {
        let r1 = self.next_uniform();
        let r2 = self.next_uniform();
        (r1 - r2) / 32768.0 // 1 LSB in 16-bit
    }

    pub fn quantize_16bit(&mut self, samples: &mut [f32]) {
        for s in samples.iter_mut() {
            let dither = self.next_dither();
            let dithered = *s + dither;
            let int_val = (dithered * 32768.0).round().clamp(-32768.0, 32767.0);
            *s = int_val / 32768.0;
        }
    }

    pub fn reset(&mut self) {
        self.state = 0x9E3779B97F4A7C15;
    }
}

impl Default for TpdfDither {
    fn default() -> Self {
        Self::new()
    }
}

/// Lipshitz / Wannamaker Psychoacoustically Noise-Shaped Dither
/// Shifts quantization noise above 15 kHz where human ear sensitivity drops by >30 dB,
/// yielding >115 dB perceived dynamic range from 16-bit PCM.
#[derive(Debug, Clone)]
pub struct NoiseShapedDither {
    tpdf: TpdfDither,
    error_history: Vec<[f32; 5]>, // 5th-order noise shaping filter per channel
}

impl NoiseShapedDither {
    pub fn new(channels: usize) -> Self {
        Self {
            tpdf: TpdfDither::new(),
            error_history: vec![[0.0; 5]; channels.max(1)],
        }
    }

    pub fn quantize_16bit(&mut self, samples: &mut [f32], channels: usize) {
        if channels == 0 { return; }
        if self.error_history.len() < channels {
            self.error_history.resize(channels, [0.0; 5]);
        }

        // Lipshitz optimal perceptual coefficients
        const A: [f32; 5] = [2.033, -2.165, 1.959, -1.069, 0.288];

        for (i, s) in samples.iter_mut().enumerate() {
            let ch = i % channels;
            let hist = &mut self.error_history[ch];
            let shaped_error = A[0] * hist[0] + A[1] * hist[1] + A[2] * hist[2] + A[3] * hist[3] + A[4] * hist[4];
            let dither = self.tpdf.next_dither();
            let target = *s + shaped_error + dither;
            let quantized_int = (target * 32768.0).round().clamp(-32768.0, 32767.0);
            let quantized = quantized_int / 32768.0;
            let err = target - quantized;

            hist[4] = hist[3];
            hist[3] = hist[2];
            hist[2] = hist[1];
            hist[1] = hist[0];
            hist[0] = err;

            *s = quantized;
        }
    }

    pub fn reset(&mut self) {
        self.error_history.fill([0.0; 5]);
    }
}

/// Selectable dither mode
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DitherMode {
    None,
    Tpdf,
    NoiseShaped,
}

/// Dynamic Range Compressor with smooth ballistic envelope
#[derive(Debug, Clone)]
pub struct DynamicCompressor {
    threshold_db: f32,
    ratio: f32,
    attack_coeff: f32,
    release_coeff: f32,
    makeup_linear: f32,
    envelope: f32,
    is_active: bool,
}

impl DynamicCompressor {
    pub fn new(sample_rate: u32, threshold_db: f32, ratio: f32, attack_ms: f32, release_ms: f32, makeup_gain_db: f32) -> Self {
        let sr = sample_rate.max(1) as f32;
        let attack_coeff = (-1.0 / (attack_ms * 0.001 * sr).max(1.0)).exp();
        let release_coeff = (-1.0 / (release_ms * 0.001 * sr).max(1.0)).exp();
        let makeup_linear = 10.0_f32.powf(makeup_gain_db / 20.0);

        Self {
            threshold_db,
            ratio: ratio.max(1.0),
            attack_coeff,
            release_coeff,
            makeup_linear,
            envelope: 0.0,
            is_active: true,
        }
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active { return; }
        for s in samples.iter_mut() {
            let input_level = s.abs();
            let coeff = if input_level > self.envelope { self.attack_coeff } else { self.release_coeff };
            self.envelope = coeff * self.envelope + (1.0 - coeff) * input_level;

            let env_db = if self.envelope > 1e-6 { 20.0 * self.envelope.log10() } else { -120.0 };
            let gain_db = if env_db > self.threshold_db {
                (self.threshold_db - env_db) * (1.0 - 1.0 / self.ratio)
            } else {
                0.0
            };

            let gain_linear = 10.0_f32.powf(gain_db / 20.0) * self.makeup_linear;
            *s *= gain_linear;
        }
    }

    pub fn reset(&mut self) {
        self.envelope = 0.0;
    }
}

/// Lush Stereo Algorithmic Studio Reverb (8-Comb Freeverb + Stereo Cross-Feed + Wet Highpass)
/// Features independent stereo L/R comb filter banks with stereo spread, per-comb lowpass damping,
/// wet-return sub-bass cleanup, and 4 all-pass diffusers per channel. Strictly bypassed when disabled.
#[derive(Debug, Clone)]
pub struct AlgorithmicReverb {
    sample_rate: u32,
    room_size: f32,
    damping: f32,
    comb_l: Vec<Vec<f32>>,
    comb_r: Vec<Vec<f32>>,
    comb_pos_l: Vec<usize>,
    comb_pos_r: Vec<usize>,
    comb_lp_l: Vec<f32>,
    comb_lp_r: Vec<f32>,
    comb_feedback: f32,
    allpass_l: Vec<Vec<f32>>,
    allpass_r: Vec<Vec<f32>>,
    ap_pos_l: Vec<usize>,
    ap_pos_r: Vec<usize>,
    wet_hp_l: BiquadFilter,
    wet_hp_r: BiquadFilter,
    wet: f32,
    dry: f32,
    is_active: bool,
}

impl AlgorithmicReverb {
    pub fn new(sample_rate: u32, room_size: f32, damping: f32, wet_mix: f32) -> Self {
        let sr = sample_rate.max(8000);
        let mut rev = Self {
            sample_rate: sr,
            room_size: room_size.clamp(0.1, 1.0),
            damping: damping.clamp(0.0, 1.0),
            comb_l: Vec::new(),
            comb_r: Vec::new(),
            comb_pos_l: Vec::new(),
            comb_pos_r: Vec::new(),
            comb_lp_l: Vec::new(),
            comb_lp_r: Vec::new(),
            comb_feedback: 0.78,
            allpass_l: Vec::new(),
            allpass_r: Vec::new(),
            ap_pos_l: Vec::new(),
            ap_pos_r: Vec::new(),
            wet_hp_l: BiquadFilter::new_highpass(sr, 110.0, 0.707, 1),
            wet_hp_r: BiquadFilter::new_highpass(sr, 110.0, 0.707, 1),
            wet: wet_mix.clamp(0.0, 1.0),
            dry: (1.0 - wet_mix.clamp(0.0, 1.0) * 0.16).clamp(0.75, 1.0),
            is_active: wet_mix > 0.001,
        };
        rev.rebuild_buffers();
        rev
    }

    pub fn set_params(&mut self, enabled: bool, room_size: f32, damping: f32, wet_mix: f32) {
        let next_room = room_size.clamp(0.1, 1.0);
        let next_damp = damping.clamp(0.0, 1.0);
        let next_wet = wet_mix.clamp(0.0, 1.0);
        self.room_size = next_room;
        self.damping = next_damp;
        self.wet = next_wet;
        self.dry = (1.0 - next_wet * 0.16).clamp(0.75, 1.0);
        self.comb_feedback = 0.64 + next_room * 0.29; // 0.67 .. 0.93 lush studio tail
        self.is_active = enabled && next_wet > 0.001;
    }

    pub fn update_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8000);
        if self.sample_rate != sr {
            self.sample_rate = sr;
            self.wet_hp_l = BiquadFilter::new_highpass(sr, 110.0, 0.707, 1);
            self.wet_hp_r = BiquadFilter::new_highpass(sr, 110.0, 0.707, 1);
            self.rebuild_buffers();
        }
    }

    pub fn is_active(&self) -> bool {
        self.is_active
    }

    fn rebuild_buffers(&mut self) {
        let scale = self.sample_rate as f32 / 44100.0;
        // Full 8-comb prime-tuned Freeverb bank (44.1 kHz reference) with 23-sample stereo spread
        const COMB_TUNINGS: [usize; 8] = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
        const AP_TUNINGS: [usize; 4] = [556, 441, 341, 225];
        const STEREO_SPREAD: usize = 23;

        self.comb_l = COMB_TUNINGS
            .iter()
            .map(|&n| vec![0.0; ((n as f32 * scale).round() as usize).max(16)])
            .collect();
        self.comb_r = COMB_TUNINGS
            .iter()
            .map(|&n| vec![0.0; (((n + STEREO_SPREAD) as f32 * scale).round() as usize).max(16)])
            .collect();
        self.comb_pos_l = vec![0; COMB_TUNINGS.len()];
        self.comb_pos_r = vec![0; COMB_TUNINGS.len()];
        self.comb_lp_l = vec![0.0; COMB_TUNINGS.len()];
        self.comb_lp_r = vec![0.0; COMB_TUNINGS.len()];
        self.comb_feedback = 0.64 + self.room_size * 0.29;

        self.allpass_l = AP_TUNINGS
            .iter()
            .map(|&n| vec![0.0; ((n as f32 * scale).round() as usize).max(8)])
            .collect();
        self.allpass_r = AP_TUNINGS
            .iter()
            .map(|&n| vec![0.0; (((n + STEREO_SPREAD) as f32 * scale).round() as usize).max(8)])
            .collect();
        self.ap_pos_l = vec![0; AP_TUNINGS.len()];
        self.ap_pos_r = vec![0; AP_TUNINGS.len()];
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active || samples.len() < 2 {
            return;
        }
        let fb = self.comb_feedback;
        let damp1 = self.damping * 0.55;
        let damp2 = 1.0 - damp1;
        let wet = self.wet * 1.15;
        let dry = self.dry;
        let input_gain = 0.024f32; // Balanced gain across 8 stereo comb filters

        let frames = samples.len() / 2;
        for f in 0..frames {
            let idx = f * 2;
            let in_l = samples[idx];
            let in_r = samples[idx + 1];
            // Preserve true stereo spatial image entering the chamber
            let feed_l = (in_l * 0.80 + in_r * 0.20) * input_gain;
            let feed_r = (in_r * 0.80 + in_l * 0.20) * input_gain;

            let mut out_l = 0.0f32;
            let mut out_r = 0.0f32;

            for i in 0..self.comb_l.len() {
                let pl = self.comb_pos_l[i];
                let dl = self.comb_l[i][pl];
                self.comb_lp_l[i] = dl * damp2 + self.comb_lp_l[i] * damp1;
                if self.comb_lp_l[i].abs() < 1e-18 {
                    self.comb_lp_l[i] = 0.0;
                }
                self.comb_l[i][pl] = feed_l + self.comb_lp_l[i] * fb;
                self.comb_pos_l[i] = (pl + 1) % self.comb_l[i].len();
                out_l += dl;

                let pr = self.comb_pos_r[i];
                let dr = self.comb_r[i][pr];
                self.comb_lp_r[i] = dr * damp2 + self.comb_lp_r[i] * damp1;
                if self.comb_lp_r[i].abs() < 1e-18 {
                    self.comb_lp_r[i] = 0.0;
                }
                self.comb_r[i][pr] = feed_r + self.comb_lp_r[i] * fb;
                self.comb_pos_r[i] = (pr + 1) % self.comb_r[i].len();
                out_r += dr;
            }

            for i in 0..self.allpass_l.len() {
                let pl = self.ap_pos_l[i];
                let bl = self.allpass_l[i][pl];
                let next_l = -out_l + bl;
                self.allpass_l[i][pl] = out_l + bl * 0.5;
                self.ap_pos_l[i] = (pl + 1) % self.allpass_l[i].len();
                out_l = next_l;

                let pr = self.ap_pos_r[i];
                let br = self.allpass_r[i][pr];
                let next_r = -out_r + br;
                self.allpass_r[i][pr] = out_r + br * 0.5;
                self.ap_pos_r[i] = (pr + 1) % self.allpass_r[i].len();
                out_r = next_r;
            }

            // Clean sub-110Hz rumble out of the wet tail + wide stereo cross-blend
            let clean_l = self.wet_hp_l.process_sample(out_l, 0);
            let clean_r = self.wet_hp_r.process_sample(out_r, 0);
            let wet_l = clean_l * 0.82 + clean_r * 0.18;
            let wet_r = clean_r * 0.82 + clean_l * 0.18;
            samples[idx] = in_l * dry + wet_l * wet;
            samples[idx + 1] = in_r * dry + wet_r * wet;
        }
    }

    pub fn reset(&mut self) {
        for buf in &mut self.comb_l { buf.fill(0.0); }
        for buf in &mut self.comb_r { buf.fill(0.0); }
        for buf in &mut self.allpass_l { buf.fill(0.0); }
        for buf in &mut self.allpass_r { buf.fill(0.0); }
        self.comb_lp_l.fill(0.0);
        self.comb_lp_r.fill(0.0);
        self.wet_hp_l.reset();
        self.wet_hp_r.reset();
    }
}

/// Real-Time Instrument-Preserving Spectral Vocal Reducer (1024-pt Overlap-Add, ~10ms latency).
/// Used as an instant zero-latency fallback while the neural AI Karaoke model loads or offline.
/// Unlike naive M/S center cancellation (which suppresses centered drums, bass, guitar & piano),
/// this combines:
/// - Strict phase-coherence (`cos(phi_L - phi_R)`) + L/R amplitude symmetry gating
/// - Temporal flux percussive protection (preserves snare, kick click, hi-hat & plucked attacks)
/// - Frame stereo-width adaptation (never mutes mono or narrow-stereo tracks)
/// - Sub-bass (< 220 Hz) and treble air (> 4.8 kHz) 100% pass-through
#[derive(Debug, Clone)]
pub struct KaraokeVocalRemover {
    sample_rate: u32,
    strength: f32,
    enabled: bool,
    // Precomputed 1024-pt sqrt-Hann window & radix-2 FFT tables (zero audio-thread allocations)
    sqrt_hann: Vec<f32>,
    bit_rev: Vec<usize>,
    twiddle_cos: Vec<f32>,
    twiddle_sin: Vec<f32>,
    // Streaming Overlap-Add state (N = 1024, HOP = 512)
    in_buf_l: Vec<f32>,
    in_buf_r: Vec<f32>,
    in_fill: usize,
    out_acc_l: Vec<f32>,
    out_acc_r: Vec<f32>,
    out_ready_l: Vec<f32>,
    out_ready_r: Vec<f32>,
    out_read_pos: usize,
    out_ready_len: usize,
    // Per-bin smoothed magnitude for percussive transient preservation
    prev_mid_mag: Vec<f32>,
    // Running stereo width estimator so mono/narrow mixes aren't crushed
    smoothed_side_share: f32,
    // Scratch FFT work buffers
    l_re: Vec<f32>,
    l_im: Vec<f32>,
    r_re: Vec<f32>,
    r_im: Vec<f32>,
}

const KARAOKE_FFT_N: usize = 1024;
const KARAOKE_HOP: usize = 512;

impl KaraokeVocalRemover {
    pub fn new(sample_rate: u32) -> Self {
        let sr = sample_rate.max(8000);
        let n = KARAOKE_FFT_N;
        let sqrt_hann: Vec<f32> = (0..n)
            .map(|i| ((std::f64::consts::PI * (i as f64 + 0.5)) / n as f64).sin() as f32)
            .collect();
        let bits = n.trailing_zeros() as usize;
        let bit_rev: Vec<usize> = (0..n)
            .map(|i| {
                let mut x = i;
                let mut r = 0usize;
                for _ in 0..bits {
                    r = (r << 1) | (x & 1);
                    x >>= 1;
                }
                r
            })
            .collect();
        let mut twiddle_cos = Vec::with_capacity(n / 2);
        let mut twiddle_sin = Vec::with_capacity(n / 2);
        for k in 0..(n / 2) {
            let ang = -2.0 * std::f64::consts::PI * (k as f64) / (n as f64);
            twiddle_cos.push(ang.cos() as f32);
            twiddle_sin.push(ang.sin() as f32);
        }

        Self {
            sample_rate: sr,
            strength: 0.96,
            enabled: false,
            sqrt_hann,
            bit_rev,
            twiddle_cos,
            twiddle_sin,
            in_buf_l: vec![0.0; n],
            in_buf_r: vec![0.0; n],
            in_fill: KARAOKE_HOP, // Pre-primed half-window so output aligns immediately
            out_acc_l: vec![0.0; n],
            out_acc_r: vec![0.0; n],
            out_ready_l: vec![0.0; KARAOKE_HOP],
            out_ready_r: vec![0.0; KARAOKE_HOP],
            out_read_pos: 0,
            out_ready_len: 0,
            prev_mid_mag: vec![0.0; KARAOKE_HOP + 1],
            smoothed_side_share: 0.25,
            l_re: vec![0.0; n],
            l_im: vec![0.0; n],
            r_re: vec![0.0; n],
            r_im: vec![0.0; n],
        }
    }

    pub fn set_enabled(&mut self, enabled: bool, strength: f32) {
        if self.enabled != enabled {
            self.reset();
        }
        self.enabled = enabled;
        self.strength = strength.clamp(0.0, 1.0);
    }

    pub fn is_active(&self) -> bool {
        self.enabled && self.strength > 0.01
    }

    pub fn update_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8000);
        if self.sample_rate != sr {
            self.sample_rate = sr;
            self.reset();
        }
    }

    #[inline]
    fn fft_in_place(&self, re: &mut [f32], im: &mut [f32], inverse: bool) {
        let n = KARAOKE_FFT_N;
        for i in 0..n {
            let j = self.bit_rev[i];
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let mut len = 2usize;
        while len <= n {
            let half = len / 2;
            let step = n / len;
            for start in (0..n).step_by(len) {
                for k in 0..half {
                    let tw_idx = k * step;
                    let wr = self.twiddle_cos[tw_idx];
                    let wi = if inverse { -self.twiddle_sin[tw_idx] } else { self.twiddle_sin[tw_idx] };
                    let idx1 = start + k;
                    let idx2 = idx1 + half;
                    let tr = wr * re[idx2] - wi * im[idx2];
                    let ti = wr * im[idx2] + wi * re[idx2];
                    re[idx2] = re[idx1] - tr;
                    im[idx2] = im[idx1] - ti;
                    re[idx1] += tr;
                    im[idx1] += ti;
                }
            }
            len <<= 1;
        }
        if inverse {
            let inv_n = 1.0 / (n as f32);
            for i in 0..n {
                re[i] *= inv_n;
                im[i] *= inv_n;
            }
        }
    }

    #[inline]
    fn vocal_band_weight(freq_hz: f32) -> f32 {
        // Keep kick/bass (< 220 Hz) and hi-hat/air (> 4800 Hz) 100% untouched
        if freq_hz < 220.0 || freq_hz > 4800.0 {
            0.0
        } else if freq_hz < 320.0 {
            let t = (freq_hz - 220.0) / 100.0;
            0.5 - 0.5 * (t * std::f32::consts::PI).cos()
        } else if freq_hz <= 3400.0 {
            1.0
        } else {
            let t = (freq_hz - 3400.0) / 1400.0;
            0.5 + 0.5 * (t * std::f32::consts::PI).cos()
        }
    }

    fn process_hop_frame(&mut self) {
        let n = KARAOKE_FFT_N;
        let hop = KARAOKE_HOP;
        let s = self.strength;
        let bin_hz = (self.sample_rate as f32) / (n as f32);

        for i in 0..n {
            let w = self.sqrt_hann[i];
            self.l_re[i] = self.in_buf_l[i] * w;
            self.l_im[i] = 0.0;
            self.r_re[i] = self.in_buf_r[i] * w;
            self.r_im[i] = 0.0;
        }

        // Temporarily swap scratch out so we can borrow &self cleanly for fft_in_place
        let mut l_re = std::mem::take(&mut self.l_re);
        let mut l_im = std::mem::take(&mut self.l_im);
        let mut r_re = std::mem::take(&mut self.r_re);
        let mut r_im = std::mem::take(&mut self.r_im);

        self.fft_in_place(&mut l_re, &mut l_im, false);
        self.fft_in_place(&mut r_re, &mut r_im, false);

        // First pass: measure frame stereo width & broadband percussive transient ratio
        let mut frame_mid_pow = 0.0f32;
        let mut frame_side_pow = 0.0f32;
        let mut flux_bins = 0usize;
        let mut vocal_bins_checked = 0usize;

        for k in 0..=hop {
            let freq = (k as f32) * bin_hz;
            if (220.0..=4800.0).contains(&freq) {
                let mid_re = 0.5 * (l_re[k] + r_re[k]);
                let mid_im = 0.5 * (l_im[k] + r_im[k]);
                let side_re = 0.5 * (l_re[k] - r_re[k]);
                let side_im = 0.5 * (l_im[k] - r_im[k]);
                let mp = mid_re * mid_re + mid_im * mid_im;
                let sp = side_re * side_re + side_im * side_im;
                frame_mid_pow += mp;
                frame_side_pow += sp;

                let cur_mag = mp.sqrt();
                let prev_mag = self.prev_mid_mag[k];
                if cur_mag > prev_mag * 1.65 + 0.004 {
                    flux_bins += 1;
                }
                vocal_bins_checked += 1;
            }
        }

        let inst_side_share = frame_side_pow / (frame_mid_pow + frame_side_pow + 1e-12);
        self.smoothed_side_share = self.smoothed_side_share * 0.94 + inst_side_share * 0.06;

        // Broadband transient detector: snare / clap / percussion hits spike >38% of vocal-band bins simultaneously
        let transient_frac = if vocal_bins_checked > 0 {
            (flux_bins as f32) / (vocal_bins_checked as f32)
        } else {
            0.0
        };
        let percussive_protect = if transient_frac > 0.32 {
            (1.0 - ((transient_frac - 0.32) / 0.35)).clamp(0.25, 1.0)
        } else {
            1.0
        };

        // Mono/narrow-stereo safety: if a recording has almost zero side energy, avoid muting instruments
        let stereo_guard = if self.smoothed_side_share < 0.03 {
            (0.35 + (self.smoothed_side_share / 0.03) * 0.65).clamp(0.35, 1.0)
        } else {
            1.0
        };

        for k in 0..=hop {
            let freq = (k as f32) * bin_hz;
            let band_w = Self::vocal_band_weight(freq);

            let lr = l_re[k];
            let li = l_im[k];
            let rr = r_re[k];
            let ri = r_im[k];

            let out_lr;
            let out_li;
            let out_rr;
            let out_ri;

            if band_w <= 0.001 {
                out_lr = lr;
                out_li = li;
                out_rr = rr;
                out_ri = ri;
            } else {
                let mid_re = 0.5 * (lr + rr);
                let mid_im = 0.5 * (li + ri);
                let side_re = 0.5 * (lr - rr);
                let side_im = 0.5 * (li - ri);

                let mid_pow = mid_re * mid_re + mid_im * mid_im;
                let side_pow = side_re * side_re + side_im * side_im;
                let mid_mag = mid_pow.sqrt();

                // Update per-bin temporal envelope for next frame's transient detection
                self.prev_mid_mag[k] = self.prev_mid_mag[k] * 0.65 + mid_mag * 0.35;

                // Strict phase coherence & L/R symmetry: only truly dead-center coherent voice matches both
                let l_mag = (lr * lr + li * li).sqrt();
                let r_mag = (rr * rr + ri * ri).sqrt();
                let phase_coh = ((lr * rr + li * ri) / (l_mag * r_mag + 1e-12)).clamp(-1.0, 1.0);
                let lr_sym = (l_mag.min(r_mag) / (l_mag.max(r_mag) + 1e-12)).clamp(0.0, 1.0);
                let center_ratio = mid_pow / (mid_pow + side_pow + 1e-12);

                // Require high phase coherence (>0.82), tight L/R symmetry (>0.74), and dominant mid (>0.72)
                // so slightly panned guitars/keys/backing synths stay at 100% volume!
                let coh_score = ((phase_coh - 0.82) / 0.18).clamp(0.0, 1.0);
                let sym_score = ((lr_sym - 0.74) / 0.26).clamp(0.0, 1.0);
                let ctr_score = ((center_ratio - 0.72) / 0.28).clamp(0.0, 1.0);
                let vocal_prob = (coh_score * sym_score * ctr_score).powf(0.75);

                let cut = s * band_w * vocal_prob * percussive_protect * stereo_guard * 0.94;
                let mid_gain = (1.0 - cut).clamp(0.06, 1.0);
                // Gentle stereo backing lift so instrument energy remains vibrant & full
                let side_gain = 1.0 + s * band_w * 0.22;

                let clean_mid_re = mid_re * mid_gain;
                let clean_mid_im = mid_im * mid_gain;
                let clean_side_re = side_re * side_gain;
                let clean_side_im = side_im * side_gain;

                out_lr = clean_mid_re + clean_side_re;
                out_li = clean_mid_im + clean_side_im;
                out_rr = clean_mid_re - clean_side_re;
                out_ri = clean_mid_im - clean_side_im;
            }

            l_re[k] = out_lr;
            l_im[k] = out_li;
            r_re[k] = out_rr;
            r_im[k] = out_ri;
            if k > 0 && k < hop {
                let conj_k = n - k;
                l_re[conj_k] = out_lr;
                l_im[conj_k] = -out_li;
                r_re[conj_k] = out_rr;
                r_im[conj_k] = -out_ri;
            }
        }

        self.fft_in_place(&mut l_re, &mut l_im, true);
        self.fft_in_place(&mut r_re, &mut r_im, true);

        for i in 0..n {
            let w = self.sqrt_hann[i];
            self.out_acc_l[i] += l_re[i] * w;
            self.out_acc_r[i] += r_re[i] * w;
        }

        self.l_re = l_re;
        self.l_im = l_im;
        self.r_re = r_re;
        self.r_im = r_im;

        // Emit first HOP samples to output buffer & shift accumulator
        self.out_ready_l.copy_from_slice(&self.out_acc_l[..hop]);
        self.out_ready_r.copy_from_slice(&self.out_acc_r[..hop]);
        self.out_read_pos = 0;
        self.out_ready_len = hop;

        self.out_acc_l.copy_within(hop..n, 0);
        self.out_acc_l[hop..n].fill(0.0);
        self.out_acc_r.copy_within(hop..n, 0);
        self.out_acc_r[hop..n].fill(0.0);

        // Shift input buffer by HOP
        self.in_buf_l.copy_within(hop..n, 0);
        self.in_buf_r.copy_within(hop..n, 0);
        self.in_fill = hop;
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active() || samples.len() < 2 {
            return;
        }

        let frames = samples.len() / 2;
        for f in 0..frames {
            let idx = f * 2;
            let l_in = samples[idx];
            let r_in = samples[idx + 1];

            self.in_buf_l[self.in_fill] = l_in;
            self.in_buf_r[self.in_fill] = r_in;
            self.in_fill += 1;

            if self.in_fill >= KARAOKE_FFT_N {
                self.process_hop_frame();
            }

            if self.out_read_pos < self.out_ready_len {
                samples[idx] = self.out_ready_l[self.out_read_pos];
                samples[idx + 1] = self.out_ready_r[self.out_read_pos];
                self.out_read_pos += 1;
            } else {
                // Initial 1-hop prime (~10 ms): output clean fade-in silence
                samples[idx] = 0.0;
                samples[idx + 1] = 0.0;
            }
        }
    }

    pub fn reset(&mut self) {
        self.in_buf_l.fill(0.0);
        self.in_buf_r.fill(0.0);
        self.in_fill = KARAOKE_HOP;
        self.out_acc_l.fill(0.0);
        self.out_acc_r.fill(0.0);
        self.out_ready_l.fill(0.0);
        self.out_ready_r.fill(0.0);
        self.out_read_pos = 0;
        self.out_ready_len = 0;
        self.prev_mid_mag.fill(0.0);
        self.smoothed_side_share = 0.25;
    }
}

/// Computes optimal time alignment offset (in ms) between two RMS energy envelopes sampled at
/// `frame_ms` (e.g. 20 ms) using normalized Pearson cross-correlation.
/// Positive offset means `video_env` lags behind `audio_env` (i.e. video has an intro skit so
/// `video_pos = audio_pos + offset_ms`). Returns `(offset_ms, confidence_0_to_1)`.
pub fn align_envelopes_offset_ms(
    audio_env: &[f32],
    video_env: &[f32],
    frame_ms: i64,
    max_lag_frames: isize,
) -> (i64, f32) {
    if audio_env.len() < 40 || video_env.len() < 40 || frame_ms <= 0 {
        return (0, 0.0);
    }
    // Use onset/flux (first-order positive difference) blended with envelope to sharpen peak locking
    let make_feat = |src: &[f32]| -> Vec<f32> {
        let mut out = Vec::with_capacity(src.len());
        let mut prev = 0.0f32;
        for &v in src {
            let flux = (v - prev).max(0.0);
            out.push(v * 0.45 + flux * 1.55);
            prev = v;
        }
        out
    };
    let a = make_feat(audio_env);
    let b = make_feat(video_env);

    let search_window = |a_slice: &[f32], a_origin_frames: isize, lag_lo: isize, lag_hi: isize, min_ov: usize| -> (isize, f32) {
        let mut best_lag: isize = 0;
        let mut best_corr: f32 = -1.0;
        if min_ov < 25 {
            return (0, 0.0);
        }

        for lag in lag_lo..=lag_hi {
            let a_start = if lag < 0 { (-lag) as usize } else { 0 };
            let b_start = if lag > 0 { lag as usize } else { 0 };
            if a_start >= a_slice.len() || b_start >= b.len() {
                continue;
            }
            let len = (a_slice.len() - a_start).min(b.len() - b_start);
            if len < min_ov {
                continue;
            }

            let mut mean_a = 0.0f64;
            let mut mean_b = 0.0f64;
            for i in 0..len {
                mean_a += a_slice[a_start + i] as f64;
                mean_b += b[b_start + i] as f64;
            }
            mean_a /= len as f64;
            mean_b /= len as f64;

            let mut num = 0.0f64;
            let mut den_a = 0.0f64;
            let mut den_b = 0.0f64;
            for i in 0..len {
                let da = a_slice[a_start + i] as f64 - mean_a;
                let db = b[b_start + i] as f64 - mean_b;
                num += da * db;
                den_a += da * da;
                den_b += db * db;
            }
            let denom = (den_a * den_b).sqrt();
            if denom > 1e-9 {
                let corr = (num / denom) as f32;
                if corr > best_corr {
                    best_corr = corr;
                    // Real offset = lag - a_origin_frames (so video_pos = audio_pos + offset)
                    best_lag = lag - a_origin_frames;
                }
            }
        }
        (best_lag, best_corr)
    };

    let full_min_ov = 900usize.min(a.len() * 2 / 3).min(b.len() / 2);
    let (mut best_lag, mut best_corr) = search_window(&a, 0, -max_lag_frames, max_lag_frames, full_min_ov);
    // Guard against distant repetitive-chorus matches when near-zero alignment already matches cleanly
    let zero_bound = max_lag_frames.min(75);
    let (zero_lag, zero_corr) = search_window(&a, 0, -zero_bound, zero_bound, full_min_ov);

    // If full-window correlation is blurred by dialogue/intermissions in the MV (e.g. Bollywood / cinematic MVs),
    // evaluate shorter continuous 14s music sub-windows where the beat runs uninterrupted.
    if best_corr < 0.50 && a.len() >= 750 {
        let mut candidates: Vec<(isize, f32)> = Vec::new();
        for &start_idx in &[0usize, 450, 950, 1450] {
            let end_idx = (start_idx + 700).min(a.len());
            if end_idx > start_idx + 400 {
                let sub_slice = &a[start_idx..end_idx];
                let sub_ov = (sub_slice.len() * 2 / 3).min(b.len() / 2);
                candidates.push(search_window(sub_slice, start_idx as isize, -max_lag_frames, max_lag_frames, sub_ov));
            }
        }
        // Pick sub-window with highest correlation only when disjoint sub-windows reach strong consensus within +/- 400ms
        candidates.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal));
        let needed_consensus = if candidates.len() >= 4 { 3 } else { 2 };
        if let Some(&(top_lag, top_corr)) = candidates.first() {
            let consensus_count = candidates.iter().filter(|&&(l, c)| c >= 0.36 && (l - top_lag).abs() <= 20).count();
            if top_corr > best_corr && consensus_count >= needed_consensus {
                best_lag = top_lag;
                best_corr = top_corr.max(0.55);
            }
        }
    }

    if zero_corr >= 0.45 && (best_lag - zero_lag).abs() > 75 && zero_corr >= best_corr - 0.12 {
        best_lag = zero_lag;
        best_corr = zero_corr;
    }

    (best_lag as i64 * frame_ms, best_corr.clamp(0.0, 1.0))
}

/// Psychoacoustic Bass and Sub-Harmonic Enhancer
#[derive(Debug, Clone)]
pub struct BassEnhancer {
    low_shelf: BiquadFilter,
    drive: f32,
    sub_gain: f32,
    is_active: bool,
}

impl BassEnhancer {
    pub fn new(sample_rate: u32, cutoff_hz: f32, sub_db: f32, drive: f32) -> Self {
        let filter = BiquadFilter::new_lowshelf(sample_rate, cutoff_hz, sub_db, 0.707, 2);
        Self {
            low_shelf: filter,
            drive: drive.clamp(0.0, 1.0),
            sub_gain: 10.0_f32.powf(sub_db / 20.0),
            is_active: sub_db > 0.1 || drive > 0.01,
        }
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active { return; }
        for (i, s) in samples.iter_mut().enumerate() {
            let ch = i % 2;
            let original = *s;
            let low = self.low_shelf.process_sample(original, ch);
            // Non-linear harmonic drive (tanh soft saturation on bass content)
            let saturated_harmonics = (low * (1.0 + self.drive * 2.0)).tanh();
            *s = original * 0.7 + saturated_harmonics * 0.3 * self.sub_gain;
        }
    }

    pub fn reset(&mut self) {
        self.low_shelf.reset();
    }
}

/// Bauer Stereophonic Headphone Crossfeed (Linkwitz acoustic blending)
#[derive(Debug, Clone)]
pub struct HeadphoneCrossfeed {
    delay_l: Vec<f32>,
    delay_r: Vec<f32>,
    delay_pos: usize,
    shelf_l: BiquadFilter,
    shelf_r: BiquadFilter,
    feed_linear: f32,
    is_active: bool,
}

impl HeadphoneCrossfeed {
    pub fn new(sample_rate: u32, cutoff_hz: f32, feed_db: f32) -> Self {
        let sr = sample_rate.max(1) as f32;
        // Interaural delay ~270 microseconds
        let delay_samples = (sr * 0.00027).round() as usize;
        let len = delay_samples.clamp(4, 64);
        let shelf_l = BiquadFilter::new_lowshelf(sample_rate, cutoff_hz, -3.5, 0.707, 1);
        let shelf_r = BiquadFilter::new_lowshelf(sample_rate, cutoff_hz, -3.5, 0.707, 1);
        let feed_linear = 10.0_f32.powf(feed_db / 20.0);

        Self {
            delay_l: vec![0.0; len],
            delay_r: vec![0.0; len],
            delay_pos: 0,
            shelf_l,
            shelf_r,
            feed_linear,
            is_active: true,
        }
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active || samples.len() < 2 { return; }
        let frames = samples.len() / 2;
        let len = self.delay_l.len();

        for f in 0..frames {
            let idx = f * 2;
            let l = samples[idx];
            let r = samples[idx + 1];

            let delayed_l = self.delay_l[self.delay_pos];
            let delayed_r = self.delay_r[self.delay_pos];

            self.delay_l[self.delay_pos] = l;
            self.delay_r[self.delay_pos] = r;
            self.delay_pos = (self.delay_pos + 1) % len;

            let cross_l = self.shelf_l.process_sample(delayed_r, 0) * self.feed_linear;
            let cross_r = self.shelf_r.process_sample(delayed_l, 0) * self.feed_linear;

            samples[idx] = l + cross_l;
            samples[idx + 1] = r + cross_r;
        }
    }

    pub fn reset(&mut self) {
        self.delay_l.fill(0.0);
        self.delay_r.fill(0.0);
        self.shelf_l.reset();
        self.shelf_r.reset();
    }
}

/// Stereo Width & Balance Control (Mid/Side Processing)
#[derive(Debug, Clone)]
pub struct StereoWidthControl {
    width_factor: f32, // 0.0 = mono, 1.0 = normal, 2.0 = ultra-wide
    balance: f32,      // -1.0 = full left, 0.0 = center, +1.0 = full right
}

impl StereoWidthControl {
    pub fn new(width_factor: f32, balance: f32) -> Self {
        Self {
            width_factor: width_factor.clamp(0.0, 2.5),
            balance: balance.clamp(-1.0, 1.0),
        }
    }

    pub fn process_interleaved(&self, samples: &mut [f32]) {
        if samples.len() < 2 { return; }
        let frames = samples.len() / 2;
        let w = self.width_factor;

        let pan_l = if self.balance <= 0.0 { 1.0 } else { 1.0 - self.balance };
        let pan_r = if self.balance >= 0.0 { 1.0 } else { 1.0 + self.balance };

        for f in 0..frames {
            let idx = f * 2;
            let l = samples[idx];
            let r = samples[idx + 1];

            let mid = (l + r) * 0.5;
            let side = (l - r) * 0.5;
            let side_wide = side * w;

            samples[idx] = (mid + side_wide) * pan_l;
            samples[idx + 1] = (mid - side_wide) * pan_r;
        }
    }
}

/// High-Quality Sinc Resampler using Rubato in single-precision f32
pub struct RubatoResampler {
    resampler: Option<rubato::SincFixedIn<f32>>,
    pub sample_rate_in: u32,
    pub sample_rate_out: u32,
    pub channels: usize,
    pub chunk_size: usize,
    in_buffer: Vec<Vec<f32>>,
}

impl RubatoResampler {
    pub fn new(sample_rate_in: u32, sample_rate_out: u32, channels: usize) -> Self {
        // 32-tap Blackman-Harris2 sinc resampler (64x oversampled): >85 dB stopband rejection & ultra-fast decode
        Self::new_with_sinc_len(sample_rate_in, sample_rate_out, channels, 32)
    }

    pub fn new_with_sinc_len(sample_rate_in: u32, sample_rate_out: u32, channels: usize, sinc_len: usize) -> Self {
        let chunk_size = 512;
        let resampler = if sample_rate_in != sample_rate_out && sample_rate_in > 0 && sample_rate_out > 0 {
            let params = rubato::SincInterpolationParameters {
                sinc_len,
                f_cutoff: 0.95,
                interpolation: rubato::SincInterpolationType::Linear,
                oversampling_factor: 64,
                window: rubato::WindowFunction::BlackmanHarris2,
            };
            let ratio = sample_rate_out as f64 / sample_rate_in as f64;
            rubato::SincFixedIn::<f32>::new(
                ratio,
                1.5,
                params,
                chunk_size,
                channels.max(1),
            ).ok()
        } else {
            None
        };

        Self {
            resampler,
            sample_rate_in,
            sample_rate_out,
            channels: channels.max(1),
            chunk_size,
            in_buffer: vec![Vec::with_capacity(chunk_size * 2); channels.max(1)],
        }
    }

    pub fn is_resampling(&self) -> bool {
        self.resampler.is_some()
    }

    pub fn process_interleaved(&mut self, input: &[f32]) -> Vec<f32> {
        let res = match self.resampler.as_mut() {
            Some(r) => r,
            None => return input.to_vec(),
        };

        if input.is_empty() || self.channels == 0 {
            return Vec::new();
        }

        let frames_in = input.len() / self.channels;
        for i in 0..frames_in {
            for ch in 0..self.channels {
                self.in_buffer[ch].push(input[i * self.channels + ch]);
            }
        }

        use rubato::Resampler;
        let mut output_planar: Vec<Vec<f32>> = vec![Vec::new(); self.channels];

        while self.in_buffer[0].len() >= res.input_frames_next() {
            let needed = res.input_frames_next();
            let mut chunk: Vec<Vec<f32>> = vec![Vec::with_capacity(needed); self.channels];
            for ch in 0..self.channels {
                chunk[ch].extend(self.in_buffer[ch].drain(0..needed));
            }

            if let Ok(res_out) = res.process(&chunk, None) {
                for ch in 0..self.channels {
                    output_planar[ch].extend_from_slice(&res_out[ch]);
                }
            }
        }

        let frames_out = if !output_planar.is_empty() { output_planar[0].len() } else { 0 };
        let mut interleaved = Vec::with_capacity(frames_out * self.channels);
        for frame in 0..frames_out {
            for ch_buf in output_planar.iter().take(self.channels) {
                interleaved.push(ch_buf[frame]);
            }
        }
        interleaved
    }
}

/// Supported acoustic spatial DSP profiles rendered in real time inside the Rust engine.
/// These are open-DSP psychoacoustic profiles (not proprietary licensed bitstream decoders).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpatialProfile {
    DolbyAtmos,
    Rts3d,
    DolbyResonance,
    DiracLive,
    DtsX,
    Meridian,
    Thx,
    BinauralHeadphones,
    VirtualSurround,
    StereoWidening,
    SpeakerCrosstalk,
}

impl SpatialProfile {
    pub fn from_name(name: &str) -> Self {
        match name.trim().to_ascii_lowercase().as_str() {
            "dolbyatmos" | "dolby_atmos" | "dolby-atmos" | "atmos" => Self::DolbyAtmos,
            "rts3d" | "rts_3d" | "rts-3d" | "rts" => Self::Rts3d,
            "dolbyresonance" | "dolby_resonance" | "dolby-resonance" | "resonance" => Self::DolbyResonance,
            "diraclive" | "dirac_live" | "dirac-live" | "dirac" => Self::DiracLive,
            "dtsx" | "dts_x" | "dts-x" | "dts:x" | "dts" => Self::DtsX,
            "meridian" => Self::Meridian,
            "thx" | "thxspatial" | "thx_spatial" => Self::Thx,
            "virtualsurround" | "virtual_surround" => Self::VirtualSurround,
            "stereowidening" | "stereo_widening" => Self::StereoWidening,
            "speakercrosstalk" | "speaker_crosstalk" => Self::SpeakerCrosstalk,
            _ => Self::BinauralHeadphones,
        }
    }

    pub fn display_name(&self) -> &'static str {
        match self {
            Self::DolbyAtmos => "Dolby Atmos DSP Profile",
            Self::Rts3d => "RTS 3D Spatial Soundstage DSP",
            Self::DolbyResonance => "Dolby Resonance DSP Profile",
            Self::DiracLive => "Dirac Live Room-Correction DSP",
            Self::DtsX => "DTS:X Surround DSP Profile",
            Self::Meridian => "Meridian Soundstage DSP",
            Self::Thx => "THX Spatial Cinema DSP",
            Self::BinauralHeadphones => "Binaural 3D HRTF",
            Self::VirtualSurround => "Virtual 5.1/7.1 Surround",
            Self::StereoWidening => "Soundstage Expansion",
            Self::SpeakerCrosstalk => "Speaker Crosstalk Cancellation",
        }
    }
}

/// Spatial Audio & Acoustic Profile Soundstage Virtualizer
#[derive(Debug, Clone)]
pub struct SpatialAudioVirtualizer {
    enabled: bool,
    profile: SpatialProfile,
    strength: f32,  // 0.0 .. 1.0
    room_size: f32, // 0.0 .. 1.0
    sample_rate: u32,
    channels: usize,
    delay_l: Vec<f32>,
    delay_r: Vec<f32>,
    delay_pos: usize,
    delay_len: usize,
    er_delay_l: Vec<f32>,
    er_delay_r: Vec<f32>,
    er_pos_l: usize,
    er_pos_r: usize,
    er_mix: f32,
    er_feedback: f32,
    er_damp_l: f32,
    er_damp_r: f32,
    cross_filter_l: BiquadFilter,
    cross_filter_r: BiquadFilter,
    cross_mix: f32, // signed (negative for speaker crosstalk cancellation)
    voicing_low: BiquadFilter,
    voicing_mid: BiquadFilter,
    voicing_high: BiquadFilter,
    width_factor: f32,
    norm_factor: f32,
}

impl SpatialAudioVirtualizer {
    pub fn new(sample_rate: u32, channels: usize) -> Self {
        let mut virt = Self {
            enabled: false,
            profile: SpatialProfile::BinauralHeadphones,
            strength: 0.65,
            room_size: 0.35,
            sample_rate: sample_rate.max(22050),
            channels: channels.max(1),
            delay_l: vec![0.0; 16],
            delay_r: vec![0.0; 16],
            delay_pos: 0,
            delay_len: 16,
            er_delay_l: vec![0.0; 256],
            er_delay_r: vec![0.0; 320],
            er_pos_l: 0,
            er_pos_r: 0,
            er_mix: 0.0,
            er_feedback: 0.0,
            er_damp_l: 0.0,
            er_damp_r: 0.0,
            cross_filter_l: BiquadFilter::identity(1),
            cross_filter_r: BiquadFilter::identity(1),
            cross_mix: 0.28,
            voicing_low: BiquadFilter::identity(2),
            voicing_mid: BiquadFilter::identity(2),
            voicing_high: BiquadFilter::identity(2),
            width_factor: 1.35,
            norm_factor: 0.90,
        };
        virt.rebuild_profile();
        virt
    }

    pub fn set_enabled(&mut self, enabled: bool) {
        self.enabled = enabled;
        if !enabled {
            self.reset();
        }
    }

    pub fn set_profile(&mut self, profile: SpatialProfile, strength_percent: f32, room_size_percent: f32) {
        let s = (strength_percent / 100.0).clamp(0.0, 1.0);
        let r = (room_size_percent / 100.0).clamp(0.0, 1.0);
        let changed = self.profile != profile
            || (self.strength - s).abs() > 0.005
            || (self.room_size - r).abs() > 0.005;
        self.profile = profile;
        self.strength = s;
        self.room_size = r;
        if changed {
            self.rebuild_profile();
        }
    }

    pub fn profile(&self) -> SpatialProfile {
        self.profile
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled
    }

    fn rebuild_profile(&mut self) {
        let sr = self.sample_rate.max(22050);
        let s = self.strength;
        let r = self.room_size;
        let ch = self.channels.max(2);

        // (itd_us, cross_hz, cross_gain_db, cross_mix, max_width,
        //  er_l_ms, er_r_ms, er_base_mix, er_feedback,
        //  low_hz, low_db, mid_hz, mid_db, mid_q, high_hz, high_db)
        let (
            itd_us,
            cross_hz,
            cross_db,
            cross_mix_base,
            target_width,
            er_l_ms,
            er_r_ms,
            er_base_mix,
            er_fb,
            low_hz,
            low_db,
            mid_hz,
            mid_db,
            mid_q,
            high_hz,
            high_db,
        ): (f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32) =
            match self.profile {
                SpatialProfile::DolbyAtmos => (
                    280.0, 1800.0, -3.5, 0.25, 1.44,
                    11.5, 14.3, 0.16, 0.10,
                    85.0, 1.5, 6800.0, 1.9, 1.35, 12500.0, 1.3,
                ),
                SpatialProfile::Rts3d => (
                    325.0, 1950.0, -3.2, 0.23, 1.56,
                    10.2, 15.7, 0.18, 0.12,
                    72.0, 1.8, 7800.0, 2.2, 1.30, 13500.0, 1.6,
                ),
                SpatialProfile::DolbyResonance => (
                    235.0, 1450.0, -4.0, 0.29, 1.30,
                    16.5, 21.2, 0.22, 0.20,
                    155.0, 2.3, 2800.0, 1.1, 1.05, 13000.0, -0.6,
                ),
                SpatialProfile::DiracLive => (
                    145.0, 1100.0, -5.0, 0.17, 1.18,
                    5.5, 7.1, 0.06, 0.04,
                    55.0, 1.3, 240.0, -1.9, 1.40, 4200.0, 1.3,
                ),
                SpatialProfile::DtsX => (
                    340.0, 2000.0, -3.0, 0.22, 1.54,
                    14.0, 18.6, 0.19, 0.14,
                    70.0, 2.7, 3600.0, 1.6, 1.10, 10500.0, 1.5,
                ),
                SpatialProfile::Meridian => (
                    190.0, 1350.0, -4.2, 0.24, 1.25,
                    9.0, 11.4, 0.10, 0.07,
                    90.0, 1.0, 1450.0, 1.1, 0.90, 14000.0, 1.5,
                ),
                SpatialProfile::Thx => (
                    260.0, 1600.0, -3.8, 0.25, 1.39,
                    12.5, 15.8, 0.15, 0.11,
                    65.0, 2.1, 2400.0, 1.5, 1.00, 11000.0, -0.8,
                ),
                SpatialProfile::BinauralHeadphones => (
                    270.0, 1800.0, -3.5, 0.28, 1.35,
                    8.5, 10.7, 0.08, 0.05,
                    100.0, 0.0, 2500.0, 0.0, 1.00, 10000.0, 0.0,
                ),
                SpatialProfile::VirtualSurround => (
                    310.0, 1700.0, -3.5, 0.24, 1.46,
                    13.2, 17.4, 0.18, 0.12,
                    80.0, 1.2, 3200.0, 0.8, 1.00, 11000.0, 0.6,
                ),
                SpatialProfile::StereoWidening => (
                    120.0, 1600.0, -4.5, 0.10, 1.50,
                    6.0, 7.5, 0.03, 0.0,
                    100.0, 0.0, 2500.0, 0.0, 1.00, 10000.0, 0.0,
                ),
                SpatialProfile::SpeakerCrosstalk => (
                    195.0, 1500.0, -3.0, -0.22, 1.26,
                    6.0, 7.5, 0.0, 0.0,
                    100.0, 0.0, 2500.0, 0.0, 1.00, 10000.0, 0.0,
                ),
            };

        let delay_samples = ((sr as f32) * (itd_us * 1e-6)).round() as usize;
        self.delay_len = delay_samples.clamp(4, 96);
        self.delay_l = vec![0.0; self.delay_len];
        self.delay_r = vec![0.0; self.delay_len];
        self.delay_pos = 0;

        let er_len_l = (((sr as f32) * (er_l_ms * 1e-3)).round() as usize).clamp(32, 4096);
        let er_len_r = (((sr as f32) * (er_r_ms * 1e-3)).round() as usize).clamp(32, 4096);
        self.er_delay_l = vec![0.0; er_len_l];
        self.er_delay_r = vec![0.0; er_len_r];
        self.er_pos_l = 0;
        self.er_pos_r = 0;
        self.er_mix = (er_base_mix * (0.25 + 1.15 * r) * (0.35 + 0.65 * s)).clamp(0.0, 0.30);
        self.er_feedback = (er_fb * (0.4 + 0.6 * r)).clamp(0.0, 0.28);
        self.er_damp_l = 0.0;
        self.er_damp_r = 0.0;

        self.cross_filter_l = BiquadFilter::new_lowshelf(sr, cross_hz, cross_db, 0.707, 1);
        self.cross_filter_r = BiquadFilter::new_lowshelf(sr, cross_hz, cross_db, 0.707, 1);
        self.cross_mix = cross_mix_base * (0.35 + 0.65 * s);

        let voice_scale = 0.35 + 0.85 * s;
        self.voicing_low = BiquadFilter::new_lowshelf(sr, low_hz, low_db * voice_scale, 0.72, ch);
        self.voicing_mid = BiquadFilter::new_peaking(sr, mid_hz, mid_db * voice_scale, mid_q, ch);
        self.voicing_high = BiquadFilter::new_highshelf(sr, high_hz, high_db * voice_scale, 0.72, ch);

        self.width_factor = 1.0 + (target_width - 1.0) * (0.25 + 0.95 * s);

        // Energy-preserving normalization so switching profiles never clips or jumps loudness
        let boost_db = (low_db.max(0.0) * 0.35 + mid_db.max(0.0) * 0.25 + high_db.max(0.0) * 0.20) * voice_scale;
        let boost_lin = 10.0_f32.powf(-boost_db / 24.0);
        let spatial_norm = 1.0
            / (1.0
                + (self.width_factor - 1.0).powi(2) * 0.35
                + self.cross_mix.abs().powi(2)
                + self.er_mix.powi(2) * 0.8)
                .sqrt();
        self.norm_factor = (spatial_norm * boost_lin).clamp(0.55, 1.0);
    }

    pub fn update_rate(&mut self, sample_rate: u32, channels: usize) {
        if self.sample_rate != sample_rate || self.channels != channels {
            self.sample_rate = sample_rate.max(22050);
            self.channels = channels.max(1);
            self.rebuild_profile();
        }
    }

    pub fn reset(&mut self) {
        self.delay_l.fill(0.0);
        self.delay_r.fill(0.0);
        self.delay_pos = 0;
        self.er_delay_l.fill(0.0);
        self.er_delay_r.fill(0.0);
        self.er_pos_l = 0;
        self.er_pos_r = 0;
        self.er_damp_l = 0.0;
        self.er_damp_r = 0.0;
        self.cross_filter_l.reset();
        self.cross_filter_r.reset();
        self.voicing_low.reset();
        self.voicing_mid.reset();
        self.voicing_high.reset();
    }

    pub fn verify_mono_compatibility(&self, samples: &[f32]) -> f32 {
        if samples.len() < 2 { return 1.0; }
        let frames = samples.len() / 2;
        let mut sum_orig = 0.0f64;
        let mut sum_mono = 0.0f64;

        for f in 0..frames {
            let l = samples[f * 2] as f64;
            let r = samples[f * 2 + 1] as f64;
            sum_orig += (l * l + r * r) * 0.5;
            let m = (l + r) * 0.5;
            sum_mono += m * m;
        }

        if sum_orig <= 1e-9 { return 1.0; }
        (sum_mono / sum_orig) as f32
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.enabled || samples.is_empty() {
            return;
        }

        let ch = self.channels;
        if ch < 2 {
            return;
        }

        let frames = samples.len() / ch;
        let er_len_l = self.er_delay_l.len();
        let er_len_r = self.er_delay_r.len();

        for f in 0..frames {
            let idx = f * ch;
            let l_in = samples[idx];
            let r_in = samples[idx + 1];

            let (l_raw, r_raw) = if ch > 2 {
                let center = samples[idx + 2] * std::f32::consts::FRAC_1_SQRT_2;
                let (ls, rs) = if ch >= 5 {
                    (samples[idx + 4] * std::f32::consts::FRAC_1_SQRT_2, samples[idx + 5] * std::f32::consts::FRAC_1_SQRT_2)
                } else {
                    (0.0, 0.0)
                };
                let norm = 1.0 / (1.0 + std::f32::consts::FRAC_1_SQRT_2 + (if ch >= 5 { std::f32::consts::FRAC_1_SQRT_2 } else { 0.0 }));
                ((l_in + center + ls) * norm, (r_in + center + rs) * norm)
            } else {
                (l_in, r_in)
            };

            // Stage 1: Acoustic profile spectral voicing (64-bit precision biquads)
            let mut l = self.voicing_low.process_sample(l_raw, 0);
            let mut r = self.voicing_low.process_sample(r_raw, 1);
            l = self.voicing_mid.process_sample(l, 0);
            r = self.voicing_mid.process_sample(r, 1);
            l = self.voicing_high.process_sample(l, 0);
            r = self.voicing_high.process_sample(r, 1);

            // Stage 2: Interaural Time Difference (ITD) & Pinna-shaped Crossfeed
            let l_delayed = self.delay_l[self.delay_pos];
            let r_delayed = self.delay_r[self.delay_pos];

            self.delay_l[self.delay_pos] = l;
            self.delay_r[self.delay_pos] = r;
            self.delay_pos = (self.delay_pos + 1) % self.delay_len;

            let cross_l = self.cross_filter_l.process_sample(r_delayed, 0) * self.cross_mix;
            let cross_r = self.cross_filter_r.process_sample(l_delayed, 0) * self.cross_mix;

            // Stage 3: Mid/Side Soundstage Expansion
            let mid = (l + r) * 0.5;
            let side = (l - r) * 0.5;
            let side_wide = side * self.width_factor;

            let l_wide = mid + side_wide;
            let r_wide = mid - side_wide;

            // Stage 4: Early-Reflection / Acoustic Chamber Resonance Taps (cross-coupled L<->R)
            let (er_l, er_r) = if self.er_mix > 0.001 {
                let tap_l = self.er_delay_l[self.er_pos_l];
                let tap_r = self.er_delay_r[self.er_pos_r];
                // Subtle high-frequency air absorption on reflections
                self.er_damp_l = tap_l * 0.65 + self.er_damp_l * 0.35;
                self.er_damp_r = tap_r * 0.65 + self.er_damp_r * 0.35;
                self.er_delay_l[self.er_pos_l] = l + self.er_damp_r * self.er_feedback;
                self.er_delay_r[self.er_pos_r] = r + self.er_damp_l * self.er_feedback;
                self.er_pos_l = (self.er_pos_l + 1) % er_len_l;
                self.er_pos_r = (self.er_pos_r + 1) % er_len_r;
                (self.er_damp_r * self.er_mix, self.er_damp_l * self.er_mix)
            } else {
                (0.0, 0.0)
            };

            let l_out = (l_wide + cross_l + er_l) * self.norm_factor;
            let r_out = (r_wide + cross_r + er_r) * self.norm_factor;

            samples[idx] = l_out;
            samples[idx + 1] = r_out;
            for c in 2..ch {
                samples[idx + c] = 0.0;
            }
        }
    }
}

/// 8D Audio orbital binaural processor that rotates the soundstage 360 degrees
/// around the listener's head using an LFO azimuth, constant-power panning,
/// contralateral ear shadowing, back-of-head pinna damping, and subtle room reflection.
pub struct EightDAudioProcessor {
    enabled: bool,
    sample_rate: f32,
    channels: usize,
    phase: f64,
    rotation_hz: f32,
    back_filter_l: BiquadFilter,
    back_filter_r: BiquadFilter,
    delay_l: Vec<f32>,
    delay_r: Vec<f32>,
    delay_pos: usize,
    delay_len: usize,
    reverb: AlgorithmicReverb,
}

impl EightDAudioProcessor {
    pub fn new(sample_rate: u32, channels: usize) -> Self {
        let sr = sample_rate.max(8000);
        let delay_len = ((sr as f32) * 0.0007).round().max(8.0) as usize; // ~0.7ms max ITD
        Self {
            enabled: false,
            sample_rate: sr as f32,
            channels: channels.max(1),
            phase: 0.0,
            rotation_hz: 0.125, // 1 full 360-degree head orbit every 8 seconds
            back_filter_l: BiquadFilter::new_lowshelf(sr, 4200.0, -3.5, 0.707, 1),
            back_filter_r: BiquadFilter::new_lowshelf(sr, 4200.0, -3.5, 0.707, 1),
            delay_l: vec![0.0; delay_len],
            delay_r: vec![0.0; delay_len],
            delay_pos: 0,
            delay_len,
            reverb: AlgorithmicReverb::new(sr, 0.52, 0.48, 0.16),
        }
    }

    pub fn update_rate(&mut self, sample_rate: u32, channels: usize) {
        let sr = sample_rate.max(8000);
        self.sample_rate = sr as f32;
        self.channels = channels.max(1);
        let delay_len = ((sr as f32) * 0.0007).round().max(8.0) as usize;
        if delay_len != self.delay_len {
            self.delay_len = delay_len;
            self.delay_l = vec![0.0; delay_len];
            self.delay_r = vec![0.0; delay_len];
            self.delay_pos = 0;
        }
        self.back_filter_l = BiquadFilter::new_lowshelf(sr, 4200.0, -3.5, 0.707, 1);
        self.back_filter_r = BiquadFilter::new_lowshelf(sr, 4200.0, -3.5, 0.707, 1);
        self.reverb = AlgorithmicReverb::new(sr, 0.52, 0.48, 0.16);
    }

    pub fn set_enabled(&mut self, enabled: bool) {
        self.enabled = enabled;
    }

    pub fn set_speed_hz(&mut self, speed_hz: f32) {
        self.rotation_hz = speed_hz.clamp(0.04, 1.0);
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled
    }

    pub fn current_azimuth_rad(&self) -> f64 {
        self.phase
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.enabled || self.channels < 2 {
            return;
        }
        let ch = self.channels;
        let frames = samples.len() / ch;
        if frames == 0 {
            return;
        }
        let phase_inc = std::f64::consts::TAU * (self.rotation_hz as f64) / (self.sample_rate as f64);

        for frame in 0..frames {
            let idx = frame * ch;
            let l_in = samples[idx];
            let r_in = samples[idx + 1];

            // Azimuth theta: 0 = front, pi/2 = right, pi = behind, 3pi/2 = left
            let theta = self.phase as f32;
            let pan_x = theta.sin(); // -1 (left) .. +1 (right)
            let depth_z = theta.cos(); // +1 (front) .. -1 (back)

            // Constant-power orbital pan
            let pan_angle = (pan_x + 1.0) * std::f32::consts::FRAC_PI_4;
            let direct_l = pan_angle.cos();
            let direct_r = pan_angle.sin();

            // Write current stereo signals to short ITD ring buffers
            let delayed_l = self.delay_l[self.delay_pos];
            let delayed_r = self.delay_r[self.delay_pos];
            self.delay_l[self.delay_pos] = l_in;
            self.delay_r[self.delay_pos] = r_in;
            self.delay_pos = (self.delay_pos + 1) % self.delay_len;

            // Back-of-head acoustic shadow factor (0 in front, up to 0.35 behind)
            let back_amt = ((-depth_z).max(0.0)) * 0.35;
            let filtered_l = self.back_filter_l.process_sample(l_in, 0);
            let filtered_r = self.back_filter_r.process_sample(r_in, 0);
            let src_l = l_in * (1.0 - back_amt) + filtered_l * back_amt;
            let src_r = r_in * (1.0 - back_amt) + filtered_r * back_amt;

            // Rotate focused stereo center around head while preserving stereo image
            let mono_center = (src_l + src_r) * 0.5;
            let orb_l = src_l * 0.35 + mono_center * direct_l * 0.92 + delayed_r * 0.14 * (1.0 - direct_l * 0.4);
            let orb_r = src_r * 0.35 + mono_center * direct_r * 0.92 + delayed_l * 0.14 * (1.0 - direct_r * 0.4);

            samples[idx] = orb_l * 0.88;
            samples[idx + 1] = orb_r * 0.88;
            for c in 2..ch {
                samples[idx + c] = 0.0;
            }

            self.phase = (self.phase + phase_inc) % std::f64::consts::TAU;
        }

        // Subtle airy head-space reverb tail so the rotation wraps cleanly outside the skull
        self.reverb.process_interleaved(samples);
    }
}

/// Pitch-Preserving Real-Time Stereo WSOLA Time-Stretcher (0.5x – 2.0x playback speed & Automix tempo match).
/// Bit-transparent zero-overhead bypass when speed is within 0.002 of 1.0x.
#[derive(Debug, Clone)]
pub struct StereoTimeStretcher {
    sample_rate: u32,
    speed: f32,
    win_frames: usize,
    syn_hop: usize,
    search_frames: usize,
    hann: Vec<f32>,
    in_l: Vec<f32>,
    in_r: Vec<f32>,
    in_cursor: f64,
    prev_tail_l: Vec<f32>,
    prev_tail_r: Vec<f32>,
    initialized: bool,
}

impl StereoTimeStretcher {
    pub fn new(sample_rate: u32) -> Self {
        let sr = sample_rate.max(8000);
        // ~32ms analysis window (even), 50% overlap synthesis hop (~16ms), ±6ms WSOLA search
        let mut win_frames = ((sr as usize * 32) / 1000).clamp(512, 2048);
        if win_frames % 2 != 0 {
            win_frames += 1;
        }
        let syn_hop = win_frames / 2;
        let search_frames = ((sr as usize * 6) / 1000).clamp(64, 384);
        let hann: Vec<f32> = (0..win_frames)
            .map(|i| {
                0.5 * (1.0 - (2.0 * std::f64::consts::PI * (i as f64) / (win_frames as f64)).cos()) as f32
            })
            .collect();
        Self {
            sample_rate: sr,
            speed: 1.0,
            win_frames,
            syn_hop,
            search_frames,
            hann,
            in_l: Vec::with_capacity(win_frames * 4),
            in_r: Vec::with_capacity(win_frames * 4),
            in_cursor: 0.0,
            prev_tail_l: vec![0.0; syn_hop],
            prev_tail_r: vec![0.0; syn_hop],
            initialized: false,
        }
    }

    pub fn set_speed(&mut self, speed: f32) {
        let clamped = speed.clamp(0.5, 2.0);
        if (clamped - 1.0).abs() < 0.002 && (self.speed - 1.0).abs() >= 0.002 {
            self.reset();
        }
        self.speed = clamped;
    }

    pub fn speed(&self) -> f32 {
        self.speed
    }

    pub fn is_active(&self) -> bool {
        (self.speed - 1.0).abs() >= 0.002
    }

    pub fn update_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8000);
        if self.sample_rate != sr {
            let cur_speed = self.speed;
            *self = Self::new(sr);
            self.speed = cur_speed;
        }
    }

    pub fn reset(&mut self) {
        self.in_l.clear();
        self.in_r.clear();
        self.in_cursor = 0.0;
        self.prev_tail_l.fill(0.0);
        self.prev_tail_r.fill(0.0);
        self.initialized = false;
    }

    /// Processes interleaved stereo samples and returns time-stretched interleaved stereo samples.
    pub fn process_interleaved(&mut self, interleaved: &[f32]) -> Vec<f32> {
        if !self.is_active() || interleaved.len() < 2 {
            return interleaved.to_vec();
        }
        let frames = interleaved.len() / 2;
        self.in_l.reserve(frames);
        self.in_r.reserve(frames);
        for i in 0..frames {
            self.in_l.push(interleaved[i * 2]);
            self.in_r.push(interleaved[i * 2 + 1]);
        }

        let ana_hop = (self.syn_hop as f64) * (self.speed as f64);
        let needed_tail = self.win_frames + self.search_frames + 2;
        let mut out = Vec::with_capacity(((interleaved.len() as f64) / (self.speed as f64)) as usize + 1024);

        while (self.in_cursor as usize) + needed_tail <= self.in_l.len() {
            let nominal = self.in_cursor.round() as usize;
            let best_pos = if !self.initialized {
                self.initialized = true;
                nominal
            } else {
                // Find local offset maximizing waveform similarity with previous overlap tail
                let lo = nominal.saturating_sub(self.search_frames / 2);
                let hi = (nominal + self.search_frames / 2).min(self.in_l.len().saturating_sub(self.win_frames));
                let mut best = nominal.min(hi);
                let mut best_corr = f32::NEG_INFINITY;
                let stride = 4usize; // Decimated correlation for ultra-low CPU
                let cmp_len = self.syn_hop.min(256);
                for cand in (lo..=hi).step_by(2) {
                    let mut corr = 0.0f32;
                    let mut energy = 1e-6f32;
                    for j in (0..cmp_len).step_by(stride) {
                        let m_prev = 0.5 * (self.prev_tail_l[j] + self.prev_tail_r[j]);
                        let m_cand = 0.5 * (self.in_l[cand + j] + self.in_r[cand + j]);
                        corr += m_prev * m_cand;
                        energy += m_cand * m_cand;
                    }
                    let norm_corr = corr / energy.sqrt();
                    if norm_corr > best_corr {
                        best_corr = norm_corr;
                        best = cand;
                    }
                }
                best
            };

            // Overlap-add first half with previous tail, emit syn_hop frames
            for j in 0..self.syn_hop {
                let w = self.hann[j];
                let ol = (self.prev_tail_l[j] + self.in_l[best_pos + j] * w).clamp(-1.0, 1.0);
                let or = (self.prev_tail_r[j] + self.in_r[best_pos + j] * w).clamp(-1.0, 1.0);
                out.push(ol);
                out.push(or);
            }

            // Store second half windowed as tail for next frame
            for j in 0..self.syn_hop {
                let w = self.hann[self.syn_hop + j];
                self.prev_tail_l[j] = self.in_l[best_pos + self.syn_hop + j] * w;
                self.prev_tail_r[j] = self.in_r[best_pos + self.syn_hop + j] * w;
            }

            self.in_cursor += ana_hop;
        }

        // Periodically compact consumed input history to keep RAM tiny & flat
        let keep_back = self.search_frames + 16;
        let cur_idx = self.in_cursor as usize;
        if cur_idx > keep_back + self.win_frames * 2 {
            let drain_n = cur_idx - keep_back;
            self.in_l.drain(..drain_n);
            self.in_r.drain(..drain_n);
            self.in_cursor -= drain_n as f64;
        }

        out
    }
}

/// DJ-grade Automix Transition Filter (Low-Pass Sweep, High-Pass Bass-Swap, Warm Echo Tail).
/// Used exclusively during crossfade/Automix handoffs and completely bypassed during normal listening.
#[derive(Debug, Clone)]
pub struct AutomixFilter {
    sample_rate: u32,
    mode: u8, // 0 = Off, 1 = LowPass Sweep, 2 = HighPass Bass-Swap, 3 = Echo-Tail Warmth
    intensity: f32, // 0.0..=1.0
    lp_l: f32,
    lp_r: f32,
    hp_prev_in_l: f32,
    hp_prev_in_r: f32,
    hp_prev_out_l: f32,
    hp_prev_out_r: f32,
    echo_buf_l: Vec<f32>,
    echo_buf_r: Vec<f32>,
    echo_idx: usize,
}

impl AutomixFilter {
    pub fn new(sample_rate: u32) -> Self {
        let sr = sample_rate.max(8000);
        // ~280ms rhythmic DJ delay buffer
        let delay_len = ((sr as usize * 280) / 1000).max(2048);
        Self {
            sample_rate: sr,
            mode: 0,
            intensity: 0.0,
            lp_l: 0.0,
            lp_r: 0.0,
            hp_prev_in_l: 0.0,
            hp_prev_in_r: 0.0,
            hp_prev_out_l: 0.0,
            hp_prev_out_r: 0.0,
            echo_buf_l: vec![0.0; delay_len],
            echo_buf_r: vec![0.0; delay_len],
            echo_idx: 0,
        }
    }

    pub fn set_params(&mut self, mode: u8, intensity: f32) {
        let clamped = intensity.clamp(0.0, 1.0);
        if mode == 0 || clamped <= 0.005 {
            if self.mode != 0 {
                self.reset();
            }
            self.mode = 0;
            self.intensity = 0.0;
        } else {
            self.mode = mode.min(3);
            self.intensity = clamped;
        }
    }

    pub fn is_active(&self) -> bool {
        self.mode != 0 && self.intensity > 0.005
    }

    pub fn update_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8000);
        if self.sample_rate != sr {
            let m = self.mode;
            let inten = self.intensity;
            *self = Self::new(sr);
            self.mode = m;
            self.intensity = inten;
        }
    }

    pub fn reset(&mut self) {
        self.lp_l = 0.0;
        self.lp_r = 0.0;
        self.hp_prev_in_l = 0.0;
        self.hp_prev_in_r = 0.0;
        self.hp_prev_out_l = 0.0;
        self.hp_prev_out_r = 0.0;
        self.echo_buf_l.fill(0.0);
        self.echo_buf_r.fill(0.0);
        self.echo_idx = 0;
    }

    pub fn process_interleaved(&mut self, samples: &mut [f32]) {
        if !self.is_active() {
            return;
        }
        let sr = self.sample_rate as f32;
        let t = self.intensity;
        match self.mode {
            1 => {
                // Smooth DJ Low-Pass Sweep: 18 kHz -> 550 Hz
                let cutoff = 18000.0 * (550.0_f32 / 18000.0).powf(t);
                let dt = 1.0 / sr;
                let rc = 1.0 / (2.0 * std::f32::consts::PI * cutoff);
                let alpha = (dt / (rc + dt)).clamp(0.01, 1.0);
                for chunk in samples.chunks_exact_mut(2) {
                    self.lp_l += alpha * (chunk[0] - self.lp_l);
                    self.lp_r += alpha * (chunk[1] - self.lp_r);
                    chunk[0] = chunk[0] * (1.0 - t) + self.lp_l * t;
                    chunk[1] = chunk[1] * (1.0 - t) + self.lp_r * t;
                }
            }
            2 => {
                // DJ High-Pass Bass-Swap: smoothly removes sub/kick below 280 Hz during transition
                let cutoff = 35.0 + t * 280.0;
                let dt = 1.0 / sr;
                let rc = 1.0 / (2.0 * std::f32::consts::PI * cutoff);
                let alpha = (rc / (rc + dt)).clamp(0.01, 0.999);
                for chunk in samples.chunks_exact_mut(2) {
                    let hp_l = alpha * (self.hp_prev_out_l + chunk[0] - self.hp_prev_in_l);
                    let hp_r = alpha * (self.hp_prev_out_r + chunk[1] - self.hp_prev_in_r);
                    self.hp_prev_in_l = chunk[0];
                    self.hp_prev_in_r = chunk[1];
                    self.hp_prev_out_l = hp_l;
                    self.hp_prev_out_r = hp_r;
                    chunk[0] = chunk[0] * (1.0 - t) + hp_l * t;
                    chunk[1] = chunk[1] * (1.0 - t) + hp_r * t;
                }
            }
            3 => {
                // Warm Echo-Out Tail: filtered rhythmic feedback decay
                let dlen = self.echo_buf_l.len();
                let wet = (t * 0.48).clamp(0.0, 0.5);
                let fb = 0.36;
                for chunk in samples.chunks_exact_mut(2) {
                    let dl = self.echo_buf_l[self.echo_idx];
                    let dr = self.echo_buf_r[self.echo_idx];
                    self.echo_buf_l[self.echo_idx] = (chunk[0] + dl * fb).clamp(-1.0, 1.0);
                    self.echo_buf_r[self.echo_idx] = (chunk[1] + dr * fb).clamp(-1.0, 1.0);
                    self.echo_idx = (self.echo_idx + 1) % dlen;
                    chunk[0] = (chunk[0] * (1.0 - wet * 0.35) + dl * wet).clamp(-1.0, 1.0);
                    chunk[1] = (chunk[1] * (1.0 - wet * 0.35) + dr * wet).clamp(-1.0, 1.0);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod dsp_tests {
    use super::*;

    #[test]
    fn test_biquad_lowshelf_identity() {
        let mut filter = BiquadFilter::new_lowshelf(48000, 1000.0, 0.0, 0.707, 2);
        let out = filter.process_sample(1.0, 0);
        assert!((out - 1.0).abs() < 1e-4);
    }

    #[test]
    fn test_biquad_highshelf_and_notch() {
        let mut hs = BiquadFilter::new_highshelf(48000, 10000.0, 3.0, 0.707, 2);
        let out_hs = hs.process_sample(0.5, 0);
        assert!(out_hs.is_finite());

        let mut notch = BiquadFilter::new_notch(48000, 60.0, 10.0, 2);
        let out_notch = notch.process_sample(0.5, 0);
        assert!(out_notch.is_finite());
    }

    #[test]
    fn test_noise_shaped_dither() {
        let mut dither = NoiseShapedDither::new(2);
        let mut buffer = vec![0.12345f32, -0.67891f32, 0.9999f32, -0.0001f32];
        dither.quantize_16bit(&mut buffer, 2);
        for &s in &buffer {
            assert!(s.is_finite());
            assert!(s.abs() <= 1.05);
        }
    }

    #[test]
    fn test_compressor_dynamics() {
        let mut comp = DynamicCompressor::new(48000, -12.0, 4.0, 5.0, 50.0, 0.0);
        let mut loud_samples = vec![1.0f32; 1000];
        comp.process_interleaved(&mut loud_samples);
        // Compressed samples after attack window should be significantly attenuated below 1.0
        assert!(loud_samples[999] < 0.90);
    }

    #[test]
    fn test_reverb_stability() {
        let mut rev = AlgorithmicReverb::new(48000, 0.5, 0.5, 0.3);
        let mut samples = vec![0.5f32, -0.5f32, 0.0f32, 0.0f32];
        rev.process_interleaved(&mut samples);
        for &s in &samples {
            assert!(s.is_finite());
        }
    }

    #[test]
    fn test_spatial_virtualizer_mono_compatibility() {
        let mut virt = SpatialAudioVirtualizer::new(48000, 2);
        virt.set_enabled(true);

        // Typical stereo music material with high coherent mid content
        let mut samples = vec![0.8f32, 0.75f32, 0.6f32, 0.55f32, 0.9f32, 0.85f32];
        virt.process_interleaved(&mut samples);

        let compatibility = virt.verify_mono_compatibility(&samples);
        assert!(compatibility > 0.80);
    }

    #[test]
    fn test_six_spatial_profiles_distinct_and_stable() {
        let profiles = [
            "dolbyAtmos",
            "dolbyResonance",
            "diracLive",
            "dtsX",
            "meridian",
            "thx",
        ];
        let mut source = Vec::with_capacity(4096);
        for i in 0..2048 {
            let t = i as f32 / 48000.0;
            let l = (2.0 * std::f32::consts::PI * 220.0 * t).sin() * 0.35
                + (2.0 * std::f32::consts::PI * 3200.0 * t).sin() * 0.25;
            let r = (2.0 * std::f32::consts::PI * 220.0 * t).sin() * 0.32
                + (2.0 * std::f32::consts::PI * 1600.0 * t).cos() * 0.22;
            source.push(l);
            source.push(r);
        }

        let mut outputs: Vec<Vec<f32>> = Vec::new();
        for name in profiles {
            let mut virt = SpatialAudioVirtualizer::new(48000, 2);
            virt.set_profile(SpatialProfile::from_name(name), 75.0, 45.0);
            virt.set_enabled(true);
            let mut buf = source.clone();
            virt.process_interleaved(&mut buf);
            assert!(buf.iter().all(|s| s.is_finite() && s.abs() <= 1.25));
            let mono = virt.verify_mono_compatibility(&buf);
            assert!(mono > 0.60, "Profile {} mono compat too low: {}", name, mono);
            outputs.push(buf);
        }

        // Verify each profile produces a genuinely distinct DSP output
        for i in 0..outputs.len() {
            for j in (i + 1)..outputs.len() {
                let diff: f32 = outputs[i]
                    .iter()
                    .zip(outputs[j].iter())
                    .map(|(a, b)| (a - b).abs())
                    .sum();
                assert!(
                    diff > 0.5,
                    "Profiles {} and {} produced near-identical output (diff={})",
                    profiles[i],
                    profiles[j],
                    diff
                );
            }
        }
    }

    #[test]
    fn test_rubato_resampler_f32() {
        let mut resampler = RubatoResampler::new(44100, 48000, 2);
        assert!(resampler.is_resampling());
        // Feed 1024 frames (2048 interleaved f32 samples)
        let input: Vec<f32> = (0..2048).map(|i| ((i as f32) * 0.05).sin() * 0.5).collect();
        let output = resampler.process_interleaved(&input);
        // Resampling should produce output samples
        assert!(!output.is_empty());
        for &s in &output {
            assert!(s.is_finite());
            assert!(s.abs() <= 1.0);
        }
    }

    #[test]
    fn test_8d_audio_rotation_stability() {
        let mut proc = EightDAudioProcessor::new(48000, 2);
        proc.set_enabled(true);
        proc.set_speed_hz(0.5); // 2s full cycle -> 1s (48k frames) flips side
        let mut first_half = vec![0.6f32; 48000]; // 24k frames = 0.5s (~90 deg right)
        proc.process_interleaved(&mut first_half);
        // After rotating right, right channel should dominate near end of 0.5s block
        let tail_l = first_half[first_half.len() - 2].abs();
        let tail_r = first_half[first_half.len() - 1].abs();
        assert!(tail_r > tail_l);
        assert!(first_half.iter().all(|s| s.is_finite() && s.abs() <= 1.5));

        // Continue 1.0s more (~270 deg left)
        let mut next_block = vec![0.6f32; 96000];
        proc.process_interleaved(&mut next_block);
        let tail_l2 = next_block[next_block.len() - 2].abs();
        let tail_r2 = next_block[next_block.len() - 1].abs();
        assert!(tail_l2 > tail_r2);
    }

    #[test]
    fn test_stereo_reverb_tail_and_bypass() {
        let mut rev = AlgorithmicReverb::new(48000, 0.7, 0.4, 0.0);
        assert!(!rev.is_active());
        let mut impulse = vec![0.0f32; 9600];
        impulse[0] = 0.8;
        impulse[1] = 0.8;
        let orig = impulse.clone();
        rev.process_interleaved(&mut impulse);
        assert_eq!(impulse, orig, "Bypassed reverb must be bit-identical");

        rev.set_params(true, 0.75, 0.35, 0.45);
        assert!(rev.is_active());
        rev.process_interleaved(&mut impulse);
        // After ~30ms (2880 interleaved samples), reverb tail should have audible energy
        let tail_energy: f32 = impulse[3000..9000].iter().map(|s| s.abs()).sum();
        assert!(tail_energy > 0.05, "Expected stereo reverb tail energy, got {tail_energy}");
        assert!(impulse.iter().all(|s| s.is_finite()));
    }

    #[test]
    fn test_karaoke_vocal_remover_attenuates_center_vocals_preserves_bass_and_sides() {
        let mut karaoke = KaraokeVocalRemover::new(48000);
        karaoke.set_enabled(true, 1.0);
        let sr = 48000.0f32;
        let frames = 16384usize;
        // Center 1 kHz vocal tone (L == R)
        let mut vocal = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 1000.0 * i as f32 / sr).sin() * 0.6;
            vocal.push(s);
            vocal.push(s);
        }
        karaoke.process_interleaved(&mut vocal);
        let vocal_rms = (vocal[8192..].iter().map(|s| s * s).sum::<f32>() / (vocal.len() - 8192) as f32).sqrt();
        assert!(vocal_rms < 0.08, "Expected center 1kHz vocal strongly cut, got rms={vocal_rms}");

        // Center 70 Hz bass tone (L == R) should remain punchy and untouched
        karaoke.reset();
        let mut bass = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 70.0 * i as f32 / sr).sin() * 0.6;
            bass.push(s);
            bass.push(s);
        }
        karaoke.process_interleaved(&mut bass);
        let bass_rms = (bass[8192..].iter().map(|s| s * s).sum::<f32>() / (bass.len() - 8192) as f32).sqrt();
        assert!(bass_rms > 0.35, "Expected 70Hz center bass preserved, got rms={bass_rms}");

        // Hard-panned stereo instrument (L = +s, R = -s) at 1 kHz should remain full volume
        karaoke.reset();
        let mut side = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 1000.0 * i as f32 / sr).sin() * 0.5;
            side.push(s);
            side.push(-s);
        }
        karaoke.process_interleaved(&mut side);
        let side_rms = (side[8192..].iter().map(|s| s * s).sum::<f32>() / (side.len() - 8192) as f32).sqrt();
        assert!(side_rms > 0.38, "Expected stereo backing instruments preserved, got rms={side_rms}");

        // Rich stereo backing track (300 Hz stereo chord + 1 kHz center vocal) should keep backing full while muting vocal
        karaoke.reset();
        let mut mix = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let t = i as f32 / sr;
            let vocal_tone = (2.0 * std::f32::consts::PI * 1000.0 * t).sin() * 0.45;
            let backing_l = (2.0 * std::f32::consts::PI * 330.0 * t).sin() * 0.35;
            let backing_r = (2.0 * std::f32::consts::PI * 440.0 * t).cos() * 0.35;
            mix.push(vocal_tone + backing_l);
            mix.push(vocal_tone + backing_r);
        }
        karaoke.process_interleaved(&mut mix);
        let mix_rms = (mix[8192..].iter().map(|s| s * s).sum::<f32>() / (mix.len() - 8192) as f32).sqrt();
        assert!(mix_rms > 0.20, "Expected backing music kept audible when vocal is muted, got rms={mix_rms}");
    }

    #[test]
    fn test_align_envelopes_finds_exact_intro_offset() {
        // Synthetic beat pattern at 20ms frames; video has a 12.0s (600 frames) silent intro skit
        let mut audio = vec![0.05f32; 1500];
        for i in (20..1450).step_by(25) {
            audio[i] = if (i / 25) % 4 == 0 { 0.95 } else { 0.45 };
            if i + 1 < audio.len() { audio[i + 1] = audio[i] * 0.6; }
        }
        let mut video = vec![0.02f32; 600];
        video.extend_from_slice(&audio[..1200]);

        let (offset_ms, conf) = align_envelopes_offset_ms(&audio, &video, 20, 1000);
        assert!(conf > 0.85, "Expected high correlation confidence, got {conf}");
        assert!((offset_ms - 12_000).abs() <= 40, "Expected +12000ms offset, got {offset_ms}ms");
    }

    #[test]
    fn test_align_envelopes_rejects_repetitive_chorus_edge_false_lag() {
        // 55s synthetic track (2750 frames at 20ms) where chorus repeats at 0s and ~50s,
        // so true offset is 0ms even though a short 4.2s edge snippet at -50.7s resembles start.
        let mut audio = vec![0.10f32; 2750];
        for i in 0..2750 {
            let phase = (i % 50) as f32 / 50.0;
            audio[i] = 0.25 + 0.45 * (phase * 6.28318).sin().abs();
            // Distinct verse modulation at 8s..42s makes full-window lag=0 decisive
            if i >= 400 && i <= 2100 && (i / 100) % 2 == 0 {
                audio[i] += 0.22;
            }
        }
        let video = audio.clone();
        let (offset_ms, conf) = align_envelopes_offset_ms(&audio, &video, 20, 3500);
        assert!(conf > 0.85, "Expected high confidence at zero lag, got {conf}");
        assert!(offset_ms.abs() <= 100, "Expected ~0ms offset (not false -50s chorus lag), got {offset_ms}ms");
    }
}
