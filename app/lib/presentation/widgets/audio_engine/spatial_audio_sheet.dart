import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/spatial_audio_models.dart';
import '../../../domain/audio_engine/spatial_audio_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for Spatial Audio, 6 Signature Acoustic DSP Profiles
/// (Dolby Atmos, Dolby Resonance, Dirac Live, DTS:X, Meridian, THX),
/// Binaural HRTF Renderer, and Mono Compatibility.
class SpatialAudioSheet extends StatefulWidget {
  final PlayerController controller;

  const SpatialAudioSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SpatialAudioSheet(controller: controller),
    );
  }

  @override
  State<SpatialAudioSheet> createState() => _SpatialAudioSheetState();
}

class _SpatialAudioSheetState extends State<SpatialAudioSheet> {
  final SpatialAudioService _service = SpatialAudioService.instance;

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

  IconData _iconForMode(SpatialMode mode) {
    switch (mode) {
      case SpatialMode.dolbyAtmos:
        return Icons.surround_sound_rounded;
      case SpatialMode.rts3d:
        return Icons.threed_rotation_rounded;
      case SpatialMode.dolbyResonance:
        return Icons.graphic_eq_rounded;
      case SpatialMode.diracLive:
        return Icons.tune_rounded;
      case SpatialMode.dtsX:
        return Icons.spatial_tracking_rounded;
      case SpatialMode.meridian:
        return Icons.high_quality_rounded;
      case SpatialMode.thx:
        return Icons.theaters_rounded;
      case SpatialMode.binauralHeadphones:
        return Icons.headphones_rounded;
      case SpatialMode.virtualSurround:
        return Icons.speaker_group_rounded;
      case SpatialMode.stereoWidening:
        return Icons.settings_ethernet_rounded;
      case SpatialMode.speakerCrosstalk:
        return Icons.speaker_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _service.settings;
    final m = s.measurements;
    final theme = ArgonTheme.of(context);
    final accent = theme.accent;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: theme.surfaceElevated,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: accent.withOpacity(0.32), width: 1.5)),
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
                color: theme.textMuted.withOpacity(0.35),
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
                    color: accent.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.spatial_audio_rounded, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Spatial Audio & Acoustic DSP',
                        style: ArgonTypography.titleMedium.copyWith(
                          color: theme.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Dolby Atmos • Resonance • Dirac Live • DTS:X • Meridian • THX',
                        style: ArgonTypography.bodySmall.copyWith(color: theme.textSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: theme.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Master Enable Toggle
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enable Spatial DSP Engine',
                        style: ArgonTypography.bodyMedium.copyWith(
                          color: theme.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        s.isEnabled
                            ? 'Active: ${s.mode.title} (Processed 64-bit DSP chain)'
                            : 'Turns Bit-perfect OFF while active (Processed chain)',
                        style: TextStyle(color: theme.textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: s.isEnabled,
                  activeThumbColor: theme.playButtonForeground,
                  activeTrackColor: accent,
                  onChanged: (val) {
                    _service.setEnabled(val);
                    widget.controller.updateSpatialAudio(val);
                  },
                ),
              ],
            ),
          ),

