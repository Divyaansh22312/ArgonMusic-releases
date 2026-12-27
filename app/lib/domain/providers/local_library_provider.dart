import 'dart:collection';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../local/cue_sheet_parser.dart';
import '../models/music_models.dart';
import '../models/quality_tier.dart';
import 'music_provider.dart';

class LocalLibraryProvider implements MusicProvider {
  @override
  String get id => 'local';

  @override
  String get displayName => 'Local Library';

  @override
  bool isEnabled = true;

  static const MethodChannel _systemChannel = MethodChannel('com.argonmusic.player/system');

  final List<String> libraryPaths = [];
  final List<Track> _scannedTracks = [];
  final Map<String, Album> _albums = {};
  final Map<String, Artist> _artists = {};
  final Map<String, String> _safDocUriByTrackId = {};
  final Map<String, String> _safLrcUriByTrackId = {};
  final Map<String, String> _safCoverUriByTrackId = {};
  final Map<String, String> _safFileNameByTrackId = {};
  final Map<String, String> _folderRootByTrackId = {};
  final ValueNotifier<int> revisionNotifier = ValueNotifier<int>(0);

  bool _isScanning = false;
  bool get isScanning => _isScanning;
  String? _lastScanError;
  String? get lastScanError => _lastScanError;

  List<Track> get scannedTracks => List.unmodifiable(_scannedTracks);
  List<Album> get scannedAlbums => List.unmodifiable(_albums.values);
  List<Artist> get scannedArtists => List.unmodifiable(_artists.values);

  static const supportedExtensions = {
    '.flac',
    '.alac',
    '.wav',
    '.mp3',
    '.aac',
    '.ogg',
    '.opus',
    '.m4a',
    '.dsf',
    '.dff',
  };

  static const losslessExtensions = {
    '.flac',
    '.alac',
    '.wav',
    '.dsf',
    '.dff',
  };

  /// Syncs [libraryPaths] with persisted [AppSettings.libraryFolders] without
  /// overwriting test-only manually added directories unless requested.
  void syncWithSettings({bool replaceExisting = false}) {
    final configured = AppSettings().libraryFolders;
    if (replaceExisting) {
      libraryPaths.clear();
    }
    for (final folder in configured) {
      if (folder.trim().isEmpty) continue;
      // Ignore the legacy phantom Windows default placeholder if it doesn't exist.
      if (folder == r'D:\Music\FLAC' && !Directory(folder).existsSync()) {
        continue;
      }
      addDirectory(folder);
    }
  }

  Future<int> syncFoldersAndScan({bool replaceExisting = true}) async {
    syncWithSettings(replaceExisting: replaceExisting);
    return scanLibrary();
  }

  @override
  Future<bool> initialize() async {
    syncWithSettings();
    if (libraryPaths.isEmpty) {
      // Add default Music directory if available
      try {
        final userProfile = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
        if (userProfile != null) {
          final musicDir = Directory(p.join(userProfile, 'Music'));
          if (await musicDir.exists()) {
            libraryPaths.add(musicDir.path);
          }
        }
      } catch (_) {}
    }
    return true;
  }

  void addDirectory(String path) {
    final normalized = p.normalize(path.trim());
    if (normalized.isEmpty) return;
    if (!libraryPaths.any((existing) => p.normalize(existing) == normalized)) {
      libraryPaths.add(normalized);
    }
  }

  void removeDirectory(String path) {
    final normalized = p.normalize(path.trim());
    libraryPaths.removeWhere((existing) => p.normalize(existing) == normalized);
  }

  List<Track> tracksForAlbum(Album album) {
    final targetTitle = album.title.toLowerCase().trim();
    final targetArtist = album.artistName.toLowerCase().trim();
    final matches = _scannedTracks.where((t) {
      if (t.albumName.toLowerCase().trim() != targetTitle) return false;
      if (targetArtist.isNotEmpty &&
          targetArtist != 'unknown artist' &&
          t.artistName.toLowerCase().trim().isNotEmpty &&
          t.artistName.toLowerCase().trim() != targetArtist) {
        return false;
      }
      return true;
    }).toList();
    if (matches.isNotEmpty) return matches;
    return _scannedTracks
        .where((t) => t.albumName.toLowerCase().trim() == targetTitle)
        .toList();
  }

