import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/music_models.dart';
import '../../domain/visualizer/audio_fft.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../../presentation/controllers/player_controller.dart';
import '../../presentation/widgets/visualizer/constellation_lyrics_engine.dart';
import '../../presentation/widgets/visualizer/kinetic_ambient_painters.dart';
import '../settings/app_settings.dart';
import '../theme/argon_theme.dart';
import '../theme/dynamic_theme_service.dart';
import '../widgets/argon_artwork.dart';

/// Manages the optional Windows-only native desktop widget suite
/// (Floating Synced Lyrics, Rotating Vinyl + Radial Visualizer, and Orbital Hub).
///
/// Uses a single MethodChannel to drive native Win32 layered GDI+ windows with
/// zero extra Flutter engines, paused CPU suspension, WebP-safe PNG cover
/// transcoding, and delta-only animated lyrics transitions.
class DesktopWidgetService {
  static final DesktopWidgetService instance = DesktopWidgetService._();
  DesktopWidgetService._();

  static const MethodChannel _channel =
      MethodChannel('com.argonmusic.app/windows_desktop_widget');

  PlayerController? _player;
  final AppSettings _settings = AppSettings();
  bool _attached = false;
  bool _visualizerConsumerActive = false;

  String _lastSentTrackSignature = '';
  String _lastSentLyricSignature = '';
  String _lastSentStageSignature = '';
  String _cachedStageLyricsSig = '';
  List<ConstellationPhrase> _stagePhrases = const [];
  int _lastSpectrumSentMs = 0;

  // Bounded LRU PNG-transcoded artwork cache (at most 6 entries).
  final Map<String, Uint8List> _coverCache = <String, Uint8List>{};
  final Set<String> _inFlightCoverKeys = <String>{};

  bool get _isWindows => !kIsWeb && Platform.isWindows;

  void attach(PlayerController player) {
    if (!_isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    if (_attached && identical(_player, player)) {
      _syncConfiguration();
      _lastSentTrackSignature = '';
      _syncTrackState();
      _syncLyrics(force: true);
      _syncStageFrame(force: true);
      return;
    }
    detach();
    _player = player;
    _attached = true;

    _channel.setMethodCallHandler(_handleNativeCall);
    _settings.addListener(_onSettingsChanged);
    _player!.addListener(_onPlayerChanged);
    _player!.positionNotifier.addListener(_onPositionChanged);
    DynamicThemeService().addListener(_onThemeChanged);
    VisualizerService.instance.frameNotifier.addListener(_onFftFrame);

    _syncConfiguration();
    _syncTrackState();
    _syncLyrics(force: true);
    _syncStageFrame(force: true);
    _syncVisualizerSubscription();
  }

  void detach() {
    if (!_attached) return;
    _attached = false;

    _settings.removeListener(_onSettingsChanged);
    _player?.removeListener(_onPlayerChanged);
    _player?.positionNotifier.removeListener(_onPositionChanged);
    DynamicThemeService().removeListener(_onThemeChanged);
    VisualizerService.instance.frameNotifier.removeListener(_onFftFrame);
    _releaseVisualizerConsumer();
    _channel.setMethodCallHandler(null);
    _player = null;

    if (_isWindows && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        _channel.invokeMethod('configure', <String, dynamic>{
          'enabled': false,
          'stageEnabled': false,
        });
      } catch (_) {}
    }
  }

  Future<void> resetPositions() async {
    _settings.resetDesktopWidgetPositions();
    if (!_isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      await _channel.invokeMethod('resetPositions');
      _lastSentTrackSignature = '';
      _syncTrackState();
      _syncLyrics(force: true);
    } catch (_) {}
  }

  void _onSettingsChanged() {
    _syncConfiguration();
    if (_settings.desktopWidgetEnabled || _settings.desktopStageEnabled) {
      _lastSentTrackSignature = '';
      _lastSentStageSignature = '';
      _syncTrackState();
      _syncLyrics(force: true);
      _syncStageFrame(force: true);
    }
    _syncVisualizerSubscription();
  }

  void _onThemeChanged() {
    if (!_settings.desktopWidgetEnabled && !_settings.desktopStageEnabled) return;
    _syncConfiguration();
  }

