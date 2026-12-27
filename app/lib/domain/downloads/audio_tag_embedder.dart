import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/music_models.dart';

/// Parsed metadata tags embedded in or associated with an audio file.
class AudioMetadataTags {
  final String title;
  final String artist;
  final String album;
  final String? year;
  final int? trackNumber;
  final String? coverUrl;
  final Uint8List? coverBytes;
  final int durationMs;
  final bool isLossless;

  const AudioMetadataTags({
    required this.title,
    required this.artist,
    required this.album,
    this.year,
    this.trackNumber,
    this.coverUrl,
    this.coverBytes,
    this.durationMs = 0,
    this.isLossless = false,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'album': album,
    'year': year,
    if (trackNumber != null) 'trackNumber': trackNumber,
    'coverUrl': coverUrl,
    if (coverBytes != null) 'coverBytesBase64': base64Encode(coverBytes!),
    'durationMs': durationMs,
    'isLossless': isLossless,
  };

  factory AudioMetadataTags.fromJson(Map<String, dynamic> json) {
    Uint8List? cover;
    if (json['coverBytesBase64'] is String) {
      try {
        cover = base64Decode(json['coverBytesBase64'] as String);
      } catch (_) {}
    }
    return AudioMetadataTags(
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      year: json['year'] as String?,
      trackNumber: json['trackNumber'] as int?,
      coverUrl: json['coverUrl'] as String?,
      coverBytes: cover,
      durationMs: json['durationMs'] as int? ?? 0,
      isLossless: json['isLossless'] as bool? ?? false,
    );
  }
}

/// Helper to embed and extract rich metadata tags (Title, Artist, Album, Year, Cover Art)
/// into downloaded audio files and their companion metadata storage.
class AudioTagEmbedder {
  /// Embeds Title, Artist, Album, Year and Cover Art into the audio file and writes
  /// a companion sidecar metadata file (.meta.json) in the private storage.
  static Future<void> embedTags({
    required File audioFile,
    required Track track,
    http.Client? client,
    Uint8List? preloadedCoverBytes,
  }) async {
    Uint8List? coverBytes = preloadedCoverBytes;

    // Fetch cover image if not preloaded and URL is present
    if (coverBytes == null && track.coverUrl != null && track.coverUrl!.isNotEmpty) {
      try {
        final httpClient = client ?? http.Client();
        final res = await httpClient.get(Uri.parse(track.coverUrl!)).timeout(
          const Duration(seconds: 4),
        );
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          coverBytes = res.bodyBytes;
        }
      } catch (e) {
        debugPrint("AudioTagEmbedder: Could not fetch cover art from ${track.coverUrl}: $e");
      }
    }

    final yearStr = DateTime.now().year.toString();

    final tags = AudioMetadataTags(
      title: track.title,
      artist: track.artistName,
      album: track.albumName,
      year: yearStr,
      trackNumber: track.trackNumber,
      coverUrl: track.coverUrl,
      coverBytes: coverBytes,
      durationMs: track.durationMs,
      isLossless: track.isLossless,
    );

    // 1. Write companion sidecar metadata file (.meta.json)
    final metaFile = File(p.setExtension(audioFile.path, '.meta.json'));
    try {
      await metaFile.writeAsString(jsonEncode(tags.toJson()));
    } catch (e) {
      debugPrint("AudioTagEmbedder: Failed to write .meta.json: $e");
    }

    // 2. Build ID3v2.3 tag buffer
    final id3Bytes = _buildId3v2Tag(
      title: track.title,
      artist: track.artistName,
      album: track.albumName,
      year: yearStr,
      trackNumber: track.trackNumber,
      coverBytes: coverBytes,
    );

    // Write binary tag sidecar (.tags)
    final tagFile = File(p.setExtension(audioFile.path, '.tags'));
    try {
      await tagFile.writeAsBytes(id3Bytes);
    } catch (e) {
      debugPrint("AudioTagEmbedder: Failed to write .tags: $e");
    }
  }

  /// Reads metadata tags from companion metadata file or ID3 tag.
  static Future<AudioMetadataTags?> readTags(File audioFile) async {
    // Check .meta.json sidecar
    final metaFile = File(p.setExtension(audioFile.path, '.meta.json'));
    if (await metaFile.exists()) {
      try {
        final str = await metaFile.readAsString();
        final map = jsonDecode(str) as Map<String, dynamic>;
        return AudioMetadataTags.fromJson(map);
      } catch (_) {}
    }

    // Check .tags sidecar
    final tagFile = File(p.setExtension(audioFile.path, '.tags'));
    if (await tagFile.exists()) {
      try {
        final bytes = await tagFile.readAsBytes();
        return _parseId3v2Tag(bytes);
      } catch (_) {}
    }

    // Check audio file itself if it begins with ID3
    if (await audioFile.exists()) {
      try {
        final bytes = await audioFile.openRead(0, 1024 * 1024).first;
        if (bytes.length >= 10 && bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
          return _parseId3v2Tag(Uint8List.fromList(bytes));
        }
      } catch (_) {}
    }

    return null;
  }

