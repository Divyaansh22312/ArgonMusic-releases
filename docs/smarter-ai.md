# Smarter AI & Audio Intelligence Specification

ArgonMusic integrates privacy-first, on-device audio intelligence and assistant capabilities. Every AI feature is local-first, runs offline by default, and never leaks personal listening history or telemetry. Cloud LLMs (such as Google Gemini 3.8 Flash) are strictly opt-in, disabled by default, require the user's personal API key, and are clearly labelled.

---

## 1. Local-First AI Assistant

### Architecture & Safety Boundaries
The AI Assistant operates via a deterministic local intent parser (`LocalIntentParser`) that maps natural language queries to a finite set of app actions:
- `search`: Catalog lookup across enabled local and remote providers.
- `play`: Immediate playback initiation for a specific track, artist, or mix.
- `queue`: Contextual queue insertion (e.g., "queue 5 songs like this").
- `playlist`: Automatic local playlist creation and curation.
- `mix`: Thematic mix generation integrating with the recommendation engine.
- `sleepTimer`: Playback countdown with graceful volume fadeout.
- `explain`: Recommendation and acoustic rationale disclosure.
- `preference`: Local-only preference configuration (e.g., auto-skip previously skipped tracks, artist exclusions).
- `playbackControl`: Real-time transport commands (play, pause, next, shuffle).

### Destructive Action Confirmation
Any operation that mutates or wipes user data (such as clearing the active queue, deleting a playlist, or wiping preferences) is flagged with:
```dart
isDestructive: true,
requiresConfirmation: true
```
The assistant displays a highlighted confirmation card and halts execution until the user explicitly confirms the action.

### Remembered Preferences
Preferences (such as auto-skipping tracks previously marked with a 'skip' event in `ListeningEvents`) are persisted locally in `argon_ai_preferences.json`. Users can inspect, audit, and delete remembered preferences at any time via the Preferences dialog.

---

## 2. Sonic Match (Acoustic Feature Extraction & Similarity)

### Mathematical Signal Analysis
For decoded PCM audio samples ($x[n]$ at sample rate $f_s$), the engine calculates:
1. **RMS Dynamic Energy**:
   $$\text{RMS} = \sqrt{\frac{1}{N} \sum_{n=0}^{N-1} x[n]^2}$$
   Normalized to an energy coefficient in $[0.05, 0.98]$.
2. **Spectral Centroid & Brightness**:
   $$\mu_f = \frac{\sum_{k} f_k \cdot |X[k]|}{\sum_{k} |X[k]|}$$
   Reflects the perceptual "center of mass" of the spectrum, normalized against Nyquist.
3. **Tempo & Rhythm Estimation**:
   Calculated from the onset detection function (spectral flux across 16 sub-bands) and autocorrelation lag peak detection within $[70, 175]\text{ BPM}$.
4. **Harmonic Key & Camelot Notation**:
   12-semitone chromagram profile correlation evaluated against Krumhansl-Schmuckler major/minor tonality templates (Krumhansl & Kessler, 1982). Mapped to Camelot wheel notation ($1\text{A} - 12\text{B}$).
5. **16-Band Spectral Embedding**:
   A compact normalized power ratio vector capturing sub-bass ($20-60\text{Hz}$), bass ($60-250\text{Hz}$), low-mid ($250-500\text{Hz}$), mid ($500-2000\text{Hz}$), high-mid ($2-4\text{kHz}$), presence ($4-6\text{kHz}$), and brilliance ($6-20\text{kHz}$).

### Background Throttling & Zero Audio Thread Impact
- **CPU Budget**: Background feature analysis processes audio in 50ms cooperative chunks, yielding to the Flutter and native event loops.
- **Audio Thread Invariance**: Never blocks the audio rendering thread or performs memory allocation inside audio callbacks.
- **Honest Labeling**: When audio has not yet been decoded, features are estimated from genre tags and metadata with the explicit UI disclosure: *"Estimated from metadata & genre tags (Audio not yet decoded)"*.

