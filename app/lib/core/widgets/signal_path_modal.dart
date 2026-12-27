import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import '../theme/argon_colors.dart';
import '../theme/argon_theme.dart';
import '../theme/argon_typography.dart';
import '../../domain/models/music_models.dart';
import '../../domain/models/quality_tier.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../../src/rust/signal_path.dart';
import '../../presentation/controllers/player_controller.dart';
import '../../presentation/widgets/settings/custom_addon_dialogs.dart';

void showSignalPathModal(
  BuildContext context,
  SignalPathInfo? sp, {
  PlayerController? controller,
  Track? currentTrack,
}) {
  final reduceTransparency = AppSettings().reduceTransparency;

  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) {
      final listenable = controller != null
          ? Listenable.merge([controller, AppSettings(), LosslessModuleService.instance])
          : Listenable.merge([AppSettings(), LosslessModuleService.instance]);

      return ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          final theme = ArgonTheme.of(context);
          final liveSp = controller?.currentSignalPath ?? sp;
          final liveTrack = controller?.currentTrack ?? currentTrack;
          final resolvedAddon = LosslessModuleService.instance.resolvedModuleNameForTrack(liveTrack);
          final info = liveSp ??
              const SignalPathInfo(
                sourceTitle: "Direct Audio Stream",
                sourceFormat: "FLAC",
                sourceCodec: "FLAC",
                sourceContainer: "FLAC",
                sourceSampleRate: 48000,
                sourceBitDepth: 24,
                sourceChannels: 2,
                sourceBitrateKbps: 1536,
                isLossless: true,
                decoderName: "Symphonia v0.5 (FLAC decoder)",
                processingStages: ["Bit-perfect direct stream (all DSP bypassed)"],
                outputDevice: "Default Audio Device",
                outputSampleRate: 48000,
                outputBitDepth: 24,
                isBitPerfect: true,
                isExclusiveMode: true,
                statusNote: "Direct hardware link active (Bit-perfect)",
              );

          final isBitPerfect = info.isBitPerfect;
          final statusColor = isBitPerfect ? const Color(0xFF00E676) : const Color(0xFFFFB74D);
          final sourceSubtitle = (resolvedAddon != null && info.isLossless)
              ? "Lossless Addon · $resolvedAddon"
              : (info.sourceTitle.isNotEmpty ? info.sourceTitle : "Audio Track");

          final sheetContent = Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
              maxWidth: 620,
            ),
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.fromLTRB(26, 16, 26, 26),
            decoration: BoxDecoration(
              color: theme.isLight
                  ? ArgonColors.lightSurfaceElevated
                  : (reduceTransparency ? ArgonColors.surfaceCard : const Color(0xFA0E0D17)),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border.all(color: theme.borderLight, width: 1),
              boxShadow: [
                BoxShadow(
                  color: theme.glassShadowColor,
                  blurRadius: 40,
                  offset: const Offset(0, -10),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: theme.isLight ? Colors.black26 : Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.graphic_eq_rounded, color: theme.accent, size: 22),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                "Audio Signal Path",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                  color: theme.textPrimary,
                                  fontFamily: ArgonTypography.fontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: statusColor,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isBitPerfect ? Icons.verified_rounded : Icons.tune_rounded,
                              size: 13,
                              color: statusColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isBitPerfect ? "Bit-perfect ✓" : "Processed",
                              style: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.isLight
                          ? (isBitPerfect ? const Color(0x1F00C853) : const Color(0x24FFA000))
                          : Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: theme.isLight
                            ? (isBitPerfect ? const Color(0x4000C853) : const Color(0x40FFA000))
                            : Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Text(
                      _formatStatusNote(info),
                      style: TextStyle(
                        color: theme.isLight
                            ? (isBitPerfect ? const Color(0xFF1B5E20) : const Color(0xFFB26A00))
                            : (isBitPerfect ? const Color(0xFFB9F6CA) : const Color(0xFFFFE082)),
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ),
                  Divider(color: theme.dividerColor, height: 28),

                  // Step 1: Source
                  _buildStep(
                    theme: theme,
                    icon: Icons.music_note_rounded,
                    title: "1. Source Stream",
                    subtitle: sourceSubtitle,
                    detailWidget: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.badgeBackground,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: theme.badgeBorder),
                          ),
                          child: Text(
                            _getSourceType(info, resolvedAddon: resolvedAddon).toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: theme.badgeText,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: info.isLossless
                                ? const Color(0xFF00E676).withValues(alpha: 0.2)
                                : (theme.isLight ? Colors.black12 : Colors.white12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            info.isLossless ? "LOSSLESS" : "STANDARD AUDIO",
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: info.isLossless
                                  ? (theme.isLight ? const Color(0xFF1B5E20) : const Color(0xFF00E676))
                                  : theme.textSecondary,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Text(
                          info.sourceBitrateKbps > 0 ? "${info.sourceBitrateKbps} kbps" : "VBR",
                          style: TextStyle(fontSize: 12, color: theme.textSecondary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    extraInfo: "${info.sourceCodec} (${info.sourceContainer}) • ${info.sourceSampleRate} Hz • ${info.sourceBitDepth}-bit • ${info.sourceChannels == 2 ? 'Stereo' : '${info.sourceChannels} ch'}",
                    color: theme.accent,
                  ),
                  _buildConnector(theme),

                  // Step 2: Decoder
                  _buildStep(
                    theme: theme,
                    icon: Icons.memory_rounded,
                    title: "2. Decoder Engine",
                    subtitle: info.decoderName,
                    detailWidget: Text(
                      info.isLossless
                          ? "Bit-exact PCM"
                          : (info.outputBitDepth == 16 ? "16-bit PCM" : "32-bit Float"),
                      style: TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                    extraInfo: info.outputBitDepth == 16
                        ? "Symphonia native Rust decoder → 16-bit TPDF dithered PCM"
                        : "Symphonia native Rust decoder with 32-bit float precision",
                    color: theme.isLight ? const Color(0xFF0288D1) : ArgonColors.argonCyanLight,
                  ),
                  _buildConnector(theme),

                  // Step 3: Processing Stages
                  _buildProcessingSection(info, theme),
                  _buildConnector(theme),

                  // Step 4: Output Hardware
                  _buildStep(
                    theme: theme,
                    icon: Icons.speaker_rounded,
                    title: "4. Output Hardware",
                    subtitle: info.outputDevice,
                    detailWidget: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: info.isExclusiveMode
                            ? const Color(0xFF00E676).withValues(alpha: 0.15)
                            : (theme.isLight ? Colors.black12 : Colors.white10),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: info.isExclusiveMode
                              ? const Color(0xFF00E676).withValues(alpha: 0.5)
                              : theme.borderLight,
                        ),
                      ),
                      child: Text(
                        _formatOutputBackend(info),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: info.isExclusiveMode
                              ? (theme.isLight ? const Color(0xFF1B5E20) : const Color(0xFF00E676))
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                    extraInfo: Platform.isAndroid && !info.isBitPerfect
                        ? "${info.outputSampleRate > 0 ? info.outputSampleRate : 48000} Hz • ${info.outputBitDepth == 16 ? '16-bit PCM' : '32-bit Float'} via Android Media AudioTrack"
                        : "${info.outputSampleRate} Hz • ${info.outputBitDepth == 16 ? '16-bit PCM' : (info.outputBitDepth == 24 ? '24-bit PCM' : '32-bit Float')} output stream",
                    color: theme.isLight ? const Color(0xFF7B1FA2) : ArgonColors.argonPink,
                  ),
                  const SizedBox(height: 16),
                  if (controller != null) ...[
                    _buildQuickQualitySwitcher(context, theme, controller),
                    const SizedBox(height: 12),
                  ],
                  if (!info.isLossless) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.textPrimary.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.high_quality_rounded, size: 18, color: theme.accent),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  "For true Lossless FLAC, select Lossless above and play local FLAC/WAV/ALAC files, Internet Archive Open FLAC, or add any Lossless JSON / OpenSubsonic FLAC addon.",
                                  style: TextStyle(fontSize: 11.5, color: theme.textSecondary, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              icon: Icon(Icons.add_circle_outline_rounded, size: 15, color: theme.accent),
                              label: Text(
                                "Add Custom Lossless Addon",
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.accent),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () {
                                showDialog<void>(
                                  context: context,
                                  builder: (_) => AddCustomAddonDialog(
                                    onSaved: () {
                                      AppSettings().setWiFiQuality(AudioQualityTier.lossless);
                                      AppSettings().setCellularQuality(AudioQualityTier.lossless);
                                      AppSettings().setLosslessModulesEnabled(true);
                                      AppSettings().saveToFile();
                                      controller?.reloadCurrentTrackForQualityChange();
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          );

          if (reduceTransparency || !AppSettings().elementBlurEnabled) {
            return Center(child: sheetContent);
          }

          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Center(child: sheetContent),
          );
        },
      );
    },
  );
}

Widget _buildQuickQualitySwitcher(
  BuildContext context,
  ArgonThemeData theme,
  PlayerController controller,
) {
  final settings = AppSettings();
  final active = settings.wiFiQuality;
  const tiers = [
    (AudioQualityTier.lossless, 'Lossless FLAC'),
    (AudioQualityTier.ultra, 'Ultra 320k'),
    (AudioQualityTier.high, 'High'),
    (AudioQualityTier.medium, 'Medium'),
    (AudioQualityTier.low, 'Low'),
  ];

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: theme.textPrimary.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: theme.borderSubtle),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Streaming Quality Target",
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (tier, label) in tiers)
              ChoiceChip(
                label: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: active == tier ? FontWeight.w700 : FontWeight.w500,
                    color: active == tier
                        ? (tier == AudioQualityTier.lossless
                            ? (theme.isLight ? const Color(0xFF1B5E20) : const Color(0xFF00E676))
                            : theme.accent)
                        : theme.textSecondary,
                  ),
                ),
                selected: active == tier,
                visualDensity: VisualDensity.compact,
                selectedColor: (tier == AudioQualityTier.lossless
                        ? const Color(0xFF00E676)
                        : theme.accent)
                    .withValues(alpha: 0.16),
                backgroundColor: Colors.transparent,
                side: BorderSide(
                  color: active == tier
                      ? (tier == AudioQualityTier.lossless
                          ? const Color(0xFF00E676)
                          : theme.accent)
                      : theme.borderSubtle,
                ),
                onSelected: (_) {
                  if (settings.wiFiQuality == tier && settings.cellularQuality == tier) return;
                  settings.setWiFiQuality(tier);
                  settings.setCellularQuality(tier);
                  if (tier == AudioQualityTier.lossless) {
                    settings.setLosslessModulesEnabled(true);
                  }
                  settings.saveToFile();
                  controller.reloadCurrentTrackForQualityChange();
                },
              ),
          ],
        ),
      ],
    ),
  );
}

