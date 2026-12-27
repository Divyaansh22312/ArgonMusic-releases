import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/audio_profile_models.dart';
import '../../../domain/audio_engine/audio_profile_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for Audio Profiles and automatic hardware device switching.
class AudioProfilesSheet extends StatefulWidget {
  final PlayerController controller;

  const AudioProfilesSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AudioProfilesSheet(controller: controller),
    );
  }

  @override
  State<AudioProfilesSheet> createState() => _AudioProfilesSheetState();
}

class _AudioProfilesSheetState extends State<AudioProfilesSheet> {
  final AudioProfileService _service = AudioProfileService.instance;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  void _showCreateDialog() {
    final nameController = TextEditingController(text: 'My Custom Profile');
    AudioDeviceTrigger selectedTrigger = AudioDeviceTrigger.any;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E28),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Create Audio Profile', style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: ArgonColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Profile Name',
                    labelStyle: const TextStyle(color: ArgonColors.textSecondary),
                    filled: true,
                    fillColor: Colors.black26,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AudioDeviceTrigger>(
                  value: selectedTrigger,
                  dropdownColor: const Color(0xFF222232),
                  decoration: InputDecoration(
                    labelText: 'Auto-Switch Trigger',
                    labelStyle: const TextStyle(color: ArgonColors.textSecondary),
                    filled: true,
                    fillColor: Colors.black26,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  items: AudioDeviceTrigger.values.map((t) {
                    return DropdownMenuItem(value: t, child: Text(t.label, style: const TextStyle(color: Colors.white, fontSize: 12)));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setDialogState(() => selectedTrigger = val);
                  },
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
                final name = nameController.text.trim();
                if (name.isNotEmpty) {
                  final profile = AudioProfile(
                    id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    isBuiltIn: false,
                    deviceTrigger: selectedTrigger,
                  );
                  _service.saveCustomProfile(profile);
                  _service.selectProfile(profile.id);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('Create', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _service.activeProfile;
    final profiles = _service.profiles;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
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
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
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
                  child: const Icon(Icons.tune_outlined, color: ArgonColors.accentPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Audio Profiles',
                        style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Named presets & automatic output device routing',
                        style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Create Profile',
                  icon: const Icon(Icons.add, color: ArgonColors.accentPrimary),
                  onPressed: _showCreateDialog,
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: ArgonColors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Device Auto-Switching Banner
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Device Auto-Switching',
                        style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Active Endpoint: ${_service.currentDeviceName} (${_service.currentDeviceTrigger.label})',
                        style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.accentPrimary),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _service.autoSwitchingEnabled,
                  activeColor: ArgonColors.accentPrimary,
                  onChanged: (val) => _service.setAutoSwitchingEnabled(val),
                ),
              ],
            ),
          ),

          const SizedBox(height: 6),

          // Profiles List
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              itemCount: profiles.length,
              itemBuilder: (ctx, idx) {
                final p = profiles[idx];
                final isCurrent = active.id == p.id;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? ArgonColors.accentPrimary.withOpacity(0.12)
                        : const Color(0xFF1A1A26),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCurrent ? ArgonColors.accentPrimary : Colors.white10,
                      width: isCurrent ? 1.5 : 1.0,
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(
                      p.isBuiltIn ? Icons.stars_outlined : Icons.settings_suggest_outlined,
                      color: isCurrent ? ArgonColors.accentPrimary : Colors.white38,
                    ),
                    title: Row(
                      children: [
                        Text(
                          p.name,
                          style: ArgonTypography.bodyMedium.copyWith(
                            color: ArgonColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (p.isBuiltIn)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white10,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('BUILT-IN', style: TextStyle(fontSize: 9, color: Colors.white70)),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      'Trigger: ${p.deviceTrigger.label}${p.spatialAudioEnabled ? ' • Spatial 3D' : ''}${p.loudnessEnabled ? ' • Loudness' : ''}',
                      style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isCurrent)
                          const Chip(
                            label: Text('ACTIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                            backgroundColor: ArgonColors.accentPrimary,
                          )
                        else
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2C2C3E),
                              foregroundColor: ArgonColors.textPrimary,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            ),
                            onPressed: () => _service.selectProfile(p.id),
                            child: const Text('Activate', style: TextStyle(fontSize: 12)),
                          ),
                        if (!p.isBuiltIn)
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.white24),
                            onPressed: () => _service.deleteCustomProfile(p.id),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
