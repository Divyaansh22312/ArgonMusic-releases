import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../models/music_models.dart';
import '../models/quality_tier.dart';
import 'music_provider.dart';

class SubsonicProvider implements MusicProvider {
  @override
  String get id => 'subsonic';

  @override
  String get displayName => 'Subsonic / Navidrome';

  @override
  bool isEnabled = false;

  String serverUrl;
  String username;
  String password;
  final http.Client _client;

  SubsonicProvider({
    this.serverUrl = 'http://127.0.0.1:4533',
    this.username = '',
    this.password = '',
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> _buildAuthParams() {
    final salt = _generateSalt(12);
    final token = md5.convert(utf8.encode('$password$salt')).toString();
    return {
      'u': username,
      't': token,
      's': salt,
      'v': '1.16.1',
      'c': 'argonmusic',
      'f': 'json',
    };
  }

  String _generateSalt(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  Uri _buildUri(String endpoint, [Map<String, String>? additionalParams]) {
    var base = serverUrl.trim();
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final params = _buildAuthParams();
    if (additionalParams != null) {
      params.addAll(additionalParams);
    }
    return Uri.parse('$base/rest/$endpoint.view').replace(queryParameters: params);
  }

  @override
  Future<bool> initialize() async {
    if (serverUrl.isEmpty || username.isEmpty) {
      isEnabled = false;
      return false;
    }

    try {
      final uri = _buildUri('ping');
      final resp = await _client.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final subResp = data['subsonic-response'];
        isEnabled = subResp != null && subResp['status'] == 'ok';
        return isEnabled;
      }
    } catch (_) {
      isEnabled = false;
    }
    return false;
  }

  @override
  Future<HomeFeed> getHomeFeed() async {
    final recentUri = _buildUri('getAlbumList2', {'type': 'recent', 'size': '12'});
    final frequentUri = _buildUri('getAlbumList2', {'type': 'frequent', 'size': '12'});

    final List<HomeSection> sections = [];

    try {
      final recentResp = await _client.get(recentUri);
      if (recentResp.statusCode == 200) {
        final data = jsonDecode(recentResp.body);
        final albums = _parseAlbums(data['subsonic-response']?['albumList2']?['album']);
        if (albums.isNotEmpty) {
          sections.add(HomeSection(title: 'Recently Added on Server', items: albums));
        }
      }

      final freqResp = await _client.get(frequentUri);
      if (freqResp.statusCode == 200) {
        final data = jsonDecode(freqResp.body);
        final albums = _parseAlbums(data['subsonic-response']?['albumList2']?['album']);
        if (albums.isNotEmpty) {
          sections.add(HomeSection(title: 'Frequently Played', items: albums));
        }
      }
    } catch (_) {}

    return HomeFeed(sections: sections);
  }

  List<Album> _parseAlbums(dynamic albumList) {
    if (albumList is! List) return [];
    return albumList.map((a) {
      final coverId = a['coverArt'] as String?;
      return Album(
        id: 'subsonic_album_${a['id']}',
        title: a['name'] as String? ?? 'Unknown Album',
        artistName: a['artist'] as String? ?? 'Unknown Artist',
        coverUrl: coverId != null ? _buildUri('getCoverArt', {'id': coverId, 'size': '300'}).toString() : null,
        releaseYear: a['year'] as int?,
        trackCount: a['songCount'] as int?,
        sourceProviderId: id,
      );
    }).toList();
  }

  @override
  Future<SearchResults> search(String query) async {
    final uri = _buildUri('search3', {
      'query': query,
      'songCount': '20',
      'albumCount': '10',
      'artistCount': '10',
    });

    try {
      final resp = await _client.get(uri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final result = data['subsonic-response']?['searchResult3'];
        if (result == null) return const SearchResults();

        final songs = (result['song'] as List? ?? []).map((s) => _parseSong(s)).toList();
        final albums = _parseAlbums(result['album']);
        final artists = (result['artist'] as List? ?? []).map((a) {
          return Artist(
            id: 'subsonic_artist_${a['id']}',
            name: a['name'] as String? ?? 'Unknown Artist',
            sourceProviderId: id,
          );
        }).toList();

        return SearchResults(tracks: songs, albums: albums, artists: artists);
      }
    } catch (_) {}

    return const SearchResults();
  }

  Track _parseSong(dynamic s) {
    final coverId = s['coverArt'] as String?;
    final suffix = (s['suffix'] as String? ?? '').toLowerCase();
    final isLossless = suffix == 'flac' || suffix == 'alac' || suffix == 'wav';

    return Track(
      id: s['id'].toString(),
      title: s['title'] as String? ?? 'Unknown Title',
      artistName: s['artist'] as String? ?? 'Unknown Artist',
      albumName: s['album'] as String? ?? 'Unknown Album',
      durationMs: ((s['duration'] as int? ?? 0) * 1000),
      coverUrl: coverId != null ? _buildUri('getCoverArt', {'id': coverId, 'size': '300'}).toString() : null,
      sourceProviderId: id,
      isLossless: isLossless,
      codec: suffix.toUpperCase(),
      bitrateKbps: s['bitRate'] as int?,
      sampleRate: s['samplingRate'] as int?,
      bitDepth: s['bitDepth'] as int?,
    );
  }

  @override
  Future<Track> getTrack(String songId) async {
    final uri = _buildUri('getSong', {'id': songId});
    final resp = await _client.get(uri);
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      final song = data['subsonic-response']?['song'];
      if (song != null) {
        return _parseSong(song);
      }
    }
    throw Exception('Track not found on Subsonic server: $songId');
  }

  @override
  Future<AudioStreamSource> getStream(String songId, AudioQualityTier quality) async {
    final params = <String, String>{'id': songId};

    bool isLossless = false;
    String codec = 'mp3';
    int bitrate = 320;

    if (quality == AudioQualityTier.lossless) {
      params['format'] = 'raw'; // Bit-perfect bypass!
      isLossless = true;
      codec = 'flac';
      bitrate = 1411;
    } else {
      switch (quality) {
        case AudioQualityTier.low:
          params['maxBitRate'] = '64';
          params['format'] = 'opus';
          bitrate = 64;
          codec = 'opus';
          break;
        case AudioQualityTier.medium:
          params['maxBitRate'] = '128';
          params['format'] = 'mp3';
          bitrate = 128;
          codec = 'mp3';
          break;
        case AudioQualityTier.high:
          params['maxBitRate'] = '256';
          params['format'] = 'mp3';
          bitrate = 256;
          codec = 'mp3';
          break;
        case AudioQualityTier.ultra:
          params['maxBitRate'] = '320';
          params['format'] = 'mp3';
          bitrate = 320;
          codec = 'mp3';
          break;
        case AudioQualityTier.lossless:
          params['format'] = 'raw';
          isLossless = true;
          codec = 'flac';
          break;
      }
    }

    final streamUri = _buildUri('stream', params);
    return AudioStreamSource(
      url: streamUri.toString(),
      isLocalFile: false,
      codec: codec,
      bitrateKbps: bitrate,
      sampleRate: 44100,
      bitDepth: isLossless ? 24 : 16,
      isLossless: isLossless,
    );
  }

  @override
  Future<String?> getLyrics(String songId) async {
    // 1. Try OpenSubsonic structured lyrics
    try {
      final structuredUri = _buildUri('getLyricsBySongId', {'id': songId, 'enhanced': 'true'});
      final resp = await _client.get(structuredUri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final list = data['subsonic-response']?['lyricsList']?['structuredLyrics'] as List?;
        if (list != null && list.isNotEmpty) {
          final first = list.first;
          final lines = first['line'] as List?;
          if (lines != null) {
            final buffer = StringBuffer();
            for (final line in lines) {
              final startMs = line['start'] as int? ?? 0;
              final val = line['value'] as String? ?? '';
              final min = (startMs ~/ 60000).toString().padLeft(2, '0');
              final sec = ((startMs % 60000) ~/ 1000).toString().padLeft(2, '0');
              final centi = ((startMs % 1000) ~/ 10).toString().padLeft(2, '0');
              buffer.writeln('[$min:$sec.$centi]$val');
            }
            return buffer.toString();
          }
        }
      }
    } catch (_) {}

    // 2. Fall back to standard getLyrics
    try {
      final track = await getTrack(songId);
      final legacyUri = _buildUri('getLyrics', {'artist': track.artistName, 'title': track.title});
      final resp = await _client.get(legacyUri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        return data['subsonic-response']?['lyrics']?['value'] as String?;
      }
    } catch (_) {}

    return null;
  }

  @override
  Future<List<Track>> getRelated(String songId) async {
    final uri = _buildUri('getSimilarSongs2', {'id': songId, 'count': '15'});
    try {
      final resp = await _client.get(uri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final songs = data['subsonic-response']?['similarSongs2']?['song'] as List?;
        if (songs != null) {
          return songs.map((s) => _parseSong(s)).toList();
        }
      }
    } catch (_) {}
    return [];
  }
}
