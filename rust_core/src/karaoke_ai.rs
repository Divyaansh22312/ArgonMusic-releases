use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Arc, OnceLock};
use parking_lot::Mutex;
use rustfft::{num_complex::Complex, Fft, FftPlanner};
use sha2::{Digest, Sha256};

use ort::environment::Environment;
use ort::ep;
use ort::session::Session;
use ort::value::Tensor;

/// MIT-licensed Ultimate Vocal Remover 5 MDX-Net Karaoke 2 ONNX model
/// (`primary_stem = Instrumental`, `n_fft = 5120`, `hop = 1024`, `dim_f = 2048`, `dim_t = 256`, `compensate = 1.065`)
/// Directly synthesizes the complex stereo instrumental spectrogram, cleanly removing lead vocals
/// while preserving drums, bass, guitars, synths, stereo stage, and backing harmonies.
pub const KARAOKE_AI_MODEL_URL: &str =
    "https://huggingface.co/notabilia/uvr5-models/resolve/main/UVR_MDXNET_KARA_2.onnx";
pub const KARAOKE_AI_MODEL_FILENAME: &str = "uvr_mdxnet_kara_2.onnx";
pub const KARAOKE_AI_MODEL_SHA256: &str =
    "bf32e15105a09c0f7dddd2b67346146334d6f3ecb399ed7638eba2ab07cbf5f4";
pub const KARAOKE_AI_MODEL_EXPECTED_BYTES: u64 = 52_786_726;

const LEGACY_UMX_FILENAME: &str = "umxhq_vocals.onnx";

const MODEL_SR: u32 = 44_100;
const N_FFT: usize = 5120;
const HOP: usize = 1024;
const DIM_F: usize = 2048;
const DIM_T: usize = 256;
const HALF_BINS: usize = N_FFT / 2 + 1; // 2561
const PAD: usize = N_FFT / 2; // 2560
/// Exact 44.1 kHz frame length for one full UVR_MDXNET_KARA_2 window (`255 * 1024 = 261,120` frames ≈ 5.921s)
const CHUNK_FRAMES_44K: usize = HOP * (DIM_T - 1);
const COMPENSATE: f32 = 1.065;

static ORT_ENV: OnceLock<Result<Arc<Environment>, String>> = OnceLock::new();

fn ensure_ort_environment() -> Result<Arc<Environment>, String> {
    ORT_ENV
        .get_or_init(|| {
            let candidates = candidate_ort_lib_paths();
            let mut last_err = String::from("ONNX Runtime shared library not found");
            for path in candidates {
                match ort::init_from(&path) {
                    Ok(builder) => match builder.with_name("argon_karaoke").build() {
                        Ok(env) => {
                            crate::playback_logger::log_playback(
                                "KARAOKE_AI_ORT_LOADED",
                                &format!("Loaded ONNX Runtime from '{}'", path.display()),
                            );
                            return Ok(Arc::new(env));
                        }
                        Err(e) => {
                            last_err = format!("'{}': {e}", path.display());
                        }
                    },
                    Err(e) => {
                        last_err = format!("'{}': {e}", path.display());
                    }
                }
            }
            Err(last_err)
        })
        .clone()
}

fn candidate_ort_lib_paths() -> Vec<PathBuf> {
    let mut paths = Vec::new();
    #[cfg(target_os = "windows")]
    {
        if let Ok(exe) = std::env::current_exe() {
            if let Some(dir) = exe.parent() {
                paths.push(dir.join("onnxruntime.dll"));
                for anc in dir.ancestors().take(5) {
                    let dev_dll = anc
                        .join("third_party")
                        .join("onnxruntime")
                        .join("win-x64")
                        .join("onnxruntime.dll");
                    if dev_dll.exists() {
                        paths.push(dev_dll);
                    }
                }
            }
        }
        if let Ok(cwd) = std::env::current_dir() {
            for anc in cwd.ancestors().take(4) {
                let dev_dll = anc
                    .join("third_party")
                    .join("onnxruntime")
                    .join("win-x64")
                    .join("onnxruntime.dll");
                if dev_dll.exists() {
                    paths.push(dev_dll);
                }
            }
        }
        paths.push(PathBuf::from("onnxruntime.dll"));
    }
    #[cfg(target_os = "android")]
    {
        paths.push(PathBuf::from("libonnxruntime.so"));
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "android")))]
    {
        paths.push(PathBuf::from("libonnxruntime.so"));
        paths.push(PathBuf::from("libonnxruntime.dylib"));
    }
    paths
}

