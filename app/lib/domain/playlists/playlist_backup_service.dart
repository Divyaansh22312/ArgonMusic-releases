import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/database/app_database.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';

class PlaylistImportProgress {
  final int processed;
  final int total;
  final int added;
  final int skippedDuplicates;
  final String status;

  const PlaylistImportProgress({
    required this.processed,
    required this.total,
    required this.added,
    required this.skippedDuplicates,
    required this.status,
  });

  double get fraction => total > 0 ? (processed / total).clamp(0.0, 1.0) : 0.0;
}

/// Unlimited-Scale Playlist Backup, Export, Import & Management Service.
/// Designed cleanly for 1,000+ / 5,000+ track playlists without limits or UI jank:
/// - Full Library Backup (All Playlists + Liked Songs -> portable `.argonbackup.json`)
/// - Individual Playlist Export (`.json`, `.m3u8`, `.csv`)
/// - Chunked Batched Import & Restore (JSON / M3U / M3U8 / CSV) with live progress & deduplication
/// - 1-Tap Playlist Deduplication
class PlaylistBackupService {
  PlaylistBackupService._();
  static final PlaylistBackupService instance = PlaylistBackupService._();

  Future<Directory> _resolveBackupDir() async {
    try {
      final dl = await getDownloadsDirectory();
      if (dl != null) {
        final dir = Directory(p.join(dl.path, 'ArgonMusic_Backups'));
        if (!dir.existsSync()) dir.createSync(recursive: true);
        return dir;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'ArgonMusic_Backups'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Exports ALL user playlists + Liked Songs into a single portable JSON backup file.
  Future<({String filePath, int playlistCount, int totalTracks})> exportFullBackup(
    AppDatabase db, {
    String? customTargetPath,
  }) async {
    final playlists = await db.getAllPlaylists();
    final liked = await db.getAllLikedTracks();

    final exportedPlaylists = <Map<String, dynamic>>[];
    int totalTracks = liked.length;

    for (final pl in playlists) {
      final items = await db.getTracksForPlaylist(pl.id);
      totalTracks += items.length;
      exportedPlaylists.add({
        'name': pl.name,
        'description': pl.description,
        'tracks': items
            .map((t) => {
                  'id': t.trackId,
                  'title': t.trackTitle,
                  'artist': t.artistName,
                  'album': t.albumName,
                  'coverUrl': t.coverUrl,
                  'durationMs': t.durationMs,
                  'sourceProviderId': t.sourceProviderId,
                })
            .toList(),
      });
    }

    final payload = {
      'format': 'argonmusic_playlist_backup',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'likedSongs': liked
          .map((t) => {
                'id': t.trackId,
                'title': t.title,
                'artist': t.artistName,
                'album': t.albumName,
                'coverUrl': t.coverUrl,
                'durationMs': t.durationMs,
                'sourceProviderId': t.sourceProviderId,
              })
          .toList(),
      'playlists': exportedPlaylists,
    };

    final String outPath;
    if (customTargetPath != null && customTargetPath.trim().isNotEmpty) {
      outPath = customTargetPath;
    } else {
      final dir = await _resolveBackupDir();
      final ts = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      outPath = p.join(dir.path, 'ArgonMusic_Backup_$ts.json');
    }

    final file = File(outPath);
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
    return (filePath: outPath, playlistCount: playlists.length, totalTracks: totalTracks);
  }

  /// Exports a single playlist to JSON, M3U8, or CSV (unlimited tracks).
  Future<String> exportSinglePlaylist(
    AppDatabase db, {
    required String playlistId,
    required String playlistName,
    String format = 'json', // 'json', 'm3u8', 'csv'
    String? customTargetPath,
  }) async {
    final items = await db.getTracksForPlaylist(playlistId);
    final safeName = playlistName.replaceAll(RegExp(r'[^a-zA-Z0-9._ -]'), '_').trim();
    final dir = await _resolveBackupDir();
    final ext = format == 'm3u8' ? 'm3u8' : (format == 'csv' ? 'csv' : 'json');
    final outPath = (customTargetPath != null && customTargetPath.trim().isNotEmpty)
        ? customTargetPath
        : p.join(dir.path, '${safeName.isEmpty ? 'Playlist' : safeName}.$ext');

    if (ext == 'm3u8') {
      final sb = StringBuffer('#EXTM3U\n#PLAYLIST:$playlistName\n');
      for (final t in items) {
        final sec = (t.durationMs / 1000).round();
        sb.writeln('#EXTINF:$sec,${t.artistName} - ${t.trackTitle}');
        sb.writeln('https://music.youtube.com/watch?v=${t.trackId}');
      }
      await File(outPath).writeAsString(sb.toString(), flush: true);
    } else if (ext == 'csv') {
      String csvEsc(String s) => '"${s.replaceAll('"', '""')}"';
      final sb = StringBuffer('Track ID,Title,Artist,Album,Duration Ms,Source\n');
      for (final t in items) {
        sb.writeln(
          '${csvEsc(t.trackId)},${csvEsc(t.trackTitle)},${csvEsc(t.artistName)},'
          '${csvEsc(t.albumName)},${t.durationMs},${csvEsc(t.sourceProviderId)}',
        );
      }
      await File(outPath).writeAsString(sb.toString(), flush: true);
    } else {
      final data = {
        'format': 'argonmusic_playlist_backup',
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'playlists': [
          {
            'name': playlistName,
            'tracks': items
                .map((t) => {
                      'id': t.trackId,
                      'title': t.trackTitle,
                      'artist': t.artistName,
                      'album': t.albumName,
                      'coverUrl': t.coverUrl,
                      'durationMs': t.durationMs,
                      'sourceProviderId': t.sourceProviderId,
                    })
                .toList(),
          }
        ],
      };
      await File(outPath).writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
    }
    return outPath;
  }

  /// Imports an unlimited-size backup or playlist file (`.json`, `.m3u`, `.m3u8`, `.csv`)
  /// using chunked batches with live progress callbacks and automatic deduplication.
  Future<PlaylistImportProgress> importFromFile(
    AppDatabase db, {
    required String filePath,
    UnifiedMusicRepository? repository,
    void Function(PlaylistImportProgress progress)? onProgress,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Backup file not found', filePath);
    }
    final raw = await file.readAsString();
    final ext = p.extension(filePath).toLowerCase();

    final playlistsToImport = <({String name, List<Track> tracks})>[];
    final likedToImport = <Track>[];

    if (ext == '.json') {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        if (decoded['likedSongs'] is List) {
          for (final item in decoded['likedSongs'] as List) {
            final t = _trackFromMap(item);
            if (t != null) likedToImport.add(t);
          }
        }
        if (decoded['playlists'] is List) {
          for (final pl in decoded['playlists'] as List) {
            if (pl is! Map) continue;
            final name = pl['name']?.toString().trim() ?? 'Imported Playlist';
            final tracks = <Track>[];
            if (pl['tracks'] is List) {
              for (final item in pl['tracks'] as List) {
                final t = _trackFromMap(item);
                if (t != null) tracks.add(t);
              }
            }
            playlistsToImport.add((name: name, tracks: tracks));
          }
        }
      }
    } else if (ext == '.m3u' || ext == '.m3u8') {
      final tracks = _parseM3u(raw);
      final name = p.basenameWithoutExtension(filePath);
      playlistsToImport.add((name: name.isEmpty ? 'Imported M3U' : name, tracks: tracks));
    } else if (ext == '.csv') {
      final tracks = _parseCsv(raw);
      final name = p.basenameWithoutExtension(filePath);
      playlistsToImport.add((name: name.isEmpty ? 'Imported CSV' : name, tracks: tracks));
    }

    int total = likedToImport.length +
        playlistsToImport.fold<int>(0, (sum, e) => sum + e.tracks.length);
    int processed = 0;
    int added = 0;
    int skipped = 0;

    // 1. Restore Liked Songs in chunks of 40
    if (likedToImport.isNotEmpty) {
      final existingLiked = (await db.getAllLikedTracks()).map((e) => e.trackId).toSet();
      for (int i = 0; i < likedToImport.length; i++) {
        final t = likedToImport[i];
        if (existingLiked.add(t.id)) {
          await db.toggleLikeTrack(
            LocalLikedTracksCompanion(
              trackId: Value(t.id),
              title: Value(t.title),
              artistName: Value(t.artistName),
              albumName: Value(t.albumName),
              durationMs: Value(t.durationMs),
              coverUrl: Value(t.coverUrl),
              sourceProviderId: Value(t.sourceProviderId),
              isLossless: Value(t.isLossless),
              localPath: Value(t.localPath),
            ),
          );
          added++;
        } else {
          skipped++;
        }
        processed++;
        if (processed % 40 == 0 || processed == total) {
          onProgress?.call(PlaylistImportProgress(
            processed: processed,
            total: total,
            added: added,
            skippedDuplicates: skipped,
            status: 'Restoring Liked Songs ($processed / $total)...',
          ));
          await Future.delayed(Duration.zero);
        }
      }
    }

    // 2. Restore Playlists in chunks of 40 (handles 1,000+ songs smoothly!)
    for (final entry in playlistsToImport) {
      final existingPlaylists = await db.getAllPlaylists();
      String? targetId;
      for (final pRow in existingPlaylists) {
        if (pRow.name.toLowerCase().trim() == entry.name.toLowerCase().trim()) {
          targetId = pRow.id;
          break;
        }
      }
      if (targetId == null) {
        targetId = 'pl_imp_${DateTime.now().microsecondsSinceEpoch}';
        await db.createPlaylist(id: targetId, name: entry.name);
      }
      final existingItems = await db.getTracksForPlaylist(targetId);
      final existingIds = existingItems.map((e) => e.trackId).toSet();
      int nextSortOrder = existingItems.length;

      for (final track in entry.tracks) {
        if (existingIds.add(track.id)) {
          await db.addTrackToPlaylist(
            LocalPlaylistTracksCompanion(
              id: Value('${targetId}_${track.id}_$nextSortOrder'),
              playlistId: Value(targetId),
              trackId: Value(track.id),
              trackTitle: Value(track.title),
              artistName: Value(track.artistName),
              albumName: Value(track.albumName),
              durationMs: Value(track.durationMs),
              coverUrl: Value(track.coverUrl),
              sourceProviderId: Value(track.sourceProviderId),
              isLossless: Value(track.isLossless),
              localPath: Value(track.localPath),
              sortOrder: Value(nextSortOrder++),
            ),
          );
          added++;
        } else {
          skipped++;
        }
        processed++;
        if (processed % 40 == 0 || processed == total) {
          onProgress?.call(PlaylistImportProgress(
            processed: processed,
            total: total,
            added: added,
            skippedDuplicates: skipped,
            status: 'Importing "${entry.name}" ($processed / $total)...',
          ));
          await Future.delayed(Duration.zero);
        }
      }
    }

    final finalProgress = PlaylistImportProgress(
      processed: processed,
      total: total,
      added: added,
      skippedDuplicates: skipped,
      status: 'Import complete: $added tracks added ($skipped duplicates skipped)',
    );
    onProgress?.call(finalProgress);
    return finalProgress;
  }

  /// Removes duplicate tracks from a playlist cleanly (returns number of duplicates removed).
  Future<int> deduplicatePlaylist(AppDatabase db, String playlistId) async {
    final items = await db.getTracksForPlaylist(playlistId);
    final seen = <String>{};
    int removed = 0;
    for (final item in items) {
      final normKey = '${item.trackTitle.toLowerCase().trim()}|${item.artistName.toLowerCase().trim()}';
      if (!seen.add(item.trackId) || !seen.add(normKey)) {
        await db.removeTrackFromPlaylist(item.id);
        removed++;
      }
    }
    return removed;
  }

  Track? _trackFromMap(dynamic raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? raw['trackId'] ?? '').toString().trim();
    final title = (raw['title'] ?? '').toString().trim();
    if (title.isEmpty && id.isEmpty) return null;
    final artist = (raw['artist'] ?? raw['artistName'] ?? 'Unknown Artist').toString().trim();
    final album = (raw['album'] ?? raw['albumName'] ?? '').toString().trim();
    final dur = (raw['durationMs'] is num) ? (raw['durationMs'] as num).toInt() : 0;
    return Track(
      id: id.isNotEmpty ? id : 'imp_${title.hashCode}_${artist.hashCode}',
      title: title.isNotEmpty ? title : id,
      artistName: artist.isEmpty ? 'Unknown Artist' : artist,
      albumName: album,
      coverUrl: raw['coverUrl']?.toString(),
      durationMs: dur,
      sourceProviderId: raw['sourceProviderId']?.toString() ?? 'youtube',
    );
  }

  List<Track> _parseM3u(String content) {
    final lines = const LineSplitter().convert(content);
    final tracks = <Track>[];
    String? pendingTitle;
    String? pendingArtist;
    int pendingDurMs = 0;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final rest = line.substring(8);
        final comma = rest.indexOf(',');
        if (comma > 0) {
          final sec = int.tryParse(rest.substring(0, comma).trim()) ?? 0;
          pendingDurMs = sec > 0 ? sec * 1000 : 0;
          final label = rest.substring(comma + 1).trim();
          final dash = label.indexOf(' - ');
          if (dash > 0) {
            pendingArtist = label.substring(0, dash).trim();
            pendingTitle = label.substring(dash + 3).trim();
          } else {
            pendingTitle = label;
            pendingArtist = 'Unknown Artist';
          }
        }
      } else if (!line.startsWith('#')) {
        String id = '';
        final ytMatch = RegExp(r'[?&]v=([a-zA-Z0-9_-]{11})').firstMatch(line);
        if (ytMatch != null) {
          id = ytMatch.group(1)!;
        }
        final isLocal = !line.startsWith('http://') && !line.startsWith('https://');
        final title = pendingTitle ?? p.basenameWithoutExtension(line);
        final artist = pendingArtist ?? 'Unknown Artist';
        tracks.add(Track(
          id: id.isNotEmpty ? id : 'm3u_${line.hashCode.abs()}',
          title: title,
          artistName: artist,
          albumName: '',
          durationMs: pendingDurMs,
          sourceProviderId: isLocal ? 'local' : 'youtube',
          localPath: isLocal ? line : null,
        ));
        pendingTitle = null;
        pendingArtist = null;
        pendingDurMs = 0;
      }
    }
    return tracks;
  }

  List<Track> _parseCsv(String content) {
    final lines = const LineSplitter().convert(content);
    if (lines.length < 2) return const [];
    final tracks = <Track>[];
    for (int i = 1; i < lines.length; i++) {
      final cols = _splitCsvRow(lines[i]);
      if (cols.length < 2) continue;
      final id = cols[0].trim();
      final title = cols[1].trim();
      final artist = cols.length > 2 ? cols[2].trim() : 'Unknown Artist';
      final album = cols.length > 3 ? cols[3].trim() : '';
      final durMs = cols.length > 4 ? (int.tryParse(cols[4].trim()) ?? 0) : 0;
      final src = cols.length > 5 && cols[5].trim().isNotEmpty ? cols[5].trim() : 'youtube';
      if (title.isEmpty) continue;
      tracks.add(Track(
        id: id.isNotEmpty ? id : 'csv_${title.hashCode}_${artist.hashCode}',
        title: title,
        artistName: artist.isEmpty ? 'Unknown Artist' : artist,
        albumName: album,
        durationMs: durMs,
        sourceProviderId: src,
      ));
    }
    return tracks;
  }

  List<String> _splitCsvRow(String row) {
    final result = <String>[];
    final sb = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < row.length; i++) {
      final ch = row[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < row.length && row[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(sb.toString());
        sb.clear();
      } else {
        sb.write(ch);
      }
    }
    result.add(sb.toString());
    return result;
  }
}
