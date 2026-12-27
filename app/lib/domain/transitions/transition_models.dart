import 'package:flutter/foundation.dart';
import '../models/music_models.dart';

/// Available transition curve styles for automix
enum TransitionStyle {
  fade('Equal Power Fade', 'Smooth sinusoidal energy crossfade'),
  beatSync('Beat-Sync Match', 'Tempo-matched beat grid transition with pitch-preserved stretch'),
  echoOut('Echo-Out Decay', 'Warm rhythmic echo tail over incoming drop'),
  filterSweep('DJ Filter Sweep', 'Smooth low-pass / bass-swap DJ transition'),
  bassSwap('Bass-Swap Blend', 'High-pass outgoing bass cut into clean incoming groove');

  final String label;
  final String description;
  const TransitionStyle(this.label, this.description);
}

/// Harmonic key compatibility analysis between two tracks
@immutable
class HarmonicCompatibility {
  final String fromKey;
  final String toKey;
  final int camelotDistance;
  final double score; // 0.0 - 1.0
  final String description;

  const HarmonicCompatibility({
    required this.fromKey,
    required this.toKey,
    required this.camelotDistance,
    required this.score,
    required this.description,
  });

  bool get isHarmonicallyCompatible => camelotDistance <= 1;

  factory HarmonicCompatibility.calculate(String fromCamelot, String toCamelot) {
    if (fromCamelot == toCamelot) {
      return HarmonicCompatibility(
        fromKey: fromCamelot,
        toKey: toCamelot,
        camelotDistance: 0,
        score: 1.0,
        description: 'Perfect Harmonic Lock ($fromCamelot -> $toCamelot)',
      );
    }

    final num1 = int.tryParse(fromCamelot.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8;
    final num2 = int.tryParse(toCamelot.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8;
    final letter1 = fromCamelot.replaceAll(RegExp(r'[^AB]'), '');
    final letter2 = toCamelot.replaceAll(RegExp(r'[^AB]'), '');

    int diff = (num1 - num2).abs();
    if (diff > 6) diff = 12 - diff;

    final distance = (letter1 == letter2) ? diff : diff + 1;

    double score = 0.20;
    String desc = 'Tonal Shift ($fromCamelot -> $toCamelot)';

    if (distance == 1) {
      score = (letter1 != letter2 && diff == 0) ? 0.92 : 0.85;
      desc = (letter1 != letter2 && diff == 0)
          ? 'Relative Minor/Major ($fromCamelot -> $toCamelot)'
          : 'Compatible Fifth Shift ($fromCamelot -> $toCamelot)';
    } else if (distance == 2) {
      score = 0.55;
      desc = 'Energy Step ($fromCamelot -> $toCamelot)';
    }

    return HarmonicCompatibility(
      fromKey: fromCamelot,
      toKey: toCamelot,
      camelotDistance: distance,
      score: score,
      description: desc,
    );
  }
}

/// Fully calculated transition plan between two consecutive tracks
@immutable
class TransitionPlan {
  final Track fromTrack;
  final Track toTrack;
  final TransitionStyle style;
  final double durationSec;
  final double outroCuePointSec; // seconds before end of fromTrack to start transition
  final double introCuePointSec; // seconds into toTrack to begin (skips dead intro)
  final double bpmRatio;
  final double tempoRampTargetRatio; // Smooth pitch-preserved tempo stretch ratio during outro (0.94..1.06)
  final int filterMode; // 0 = Off, 1 = LowPass Sweep, 2 = HighPass Bass-Swap, 3 = Echo Tail
  final double filterPeakIntensity; // 0.0..1.0
  final HarmonicCompatibility harmonic;
  final double energyDelta;
  final double confidence; // 0.0 - 1.0
  final bool isGaplessAlbum;
  final String explanation;

  const TransitionPlan({
    required this.fromTrack,
    required this.toTrack,
    required this.style,
    required this.durationSec,
    required this.outroCuePointSec,
    required this.introCuePointSec,
    required this.bpmRatio,
    this.tempoRampTargetRatio = 1.0,
    this.filterMode = 0,
    this.filterPeakIntensity = 0.0,
    required this.harmonic,
    required this.energyDelta,
    required this.confidence,
    required this.isGaplessAlbum,
    required this.explanation,
  });

  Map<String, dynamic> toNerdsMap() => {
    'Style': isGaplessAlbum ? 'Gapless Album Bypass' : style.label,
    'Duration': '${durationSec.toStringAsFixed(1)}s',
    'Harmonic Key': harmonic.description,
    'BPM Alignment': '${(bpmRatio * 100).round()}% match (${(tempoRampTargetRatio * 100).round()}% ramp)',
    'DJ Filter': filterMode == 0
        ? 'Bypass'
        : (filterMode == 1 ? 'Low-Pass Sweep' : (filterMode == 2 ? 'Bass-Swap HPF' : 'Echo Tail')),
    'Outro Cue': '-${outroCuePointSec.toStringAsFixed(1)}s',
    'Intro Cue': '+${introCuePointSec.toStringAsFixed(1)}s',
    'Confidence': '${(confidence * 100).round()}%',
  };
}