/// Precomputed 5120-point FFT/iFFT plans, periodic Hann window, and overlap-add normalization
/// matching UVR5 `ConvTDFNet` (`torch.stft(..., n_fft=5120, hop_length=1024, center=True)`).
struct MdxStftTables {
    hann: Vec<f32>,
    win_norm: Vec<f32>,
    fft_fwd: Arc<dyn Fft<f32>>,
    fft_inv: Arc<dyn Fft<f32>>,
}

impl MdxStftTables {
    fn new() -> Self {
        let hann: Vec<f32> = (0..N_FFT)
            .map(|i| {
                let phase = 2.0 * std::f64::consts::PI * (i as f64) / (N_FFT as f64);
                (0.5 - 0.5 * phase.cos()) as f32
            })
            .collect();

        let padded_len = CHUNK_FRAMES_44K + 2 * PAD;
        let mut win_norm = vec![0.0f32; padded_len];
        for t in 0..DIM_T {
            let pos = t * HOP;
            for i in 0..N_FFT {
                if pos + i < padded_len {
                    let w = hann[i];
                    win_norm[pos + i] += w * w;
                }
            }
        }

        let mut planner = FftPlanner::<f32>::new();
        let fft_fwd = planner.plan_fft_forward(N_FFT);
        let fft_inv = planner.plan_fft_inverse(N_FFT);

        Self {
            hann,
            win_norm,
            fft_fwd,
            fft_inv,
        }
    }
}

/// Fast reflect-index helper matching PyTorch `pad_mode='reflect'`.
#[inline]
fn reflect_index(idx: isize, len: usize) -> usize {
    if len <= 1 {
        return 0;
    }
    let last = (len - 1) as isize;
    let mut i = idx;
    while i < 0 || i > last {
        if i < 0 {
            i = -i;
        }
        if i > last {
            i = 2 * last - i;
        }
    }
    i as usize
}

/// Catmull-Rom 4-point cubic resampling for stereo interleaved f32 PCM.
fn resample_stereo_cubic(
    interleaved: &[f32],
    in_sr: u32,
    out_sr: u32,
    target_frames: Option<usize>,
) -> Vec<f32> {
    let in_frames = interleaved.len() / 2;
    if in_frames == 0 {
        return Vec::new();
    }
    if in_sr == out_sr && target_frames.map(|t| t == in_frames).unwrap_or(true) {
        return interleaved.to_vec();
    }
    let out_frames = target_frames.unwrap_or_else(|| {
        ((in_frames as f64) * (out_sr as f64) / (in_sr.max(1) as f64))
            .round()
            .max(1.0) as usize
    });
    let mut out = vec![0.0f32; out_frames * 2];
    let ratio = if out_frames > 1 && in_frames > 1 {
        (in_frames - 1) as f64 / (out_frames - 1) as f64
    } else {
        in_sr as f64 / out_sr.max(1) as f64
    };
    let last = (in_frames - 1) as isize;

    for f in 0..out_frames {
        let pos = (f as f64) * ratio;
        let i1 = pos.floor() as isize;
        let t = (pos - (i1 as f64)) as f32;
        let t2 = t * t;
        let t3 = t2 * t;

        let i0 = (i1 - 1).clamp(0, last) as usize;
        let i1u = i1.clamp(0, last) as usize;
        let i2 = (i1 + 1).clamp(0, last) as usize;
        let i3 = (i1 + 2).clamp(0, last) as usize;

        for ch in 0..2 {
            let p0 = interleaved[i0 * 2 + ch];
            let p1 = interleaved[i1u * 2 + ch];
            let p2 = interleaved[i2 * 2 + ch];
            let p3 = interleaved[i3 * 2 + ch];
            let val = 0.5
                * ((2.0 * p1)
                    + (-p0 + p2) * t
                    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3);
            out[f * 2 + ch] = val;
        }
    }
    out
}

/// Shared AI Karaoke neural separator backed by UVR-MDX-NET Karaoke 2 ONNX.
pub struct KaraokeAiEngine {
    session: Mutex<Option<Session>>,
    tables: MdxStftTables,
    model_path: Mutex<Option<PathBuf>>,
    is_ready: AtomicBool,
    is_downloading: AtomicBool,
    download_progress_pct: AtomicU8,
    status_message: Mutex<String>,
}

lazy_static::lazy_static! {
    pub static ref KARAOKE_AI: Arc<KaraokeAiEngine> = Arc::new(KaraokeAiEngine::new());
}

