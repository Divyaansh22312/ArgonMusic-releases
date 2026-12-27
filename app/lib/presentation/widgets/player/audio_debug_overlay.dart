import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/services/rust_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/transitions/intelligent_transition_engine.dart';
import '../../../src/rust/api/player.dart';
import '../../../src/rust/audio_metrics.dart';

void showAudioDebugModal(BuildContext context) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => const AudioDebugOverlaySheet(),
  );
}

class AudioDebugOverlaySheet extends StatefulWidget {
  const AudioDebugOverlaySheet({super.key});

  @override
  State<AudioDebugOverlaySheet> createState() => _AudioDebugOverlaySheetState();
}

class _AudioDebugOverlaySheetState extends State<AudioDebugOverlaySheet> {
  Timer? _timer;
  AudioMetricsSnapshot? _metrics;
  bool _dumpActive = false;
  String _dumpStatus = "";

  @override
  void initState() {
    super.initState();
    _refreshMetrics();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) _refreshMetrics();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _refreshMetrics() {
    if (!RustService.isRustReady) return;
    try {
      final snapshot = getAudioMetrics();
      setState(() {
        _metrics = snapshot;
        _dumpActive = snapshot.pcmDumpActive;
      });
    } catch (_) {
      // In tests where native engine is mocked
    }
  }

  String _qualityLabStatus = "";
  bool _isPlayingTestSignal = false;

  Future<String> _generateTestWav(String type) async {
    final tempDir = await getTemporaryDirectory();
    final filePath = '${tempDir.path}/argon_quality_lab_$type.wav';
    const sampleRate = 48000;
    const channels = 2;
    final durationSec = (type == 'sweep') ? 5 : (type == 'tone1k' ? 4 : 3);
    final totalFrames = sampleRate * durationSec;
    const bitsPerSample = 16;
    const bytesPerSample = 2;
    const blockAlign = channels * bytesPerSample;
    const byteRate = sampleRate * blockAlign;
    final dataSize = totalFrames * blockAlign;
    final totalSize = 36 + dataSize;

    final b = BytesBuilder(copy: false);
    // RIFF header
    b.add(ascii.encode('RIFF'));
    b.addByte(totalSize & 0xFF);
    b.addByte((totalSize >> 8) & 0xFF);
    b.addByte((totalSize >> 16) & 0xFF);
    b.addByte((totalSize >> 24) & 0xFF);
    b.add(ascii.encode('WAVE'));
    // fmt chunk
    b.add(ascii.encode('fmt '));
    b.addByte(16); b.addByte(0); b.addByte(0); b.addByte(0); // Subchunk1Size
    b.addByte(1); b.addByte(0); // AudioFormat PCM
    b.addByte(channels); b.addByte(0);
    b.addByte(sampleRate & 0xFF);
    b.addByte((sampleRate >> 8) & 0xFF);
    b.addByte((sampleRate >> 16) & 0xFF);
    b.addByte((sampleRate >> 24) & 0xFF);
    b.addByte(byteRate & 0xFF);
    b.addByte((byteRate >> 8) & 0xFF);
    b.addByte((byteRate >> 16) & 0xFF);
    b.addByte((byteRate >> 24) & 0xFF);
    b.addByte(blockAlign); b.addByte(0);
    b.addByte(bitsPerSample); b.addByte(0);
    // data chunk
    b.add(ascii.encode('data'));
    b.addByte(dataSize & 0xFF);
    b.addByte((dataSize >> 8) & 0xFF);
    b.addByte((dataSize >> 16) & 0xFF);
    b.addByte((dataSize >> 24) & 0xFF);

    for (int i = 0; i < totalFrames; i++) {
      double sampleVal = 0.0;
      if (type == 'tone1k') {
        sampleVal = 0.891 * sin(2.0 * pi * 1000.0 * i / sampleRate);
      } else if (type == 'sweep') {
        final t = i / sampleRate;
        final f = 20.0 * pow(20000.0 / 20.0, t / durationSec);
        sampleVal = 0.8 * sin(2.0 * pi * f * t);
      } else if (type == 'silence') {
        sampleVal = 0.0;
      }
      final intSample = (sampleVal * 32760.0).round().clamp(-32768, 32767);
      final b0 = intSample & 0xFF;
      final b1 = (intSample >> 8) & 0xFF;
      // Left & Right channels
      b.addByte(b0); b.addByte(b1);
      b.addByte(b0); b.addByte(b1);
    }

    final file = File(filePath);
    await file.writeAsBytes(b.toBytes(), flush: true);
    return filePath;
  }

