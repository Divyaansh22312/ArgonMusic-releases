import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../domain/visualizer/audio_fft.dart';
import '../../../domain/visualizer/visualizer_preset.dart';

/// High-performance 3D audio spectrum painter.
///
/// Supports:
/// - [VisualizerStyle.bars]: 3D perspective tilted bars with glowing peak caps.
/// - [VisualizerStyle.ring]: Polar circular spectrum with beat-pulsing core.
/// - [VisualizerStyle.terrain]: 3D rolling perspective mesh/ribbon waterfall.
class SpectrumPainter extends CustomPainter {
  final FftFrame frame;
  final VisualizerPreset preset;
  final double animationTime; // Monotonic second time for subtle wave motion
  final List<Float32List>? terrainHistory; // Ring buffer of past frames for terrain style
  final bool isDegradedPerformance;

  // Cached paint objects to avoid allocation in paint()
  static final Paint _barPaint = Paint()..isAntiAlias = true;
  static final Paint _capPaint = Paint()..isAntiAlias = true;
  static final Paint _glowPaint = Paint()
    ..isAntiAlias = true
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
  static final Paint _terrainPaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  static final Paint _fillPaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.fill;
  static final Paint _scopeGridPaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.8;
  static final Paint _scopeBeamPaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke;

  SpectrumPainter({
    required this.frame,
    required this.preset,
    required this.animationTime,
    this.terrainHistory,
    this.isDegradedPerformance = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    switch (preset.style) {
      case VisualizerStyle.bars:
        _paintBars(canvas, size);
        break;
      case VisualizerStyle.ring:
        _paintRing(canvas, size);
        break;
      case VisualizerStyle.terrain:
        _paintTerrain(canvas, size);
        break;
      case VisualizerStyle.wave:
        _paintWave(canvas, size);
        break;
      case VisualizerStyle.particles:
        _paintParticles(canvas, size);
        break;
      case VisualizerStyle.oscilloscope:
        _paintOscilloscope(canvas, size);
        break;
      case VisualizerStyle.waterfall:
        _paintWaterfall(canvas, size);
        break;
    }
  }

  void _paintBars(Canvas canvas, Size size) {
    final bands = frame.bands;
    final peaks = frame.peaks;
    final count = bands.length;
    if (count == 0) return;

    final w = size.width;
    final h = size.height;
    final pitch = preset.cameraPitch.clamp(0.1, 1.0);
    final availableHeight = h * 0.75;
    final baseBaseline = h * 0.90;

    final totalSpacing = w * preset.barSpacingRatio;
    final barWidth = (w - totalSpacing) / count;
    final spacing = count > 1 ? totalSpacing / (count - 1) : 0.0;

    // Gradient shader for bars
    final rect = Rect.fromLTWH(0, baseBaseline - availableHeight, w, availableHeight);
    final gradient = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: preset.gradientColors.isNotEmpty
          ? preset.gradientColors
          : [Colors.cyan, Colors.purpleAccent],
    );
    _barPaint.shader = gradient.createShader(rect);

    _capPaint.color = preset.peakCapColor;
    _glowPaint.color = preset.glowColor.withOpacity(0.6);

    for (int i = 0; i < count; i++) {
      final x = i * (barWidth + spacing);
      final rawVal = bands[i].clamp(0.0, 1.0);
      final barHeight = rawVal * availableHeight;

      // 3D perspective depth offset
      final depthFactor = 1.0 - (1.0 - pitch) * (1.0 - i / count);
      final effectiveHeight = barHeight * depthFactor;

      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, baseBaseline - effectiveHeight, barWidth, effectiveHeight),
        Radius.circular(barWidth * 0.35),
      );

      // Glow behind high-energy bars
      if (!isDegradedPerformance && rawVal > 0.4) {
        canvas.drawRRect(barRect, _glowPaint);
      }

      canvas.drawRRect(barRect, _barPaint);