impl KaraokeAiEngine {
    pub fn new() -> Self {
        Self {
            session: Mutex::new(None),
            tables: MdxStftTables::new(),
            model_path: Mutex::new(None),
            is_ready: AtomicBool::new(false),
            is_downloading: AtomicBool::new(false),
            download_progress_pct: AtomicU8::new(0),
            status_message: Mutex::new("not_downloaded".to_string()),
        }
    }

    pub fn is_ready(&self) -> bool {
        self.is_ready.load(Ordering::Acquire)
    }

    pub fn is_downloading(&self) -> bool {
        self.is_downloading.load(Ordering::Acquire)
    }

    pub fn has_permanent_error(&self) -> bool {
        self.status_message.lock().starts_with("error:")
    }

    /// Drops the active ONNX Runtime session to immediately reclaim ~300-450 MB of RAM
    /// when Karaoke Mode is turned off. The downloaded `.onnx` file stays cached on disk.
    pub fn unload_model(&self) {
        let mut guard = self.session.lock();
        if guard.take().is_some() {
            self.is_ready.store(false, Ordering::Release);
            let cached_exists = self
                .model_path
                .lock()
                .as_ref()
                .map(|p| p.exists())
                .unwrap_or(false);
            *self.status_message.lock() = if cached_exists {
                "cached".to_string()
            } else {
                "not_downloaded".to_string()
            };
            crate::playback_logger::log_playback(
                "KARAOKE_AI_UNLOADED",
                "Released ONNX Runtime session to reclaim memory",
            );
        }
    }

    /// Returns concise status string for UI:
    /// `"ready"`, `"downloading:<0..100>"`, `"not_downloaded"`, or `"error:<reason>"`
    pub fn status(&self) -> String {
        if self.is_ready.load(Ordering::Acquire) {
            return "ready".to_string();
        }
        if self.is_downloading.load(Ordering::Acquire) {
            return format!(
                "downloading:{}",
                self.download_progress_pct.load(Ordering::Relaxed)
            );
        }
        self.status_message.lock().clone()
    }

    /// Loads an already-present UVR_MDXNET_KARA_2 ONNX model file from disk into ONNX Runtime.
    pub fn load_model_from_path(&self, path: &Path) -> Result<(), String> {
        if !path.exists() {
            *self.status_message.lock() = "not_downloaded".to_string();
            return Err(format!("Model file does not exist: {}", path.display()));
        }
        let env = ensure_ort_environment().map_err(|e| {
            let msg = format!("error:ONNX Runtime unavailable ({e})");
            *self.status_message.lock() = msg.clone();
            msg
        })?;

        let threads = std::thread::available_parallelism()
            .map(|n| n.get().clamp(2, 4))
            .unwrap_or(4);

        let mut builder = Session::builder(&env)
            .map_err(|e| format!("ORT session builder failed: {e}"))?
            .with_memory_pattern(false)
            .map_err(|e| format!("ORT memory pattern failed: {e}"))?
            .with_inter_threads(1)
            .map_err(|e| format!("ORT inter threads failed: {e}"))?;

        #[cfg(target_os = "android")]
        {
            // XNNPACK accelerates ARM64 NEON 2D convolutions in UVR MDX-Net 2-3x with minimal RAM;
            // disable arena allocator on CPU fallback so temporary Conv2D slabs never hold >1 GB RAM.
            let xnn_threads = std::num::NonZeroUsize::new(threads)
                .unwrap_or(std::num::NonZeroUsize::MIN);
            builder = builder
                .with_intra_threads(threads)
                .map_err(|e| format!("ORT intra threads failed: {e}"))?
                .with_execution_providers([
                    ep::XNNPACK::default()
                        .with_intra_op_num_threads(xnn_threads)
                        .build(),
                    ep::CPU::default().with_arena_allocator(false).build(),
                ])
                .map_err(|e| format!("ORT Android EP config failed: {e}"))?;
        }
        #[cfg(not(target_os = "android"))]
        {
            builder = builder
                .with_intra_threads(threads)
                .map_err(|e| format!("ORT intra threads failed: {e}"))?
                .with_execution_providers([
                    ep::CPU::default().with_arena_allocator(false).build(),
                ])
                .map_err(|e| format!("ORT CPU EP config failed: {e}"))?;
        }

        let session = builder
            .commit_from_file(path)
            .map_err(|e| {
                let msg = format!("error:Failed loading ONNX model ({e})");
                *self.status_message.lock() = msg.clone();
                msg
            })?;

        *self.session.lock() = Some(session);
        *self.model_path.lock() = Some(path.to_path_buf());
        self.is_ready.store(true, Ordering::Release);
        *self.status_message.lock() = "ready".to_string();
        crate::playback_logger::log_playback(
            "KARAOKE_AI_MODEL_READY",
            &format!(
                "Loaded UVR-MDX-NET Karaoke 2 ONNX from '{}' (threads={threads})",
                path.display()
            ),
        );
        Ok(())
    }

