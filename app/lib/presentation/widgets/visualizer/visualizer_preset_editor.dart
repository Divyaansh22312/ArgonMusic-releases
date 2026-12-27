import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../domain/visualizer/visualizer_preset.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import 'visualizer_widget.dart';

/// Full-featured Preset Editor dialog/sheet for creating and editing Visualizer Themes.
class VisualizerPresetEditor extends StatefulWidget {
  final VisualizerPreset initialPreset;
  final ValueChanged<VisualizerPreset>? onSaved;

  const VisualizerPresetEditor({
    super.key,
    required this.initialPreset,
    this.onSaved,
  });

  static Future<VisualizerPreset?> show(BuildContext context, {VisualizerPreset? preset}) {
    final effective = preset ?? VisualizerService.instance.currentPreset;
    return showModalBottomSheet<VisualizerPreset>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => VisualizerPresetEditor(initialPreset: effective),
    );
  }

  @override
  State<VisualizerPresetEditor> createState() => _VisualizerPresetEditorState();
}

class _VisualizerPresetEditorState extends State<VisualizerPresetEditor> {
  late VisualizerPreset _edited;
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _edited = widget.initialPreset.copyWith();
    _nameController.text = _edited.name;
    _descController.text = _edited.description;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _savePreset() {
    final name = _nameController.text.trim();
    final desc = _descController.text.trim();
    final toSave = _edited.copyWith(
      id: _edited.isBuiltIn ? 'custom_${DateTime.now().millisecondsSinceEpoch}' : _edited.id,
      name: name.isNotEmpty ? name : 'My Custom Preset',
      description: desc.isNotEmpty ? desc : 'Custom visualizer preset',
      isBuiltIn: false,
    );
    VisualizerService.instance.saveCustomPreset(toSave);
    VisualizerService.instance.selectPreset(toSave.id);
    widget.onSaved?.call(toSave);
    Navigator.of(context).pop(toSave);
  }

  void _exportJson() {
    final jsonStr = VisualizerService.instance.exportPresetJson(_edited);
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Preset JSON copied to clipboard!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _importJson() async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboardData?.text;
    if (text == null || text.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty')),
        );
      }
      return;
    }

    try {
      final imported = VisualizerService.instance.importPresetJson(text);
      if (imported != null && mounted) {
        setState(() {
          _edited = imported;
          _nameController.text = imported.name;
          _descController.text = imported.description;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported "${imported.name}" successfully!')),
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid Visualizer Preset JSON')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141416) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.tune_rounded, size: 24),
                const SizedBox(width: 12),
                Text(
                  'Visualizer Preset Editor',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Export JSON',
                  icon: const Icon(Icons.file_upload_outlined),
                  onPressed: _exportJson,
                ),
                IconButton(
                  tooltip: 'Import JSON',
                  icon: const Icon(Icons.file_download_outlined),
                  onPressed: _importJson,
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Live Mini-Preview
          Container(
            height: 140,
            width: double.infinity,
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.outline.withOpacity(0.2)),
            ),
            clipBehavior: Clip.antiAlias,
            child: VisualizerWidget(customPreset: _edited),
          ),

          // Scrollable controls
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              children: [
                // Preset Name
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Preset Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),

                // Style Selector
                Text('Visual Style', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<VisualizerStyle>(
                    segments: const [
                      ButtonSegment(value: VisualizerStyle.bars, label: Text('3D Bars')),
                      ButtonSegment(value: VisualizerStyle.ring, label: Text('3D Ring')),
                      ButtonSegment(value: VisualizerStyle.terrain, label: Text('Terrain')),
                      ButtonSegment(value: VisualizerStyle.wave, label: Text('Waves')),
                      ButtonSegment(value: VisualizerStyle.particles, label: Text('Particles')),
                      ButtonSegment(value: VisualizerStyle.oscilloscope, label: Text('CRT Scope')),
                      ButtonSegment(value: VisualizerStyle.waterfall, label: Text('Waterfall')),
                    ],
                    selected: {_edited.style},
                    onSelectionChanged: (val) {
                      setState(() => _edited = _edited.copyWith(style: val.first));
                    },
                  ),
                ),
                const SizedBox(height: 20),

                // Sensitivity Slider
                _buildSlider(
                  label: 'Sensitivity (${_edited.sensitivity.toStringAsFixed(2)}x)',
                  value: _edited.sensitivity,
                  min: 0.5,
                  max: 2.5,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(sensitivity: v)),
                ),

                // Smoothing Slider
                _buildSlider(
                  label: 'Smoothing / Decay (${_edited.smoothing.toStringAsFixed(2)})',
                  value: _edited.smoothing,
                  min: 0.05,
                  max: 0.60,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(smoothing: v)),
                ),

                // Bar Count Slider
                _buildSlider(
                  label: 'Bar Count (${_edited.barCount})',
                  value: _edited.barCount.toDouble(),
                  min: 16,
                  max: 96,
                  divisions: 10,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(barCount: v.toInt())),
                ),

                // Beat Pulse Intensity Slider
                _buildSlider(
                  label: 'Beat Pulse Intensity (${(_edited.beatPulseIntensity * 100).toInt()}%)',
                  value: _edited.beatPulseIntensity,
                  min: 0.0,
                  max: 1.0,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(beatPulseIntensity: v)),
                ),

                // Camera Pitch
                _buildSlider(
                  label: 'Perspective Tilt (${(_edited.cameraPitch * 100).toInt()}%)',
                  value: _edited.cameraPitch,
                  min: 0.1,
                  max: 1.0,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(cameraPitch: v)),
                ),

                const Divider(height: 32),

                // Toggles
                SwitchListTile(
                  title: const Text('Show Peak Caps'),
                  value: _edited.showPeakCaps,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(showPeakCaps: v)),
                  contentPadding: EdgeInsets.zero,
                ),
                SwitchListTile(
                  title: const Text('Enable Reactive Particles'),
                  value: _edited.enableParticles,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(enableParticles: v)),
                  contentPadding: EdgeInsets.zero,
                ),
                if (_edited.enableParticles)
                  _buildSlider(
                    label: 'Particle Count (${_edited.particleCount})',
                    value: _edited.particleCount.toDouble(),
                    min: 20,
                    max: 200,
                    divisions: 18,
                    onChanged: (v) => setState(() => _edited = _edited.copyWith(particleCount: v.toInt())),
                  ),
                SwitchListTile(
                  title: const Text('Ambient Background Pulse'),
                  value: _edited.backgroundPulse,
                  onChanged: (v) => setState(() => _edited = _edited.copyWith(backgroundPulse: v)),
                  contentPadding: EdgeInsets.zero,
                ),
                if (_edited.style == VisualizerStyle.terrain)
                  SwitchListTile(
                    title: const Text('Terrain Wireframe Only'),
                    value: _edited.wireframeOnly,
                    onChanged: (v) => setState(() => _edited = _edited.copyWith(wireframeOnly: v)),
                    contentPadding: EdgeInsets.zero,
                  ),

                const SizedBox(height: 24),

                // Save Button
                FilledButton.icon(
                  onPressed: _savePreset,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(_edited.isBuiltIn ? 'Save as Custom Preset' : 'Update Preset'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    int? divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
