import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/audio_engine/audio_lab_service.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import '../../../src/rust/audio_metrics.dart' show AudioMetricsSnapshot;
import '../../../src/rust/api/player.dart' as rust_player;

/// Argon Audio Lab ("Only for Professionals"):
/// Signal-chain editor, live FFT spectrum & loudness telemetry, custom DSP
/// parameters, headphone crossfeed, convolution IR loader, blind ABX comparison,
/// and import/export JSON presets.
class ArgonAudioLabSheet extends StatefulWidget {
  const ArgonAudioLabSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ArgonAudioLabSheet(),
    );
  }

  @override
  State<ArgonAudioLabSheet> createState() => _ArgonAudioLabSheetState();
}

class _ArgonAudioLabSheetState extends State<ArgonAudioLabSheet> {
  final AudioLabService _lab = AudioLabService.instance;
  Timer? _metricsTimer;
  AudioMetricsSnapshot? _metrics;

  // ABX Blind Test state
  bool _abxTargetIsA = true; // Hidden X identity
  String _abxActiveMonitor = 'X';
  int _abxTrials = 0;
  int _abxCorrect = 0;
  String? _abxLastFeedback;

  @override
  void initState() {
    super.initState();
    _lab.addListener(_onChanged);
    _pollMetrics();
    _metricsTimer = Timer.periodic(const Duration(milliseconds: 220), (_) => _pollMetrics());
    _randomizeX();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _pollMetrics() {
    try {
      final snap = rust_player.getAudioMetrics();
      if (mounted) setState(() => _metrics = snap);
    } catch (_) {}
  }

  void _randomizeX() {
    _abxTargetIsA = math.Random().nextBool();
  }

  void _auditionProfile(bool isProfileA) {
    // Profile A = Custom Audio Lab chain, Profile B = Pure Bypass reference
    try {
      if (isProfileA) {
        for (final n in _lab.chain) {
          _lab.toggleNode(n.id, n.enabled);
        }
      } else {
        rust_player.setEqGains(gains: List.filled(7, 0.0));
        rust_player.setSpatialAudio(enabled: false);
      }
    } catch (_) {}
  }

  void _submitAbxGuess(bool guessedA) {
    final correct = guessedA == _abxTargetIsA;
    setState(() {
      _abxTrials++;
      if (correct) _abxCorrect++;
      _abxLastFeedback = correct ? 'Correct match!' : 'Incorrect (X was Profile ${_abxTargetIsA ? "A" : "B"})';
      _randomizeX();
    });
  }

  Future<void> _exportPreset() async {
    final jsonStr = _lab.exportPresetJson('ArgonLab_${DateTime.now().millisecondsSinceEpoch}');
    await Clipboard.setData(ClipboardData(text: jsonStr));
    try {
      final docs = await getApplicationDocumentsDirectory();
      final out = File(p.join(docs.path, 'argon_audiolab_preset.json'));
      await out.writeAsString(jsonStr);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Preset exported to ${out.path} & copied to clipboard!')),
        );
      }
    } catch (_) {}
  }

  Future<void> _importPreset() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final raw = await File(res.first.path!).readAsString();
        _lab.importPresetJson(raw);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Audio Lab preset imported!')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e')));
      }
    }
  }

  Future<void> _pickCustomIrWav() async {
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['wav', 'flac', 'aiff'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final path = res.first.path!;
        _lab.setConvolutionIr(p.basename(path), filePath: path);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _metricsTimer?.cancel();
    _lab.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 760, maxHeight: size.height * 0.9),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: theme.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'ONLY FOR PROFESSIONALS',
                            style: TextStyle(color: theme.accent, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.0),
                          ),
                        ),
                        Text(
                          'Argon Audio Lab',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: theme.textPrimary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Live Spectrum & Loudness Telemetry
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text('LIVE SPECTRUM & ENGINE TELEMETRY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: theme.accent)),
                                  Text(
                                    _metrics != null
                                        ? '${_metrics!.outputSampleRate} Hz · Buf ${_metrics!.ringBufferFillPct.toStringAsFixed(0)}% · Xruns ${_metrics!.underrunsTotal}'
                                        : 'Idle / Reference Monitor',
                                    style: TextStyle(fontSize: 11, color: theme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            ValueListenableBuilder(
                              valueListenable: VisualizerService.instance.frameNotifier,
                              builder: (_, frame, __) {
                                final bars = frame.bands;
                                return SizedBox(
                                  height: 54,
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: List.generate(32, (i) {
                                      final amp = bars.isNotEmpty
                                          ? bars[i % bars.length].clamp(0.05, 1.0)
                                          : 0.08;
                                      return Expanded(
                                        child: Container(
                                          height: 4 + amp * 48,
                                          margin: const EdgeInsets.symmetric(horizontal: 1),
                                          decoration: BoxDecoration(
                                            color: amp > 0.85 ? ArgonColors.warning : theme.accent,
                                            borderRadius: BorderRadius.circular(2),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2. Reorderable Signal Chain Editor
                      Text('Signal-Chain Pipeline', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                      const SizedBox(height: 6),
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _lab.chain.length,
                        onReorder: _lab.moveNode,
                        itemBuilder: (_, idx) {
                          final node = _lab.chain[idx];
                          return Container(
                            key: ValueKey(node.id),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.surfaceElevated.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: node.enabled ? theme.accent.withValues(alpha: 0.5) : theme.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.drag_handle_rounded, color: theme.textMuted, size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(node.label, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13)),
                                      Text(node.subtitle, style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: node.enabled,
                                  activeColor: theme.accent,
                                  onChanged: (v) => _lab.toggleNode(node.id, v),
                                ),
                              ],
                            ),
                          );
                        },
                      ),

                      const SizedBox(height: 14),
                      // 3. Convolution IR & Crossfeed controls
                      Text('Impulse Convolution & Spatial Stage', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ...AudioLabService.builtInIrRooms.map((ir) {
                            return ChoiceChip(
                              label: Text(ir, style: const TextStyle(fontSize: 11.5)),
                              selected: _lab.loadedIrName == ir,
                              onSelected: (_) => _lab.setConvolutionIr(ir),
                            );
                          }),
                          ActionChip(
                            avatar: const Icon(Icons.folder_open_rounded, size: 16),
                            label: const Text('Load .WAV IR File'),
                            onPressed: _pickCustomIrWav,
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text('IR Wet Blend', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                          Expanded(
                            child: Slider(
                              value: _lab.convolutionWet,
                              onChanged: (v) => _lab.updateNodeParam('convolution', 'wetMix', v),
                            ),
                          ),
                          Text('${(_lab.convolutionWet * 100).round()}%', style: TextStyle(color: theme.textPrimary, fontSize: 12)),
                        ],
                      ),

                      const Divider(height: 24),
                      // 4. Blind ABX Audio Comparison
                      Text('Blind ABX Audio Test (DSP vs Bypass)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                      const SizedBox(height: 6),
                      Text(
                        'Compare reference A (Active DSP), B (Pure Bypass), and hidden X, then identify X.',
                        style: TextStyle(color: theme.textSecondary, fontSize: 12),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Listen A (DSP)'),
                            selected: _abxActiveMonitor == 'A',
                            onSelected: (_) {
                              setState(() => _abxActiveMonitor = 'A');
                              _auditionProfile(true);
                            },
                          ),
                          ChoiceChip(
                            label: const Text('Listen B (Bypass)'),
                            selected: _abxActiveMonitor == 'B',
                            onSelected: (_) {
                              setState(() => _abxActiveMonitor = 'B');
                              _auditionProfile(false);
                            },
                          ),
                          ChoiceChip(
                            label: const Text('Listen X (Blind)'),
                            selected: _abxActiveMonitor == 'X',
                            onSelected: (_) {
                              setState(() => _abxActiveMonitor = 'X');
                              _auditionProfile(_abxTargetIsA);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton(
                            onPressed: () => _submitAbxGuess(true),
                            child: const Text('X is A'),
                          ),
                          OutlinedButton(
                            onPressed: () => _submitAbxGuess(false),
                            child: const Text('X is B'),
                          ),
                          Text(
                            'Score: $_abxCorrect / $_abxTrials${_abxLastFeedback != null ? " • $_abxLastFeedback" : ""}',
                            style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),

                      const Divider(height: 24),
                      // 5. Preset Import / Export
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.file_upload_outlined, size: 17),
                            label: const Text('Import JSON Preset'),
                            onPressed: _importPreset,
                          ),
                          FilledButton.icon(
                            icon: const Icon(Icons.file_download_outlined, size: 17),
                            label: const Text('Export JSON Preset'),
                            onPressed: _exportPreset,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
