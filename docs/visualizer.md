# ArgonMusic Audio Visualizer Architecture & Specification

## Overview
Part 6 of `PATCH_NEW_FEATURES.md` implements a hardware-accelerated, high-fidelity 3D audio visualizer system for ArgonMusic. It is designed under the project's core principles: **Audio Quality First (Priority 1)**, **Optimization & Zero Glitch (Priority 2)**, and **UI Polish (Priority 3)**.

---

## 1. Zero-Overhead Audio Tap & Lock-Free Ring Buffer

### Design Constraints
The audio callback runs on a high-priority, real-time operating system thread (WASAPI on Windows, AAudio / Oboe on Android). It must never block, allocate heap memory, or acquire locks that could cause priority inversion or buffer underruns.

### Implementation (`rust_core/src/visualizer_tap.rs`)
- **Lock-Free Atomic Ring Buffer**: Uses a circular buffer of `AtomicU32` elements storing raw IEEE-754 `f32` bit patterns (`s.to_bits()`).
- **Wait-Free Write Head**: Updates a single `AtomicUsize` write head using `Ordering::Release`.
- **Zero Allocations**: Sample writing performs zero vector allocations or dynamic allocations.
- **Lazy Tap Enablement**: Protected by an `AtomicBool` (`is_active`). When no visualizer view is open, the tap is completely dormant and returns immediately (`O(1)` overhead < 2 nanoseconds per block).
- **C-FFI Interface**:
  ```rust
  #[no_mangle]
  pub extern "C" fn rust_visualizer_set_active(active: bool);
  #[no_mangle]
  pub extern "C" fn rust_visualizer_is_active() -> bool;
  #[no_mangle]
  pub extern "C" fn rust_visualizer_get_samples(out_ptr: *mut f32, max_len: usize) -> usize;
  ```

---

## 2. Audio FFT Engine (`app/lib/domain/visualizer/audio_fft.dart`)

### Cooley-Tukey Radix-2 DIT FFT
- Precomputes bit-reversal lookup tables and twiddle factor sine/cosine tables during initialization.
- Transforms 1024 samples per frame in sub-millisecond execution time.
- Uses reusable static Float32List working buffers (`_real`, `_imag`, `_magnitudes`) to eliminate Dart garbage collection pauses during 60/120/144 FPS rendering.

### Windowing Functions
Supported spectral window functions:
1. **Hann**: $\displaystyle w(n) = 0.5 \left(1 - \cos\frac{2\pi n}{N-1}\right)$
2. **Blackman**: $\displaystyle w(n) = 0.42 - 0.5 \cos\frac{2\pi n}{N-1} + 0.08 \cos\frac{4\pi n}{N-1}$ (Default: $> 58\text{dB}$ side-lobe attenuation)
3. **Hamming**: $\displaystyle w(n) = 0.54 - 0.46 \cos\frac{2\pi n}{N-1}$
4. **Rectangular**: $w(n) = 1.0$

### Human-Ear Logarithmic Frequency Bands
- Converts linear FFT bins into logarithmic psychoacoustic frequency bands (16 to 128 bands, default 48 bands).
- Frequencies span $20\text{Hz}$ to $20,000\text{Hz}$.
- Applies an equal-loudness pre-emphasis curve to compensate for $1/f$ pink-noise acoustic falloff and human ear sensitivity.

### Asymmetric Temporal Smoothing & Peak Hold
- **Fast Attack**: Instant response to percussive transients ($\alpha_{\text{attack}} = 0.85$).
- **Smooth Decay**: Organic release preventing visual jitter ($\alpha_{\text{decay}} = 0.22$).
- **Peak Hold with Gravity**: Caps hold position for $200\text{ms}$ before accelerating downward under gravity.

### Spectral Flux Beat Detection & Tempo Estimation
- Computes spectral flux on sub-bass energy ($20 - 250\text{Hz}$):
  $$\text{Flux}(t) = \max\left(0, E_{\text{bass}}(t) - E_{\text{bass}}(t-1)\right)$$