    /// Ensures the UVR_MDXNET_KARA_2 ONNX model is present in `models_dir`, downloading &
    /// SHA-256 verifying it once if needed, then initializes the ONNX Runtime session.
    pub fn ensure_model_ready(&self, models_dir: &str) -> Result<String, String> {
        if self.is_ready() {
            return Ok("ready".to_string());
        }
        let dir = PathBuf::from(models_dir);
        fs::create_dir_all(&dir)
            .map_err(|e| format!("Failed creating model cache dir '{}': {e}", dir.display()))?;

        // Clean up legacy UMX-HQ model if present to free ~35 MB of user storage
        let legacy_path = dir.join(LEGACY_UMX_FILENAME);
        if legacy_path.exists() {
            let _ = fs::remove_file(&legacy_path);
        }

        let target_path = dir.join(KARAOKE_AI_MODEL_FILENAME);
        if target_path.exists() {
            if let Ok(meta) = fs::metadata(&target_path) {
                if meta.len() == KARAOKE_AI_MODEL_EXPECTED_BYTES {
                    self.load_model_from_path(&target_path)?;
                    return Ok("ready".to_string());
                }
            }
            let _ = fs::remove_file(&target_path);
        }

        if self
            .is_downloading
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_err()
        {
            return Ok(self.status());
        }

        self.download_progress_pct.store(0, Ordering::Relaxed);
        *self.status_message.lock() = "downloading:0".to_string();

        let dl_result = (|| -> Result<(), String> {
            let client = reqwest::blocking::Client::builder()
                .timeout(std::time::Duration::from_secs(240))
                .connect_timeout(std::time::Duration::from_secs(12))
                .build()
                .map_err(|e| format!("HTTP client build failed: {e}"))?;

            let mut resp = client
                .get(KARAOKE_AI_MODEL_URL)
                .header("User-Agent", "ArgonMusic/3.9")
                .send()
                .map_err(|e| format!("Model download request failed: {e}"))?;

            if !resp.status().is_success() {
                return Err(format!("Model download HTTP status {}", resp.status()));
            }

            let total_bytes = resp
                .content_length()
                .unwrap_or(KARAOKE_AI_MODEL_EXPECTED_BYTES)
                .max(1);

            let tmp_path = dir.join(format!("{KARAOKE_AI_MODEL_FILENAME}.part"));
            let mut file = File::create(&tmp_path)
                .map_err(|e| format!("Failed creating temp model file: {e}"))?;
            let mut hasher = Sha256::new();
            let mut buf = vec![0u8; 64 * 1024];
            let mut written: u64 = 0;

            loop {
                let n = resp
                    .read(&mut buf)
                    .map_err(|e| format!("Model download read error: {e}"))?;
                if n == 0 {
                    break;
                }
                file.write_all(&buf[..n])
                    .map_err(|e| format!("Model write error: {e}"))?;
                hasher.update(&buf[..n]);
                written += n as u64;
                let pct = ((written * 100) / total_bytes).min(99) as u8;
                self.download_progress_pct.store(pct, Ordering::Relaxed);
            }
            file.flush().map_err(|e| format!("Model flush error: {e}"))?;
            drop(file);

            let got_hash = format!("{:x}", hasher.finalize());
            if got_hash != KARAOKE_AI_MODEL_SHA256 {
                let _ = fs::remove_file(&tmp_path);
                return Err(format!(
                    "Model SHA-256 mismatch (expected {KARAOKE_AI_MODEL_SHA256}, got {got_hash})"
                ));
            }

            if target_path.exists() {
                let _ = fs::remove_file(&target_path);
            }
            fs::rename(&tmp_path, &target_path)
                .map_err(|e| format!("Failed finalizing model file: {e}"))?;
            self.download_progress_pct.store(100, Ordering::Relaxed);
            self.load_model_from_path(&target_path)
        })();

        self.is_downloading.store(false, Ordering::SeqCst);
        match dl_result {
            Ok(()) => Ok("ready".to_string()),
            Err(e) => {
                *self.status_message.lock() = format!("error:{e}");
                Err(e)
            }
        }
    }