  void _onPlayerChanged() {
    _syncTrackState();
    _syncVisualizerSubscription();
    _syncLyrics(force: true);
    _rebuildStagePhrasesIfNeeded();
    _syncStageFrame(force: true);
  }

  void _onPositionChanged() {
    if (_settings.desktopWidgetEnabled && _settings.desktopWidgetLyrics) {
      _syncLyrics(force: false);
    }
    if (_settings.desktopStageEnabled) {
      _syncStageFrame(force: false);
    }
  }

  void _syncConfiguration() {
    if (!_attached || !_isWindows) return;
    final resolvedAccent = _resolveAccentArgb();
    try {
      _channel.invokeMethod('configure', <String, dynamic>{
        'enabled': _settings.desktopWidgetEnabled,
        'showLyrics': _settings.desktopWidgetLyrics,
        'showVinyl': _settings.desktopWidgetVinylVisualizer,
        'showHub': _settings.desktopWidgetNowPlayingHub,
        'alwaysOnTop': _settings.desktopWidgetAlwaysOnTop,
        'locked': _settings.desktopWidgetLocked,
        'style': _settings.desktopWidgetStyle,
        'fps': _settings.desktopWidgetFps,
        'motionBlur': _settings.desktopWidgetMotionBlur && !_settings.reduceMotion,
        'lyricsFont': _settings.desktopWidgetLyricsFont,
        'stageEnabled': _settings.desktopStageEnabled,
        'stageStyle': _settings.constellationStyle,
        'stageBackdrop': _settings.desktopStageBackdrop,
        'stageGlowBorder': _settings.constellationGlowBorder,
        'stageScale': _settings.desktopStageScale,
        'vinylScale': _settings.desktopWidgetVinylScale,
        'lyricsScale': _settings.desktopWidgetLyricsScale,
        'hubScale': _settings.desktopWidgetHubScale,
        'accentArgb': resolvedAccent,
        'lyricsX': _settings.desktopWidgetLyricsX,
        'lyricsY': _settings.desktopWidgetLyricsY,
        'vinylX': _settings.desktopWidgetVinylX,
        'vinylY': _settings.desktopWidgetVinylY,
        'hubX': _settings.desktopWidgetHubX,
        'hubY': _settings.desktopWidgetHubY,
      });
    } catch (_) {}
  }

  void _rebuildStagePhrasesIfNeeded() {
    final player = _player;
    if (player == null) return;
    final lyrics = player.lyricsData;
    final track = player.currentTrack;
    final sig =
        '${track?.id ?? ''}|${lyrics?.trackId ?? ''}|${lyrics?.lines.length ?? 0}|${lyrics?.isSynced ?? false}';
    if (sig == _cachedStageLyricsSig) return;
    _cachedStageLyricsSig = sig;
    if (lyrics != null && lyrics.isSynced && lyrics.lines.isNotEmpty) {
      _stagePhrases = ConstellationLyricsEngine.buildPhrases(
        lyrics,
        trackDurationMs: player.durationMs > 0
            ? player.durationMs
            : (track?.durationMs ?? 0),
      );
    } else {
      _stagePhrases = const [];
    }
  }