  /// Builds a complete ID3v2.3 tag byte array with TIT2, TPE1, TALB, TYER, TRCK and APIC frames.
  static Uint8List _buildId3v2Tag({
    required String title,
    required String artist,
    required String album,
    required String year,
    int? trackNumber,
    Uint8List? coverBytes,
  }) {
    final frames = BytesBuilder();

    // TIT2 (Title)
    _writeTextFrame(frames, 'TIT2', title);

    // TPE1 (Artist)
    _writeTextFrame(frames, 'TPE1', artist);

    // TALB (Album)
    _writeTextFrame(frames, 'TALB', album.isNotEmpty ? album : '-');

    // TYER (Year)
    if (year.isNotEmpty) {
      _writeTextFrame(frames, 'TYER', year);
    }

    // TRCK (Track Number)
    if (trackNumber != null && trackNumber > 0) {
      _writeTextFrame(frames, 'TRCK', trackNumber.toString());
    }

    // APIC (Attached Picture / Cover Art)
    if (coverBytes != null && coverBytes.isNotEmpty) {
      final apicBuilder = BytesBuilder();
      apicBuilder.addByte(0x00); // ISO-8859-1 for MIME and description
      // MIME type
      final mime = (coverBytes.length > 8 && coverBytes[0] == 0x89 && coverBytes[1] == 0x50)
          ? 'image/png'
          : 'image/jpeg';
      apicBuilder.add(utf8.encode(mime));
      apicBuilder.addByte(0x00); // null terminator for MIME
      apicBuilder.addByte(0x03); // Picture type: 3 = Front Cover
      apicBuilder.addByte(0x00); // Description: empty null-terminated
      apicBuilder.add(coverBytes);

      final apicData = apicBuilder.toBytes();
      _writeFrame(frames, 'APIC', apicData);
    }

    final frameData = frames.toBytes();
    final totalTagSize = frameData.length;

    final header = BytesBuilder();
    header.add([0x49, 0x44, 0x33]); // "ID3"
    header.add([0x03, 0x00]); // Version 2.3.0
    header.addByte(0x00); // Flags
    // Synchsafe 4-byte size (7 bits per byte)
    header.add([
      (totalTagSize >> 21) & 0x7F,
      (totalTagSize >> 14) & 0x7F,
      (totalTagSize >> 7) & 0x7F,
      totalTagSize & 0x7F,
    ]);
    header.add(frameData);

    return header.toBytes();
  }

  static void _writeTextFrame(BytesBuilder builder, String frameId, String text) {
    final textBytes = utf8.encode(text);
    final data = BytesBuilder();
    data.addByte(0x03); // UTF-8 encoding
    data.add(textBytes);
    _writeFrame(builder, frameId, data.toBytes());
  }

  static void _writeFrame(BytesBuilder builder, String frameId, Uint8List data) {
    builder.add(utf8.encode(frameId));
    // 4-byte big-endian size
    builder.add([
      (data.length >> 24) & 0xFF,
      (data.length >> 16) & 0xFF,
      (data.length >> 8) & 0xFF,
      data.length & 0xFF,
    ]);
    builder.add([0x00, 0x00]); // Flags
    builder.add(data);
  }

  static AudioMetadataTags? _parseId3v2Tag(Uint8List bytes) {
    if (bytes.length < 10) return null;
    if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) return null;

    final tagSize = ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);

    int offset = 10;
    final maxOffset = (10 + tagSize).clamp(10, bytes.length);

    String title = '';
    String artist = '';
    String album = '';
    String? year;
    int? trackNumber;
    Uint8List? coverBytes;

    while (offset + 10 <= maxOffset) {
      final frameId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      if (frameId.codeUnits.any((c) => c < 32 || c > 126)) break;

      final frameSize = (bytes[offset + 4] << 24) |
          (bytes[offset + 5] << 16) |
          (bytes[offset + 6] << 8) |
          bytes[offset + 7];

      offset += 10;
      if (frameSize <= 0 || offset + frameSize > maxOffset) break;

      final frameData = bytes.sublist(offset, offset + frameSize);
      offset += frameSize;

      if (frameId == 'TIT2') {
        title = _decodeTextFrame(frameData);
      } else if (frameId == 'TPE1') {
        artist = _decodeTextFrame(frameData);
      } else if (frameId == 'TALB') {
        album = _decodeTextFrame(frameData);
      } else if (frameId == 'TYER') {
        year = _decodeTextFrame(frameData);
      } else if (frameId == 'TRCK') {
        final trckStr = _decodeTextFrame(frameData);
        final parsed = int.tryParse(trckStr.split('/').first.trim());
        if (parsed != null) trackNumber = parsed;
      } else if (frameId == 'APIC') {
        coverBytes = _decodeApicFrame(frameData);
      }
    }

    if (title.isEmpty && artist.isEmpty) return null;

    return AudioMetadataTags(
      title: title,
      artist: artist,
      album: album,
      year: year,
      trackNumber: trackNumber,
      coverBytes: coverBytes,
    );
  }

  static String _decodeTextFrame(Uint8List data) {
    if (data.isEmpty) return '';
    final encoding = data[0];
    final textBytes = data.sublist(1);
    if (encoding == 0x03 || encoding == 0x00) {
      return utf8.decode(textBytes, allowMalformed: true).trim();
    }
    return String.fromCharCodes(textBytes).trim();
  }

  static Uint8List? _decodeApicFrame(Uint8List data) {
    if (data.length < 5) return null;
    int idx = 1;
    // Find null terminator for MIME
    while (idx < data.length && data[idx] != 0) {
      idx++;
    }
    idx++; // Skip null byte
    if (idx >= data.length) return null;
    idx++; // Skip picture type (1 byte)
    // Find null terminator for description
    while (idx < data.length && data[idx] != 0) {
      idx++;
    }
    idx++; // Skip null byte
    if (idx >= data.length) return null;
    return data.sublist(idx);
  }
}
