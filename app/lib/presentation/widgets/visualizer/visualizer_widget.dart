import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/visualizer/audio_fft.dart';
import '../../../domain/visualizer/visualizer_preset.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import 'beat_reactive_background.dart';
import 'particle_field.dart';
import 'spectrum_painter.dart';

/// Full-featured composited audio visualizer widget.
///
/// Automatically hooks into [VisualizerService] lifecycle so native FFT audio tapping
/// is enabled only when this widget is mounted on screen.
class VisualizerWidget extends StatefulWidget {
  final VisualizerPreset? customPreset;
  final Widget? centerChild;
  final bool showBackgroundGlow;
  final bool showParticles;
  final bool showSpectrum;

  const VisualizerWidget({
    super.key,
    this.customPreset,
    this.centerChild,
    this.showBackgroundGlow = true,
    this.showParticles = true,
    this.showSpectrum = true,
  });

  @override
  State<VisualizerWidget> createState() => _VisualizerWidgetState();
}

class _VisualizerWidgetState extends State<VisualizerWidget> with SingleTickerProviderStateMixin {
  final VisualizerService _service = VisualizerService.instance;
  late final AnimationController _animController;

  // History buffer for terrain mode
  static const int _terrainHistoryCapacity = 24;
  final List<Float32List> _terrainHistory = [];

  @override
  void initState() {
    super.initState();
    _service.addConsumer();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    _animController.dispose();
    _service.removeConsumer();
    super.dispose();
  }

  void _updateTerrainHistory(Float32List bands) {
    if (bands.isEmpty) return;
    final copy = Float32List.fromList(bands);
    _terrainHistory.insert(0, copy);
    if (_terrainHistory.length > _terrainHistoryCapacity) {
      _terrainHistory.removeLast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final basePreset = widget.customPreset ?? _service.currentPreset;
    // Automatically use themed waveform/equalizer when Obsidian Bloom, Argon Festive, or Royal Aurum is active
    VisualizerPreset effectivePreset = basePreset;
    if (widget.customPreset == null && basePreset.id == VisualizerPreset.neonHorizon.id) {
      if (theme.themeId == 'obsidian_bloom') {
        effectivePreset = VisualizerPreset.obsidianBloomWave;
      } else if (theme.themeId == 'argon_festive') {
        effectivePreset = VisualizerPreset.christmasEqualizer;
      } else if (theme.themeId == 'royal_aurum') {
        effectivePreset = VisualizerPreset.royalEqualizer;
      }
    }

    return ValueListenableBuilder<FftFrame>(
      valueListenable: _service.frameNotifier,
      builder: (context, frame, _) {
        if (effectivePreset.style == VisualizerStyle.terrain) {
          _updateTerrainHistory(frame.bands);
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. Beat-reactive pulsing background
            if (widget.showBackgroundGlow && effectivePreset.backgroundPulse)
              BeatReactiveBackground(
                frame: frame,
                preset: effectivePreset,
              ),

            // 2. Music-reactive particle physics field
            if (widget.showParticles && effectivePreset.enableParticles)
              ParticleFieldWidget(
                frame: frame,
                preset: effectivePreset,
                isDegradedPerformance: _service.isDegradedPerformance,
              ),

            // 3. 3D Spectrum (Bars / Ring / Terrain)
            if (widget.showSpectrum)
              AnimatedBuilder(
                animation: _animController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: SpectrumPainter(
                      frame: frame,
                      preset: effectivePreset,
                      animationTime: _animController.value * 10.0,
                      terrainHistory: effectivePreset.style == VisualizerStyle.terrain
                          ? _terrainHistory
                          : null,
                      isDegradedPerformance: _service.isDegradedPerformance,
                    ),
                    size: Size.infinite,
                  );
                },
              ),

            // 4. Center child (e.g. pulsing album art)
            if (widget.centerChild != null)
              Center(
                child: widget.centerChild!,
              ),
          ],
        );
      },
    );
  }
}