  void _syncStageFrame({required bool force}) {
    final player = _player;
    if (player == null || !_settings.desktopStageEnabled) return;
    _rebuildStagePhrasesIfNeeded();
    final posMs = player.positionNotifier.value;
    final frame = ConstellationLyricsEngine.evaluateAt(
      _stagePhrases,
      posMs,
      offsetMs: player.lyricsOffsetMs,
    );
    final phrase = frame.phrase;
    final phraseIdx = phrase?.phraseIndex ?? -1;
    final sig = '$phraseIdx|${frame.activeNodeIndex}|${_settings.constellationStyle}|${_settings.desktopStageBackdrop}';
    if (!force && sig == _lastSentStageSignature) return;
    _lastSentStageSignature = sig;

    try {
      if (phrase == null || frame.activeNodeIndex < 0) {
        _channel.invokeMethod('updateStageFrame', <String, dynamic>{
          'phraseIndex': -1,
          'activeIndex': -1,
          'prevIndex': -1,
          'words': const <String>[],
          'symbols': const <String>[],
          'xs': const <double>[],
          'ys': const <double>[],
          'emph': const <int>[],
          'lines': const <int>[],
          'edgesFrom': const <int>[],
          'edgesTo': const <int>[],
          'edgesSec': const <int>[],
        });
        return;
      }
      _channel.invokeMethod('updateStageFrame', <String, dynamic>{
        'phraseIndex': phrase.phraseIndex,
        'activeIndex': frame.activeNodeIndex,
        'prevIndex': frame.previousNodeIndex,
        'words': phrase.nodes.map((n) => n.text).toList(growable: false),
        'symbols': phrase.nodes
            .map((n) => KineticSymbolMatcher.symbolForWord(n.text) ?? '')
            .toList(growable: false),
        'xs': phrase.nodes.map((n) => n.xNorm).toList(growable: false),
        'ys': phrase.nodes.map((n) => n.yNorm).toList(growable: false),
        'emph': phrase.nodes.map((n) => n.isEmphasized ? 1 : 0).toList(growable: false),
        'lines': phrase.nodes.map((n) => n.lineIndex).toList(growable: false),
        'edgesFrom': phrase.edges.map((e) => e.fromIndex).toList(growable: false),
        'edgesTo': phrase.edges.map((e) => e.toIndex).toList(growable: false),
        'edgesSec': phrase.edges.map((e) => e.isSecondary ? 1 : 0).toList(growable: false),
      });
    } catch (_) {}
  }

  int _resolveAccentArgb() {
    try {
      final theme = ArgonTheme.resolveTheme(settings: _settings);
      return theme.accent.toARGB32();
    } catch (_) {
      return 0xFFEC4899;
    }
  }

  void _syncVisualizerSubscription() {
    final player = _player;
    final shouldCapture = _attached &&
        player != null &&
        ((_settings.desktopWidgetEnabled && _settings.desktopWidgetVinylVisualizer) ||
            _settings.desktopStageEnabled) &&
        player.isPlaying;

    if (shouldCapture && !_visualizerConsumerActive) {
      _visualizerConsumerActive = true;
      VisualizerService.instance.setKeepAliveInBackground(true);
      VisualizerService.instance.addConsumer();
    } else if (!shouldCapture && _visualizerConsumerActive) {
      _releaseVisualizerConsumer();
    }
  }

  void _releaseVisualizerConsumer() {
    if (!_visualizerConsumerActive) return;
    _visualizerConsumerActive = false;
    VisualizerService.instance.setKeepAliveInBackground(false);
    VisualizerService.instance.removeConsumer();
  }

  void _syncLyrics({required bool force}) {
    final player = _player;
    if (player == null || !_settings.desktopWidgetEnabled || !_settings.desktopWidgetLyrics) {
      return;
    }

    String prevText = '';
    String curText = '';
    String nextText = '';
    int lineIdx = -1;

    final lyrics = player.lyricsData;
    final idx = player.activeLyricLineIndex;
    if (lyrics != null && lyrics.lines.isNotEmpty) {
      if (idx >= 0 && idx < lyrics.lines.length) {
        lineIdx = idx;
        curText = lyrics.lines[idx].text.trim();
        if (idx - 1 >= 0) {
          prevText = lyrics.lines[idx - 1].text.trim();
        }
        if (idx + 1 < lyrics.lines.length) {
          nextText = lyrics.lines[idx + 1].text.trim();
        }
      } else {
        // Before first synced line or intro
        nextText = lyrics.lines.first.text.trim();
        if (player.currentTrack != null) {
          curText = player.currentTrack!.title;
        }
      }
    } else if (player.currentTrack != null) {
      prevText = player.currentTrack!.artistName;
      curText = player.currentTrack!.title;
    }

    final signature = '$lineIdx|$prevText|$curText|$nextText';
    if (!force && signature == _lastSentLyricSignature) return;
    _lastSentLyricSignature = signature;
    try {
      _channel.invokeMethod('updateLyrics', <String, dynamic>{
        'prevLine': prevText,
        'line': curText,
        'nextLine': nextText,
        'lineIndex': lineIdx,
      });
    } catch (_) {}
  }