  List<Track> tracksForFolder(String folderPath) {
    final normFolder = p.normalize(folderPath).toLowerCase().replaceAll('\\', '/');
    return _scannedTracks.where((t) {
      final mappedRoot = _folderRootByTrackId[t.id];
      if (mappedRoot != null && mappedRoot.toLowerCase().replaceAll('\\', '/') == normFolder) {
        return true;
      }
      final lp = t.localPath;
      if (lp == null) return false;
      final normFile = p.normalize(lp).toLowerCase().replaceAll('\\', '/');
      return normFile == normFolder || normFile.startsWith('$normFolder/');
    }).toList();
  }

  Future<int> scanLibrary({bool includeSettingsFolders = true}) async {
    if (includeSettingsFolders && libraryPaths.isEmpty) {
      syncWithSettings();
    }
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final safFolders = await SystemIntegrationService.instance.getPersistedSafFolders();
        for (final entry in safFolders.entries) {
          final folderPath = entry.key.trim();
          if (folderPath.isNotEmpty) {
            AppSettings().addLibraryFolder(folderPath);
            addDirectory(folderPath);
          }
        }
      } catch (_) {}
    }

    _isScanning = true;
    _lastScanError = null;
    revisionNotifier.value++;

    final nextTracks = <Track>[];
    final nextAlbums = <String, Album>{};
    final nextArtists = <String, Artist>{};
    final seenNormalizedPaths = <String>{};
    _safDocUriByTrackId.clear();
    _safLrcUriByTrackId.clear();
    _safCoverUriByTrackId.clear();
    _safFileNameByTrackId.clear();
    _folderRootByTrackId.clear();
    int dirErrors = 0;

    void indexTrack(Track track, {String? folderRoot}) {
      final lp = track.localPath;
      if (lp != null) {
        final normKey = p.normalize(lp).toLowerCase().replaceAll('\\', '/');
        if (!seenNormalizedPaths.add(normKey)) return;
      }
      if (folderRoot != null && folderRoot.isNotEmpty) {
        _folderRootByTrackId[track.id] = p.normalize(folderRoot);
      }
      nextTracks.add(track);

      final albumKey = '${track.artistName.toLowerCase().trim()}|${track.albumName.toLowerCase().trim()}';
      if (track.albumName.trim().isNotEmpty) {
        final existingAlbum = nextAlbums[albumKey];
        if (existingAlbum == null) {
          nextAlbums[albumKey] = Album(
            id: 'local_album_${track.artistName} - ${track.albumName}',
            title: track.albumName,
            artistName: track.artistName,
            coverUrl: track.coverUrl,
            trackCount: 1,
            sourceProviderId: id,
          );
        } else {
          nextAlbums[albumKey] = existingAlbum.copyWith(
            trackCount: (existingAlbum.trackCount ?? 1) + 1,
            coverUrl: existingAlbum.coverUrl ?? track.coverUrl,
          );
        }
      }

      if (!nextArtists.containsKey(track.artistName)) {
        nextArtists[track.artistName] = Artist(
          id: 'local_artist_${track.artistName}',
          name: track.artistName,
          sourceProviderId: id,
        );
      }
    }

    try {
      for (final dirPath in List<String>.from(libraryPaths)) {
        final rootDir = Directory(dirPath);
        if (!await rootDir.exists()) continue;

        // Use iterative BFS traversal per folder so one inaccessible subfolder
        // never aborts scanning the rest of the directory tree.
        final queue = Queue<Directory>()..add(rootDir);
        final visitedDirs = <String>{};

        while (queue.isNotEmpty) {
          final current = queue.removeFirst();
          final normDir = p.normalize(current.path).toLowerCase();
          if (!visitedDirs.add(normDir)) continue;

          try {
            final dirFiles = <File>[];
            final cueFiles = <File>[];
            await for (final entity in current.list(recursive: false, followLinks: false)) {
              if (entity is Directory) {
                queue.add(entity);
              } else if (entity is File) {
                final ext = p.extension(entity.path).toLowerCase();
                if (ext == '.cue') {
                  cueFiles.add(entity);
                } else if (supportedExtensions.contains(ext)) {
                  dirFiles.add(entity);
                }
              }
            }
            // Parse CUE sheets first so single-image album rips split into virtual tracks
            final cueCoveredAudioPaths = <String>{};
            for (final cueFile in cueFiles) {
              final sheet = await CueSheetParser.parseFile(cueFile);
              if (sheet == null || sheet.tracks.isEmpty) continue;
              for (final entry in sheet.tracks) {
                final audioFile = File(entry.audioFilePath);
                if (!await audioFile.exists()) continue;
                final normAudio = p.normalize(audioFile.path).toLowerCase().replaceAll('\\', '/');
                cueCoveredAudioPaths.add(normAudio);
                final ext = p.extension(audioFile.path).toLowerCase();
                final isLossless = losslessExtensions.contains(ext);
                final cueId = 'local_cue_${audioFile.path.hashCode}_${entry.trackNumber}';
                final track = Track(
                  id: cueId,
                  title: entry.title,
                  artistName: entry.performer,
                  albumName: entry.albumTitle,
                  durationMs: entry.durationMs,
                  sourceProviderId: id,
                  isLossless: isLossless,
                  codec: ext.replaceFirst('.', ''),
                  localPath: audioFile.path,
                  trackNumber: entry.trackNumber,
                  cueStartMs: entry.startMs,
                  cueEndMs: entry.endMs,
                );
                _folderRootByTrackId[track.id] = p.normalize(rootDir.path);
                nextTracks.add(track);
                final albumKey = '${track.artistName.toLowerCase().trim()}|${track.albumName.toLowerCase().trim()}';
                final existingAlbum = nextAlbums[albumKey];
                if (existingAlbum == null) {
                  nextAlbums[albumKey] = Album(
                    id: 'local_album_${track.artistName} - ${track.albumName}',
                    title: track.albumName,
                    artistName: track.artistName,
                    trackCount: 1,
                    sourceProviderId: id,
                  );
                } else {
                  nextAlbums[albumKey] = existingAlbum.copyWith(
                    trackCount: (existingAlbum.trackCount ?? 1) + 1,
                  );
                }
                if (!nextArtists.containsKey(track.artistName)) {
                  nextArtists[track.artistName] = Artist(
                    id: 'local_artist_${track.artistName}',
                    name: track.artistName,
                    sourceProviderId: id,
                  );
                }
              }
            }
            for (final audioFile in dirFiles) {
              final normAudio = p.normalize(audioFile.path).toLowerCase().replaceAll('\\', '/');
              if (cueCoveredAudioPaths.contains(normAudio)) continue;
              indexTrack(_parseFile(audioFile), folderRoot: rootDir.path);
            }
          } catch (_) {
            dirErrors++;
          }
        }
      }

      // Android Scoped Storage fallback/enrichment via MediaStore.Audio.Media
      if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
        try {
          final rawItems = await _systemChannel.invokeListMethod<dynamic>('scanMediaStoreAudio', {
            'folders': List<String>.from(libraryPaths),
          });
          if (rawItems != null) {
            for (final item in rawItems) {
              if (item is! Map) continue;
              final path = item['path']?.toString();
              if (path == null || path.isEmpty) continue;
              final ext = p.extension(path).toLowerCase();
              if (!supportedExtensions.contains(ext)) continue;

              final parsed = parseFile(File(path));
              final rawTitle = item['title']?.toString().trim();
              final rawArtist = item['artist']?.toString().trim();
              final rawAlbum = item['album']?.toString().trim();
              final durMs = (item['durationMs'] as num?)?.toInt() ?? 0;

              indexTrack(
                parsed.copyWith(
                  title: (rawTitle != null && rawTitle.isNotEmpty && rawTitle != '<unknown>') ? rawTitle : parsed.title,
                  artistName: (rawArtist != null && rawArtist.isNotEmpty && rawArtist != '<unknown>') ? rawArtist : parsed.artistName,
                  albumName: (rawAlbum != null && rawAlbum.isNotEmpty && rawAlbum != '<unknown>') ? rawAlbum : parsed.albumName,
                  durationMs: durMs > 0 ? durMs : parsed.durationMs,
                ),
              );
            }
          }
        } catch (e) {
          debugPrint('[LocalLibrary] MediaStore fallback note: $e');
        }

        // Android Scoped Storage SAF Tree traversal (works cleanly after USE THIS FOLDER -> ALLOW)
        try {
          final safItems = await SystemIntegrationService.instance.scanSafAudioFolders(
            List<String>.from(libraryPaths),
          );
          for (final item in safItems) {
            final posixPath = item['path']?.toString() ?? '';
            final docUri = item['docUri']?.toString() ?? '';
            final fileName = item['fileName']?.toString() ?? p.basename(posixPath);
            final folderPath = item['folderPath']?.toString();
            if (posixPath.isEmpty && docUri.isEmpty) continue;

            final targetPath = posixPath.isNotEmpty ? posixPath : docUri;
            final parsed = parseFile(File(targetPath));
            final lrcUri = item['lrcUri']?.toString();
            final coverUri = item['coverUri']?.toString();

            if (docUri.isNotEmpty) {
              _safDocUriByTrackId[parsed.id] = docUri;
              _safFileNameByTrackId[parsed.id] = fileName;
            }
            if (lrcUri != null && lrcUri.isNotEmpty) {
              _safLrcUriByTrackId[parsed.id] = lrcUri;
            }
            if (coverUri != null && coverUri.isNotEmpty) {
              _safCoverUriByTrackId[parsed.id] = coverUri;
            }
            indexTrack(parsed, folderRoot: folderPath);
          }
        } catch (e) {
          debugPrint('[LocalLibrary] SAF fallback note: $e');
        }
      }

      nextTracks.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      _scannedTracks
        ..clear()
        ..addAll(nextTracks);
      _albums
        ..clear()
        ..addAll(nextAlbums);
      _artists
        ..clear()
        ..addAll(nextArtists);
      if (dirErrors > 0 && _scannedTracks.isEmpty) {
        _lastScanError = 'Permission required to read one or more folders.';
      }
    } finally {
      _isScanning = false;
      revisionNotifier.value++;
    }

    return _scannedTracks.length;
  }

  static String _stablePathId(String path) {
    final norm = p.normalize(path);
    int hash = 0x811c9dc5;
    for (final code in norm.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  static Track parseFile(File file) {
    final filename = p.basenameWithoutExtension(file.path);
    final ext = p.extension(file.path).toLowerCase();
    final isLossless = losslessExtensions.contains(ext);

    // Heuristic: "Artist - Title", "01 - Artist - Title", "01 - Title", or "Title"
    String artist = 'Unknown Artist';
    String title = filename;
    String album = 'Local Audio';

    if (filename.contains(' - ')) {
      final parts = filename.split(' - ').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      final isTrackNum = parts.isNotEmpty && RegExp(r'^\d{1,3}\.?$').hasMatch(parts.first);
      if (isTrackNum && parts.length >= 3) {
        artist = parts[1];
        title = parts.sublist(2).join(' - ');
      } else if (isTrackNum && parts.length == 2) {
        title = parts[1];
      } else if (parts.length >= 2) {
        artist = parts[0];
        title = parts.sublist(1).join(' - ');
      }
    } else {
      title = filename.replaceFirst(RegExp(r'^\d{1,3}[\.\-\s]+'), '').trim();
      if (title.isEmpty) title = filename;
    }

    // Check parent directory as album name
    try {
      final parentDirName = p.basename(file.parent.path);
      if (parentDirName.isNotEmpty && parentDirName != 'Music' && parentDirName != 'opened_audio') {
        album = parentDirName;
      }
    } catch (_) {}

    // Check if sidecar cover exists (cover.jpg, folder.jpg, etc.)
    String? coverUrl;
    try {
      final parent = file.parent;
      for (final artName in const [
        'cover.jpg',
        'folder.jpg',
        'cover.png',
        'folder.png',
        'front.jpg',
        'artwork.jpg',
        'Cover.jpg',
        'Folder.jpg',
      ]) {
        final artFile = File(p.join(parent.path, artName));
        if (artFile.existsSync()) {
          coverUrl = artFile.path;
          break;
        }
      }
    } catch (_) {}

    final codec = ext.replaceFirst('.', '').toUpperCase();

    return Track(
      id: 'local_${_stablePathId(file.path)}',
      title: title,
      artistName: artist,
      albumName: album,
      durationMs: 0, // Will be read by Symphonia on load
      coverUrl: coverUrl,
      sourceProviderId: 'local',
      isLossless: isLossless,
      codec: codec,
      localPath: file.path,
    );
  }

  Track _parseFile(File file) {
    return parseFile(file);
  }

  void addManualTrack(Track track) {
    _scannedTracks.add(track);
    revisionNotifier.value++;
  }

  @override
  Future<HomeFeed> getHomeFeed() async {
    return HomeFeed(
      sections: [
        HomeSection(
          title: 'Local Music Library',
          items: _scannedTracks.take(20).toList(),
        ),
        HomeSection(
          title: 'Local Albums',
          items: _albums.values.take(10).toList(),
        ),
        HomeSection(
          title: 'Local Artists',
          items: _artists.values.take(10).toList(),
        ),
      ],
    );
  }

  @override
  Future<SearchResults> search(String query) async {
    final q = query.toLowerCase();
    final matchedTracks = _scannedTracks.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artistName.toLowerCase().contains(q) ||
          t.albumName.toLowerCase().contains(q);
    }).toList();

    final matchedAlbums = _albums.values.where((a) {
      return a.title.toLowerCase().contains(q) || a.artistName.toLowerCase().contains(q);
    }).toList();

    final matchedArtists = _artists.values.where((a) {
      return a.name.toLowerCase().contains(q);
    }).toList();

    return SearchResults(
      tracks: matchedTracks,
      albums: matchedAlbums,
      artists: matchedArtists,
    );
  }

  @override
  Future<Track> getTrack(String id) async {
    final direct = _scannedTracks.where((t) => t.id == id).firstOrNull;
    if (direct != null) return direct;
    if (_scannedTracks.isEmpty) {
      await syncFoldersAndScan(replaceExisting: false);
      final afterScan = _scannedTracks.where((t) => t.id == id).firstOrNull;
      if (afterScan != null) return afterScan;
    }
    throw Exception('Local track not found: $id');
  }

  @override
  Future<AudioStreamSource> getStream(String id, AudioQualityTier quality) async {
    final track = await getTrack(id);
    if (track.localPath == null) {
      throw Exception('Track has no local file path: $id');
    }

    String resolvedPath = track.localPath!;
    bool canReadDirectly = false;
    try {
      final f = File(resolvedPath);
      if (await f.exists()) {
        // Probe read access on Android Scoped Storage before handing path to Symphonia
        final raf = await f.open(mode: FileMode.read);
        await raf.close();
        canReadDirectly = true;
      }
    } catch (_) {}

    if (!canReadDirectly && !kIsWeb && Platform.isAndroid) {
      final safDoc = _safDocUriByTrackId[track.id];
      if (safDoc != null && safDoc.isNotEmpty) {
        final materialized = await SystemIntegrationService.instance.resolveSafAudioUri(
          safDoc,
          fileName: _safFileNameByTrackId[track.id] ?? p.basename(resolvedPath),
        );
        if (materialized != null && materialized.isNotEmpty) {
          resolvedPath = materialized;
        }
      }
    }

    final ext = p.extension(resolvedPath).toLowerCase();
    final isLossless = losslessExtensions.contains(ext);

    return AudioStreamSource(
      url: resolvedPath,
      isLocalFile: true,
      codec: ext.replaceFirst('.', ''),
      bitrateKbps: isLossless ? 1411 : 320,
      sampleRate: 44100,
      bitDepth: isLossless ? 24 : 16,
      isLossless: isLossless,
    );
  }

  @override
  Future<String?> getLyrics(String id) async {
    final track = await getTrack(id);
    if (track.localPath == null) return null;

    // Check for sidecar .lrc file: e.g. path/to/song.flac -> path/to/song.lrc
    try {
      final lrcPath = p.setExtension(track.localPath!, '.lrc');
      final lrcFile = File(lrcPath);
      if (await lrcFile.exists()) {
        return await lrcFile.readAsString();
      }
    } catch (_) {}

    if (!kIsWeb && Platform.isAndroid) {
      final safLrc = _safLrcUriByTrackId[track.id];
      if (safLrc != null && safLrc.isNotEmpty) {
        final cached = await SystemIntegrationService.instance.resolveSafAudioUri(
          safLrc,
          fileName: '${track.id}.lrc',
        );
        if (cached != null) {
          final f = File(cached);
          if (await f.exists()) {
            return await f.readAsString();
          }
        }
      }
    }
    return null;
  }

  @override
  Future<List<Track>> getRelated(String id) async {
    final track = await getTrack(id);
    return _scannedTracks
        .where((t) => t.id != id && (t.artistName == track.artistName || t.albumName == track.albumName))
        .take(10)
        .toList();
  }
}
