import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/auto_eq_models.dart';
import '../../../domain/audio_engine/auto_eq_parser.dart';
import '../../../domain/audio_engine/auto_eq_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for AutoEQ Headphone Correction profiles, search, and A/B comparison.
class AutoEqSheet extends StatefulWidget {
  final PlayerController controller;

  const AutoEqSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AutoEqSheet(controller: controller),
    );
  }

  @override
  State<AutoEqSheet> createState() => _AutoEqSheetState();
}

class _AutoEqSheetState extends State<AutoEqSheet> {
  final TextEditingController _searchController = TextEditingController();
  final AutoEqService _service = AutoEqService.instance;
  String _query = '';
  AutoEqTargetCurve _selectedTarget = AutoEqTargetCurve.harmanOverEar2019;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
    if (_service.activeProfile != null) {
      _selectedTarget = _service.activeProfile!.targetCurve;
    }
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  void _showImportDialog() {
    final textController = TextEditingController();
    final nameController = TextEditingController(text: 'My Custom Headphone');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E28),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Import AutoEQ Profile',
          style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary),
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Paste parametric text (EqualizerAPO / Peace format), GraphicEQ, or measurement CSV data:',
                style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                style: const TextStyle(color: ArgonColors.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Headphone Name',
                  labelStyle: const TextStyle(color: ArgonColors.textSecondary),
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: textController,
                maxLines: 6,
                style: const TextStyle(color: ArgonColors.textPrimary, fontSize: 11, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  hintText: 'Preamp: -4.5 dB\nFilter 1: ON PK Fc 32 Hz Gain 4.5 dB Q 1.41\n...',
                  hintStyle: const TextStyle(color: Colors.white24),
                  filled: true,
                  fillColor: Colors.black38,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: ArgonColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ArgonColors.accentPrimary),
            onPressed: () {
              final content = textController.text.trim();
              if (content.isNotEmpty) {
                final profile = AutoEqParser.parseAuto(
                  content,
                  headphoneModel: nameController.text.trim(),
                  targetCurve: _selectedTarget,
                );
                _service.applyProfile(profile);
                Navigator.pop(ctx);
              }
            },
            child: const Text('Import & Apply', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = _service.search(_query);
    final active = _service.activeProfile;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Color(0xFF14141E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Color(0x33A78BFA), width: 1.5)),
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: ArgonColors.accentPrimary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.headphones_outlined, color: ArgonColors.accentPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AutoEQ Headphone Correction',
                        style: ArgonTypography.titleMedium.copyWith(
                          color: ArgonColors.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Acoustic compensation tuned for Harman & Neutral target curves',
                        style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Import Custom Profile',
                  icon: const Icon(Icons.file_upload_outlined, color: ArgonColors.accentPrimary),
                  onPressed: _showImportDialog,
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: ArgonColors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Auto-Detect & Apply Connected Headphones Card
          Container(
            margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  ArgonColors.accentPrimary.withOpacity(0.14),
                  const Color(0xFF1A1B2A),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ArgonColors.accentPrimary.withOpacity(0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bluetooth_audio_rounded, color: ArgonColors.accentPrimary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Auto-Detect & Apply Headphones',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5),
                          ),
                          Text(
                            'Connected: ${widget.controller.activeAudioDeviceName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: AppSettings().autoEqAutoDetect,
                      activeColor: ArgonColors.accentPrimary,
                      onChanged: (v) {
                        AppSettings().setAutoEqAutoDetect(v);
                        setState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.radar_rounded, size: 17),
                    label: const Text('Detect Connected Headphones & Apply EQ'),
                    style: FilledButton.styleFrom(
                      backgroundColor: ArgonColors.accentPrimary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () {
                      widget.controller.refreshAudioOutputDevices();
                      final devNames = widget.controller.availableAudioDevices.map((d) => d.name).toList();
                      final matched = _service.autoDetectAndApply(
                        activeDeviceName: widget.controller.activeAudioDeviceName,
                        connectedDeviceNames: devNames,
                        allowGenericFallback: true,
                      );
                      final msg = matched != null
                          ? 'Applied AutoEQ for ${matched.brand} ${matched.headphoneModel}'
                          : 'No headphones detected (active: ${widget.controller.activeAudioDeviceName}). Connect Bluetooth/wired headphones first.';
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                      setState(() {});
                    },
                  ),
                ),
              ],
            ),
          ),

          // Active Profile Banner & A/B Switch
          if (active != null)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1F1F2E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _service.isBypassed
                      ? Colors.white24
                      : ArgonColors.accentPrimary.withOpacity(0.5),
                  width: 1.2,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        _service.isBypassed ? Icons.pause_circle_outline : Icons.check_circle,
                        color: _service.isBypassed ? Colors.white38 : ArgonColors.accentPrimary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${active.brand} ${active.headphoneModel}',
                              style: ArgonTypography.bodyMedium.copyWith(
                                color: ArgonColors.textPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${active.targetCurve.label} • Preamp: ${active.effectivePreampDb.toStringAsFixed(1)} dB',
                              style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                            ),
                          ],
                        ),
                      ),

                      // A/B Toggle Button
                      InkWell(
                        onTap: () => _service.toggleAbBypass(),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: _service.isBypassed
                                ? Colors.white12
                                : ArgonColors.accentPrimary.withOpacity(0.25),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _service.isBypassed ? Colors.white24 : ArgonColors.accentPrimary,
                            ),
                          ),
                          child: Text(
                            _service.isBypassed ? 'A/B: BYPASS' : 'A/B: ACTIVE',
                            style: TextStyle(
                              color: _service.isBypassed ? Colors.white70 : ArgonColors.accentPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      IconButton(
                        tooltip: 'Clear Profile',
                        icon: const Icon(Icons.delete_outline, size: 20, color: Colors.white38),
                        onPressed: () => _service.clearProfile(),
                      ),
                    ],
                  ),

                  // Auto-preamp clipping guard switch
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield_outlined, size: 16, color: Colors.amber),
                          const SizedBox(width: 6),
                          Text(
                            'Anti-Clipping Preamp (${active.effectivePreampDb.toStringAsFixed(1)} dB)',
                            style: ArgonTypography.bodySmall.copyWith(color: Colors.white70),
                          ),
                        ],
                      ),
                      Switch(
                        value: _service.autoPreampEnabled,
                        activeColor: ArgonColors.accentPrimary,
                        onChanged: (val) => _service.setAutoPreampEnabled(val),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _query = val),
              style: const TextStyle(color: ArgonColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Search headphones (e.g. HD600, WH-1000XM4, AirPods Pro)...',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                prefixIcon: const Icon(Icons.search, color: Colors.white38, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: Colors.white38),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF1E1E2C),
                contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Target Curve Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: AutoEqTargetCurve.values.map((curve) {
                final isSelected = _selectedTarget == curve;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      curve.label.split(' (').first,
                      style: TextStyle(
                        fontSize: 11,
                        color: isSelected ? Colors.black : ArgonColors.textSecondary,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: ArgonColors.accentPrimary,
                    backgroundColor: const Color(0xFF1E1E2C),
                    onSelected: (val) {
                      if (val) setState(() => _selectedTarget = curve);
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          const Divider(color: Colors.white12, height: 16),

          // Headphone List
          Expanded(
            child: matches.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.search_off, size: 40, color: Colors.white24),
                        const SizedBox(height: 8),
                        Text(
                          'No models found matching "$_query"',
                          style: ArgonTypography.bodyMedium.copyWith(color: Colors.white38),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _showImportDialog,
                          icon: const Icon(Icons.file_upload_outlined, size: 16),
                          label: const Text('Import from Text / File'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ArgonColors.accentPrimary,
                            side: const BorderSide(color: ArgonColors.accentPrimary),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    itemCount: matches.length,
                    itemBuilder: (ctx, idx) {
                      final p = matches[idx];
                      final isCurrent = active?.id == p.id;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? ArgonColors.accentPrimary.withOpacity(0.12)
                              : const Color(0xFF1C1C28),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCurrent ? ArgonColors.accentPrimary : Colors.white10,
                          ),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.white10,
                            child: Text(
                              p.brand.substring(0, 1).toUpperCase(),
                              style: const TextStyle(color: ArgonColors.accentPrimary, fontWeight: FontWeight.bold),
                            ),
                          ),
                          title: Text(
                            p.headphoneModel,
                            style: ArgonTypography.bodyMedium.copyWith(
                              color: ArgonColors.textPrimary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${p.brand} • ${p.parametricBands.length} Filter Bands • Preamp ${p.preampDb.toStringAsFixed(1)} dB',
                            style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                          ),
                          trailing: isCurrent
                              ? const Chip(
                                  label: Text('ACTIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  backgroundColor: ArgonColors.accentPrimary,
                                )
                              : ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF2C2C3E),
                                    foregroundColor: ArgonColors.textPrimary,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  ),
                                  onPressed: () {
                                    final adjusted = p.copyWith(targetCurve: _selectedTarget);
                                    _service.applyProfile(adjusted);
                                  },
                                  child: const Text('Apply', style: TextStyle(fontSize: 12)),
                                ),
                        ),
                      );
                    },
                  ),
          ),

          // Attribution Footer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            color: Colors.black26,
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 14, color: Colors.white38),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'AutoEq measurement data curated by Jaakko Pasanen under MIT Licence.',
                    style: ArgonTypography.caption.copyWith(color: Colors.white38),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