  void _syncTrackState() {
    final player = _player;
    if (player == null || (!_settings.desktopWidgetEnabled && !_settings.desktopStageEnabled)) return;

    final track = player.currentTrack;
    final queue = player.queue;
    final qIdx = player.queueIndex;
    Track? nextTrack;
    if (qIdx >= 0 && (qIdx + 1) < queue.length) {
      nextTrack = queue[qIdx + 1];
    }

    final covKey = _coverKeyFor(track);
    final nextCovKey = _coverKeyFor(nextTrack);
    final curBytes = covKey.isNotEmpty ? _coverCache[covKey] : null;
    final nextBytes = nextCovKey.isNotEmpty ? _coverCache[nextCovKey] : null;
    final signature =
        '${player.isPlaying}|${track?.id ?? ''}|${track?.title ?? ''}|$covKey:${curBytes != null}|${nextTrack?.id ?? ''}|$nextCovKey:${nextBytes != null}';

    if (signature == _lastSentTrackSignature) return;
    _lastSentTrackSignature = signature;

    try {
      _channel.invokeMethod('updateTrack', <String, dynamic>{
        'isPlaying': player.isPlaying,
        'trackId': track?.id ?? '',
        'title': track?.title ?? 'ArgonMusic',
        'artist': track?.artistName ?? 'No track playing',
        'nextTitle': nextTrack?.title ?? '',
        'nextArtist': nextTrack?.artistName ?? '',
        'coverKey': covKey,
        'nextCoverKey': nextCovKey,
        if (curBytes != null) 'coverBytes': curBytes,
        if (nextBytes != null) 'nextCoverBytes': nextBytes,
      });
    } catch (_) {}

    if (track != null && covKey.isNotEmpty && curBytes == null) {
      _ensureCoverLoaded(track, covKey);
    }
    if (nextTrack != null && nextCovKey.isNotEmpty && nextBytes == null) {
      _ensureCoverLoaded(nextTrack, nextCovKey);
    }
  }

  static String _coverKeyFor(Track? t) {
    if (t == null) return '';
    if (t.coverUrl != null && t.coverUrl!.trim().isNotEmpty) {
      return ArtworkUtils.getHighResUrl(t.coverUrl, targetSize: 512);
    }
    return '';
  }

  Future<void> _ensureCoverLoaded(Track track, String covKey) async {
    if (_inFlightCoverKeys.contains(covKey) || _coverCache.containsKey(covKey)) {
      return;
    }
    _inFlightCoverKeys.add(covKey);
    try {
      Uint8List? rawBytes;
      final candidates = <String>[];
      final rawUrl = track.coverUrl?.trim() ?? '';
      if (rawUrl.isNotEmpty) {
        final hiRes = ArtworkUtils.getHighResUrl(rawUrl, targetSize: 512);
        if (hiRes.isNotEmpty) candidates.add(hiRes);
        for (final fb in ArtworkUtils.getFallbackUrlChain(hiRes)) {
          if (!candidates.contains(fb)) candidates.add(fb);
        }
        if (!candidates.contains(rawUrl)) candidates.add(rawUrl);
      }

      for (final url in candidates) {
        if (url.startsWith('http://') || url.startsWith('https://')) {
          rawBytes = await _fetchBytesBounded(Uri.parse(url));
        } else if (url.startsWith('file://')) {
          final f = File(Uri.parse(url).toFilePath());
          if (f.existsSync()) {
            rawBytes = await f.readAsBytes();
          }
        } else {
          final f = File(url);
          if (f.existsSync()) {
            rawBytes = await f.readAsBytes();
          }
        }
        if (rawBytes != null && rawBytes.isNotEmpty) break;
      }

      if (rawBytes != null && rawBytes.isNotEmpty) {
        // Transcode WebP/JPEG/PNG -> PNG once so Win32 GDI+ loads every cover reliably.
        final targetDim = _settings.desktopStageEnabled ? 512 : 256;
        final pngBytes = await _transcodeToPng(rawBytes, targetDim) ?? rawBytes;
        if (_coverCache.length >= 6) {
          _coverCache.remove(_coverCache.keys.first);
        }
        _coverCache[covKey] = pngBytes;
        _lastSentTrackSignature = '';
        if (_attached && (_settings.desktopWidgetEnabled || _settings.desktopStageEnabled)) {
          _syncTrackState();
        }
      }
    } catch (_) {
    } finally {
      _inFlightCoverKeys.remove(covKey);
    }
  }