      // Floor mirror reflection
      if (!isDegradedPerformance && effectiveHeight > 6.0) {
        final refHeight = effectiveHeight * 0.28;
        final refRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, baseBaseline + 2, barWidth, refHeight),
          Radius.circular(barWidth * 0.25),
        );
        _fillPaint.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            (preset.gradientColors.isNotEmpty ? preset.gradientColors.first : Colors.cyan).withValues(alpha: 0.22),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(x, baseBaseline + 2, barWidth, refHeight));
        canvas.drawRRect(refRect, _fillPaint);
      }

      // Peak caps
      if (preset.showPeakCaps && peaks.isNotEmpty && i < peaks.length) {
        final peakVal = peaks[i].clamp(0.0, 1.0);
        final peakY = baseBaseline - (peakVal * availableHeight * depthFactor) - 3.0;
        final capRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, peakY - 2.5, barWidth, 3.0),
          const Radius.circular(1.5),
        );
        canvas.drawRRect(capRect, _capPaint);
      }
    }
  }

  void _paintRing(Canvas canvas, Size size) {
    final bands = frame.bands;
    final peaks = frame.peaks;
    final count = bands.length;
    if (count == 0) return;

    final cx = size.width / 2.0;
    final cy = size.height / 2.0;
    final minDim = math.min(size.width, size.height);
    final baseRadius = minDim * 0.22 * (1.0 + frame.beatIntensity * 0.15 * preset.beatPulseIntensity);
    final maxBarLength = minDim * 0.24 * preset.sensitivity;

    _capPaint.color = preset.peakCapColor;
    _glowPaint.color = preset.glowColor.withOpacity(0.5);

    // Inner pulsing core
    _fillPaint.color = preset.glowColor.withOpacity(0.15 + frame.bassEnergy * 0.2);
    canvas.drawCircle(Offset(cx, cy), baseRadius * 0.95, _fillPaint);

    final halfCount = count ~/ 2;
    final angleStep = (2.0 * math.pi) / count;

    for (int i = 0; i < count; i++) {
      // Mirror symmetric arrangement for organic circular harmony
      final bandIdx = (i < halfCount) ? (halfCount - 1 - i) : (i - halfCount);
      final val = (bandIdx < bands.length ? bands[bandIdx] : 0.0).clamp(0.0, 1.0);
      final angle = i * angleStep - math.pi / 2.0;

      final cosA = math.cos(angle);
      final sinA = math.sin(angle);

      final r1 = baseRadius;
      final r2 = baseRadius + (val * maxBarLength);

      final p1 = Offset(cx + cosA * r1, cy + sinA * r1);
      final p2 = Offset(cx + cosA * r2, cy + sinA * r2);

      // Interpolate gradient color along circle
      final t = (i / count);
      final color = _interpolateGradient(preset.gradientColors, t);
      _barPaint.shader = null;
      _barPaint.color = color;
      _barPaint.strokeWidth = math.max(2.0, (2.0 * math.pi * baseRadius / count) * 0.65);
      _barPaint.strokeCap = StrokeCap.round;

      if (!isDegradedPerformance && val > 0.5) {
        _glowPaint.strokeWidth = _barPaint.strokeWidth + 4;
        canvas.drawLine(p1, p2, _glowPaint);
      }

      canvas.drawLine(p1, p2, _barPaint);

      // Peak caps along ring
      if (preset.showPeakCaps && bandIdx < peaks.length) {
        final peakVal = peaks[bandIdx].clamp(0.0, 1.0);
        final rPeak = baseRadius + (peakVal * maxBarLength) + 3.0;
        final pPeak = Offset(cx + cosA * rPeak, cy + sinA * rPeak);
        canvas.drawCircle(pPeak, 1.8, _capPaint);
      }
    }
  }

  void _paintTerrain(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final history = terrainHistory;
    final rows = history != null ? history.length : 1;
    if (rows == 0) return;

    final cx = w / 2.0;
    final horizonY = h * 0.25;
    final bottomY = h * 0.95;
    final pitch = preset.cameraPitch.clamp(0.1, 1.0);

    final colors = preset.gradientColors.isNotEmpty
        ? preset.gradientColors
        : [Colors.deepPurple, Colors.cyanAccent];

    for (int r = rows - 1; r >= 0; r--) {
      final rowData = history![r];
      final colCount = rowData.length;
      if (colCount == 0) continue;

      // Perspective scale factor: 0.0 (at horizon) to 1.0 (at front)
      final z = (r + 1.0) / rows;
      final scaleZ = math.pow(z, 1.8 - (pitch * 0.8)).toDouble();
      final rowBaseY = horizonY + (bottomY - horizonY) * scaleZ;
      final rowWidth = w * (0.35 + 0.65 * scaleZ);
      final leftX = cx - (rowWidth / 2.0);
      final stepX = rowWidth / (colCount - 1);

      final rowT = 1.0 - (r / rows);
      final color = _interpolateGradient(colors, rowT).withOpacity(0.25 + 0.75 * scaleZ);

      _terrainPaint.color = color;
      _terrainPaint.strokeWidth = 1.0 + 1.5 * scaleZ;

      final path = Path();
      for (int c = 0; c < colCount; c++) {
        final val = rowData[c].clamp(0.0, 1.0);
        final elevation = val * (h * 0.35) * scaleZ * preset.sensitivity;
        final px = leftX + c * stepX;
        final py = rowBaseY - elevation;

        if (c == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }

      if (!preset.wireframeOnly && r == rows - 1) {
        // Front ribbon fill
        final fillPath = Path.from(path)
          ..lineTo(leftX + rowWidth, bottomY)
          ..lineTo(leftX, bottomY)
          ..close();
        _fillPaint.color = color.withOpacity(0.15);
        canvas.drawPath(fillPath, _fillPaint);
      }

      canvas.drawPath(path, _terrainPaint);
    }
  }

  void _paintWave(Canvas canvas, Size size) {
    final bands = frame.bands;
    final count = bands.length;
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final layers = 3;
    final colors = preset.gradientColors.isNotEmpty
        ? preset.gradientColors
        : [Colors.cyanAccent, Colors.purpleAccent, Colors.pinkAccent];

    final centerY = h * 0.65;
    final maxAmp = h * 0.35 * preset.sensitivity;
    final bassBoost = 1.0 + frame.bassEnergy * 0.5 * preset.beatPulseIntensity;

    for (int l = 0; l < layers; l++) {
      final layerPhase = animationTime * (1.2 + l * 0.5) + (l * math.pi / 2.5);
      final layerColor = _interpolateGradient(colors, (l + 1.0) / (layers + 1.0));
      final layerY = centerY + (l * 8.0) - (frame.midEnergy * 15.0);

      final path = Path();
      final fillPath = Path();

      const points = 64;
      final stepX = w / (points - 1);

      for (int i = 0; i < points; i++) {
        final x = i * stepX;
        final bandIdx = ((i / points) * (count > 0 ? count : 1)).floor().clamp(0, math.max(0, count - 1)).toInt();
        final bandVal = count > 0 ? bands[bandIdx].clamp(0.0, 1.0) : 0.0;

        final harmonic = math.sin((i * 0.15) + layerPhase) * 0.5 +
                         math.cos((i * 0.08) - (layerPhase * 0.7)) * 0.5;
        final y = layerY - (bandVal * maxAmp * bassBoost * 0.75 + harmonic * 18.0 * (1.0 + bandVal));

        if (i == 0) {
          path.moveTo(x, y);
          fillPath.moveTo(x, y);
        } else {
          path.lineTo(x, y);
          fillPath.lineTo(x, y);
        }
      }

      fillPath.lineTo(w, h);
      fillPath.lineTo(0, h);
      fillPath.close();

      // Semi-transparent gradient underlay
      _fillPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          layerColor.withValues(alpha: 0.12 + (0.08 * l)),
          layerColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, centerY - maxAmp, w, maxAmp + (h - centerY)));
      canvas.drawPath(fillPath, _fillPaint);

      // Top wave stroke
      _terrainPaint.color = layerColor.withValues(alpha: 0.85);
      _terrainPaint.strokeWidth = 2.0 + (l == 0 ? 1.0 : 0.0);
      if (!isDegradedPerformance && l == 0 && frame.beatIntensity > 0.3) {
        _glowPaint.color = preset.glowColor.withValues(alpha: 0.5);
        _glowPaint.strokeWidth = 6.0;
        canvas.drawPath(path, _glowPaint);
      }
      canvas.drawPath(path, _terrainPaint);
    }
  }

  void _paintParticles(Canvas canvas, Size size) {
    final bands = frame.bands;
    final count = bands.length;
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final cx = w / 2.0;
    final cy = h / 2.0;
    final maxRadius = math.min(w, h) * 0.44;
    final particleCount = preset.particleCount.clamp(30, 200);
    final colors = preset.gradientColors.isNotEmpty
        ? preset.gradientColors
        : [Colors.cyanAccent, Colors.purpleAccent, Colors.amberAccent];

    // Pulsing core
    final coreRadius = (maxRadius * 0.18) * (1.0 + frame.bassEnergy * 0.4 * preset.beatPulseIntensity);
    _fillPaint.shader = RadialGradient(
      colors: [
        preset.glowColor.withValues(alpha: 0.35 + frame.bassEnergy * 0.3),
        preset.glowColor.withValues(alpha: 0.0),
      ],
    ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: coreRadius * 2.2));
    canvas.drawCircle(Offset(cx, cy), coreRadius * 2.2, _fillPaint);

    final angleStep = (2.0 * math.pi) / particleCount;
    final speed = preset.particleSpeed * 0.6;

    for (int i = 0; i < particleCount; i++) {
      final bandIdx = (count > 0 ? (i % count) : 0);
      final bandVal = count > 0 ? bands[bandIdx].clamp(0.0, 1.0) : 0.0;
      final t = (i / particleCount);

      final baseAngle = i * angleStep + (animationTime * speed * (i.isEven ? 1.0 : -0.7));
      final spiralOffset = ((i * 13) % 100) / 100.0;
      final currentRadius = coreRadius + (spiralOffset * (maxRadius - coreRadius)) +
                            (bandVal * 45.0 * preset.sensitivity * (1.0 + frame.beatIntensity * 0.5));

      final px = cx + math.cos(baseAngle) * currentRadius;
      final py = cy + math.sin(baseAngle) * currentRadius;

      if (px < 0 || px > w || py < 0 || py > h) continue;

      final pColor = _interpolateGradient(colors, t);
      final pSize = 1.8 + (bandVal * 3.8 * preset.sensitivity) + (frame.beatIntensity * 1.5);

      _fillPaint.shader = null;
      _fillPaint.color = pColor.withValues(alpha: 0.8 + bandVal * 0.2);

      if (!isDegradedPerformance && bandVal > 0.45) {
        _glowPaint.color = pColor.withValues(alpha: 0.55);
        canvas.drawCircle(Offset(px, py), pSize * 2.2, _glowPaint);
      }
      canvas.drawCircle(Offset(px, py), pSize, _fillPaint);
    }
  }

  void _paintOscilloscope(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final bands = frame.bands;
    final count = bands.length;
    final centerY = h * 0.5;
    final maxAmp = (h * 0.38) * preset.sensitivity;

    // 1. CRT Graticule Grid
    final gridColor = preset.glowColor.withValues(alpha: 0.12);
    _scopeGridPaint.color = gridColor;

    const gridCols = 8;
    const gridRows = 6;
    final dx = w / gridCols;
    final dy = h / gridRows;

    for (int i = 1; i < gridCols; i++) {
      final x = i * dx;
      canvas.drawLine(Offset(x, 0), Offset(x, h), _scopeGridPaint);
    }
    for (int j = 1; j < gridRows; j++) {
      final y = j * dy;
      canvas.drawLine(Offset(0, y), Offset(w, y), _scopeGridPaint);
    }

    // Center Crosshairs (brighter, with tick marks)
    _scopeGridPaint.color = preset.glowColor.withValues(alpha: 0.28);
    canvas.drawLine(Offset(0, centerY), Offset(w, centerY), _scopeGridPaint);
    canvas.drawLine(Offset(w * 0.5, 0), Offset(w * 0.5, h), _scopeGridPaint);

    // 2. Synthesize Oscilloscope Electron Beam
    const samples = 120;
    final stepX = w / (samples - 1);
    final path = Path();

    final bass = frame.bassEnergy;
    final mid = frame.midEnergy;
    final treble = frame.trebleEnergy;
    final phase = animationTime * 6.0;

    for (int i = 0; i < samples; i++) {
      final x = i * stepX;
      final t = i / (samples - 1);
      final bandIdx = (t * (count > 0 ? count : 1)).floor().clamp(0, math.max(0, count - 1)).toInt();
      final amp = count > 0 ? bands[bandIdx].clamp(0.0, 1.0) : 0.0;

      // Analog waveform calculation with multi-harmonic Lissajous & carrier synthesis
      final fundamental = math.sin((t * math.pi * 4.0) + phase) * amp;
      final harmonic1 = math.sin((t * math.pi * 12.0) - (phase * 1.5)) * mid * 0.45;
      final harmonic2 = math.cos((t * math.pi * 24.0) + (phase * 2.2)) * treble * 0.25;
      final beatPunch = math.sin(t * math.pi * 2.0) * bass * preset.beatPulseIntensity * 0.5;

      final waveVal = (fundamental + harmonic1 + harmonic2 + beatPunch).clamp(-1.0, 1.0);
      final y = centerY - (waveVal * maxAmp);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    // Pass 1: Phosphor Bloom (Outer Glow)
    if (!isDegradedPerformance) {
      _glowPaint.color = preset.glowColor.withValues(alpha: 0.45);
      _glowPaint.strokeWidth = 8.0;
      canvas.drawPath(path, _glowPaint);
    }

    // Pass 2: Persistence Afterglow
    _scopeBeamPaint.color = preset.gradientColors.isNotEmpty
        ? preset.gradientColors.first.withValues(alpha: 0.70)
        : const Color(0xFF00FF66).withValues(alpha: 0.70);
    _scopeBeamPaint.strokeWidth = 3.2;
    canvas.drawPath(path, _scopeBeamPaint);

    // Pass 3: Intense Core Electron Beam
    _scopeBeamPaint.color = preset.peakCapColor;
    _scopeBeamPaint.strokeWidth = 1.2;
    canvas.drawPath(path, _scopeBeamPaint);
  }

  void _paintWaterfall(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final bands = frame.bands;
    final count = bands.length;
    final cx = w * 0.5;
    final cy = h * 0.5;
    final maxRadius = math.min(w, h) * 0.46;
    final colors = preset.gradientColors.isNotEmpty
        ? preset.gradientColors
        : [Colors.cyan, Colors.purpleAccent, Colors.pinkAccent];

    const rippleCount = 8;
    final bassEnergy = frame.bassEnergy;
    final beatPulse = frame.beatIntensity * preset.beatPulseIntensity;

    for (int r = rippleCount - 1; r >= 0; r--) {
      // Outward propagating animation offset
      final progress = ((animationTime * 0.4) + (r / rippleCount)) % 1.0;
      final radius = 20.0 + progress * (maxRadius - 20.0);
      final rippleAlpha = (1.0 - progress).clamp(0.0, 1.0);

      final color = _interpolateGradient(colors, (r / rippleCount) + (progress * 0.3) % 1.0);
      _scopeBeamPaint.color = color.withValues(alpha: rippleAlpha * 0.85);
      _scopeBeamPaint.strokeWidth = (1.5 + (1.0 - progress) * 2.5);

      final path = Path();
      const segments = 72;
      final dTheta = (math.pi * 2.0) / segments;

      for (int i = 0; i <= segments; i++) {
        final theta = i * dTheta;
        final normalizedAngle = (theta / (math.pi * 2.0));
        // Sample frequency band symmetrically
        final angleT = (normalizedAngle < 0.5 ? normalizedAngle * 2.0 : (1.0 - normalizedAngle) * 2.0);
        final bandIdx = (angleT * (count > 0 ? count : 1)).floor().clamp(0, math.max(0, count - 1)).toInt();
        final freqVal = count > 0 ? bands[bandIdx].clamp(0.0, 1.0) : 0.0;

        final waveOffset = math.sin((theta * 6.0) + (animationTime * 3.0) + r) * 4.0;
        final perturbedRadius = radius +
            (freqVal * 28.0 * preset.sensitivity) +
            (bassEnergy * 14.0 * beatPulse) +
            waveOffset;

        final px = cx + math.cos(theta) * perturbedRadius;
        final py = cy + math.sin(theta) * perturbedRadius;

        if (i == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }
      path.close();

      // Fluid gradient fill inside recent ripples
      if (r == 0 || r == 1) {
        _fillPaint.color = color.withValues(alpha: 0.08 * rippleAlpha);
        canvas.drawPath(path, _fillPaint);
      }

      if (!isDegradedPerformance && r % 2 == 0) {
        _glowPaint.color = preset.glowColor.withValues(alpha: rippleAlpha * 0.35);
        _glowPaint.strokeWidth = 6.0;
        canvas.drawPath(path, _glowPaint);
      }

      canvas.drawPath(path, _scopeBeamPaint);
    }
  }

  Color _interpolateGradient(List<Color> colors, double t) {
    if (colors.isEmpty) return Colors.cyan;
    if (colors.length == 1) return colors.first;
    final clampedT = t.clamp(0.0, 1.0);
    final scaled = clampedT * (colors.length - 1);
    final index = scaled.floor();
    final remainder = scaled - index;
    if (index >= colors.length - 1) return colors.last;
    return Color.lerp(colors[index], colors[index + 1], remainder) ?? colors[index];
  }

  @override
  bool shouldRepaint(covariant SpectrumPainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.animationTime != animationTime ||
        oldDelegate.preset != preset;
  }
}
