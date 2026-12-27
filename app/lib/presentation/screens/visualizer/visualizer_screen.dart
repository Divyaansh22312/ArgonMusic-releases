import 'package:flutter/material.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import '../../widgets/visualizer/visualizer_preset_editor.dart';
import '../../widgets/visualizer/visualizer_widget.dart';

/// Dedicated Full-Screen Audio Visualizer screen.
class VisualizerScreen extends StatefulWidget {
  const VisualizerScreen({super.key});

  @override
  State<VisualizerScreen> createState() => _VisualizerScreenState();
}

class _VisualizerScreenState extends State<VisualizerScreen> {
  final VisualizerService _service = VisualizerService.instance;
  bool _hideControls = false;
  bool _showMetrics = false;

  void _toggleHideControls() {
    setState(() {
      _hideControls = !_hideControls;
    });
  }

  void _openEditor() async {
    await VisualizerPresetEditor.show(context);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final preset = _service.currentPreset;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleHideControls,
        child: Stack(
          children: [
            // 1. Full-screen visualizer canvas
            const Positioned.fill(
              child: VisualizerWidget(),
            ),

            // 2. Metrics overlay (optional)
            if (_showMetrics && !_hideControls)
              Positioned(
                top: 48,
                left: 20,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.65),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: ValueListenableBuilder(
                    valueListenable: _service.frameNotifier,
                    builder: (context, frame, _) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('FPS: ${_service.fps.toStringAsFixed(1)}',
                              style: const TextStyle(color: Colors.greenAccent, fontSize: 12, fontFamily: 'monospace')),
                          Text('BPM: ${frame.estimatedBpm.toStringAsFixed(1)}',
                              style: const TextStyle(color: Colors.cyanAccent, fontSize: 12, fontFamily: 'monospace')),
                          Text('Bass: ${(frame.bassEnergy * 100).toInt()}%',
                              style: const TextStyle(color: Colors.white70, fontSize: 12, fontFamily: 'monospace')),
                          Text('Beat: ${frame.isBeat ? "DETECTED" : "-"}',
                              style: TextStyle(
                                  color: frame.isBeat ? Colors.amberAccent : Colors.white38,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace')),
                        ],
                      );
                    },
                  ),
                ),
              ),

            // 3. Top App Bar Controls
            if (!_hideControls)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.only(top: 40, left: 16, right: 16, bottom: 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withOpacity(0.75),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Visualizer: ${preset.name}',
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Toggle Performance HUD',
                        icon: Icon(
                          _showMetrics ? Icons.analytics : Icons.analytics_outlined,
                          color: _showMetrics ? Colors.cyanAccent : Colors.white70,
                        ),
                        onPressed: () => setState(() => _showMetrics = !_showMetrics),
                      ),
                      IconButton(
                        tooltip: 'Edit Preset',
                        icon: const Icon(Icons.tune_rounded, color: Colors.white),
                        onPressed: _openEditor,
                      ),
                    ],
                  ),
                ),
              ),

            // 4. Bottom Preset Carousel Bar
            if (!_hideControls)
              Positioned(
                bottom: 24,
                left: 16,
                right: 16,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xCC1A1A1E),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(color: Colors.white24),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 4)),
                      ],
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final p in _service.allPresets) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: ChoiceChip(
                                label: Text(p.name),
                                selected: p.id == preset.id,
                                onSelected: (sel) {
                                  if (sel) {
                                    setState(() {
                                      _service.selectPreset(p.id);
                                    });
                                  }
                                },
                                selectedColor: colorScheme.primary.withOpacity(0.3),
                                labelStyle: TextStyle(
                                  color: p.id == preset.id ? colorScheme.primary : Colors.white70,
                                  fontWeight: p.id == preset.id ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Customize Preset',
                            icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.white70),
                            onPressed: _openEditor,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