  Future<Uint8List?> _transcodeToPng(Uint8List rawBytes, int dim) async {
    try {
      final codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: dim,
        targetHeight: dim,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _fetchBytesBounded(Uri uri) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      );
      final resp = await req.close().timeout(const Duration(seconds: 6));
      if (resp.statusCode != HttpStatus.ok) return null;
      final builder = BytesBuilder(copy: false);
      int total = 0;
      const maxBytes = 4 * 1024 * 1024;
      await for (final chunk in resp) {
        total += chunk.length;
        if (total > maxBytes) return null;
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _onFftFrame() {
    final player = _player;
    if (!_attached ||
        player == null ||
        !player.isPlaying ||
        (!(_settings.desktopWidgetEnabled && _settings.desktopWidgetVinylVisualizer) &&
            !_settings.desktopStageEnabled)) {
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final minIntervalMs = (1000 / _settings.desktopWidgetFps.clamp(10, 60)).round();
    if (now - _lastSpectrumSentMs < minIntervalMs) {
      return;
    }
    _lastSpectrumSentMs = now;

    final FftFrame frame = VisualizerService.instance.frameNotifier.value;
    final srcBars = frame.bands;
    final packed = Uint8List(48);
    if (srcBars.isNotEmpty) {
      for (int i = 0; i < 48; i++) {
        final srcIdx = ((i * srcBars.length) / 48).floor().clamp(0, srcBars.length - 1);
        final raw = srcBars[srcIdx].clamp(0.0, 1.0);
        // Perceptual boost so mid/low spectrum bars fill out boldly like desktop visualizers.
        final boosted = (raw > 0.01 ? (0.14 + raw * 1.45) : 0.0).clamp(0.0, 1.0);
        packed[i] = (boosted * 255.0).round().clamp(0, 255);
      }
    }

    try {
      _channel.invokeMethod('updateSpectrum', <String, dynamic>{
        'bars': packed,
        'beat': frame.beatIntensity.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    final args = call.arguments;
    if (call.method == 'onPositionsChanged' && args is Map) {
      _settings.setDesktopWidgetPositions(
        lyricsX: (args['lyricsX'] as num?)?.toInt(),
        lyricsY: (args['lyricsY'] as num?)?.toInt(),
        vinylX: (args['vinylX'] as num?)?.toInt(),
        vinylY: (args['vinylY'] as num?)?.toInt(),
        hubX: (args['hubX'] as num?)?.toInt(),
        hubY: (args['hubY'] as num?)?.toInt(),
      );
      return null;
    }

    if (call.method == 'onWidgetAction' && args is Map) {
      final action = args['action'] as String? ?? '';
      switch (action) {
        case 'playPause':
          _player?.togglePlayPause();
          break;
        case 'next':
          _player?.next();
          break;
        case 'previous':
          _player?.previous();
          break;
        case 'focusApp':
          try {
            await _channel.invokeMethod('focusMainApp');
          } catch (_) {}
          break;
        case 'cycleStyle':
          const styles = ['neon_pink', 'match_theme', 'cyan_ice'];
          final idx = styles.indexOf(_settings.desktopWidgetStyle);
          _settings.setDesktopWidgetStyle(styles[(idx + 1) % styles.length]);
          break;
        case 'toggleVisuals':
          final anyExtraOn = _settings.desktopWidgetLyrics || _settings.desktopWidgetVinylVisualizer;
          _settings.setDesktopWidgetLyrics(!anyExtraOn);
          _settings.setDesktopWidgetVinylVisualizer(!anyExtraOn);
          break;
        case 'toggleLock':
          _settings.setDesktopWidgetLocked(!_settings.desktopWidgetLocked);
          break;
        case 'close':
          _settings.setDesktopWidgetEnabled(false);
          break;
      }
    }
    return null;
  }
}
