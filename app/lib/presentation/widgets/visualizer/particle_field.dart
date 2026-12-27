import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../domain/visualizer/audio_fft.dart';
import '../../../domain/visualizer/visualizer_preset.dart';

class _VisualizerParticle {
  double x = 0.0;
  double y = 0.0;
  double vx = 0.0;
  double vy = 0.0;
  double radius = 2.0;
  double baseRadius = 2.0;
  double alpha = 0.0;
  double life = 0.0;
  double maxLife = 1.0;

  void respawn(double w, double h, math.Random rng, Color color) {
    x = rng.nextDouble() * w;
    y = h + rng.nextDouble() * 20.0;
    vx = (rng.nextDouble() - 0.5) * 1.5;
    vy = -(rng.nextDouble() * 2.0 + 1.0);
    baseRadius = rng.nextDouble() * 2.5 + 1.2;
    radius = baseRadius;
    alpha = rng.nextDouble() * 0.7 + 0.3;
    maxLife = rng.nextDouble() * 2.5 + 1.5;
    life = maxLife;
  }
}

/// Dynamic particle field reacting to music dynamics and beat transients.
class ParticleFieldPainter extends CustomPainter {
  final FftFrame frame;
  final VisualizerPreset preset;
  final List<_VisualizerParticle> particles;
  final double dt;
  final math.Random rng;
  final bool isDegradedPerformance;

  static final Paint _particlePaint = Paint()..isAntiAlias = true;

  ParticleFieldPainter({
    required this.frame,
    required this.preset,
    required this.particles,
    required this.dt,
    required this.rng,
    this.isDegradedPerformance = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!preset.enableParticles || size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;
    final speed = preset.particleSpeed;
    final bassBoost = 1.0 + frame.bassEnergy * 2.5;
    final isBeat = frame.isBeat;
    final beatImpulse = isBeat ? (frame.beatIntensity * 3.5 * preset.beatPulseIntensity) : 0.0;

    final targetCount = isDegradedPerformance ? (preset.particleCount ~/ 2) : preset.particleCount;

    // Ensure list capacity
    while (particles.length < targetCount) {
      final p = _VisualizerParticle();
      p.respawn(w, h, rng, preset.particleColor);
      p.y = rng.nextDouble() * h; // Scatter initially
      particles.add(p);
    }

    final pColor = preset.particleColor;

    for (int i = 0; i < targetCount; i++) {
      final p = particles[i];
      p.life -= dt;
      if (p.life <= 0 || p.y < -20 || p.x < -20 || p.x > w + 20) {
        p.respawn(w, h, rng, pColor);
      }

      // Physics update
      p.x += p.vx * dt * 60.0 * speed;
      p.y += (p.vy - beatImpulse) * dt * 60.0 * speed * bassBoost;

      // Subtle wobble based on treble
      p.x += math.sin(p.y * 0.05 + frame.trebleEnergy * 5.0) * 0.3;

      // Dynamic sizing with beat
      final pulseRadius = p.baseRadius * (1.0 + frame.beatIntensity * 0.8 * preset.beatPulseIntensity);
      final fade = (p.life / p.maxLife).clamp(0.0, 1.0);
      final finalAlpha = (p.alpha * fade).clamp(0.0, 1.0);

      _particlePaint.color = pColor.withOpacity(finalAlpha);
      canvas.drawCircle(Offset(p.x, p.y), pulseRadius, _particlePaint);
    }
  }

  @override
  bool shouldRepaint(covariant ParticleFieldPainter oldDelegate) => true;
}

class ParticleFieldWidget extends StatefulWidget {
  final FftFrame frame;
  final VisualizerPreset preset;
  final bool isDegradedPerformance;

  const ParticleFieldWidget({
    super.key,
    required this.frame,
    required this.preset,
    this.isDegradedPerformance = false,
  });

  @override
  State<ParticleFieldWidget> createState() => _ParticleFieldWidgetState();
}

class _ParticleFieldWidgetState extends State<ParticleFieldWidget> {
  final List<_VisualizerParticle> _particles = [];
  final math.Random _rng = math.Random();
  DateTime _lastPaint = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final dt = (now.difference(_lastPaint).inMicroseconds / 1000000.0).clamp(0.005, 0.05);
    _lastPaint = now;

    return CustomPaint(
      painter: ParticleFieldPainter(
        frame: widget.frame,
        preset: widget.preset,
        particles: _particles,
        dt: dt,
        rng: _rng,
        isDegradedPerformance: widget.isDegradedPerformance,
      ),
      size: Size.infinite,
    );
  }
}
