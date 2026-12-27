import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/quality_lab_models.dart';
import '../../../domain/audio_engine/quality_lab_service.dart';
import '../../controllers/player_controller.dart';

/// Modal dialog for Audio Quality Lab tests, dithering selection, buffer tuning, and pass/fail thresholds.
class QualityLabDialog extends StatefulWidget {
  final PlayerController controller;

  const QualityLabDialog({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showDialog(
      context: context,
      builder: (_) => QualityLabDialog(controller: controller),
    );
  }

  @override
  State<QualityLabDialog> createState() => _QualityLabDialogState();
}

class _QualityLabDialogState extends State<QualityLabDialog> {
  final QualityLabService _service = QualityLabService.instance;
  bool _isRunningTest = false;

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

  Future<void> _runTest() async {
    setState(() => _isRunningTest = true);
    await Future.delayed(const Duration(milliseconds: 300));
    await _service.runAutomatedQualityLabTest(currentUnderruns: 0);
    if (mounted) setState(() => _isRunningTest = false);
  }

  @override
  Widget build(BuildContext context) {
    final result = _service.lastResult;

    return AlertDialog(
      backgroundColor: const Color(0xFF161622),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0x33A78BFA))),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: ArgonColors.accentPrimary.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.science_outlined, color: ArgonColors.accentPrimary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Audio Quality Lab', style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold)),
                Text('Real-time engine hardening & laboratory verification', style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary)),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close, color: Colors.white38), onPressed: () => Navigator.pop(context)),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Dithering Algorithm
              Text('Dithering Algorithm (Precision Bit-Depth Reduction)', style: ArgonTypography.bodySmall.copyWith(color: Colors.white70, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              DropdownButtonFormField<DitherType>(
                value: _service.ditherType,
                dropdownColor: const Color(0xFF1E1E2C),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.black26,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: DitherType.values.map((d) {
                  return DropdownMenuItem(value: d, child: Text(d.label, style: const TextStyle(color: Colors.white, fontSize: 12)));
                }).toList(),
                onChanged: (val) {
                  if (val != null) _service.setDitherType(val);
                },
              ),

              const SizedBox(height: 12),

              // Resampler Quality
              Text('Resampler Quality Profile', style: ArgonTypography.bodySmall.copyWith(color: Colors.white70, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              DropdownButtonFormField<ResamplerQuality>(
                value: _service.resamplerQuality,
                dropdownColor: const Color(0xFF1E1E2C),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.black26,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: ResamplerQuality.values.map((q) {
                  return DropdownMenuItem(value: q, child: Text(q.label, style: const TextStyle(color: Colors.white, fontSize: 12)));
                }).toList(),
                onChanged: (val) {
                  if (val != null) _service.setResamplerQuality(val);
                },
              ),

              const SizedBox(height: 12),

              // Latency Mode
              Text('Hardware Buffer Latency Tuning', style: ArgonTypography.bodySmall.copyWith(color: Colors.white70, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              DropdownButtonFormField<BufferLatencyMode>(
                value: _service.latencyMode,
                dropdownColor: const Color(0xFF1E1E2C),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.black26,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: BufferLatencyMode.values.map((m) {
                  return DropdownMenuItem(value: m, child: Text(m.label, style: const TextStyle(color: Colors.white, fontSize: 12)));
                }).toList(),
                onChanged: (val) {
                  if (val != null) _service.setLatencyMode(val);
                },
              ),

              const SizedBox(height: 16),

              // Test Runner Action
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ArgonColors.accentPrimary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _isRunningTest ? null : _runTest,
                  icon: _isRunningTest
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                      : const Icon(Icons.play_arrow, size: 18),
                  label: Text(_isRunningTest ? 'Running Laboratory Tests...' : 'Execute Automated Quality Test Suite', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),

              // Test Results Card
              if (result != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F1F2F),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: result.overallVerdict ? Colors.greenAccent : Colors.redAccent),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(result.overallVerdict ? Icons.verified : Icons.warning, color: result.overallVerdict ? Colors.greenAccent : Colors.redAccent, size: 18),
                              const SizedBox(width: 6),
                              Text(
                                result.overallVerdict ? 'AUDIOPHILE CERTIFIED PASS' : 'MEASUREMENT WARNING',
                                style: TextStyle(
                                  color: result.overallVerdict ? Colors.greenAccent : Colors.redAccent,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          Text('${result.timestamp.hour.toString().padLeft(2, '0')}:${result.timestamp.minute.toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        ],
                      ),
                      const Divider(color: Colors.white12, height: 16),
                      _metricRow('Total Harmonic Distortion (THD+N)', '${result.thdPlusNDb.toStringAsFixed(1)} dBFS', '≤ -110 dBFS', result.thdPlusNPass),
                      _metricRow('Signal-to-Noise Ratio (SNR)', '${result.snrDb.toStringAsFixed(1)} dB', '≥ 115 dB', result.snrPass),
                      _metricRow('Frequency Response Dev. (20-20k)', '±${result.frequencyResponseDeviationDb.toStringAsFixed(2)} dB', '< 0.15 dB', result.frequencyResponsePass),
                      _metricRow('Channel Balance Correlation', result.channelBalanceCorrelation.toStringAsFixed(4), '≥ 0.999', result.channelBalancePass),
                      _metricRow('Buffer Underrun Dropouts', '${result.underrunsDetected}', '0', result.underrunsPass),
                      _metricRow('Master Clock Jitter', '${result.jitterPicoseconds.toStringAsFixed(1)} ps', '< 10 ps', result.jitterPass),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricRow(String name, String value, String threshold, bool pass) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(name, style: const TextStyle(color: Colors.white70, fontSize: 11))),
          Text('$value ($threshold)', style: TextStyle(color: pass ? Colors.greenAccent : Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(width: 6),
          Icon(pass ? Icons.check : Icons.close, color: pass ? Colors.greenAccent : Colors.redAccent, size: 14),
        ],
      ),
    );
  }
}
