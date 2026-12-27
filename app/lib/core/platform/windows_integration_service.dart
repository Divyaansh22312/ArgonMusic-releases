import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/music_models.dart';
import '../../presentation/controllers/player_controller.dart';
import '../settings/app_settings.dart';
import '../widgets/argon_artwork.dart';

/// Taskbar progress bar visual states (ITaskbarList3 flags).
enum TaskbarProgressState {
  noProgress(0),
  indeterminate(1),
  normal(2),
  error(4),
  paused(8);

  final int value;
  const TaskbarProgressState(this.value);
}

/// Taskbar overlay icon states.
enum TaskbarOverlayState {
  none(0),
  playing(1),
  paused(2);

  final int value;
  const TaskbarOverlayState(this.value);
}

/// Enterprise-grade Windows Taskbar and Media Integration Service.
///
/// Implements:
/// - Windows Taskbar Thumbnail Toolbar buttons (Previous, Play/Pause, Next)
/// - Taskbar Progress Bar (playback progress and download progress when downloading)
/// - Taskbar Overlay Icons (Playing green glyph, Paused amber glyph)
/// - System Media Transport Controls (SMTC) with artwork, title, artist, album, live timeline, and seeking
/// - Windows Jump List with recent tracks and quick actions
class WindowsIntegrationService extends ChangeNotifier {
  static final WindowsIntegrationService _instance = WindowsIntegrationService._internal();
  factory WindowsIntegrationService() => _instance;
  WindowsIntegrationService._internal();

  static WindowsIntegrationService get instance => _instance;

  static const MethodChannel _channel = MethodChannel('com.argonmusic.app/windows_taskbar');
  static const MethodChannel _miniPlayerChannel = MethodChannel('com.argonmusic.app/windows_taskbar_miniplayer');

  PlayerController? _playerController;
  DownloadManager? _downloadManager;

  bool _isInitialized = false;
  bool _isAttaching = false;
  bool _lastGlobalHotkeysEnabled = false;

  bool get isSupported => !kIsWeb && Platform.isWindows;
  bool get isInitialized => _isInitialized;

  String? _lastTrackId;
  String? _lastTitle;
  String? _lastArtist;
  bool _lastIsPlaying = false;
  int _lastPositionMs = -1;
  int _lastDurationMs = -1;
  String _lastSmtcLyricSig = '';
  String? _cachedSmtcCoverTrackId;
  String? _cachedSmtcCoverPath;
  bool _isFullscreen = false;

  bool get isFullscreen => _isFullscreen;

  TaskbarProgressState _currentProgressState = TaskbarProgressState.noProgress;
  TaskbarOverlayState _currentOverlayState = TaskbarOverlayState.none;

  TaskbarProgressState get currentProgressState => _currentProgressState;
  TaskbarOverlayState get currentOverlayState => _currentOverlayState;

  /// Attaches listeners to [PlayerController] and optional [DownloadManager].
  void attach({
    required PlayerController playerController,
    DownloadManager? downloadManager,
  }) {
    if (_playerController == playerController) return;

    detach();
    _playerController = playerController;
    _downloadManager = downloadManager ?? DownloadManager.instance;

    _playerController?.addListener(_onPlayerChanged);
    _playerController?.positionNotifier.addListener(_onPositionChanged);
    _downloadManager?.addListener(_onDownloadChanged);
    AppSettings().addListener(_onSettingsChanged);

    if (isSupported) {
      _initNativeWindows();
    }
  }

  /// Detaches listeners.
  void detach() {
    _playerController?.removeListener(_onPlayerChanged);
    _playerController?.positionNotifier.removeListener(_onPositionChanged);
    _downloadManager?.removeListener(_onDownloadChanged);
    AppSettings().removeListener(_onSettingsChanged);
    _playerController = null;
    _downloadManager = null;
    _isInitialized = false;
  }