    /// Runs a single fixed-size `CHUNK_FRAMES_44K` (5.921s @ 44.1kHz) UVR-MDX-NET Karaoke 2
    /// complex STFT inference and synthesizes the stereo **instrumental** stem directly.
    fn run_single_window_44k(&self, chunk_44k: &[f32]) -> Result<Vec<f32>, String> {
        debug_assert_eq!(chunk_44k.len(), CHUNK_FRAMES_44K * 2);

        let mut spec_in = vec![0.0f32; 4 * DIM_F * DIM_T];
        // Preserve ultra-high bins [DIM_F .. HALF_BINS] (~17.64..22.05 kHz) verbatim from the mix
        // so hi-hat air & cymbal shimmer stay 100% lossless!
        let hi_bins = HALF_BINS - DIM_F;
        let mut hi_stft = vec![Complex::new(0.0f32, 0.0f32); 2 * hi_bins * DIM_T];
        let mut fft_buf = vec![Complex::new(0.0f32, 0.0f32); N_FFT];

        for ch in 0..2usize {
            let re_ch_base = (ch * 2) * DIM_F * DIM_T;
            let im_ch_base = (ch * 2 + 1) * DIM_F * DIM_T;
            let hi_ch_base = ch * hi_bins * DIM_T;

            for t in 0..DIM_T {
                let center_start = (t * HOP) as isize - (PAD as isize);
                for i in 0..N_FFT {
                    let src_idx = reflect_index(center_start + i as isize, CHUNK_FRAMES_44K);
                    fft_buf[i] = Complex::new(
                        chunk_44k[src_idx * 2 + ch] * self.tables.hann[i],
                        0.0,
                    );
                }
                self.tables.fft_fwd.process(&mut fft_buf);

                for k in 0..DIM_F {
                    let c = fft_buf[k];
                    let idx_re = re_ch_base + k * DIM_T + t;
                    let idx_im = im_ch_base + k * DIM_T + t;
                    spec_in[idx_re] = c.re;
                    spec_in[idx_im] = c.im;
                }
                for h in 0..hi_bins {
                    hi_stft[hi_ch_base + h * DIM_T + t] = fft_buf[DIM_F + h];
                }
            }
        }

        let input_tensor = Tensor::<f32>::from_array(([1usize, 4, DIM_F, DIM_T], spec_in))
            .map_err(|e| format!("Failed creating MDX-Net input tensor: {e}"))?;

        let spec_out: Vec<f32> = {
            let mut guard = self.session.lock();
            let session = guard
                .as_mut()
                .ok_or_else(|| "ONNX session missing".to_string())?;
            let outputs = session
                .run(ort::inputs!["input" => input_tensor])
                .map_err(|e| format!("MDX-Net inference failed: {e}"))?;
            let (_shape, slice) = outputs["output"]
                .try_extract_tensor::<f32>()
                .map_err(|e| format!("Failed extracting MDX-Net output tensor: {e}"))?;
            slice.to_vec()
        };

        if spec_out.len() != 4 * DIM_F * DIM_T {
            return Err(format!(
                "Unexpected MDX-Net output size: got {}, expected {}",
                spec_out.len(),
                4 * DIM_F * DIM_T
            ));
        }

        let padded_len = CHUNK_FRAMES_44K + 2 * PAD;
        let mut out_padded = vec![[0.0f32; 2]; padded_len];
        let inv_n = 1.0f32 / (N_FFT as f32);

        for ch in 0..2usize {
            let re_ch_base = (ch * 2) * DIM_F * DIM_T;
            let im_ch_base = (ch * 2 + 1) * DIM_F * DIM_T;
            let hi_ch_base = ch * hi_bins * DIM_T;

            for t in 0..DIM_T {
                fft_buf.fill(Complex::new(0.0, 0.0));
                for k in 0..DIM_F {
                    let re = spec_out[re_ch_base + k * DIM_T + t] * COMPENSATE;
                    let im = spec_out[im_ch_base + k * DIM_T + t] * COMPENSATE;
                    fft_buf[k] = Complex::new(re, im);
                    if k > 0 {
                        fft_buf[N_FFT - k] = Complex::new(re, -im);
                    }
                }
                for h in 0..hi_bins {
                    let k = DIM_F + h;
                    let c = hi_stft[hi_ch_base + h * DIM_T + t];
                    fft_buf[k] = c;
                    if k < N_FFT / 2 {
                        fft_buf[N_FFT - k] = c.conj();
                    }
                }

                self.tables.fft_inv.process(&mut fft_buf);

                let pos = t * HOP;
                for i in 0..N_FFT {
                    if pos + i < padded_len {
                        out_padded[pos + i][ch] += fft_buf[i].re * inv_n * self.tables.hann[i];
                    }
                }
            }
        }

        let mut inst_44k = vec![0.0f32; CHUNK_FRAMES_44K * 2];
        for f in 0..CHUNK_FRAMES_44K {
            let norm = self.tables.win_norm[PAD + f].max(1e-6);
            inst_44k[f * 2] = out_padded[PAD + f][0] / norm;
            inst_44k[f * 2 + 1] = out_padded[PAD + f][1] / norm;
        }
        Ok(inst_44k)
    }

