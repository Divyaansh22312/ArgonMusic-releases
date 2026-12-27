import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

/// Decodes raw bytes from CUE sheets, LRC files, and legacy ID3/tag metadata
/// supporting UTF-8, UTF-16 LE/BE, Windows-1252 (Latin-1 extended), and Windows-1251 (Cyrillic)
/// without throwing [FormatException].
class LegacyTextDecoder {
  LegacyTextDecoder._();

  // Windows-1252 mapping for 0x80..0x9F
  static const List<int> _cp1252Table = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
  ];

  // Windows-1251 (Cyrillic) mapping for 0x80..0xFF
  static const List<int> _cp1251High = [
    0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021,
    0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
    0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x0098, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
    0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
    0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
    0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
    0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
  ];

  static String decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    // 1. UTF-8 BOM
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    // 2. UTF-16 LE BOM
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: true);
    }
    // 3. UTF-16 BE BOM
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: false);
    }
    // 4. Strict UTF-8 first
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } catch (_) {}

    // 5. Heuristic: Cyrillic CP1251 has high density of bytes in 0xC0..0xFF (especially 0xE0..0xFF)
    int highBytes = 0;
    int cyrillicLower = 0;
    for (final b in bytes) {
      if (b >= 0x80) {
        highBytes++;
        if (b >= 0xC0) cyrillicLower++;
      }
    }
    if (highBytes >= 4 && cyrillicLower / highBytes > 0.78) {
      return decodeCp1251(bytes);
    }

    // 6. Default legacy fallback: Windows-1252 (superset of ISO-8859-1)
    return decodeCp1252(bytes);
  }

  static String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
    final codeUnits = <int>[];
    for (int i = 0; i + 1 < bytes.length; i += 2) {
      final cu = littleEndian
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      codeUnits.add(cu);
    }
    return String.fromCharCodes(codeUnits);
  }

  static String decodeCp1252(Uint8List bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      if (b < 0x80) {
        sb.writeCharCode(b);
      } else if (b <= 0x9F) {
        sb.writeCharCode(_cp1252Table[b - 0x80]);
      } else {
        sb.writeCharCode(b);
      }
    }
    return sb.toString();
  }

  static String decodeCp1251(Uint8List bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      if (b < 0x80) {
        sb.writeCharCode(b);
      } else if (b < 0xC0) {
        sb.writeCharCode(_cp1251High[b - 0x80]);
      } else {
        // 0xC0..0xFF maps linearly to U+0410..U+044F (А..я)
        sb.writeCharCode(0x0410 + (b - 0xC0));
      }
    }
    return sb.toString();
  }
}

class CueTrackEntry {
  final int trackNumber;
  final String title;
  final String performer;
  final String albumTitle;
  final String audioFilePath;
  final int startMs;
  final int? endMs;
  final String? genre;
  final String? date;

  const CueTrackEntry({
    required this.trackNumber,
    required this.title,
    required this.performer,
    required this.albumTitle,
    required this.audioFilePath,
    required this.startMs,
    this.endMs,
    this.genre,
    this.date,
  });

  int get durationMs => (endMs != null && endMs! > startMs) ? (endMs! - startMs) : 0;
}

class CueSheet {
  final String albumTitle;
  final String albumPerformer;
  final String? genre;
  final String? date;
  final List<CueTrackEntry> tracks;

  const CueSheet({
    required this.albumTitle,
    required this.albumPerformer,
    this.genre,
    this.date,
    required this.tracks,
  });
}

/// Parses standard Audio CUE sheets (including multi-FILE sheets, REM metadata,
/// quoted/unquoted paths, and legacy Windows-1252 / CP1251 / UTF-16 encodings).
class CueSheetParser {
  CueSheetParser._();

  /// Converts CUE timecode `MM:SS:FF` (75 CD frames per second) to milliseconds.
  static int? parseTimecodeMs(String tc) {
    final parts = tc.trim().split(':');
    if (parts.length != 3) return null;
    final mins = int.tryParse(parts[0]);
    final secs = int.tryParse(parts[1]);
    final frames = int.tryParse(parts[2]);
    if (mins == null || secs == null || frames == null) return null;
    return (mins * 60 + secs) * 1000 + ((frames * 1000) / 75.0).round();
  }

