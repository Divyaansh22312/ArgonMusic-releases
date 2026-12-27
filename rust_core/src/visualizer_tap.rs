use std::sync::atomic::{AtomicBool, AtomicU32, AtomicUsize, Ordering};

pub const VISUALIZER_BUFFER_SIZE: usize = 4096;

pub struct VisualizerTap {
    buffer: [AtomicU32; VISUALIZER_BUFFER_SIZE],
    write_head: AtomicUsize,
    is_active: AtomicBool,
}

lazy_static::lazy_static! {
    pub static ref VISUALIZER_TAP: VisualizerTap = VisualizerTap::new();
}

impl Default for VisualizerTap {
    fn default() -> Self {
        Self::new()
    }
}

impl VisualizerTap {
    pub fn new() -> Self {
        Self {
            buffer: std::array::from_fn(|_| AtomicU32::new(0)),
            write_head: AtomicUsize::new(0),
            is_active: AtomicBool::new(false),
        }
    }

    #[inline]
    pub fn set_active(&self, active: bool) {
        self.is_active.store(active, Ordering::Relaxed);
    }

    #[inline]
    pub fn is_active(&self) -> bool {
        self.is_active.load(Ordering::Relaxed)
    }

    /// Thread-safe, wait-free, lock-free, zero-allocation write into circular ring buffer.
    /// Runs on the real-time audio thread without blocking.
    #[inline]
    pub fn write_samples(&self, samples: &[f32]) {
        if !self.is_active.load(Ordering::Relaxed) || samples.is_empty() {
            return;
        }

        let mut head = self.write_head.load(Ordering::Relaxed);
        for &s in samples {
            self.buffer[head % VISUALIZER_BUFFER_SIZE].store(s.to_bits(), Ordering::Relaxed);
            head = head.wrapping_add(1);
        }
        self.write_head.store(head, Ordering::Release);
    }

    /// Reads up to `out.len()` latest samples into `out`.
    pub fn read_recent_samples_slice(&self, out: &mut [f32]) -> usize {
        if out.is_empty() {
            return 0;
        }

        let to_read = out.len().min(VISUALIZER_BUFFER_SIZE);
        let head = self.write_head.load(Ordering::Acquire);
        let start = head.wrapping_sub(to_read);

        for (i, dst) in out.iter_mut().enumerate().take(to_read) {
            let idx = start.wrapping_add(i) % VISUALIZER_BUFFER_SIZE;
            let val_bits = self.buffer[idx].load(Ordering::Relaxed);
            *dst = f32::from_bits(val_bits);
        }
        to_read
    }

    /// Reads up to `max_len` latest samples into `out_ptr`.
    /// Returns the number of samples copied.
    ///
    /// # Safety
    /// `out_ptr` must be non-null and valid for writes of at least `max_len` `f32` elements.
    pub unsafe fn read_recent_samples(&self, out_ptr: *mut f32, max_len: usize) -> usize {
        if out_ptr.is_null() || max_len == 0 {
            return 0;
        }
        let slice = std::slice::from_raw_parts_mut(out_ptr, max_len);
        self.read_recent_samples_slice(slice)
    }

    /// Helper for testing / pure Rust consumers: returns recent samples as a Vec<f32>.
    pub fn get_recent_samples_vec(&self, max_len: usize) -> Vec<f32> {
        let to_read = max_len.min(VISUALIZER_BUFFER_SIZE);
        let mut result = vec![0.0f32; to_read];
        self.read_recent_samples_slice(&mut result);
        result
    }
}

// C-FFI exports for fast zero-overhead interop with Dart FFI
#[no_mangle]
pub extern "C" fn rust_visualizer_set_active(active: bool) {
    VISUALIZER_TAP.set_active(active);
}

#[no_mangle]
pub extern "C" fn rust_visualizer_is_active() -> bool {
    VISUALIZER_TAP.is_active()
}

/// Copies up to `max_len` recent samples into `out_ptr`.
///
/// # Safety
/// `out_ptr` must be valid for writes of `max_len` `f32` values (or null for a no-op).
#[no_mangle]
pub unsafe extern "C" fn rust_visualizer_get_samples(out_ptr: *mut f32, max_len: usize) -> usize {
    VISUALIZER_TAP.read_recent_samples(out_ptr, max_len)
}