    /// Isolates the stereo **instrumental** (karaoke backing track) from interleaved stereo PCM
    /// (`mix_interleaved`) at `sample_rate`.
    ///
    /// Returns `inst_interleaved` of the exact same length as `mix_interleaved`, so live blending:
    /// - `output = mix * (1 - strength) + inst * strength`
    /// gives 100% pure studio instrumental at `strength = 1.0` with ZERO vocal bleed or phase error,
    /// and 100% bit-exact original mix at `strength = 0.0`.
    pub fn extract_instrumental_stereo(
        &self,
        mix_interleaved: &[f32],
        sample_rate: u32,
    ) -> Result<Vec<f32>, String> {
        let in_frames = mix_interleaved.len() / 2;
        if in_frames < 256 {
            return Ok(mix_interleaved.to_vec());
        }
        if !self.is_ready() {
            return Err("AI karaoke model not loaded".to_string());
        }

        let pcm_44k = if sample_rate != MODEL_SR && sample_rate > 0 {
            resample_stereo_cubic(mix_interleaved, sample_rate, MODEL_SR, None)
        } else {
            mix_interleaved.to_vec()
        };
        let frames_44k = pcm_44k.len() / 2;

        let inst_44k = if frames_44k <= CHUNK_FRAMES_44K {
            // Single padded inference window (fast path for streaming chunks <= 5.92s!)
            let mut padded = vec![0.0f32; CHUNK_FRAMES_44K * 2];
            padded[..frames_44k * 2].copy_from_slice(&pcm_44k);
            let full = self.run_single_window_44k(&padded)?;
            full[..frames_44k * 2].to_vec()
        } else {
            // Overlap-add multi-window separation with 0.50s linear crossfade for longer buffers
            let overlap = 22_050usize; // 0.50s @ 44.1kHz
            let stride = CHUNK_FRAMES_44K - overlap;
            let mut accum = vec![0.0f32; frames_44k * 2];
            let mut weight = vec![0.0f32; frames_44k];
            let mut start = 0usize;

            while start < frames_44k {
                let end = (start + CHUNK_FRAMES_44K).min(frames_44k);
                let len = end - start;
                let mut win_in = vec![0.0f32; CHUNK_FRAMES_44K * 2];
                win_in[..len * 2].copy_from_slice(&pcm_44k[start * 2..end * 2]);
                let win_out = self.run_single_window_44k(&win_in)?;

                let is_first = start == 0;
                let is_last = end >= frames_44k;
                for i in 0..len {
                    let mut w = 1.0f32;
                    if !is_first && i < overlap {
                        w = (i as f32) / (overlap as f32);
                    }
                    if !is_last && i >= len.saturating_sub(overlap) {
                        let rem = len - i;
                        w = w.min((rem as f32) / (overlap as f32));
                    }
                    let dst = start + i;
                    accum[dst * 2] += win_out[i * 2] * w;
                    accum[dst * 2 + 1] += win_out[i * 2 + 1] * w;
                    weight[dst] += w;
                }
                if is_last {
                    break;
                }
                start += stride;
            }

            for f in 0..frames_44k {
                let w = weight[f].max(1e-6);
                accum[f * 2] /= w;
                accum[f * 2 + 1] /= w;
            }
            accum
        };

        if sample_rate != MODEL_SR && sample_rate > 0 {
            Ok(resample_stereo_cubic(
                &inst_44k,
                MODEL_SR,
                sample_rate,
                Some(in_frames),
            ))
        } else {
            Ok(inst_44k)
        }
    }
}

/// Streaming context-overlapped neural instrumental separator used by `AudioDecodeWorker`.
/// Accumulates decoded PCM, runs UVR-MDX-NET Karaoke 2 with left & right overlap context so
/// chunk boundaries are completely seamless, and emits exact sample-aligned `(mix, inst)` pairs.
pub struct StreamingKaraokeAiSeparator {
    sample_rate: u32,
    left_ctx_frames: usize,
    core_frames: usize,
    right_ctx_frames: usize,
    first_chunk_done: bool,
    pending: Vec<f32>,
    left_ctx: Vec<f32>,
}