  static String _unquote(String raw) {
    final t = raw.trim();
    if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'")))) {
      return t.substring(1, t.length - 1).trim();
    }
    return t;
  }

  static Future<CueSheet?> parseFile(File cueFile) async {
    try {
      final bytes = await cueFile.readAsBytes();
      final text = LegacyTextDecoder.decodeBytes(bytes);
      return parse(text, baseDir: cueFile.parent.path);
    } catch (_) {
      return null;
    }
  }

  static CueSheet parse(String content, {required String baseDir}) {
    String albumTitle = '';
    String albumPerformer = '';
    String? genre;
    String? date;
    String? currentFile;

    final rawTracks = <Map<String, dynamic>>[];
    Map<String, dynamic>? activeTrack;

    final lines = const LineSplitter().convert(content);
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final upper = line.toUpperCase();

      if (upper.startsWith('REM ')) {
        final rest = line.substring(4).trim();
        final restUpper = rest.toUpperCase();
        if (restUpper.startsWith('GENRE ')) {
          genre ??= _unquote(rest.substring(6));
        } else if (restUpper.startsWith('DATE ')) {
          date ??= _unquote(rest.substring(5));
        }
        continue;
      }

      if (upper.startsWith('FILE ')) {
        final afterFile = line.substring(5).trim();
        String fileName;
        if (afterFile.startsWith('"')) {
          final closeIdx = afterFile.indexOf('"', 1);
          fileName = closeIdx > 1 ? afterFile.substring(1, closeIdx) : _unquote(afterFile);
        } else {
          final spaceIdx = afterFile.lastIndexOf(' ');
          fileName = spaceIdx > 0 ? afterFile.substring(0, spaceIdx).trim() : afterFile;
        }
        currentFile = _resolveAudioPath(baseDir, fileName);
        continue;
      }

      if (upper.startsWith('TRACK ')) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 3 && parts[2].toUpperCase() == 'AUDIO') {
          final numVal = int.tryParse(parts[1]) ?? (rawTracks.length + 1);
          activeTrack = {
            'number': numVal,
            'title': '',
            'performer': '',
            'file': currentFile ?? '',
            'index01': null,
            'index00': null,
          };
          rawTracks.add(activeTrack);
        }
        continue;
      }

      if (upper.startsWith('TITLE ')) {
        final val = _unquote(line.substring(6));
        if (activeTrack == null) {
          albumTitle = val;
        } else {
          activeTrack['title'] = val;
        }
        continue;
      }

      if (upper.startsWith('PERFORMER ')) {
        final val = _unquote(line.substring(10));
        if (activeTrack == null) {
          albumPerformer = val;
        } else {
          activeTrack['performer'] = val;
        }
        continue;
      }

      if (upper.startsWith('INDEX ') && activeTrack != null) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 3) {
          final idxCode = parts[1];
          final ms = parseTimecodeMs(parts[2]);
          if (ms != null) {
            if (idxCode == '01') {
              activeTrack['index01'] = ms;
            } else if (idxCode == '00') {
              activeTrack['index00'] = ms;
            }
          }
        }
      }
    }

    final resolved = <CueTrackEntry>[];
    for (int i = 0; i < rawTracks.length; i++) {
      final cur = rawTracks[i];
      final file = (cur['file'] as String? ?? '').trim();
      if (file.isEmpty) continue;
      final startMs = (cur['index01'] as int?) ?? (cur['index00'] as int?) ?? 0;
      int? endMs;
      if (i + 1 < rawTracks.length) {
        final next = rawTracks[i + 1];
        if ((next['file'] as String? ?? '') == file) {
          endMs = (next['index00'] as int?) ?? (next['index01'] as int?);
        }
      }
      final title = (cur['title'] as String? ?? '').trim();
      final perf = (cur['performer'] as String? ?? '').trim();
      resolved.add(CueTrackEntry(
        trackNumber: cur['number'] as int,
        title: title.isNotEmpty ? title : 'Track ${cur['number']}',
        performer: perf.isNotEmpty
            ? perf
            : (albumPerformer.isNotEmpty ? albumPerformer : 'Unknown Artist'),
        albumTitle: albumTitle.isNotEmpty ? albumTitle : p.basename(baseDir),
        audioFilePath: file,
        startMs: startMs,
        endMs: endMs,
        genre: genre,
        date: date,
      ));
    }

    return CueSheet(
      albumTitle: albumTitle.isNotEmpty ? albumTitle : p.basename(baseDir),
      albumPerformer: albumPerformer.isNotEmpty ? albumPerformer : 'Unknown Artist',
      genre: genre,
      date: date,
      tracks: resolved,
    );
  }

  static String _resolveAudioPath(String baseDir, String fileName) {
    final direct = p.join(baseDir, fileName);
    if (File(direct).existsSync()) return direct;
    // Common CUE mismatch: CUE says .wav but ripper converted to .flac / .mp3 / .m4a
    final stem = p.basenameWithoutExtension(fileName);
    for (final ext in const ['.flac', '.wav', '.alac', '.mp3', '.m4a', '.ogg', '.opus']) {
      final alt = p.join(baseDir, '$stem$ext');
      if (File(alt).existsSync()) return alt;
    }
    return direct;
  }
}
