import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/effects_chain_models.dart';
import '../../../domain/audio_engine/effects_chain_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for DSP Effects Rack, Chain Editor, and VST3 Hosting.
class EffectsRackSheet extends StatefulWidget {
  final PlayerController controller;

  const EffectsRackSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EffectsRackSheet(controller: controller),
    );
  }

  @override
  State<EffectsRackSheet> createState() => _EffectsRackSheetState();
}

class _EffectsRackSheetState extends State<EffectsRackSheet> {
  final EffectsChainService _service = EffectsChainService.instance;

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

  void _showAddEffectMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E28),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: EffectType.values.map((t) {
          if (t == EffectType.vst3Plugin && !Platform.isWindows) {
            return const SizedBox.shrink(); // Hide VST3 on non-Windows
          }
          return ListTile(
            leading: const Icon(Icons.add_circle_outline, color: ArgonColors.accentPrimary),
            title: Text(t.title, style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
            subtitle: Text(t.description, style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary)),
            onTap: () {
              Navigator.pop(ctx);
              _service.addEffect(t);
            },
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stages = _service.stages;
    final cpu = _service.totalCpuLoadPercent;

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
                  child: const Icon(Icons.equalizer, color: ArgonColors.accentPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('DSP Effects Rack', style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: cpu > 5.0 ? Colors.red.withOpacity(0.2) : Colors.green.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'CPU: ${cpu.toStringAsFixed(1)}%',
                              style: TextStyle(
                                color: cpu > 5.0 ? Colors.redAccent : Colors.greenAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text('Rust-based studio processing chain', style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Add Effect',
                  icon: const Icon(Icons.add_circle, color: ArgonColors.accentPrimary),
                  onPressed: _showAddEffectMenu,
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: ArgonColors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Master Bypass & Bit-Perfect Disclaimer
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C28),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Master DSP Bypass', style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                    const Text('Bypasses all active effects instantly', style: TextStyle(color: Colors.white38, fontSize: 11)),
                  ],
                ),
                Switch(
                  value: _service.masterBypass,
                  activeColor: Colors.amber,
                  onChanged: (val) => _service.setMasterBypass(val),
                ),
              ],
            ),
          ),

          // Preset Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: ['Studio Mastering', 'Acoustic Warmth', 'Club Sound', 'Vocal Clarity'].map((p) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(p, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    backgroundColor: const Color(0xFF222232),
                    onPressed: () => _service.loadPreset(p),
                  ),
                );
              }).toList(),
            ),
          ),

          // Non-Windows notice
          if (!Platform.isWindows)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, size: 14, color: Colors.white54),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'VST3/CLAP hosting is not supported on Android. Built-in Rust effects are fully active.',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),

          const Divider(color: Colors.white12, height: 12),

          // Reorderable Effects List
          Expanded(
            child: stages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.tune, size: 36, color: Colors.white24),
                        const SizedBox(height: 8),
                        Text('Effects Rack is empty', style: ArgonTypography.bodyMedium.copyWith(color: Colors.white38)),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: ArgonColors.accentPrimary),
                          onPressed: _showAddEffectMenu,
                          icon: const Icon(Icons.add, color: Colors.black, size: 16),
                          label: const Text('Add DSP Effect', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    itemCount: stages.length,
                    onReorder: (oldIdx, newIdx) => _service.reorderStages(oldIdx, newIdx),
                    itemBuilder: (ctx, idx) {
                      final s = stages[idx];
                      final isBypassed = s.isBypassed || _service.masterBypass;

                      return Container(
                        key: ValueKey(s.id),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isBypassed ? const Color(0xFF181822) : const Color(0xFF20202E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: s.isVst3Crashed
                                ? Colors.redAccent
                                : (isBypassed ? Colors.white10 : ArgonColors.accentPrimary.withOpacity(0.5)),
                          ),
                        ),
                        child: ListTile(
                          leading: Icon(
                            s.isVst3Crashed ? Icons.error_outline : Icons.drag_indicator,
                            color: s.isVst3Crashed ? Colors.redAccent : Colors.white38,
                          ),
                          title: Row(
                            children: [
                              Text(
                                s.name,
                                style: ArgonTypography.bodyMedium.copyWith(
                                  color: isBypassed ? Colors.white38 : ArgonColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (s.isVst3Crashed)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: Colors.red.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                                  child: const Text('CRASH ISOLATED', style: TextStyle(color: Colors.redAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            s.type.description,
                            style: ArgonTypography.bodySmall.copyWith(color: Colors.white38),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  s.isBypassed ? Icons.power_off_outlined : Icons.power_settings_new,
                                  color: s.isBypassed ? Colors.white24 : ArgonColors.accentPrimary,
                                  size: 20,
                                ),
                                onPressed: () => _service.toggleStageBypass(s.id),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.white24),
                                onPressed: () => _service.removeEffect(s.id),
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
