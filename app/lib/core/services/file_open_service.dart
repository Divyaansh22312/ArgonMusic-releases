import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../domain/models/music_models.dart';
import '../../domain/providers/local_library_provider.dart';
import '../../domain/remote/phone_remote_service.dart';
import '../../domain/services/spotify_import_service.dart';
import '../../presentation/controllers/player_controller.dart';

enum MusicLinkKind {
  youtubeTrack,
  youtubePlaylist,
  spotifyTrack,
  spotifyPlaylist,
  spotifyAlbum,
  unknown,
}

class ParsedMusicLink {
  final MusicLinkKind kind;
  final String rawUrl;
  final String? trackId;
  final String? playlistId;

  const ParsedMusicLink({
    required this.kind,
    required this.rawUrl,
    this.trackId,
    this.playlistId,
  });
}

/// Service responsible for receiving and playing external audio files AND external
/// music links (YouTube Music, YouTube, Spotify tracks/playlists) opened via
/// system "Open with..." / Share intents or Windows CLI arguments.
class FileOpenService {
  static final FileOpenService _instance = FileOpenService._internal();
  factory FileOpenService() => _instance;
  FileOpenService._internal();

  static FileOpenService get instance => _instance;

  static const MethodChannel _channel = MethodChannel('com.argonmusic.app/file_open');
  PlayerController? _controller;
  String? _pendingCliPath;
  String? _pendingDeepLink;
  String? _lastPlayedPath;
  DateTime? _lastPlayedTime;
  String? _lastDeepLink;
  DateTime? _lastDeepLinkTime;

  /// Fired when an `argonremote://` QR deep link arrives so the shell opens PhoneRemoteSheet.
  final ValueNotifier<String?> incomingPhoneRemoteUri = ValueNotifier<String?>(null);