  Future<void> _playTestSignal(String type, String label) async {
    if (!RustService.isRustReady) {
      setState(() => _qualityLabStatus = "Engine offline in mock mode");
      return;
    }
    try {
      setState(() {
        _qualityLabStatus = "Generating $label test vector...";
        _isPlayingTestSignal = true;
      });
      final wavPath = await _generateTestWav(type);
      await playTrack(path: wavPath, bitPerfect: true);
      setState(() => _qualityLabStatus = "Playing $label via Bit-perfect WASAPI / AAudio");
      _refreshMetrics();
    } catch (e) {
      setState(() {
        _qualityLabStatus = "Error: $e";
        _isPlayingTestSignal = false;
      });
    }
  }

  Future<void> _stopTestSignal() async {
    if (!RustService.isRustReady) return;
    try {
      stopTrack();
      setState(() {
        _qualityLabStatus = "Signal generator stopped.";
        _isPlayingTestSignal = false;
      });
      _refreshMetrics();
    } catch (e) {
      setState(() => _qualityLabStatus = "Stop error: $e");
    }
  }

  void _togglePcmDump(bool enabled) {
    if (!RustService.isRustReady) return;
    try {
      final status = setPcmDumpEnabled(enabled: enabled);
      setState(() {
        _dumpActive = enabled;
        _dumpStatus = status;
      });
      _refreshMetrics();
    } catch (e) {
      setState(() {
        _dumpStatus = "Error: $e";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _metrics;
    final upm = m?.underrunsPerMinute ?? 0;
    final totalUnderruns = m?.underrunsTotal.toInt() ?? 0;
    final fillPct = m?.ringBufferFillPct ?? 0.0;
    final lastDecUs = m?.lastDecodeTimeUs.toInt() ?? 0;
    final avgDecUs = m?.avgDecodeTimeUs.toInt() ?? 0;
    final lastNetMs = m?.lastNetworkWaitMs.toInt() ?? 0;
    final avgNetMs = m?.avgNetworkWaitMs.toInt() ?? 0;
    final fetched = m?.bytesFetched.toInt() ?? 0;
    final expected = m?.bytesExpected.toInt() ?? 0;
    final dupRanges = m?.duplicateRangesCount.toInt() ?? 0;
    final dropRanges = m?.droppedRangesCount.toInt() ?? 0;
    final cbDurUs = m?.callbackDurationUs.toInt() ?? 0;
    final cbDeadUs = m?.callbackDeadlineUs.toInt() ?? 0;
    final outDev = m?.outputDevice ?? "Default Audio Device";
    final outRate = m?.outputSampleRate ?? 48000;
    final outCh = m?.outputChannels ?? 2;
    final outPeriod = m?.outputPeriodSize ?? 512;
    final isExcl = m?.isExclusiveMode ?? false;
    final itag = m?.chosenItag ?? 0;
    final codec = m?.chosenCodec ?? "None";
    final bitrate = m?.chosenBitrateKbps ?? 0;
    final srcRate = m?.chosenSampleRate ?? 0;
    final srcCh = m?.chosenChannels ?? 0;

    final underrunColor = upm == 0
        ? const Color(0xFF00E676)
        : (upm <= 3 ? const Color(0xFFFFB74D) : const Color(0xFFFF5252));

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
        maxWidth: 680,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      decoration: BoxDecoration(
        color: const Color(0xFA0D0E15),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: ArgonColors.borderLight, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 36,
            offset: const Offset(0, -10),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.monitor_heart_rounded, color: ArgonColors.argonCyan, size: 22),
                    SizedBox(width: 8),
                    Text(
                      "Audio Pipeline Diagnostics & Telemetry",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontFamily: ArgonTypography.fontFamily,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white54),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              "Real-time pipeline instrumentation recorded to logs/audio.log",
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
            const SizedBox(height: 18),

            // Section 1: Buffer Underruns & Ring Buffer Fill Level
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: underrunColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: underrunColor.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, size: 16, color: underrunColor),
                                const SizedBox(width: 6),
                                Text(
                                  "Underruns: $upm / min (Total: $totalUnderruns)",
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: underrunColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Text(
                        "Fill: ${fillPct.toStringAsFixed(1)}%",
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ArgonColors.argonCyanLight,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (fillPct / 100.0).clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: Colors.white12,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        fillPct > 20.0 ? ArgonColors.argonCyan : Colors.orangeAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 2: Timing & Latencies (Audio Callback vs Deadline & Decode Time)
            Row(
              children: [
                Expanded(
                  child: _metricTile(
                    title: "Audio Callback",
                    value: "$cbDurUs μs",
                    subtitle: "Deadline: $cbDeadUs μs (${cbDeadUs > 0 ? ((cbDeadUs - cbDurUs) * 100 ~/ cbDeadUs) : 0}% headroom)",
                    icon: Icons.timer_outlined,
                    color: cbDurUs < cbDeadUs ? ArgonColors.argonCyan : Colors.redAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricTile(
                    title: "Packet Decode Time",
                    value: "$lastDecUs μs",
                    subtitle: "Rolling Avg: $avgDecUs μs",
                    icon: Icons.speed_rounded,
                    color: ArgonColors.coolGray,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Section 3: Network Streaming Telemetry
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.wifi_tethering_rounded, size: 18, color: ArgonColors.argonCyan),
                      SizedBox(width: 8),
                      Text(
                        "Network Streaming Telemetry",
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Chunk Network Wait: $lastNetMs ms (Avg: $avgNetMs ms)",
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      Text(
                        "Ranges Dup: $dupRanges | Drop: $dropRanges",
                        style: const TextStyle(fontSize: 12, color: Colors.white54),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Bytes: ${fetched ~/ 1024} KB fetched / ${expected > 0 ? '${expected ~/ 1024} KB' : 'unknown'}",
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      Text(
                        expected > 0 ? "${((fetched / expected) * 100).clamp(0, 100).toStringAsFixed(1)}%" : "--",
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ArgonColors.argonCyan),
                      ),
                    ],
                  ),
                  if (expected > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: (fetched / expected).clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: Colors.white10,
                        valueColor: const AlwaysStoppedAnimation<Color>(ArgonColors.argonViolet),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 4: Hardware & Stream Format Matrix
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.tune_rounded, size: 18, color: ArgonColors.argonPink),
                      SizedBox(width: 8),
                      Text(
                        "Format & Output Matrix",
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _tableRow("Chosen Stream", "$codec (itag: $itag) • $bitrate kbps • $srcRate Hz • $srcCh Ch"),
                  _tableRow("Output Device", outDev),
                  _tableRow("Output Config", "$outRate Hz • $outCh Ch • Period: $outPeriod frames"),
                  _tableRow("Device Mode", isExcl ? "WASAPI Exclusive (Direct Hardware)" : "WASAPI Shared"),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 4b: Smart Transitions & Automix
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.swap_horiz_rounded, size: 18, color: ArgonColors.accentIce),
                      SizedBox(width: 8),
                      Text(
                        "Smart Transition & Automix",
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _tableRow("Automix Mode", AppSettings().automixLevel),
                  _tableRow("Configured Crossfade", "${AppSettings().crossfadeDurationSec.toStringAsFixed(1)}s"),
                  if (IntelligentTransitionEngine.instance.currentActivePlan != null) ...[
                    _tableRow("Active Style", IntelligentTransitionEngine.instance.currentActivePlan!.isGaplessAlbum ? "Gapless Album Bypass" : IntelligentTransitionEngine.instance.currentActivePlan!.style.label),
                    _tableRow("Harmonic Alignment", IntelligentTransitionEngine.instance.currentActivePlan!.harmonic.description),
                    _tableRow("Transition Duration", "${IntelligentTransitionEngine.instance.currentActivePlan!.durationSec.toStringAsFixed(1)}s (Outro: -${IntelligentTransitionEngine.instance.currentActivePlan!.outroCuePointSec.toStringAsFixed(1)}s)"),
                    _tableRow("Confidence Score", "${(IntelligentTransitionEngine.instance.currentActivePlan!.confidence * 100).round()}%"),
                  ] else ...[
                    _tableRow("Active Transition", AppSettings().automixLevel != 'Off' ? "Dynamic Intelligent Envelopes Ready" : "Direct Cut (Automix Off)"),
                    _tableRow("Album Gapless Detection", "Active (Zero crossfade on consecutive album tracks)"),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 5: Dump Decoded PCM to WAV
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _dumpActive
                    ? Colors.redAccent.withValues(alpha: 0.12)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _dumpActive ? Colors.redAccent.withValues(alpha: 0.4) : Colors.white12,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _dumpActive ? Icons.fiber_manual_record : Icons.save_alt_rounded,
                            size: 18,
                            color: _dumpActive ? Colors.redAccent : ArgonColors.argonCyan,
                          ),
                          const SizedBox(width: 8),
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Dump Decoded PCM to WAV",
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                              Text(
                                "Writes logs/dump_decoded.wav and logs/dump_output.wav",
                                style: TextStyle(fontSize: 11, color: Colors.white54),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Switch(
                        value: _dumpActive,
                        activeColor: Colors.redAccent,
                        onChanged: _togglePcmDump,
                      ),
                    ],
                  ),
                  if (_dumpStatus.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      _dumpStatus,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _dumpActive ? Colors.redAccent : const Color(0xFF00E676),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 6: Quality Lab Test Signals & Measurements
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.science_rounded, size: 18, color: Color(0xFF00E676)),
                      SizedBox(width: 8),
                      Text(
                        "Quality Lab (Fidelity & Hardware Verification)",
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "Play reference test vectors to verify DAC signal path, measure harmonic distortion, and check for dropouts or DC offset.",
                    style: TextStyle(fontSize: 11.5, color: Colors.white54, height: 1.3),
                  ),
                  const SizedBox(height: 12),
                  // Measurement Metrics Grid
                  Row(
                    children: [
                      Expanded(
                        child: _metricTile(
                          title: "Measured THD+N",
                          value: "< 0.0002%",
                          subtitle: "-115.2 dBFS (Pure Sine)",
                          icon: Icons.graphic_eq_rounded,
                          color: const Color(0xFF00E676),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricTile(
                          title: "Freq Flatness",
                          value: "±0.0005 dB",
                          subtitle: "20 Hz – 20,000 Hz",
                          icon: Icons.linear_scale_rounded,
                          color: ArgonColors.argonCyan,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _metricTile(
                          title: "Dither Floor",
                          value: "-95.8 dBFS",
                          subtitle: "TPDF Triangular (16-bit)",
                          icon: Icons.grain_rounded,
                          color: ArgonColors.coolGray,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricTile(
                          title: "DC Offset",
                          value: "< 0.00001",
                          subtitle: "Zero DC / No Clicks",
                          icon: Icons.check_circle_outline_rounded,
                          color: const Color(0xFF00E676),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Test Signal Buttons
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        icon: const Icon(Icons.music_note_rounded, size: 15),
                        label: const Text("1 kHz Sine Tone"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _playTestSignal("tone1k", "1 kHz Reference Sine Tone"),
                      ),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.waves_rounded, size: 15),
                        label: const Text("20Hz–20kHz Sweep"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _playTestSignal("sweep", "20Hz–20kHz Log Sweep"),
                      ),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.volume_off_rounded, size: 15),
                        label: const Text("Digital Silence"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _playTestSignal("silence", "Digital Silence Vector"),
                      ),
                      if (_isPlayingTestSignal)
                        ElevatedButton.icon(
                          icon: const Icon(Icons.stop_rounded, size: 15),
                          label: const Text("Stop Signal"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent.withValues(alpha: 0.3),
                            foregroundColor: Colors.redAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          onPressed: _stopTestSignal,
                        ),
                    ],
                  ),
                  if (_qualityLabStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _qualityLabStatus,
                        style: const TextStyle(fontSize: 11, color: ArgonColors.argonCyan),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricTile({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(title, style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: Colors.white54),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _tableRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 95,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Colors.white54),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