  /// Enters or exits native Win32 true borderless fullscreen across the main PC monitor.
  Future<void> setFullscreen(bool enabled, {bool topmost = false}) async {
    _isFullscreen = enabled;
    if (!isSupported || Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      await _channel.invokeMethod('setFullscreen', {
        'enabled': enabled,
        'topmost': topmost,
      });
    } catch (_) {}
  }

  /// Queries system-wide Windows PC idle duration in seconds via Win32 GetLastInputInfo.
  Future<int> getSystemIdleSeconds() async {
    if (!isSupported || Platform.environment.containsKey('FLUTTER_TEST')) return 0;
    try {
      final res = await _channel.invokeMethod<dynamic>('getSystemIdleSeconds');
      if (res is int) return res;
      if (res is num) return res.toInt();
    } catch (_) {}
    return 0;
  }

  void _onPositionChanged() {
    _syncLockScreenLiveLyrics();
    _syncTaskbarMiniPlayerState();
  }

  void _syncLockScreenLiveLyrics({bool force = false}) {
    if (!isSupported || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final pc = _playerController;
    final track = pc?.currentTrack;
    if (pc == null || track == null) return;

    final showLyrics = AppSettings().windowsLockScreenLyrics && pc.isPlaying;
    String activeLyric = '';
    if (showLyrics) {
      final lyrics = pc.lyricsData;
      final idx = pc.activeLyricLineIndex;
      if (lyrics != null && lyrics.isSynced && idx >= 0 && idx < lyrics.lines.length) {
        activeLyric = lyrics.lines[idx].text.trim();
      }
    }

    final sig = '${track.id}|${pc.isPlaying}|$showLyrics|$activeLyric';
    if (!force && sig == _lastSmtcLyricSig) return;
    _lastSmtcLyricSig = sig;

    final artistField = activeLyric.isNotEmpty
        ? '♪ $activeLyric'
        : track.artistName;
    final albumField = activeLyric.isNotEmpty
        ? '${track.artistName}${track.albumName.isNotEmpty ? ' • ${track.albumName}' : ''}'
        : track.albumName;

    unawaited(_pushSmtcMetadata(
      trackId: track.id,
      title: track.title,
      artist: artistField,
      album: albumField,
      durationMs: track.durationMs,
      coverPath: _cachedSmtcCoverTrackId == track.id
          ? (_cachedSmtcCoverPath ?? '')
          : '',
    ));
  }

  Future<void> _initNativeWindows() async {
    if (_isAttaching || _isInitialized) return;
    _isAttaching = true;

    try {
      _channel.setMethodCallHandler(_handleNativeCall);
      _miniPlayerChannel.setMethodCallHandler(_handleMiniPlayerCall);
      await _channel.invokeMethod('initTaskbar');
      _isInitialized = true;
      await _syncGlobalHotkeys(force: true);
      await _syncTaskbarMiniPlayerConfig(force: true);
      _syncAll();
    } catch (e) {
      debugPrint('[WindowsIntegrationService] Native channel initialization: $e');
    } finally {
      _isAttaching = false;
    }
  }

  void _onSettingsChanged() {
    _syncGlobalHotkeys();
    _syncSystemTray();
    _syncTaskbarMiniPlayerConfig();
  }

  String _lastTaskbarMiniConfigSig = '';
  int _lastMiniBarPushMs = 0;
  String _lastMiniCoverKey = '';
  Uint8List? _lastMiniCoverBytes;
  final ValueNotifier<int> openTaskbarExpandedPlayerNotifier = ValueNotifier<int>(0);

  Future<void> _syncTaskbarMiniPlayerConfig({bool force = false}) async {
    if (!isSupported || !_isInitialized || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final s = AppSettings();
    final enabled = s.windowsTaskbarMiniPlayerEnabled;
    final pos = s.windowsTaskbarMiniPlayerPosition;
    final customX = s.windowsTaskbarMiniPlayerX;
    final sig = '$enabled|$pos|${customX.toStringAsFixed(3)}';
    if (!force && sig == _lastTaskbarMiniConfigSig) return;
    _lastTaskbarMiniConfigSig = sig;
    try {
      await _miniPlayerChannel.invokeMethod('configure', {
        'enabled': enabled,
        'position': pos,
        'customX': customX,
        'accentColor': 0xFFE6C16E,
      });
      if (enabled) {
        _syncTaskbarMiniPlayerState(force: true);
      }
    } catch (_) {}
  }

  void _syncTaskbarMiniPlayerState({bool force = false}) {
    if (!isSupported || !_isInitialized || !AppSettings().windowsTaskbarMiniPlayerEnabled) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    final pc = _playerController;
    if (pc == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!force && nowMs - _lastMiniBarPushMs < 450) return;
    _lastMiniBarPushMs = nowMs;
    final track = pc.currentTrack;
    final coverUrl = track?.coverUrl ?? '';
    if (coverUrl.isNotEmpty && coverUrl != _lastMiniCoverKey) {
      _lastMiniCoverKey = coverUrl;
      _lastMiniCoverBytes = null;
      unawaited(_fetchMiniBarCover(coverUrl));
    } else if (coverUrl.isEmpty) {
      _lastMiniCoverKey = '';
      _lastMiniCoverBytes = null;
    }
    final payload = <String, dynamic>{
      'title': track?.title ?? 'ArgonMusic',
      'artist': track?.artistName ?? 'Ready to play',
      'isPlaying': pc.isPlaying,
      'positionMs': pc.positionMs,
      'durationMs': pc.durationMs > 0 ? pc.durationMs : (track?.durationMs ?? 0),
      'coverKey': _lastMiniCoverKey,
      if (_lastMiniCoverBytes != null) 'coverBytes': _lastMiniCoverBytes,
    };
    unawaited(
      _miniPlayerChannel.invokeMethod('updateState', payload).catchError((_) {}),
    );
  }

  Future<void> _fetchMiniBarCover(String coverUrl) async {
    try {
      final hi = ArtworkUtils.getHighResUrl(coverUrl, targetSize: 96);
      final res = await http.get(Uri.parse(hi)).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty && _lastMiniCoverKey == coverUrl) {
        _lastMiniCoverBytes = res.bodyBytes;
        _syncTaskbarMiniPlayerState(force: true);
      }
    } catch (_) {}
  }

  Future<dynamic> _handleMiniPlayerCall(MethodCall call) async {
    if (call.method == 'onPositionChanged') {
      final raw = call.arguments;
      if (raw is num) {
        AppSettings().setWindowsTaskbarMiniPlayerX(raw.toDouble());
      }
      return null;
    }
    if (call.method == 'onOpenExpandedPlayer') {
      openTaskbarExpandedPlayerNotifier.value++;
      return null;
    }
    return _handleNativeCall(call);
  }

  bool? _lastSystemTrayEnabled;

  Future<void> _syncSystemTray({bool force = false}) async {
    if (!isSupported || !_isInitialized) return;
    final enabled = AppSettings().windowsSystemTrayEnabled;
    if (!force && _lastSystemTrayEnabled == enabled) return;
    _lastSystemTrayEnabled = enabled;
    try {
      await _channel.invokeMethod('setSystemTrayEnabled', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> _syncGlobalHotkeys({bool force = false}) async {
    if (!isSupported || !_isInitialized) return;
    final enabled = AppSettings().enableGlobalHotkeys;
    if (!force && enabled == _lastGlobalHotkeysEnabled) return;
    _lastGlobalHotkeysEnabled = enabled;
    try {
      await _channel.invokeMethod('setGlobalHotkeys', {'enabled': enabled});
    } catch (_) {}
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (_playerController == null) return null;

    switch (call.method) {
      case 'onPlayPause':
        _playerController!.togglePlayPause();
        break;
      case 'onNext':
        _playerController!.next();
        break;
      case 'onPrevious':
        _playerController!.previous();
        break;
      case 'onStop':
        _playerController!.stop();
        break;
      case 'onSeekTo':
        final pos = call.arguments;
        if (pos is int) {
          _playerController!.seek(pos);
        } else if (pos is num) {
          _playerController!.seek(pos.toInt());
        }
        break;
      case 'onFastForward':
        _playerController!.seek(_playerController!.positionMs + 10000);
        break;
      case 'onRewind':
        _playerController!.seek((_playerController!.positionMs - 10000).clamp(0, _playerController!.durationMs));
        break;
      default:
        break;
    }
    return null;
  }

  void _onPlayerChanged() {
    _syncPlaybackState();
  }

  void _onDownloadChanged() {
    _syncDownloadProgress();
  }

  void _syncAll() {
    _syncPlaybackState(force: true);
    _syncDownloadProgress();
    _syncJumpList();
  }

  /// Synchronizes playback metadata, transport controls, timeline, and progress.
  void _syncPlaybackState({bool force = false}) {
    if (_playerController == null) return;

    final track = _playerController!.currentTrack;
    final isPlaying = _playerController!.isPlaying;
    final posMs = _playerController!.positionMs;
    final durMs = _playerController!.durationMs;

    // Track metadata update
    if (force || track?.id != _lastTrackId || track?.title != _lastTitle || track?.artistName != _lastArtist) {
      _lastTrackId = track?.id;
      _lastTitle = track?.title;
      _lastArtist = track?.artistName;
      _updateMetadata(track);
      _syncTaskbarMiniPlayerState(force: true);
    }

    // Transport buttons and overlay state
    final playStateChanged = isPlaying != _lastIsPlaying;
    final isStopped = _playerController!.playbackState == "stopped";

    if (force || playStateChanged || isStopped) {
      _lastIsPlaying = isPlaying;
      _updateThumbnailButtons(isPlaying);
      _syncTaskbarMiniPlayerState(force: true);

      final newOverlay = isPlaying
          ? TaskbarOverlayState.playing
          : ((track != null && !isStopped) ? TaskbarOverlayState.paused : TaskbarOverlayState.none);
      _updateOverlay(newOverlay);
    }

    // Timeline and Progress Bar
    if (force || playStateChanged || isStopped || (posMs - _lastPositionMs).abs() >= 500 || durMs != _lastDurationMs) {
      _lastPositionMs = posMs;
      _lastDurationMs = durMs;
      _updateSmtcTimeline(posMs, durMs, isPlaying);

      // Only update playback progress bar if there are no active downloads taking precedence
      final hasActiveDownloads = _downloadManager?.activeTasks.isNotEmpty ?? false;
      if (!hasActiveDownloads) {
        if (track != null && !isStopped && durMs > 0 && (isPlaying || posMs > 0)) {
          final state = isPlaying ? TaskbarProgressState.normal : TaskbarProgressState.paused;
          _updateProgressBar(posMs, durMs, state);
        } else {
          _updateProgressBar(0, 0, TaskbarProgressState.noProgress);
        }
      }
    }
  }

  /// Synchronizes download progress bar when active downloads occur.
  void _syncDownloadProgress() {
    if (_downloadManager == null) return;

    final activeTasks = _downloadManager!.activeTasks;
    if (activeTasks.isNotEmpty) {
      int totalBytes = 0;
      int downloadedBytes = 0;

      for (final t in activeTasks) {
        totalBytes += (t.totalBytes > 0 ? t.totalBytes : 5 * 1024 * 1024);
        downloadedBytes += t.bytesDownloaded;
      }

      final completed = downloadedBytes.clamp(0, totalBytes);
      _updateProgressBar(completed, totalBytes, TaskbarProgressState.normal);
    } else {
      // Revert to playback progress
      _syncPlaybackState(force: true);
    }
  }

  Future<void> _updateMetadata(Track? track) async {
    if (!isSupported) return;
    _lastSmtcLyricSig = '';
    String coverPath = '';
    if (track != null && _cachedSmtcCoverTrackId == track.id) {
      coverPath = _cachedSmtcCoverPath ?? '';
    }
    await _pushSmtcMetadata(
      trackId: track?.id ?? '',
      title: track?.title ?? 'ArgonMusic',
      artist: track?.artistName ?? '',
      album: track?.albumName ?? '',
      durationMs: track?.durationMs ?? 0,
      coverPath: coverPath,
    );
    if (track != null &&
        _cachedSmtcCoverTrackId != track.id &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_cacheCoverForSmtc(track));
    }
  }

  Future<void> _pushSmtcMetadata({
    required String trackId,
    required String title,
    required String artist,
    required String album,
    required int durationMs,
    required String coverPath,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateSmtcMetadata', {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'coverPath': coverPath,
      });
    } catch (_) {}
  }

  Future<void> _cacheCoverForSmtc(Track track) async {
    final rawUrl = track.coverUrl?.trim() ?? '';
    if (rawUrl.isEmpty) return;
    try {
      Uint8List? bytes;
      if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
        final hiRes = ArtworkUtils.getHighResUrl(rawUrl, targetSize: 512);
        final resp = await http
            .get(Uri.parse(hiRes.isNotEmpty ? hiRes : rawUrl))
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          bytes = resp.bodyBytes;
        }
      } else {
        final f = File(rawUrl.startsWith('file://')
            ? Uri.parse(rawUrl).toFilePath()
            : rawUrl);
        if (f.existsSync()) {
          bytes = await f.readAsBytes();
        }
      }
      if (bytes == null || bytes.isEmpty) return;
      final outPath = p.join(
        Directory.systemTemp.path,
        'argon_smtc_cover_${track.id.hashCode.abs()}.jpg',
      );
      await File(outPath).writeAsBytes(bytes, flush: true);
      if (_playerController?.currentTrack?.id != track.id) return;
      _cachedSmtcCoverTrackId = track.id;
      _cachedSmtcCoverPath = outPath;
      _syncLockScreenLiveLyrics(force: true);
    } catch (_) {}
  }

  Future<void> _updateThumbnailButtons(bool isPlaying) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateThumbnailButtons', {
        'isPlaying': isPlaying,
      });
    } catch (_) {}
  }

  Future<void> _updateOverlay(TaskbarOverlayState state) async {
    _currentOverlayState = state;
    notifyListeners();
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateOverlay', {
        'state': state.value,
      });
    } catch (_) {}
  }

  Future<void> _updateProgressBar(int completed, int total, TaskbarProgressState state) async {
    _currentProgressState = state;
    notifyListeners();
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateProgress', {
        'completed': completed,
        'total': total,
        'state': state.value,
      });
    } catch (_) {}
  }

  Future<void> _updateSmtcTimeline(int positionMs, int durationMs, bool isPlaying) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateSmtcTimeline', {
        'positionMs': positionMs,
        'durationMs': durationMs,
        'isPlaying': isPlaying,
      });
    } catch (_) {}
  }

  /// Synchronizes recent tracks and playlists to Windows Jump List.
  Future<void> _syncJumpList() async {
    if (!isSupported || _playerController == null) return;
    try {
      final history = await _playerController!.getPreviouslyListenedTracks(limit: 6);
      final tracksPayload = history.map((t) => {
        'id': t.id,
        'title': t.title,
        'artist': t.artistName,
      }).toList();

      await _channel.invokeMethod('updateJumpList', {
        'recentTracks': tracksPayload,
        'tasks': [
          {'title': 'Play / Pause', 'action': 'onPlayPause'},
          {'title': 'Next Track', 'action': 'onNext'},
          {'title': 'Previous Track', 'action': 'onPrevious'},
        ],
      });
    } catch (_) {}
  }

  /// Simulates a seek request from SMTC (useful for testing and remote events).
  void simulateSmtcSeek(int positionMs) {
    _playerController?.seek(positionMs);
  }

  /// Simulates a thumbnail button press (useful for testing).
  void simulateThumbnailButton(String action) {
    if (_playerController == null) return;
    if (action == 'onPlayPause') {
      _playerController!.togglePlayPause();
    } else if (action == 'onNext') {
      _playerController!.next();
    } else if (action == 'onPrevious') {
      _playerController!.previous();
    }
  }
}
