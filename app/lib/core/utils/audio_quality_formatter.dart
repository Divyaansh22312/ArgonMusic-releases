import '../../domain/models/music_models.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../../src/rust/signal_path.dart';

class AudioQualityFormatter {
  /// Formats the audio quality chip label.
  /// - Returns "-" when no track is loaded.
  /// - When a track is loaded/playing:
  ///   - Displays "Bit-perfect" (or "Bit-perfect ✓") if signal path is bit-perfect.
  ///   - Displays "Lossless ✓" (or "Lossless • FLAC") when the source is truly lossless
  ///     or upgraded via an active Lossless Module (e.g. data.kouzu.in / Monochrome).
  ///   - Displays real codec and bitrate (e.g. "OPUS 160k", "OPUS • 160k", "AAC 130k") for lossy streams.
  ///   - Displays "Standard Audio" if format probe is in progress and no metadata has resolved yet.
  ///   - Never returns "NONE" or "0k" while a track is playing.
  static String formatQualityLabel({
    required SignalPathInfo? sp,
    required Track? track,
    bool isCompact = false,
    bool useBulletSeparator = false,
  }) {
    if (track == null) return "-";

    if (sp?.isBitPerfect ?? false) {
      return useBulletSeparator ? "Bit-perfect" : (isCompact ? "Bit-perfect" : "Bit-perfect ✓");
    }

    final fromModule = LosslessModuleService.instance.isTrackUsingLosslessModule(track);
    final spLossless = sp?.isLossless ?? false;
    final isYouTubeCatalog =
        track.sourceProviderId == 'youtube_music' || track.sourceProviderId == 'youtube';
    final isLossless = spLossless || fromModule || (track.isLossless && !isYouTubeCatalog);
    if (isLossless) {
      if (useBulletSeparator) {
        final codec = (sp != null && sp.sourceCodec.isNotEmpty && sp.sourceCodec.toLowerCase() != 'none')
            ? sp.sourceCodec.toUpperCase()
            : ((track.codec != null && track.codec!.isNotEmpty && track.codec!.toLowerCase() != 'none')
                ? track.codec!.toUpperCase()
                : "FLAC");
        return "Lossless • $codec";
      }
      return isCompact ? "Lossless" : "Lossless ✓";
    }

    final String? engineCodec = (sp != null && sp.sourceCodec.isNotEmpty && sp.sourceCodec.toLowerCase() != 'none')
        ? sp.sourceCodec.toUpperCase()
        : null;
    final int? engineBitrate = (sp != null && sp.sourceBitrateKbps > 0)
        ? sp.sourceBitrateKbps
        : null;

    final String? trackCodec = (track.codec != null && track.codec!.isNotEmpty && track.codec!.toLowerCase() != 'none')
        ? track.codec!.toUpperCase()
        : null;
    final int? trackBitrate = (track.bitrateKbps != null && track.bitrateKbps! > 0)
        ? track.bitrateKbps
        : null;

    // If neither engine signal path nor track metadata has resolved yet, show Standard Audio
    if (engineCodec == null && engineBitrate == null && trackCodec == null && trackBitrate == null) {
      return isCompact ? "Standard" : "Standard Audio";
    }

    final codec = engineCodec ?? trackCodec ?? "OPUS";
    final bitrate = engineBitrate ?? trackBitrate ?? 160;

    if (bitrate >= 320) {
      return "Ultra • ${bitrate}k";
    }

    final sep = useBulletSeparator ? " • " : " ";
    return "$codec$sep${bitrate}k";
  }
}
