import 'dart:io';
import '../../domain/models/lyrics_models.dart';
import '../../domain/lyrics/lrc_parser.dart';

class LocalLyricsFinder {
  /// Looks for a sidecar .lrc file in the same folder as the local audio file.
  static Future<LyricsData?> findSidecarLrc({
    required String trackId,
    required String localPath,
    int? durationMs,
  }) async {
    try {
      final file = File(localPath);
      if (!await file.exists()) return null;

      final dir = file.parent;
      final baseName = file.uri.pathSegments.last.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');

      // Check .lrc, .LRC, and baseName.lrc
      final candidateExtensions = ['.lrc', '.LRC'];
      for (final ext in candidateExtensions) {
        final lrcFile = File('${dir.path}${Platform.pathSeparator}$baseName$ext');
        if (await lrcFile.exists()) {
          final content = await lrcFile.readAsString();
          return LrcParser.parse(
            content,
            trackId: trackId,
            source: 'Local Sidecar (${lrcFile.uri.pathSegments.last})',
            totalTrackDurationMs: durationMs,
          );
        }
      }
    } catch (_) {
      // Ignored
    }
    return null;
  }
}