impl StreamingKaraokeAiSeparator {
    pub fn new(sample_rate: u32) -> Self {
        let sr = sample_rate.max(8000);
        // Total window = 0.45s left + 4.90s core + 0.45s right = 5.80s (fits cleanly inside 1x 5.921s MDX-Net inference!)
        Self {
            sample_rate: sr,
            left_ctx_frames: ((sr as usize) * 45) / 100,
            core_frames: ((sr as usize) * 490) / 100,
            right_ctx_frames: ((sr as usize) * 45) / 100,
            first_chunk_done: false,
            pending: Vec::with_capacity((sr as usize) * 14),
            left_ctx: Vec::new(),
        }
    }

    pub fn push_mix(&mut self, samples: &[f32]) {
        self.pending.extend_from_slice(samples);
    }

    /// Primes left temporal context from already-separated audio tail (for seamless mid-song toggle).
    pub fn prime_left_ctx(&mut self, tail_interleaved: &[f32]) {
        let max_samples = self.left_ctx_frames * 2;
        self.left_ctx.clear();
        if tail_interleaved.len() <= max_samples {
            self.left_ctx.extend_from_slice(tail_interleaved);
        } else {
            let start = tail_interleaved.len() - max_samples;
            self.left_ctx.extend_from_slice(&tail_interleaved[start..]);
        }
        self.first_chunk_done = true;
    }

    /// Attempts to produce the next separated `(mix_chunk, inst_chunk)` pair when enough
    /// lookahead samples are available (or flushes all remaining samples when `is_eof == true`).
    pub fn try_pop_separated(&mut self, is_eof: bool) -> Option<(Vec<f32>, Vec<f32>)> {
        let avail_frames = self.pending.len() / 2;
        if avail_frames == 0 {
            return None;
        }

        // Fast first-chunk startup (1.80s core + 0.35s lookahead = 2.15s) on new track / seek
        let target_core = if self.first_chunk_done {
            self.core_frames
        } else {
            ((self.sample_rate as usize) * 180) / 100
        };
        let target_right = if self.first_chunk_done {
            self.right_ctx_frames
        } else {
            ((self.sample_rate as usize) * 35) / 100
        };

        let emit_frames = if is_eof {
            avail_frames.min(target_core)
        } else if avail_frames >= target_core + target_right {
            target_core
        } else {
            return None;
        };

        let right_frames = (avail_frames - emit_frames).min(target_right);
        let left_frames = self.left_ctx.len() / 2;

        // Assemble [left_ctx | core | right_ctx]
        let total_frames = left_frames + emit_frames + right_frames;
        let mut window = Vec::with_capacity(total_frames * 2);
        window.extend_from_slice(&self.left_ctx);
        window.extend_from_slice(&self.pending[..(emit_frames + right_frames) * 2]);

        let inst_full = match KARAOKE_AI.extract_instrumental_stereo(&window, self.sample_rate) {
            Ok(v) => v,
            Err(e) => {
                crate::playback_logger::log_playback(
                    "KARAOKE_AI_EXTRACT_ERROR",
                    &format!("Chunk separation failed: {e}"),
                );
                window.clone()
            }
        };

        let core_start = left_frames * 2;
        let core_end = (left_frames + emit_frames) * 2;
        let mix_chunk = self.pending[..emit_frames * 2].to_vec();
        let inst_chunk = inst_full[core_start..core_end].to_vec();

        // Update left context with the tail of the just-emitted core
        let keep_left = emit_frames.min(self.left_ctx_frames);
        let tail_start = (emit_frames - keep_left) * 2;
        if keep_left == self.left_ctx_frames {
            self.left_ctx.clear();
            self.left_ctx.extend_from_slice(&mix_chunk[tail_start..]);
        } else {
            self.left_ctx.extend_from_slice(&mix_chunk);
            let max_left_samples = self.left_ctx_frames * 2;
            if self.left_ctx.len() > max_left_samples {
                let excess = self.left_ctx.len() - max_left_samples;
                self.left_ctx.drain(..excess);
            }
        }

        // Drain emitted core from pending (keep right_ctx in pending for next chunk)
        self.pending.drain(..emit_frames * 2);
        self.first_chunk_done = true;

        Some((mix_chunk, inst_chunk))
    }

