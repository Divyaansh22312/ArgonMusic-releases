import 'package:flutter/material.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../../src/rust/signal_path.dart';
import '../theme/argon_theme.dart';

class LosslessIndicatorState {
  final bool isLossless;
  final bool isFromLosslessModule;
  final bool isBitPerfect;
  final String codec;
  final int sampleRate;
  final int bitDepth;
  final String? moduleName;

  const LosslessIndicatorState({
    required this.isLossless,
    required this.isFromLosslessModule,
    required this.isBitPerfect,
    required this.codec,
    required this.sampleRate,
    required this.bitDepth,
    this.moduleName,
  });

  String get formatSpec {
    final khz = sampleRate > 0 ? (sampleRate / 1000).toStringAsFixed(sampleRate % 1000 == 0 ? 0 : 1) : '';
    final bits = bitDepth > 0 ? '$bitDepth-bit' : '';
    if (bits.isNotEmpty && khz.isNotEmpty) return '$bits/$khz kHz';
    if (khz.isNotEmpty) return '$khz kHz';
    return bits;
  }

  String get label => 'Lossless · $codec';

  String get detailedLabel {
    final parts = <String>['Lossless', codec];
    if (formatSpec.isNotEmpty) parts.add(formatSpec);
    if (moduleName != null && moduleName!.isNotEmpty) {
      parts.add(moduleName!.split(' (').first);
    }
    return parts.join(' · ');
  }

  static LosslessIndicatorState resolve({
    required Track? track,
    SignalPathInfo? signalPath,
  }) {
    if (track == null) {
      return const LosslessIndicatorState(
        isLossless: false,
        isFromLosslessModule: false,
        isBitPerfect: false,
        codec: '',
        sampleRate: 0,
        bitDepth: 0,
      );
    }
    final moduleService = LosslessModuleService.instance;
    final fromModule = moduleService.isTrackUsingLosslessModule(track);
    final modName = moduleService.resolvedModuleNameForTrack(track);
    final spLossless = signalPath?.isLossless ?? false;
    final isYouTubeCatalog =
        track.sourceProviderId == 'youtube_music' || track.sourceProviderId == 'youtube';
    final isLossless = spLossless || fromModule || (track.isLossless && !isYouTubeCatalog);

    final rawCodec = (signalPath != null &&
            signalPath.sourceCodec.isNotEmpty &&
            signalPath.sourceCodec.toLowerCase() != 'none')
        ? signalPath.sourceCodec.toUpperCase()
        : ((track.codec != null &&
                track.codec!.isNotEmpty &&
                track.codec!.toLowerCase() != 'none')
            ? track.codec!.toUpperCase()
            : 'FLAC');

    final sr = (signalPath != null && signalPath.sourceSampleRate > 0)
        ? signalPath.sourceSampleRate
        : (track.sampleRate ?? 44100);
    final bd = (signalPath != null && signalPath.sourceBitDepth > 0)
        ? signalPath.sourceBitDepth
        : (track.bitDepth ?? 16);

    return LosslessIndicatorState(
      isLossless: isLossless,
      isFromLosslessModule: fromModule,
      isBitPerfect: signalPath?.isBitPerfect ?? false,
      codec: rawCodec,
      sampleRate: sr,
      bitDepth: bd,
      moduleName: modName,
    );
  }
}

/// Sleek badge displayed on Now Playing screens when playback is Lossless
/// (especially when resolved via Muzo Data / Monochrome / Open FLAC modules).
class LosslessBadge extends StatelessWidget {
  final Track? track;
  final SignalPathInfo? signalPath;
  final VoidCallback? onTap;
  final bool compact;
  final bool darkSurface;
  final EdgeInsetsGeometry margin;

  const LosslessBadge({
    super.key,
    required this.track,
    this.signalPath,
    this.onTap,
    this.compact = false,
    this.darkSurface = false,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final t = ArgonTheme.of(context);
    return ListenableBuilder(
      listenable: LosslessModuleService.instance,
      builder: (context, _) {
        final state = LosslessIndicatorState.resolve(
          track: track,
          signalPath: signalPath,
        );
        if (!state.isLossless) return const SizedBox.shrink();

        final fg = darkSurface ? Colors.white : t.accent;
        final bg = darkSurface
            ? Colors.white.withValues(alpha: 0.14)
            : t.accent.withValues(alpha: 0.14);
        final border = darkSurface
            ? Colors.white.withValues(alpha: 0.28)
            : t.accent.withValues(alpha: 0.35);

        return Padding(
          padding: margin,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 10,
                vertical: compact ? 3 : 4,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: border, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.graphic_eq_rounded, size: compact ? 12 : 14, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      compact ? state.label : state.detailedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: compact ? 10.5 : 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