- Maintains rolling history ($\sim 0.7\text{s}$) to calculate moving mean $\mu_{\text{flux}}$ and standard deviation $\sigma_{\text{flux}}$.
- Dynamic onset threshold:
  $$\text{Threshold} = \mu_{\text{flux}} + 1.35 \cdot \sigma_{\text{flux}}$$
- Enforces $220\text{ms}$ refractory period to eliminate double-triggering.
- Tracks inter-onset intervals (IOI) and computes median tempo in BPM ($75 - 165\text{BPM}$ musical range).

---

## 3. Visualization Styles & Painters

### 1. 3D Bars (`VisualizerStyle.bars`)
- Perspective-tilted 3D vertical columns with customizable spacing and corner rounding.
- Linear gradient fills matching active preset colors.
- Independent glowing peak caps with gravity falloff.
- Camera pitch tilt ($0.1 - 1.0$) for realistic depth.

### 2. 3D Ring (`VisualizerStyle.ring`)
- Polar circular audio spectrum with mirror symmetry.
- Inner core pulses radially with beat intensity and sub-bass energy.
- Radial frequency bars radiating outward with gradient interpolation.
- Outer floating peak cap beads.

### 3. 3D Terrain (`VisualizerStyle.terrain`)
- Perspective-projected 3D wireframe and ribbon mesh flowing towards the camera over time.
- Uses a circular ring buffer of past 24 FFT frames to form a rolling spectrogram waterfall.
- Camera pitch angle creates an infinite synthwave-style horizon.

### 4. Reactive Particle Field (`ParticleFieldWidget`)
- Particle physics simulation running on the GPU/Canvas.
- Particles energize and burst radially on detected beats.
- Velocities and lifespans modulated by bass, mid, and treble dynamics.
- Zero allocations during paint cycle via reusable particle pool.

### 5. Album Artwork Visualization (`AlbumArtworkVisualizer`)
- Reactive spring scale pulse on beats ($1.0 \to 1.05$).
- Reactive bass aura glow expanding behind the album art.
- Chromatic displacement shadow responding to high-frequency transients.

---

## 4. Preset System & Themes (`visualizer_preset.dart`)

### Built-In Presets
1. **Neon Horizon** (3D Terrain): Retro synthwave sunset wireframe grid with neon magenta and cyber cyan accents.
2. **Cyberpunk 2077** (3D Bars): High-contrast yellow and cyan pulse columns with crisp white peak caps.
3. **Solar Flare** (3D Ring): Radiant golden coronal ring bursting with solar heat and explosive beats.
4. **Midnight Aurora** (3D Terrain): Ethereal northern lights flowing over dark midnight terrain.
5. **Ocean Abyss** (3D Ring): Deep circular bioluminescent azure and cyan currents.
6. **Monochrome Minimal** (3D Bars): Clean architectural grayscale spectrum for distraction-free studio monitoring.

### JSON Serialization & Preset Editor
- Presets are serialized to and from standard JSON.
- `VisualizerPresetEditor` provides live mini-preview, slider controls for sensitivity, smoothing, bar count, particle count, pitch, and one-tap import/export via system clipboard.

---

## 5. Performance Budget & Adaptive Quality
- **Consumer Reference Counting**: The native audio tap is enabled if and only if at least one visualizer widget is actively mounted on screen. Closing the visualizer suspends the tap immediately.
- **Adaptive Quality Controller**: Monitors display frame times. If the moving average frame rate drops below $55\text{FPS}$, low-power mode triggers automatically:
  - Particle count is halved.
  - Bar glow blur filters are bypassed.
- **Lifecycle Awareness**: Automatically pauses processing when the application is minimized, detached, or hidden (`didChangeAppLifecycleState`).
- **Accessibility**: Respects `MediaQuery.disableAnimationsOf(context)` (Reduce Motion) by flattening animations and disabling particle physics.