Widget _buildProcessingSection(SignalPathInfo info, ArgonThemeData theme) {
  final isBitPerfect = info.isBitPerfect;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: (isBitPerfect ? const Color(0xFF00E676) : theme.accent).withValues(alpha: 0.15),
          shape: BoxShape.circle,
          border: Border.all(
            color: (isBitPerfect ? const Color(0xFF00E676) : theme.accent).withValues(alpha: 0.4),
            width: 1,
          ),
        ),
        child: Icon(
          isBitPerfect ? Icons.lock_outline_rounded : Icons.tune_rounded,
          color: isBitPerfect ? const Color(0xFF00E676) : theme.accent,
          size: 20,
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "3. Processing Stages",
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
                Text(
                  isBitPerfect ? "Pure Bitstream" : "Active DSP",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isBitPerfect ? (theme.isLight ? const Color(0xFF1B5E20) : const Color(0xFF00E676)) : theme.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (isBitPerfect)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.isLight
                      ? const Color(0x1A00C853)
                      : const Color(0xFF00E676).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF00E676).withValues(alpha: 0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline, color: Color(0xFF00E676), size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Bit-perfect direct stream (all DSP bypassed: 0 dB gain, no EQ, no resampler, no dither)",
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.isLight ? const Color(0xFF1B5E20) : const Color(0xFFB9F6CA),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: info.processingStages.map((stage) {
                      final isBypassed = stage.toLowerCase().contains("bypassed");
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isBypassed
                              ? (theme.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05))
                              : (theme.isLight ? const Color(0x1FC9A24B) : ArgonColors.argonViolet.withValues(alpha: 0.16)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isBypassed
                                ? theme.borderSubtle
                                : (theme.isLight ? const Color(0x4DC9A24B) : ArgonColors.argonViolet.withValues(alpha: 0.4)),
                          ),
                        ),
                        child: Text(
                          stage,
                          style: TextStyle(
                            fontSize: 11,
                            color: isBypassed ? theme.textMuted : theme.textPrimary,
                            fontWeight: isBypassed ? FontWeight.normal : FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
          ],
        ),
      ),
    ],
  );
}