### Similarity Scoring Function
For seed track $S$ and candidate track $C$:
$$\text{Score}(S, C) = 0.40 \cdot \text{CosineSim}(E_S, E_C) + 0.25 \cdot e^{-\frac{|\text{BPM}_S - \text{BPM}_C|}{20}} + 0.20 \cdot \text{HarmonicScore}(K_S, K_C) + 0.15 \cdot (1 - |\text{Energy}_S - \text{Energy}_C|)$$

---

## 3. Intelligent Transitions (Automix & Crossfade)

### Gapless Album Protection (Audiophile Rule)
If consecutive tracks belong to the same album ($A_{\text{from}} == A_{\text{to}}$):
- `isGaplessAlbum = true`
- `durationSec = 0.0s`
- Crossfade is strictly bypassed to preserve original artist flow and seamless transitions without artifacting.

### Harmonic Compatibility (Camelot Wheel Distance)
- **Distance 0 ($D=0$)**: Same key (e.g. $8\text{B} \to 8\text{B}$). Score: $1.00$.
- **Distance 1 ($D=1$)**: Relative minor/major or adjacent fifth (e.g. $8\text{B} \to 8\text{A}$ or $8\text{B} \to 9\text{B}$). Score: $0.88 - 0.92$.
- **Distance 2 ($D=2$)**: Energy step. Score: $0.55$.
- **Distance $\ge 3$**: Tonal shift. Score: $0.20$.

### Transition Styles
1. **Equal Power Fade (`fade`)**: Sinusoidal gain crossfade keeping total acoustic energy constant:
   $$g_{\text{out}}(t) = \cos\left(\frac{\pi t}{2 T}\right), \quad g_{\text{in}}(t) = \sin\left(\frac{\pi t}{2 T}\right)$$
2. **Beat-Sync Cut (`beatSync`)**: Triggered when BPM difference is $\le 12\%$ and keys are harmonically aligned ($D \le 1$). Aligns beat grids for seamless tempo mixing.
3. **Echo-Out Decay (`echoOut`)**: Tail reverb decay over the incoming track's drop; selected when transitioning from high energy to calm or across significant key changes.
4. **Filter Sweep (`filterSweep`)**: High-pass filter sweep on outgoing track with low-pass opening on incoming track.

### Stats for Nerds Display
In the audio debug overlay (`AudioDebugOverlaySheet`), the "Smart Transition & Automix" section displays live transition telemetry: active style, harmonic alignment, transition duration, outro/intro cue trimming, and confidence rating.

---

## 4. Music DNA (Private Visual Taste Fingerprint)

### On-Device Metric Synthesis
Computed from the local SQLite `ListeningEvents` table:
- **Genre Signature**: Relative distribution of top music genres.
- **Acoustic Ranges**: Min, average, and maximum BPM and Energy indexes.
- **Repeat vs Discovery Ratio**:
  $$\text{Repeat Ratio} = \frac{\sum_{t \in \text{Repeated}} (N_t - 1)}{N_{\text{total}}}, \quad \text{Discovery Ratio} = 1 - \text{Repeat Ratio}$$
- **Time of Day Patterns**: Binned listening events across Morning ($05:00 - 11:59$), Afternoon ($12:00 - 16:59$), Evening ($17:00 - 21:59$), and Night ($22:00 - 04:59$).

### Shareable Card & Listen Together Room Comparison
- **Visual Card Export**: Rendered via Flutter `RepaintBoundary` into a lossless PNG image.
- **Listen Together Comparison**: Generates a compact, privacy-safe summary (`MusicDnaSummary`) containing only top genres and mood tags (no private history logs). Computes a Sørensen–Dice alignment percentage and shared acoustic vibe descriptor.

---

## 5. Automated Verification Summary
- **Test Suite**: [app/test/part7_smarter_ai_test.dart](file:///D:/ArgonMusic/app/test/part7_smarter_ai_test.dart) (20/20 tests passing).
- **Test Suite**: [app/test/part7_ai_mixes_test.dart](file:///D:/ArgonMusic/app/test/part7_ai_mixes_test.dart) (4/4 tests passing).
- **Code Health**: 0 errors, 0 warnings across `lib/domain/ai_assistant`, `lib/domain/sonic_match`, `lib/domain/transitions`, and `lib/domain/music_dna`.