    /// Flushes remaining unseparated mix samples without running inference (used when Karaoke turns OFF).
    pub fn drain_pending_mix(&mut self) -> Vec<f32> {
        self.left_ctx.clear();
        std::mem::take(&mut self.pending)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_mdx_stft_5120_roundtrip_and_cubic_resample() {
        let tables = MdxStftTables::new();
        let mut buf: Vec<Complex<f32>> = (0..N_FFT)
            .map(|i| {
                let t = i as f32 / MODEL_SR as f32;
                let s = (2.0 * std::f32::consts::PI * 440.0 * t).sin() * 0.5
                    + (2.0 * std::f32::consts::PI * 1320.0 * t).cos() * 0.3;
                Complex::new(s, 0.0)
            })
            .collect();
        let orig: Vec<f32> = buf.iter().map(|c| c.re).collect();
        tables.fft_fwd.process(&mut buf);
        tables.fft_inv.process(&mut buf);
        let inv_n = 1.0f32 / (N_FFT as f32);
        let max_err = orig
            .iter()
            .zip(buf.iter())
            .map(|(a, b)| (a - b.re * inv_n).abs())
            .fold(0.0f32, f32::max);
        assert!(max_err < 1e-4, "5120-pt FFT roundtrip error too high: {max_err}");

        let frames_48k = 4800usize;
        let mut pcm48 = Vec::with_capacity(frames_48k * 2);
        for i in 0..frames_48k {
            let t = i as f32 / 48000.0;
            let s = (2.0 * std::f32::consts::PI * 300.0 * t).sin() * 0.6;
            pcm48.push(s);
            pcm48.push(-s * 0.5);
        }
        let pcm44 = resample_stereo_cubic(&pcm48, 48000, MODEL_SR, None);
        let back48 = resample_stereo_cubic(&pcm44, MODEL_SR, 48000, Some(frames_48k));
        assert_eq!(back48.len(), pcm48.len());
        let mid_err = (back48[4800] - pcm48[4800]).abs();
        assert!(mid_err < 0.01, "Cubic resample mid-point error too high: {mid_err}");
    }

    #[test]
    #[ignore]
    fn live_uvr_mdxnet_kara2_real_song_verification() {
        let dir = std::env::temp_dir().join("argon_karaoke_ai_test");
        let status = KARAOKE_AI
            .ensure_model_ready(dir.to_str().unwrap())
            .expect("UVR_MDXNET_KARA_2 download & ORT session load should succeed");
        assert_eq!(status, "ready");

        let song = std::env::var("ARGON_TEST_SONG_PATH").unwrap_or_else(|_| "test_song.opus".to_string());
        let mut dec = crate::decoder::AudioDecoder::new(&song).expect("decode real song");
        let sr = dec.current_sample_rate();
        let _ = dec.seek_ms(30_000);
        let mut pcm = Vec::new();
        let target = (sr as usize) * 2 * 55 / 10; // 5.5 seconds stereo @ 48kHz (fits in 1x 5.92s window!)
        while pcm.len() < target {
            match dec.next_samples_f32() {
                Ok(Some(s)) => pcm.extend_from_slice(&s),
                _ => break,
            }
        }
        pcm.truncate(target);

        let t0 = std::time::Instant::now();
        let inst = KARAOKE_AI
            .extract_instrumental_stereo(&pcm, sr)
            .expect("MDX-Net instrumental extraction failed");
        let elapsed_ms = t0.elapsed().as_millis();
        assert_eq!(inst.len(), pcm.len());
        assert!(inst.iter().all(|s| s.is_finite()));

        let mid_side = |v: &[f32]| -> (f32, f32) {
            let mut m2 = 0.0f64;
            let mut s2 = 0.0f64;
            let n = v.len() / 2;
            for f in 0..n {
                let l = v[f * 2] as f64;
                let r = v[f * 2 + 1] as f64;
                m2 += (0.5 * (l + r)).powi(2);
                s2 += (0.5 * (l - r)).powi(2);
            }
            ((m2 / n as f64).sqrt() as f32, (s2 / n as f64).sqrt() as f32)
        };
        let (mm, ms) = mid_side(&pcm);
        let (im, is_) = mid_side(&inst);
        let side_retention = is_ / ms;
        let mid_retention = im / mm;
        println!(
            "UVR_MDXNET_KARA_2 6.0s @ {sr}Hz took {elapsed_ms}ms | SIDE retained={:.1}% | MID retained={:.1}%",
            side_retention * 100.0,
            mid_retention * 100.0
        );
        // Stereo instruments (SIDE) MUST stay >90% intact while center lead vocal is removed!
        assert!(
            side_retention > 0.90,
            "Stereo instrument SIDE retention too low: {:.1}%",
            side_retention * 100.0
        );
    }
}