Widget _buildStep({
  required ArgonThemeData theme,
  required IconData icon,
  required String title,
  required String subtitle,
  required Widget detailWidget,
  required String extraInfo,
  required Color color,
}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
                detailWidget,
              ],
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: theme.textPrimary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              extraInfo,
              style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
            ),
          ],
        ),
      ),
    ],
  );
}

Widget _buildConnector(ArgonThemeData theme) {
  return Container(
    margin: const EdgeInsets.only(left: 19),
    height: 18,
    width: 2,
    color: theme.dividerColor,
  );
}

String _formatOutputBackend(SignalPathInfo info) {
  if (Platform.isAndroid) {
    if (info.isExclusiveMode && info.isBitPerfect) {
      return "USB DAC Bit-Perfect AudioTrack";
    }
    return "Android Media AudioTrack (${info.outputBitDepth == 16 ? '16-bit PCM' : '32-bit Float'})";
  } else if (Platform.isWindows) {
    return info.isExclusiveMode
        ? "WASAPI Exclusive"
        : "WASAPI Shared (${info.outputBitDepth == 16 ? '16-bit PCM' : '32-bit Float'})";
  } else if (Platform.isMacOS || Platform.isIOS) {
    return info.isExclusiveMode ? "CoreAudio Exclusive" : "CoreAudio Shared";
  } else if (Platform.isLinux) {
    return info.isExclusiveMode ? "ALSA Direct" : "PulseAudio / PipeWire";
  }
  return info.isExclusiveMode ? "Direct Hardware" : "Shared System Mixer";
}

String _formatStatusNote(SignalPathInfo info) {
  if (info.statusNote.trim().isNotEmpty) {
    return info.statusNote;
  }
  if (Platform.isAndroid && !info.isBitPerfect) {
    return "Android Media AudioTrack (${info.outputSampleRate > 0 ? info.outputSampleRate : 48000} Hz • ${info.outputBitDepth == 16 ? '16-bit PCM' : '32-bit Float'}).";
  }
  return info.statusNote;
}

String _getSourceType(SignalPathInfo info, {String? resolvedAddon}) {
  if (resolvedAddon != null && info.isLossless) {
    return 'Lossless Addon';
  }
  final title = info.sourceTitle.toLowerCase();
  if (title.contains('subsonic') || title.contains('navidrome')) {
    return 'Server';
  }
  if (title == 'online stream' || title.startsWith('http://') || title.startsWith('https://')) {
    return 'Streaming';
  }
  return 'Local';
}

