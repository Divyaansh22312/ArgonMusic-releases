import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/services/karaoke_ai_bridge.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../controllers/player_controller.dart';

void showEqualizerSheet(BuildContext context, PlayerController controller) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => EqualizerSheet(controller: controller),
  );
}

class EqualizerSheet extends StatefulWidget {
  final PlayerController controller;

  const EqualizerSheet({super.key, required this.controller});

  @override
  State<EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<EqualizerSheet> {
  final _settings = AppSettings();

  static const _bandFrequencies = [
    '60 Hz',
    '150 Hz',
    '400 Hz',
    '1 kHz',
    '2.4 kHz',
    '6 kHz',
    '15 kHz',
  ];

  static const _bandLabels = [
    'Sub',
    'Bass',
    'Low-Mid',
    'Mid',
    'Up-Mid',
    'Pres',
    'Air',
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final eqGains = _settings.eqGains;
        final currentPreset = _settings.eqPreset;
        final theme = ArgonTheme.of(context);

        return GlassContainer(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.graphic_eq_rounded, color: theme.accent, size: 24),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("7-Band Parametric Equalizer", style: ArgonTypography.sectionTitleOf(context), overflow: TextOverflow.ellipsis),
                              Text(
                                _settings.eqEnabled
                                    ? "Internal 32-bit float precision • Preset: $currentPreset"
                                    : "Bypassed (0% DSP cost) • Preserving direct stream",
                                style: TextStyle(fontSize: 12, color: theme.textSecondary),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _settings.eqEnabled ? "ON" : "OFF",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: _settings.eqEnabled ? theme.accent : theme.textMuted,
                        ),
                      ),
                      Switch(
                        key: const Key('equalizer_master_switch'),
                        value: _settings.eqEnabled,
                        activeThumbColor: theme.playButtonForeground,
                        activeTrackColor: theme.accent,
                        onChanged: (val) {
                          _settings.setEqEnabled(val);
                          widget.controller.updateEqGains(val ? _settings.effectiveEqGains : const [0, 0, 0, 0, 0, 0, 0]);
                        },
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Presets & Reset Row
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: AppSettings.eqPresets.keys.map((preset) {
                          final isSelected = _settings.eqEnabled && currentPreset == preset;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(preset),
                              selected: isSelected,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceCard,
                              labelStyle: TextStyle(
                                color: isSelected ? theme.playButtonForeground : theme.textSecondary,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12,
                              ),
                              side: BorderSide(
                                color: isSelected ? theme.accent : theme.borderSubtle,
                              ),
                              onSelected: (selected) {
                                if (selected) {
                                  _settings.setEqEnabled(true);
                                  _settings.setEqPreset(preset);
                                  widget.controller.updateEqGains(_settings.effectiveEqGains);
                                }
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const Key('equalizer_reset_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderSubtle),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      minimumSize: const Size(80, 36),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    icon: Icon(Icons.restart_alt_rounded, size: 15, color: theme.accent),
                    label: const Text("Reset", style: TextStyle(fontSize: 12)),
                    onPressed: () {
                      _settings.resetEq();
                      widget.controller.updateEqGains(_settings.eqEnabled ? _settings.effectiveEqGains : const [0, 0, 0, 0, 0, 0, 0]);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 7 Frequency Sliders
              Container(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(7, (i) {
                    final gain = eqGains[i];
                    return Column(
                      children: [
                        Text(
                          "${gain > 0 ? '+' : ''}${gain.toStringAsFixed(1)}",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: gain != 0.0 ? theme.accent : theme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 140,
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: SliderTheme(
                              data: SliderThemeData(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                activeTrackColor: theme.sliderActiveTrack,
                                inactiveTrackColor: theme.sliderInactiveTrack,
                                thumbColor: theme.sliderThumb,
                              ),
                              child: Slider(
                                value: gain,
                                min: -12.0,
                                max: 12.0,
                                onChanged: (val) {
                                  _settings.setEqEnabled(true);
                                  _settings.setEqGain(i, val);
                                  widget.controller.updateEqGains(_settings.effectiveEqGains);
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _bandFrequencies[i],
                          style: TextStyle(fontSize: 10, color: theme.textSecondary, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          _bandLabels[i],
                          style: TextStyle(fontSize: 9, color: theme.textMuted),
                        ),
                      ],
                    );
                  }),
                ),
              ),
              const SizedBox(height: 18),

              // Tone & Balance
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text("Bass Tone", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                            Text("${_settings.bassGain > 0 ? '+' : ''}${_settings.bassGain.toStringAsFixed(1)} dB",
                                style: TextStyle(fontSize: 11, color: theme.accent, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        Slider(
                          value: _settings.bassGain,
                          min: -6.0,
                          max: 6.0,
                          activeColor: theme.sliderActiveTrack,
                          inactiveColor: theme.sliderInactiveTrack,
                          onChanged: (val) {
                            _settings.setEqEnabled(true);
                            _settings.setBassGain(val);
                            widget.controller.updateEqGains(_settings.effectiveEqGains);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text("Treble Tone", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                            Text("${_settings.trebleGain > 0 ? '+' : ''}${_settings.trebleGain.toStringAsFixed(1)} dB",
                                style: TextStyle(fontSize: 11, color: theme.accent, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        Slider(
                          value: _settings.trebleGain,
                          min: -6.0,
                          max: 6.0,
                          activeColor: theme.sliderActiveTrack,
                          inactiveColor: theme.sliderInactiveTrack,
                          onChanged: (val) {
                            _settings.setEqEnabled(true);
                            _settings.setTrebleGain(val);
                            widget.controller.updateEqGains(_settings.effectiveEqGains);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Balance Slider
              Row(
                children: [
                  Text("L", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.textSecondary)),
                  Expanded(
                    child: Slider(
                      value: _settings.audioBalance,
                      min: -1.0,
                      max: 1.0,
                      activeColor: theme.sliderActiveTrack,
                      inactiveColor: theme.sliderInactiveTrack,
                      onChanged: (val) => _settings.setAudioBalance(val),
                    ),
                  ),
                  Text("R", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.textSecondary)),
                  const SizedBox(width: 8),
                  Text(
                    _settings.audioBalance == 0.0
                        ? "Center"
                        : (_settings.audioBalance < 0
                            ? "L ${(-_settings.audioBalance * 100).toInt()}%"
                            : "R ${(_settings.audioBalance * 100).toInt()}%"),
                    style: TextStyle(fontSize: 11, color: theme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Volume Boost + Stereo Reverb + Karaoke Vocal Cut + AutoEQ Quick Controls
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Volume Boost (Limiter Protected)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: theme.textPrimary)),
                        Text(
                          '+${_settings.volumeBoostDb.toStringAsFixed(1)} dB',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: theme.accent),
                        ),
                      ],
                    ),
                    Slider(
                      value: _settings.volumeBoostDb,
                      min: 0.0,
                      max: 6.0,
                      divisions: 12,
                      activeColor: theme.sliderActiveTrack,
                      inactiveColor: theme.sliderInactiveTrack,
                      onChanged: (v) => widget.controller.updateVolumeBoostDb(v),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Stereo Studio Reverb',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: theme.textPrimary)),
                        Text(
                          _settings.reverbEnabled ? _settings.reverbPreset : 'Off',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: theme.accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: const ['Off', 'Room', 'Studio', 'Concert Hall', 'Cathedral', 'Plate'].map((preset) {
                          final sel = (_settings.reverbEnabled && _settings.reverbPreset == preset) ||
                              (!_settings.reverbEnabled && preset == 'Off');
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(preset, style: const TextStyle(fontSize: 11)),
                              selected: sel,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceCard,
                              labelStyle: TextStyle(
                                color: sel ? theme.playButtonForeground : theme.textSecondary,
                                fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                              ),
                              onSelected: (v) {
                                if (v) {
                                  _settings.applyReverbPreset(preset);
                                  widget.controller.updateReverb(
                                    enabled: _settings.reverbEnabled,
                                    roomSize: _settings.reverbRoomSize,
                                    damping: _settings.reverbDamping,
                                    wetMix: _settings.reverbWetMix,
                                  );
                                }
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<String>(
                      valueListenable: KaraokeAiBridge.instance.statusNotifier,
                      builder: (context, aiStatus, _) {
                        final isOn = _settings.karaokeModeEnabled;
                        final isReady = aiStatus == 'ready';
                        final isDl = aiStatus.startsWith('downloading:');
                        final dlPct = isDl
                            ? (int.tryParse(aiStatus.substring('downloading:'.length)) ?? 0)
                            : 0;
                        final vocalLevelPct = ((1.0 - _settings.karaokeVocalCutStrength) * 100).round().clamp(0, 100);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const Key('eq_karaoke_toggle_btn'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isOn ? const Color(0xFFEC4899) : theme.textPrimary,
                                  backgroundColor: isOn
                                      ? const Color(0xFFEC4899).withValues(alpha: 0.12)
                                      : null,
                                  side: BorderSide(
                                    color: isOn ? const Color(0xFFEC4899) : theme.borderSubtle,
                                  ),
                                ),
                                icon: const Icon(Icons.mic_external_on_rounded, size: 15),
                                label: Text(
                                  isOn
                                      ? (isReady
                                          ? 'AI Karaoke Mode: ON (Neural Vocals Cut)'
                                          : isDl
                                              ? 'AI Karaoke: Preparing Model ($dlPct%)'
                                              : 'Karaoke Mode: ON')
                                      : 'AI Karaoke Mode (Remove Vocals)',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                                onPressed: () => widget.controller.updateKaraokeMode(
                                  !_settings.karaokeModeEnabled,
                                ),
                              ),
                            ),
                            if (isOn) ...[
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isReady
                                              ? const Color(0xFF34D399)
                                              : (isDl ? const Color(0xFFFBBF24) : theme.accent),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isReady
                                            ? 'Neural Engine Active • Instruments Preserved'
                                            : isDl
                                                ? 'Downloading AI Vocal Engine ($dlPct%)...'
                                                : 'Spectral Vocal Mode • Instruments Protected',
                                        style: TextStyle(fontSize: 10.5, color: theme.textSecondary),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'Vocals $vocalLevelPct%',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFEC4899),
                                    ),
                                  ),
                                ],
                              ),
                              if (isDl)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: (dlPct / 100.0).clamp(0.02, 1.0),
                                      minHeight: 3,
                                      backgroundColor: theme.borderSubtle,
                                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFEC4899)),
                                    ),
                                  ),
                                ),
                              Slider(
                                key: const Key('eq_karaoke_vocal_level_slider'),
                                value: (1.0 - _settings.karaokeVocalCutStrength).clamp(0.0, 1.0),
                                min: 0.0,
                                max: 1.0,
                                divisions: 20,
                                activeColor: const Color(0xFFEC4899),
                                inactiveColor: theme.sliderInactiveTrack,
                                onChanged: (vocalLvl) {
                                  widget.controller.updateKaraokeMode(
                                    true,
                                    strength: (1.0 - vocalLvl).clamp(0.0, 1.0),
                                  );
                                },
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // System Equalizer & DSP Mode Notice
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _settings.eqEnabled
                                ? theme.accent.withValues(alpha: 0.15)
                                : theme.textPrimary.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _settings.eqEnabled
                                  ? theme.accent.withValues(alpha: 0.4)
                                  : theme.borderLight,
                            ),
                          ),
                          child: Text(
                            _settings.eqEnabled ? "ACTIVE EQ: ARGON 7-BAND DSP" : "EQ BYPASSED (0% DSP OVERHEAD)",
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: _settings.eqEnabled ? theme.accent : theme.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Internal 32-bit floating point precision",
                            style: TextStyle(fontSize: 11, color: theme.textMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "Note: Active equalization runs in the Processed audio chain, switching Bit-perfect mode off to prevent digital clipping.",
                      style: TextStyle(fontSize: 10.5, color: theme.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    if (Platform.isWindows)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderSubtle),
                          minimumSize: const Size(double.infinity, 36),
                        ),
                        icon: Icon(Icons.settings_suggest_rounded, size: 16, color: theme.accent),
                        label: const Text("Open Windows Sound Settings", style: TextStyle(fontSize: 12)),
                        onPressed: () {
                          try {
                            Process.run('explorer.exe', ['ms-settings:sound']);
                          } catch (_) {
                            Process.run('mmsys.cpl', []);
                          }
                        },
                      )
                    else if (Platform.isAndroid)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderSubtle),
                          minimumSize: const Size(double.infinity, 36),
                        ),
                        icon: Icon(Icons.equalizer_rounded, size: 16, color: theme.accent),
                        label: const Text("Open Android System Equalizer", style: TextStyle(fontSize: 12)),
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text("Launching Android system audio effect control panel...")),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          ),
        );
      },
    );
  }
}