  /// Pure URL parser for YouTube Music, YouTube, and Spotify track/playlist links.
  static ParsedMusicLink parseMusicUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) {
      return ParsedMusicLink(kind: MusicLinkKind.unknown, rawUrl: trimmed);
    }

    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();

    // YouTube / YouTube Music
    if (host == 'youtu.be') {
      final vid = segments.isNotEmpty ? segments.first : null;
      final list = uri.queryParameters['list'];
      if (vid != null && vid.isNotEmpty) {
        return ParsedMusicLink(
          kind: MusicLinkKind.youtubeTrack,
          rawUrl: trimmed,
          trackId: vid,
          playlistId: list,
        );
      }
    }
    if (host.endsWith('youtube.com')) {
      final v = uri.queryParameters['v'];
      final list = uri.queryParameters['list'];
      if (v != null && v.isNotEmpty) {
        return ParsedMusicLink(
          kind: MusicLinkKind.youtubeTrack,
          rawUrl: trimmed,
          trackId: v,
          playlistId: list,
        );
      }
      if (list != null && list.isNotEmpty) {
        return ParsedMusicLink(
          kind: MusicLinkKind.youtubePlaylist,
          rawUrl: trimmed,
          playlistId: list,
        );
      }
      if (segments.length >= 2 && segments[0] == 'browse' && segments[1].startsWith('VL')) {
        return ParsedMusicLink(
          kind: MusicLinkKind.youtubePlaylist,
          rawUrl: trimmed,
          playlistId: segments[1].substring(2),
        );
      }
    }

    // Spotify
    if (host.endsWith('spotify.com') || host == 'spotify.link' || host == 'spoti.fi') {
      // Strip optional locale segment like /intl-en/track/...
      final filtered = segments.where((s) => !s.startsWith('intl-')).toList();
      if (filtered.length >= 2) {
        final kindSeg = filtered[0].toLowerCase();
        final id = filtered[1];
        if (kindSeg == 'track') {
          return ParsedMusicLink(kind: MusicLinkKind.spotifyTrack, rawUrl: trimmed, trackId: id);
        }
        if (kindSeg == 'playlist') {
          return ParsedMusicLink(kind: MusicLinkKind.spotifyPlaylist, rawUrl: trimmed, playlistId: id);
        }
        if (kindSeg == 'album') {
          return ParsedMusicLink(kind: MusicLinkKind.spotifyAlbum, rawUrl: trimmed, playlistId: id);
        }
      }
    }

    return ParsedMusicLink(kind: MusicLinkKind.unknown, rawUrl: trimmed);
  }

  /// Captures file paths or music URLs passed on command line arguments.
  void setInitialPathFromArgs(List<String> args) {
    if (args.isEmpty) return;
    for (final arg in args) {
      if (arg.trim().isEmpty) continue;
      if (arg.startsWith('-')) continue;
      final cleaned = arg.replaceAll('"', '').trim();
      if (cleaned.startsWith('http://') ||
          cleaned.startsWith('https://') ||
          cleaned.startsWith('argonremote://') ||
          cleaned.startsWith('argonmusic://')) {
        _pendingDeepLink = cleaned;
        break;
      }
      final file = File(cleaned);
      if (file.existsSync()) {
        _pendingCliPath = file.absolute.path;
        break;
      }
    }
  }

  /// Attaches the authoritative PlayerController to receive playback requests.
  void attach(PlayerController controller) {
    _controller = controller;

    if (_pendingCliPath != null) {
      final path = _pendingCliPath!;
      _pendingCliPath = null;
      _playFilePath(path);
    }
    if (_pendingDeepLink != null) {
      final url = _pendingDeepLink!;
      _pendingDeepLink = null;
      unawaited(handleMusicUrl(url));
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onFileOpen') {
        final data = call.arguments;
        if (data is Map) {
          final path = data['path']?.toString();
          final name = data['name']?.toString();
          if (path != null && path.isNotEmpty) {
            _playFilePath(path, overrideTitle: name);
          }
        }
      } else if (call.method == 'onDeepLink') {
        final url = call.arguments?.toString();
        if (url != null && url.isNotEmpty) {
          unawaited(handleMusicUrl(url));
        }
      }
    });

    _checkInitialPlatformFile();
    _checkInitialDeepLink();
  }

  void detach() {
    _controller = null;
    _channel.setMethodCallHandler(null);
  }

  Future<void> _checkInitialPlatformFile() async {
    try {
      final data = await _channel.invokeMethod<dynamic>('getInitialFile');
      if (data != null && data is Map) {
        final path = data['path']?.toString();
        final name = data['name']?.toString();
        if (path != null && path.isNotEmpty) {
          _playFilePath(path, overrideTitle: name);
        }
      }
    } catch (_) {}
  }

  Future<void> _checkInitialDeepLink() async {
    try {
      final url = await _channel.invokeMethod<dynamic>('getInitialDeepLink');
      if (url is String && url.trim().isNotEmpty) {
        await handleMusicUrl(url);
      }
    } catch (_) {}
  }

  /// Resolves an external YouTube Music / YouTube / Spotify URL and starts playback in ArgonMusic.
  Future<bool> handleMusicUrl(String rawUrl) async {
    final controller = _controller;
    if (controller == null) {
      _pendingDeepLink = rawUrl;
      return false;
    }

    final now = DateTime.now();
    if (_lastDeepLink == rawUrl &&
        _lastDeepLinkTime != null &&
        now.difference(_lastDeepLinkTime!).inMilliseconds < 2000) {
      return false;
    }
    _lastDeepLink = rawUrl;
    _lastDeepLinkTime = now;

    try {
      String effectiveUrl = rawUrl.trim();
      final lower = effectiveUrl.toLowerCase();

      // Handle scanned Phone Remote QR deep links (`argonremote://v1?sid=...`)
      if (lower.startsWith('argonremote://')) {
        final parsedRemote = PhoneRemotePairingUri.parse(effectiveUrl);
        if (parsedRemote != null) {
          incomingPhoneRemoteUri.value = effectiveUrl;
          unawaited(PhoneRemoteService.instance.connectAsRemote(effectiveUrl));
          return true;
        }
        return false;
      }

      // Handle Argon QR Connect shared tracks (`argonmusic://share?type=track&id=...`)
      if (lower.startsWith('argonmusic://')) {
        final uri = Uri.tryParse(effectiveUrl);
        if (uri != null && uri.host.toLowerCase() == 'share') {
          final type = uri.queryParameters['type'] ?? 'track';
          final id = uri.queryParameters['id']?.trim() ?? '';
          if (type == 'track' && id.isNotEmpty) {
            final t = Track(
              id: id,
              title: uri.queryParameters['title'] ?? 'Shared Track',
              artistName: uri.queryParameters['artist'] ?? 'ArgonMusic',
              albumName: uri.queryParameters['album'] ?? '',
              durationMs: 0,
              coverUrl: uri.queryParameters['cover'],
              sourceProviderId: 'youtube',
            );
            await controller.playTrackItem(t);
            return true;
          }
        }
        return false;
      }

      if (lower.contains('spotify.link') || lower.contains('spoti.fi')) {
        effectiveUrl = await SpotifyImportService(repository: controller.repository)
            .resolveShortLinkIfNeeded(effectiveUrl);
      }

      final parsed = parseMusicUrl(effectiveUrl);
      switch (parsed.kind) {
        case MusicLinkKind.youtubeTrack:
          final vid = parsed.trackId!;
          Track targetTrack = Track(
            id: vid,
            title: 'Loading track...',
            artistName: 'YouTube Music',
            albumName: '',
            durationMs: 0,
            coverUrl: 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
            sourceProviderId: 'youtube',
          );
          // Fetch authentic title/author via public oEmbed so UI shows real metadata immediately
          try {
            final oembed = await http
                .get(Uri.parse('https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=$vid&format=json'))
                .timeout(const Duration(seconds: 4));
            if (oembed.statusCode == 200) {
              final map = jsonDecode(oembed.body) as Map<String, dynamic>;
              final title = map['title']?.toString().trim();
              final author = map['author_name']?.toString().trim();
              final thumb = map['thumbnail_url']?.toString().trim();
              targetTrack = targetTrack.copyWith(
                title: (title != null && title.isNotEmpty) ? title : targetTrack.title,
                artistName: (author != null && author.isNotEmpty)
                    ? author.replaceAll(' - Topic', '')
                    : targetTrack.artistName,
                coverUrl: (thumb != null && thumb.isNotEmpty) ? thumb : targetTrack.coverUrl,
              );
            }
          } catch (_) {}
          await controller.playTrackItem(targetTrack);
          return true;

        case MusicLinkKind.youtubePlaylist:
          final listId = parsed.playlistId!;
          final tracks = await controller.repository.youtubeProvider.getPlaylistTracks(listId);
          if (tracks.isNotEmpty) {
            await controller.playQueue(
              tracks,
              context: const PlaybackContext(
                title: 'Opened Playlist',
                type: PlaybackContextType.playlist,
              ),
            );
            return true;
          }
          return false;

        case MusicLinkKind.spotifyTrack:
          // Resolve title via Spotify public oEmbed endpoint -> search & play in ArgonMusic
          final oembedResp = await http
              .get(Uri.parse('https://open.spotify.com/oembed?url=${Uri.encodeQueryComponent(effectiveUrl)}'))
              .timeout(const Duration(seconds: 5));
          if (oembedResp.statusCode == 200) {
            final data = jsonDecode(oembedResp.body) as Map<String, dynamic>;
            final title = data['title']?.toString().trim() ?? '';
            if (title.isNotEmpty) {
              final search = await controller.repository.unifiedSearch(title);
              if (search.tracks.isNotEmpty) {
                await controller.playTrackItem(search.tracks.first);
                return true;
              }
            }
          }
          return false;

        case MusicLinkKind.spotifyPlaylist:
        case MusicLinkKind.spotifyAlbum:
          final importer = SpotifyImportService(repository: controller.repository);
          final plData = await importer.fetchPlaylist(effectiveUrl);
          final matchedTracks = <Track>[];
          for (final raw in plData.tracks.take(25)) {
            final match = await importer.matchTrack(raw);
            if (match.matchedTrack != null) {
              matchedTracks.add(match.matchedTrack!);
            }
            if (matchedTracks.length == 1) {
              // Start playing immediately once the first song resolves!
              unawaited(controller.playTrackItem(matchedTracks.first));
            }
          }
          if (matchedTracks.length > 1) {
            for (final t in matchedTracks.skip(1)) {
              controller.addToQueue(t);
            }
          }
          return matchedTracks.isNotEmpty;

        case MusicLinkKind.unknown:
          return false;
      }
    } catch (e) {
      debugPrint('[FileOpenService] Error handling music URL $rawUrl: $e');
      return false;
    }
  }

  @visibleForTesting
  Future<void> playFilePath(String path, {String? overrideTitle}) =>
      _playFilePath(path, overrideTitle: overrideTitle);

  Future<void> _playFilePath(String path, {String? overrideTitle}) async {
    final normalized = p.normalize(path);
    final now = DateTime.now();
    if (_lastPlayedPath == normalized &&
        _lastPlayedTime != null &&
        now.difference(_lastPlayedTime!).inMilliseconds < 1500) {
      return;
    }
    _lastPlayedPath = normalized;
    _lastPlayedTime = now;

    final controller = _controller;
    if (controller == null) return;

    try {
      final file = File(normalized);
      if (!await file.exists()) return;

      var track = LocalLibraryProvider.parseFile(file);
      if (overrideTitle != null && overrideTitle.isNotEmpty) {
        if (track.title == file.uri.pathSegments.last || track.title.isEmpty) {
          track = track.copyWith(title: overrideTitle);
        }
      }

      await controller.playTrackItem(track);
    } catch (e) {
      debugPrint('[FileOpenService] Error playing file $normalized: $e');
    }
  }
}
