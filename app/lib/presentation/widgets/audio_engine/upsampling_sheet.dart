import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/upsampling_models.dart';
import '../../../domain/audio_engine/upsampling_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for high-resolution Sinc Resampler Upsampling configuration.
class UpsamplingSheet extends StatefulWidget {
  final PlayerController controller;

  const UpsamplingSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => UpsamplingSheet(controller: controller),
    );
  }

  @override
  State<UpsamplingSheet> createState() => _UpsamplingSheetState();
}

class _UpsamplingSheetState extends State<UpsamplingSheet> {
  final UpsamplingService _service = UpsamplingService.instance;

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

  @override
  Widget build(BuildContext context) {
    final cfg = _service.config;
    final measurements = cfg.measurements;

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
                  child: const Icon(Icons.graphic_eq, color: ArgonColors.accentPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'High-Res Sinc Resampler',
                        style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Polyphase double-precision (f64) interpolator',
                        style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: ArgonColors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Honest Audiophile Disclaimer Banner
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF261D10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withOpacity(0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    UpsamplingConfig.honestLabel,
                    style: ArgonTypography.bodySmall.copyWith(color: Colors.amber.shade200, height: 1.3),
                  ),
                ),
              ],
            ),
          ),

          // Master Enable Toggle
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Enable Sinc Upsampling', style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                    Text('Default: OFF (preserves Bit-perfect direct stream)', style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary)),
                  ],
                ),
                Switch(
                  value: cfg.isEnabled,
                  activeColor: ArgonColors.accentPrimary,
                  onChanged: (val) => _service.setEnabled(val),
                ),
              ],
            ),
          ),

          // Settings Controls (disabled if upsampling is off)
          Opacity(
            opacity: cfg.isEnabled ? 1.0 : 0.4,
            child: AbsorbPointer(
              absorbing: !cfg.isEnabled,
              child: Column(
                children: [
                  // Target Sample Rate Selector
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Target Output Sample Rate', style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Row(
                          children: [96000, 176400, 192000].map((rate) {
                            final isSel = cfg.targetSampleRate == rate;
                            final label = '${rate ~/ 1000} kHz';
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: InkWell(
                                  onTap: () => _service.setTargetSampleRate(rate),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    decoration: BoxDecoration(
                                      color: isSel ? ArgonColors.accentPrimary.withOpacity(0.2) : const Color(0xFF1E1E2C),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: isSel ? ArgonColors.accentPrimary : Colors.white10),
                                    ),
                                    child: Center(
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          color: isSel ? ArgonColors.accentPrimary : Colors.white70,
                                          fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),

                  // Filter Phase Characteristic
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sinc Filter Phase Profile', style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        ...UpsamplingFilterType.values.map((f) {
                          final isSel = cfg.filterType == f;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: isSel ? ArgonColors.accentPrimary.withOpacity(0.12) : const Color(0xFF1E1E2C),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isSel ? ArgonColors.accentPrimary : Colors.white10),
                            ),
                            child: RadioListTile<UpsamplingFilterType>(
                              value: f,
                              groupValue: cfg.filterType,
                              activeColor: ArgonColors.accentPrimary,
                              onChanged: (val) {
                                if (val != null) _service.setFilterType(val);
                              },
                              title: Text(f.label, style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                              subtitle: Text(f.description, style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary)),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const Spacer(),

          // Verified Measurement Card
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF191924),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Verified Sinc Measurements', style: ArgonTypography.bodySmall.copyWith(color: Colors.white70, fontWeight: FontWeight.bold)),
                    const Text('Rubato v0.15 Engine', style: TextStyle(color: ArgonColors.accentPrimary, fontSize: 10)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _metricCol('Passband Ripple', '${measurements.passbandRippleDb.toStringAsFixed(4)} dB'),
                    _metricCol('Stopband Atten.', '>${measurements.stopbandAttenuationDb.toStringAsFixed(1)} dB'),
                    _metricCol('THD+N', '${measurements.thdPlusNDb.toStringAsFixed(1)} dB'),
                    _metricCol('Master SNR', '>${measurements.snrDb.toStringAsFixed(1)} dB'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricCol(String title, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.white38, fontSize: 10)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 12)),
      ],
    );
  }
}
