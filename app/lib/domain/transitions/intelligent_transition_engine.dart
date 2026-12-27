import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../sonic_match/audio_feature_extractor.dart';
import 'transition_models.dart';

/// Intelligent Transition Engine
/// Computes beat and phrase matching, harmonic compatibility, transition lengths,
/// and cue points while strictly respecting gapless albums and falling back gracefully.
class IntelligentTransitionEngine extends ChangeNotifier {
  static final IntelligentTransitionEngine _instance = IntelligentTransitionEngine._internal();
  factory IntelligentTransitionEngine() => _instance;
  static IntelligentTransitionEngine get instance => _instance;

  IntelligentTransitionEngine._internal({AudioFeatureExtractor? extractor})
      : _extractor = extractor ?? AudioFeatureExtractor.instance;

  final AudioFeatureExtractor _extractor;
  TransitionPlan? _currentActivePlan;

  TransitionPlan? get currentActivePlan => _currentActivePlan;

  /// Sets the active transition plan to be displayed in Stats for Nerds and used in playback
  void setActivePlan(TransitionPlan? plan) {
    if (_currentActivePlan != plan) {
      _currentActivePlan = plan;
      notifyListeners();
    }
  }

  /// Calculates the optimal transition plan between two tracks
  TransitionPlan planTransition({
    required Track fromTrack,
    required Track toTrack,
    double? overrideCrossfadeDurationSec,
    String? overrideAutomixLevel,
  }) {
    final settings = AppSettings();
    final automixLevel = overrideAutomixLevel ?? settings.automixLevel;
    final defaultCrossfadeSec = overrideCrossfadeDurationSec ?? settings.crossfadeDurationSec;

    // 1. GAPLESS ALBUM CHECK (Critical Audiophile Rule)
    // Never cross-fade consecutive tracks on the same album!
    final bool sameAlbum = fromTrack.albumName.trim().isNotEmpty &&
        fromTrack.albumName.trim().toLowerCase() == toTrack.albumName.trim().toLowerCase();

    if (sameAlbum) {
      final plan = TransitionPlan(
        fromTrack: fromTrack,
        toTrack: toTrack,
        style: TransitionStyle.fade,
        durationSec: 0.0,
        outroCuePointSec: 0.0,
        introCuePointSec: 0.0,
        bpmRatio: 1.0,
        harmonic: const HarmonicCompatibility(
          fromKey: 'Album Match',
          toKey: 'Album Match',
          camelotDistance: 0,
          score: 1.0,
          description: 'Album Native Gapless',
        ),
        energyDelta: 0.0,
        confidence: 1.0,
        isGaplessAlbum: true,
        explanation: 'Album-aware gapless playback preserved without crossfade.',
      );
      return plan;
    }

    // 2. Fallback when Automix is disabled
    if (automixLevel == 'Off' || defaultCrossfadeSec <= 0.0) {
      final plan = TransitionPlan(
        fromTrack: fromTrack,
        toTrack: toTrack,
        style: TransitionStyle.fade,
        durationSec: defaultCrossfadeSec,
        outroCuePointSec: defaultCrossfadeSec,
        introCuePointSec: 0.0,
        bpmRatio: 1.0,
        harmonic: const HarmonicCompatibility(
          fromKey: 'Standard',
          toKey: 'Standard',
          camelotDistance: 0,
          score: 0.5,
          description: 'Standard Crossfade',
        ),
        energyDelta: 0.0,
        confidence: 1.0,
        isGaplessAlbum: false,
        explanation: 'Standard volume crossfade applied according to user settings.',
      );
      return plan;
    }

    // 3. Extract Audio Features
    final f1 = _extractor.getOrEstimateFeatures(fromTrack);
    final f2 = _extractor.getOrEstimateFeatures(toTrack);

    // 4. BPM & Beat Compatibility (with half-time / double-time awareness like pro DJ engines!)
    final bpm1 = f1.tempo.clamp(60.0, 200.0);
    double bpm2 = f2.tempo.clamp(60.0, 200.0);
    // Detect double-time / half-time lock (e.g., 70 BPM <-> 140 BPM)
    if ((bpm2 * 2.0 - bpm1).abs() < (bpm2 - bpm1).abs()) {
      bpm2 *= 2.0;
    } else if ((bpm2 * 0.5 - bpm1).abs() < (bpm2 - bpm1).abs()) {
      bpm2 *= 0.5;
    }
    final minBpm = min(bpm1, bpm2);
    final maxBpm = max(bpm1, bpm2);
    final bpmRatio = minBpm / (maxBpm > 0 ? maxBpm : 1.0);
    final bpmDiff = (bpm1 - bpm2).abs();
    // Gentle, pitch-preserved tempo stretch ratio during transition (±6% max so vocals stay natural)
    final double rawStretch = bpm2 / bpm1;
    final double tempoRampRatio = (bpmDiff <= 14.0 && rawStretch >= 0.90 && rawStretch <= 1.12)
        ? rawStretch.clamp(0.94, 1.06)
        : 1.0;

    // 5. Harmonic Compatibility (Camelot Wheel)
    final harmonic = HarmonicCompatibility.calculate(f1.camelotKey, f2.camelotKey);

    // 6. Energy Delta
    final energyDelta = (f2.energy - f1.energy);

    // 7. Confidence Score (0.0 to 1.0)
    double confidence = (bpmRatio * 0.45) + (harmonic.score * 0.35) + (1.0 - energyDelta.abs() * 0.5) * 0.20;
    if (!f1.isPcmAnalyzed || !f2.isPcmAnalyzed) {
      confidence *= 0.90;
    }

    // Never abruptly cut short tracks (< 90s): scale max transition duration cleanly
    final fromDurSec = fromTrack.durationMs > 0 ? fromTrack.durationMs / 1000.0 : 180.0;
    final maxSafeDur = (fromDurSec * 0.065).clamp(2.5, 9.0);

    // 8. Low Confidence Fallback: Gentle equal-power crossfade without abrupt cut
    if (confidence < 0.38) {
      final safeDur = (defaultCrossfadeSec > 0 ? defaultCrossfadeSec : 3.5).clamp(2.0, maxSafeDur);
      return TransitionPlan(
        fromTrack: fromTrack,
        toTrack: toTrack,
        style: TransitionStyle.fade,
        durationSec: safeDur,
        outroCuePointSec: safeDur,
        introCuePointSec: 0.0,
        bpmRatio: bpmRatio,
        tempoRampTargetRatio: 1.0,
        filterMode: 0,
        filterPeakIntensity: 0.0,
        harmonic: harmonic,
        energyDelta: energyDelta,
        confidence: confidence,
        isGaplessAlbum: false,
        explanation: 'Distinct genres/tempos detected: clean equal-power blend preserving full outro.',
      );
    }

    // 9. Choose Transition Style, DJ Filter & Beat-Aligned Phrase Duration
    TransitionStyle chosenStyle = TransitionStyle.fade;
    double duration = defaultCrossfadeSec > 0 ? defaultCrossfadeSec : 5.5;
    int filterMode = 0; // 0 = off, 1 = LPF sweep, 2 = HPF bass-swap, 3 = echo tail
    double filterPeak = 0.0;
    String explanation = '';

    // Phrase-align duration to 4-bar / 2-bar beat grid of outgoing track when BPM is known
    final beatSec = 60.0 / bpm1;
    double snapToBars(double targetSec) {
      final barSec = beatSec * 4.0;
      final bars = (targetSec / barSec).round().clamp(1, 4);
      return (bars * barSec).clamp(2.5, maxSafeDur);
    }

    if (automixLevel == 'High Energy' || automixLevel == 'Smart DJ') {
      if (bpmDiff <= 10.0 && harmonic.camelotDistance <= 2) {
        chosenStyle = TransitionStyle.beatSync;
        duration = snapToBars(automixLevel == 'High Energy' ? 4.0 : 5.5);
        filterMode = 2; // Bass-Swap HPF so low-end kicks never clash
        filterPeak = 0.72;
        explanation = 'Smart DJ beat-matched bass-swap (${bpm1.round()} -> ${bpm2.round()} BPM, ${harmonic.description}).';
      } else if (f1.energy > 0.70 && f2.energy < 0.48) {
        chosenStyle = TransitionStyle.echoOut;
        duration = snapToBars(5.0);
        filterMode = 3; // Warm Echo-Out decay
        filterPeak = 0.78;
        explanation = 'DJ echo-out decay easing high-energy outro into calm intro.';
      } else if (bpmDiff <= 16.0) {
        chosenStyle = TransitionStyle.bassSwap;
        duration = snapToBars(4.5);
        filterMode = 2;
        filterPeak = 0.65;
        explanation = 'Phrase-aligned bass-swap transition with smooth tempo glide.';
      } else {
        chosenStyle = TransitionStyle.filterSweep;
        duration = snapToBars(4.0);
        filterMode = 1; // Low-Pass Sweep
        filterPeak = 0.68;
        explanation = 'Smooth low-pass DJ filter sweep bridging tempo shift.';
      }
    } else if (automixLevel == 'Harmonic') {
      if (harmonic.isHarmonicallyCompatible && bpmDiff <= 14.0) {
        chosenStyle = TransitionStyle.beatSync;
        duration = snapToBars(6.5);
        filterMode = 2;
        filterPeak = 0.55;
        explanation = 'Harmonically locked beat-sync blend (${harmonic.description}).';
      } else if (harmonic.camelotDistance >= 3) {
        chosenStyle = TransitionStyle.echoOut;
        duration = snapToBars(5.0);
        filterMode = 3;
        filterPeak = 0.72;
        explanation = 'Echo-out tail decay over key change (${harmonic.description}).';
      } else {
        chosenStyle = TransitionStyle.fade;
        duration = snapToBars(6.0);
        filterMode = 1;
        filterPeak = 0.42;
        explanation = 'Smooth harmonic blend across matching tones.';
      }
    } else {
      // 'Smooth' default automix level: gentle beat-matched blend that respects song endings
      if (bpmDiff <= 8.0 && harmonic.isHarmonicallyCompatible) {
        chosenStyle = TransitionStyle.beatSync;
        duration = snapToBars(5.5);
        filterMode = 2;
        filterPeak = 0.50;
        explanation = 'Smooth beat-aligned phrase transition (${bpm1.round()} BPM).';
      } else if (f1.brightness > 0.70 && f2.energy > 0.68) {
        chosenStyle = TransitionStyle.filterSweep;
        duration = snapToBars(4.8);
        filterMode = 1;
        filterPeak = 0.55;
        explanation = 'Gentle low-pass sweep into punchy intro.';
      } else if (f1.energy > 0.75 && f2.energy < 0.42) {
        chosenStyle = TransitionStyle.echoOut;
        duration = snapToBars(5.2);
        filterMode = 3;
        filterPeak = 0.65;
        explanation = 'Warm echo decay easing energetic outro into relaxed intro.';
      } else {
        chosenStyle = TransitionStyle.fade;
        duration = (4.0 + (1.0 - energyDelta.abs()) * 2.5).clamp(2.8, maxSafeDur);
        filterMode = 0;
        filterPeak = 0.0;
        explanation = 'Equal-power dynamic S-curve crossfade.';
      }
    }

    // 10. Vocal-Safe Cue Points (never aggressively chop song endings/intros!)
    final outroCue = duration.clamp(2.5, maxSafeDur);
    const introCue = 0.0; // Start incoming track cleanly from frame 0 so openings are never clipped!

    final plan = TransitionPlan(
      fromTrack: fromTrack,
      toTrack: toTrack,
      style: chosenStyle,
      durationSec: duration,
      outroCuePointSec: outroCue,
      introCuePointSec: introCue,
      bpmRatio: bpmRatio,
      tempoRampTargetRatio: tempoRampRatio,
      filterMode: filterMode,
      filterPeakIntensity: filterPeak,
      harmonic: harmonic,
      energyDelta: energyDelta,
      confidence: confidence,
      isGaplessAlbum: false,
      explanation: explanation,
    );

    return plan;
  }
}