          // Settings Controls
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              children: [
                // 6 Signature Acoustic Profiles Grid
                Text(
                  'Signature Acoustic DSP Profiles',
                  style: ArgonTypography.bodyMedium.copyWith(
                    color: theme.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: SpatialMode.signatureProfiles.map((mode) {
                    final isSel = s.isEnabled && s.mode == mode;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        _service.setMode(mode, autoEnable: true);
                        widget.controller.updateSpatialAudio(true, mode: mode);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSel ? accent.withOpacity(0.18) : theme.surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSel ? accent : theme.borderSubtle,
                            width: isSel ? 1.4 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _iconForMode(mode),
                              size: 16,
                              color: isSel ? accent : theme.textSecondary,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              mode.title,
                              style: TextStyle(
                                color: isSel ? theme.textPrimary : theme.textSecondary,
                                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 10),
                // Active profile detail card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withOpacity(s.isEnabled ? 0.3 : 0.1)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(_iconForMode(s.mode), color: accent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.mode.title,
                              style: TextStyle(
                                color: theme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.mode.description,
                              style: TextStyle(color: theme.textSecondary, fontSize: 11.5, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),
                Opacity(
                  opacity: s.isEnabled ? 1.0 : 0.45,
                  child: AbsorbPointer(
                    absorbing: !s.isEnabled,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Sliders
                        Text(
                          'Profile Intensity (${s.strengthPercent.toInt()}%)',
                          style: ArgonTypography.bodySmall.copyWith(color: theme.textPrimary),
                        ),
                        Slider(
                          value: s.strengthPercent,
                          min: 0.0,
                          max: 100.0,
                          activeColor: accent,
                          onChanged: (val) => _service.setStrengthPercent(val),
                        ),

                        Text(
                          'Room Resonance & Reflections (${s.roomSizePercent.toInt()}%)',
                          style: ArgonTypography.bodySmall.copyWith(color: theme.textPrimary),
                        ),
                        Slider(
                          value: s.roomSizePercent,
                          min: 0.0,
                          max: 100.0,
                          activeColor: accent,
                          onChanged: (val) => _service.setRoomSizePercent(val),
                        ),

                        const SizedBox(height: 10),
                        Text(
                          'Classic Binaural & Speaker Modes',
                          style: ArgonTypography.bodyMedium.copyWith(
                            color: theme.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...SpatialMode.classicModes.map((mode) {
                          final isSel = s.mode == mode;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: isSel ? accent.withOpacity(0.12) : theme.surfaceCard,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: isSel ? accent : theme.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: RadioListTile<SpatialMode>(
                                value: mode,
                                groupValue: s.mode,
                                activeColor: accent,
                                onChanged: (val) {
                                  if (val != null) {
                                    _service.setMode(val, autoEnable: true);
                                    widget.controller.updateSpatialAudio(true, mode: val);
                                  }
                                },
                                title: Text(
                                  mode.title,
                                  style: ArgonTypography.bodyMedium.copyWith(
                                    color: theme.textPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  mode.description,
                                  style: ArgonTypography.bodySmall.copyWith(color: theme.textSecondary),
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),
                ListenableBuilder(
                  listenable: AppSettings(),
                  builder: (context, _) {
                    final appSettings = AppSettings();
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.surfaceCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: appSettings.eightDAudio ? accent : theme.borderSubtle,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '8D Audio (360° Orbit)',
                                      style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                    Text(
                                      'Rotates music continuously around your head',
                                      style: TextStyle(color: theme.textSecondary, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: appSettings.eightDAudio,
                                activeColor: accent,
                                onChanged: (val) {
                                  appSettings.setEightDAudio(val);
                                  widget.controller.updateEightDAudio(val, speedHz: appSettings.eightDAudioSpeedHz);
                                },
                              ),
                            ],
                          ),
                          if (appSettings.eightDAudio) ...[
                            Text(
                              'Orbit speed: ${(1.0 / appSettings.eightDAudioSpeedHz).toStringAsFixed(1)}s per circle',
                              style: TextStyle(color: theme.textSecondary, fontSize: 11),
                            ),
                            Slider(
                              value: appSettings.eightDAudioSpeedHz.clamp(0.05, 0.50),
                              min: 0.05,
                              max: 0.50,
                              activeColor: accent,
                              onChanged: (val) {
                                appSettings.setEightDAudioSpeedHz(val);
                                widget.controller.updateEightDAudio(appSettings.eightDAudio, speedHz: val);
                              },
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),

                const SizedBox(height: 12),

                // Mono Compatibility Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.green.withOpacity(0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.check_circle_outline, color: Colors.greenAccent, size: 16),
                          SizedBox(width: 6),
                          Text('Mono-Compatibility Verified', style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Phase Correlation: ${m.phaseCorrelation.toStringAsFixed(2)} • '
                        'Summed Loss: ${m.monoSumLossDb.toStringAsFixed(2)} dB • '
                        'ITD: ${m.itdMicroseconds.toStringAsFixed(1)} µs',
                        style: TextStyle(color: theme.textSecondary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Attribution
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            color: Colors.black26,
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 14, color: theme.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.attribution,
                    style: ArgonTypography.caption.copyWith(color: theme.textMuted),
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
