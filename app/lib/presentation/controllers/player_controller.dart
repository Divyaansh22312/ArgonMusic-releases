import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart' hide Column;
import '../../core/database/app_database.dart';
import '../../core/services/performance_manager.dart';
import '../../core/services/queue_persistence_manager.dart';
import '../../core/services/startup_tracker.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../../domain/cache/content_cache_repository.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/genre_models.dart';
import '../../domain/models/music_models.dart';
import '../../domain/models/lyrics_models.dart';
import '../../domain/lyrics/lyrics_repository.dart';
import '../../domain/providers/local_library_provider.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../../domain/sleep/sleep_timer_controller.dart';
import '../../domain/providers/subsonic_provider.dart';
import '../../domain/providers/unified_music_repository.dart';
import '../../domain/services/jiosaavn_audio_resolver.dart';
import '../../core/services/network_type_service.dart';
import '../../core/services/karaoke_ai_bridge.dart';
import '../../core/services/rust_service.dart';
import '../../core/theme/dynamic_theme_service.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../../domain/recommendations/recommendation_models.dart';
import '../../domain/recommendations/candidate_generator.dart';
import '../../domain/recommendations/recommendation_ranker.dart';
import '../../domain/recommendations/mmr_diversifier.dart';
import '../../domain/recommendations/personalized_mix_service.dart';
import '../../domain/recommendations/prompt_mix_generator.dart';
import '../../domain/services/android_media_session_service.dart';
import '../../domain/services/predictive_cache_service.dart';
import '../../domain/services/track_matcher.dart';
import '../../domain/services/discord_rpc_service.dart';
import '../../domain/history/where_did_i_hear_this_service.dart';
import '../../domain/listen_together/listen_together_service.dart';
import '../../domain/transitions/intelligent_transition_engine.dart';
import '../../domain/ai_assistant/ai_assistant_service.dart';
import '../../domain/audio_engine/audio_bookmark_service.dart';
import '../../domain/audio_engine/auto_eq_service.dart';
import '../../domain/audio_engine/spatial_audio_models.dart';
import '../../domain/audio_engine/spatial_audio_service.dart';
import '../../domain/audio_engine/audio_profile_models.dart';
import '../../domain/audio_engine/audio_profile_service.dart';
import '../../src/rust/api/player.dart';
import '../../src/rust/api/ytm.dart';
import '../../src/rust/output_win.dart';
import '../../src/rust/signal_path.dart';

enum RepeatMode { off, all, one }

class PlayerController extends ChangeNotifier {
  PlayerController({bool startPolling = true, AppDatabase? db, UnifiedMusicRepository? repo})
      : _ownsDatabase = db == null {
    database = db ?? AppDatabase.instance;
    if (repo != null) {
      repository = repo;
      localProvider = repo.localProvider;
      subsonicProvider = repo.subsonicProvider;
      youtubeProvider = repo.youtubeProvider;
    } else {
      _initProviders();
    }
    sleepTimer = SleepTimerController(this);
    ListenTogetherService().attachPlayer(this);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_loadInitialLikedTrackIds());
      final savedDevice = AppSettings().preferredAudioDeviceId;
      if (savedDevice.isNotEmpty && savedDevice != 'default' && RustService.isRustReady) {
        unawaited(setAudioOutputDevice(deviceId: savedDevice, switchImmediately: true).catchError((_) => savedDevice));
      }
    }
    if (startPolling) {
      _startPolling();
      restoreQueueStateIfEnabled();
    }
  }

  late final AppDatabase database;
  final bool _ownsDatabase;
  late final LocalLibraryProvider localProvider;
  late final SubsonicProvider subsonicProvider;
  late final YouTubeMusicProvider youtubeProvider;
  late UnifiedMusicRepository repository;
  late final LyricsRepository lyricsRepository;
  late final SleepTimerController sleepTimer;
  final ValueNotifier<int> openMusicVideoNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> userSeekNotifier = ValueNotifier<int>(0);
  int _lastUserSeekTargetMs = 0;
  int get lastUserSeekTargetMs => _lastUserSeekTargetMs;
  void requestOpenMusicVideo() {
    openMusicVideoNotifier.value++;
  }
  late final UnifiedCandidatePool candidatePool;
  late final RecommendationRanker ranker;
  late final MmrDiversifier diversifier;
  late final PromptMixGenerator promptMixGenerator;
  late final PersonalizedMixService personalizedMixService;
  late final ContentCacheRepository contentCache;

  Track? _currentTrack;
  SignalPathInfo? _currentSignalPath;
  int _positionMs = 0;
  int _durationMs = 0;
  int _streamDecodedDurationMs = 0;
  String _playbackState = "stopped";
  int _consecutiveErrors = 0;
  double _volume = 1.0;
  bool _isShuffle = false;
  List<Track> _unshuffledQueue = [];
  int? _shuffleSeed;
  bool _isRepeat = false;
  RepeatMode _repeatMode = RepeatMode.off;
  double _speed = 1.0;
  List<String> _autoplaySeeds = [];
  bool _isRightPanelOpen = true;
  String? _currentLyrics;
  LyricsData? _lyricsData;
  int _lyricsOffsetMs = 0;
  final Set<String> _likedTrackIds = <String>{};
  final Map<String, int> _savedLyricsOffsets = <String, int>{};
  int _activePlayMs = 0;
  DateTime? _activePlayResumedAt;
  bool _hasLoggedCompletion = false;
  bool _hasFlushedAfterEnd = false;
  bool _isLoadingTrack = false;
  bool _isRecoveringMidTrack = false;
  int _midTrackRecoveryAttempts = 0;
  String? _gaplessPreResolvedTrackId;
  bool _automixFadingOut = false;
  String? _automixTriggeredTrackId;
  Timer? _automixFadeInTimer;
  double _automixIncomingStartRatio = 1.0;
  DateTime? _trackStartedAt;
  DateTime? _lastPositionAdvanceAt;
  DateTime? _pausedAt;
  DateTime? _streamResolvedAt;
  DateTime? _loadingStartedAt;
  int _continuousProgressMs = 0;
  int _lastObservedPosMs = -1;
  List<AudioOutputDeviceInfo> _availableAudioDevices = const [];
  String _selectedAudioDeviceId = 'default';
  String _pendingAudioDeviceId = '';

  List<AudioOutputDeviceInfo> get availableAudioDevices => List.unmodifiable(_availableAudioDevices);
  String get selectedAudioDeviceId => _selectedAudioDeviceId;
  String get pendingAudioDeviceId => _pendingAudioDeviceId;
  String? get activeStreamOrFilePath => _activeStreamOrFilePath;

  String get activeAudioDeviceName {
    final spDev = _currentSignalPath?.outputDevice.trim() ?? '';
    if (spDev.isNotEmpty) return spDev;
    for (final d in _availableAudioDevices) {
      if (d.isActive) return d.name;
    }
    return 'System Default';
  }

  /// Refreshes the list of available OS audio output devices (Windows WASAPI/cpal & Android AudioManager).
  List<AudioOutputDeviceInfo> refreshAudioOutputDevices() {
    if (!RustService.isRustReady || Platform.environment.containsKey('FLUTTER_TEST')) {
      return _availableAudioDevices;
    }
    try {
      _availableAudioDevices = listAudioOutputDevices();
      _selectedAudioDeviceId = getSelectedAudioOutputDeviceId();
      _pendingAudioDeviceId = getPendingAudioOutputDeviceId();
      notifyListeners();
    } catch (_) {}
    return _availableAudioDevices;
  }

  /// Switches the audio output device immediately (live hot-swap) or queues it to switch cleanly between songs.
  Future<String> selectAudioOutputDevice(
    String deviceId, {
    bool onNextSong = false,
  }) async {
    final normalized = deviceId.trim().isEmpty ? 'default' : deviceId.trim();
    AppSettings().setPreferredAudioDeviceId(normalized);
    if (!RustService.isRustReady || Platform.environment.containsKey('FLUTTER_TEST')) {
      if (onNextSong) {
        _pendingAudioDeviceId = normalized;
      } else {
        _selectedAudioDeviceId = normalized;
        _pendingAudioDeviceId = '';
      }
      notifyListeners();
      return normalized;
    }
    try {
      final result = await setAudioOutputDevice(
        deviceId: normalized,
        switchImmediately: !onNextSong,
      );
      _selectedAudioDeviceId = getSelectedAudioOutputDeviceId();
      _pendingAudioDeviceId = getPendingAudioOutputDeviceId();
      _availableAudioDevices = listAudioOutputDevices();
      try {
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
      if (AppSettings().autoEqAutoDetect) {
        AutoEqService.instance.autoDetectAndApply(
          activeDeviceName: activeAudioDeviceName,
          connectedDeviceNames: _availableAudioDevices.map((d) => d.name).toList(),
        );
      }
      playbackMessageNotifier.value = onNextSong
          ? 'Audio output will switch on next song'
          : 'Audio output switched to $result';
      notifyListeners();
      return result;
    } catch (e) {
      playbackMessageNotifier.value = 'Could not switch audio device: $e';
      rethrow;
    }
  }

  void _resumeDwellClock() {
    _activePlayResumedAt ??= DateTime.now();
  }

  void _pauseDwellClock() {
    if (_activePlayResumedAt != null) {
      _activePlayMs += DateTime.now().difference(_activePlayResumedAt!).inMilliseconds.clamp(0, 86400000);
      _activePlayResumedAt = null;
    }
  }

  void _resetDwellClock({bool startRunning = false}) {
    _activePlayMs = 0;
    _activePlayResumedAt = startRunning ? DateTime.now() : null;
  }

  int _peekActiveDwellSeconds({int? fallbackPositionMs, int? trackDurationMs}) {
    int ms = _activePlayMs;
    if (_activePlayResumedAt != null) {
      ms += DateTime.now().difference(_activePlayResumedAt!).inMilliseconds.clamp(0, 86400000);
    }
    int sec = (ms / 1000).round();
    if (sec == 0 && fallbackPositionMs != null && fallbackPositionMs > 0) {
      sec = (fallbackPositionMs / 1000).round();
    } else if (fallbackPositionMs != null && fallbackPositionMs > ms + 3000 && sec == 0) {
      sec = (fallbackPositionMs / 1000).round();
    }
    if (trackDurationMs != null && trackDurationMs > 0) {
      final maxSec = (trackDurationMs / 1000).ceil() + 30;
      if (sec > maxSec) sec = maxSec;
    }
    return sec;
  }

  bool _checkingDeviceHealth = false;

  bool _isLosslessTrackOrPath(Track track, String? path) {
    if (track.isLossless) return true;
    if (path == null) return false;
    final lower = path.toLowerCase();
    return lower.endsWith('.flac') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.alac') ||
        lower.endsWith('.aiff') ||
        lower.endsWith('.aif') ||
        lower.endsWith('.wv') ||
        lower.endsWith('.ape');
  }

  /// Re-resolves the active track stream when the user changes Audio Quality
  /// (e.g. switching to Lossless FLAC) or enables/configures a Lossless Addon.
  Future<void> reloadCurrentTrackForQualityChange() async {
    final track = _currentTrack;
    if (track == null || _isDisposed) return;
    LosslessModuleService.instance.clearCache();
    final resumePos = _positionMs;
    final wasPlaying = isPlaying;
    final baseTrack = track.copyWith(
      isLossless: track.localPath != null ? _isLosslessTrackOrPath(track, track.localPath) : false,
    );
    await playTrackItem(
      baseTrack,
      initialPositionMs: resumePos,
    );
    if (!wasPlaying && isPlaying) {
      pause();
    }
  }

  /// Re-opens the active lossless stream when Bit-Perfect Mode is toggled in Settings.
  Future<void> reapplyBitPerfectSetting() async {
    if (_currentTrack == null || _activeStreamOrFilePath == null) return;
    if (_playbackState != "playing" && _playbackState != "paused") return;
    if (!RustService.isRustReady || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final track = _currentTrack!;
    final wasPaused = _playbackState == "paused";
    final resumePos = _positionMs;
    final bp = AppSettings().bitPerfectEnabled &&
        _isLosslessTrackOrPath(track, _activeStreamOrFilePath);
    try {
      await playTrack(path: _activeStreamOrFilePath!, bitPerfect: bp);
      if (resumePos > 0) {
        seek(resumePos);
      }
      if (wasPaused) {
        pause();
      }
      try {
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
      notifyListeners();
    } catch (_) {}
  }

  /// Active listening seconds elapsed on the currently playing track (not yet flushed to DB).
  int get currentTrackActiveDwellSeconds =>
      _hasLoggedCompletion ? 0 : _peekActiveDwellSeconds(trackDurationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs);
  String? _engineLoadedTrackId;
  String? _activeStreamOrFilePath;
  String? _playbackError;

  String? get activeAudioPathOrUrl => _activeStreamOrFilePath;

  /// High-frequency position notifier isolating seek bar & lyrics updates
  /// without triggering monolithic app-shell rebuilds.
  final ValueNotifier<int> positionNotifier = ValueNotifier<int>(0);

  /// Incremented whenever listening history changes (enables scoped UI updates).
  final ValueNotifier<int> historyRevisionNotifier = ValueNotifier<int>(0);

  /// Notifier for user-facing playback messages (e.g. unavailable/deleted track skipped)
  final ValueNotifier<String?> playbackMessageNotifier = ValueNotifier<String?>(null);

  /// Requests SearchScreen to focus its query input (e.g. via Ctrl+F shortcut)
  final ValueNotifier<int> focusSearchRequestNotifier = ValueNotifier<int>(0);

  /// Requests toggling the lyrics view in RightPanel / FullscreenNowPlaying
  final ValueNotifier<int> toggleLyricsPanelRequestNotifier = ValueNotifier<int>(0);

  void requestSearchFocus() => focusSearchRequestNotifier.value++;
  void requestToggleLyricsPanel() => toggleLyricsPanelRequestNotifier.value++;

  final List<Track> _queue = [];
  int _queueIndex = -1;
  Timer? _pollTimer;
  int _pollTickCount = 0;

  PlaybackContext _playbackContext = const PlaybackContext();
  PlaybackContext get playbackContext => _playbackContext;

  String get displayContextTitle {
    if (_playbackContext.title.isNotEmpty && !PlaybackContext.isSeparator(_playbackContext.title)) {
      return _playbackContext.title;
    }
    if (_currentTrack != null) {
      if (_currentTrack!.albumName.isNotEmpty && !PlaybackContext.isSeparator(_currentTrack!.albumName)) {
        return _currentTrack!.albumName;
      }
      if (_currentTrack!.artistName.isNotEmpty) {
        return '${_currentTrack!.artistName} Radio';
      }
    }
    return 'Now Playing';
  }

  void setPlaybackContext(PlaybackContext context) {
    _playbackContext = context;
    notifyListeners();
  }

  bool _isFetchingAutoplay = false;
  bool get isFetchingAutoplay => _isFetchingAutoplay;

  Set<String> _userQueuedTrackIds = <String>{};
  Set<String> _autoplayTrackIds = <String>{};

  bool isUserQueued(String trackId) => _userQueuedTrackIds.contains(trackId);
  bool isAutoplay(String trackId) => _autoplayTrackIds.contains(trackId);

  List<QueueSection> getQueueSections() {
    final sections = <QueueSection>[];
    if (_queue.isEmpty || _queueIndex < 0 || _queueIndex >= _queue.length) {
      return sections;
    }

    // 1. Now playing
    sections.add(QueueSection(
      type: QueueSectionType.nowPlaying,
      title: 'Now playing',
      tracks: [_queue[_queueIndex]],
      globalIndices: [_queueIndex],
    ));

    final userTracks = <Track>[];
    final userIndices = <int>[];

    final contextTracks = <Track>[];
    final contextIndices = <int>[];

    final autoplayTracks = <Track>[];
    final autoplayIndices = <int>[];

    for (int i = _queueIndex + 1; i < _queue.length; i++) {
      final t = _queue[i];
      if (_userQueuedTrackIds.contains(t.id)) {
        userTracks.add(t);
        userIndices.add(i);
      } else if (_autoplayTrackIds.contains(t.id)) {
        autoplayTracks.add(t);
        autoplayIndices.add(i);
      } else {
        contextTracks.add(t);
        contextIndices.add(i);
      }
    }

    if (userTracks.isNotEmpty) {
      sections.add(QueueSection(
        type: QueueSectionType.nextInQueue,
        title: 'Next in queue',
        tracks: userTracks,
        globalIndices: userIndices,
      ));
    }

    if (contextTracks.isNotEmpty) {
      final ctxTitle = _playbackContext.title.isNotEmpty && !PlaybackContext.isSeparator(_playbackContext.title)
          ? _playbackContext.title
          : (_currentTrack?.albumName.isNotEmpty == true ? _currentTrack!.albumName : 'Source');
      sections.add(QueueSection(
        type: QueueSectionType.contextQueue,
        title: 'Next from $ctxTitle',
        tracks: contextTracks,
        globalIndices: contextIndices,
      ));
    }

    if (autoplayTracks.isNotEmpty) {
      sections.add(QueueSection(
        type: QueueSectionType.autoplay,
        title: 'Autoplay',
        tracks: autoplayTracks,
        globalIndices: autoplayIndices,
      ));
    }

    return sections;
  }

  // Argon dynamic quality upgrade engine
  final Map<String, Track> _losslessUpgradeCache = {};
  int _playbackSessionToken = 0;

  // Getters
  AppDatabase get db => database;
  Track? get currentTrack => _currentTrack;
  SignalPathInfo? get currentSignalPath => _currentSignalPath;
  SignalPathInfo? get signalPath => _currentSignalPath;
  int get positionMs => _positionMs;
  int get durationMs => _durationMs;
  String get playbackState => _playbackState;
  bool get isPlaying => _playbackState == "playing" || _playbackState == "buffering";
  bool get isBuffering => _playbackState == "buffering";
  bool get isLoadingTrack => _isLoadingTrack;
  bool get isLiveOrUnknownDuration => _currentTrack != null && _durationMs <= 10000;
  String? get playbackError => _playbackError;
  double get volume => _volume;
  bool get isShuffle => _isShuffle;
  bool get isRepeat => _isRepeat;
  RepeatMode get repeatMode => _repeatMode;

  String get repeatModeLabel {
    switch (_repeatMode) {
      case RepeatMode.off:
        return "Loop Off";
      case RepeatMode.all:
        return "Looping Playlist";
      case RepeatMode.one:
        return "Looping Single Track";
    }
  }

  String get repeatModeTooltip {
    switch (_repeatMode) {
      case RepeatMode.off:
        return "Loop: Off (Tap to loop playlist)";
      case RepeatMode.all:
        return "Loop: Playlist (Tap to loop single track)";
      case RepeatMode.one:
        return "Loop: Single Track (Tap to turn off loop)";
    }
  }
  double get speed => _speed;
  List<String> get autoplaySeeds => List.unmodifiable(_autoplaySeeds);
  List<Track> get unshuffledQueue => List.unmodifiable(_unshuffledQueue);
  bool get isRightPanelOpen => _isRightPanelOpen;
  String? get currentLyrics => _currentLyrics;
  LyricsData? get lyricsData => _lyricsData;
  int get lyricsOffsetMs => _lyricsOffsetMs;
  List<Track> get queue => List.unmodifiable(_queue);
  int get queueIndex => _queueIndex;

  void clearPlaybackError() {
    _playbackError = null;
    notifyListeners();
  }

  void _safeLogPlayback(String step, String details) {
    try {
      logPlaybackEvent(step: step, details: details);
    } catch (_) {
      try {
        final f = File('logs/playback.log');
        if (!f.parent.existsSync()) {
          f.parent.createSync(recursive: true);
        }
        f.writeAsStringSync('[${DateTime.now().toUtc().toIso8601String()}] [$step] $details\n', mode: FileMode.append);
      } catch (_) {}
    }
  }

  int get activeLyricLineIndex {
    if (_lyricsData == null || !_lyricsData!.isSynced) return -1;
    return _lyricsData!.findActiveLineIndex(_positionMs, offsetMs: _lyricsOffsetMs);
  }

  void adjustLyricsOffset(int deltaMs) {
    _lyricsOffsetMs += deltaMs;
    if (_currentTrack != null) {
      _savedLyricsOffsets[_currentTrack!.id] = _lyricsOffsetMs;
    }
    notifyListeners();
  }

  void setLyricsOffset(int offsetMs) {
    _lyricsOffsetMs = offsetMs;
    if (_currentTrack != null) {
      _savedLyricsOffsets[_currentTrack!.id] = _lyricsOffsetMs;
    }
    notifyListeners();
  }

  void resetLyricsOffset() {
    _lyricsOffsetMs = 0;
    if (_currentTrack != null) {
      _savedLyricsOffsets.remove(_currentTrack!.id);
    }
    notifyListeners();
  }

  void setLyricsDataForTesting(LyricsData? data) {
    _lyricsData = data;
    notifyListeners();
  }

  void _initProviders() {
    final settings = AppSettings();
    localProvider = LocalLibraryProvider();
    subsonicProvider = SubsonicProvider(
      serverUrl: settings.subsonicUrl,
      username: settings.subsonicUser,
      password: settings.subsonicPass,
    );
    youtubeProvider = YouTubeMusicProvider();
    repository = UnifiedMusicRepository(
      localProvider: localProvider,
      subsonicProvider: subsonicProvider,
      youtubeProvider: youtubeProvider,
    );
    lyricsRepository = LyricsRepository(
      subsonicProvider: subsonicProvider,
      youtubeProvider: youtubeProvider,
    );
    candidatePool = UnifiedCandidatePool(
      repository: repository,
    );
    ranker = const RecommendationRanker();
    diversifier = const MmrDiversifier();
    promptMixGenerator = PromptMixGenerator(repository: repository);
    personalizedMixService = PersonalizedMixService(
      repository: repository,
      candidatePool: candidatePool,
      ranker: ranker,
      diversifier: diversifier,
    );
    contentCache = ContentCacheRepository(db: database);

    DownloadManager.instance.init(repo: repository, database: database);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(localProvider.syncFoldersAndScan());
    }

    final androidMedia = AndroidMediaSessionService();
    androidMedia.onPlay = () {
      unawaited(resume());
    };
    androidMedia.onPause = () {
      pause();
    };
    androidMedia.onNext = () {
      if (AppSettings().headsetNextEnabled) next();
    };
    androidMedia.onPrevious = () {
      if (AppSettings().headsetPrevEnabled) previous();
    };
    androidMedia.onSeekTo = seek;
    androidMedia.onDuck = (ratio) => setVolume((_volume * ratio).clamp(0.0, 1.0));
    androidMedia.onUnduck = () => setVolume(1.0);
    androidMedia.onMediaButtonEvent = (event) {
      // ArgonMediaService ALREADY dispatches onPlay / onPause / onNext / onPrevious directly for
      // headset & media keys. Only handle AUDIO_BECOMING_NOISY here so wired earphone buttons
      // NEVER double-fire (pause+resume cancelling out!).
      if (event == "AUDIO_BECOMING_NOISY") {
        if (AppSettings().headsetPauseOnDisconnect) pause();
      }
    };
  }

  void _startPolling() {
    // 150ms (~6.7 Hz) during playback gives smooth seek/lyrics while slashing FFI & Dart
    // CPU ticks by 33%; drops to ~1.3 Hz while paused/stopped so idle CPU stays near 0%.
    _pollTimer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!RustService.isRustReady) return;
      if (_currentTrack != null && _engineLoadedTrackId != null) {
        try {
          _pollTickCount++;
          if (_playbackState != "playing" &&
              !_isLoadingTrack &&
              _pollTickCount % 5 != 0) {
            return;
          }
          final pos = getPlaybackPositionMs().toInt();
          final checkSlowPath = (_pollTickCount % 3 == 0) || _isLoadingTrack;
          final state = checkSlowPath ? getPlaybackStateString() : _playbackState;

          SignalPathInfo? sp;
          if (_pollTickCount % 25 == 0 || _currentSignalPath == null) {
            sp = getSignalPathInfo();
            final devName = sp.outputDevice;
            if (devName != _currentSignalPath?.outputDevice) {
              final devLower = devName.toLowerCase();
              final trigger = devLower.contains('usb')
                  ? AudioDeviceTrigger.usbDac
                  : (devLower.contains('bluetooth') || devLower.contains('buds') || devLower.contains('headset')
                      ? AudioDeviceTrigger.bluetooth
                      : (devLower.contains('headphone')
                          ? AudioDeviceTrigger.wiredHeadphones
                          : AudioDeviceTrigger.speakers));
              AudioProfileService.instance.onDeviceChanged(devName, trigger);
            }
          }

          bool hasChange = false;
          if (_positionMs != pos) {
            final prevPosVal = _positionMs;
            _positionMs = pos;
            if (pos > _lastObservedPosMs) {
              final delta = (pos - prevPosVal).clamp(0, 1500);
              _continuousProgressMs += delta;
              // Reset recovery counter after 5s of healthy playback so long multi-hour
              // listening sessions never exhaust stream recovery retries!
              if (_continuousProgressMs >= 5000 && _midTrackRecoveryAttempts > 0) {
                _midTrackRecoveryAttempts = 0;
              }
              _lastObservedPosMs = pos;
              _lastPositionAdvanceAt = DateTime.now();
            }
            positionNotifier.value = pos;
            _syncAndroidLiveLyricsWidget();
            AudioBookmarkService.instance.handlePositionTick(pos, (targetMs) => seek(targetMs));
            _checkTrackCompletion();
            // CUE sheet virtual track boundary enforcement: transition seamlessly at cueEndMs
            final cueEnd = _currentTrack?.cueEndMs;
            if (cueEnd != null && cueEnd > 0 && pos >= cueEnd - 150 && !_isLoadingTrack) {
              _hasLoggedCompletion = true;
              if (_repeatMode == RepeatMode.one && _currentTrack != null) {
                seek(_currentTrack!.cueStartMs ?? 0);
              } else {
                unawaited(next());
              }
            }
            // Gapless pre-preparation: pre-resolve next track's stream 14 seconds before track end
            // so Automix & gapless track handoff starts instantaneously with zero network latency.
            if (_durationMs > 16000 &&
                pos >= _durationMs - 14000 &&
                _queueIndex >= 0 &&
                _queueIndex + 1 < _queue.length &&
                !AppSettings().offlineMode) {
              final nextTrack = _queue[_queueIndex + 1];
              if (_gaplessPreResolvedTrackId != nextTrack.id) {
                _gaplessPreResolvedTrackId = nextTrack.id;
                unawaited(
                  repository
                      .resolveStream(
                        nextTrack,
                        NetworkTypeService().isWifiOrBroadband
                            ? AppSettings().wiFiQuality
                            : AppSettings().cellularQuality,
                      )
                      .then((src) {
                        if (src.url.isNotEmpty) {
                          PredictiveCacheService.instance.cacheResolvedUrl(
                            nextTrack.id,
                            src.url,
                            downloadToDisk: AppSettings().predictiveCaching,
                          );
                        }
                      })
                      .catchError((_) {}),
                );
              }
            }
            // Seamless Argon Automix: beat-matched pitch-preserved tempo glide,
            // DJ filter sweep / bass-swap / echo-out, equal-power S-curve outro & zero-cut handoff!
            // Guard behind remainingMs <= 12s so planTransition is never evaluated mid-song.
            if (!_isLoadingTrack &&
                _currentTrack != null &&
                _durationMs > 20000 &&
                (_durationMs - pos) <= 12000 &&
                _repeatMode != RepeatMode.one &&
                _queueIndex >= 0 &&
                _queueIndex + 1 < _queue.length &&
                AppSettings().automixLevel != 'Off' &&
                AppSettings().crossfadeDurationSec > 0.2) {
              final nextTrack = _queue[_queueIndex + 1];
              final plan = IntelligentTransitionEngine.instance.planTransition(
                fromTrack: _currentTrack!,
                toTrack: nextTrack,
              );
              if (!plan.isGaplessAlbum && plan.durationSec > 0.5) {
                final fadeMs = (plan.durationSec.clamp(2.0, 9.0) * 1000).round();
                final remainingMs = _durationMs - pos;
                if (remainingMs <= fadeMs && remainingMs > 0) {
                  _automixFadingOut = true;
                  final norm = (remainingMs / fadeMs).clamp(0.0, 1.0); // 1.0 -> 0.0
                  final progress = 1.0 - norm; // 0.0 -> 1.0
                  // Equal-power cosine S-curve so outro stays musical and never chops abruptly
                  final gain = math.sin(norm * math.pi * 0.5).clamp(0.06, 1.0);
                  try {
                    setAudioVolume(volume: (_volume * gain).clamp(0.0, 1.0));
                    // Smooth beat-matched pitch-preserved tempo stretch toward next track BPM
                    if ((plan.tempoRampTargetRatio - 1.0).abs() > 0.005) {
                      final curRatio = 1.0 + (plan.tempoRampTargetRatio - 1.0) * progress;
                      setPlaybackSpeed(speed: (_speed * curRatio).clamp(0.5, 2.0));
                      // Incoming track starts gently bridged from outgoing tempo back to 1.0x
                      _automixIncomingStartRatio = (1.0 / plan.tempoRampTargetRatio).clamp(0.95, 1.05);
                    } else {
                      _automixIncomingStartRatio = 1.0;
                    }
                    // Real-time DJ filter sweep (LPF sweep, HPF bass-swap, or warm echo tail)
                    if (plan.filterMode > 0 && plan.filterPeakIntensity > 0.05) {
                      final easedFilter = progress * progress; // Quadratic ramp feels natural
                      setAutomixFilter(
                        mode: plan.filterMode,
                        intensity: (plan.filterPeakIntensity * easedFilter).clamp(0.0, 0.92),
                      );
                    }
                  } catch (_) {}
                  if (remainingMs <= 450 && _automixTriggeredTrackId != _currentTrack!.id) {
                    _automixTriggeredTrackId = _currentTrack!.id;
                    _hasLoggedCompletion = true;
                    unawaited(next());
                  }
                } else if (_automixFadingOut) {
                  _automixFadingOut = false;
                  _automixIncomingStartRatio = 1.0;
                  try {
                    setAudioVolume(volume: _volume);
                    setPlaybackSpeed(speed: _speed);
                    setAutomixFilter(mode: 0, intensity: 0.0);
                  } catch (_) {}
                }
              }
            }
            // Real-time duration recovery: never clobber duration back down when stream is legitimately longer
            if (_currentTrack != null) {
              if (_durationMs <= 10000 && _currentTrack!.durationMs > 10000) {
                _durationMs = _currentTrack!.durationMs;
                hasChange = true;
              } else if (_positionMs > _durationMs) {
                if (_streamDecodedDurationMs > _positionMs) {
                  _durationMs = _streamDecodedDurationMs;
                } else {
                  _durationMs = _positionMs + 1000;
                }
                hasChange = true;
              }
            }

            if (checkSlowPath) {
              AndroidMediaSessionService().updatePlaybackState(
                isPlaying: state == "playing",
                positionMs: pos,
                durationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs,
              );

              // Endless autoplay check: fetch more tracks when 3 to 5 tracks remain (only when loop is off)
              final remaining = _queue.length - 1 - _queueIndex;
              if (remaining <= 4 && AppSettings().autoplay && _repeatMode == RepeatMode.off && !_isFetchingAutoplay && _queue.isNotEmpty) {
                unawaited(extendQueueWithAutoplay());
              }
            }

            if (_pollTickCount % 50 == 0) {
              // Debounced session & position persistence every 5s while playing
              saveQueueState(flushImmediately: false);
            }
            if (_pollTickCount % 100 == 0 &&
                state == "playing" &&
                !_isLoadingTrack &&
                !_checkingDeviceHealth &&
                !Platform.environment.containsKey('FLUTTER_TEST')) {
              _checkingDeviceHealth = true;
              unawaited(checkAudioDeviceHealth().whenComplete(() => _checkingDeviceHealth = false));
            }
          } else if (checkSlowPath &&
              !_isLoadingTrack &&
              !_isRecoveringMidTrack &&
              (state == "playing" || state == "buffering") &&
              !Platform.environment.containsKey('FLUTTER_TEST')) {
            // Stalled-start / silent-hang watchdog:
            // If playback sits at 0ms for >6.5s or stuck buffering with zero progress for >8.5s,
            // seamlessly re-resolve & recover instead of staying silently frozen!
            final now = DateTime.now();
            final refTime = _lastPositionAdvanceAt ?? _trackStartedAt;
            if (refTime != null) {
              final stalledMs = now.difference(refTime).inMilliseconds;
              final thresholdMs = _positionMs == 0 ? 6500 : 9000;
              if (stalledMs >= thresholdMs && _midTrackRecoveryAttempts < 2) {
                _safeLogPlayback(
                  "PLAYBACK_STALL_WATCHDOG_TRIGGERED",
                  "track_id=${_currentTrack?.id}, state=$state, pos=$_positionMs, stalled_ms=$stalledMs, attempt=${_midTrackRecoveryAttempts + 1}",
                );
                unawaited(_recoverMidTrackStream());
              }
            }
          }
          if (_playbackState != state) {
            // Ignore stale or transient reports from native engine while a new track is actively loading
            if (!(_isLoadingTrack && state != "playing")) {
              final oldState = _playbackState;
              _playbackState = state;
              hasChange = true;
              AndroidMediaSessionService().updatePlaybackState(
                isPlaying: state == "playing",
                positionMs: _positionMs,
                durationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs,
              );
              _syncAndroidLiveLyricsWidget(force: true);

              // Explicit native stream/decode error: recover mid-track seamlessly instead of skipping to next song!
              if (state == "stream_error" && _currentTrack != null && !_isLoadingTrack) {
                if (_midTrackRecoveryAttempts < 2) {
                  _safeLogPlayback(
                    "STREAM_ERROR_AUTO_RECOVER",
                    "track_id=${_currentTrack?.id}, pos=$_positionMs, duration=$_durationMs, attempt=${_midTrackRecoveryAttempts + 1}",
                  );
                  unawaited(_recoverMidTrackStream());
                } else {
                  _safeLogPlayback(
                    "STREAM_ERROR_RETRIES_EXHAUSTED",
                    "track_id=${_currentTrack?.id}, pos=$_positionMs, duration=$_durationMs",
                  );
                  next();
                }
              } else {
                final isTrackEnding = state == "completed" ||
                    (oldState == "playing" && state == "stopped" && _currentTrack != null);
                if (isTrackEnding && _currentTrack != null) {
                  final knownDur = _durationMs > 10000
                      ? _durationMs
                      : (_currentTrack!.durationMs > 10000 ? _currentTrack!.durationMs : 0);
                  final isPrematureCut = knownDur > 20000 &&
                      !_hasLoggedCompletion &&
                      _positionMs < knownDur - 12000 &&
                      _positionMs < (knownDur * 0.85).round();

                  if (isPrematureCut && !_isLoadingTrack && _midTrackRecoveryAttempts < 2) {
                    // Premature stream cut/EOF mid-song (network drop / expired CDN URL):
                    // DO NOT skip to the next song — re-resolve and resume seamlessly right here!
                    _safeLogPlayback(
                      "PREMATURE_STOP_MID_TRACK_RECOVERY",
                      "track_id=${_currentTrack?.id}, state=$state, pos=$_positionMs, duration=$knownDur, attempt=${_midTrackRecoveryAttempts + 1}",
                    );
                    unawaited(_recoverMidTrackStream());
                  } else {
                    final isActuallyCompleted = state == "completed" ||
                        _hasLoggedCompletion ||
                        (knownDur > 10000 && _positionMs >= knownDur * 0.85) ||
                        (knownDur > 10000 && _positionMs >= knownDur - 15000) ||
                        (knownDur <= 10000 && _positionMs > 2000);

                    if (isActuallyCompleted) {
                      _safeLogPlayback("TRACK_NATURAL_COMPLETION", "track_id=${_currentTrack?.id}, pos=$_positionMs, duration=$knownDur, repeat=${_repeatMode.name}");
                      if (_repeatMode == RepeatMode.one) {
                        playTrackItem(_currentTrack!);
                      } else if (_repeatMode == RepeatMode.all && _queue.isNotEmpty) {
                        if (_queueIndex < _queue.length - 1) {
                          next();
                        } else {
                          jumpToQueueIndex(0);
                        }
                      } else {
                        next();
                      }
                    } else if (_positionMs > 0 && !_isLoadingTrack && _midTrackRecoveryAttempts < 2) {
                      _safeLogPlayback("AUTO_RECOVER_PREMATURE_STOP", "pos=$_positionMs, duration=$knownDur");
                      unawaited(_recoverMidTrackStream());
                    }
                  }
                }
              }
            }
          }
          if (sp != null &&
              (_currentSignalPath?.statusNote != sp.statusNote ||
                  _currentSignalPath?.isBitPerfect != sp.isBitPerfect ||
                  _currentSignalPath?.isExclusiveMode != sp.isExclusiveMode ||
                  _currentSignalPath?.outputSampleRate != sp.outputSampleRate ||
                  _currentSignalPath?.outputDevice != sp.outputDevice ||
                  _currentSignalPath?.sourceCodec != sp.sourceCodec ||
                  _currentSignalPath?.sourceBitrateKbps != sp.sourceBitrateKbps ||
                  _currentSignalPath?.sourceSampleRate != sp.sourceSampleRate)) {
            _currentSignalPath = sp;
            hasChange = true;
          }

          if (hasChange) {
            notifyListeners();
          }
        } catch (_) {}
      }
    });
  }

  void _checkTrackCompletion() {
    if (_currentTrack != null && !_hasLoggedCompletion && _durationMs > 0 && _positionMs >= _durationMs - 3500) {
      _hasLoggedCompletion = true;
      final dwellSec = _peekActiveDwellSeconds(
          fallbackPositionMs: _positionMs,
          trackDurationMs: _durationMs > 0 ? _durationMs : _currentTrack!.durationMs,
      );
      _pauseDwellClock();
      try {
        database.logListeningEvent(
          trackId: _currentTrack!.id,
          title: _currentTrack!.title,
          artistName: _currentTrack!.artistName,
          albumName: _currentTrack!.albumName,
          coverUrl: _currentTrack!.coverUrl,
          durationMs: _currentTrack!.durationMs,
          sourceProviderId: _currentTrack!.sourceProviderId,
          eventType: 'complete',
          playbackFraction: 1.0,
          dwellSeconds: dwellSec,
        );
        if (!_isDisposed) {
        historyRevisionNotifier.value++;
      }
      } catch (_) {}
    }
  }

  void toggleRightPanel() {
    _isRightPanelOpen = !_isRightPanelOpen;
    notifyListeners();
  }

  void setRightPanel(bool open) {
    if (_isRightPanelOpen != open) {
      _isRightPanelOpen = open;
      notifyListeners();
    }
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    if (_isShuffle) {
      _unshuffledQueue = List<Track>.from(_queue);
      _shuffleSeed = DateTime.now().millisecondsSinceEpoch;
      final random = math.Random(_shuffleSeed);
      if (_queue.length > 1) {
        final current = _currentTrack;
        final rest = _queue.where((t) => t.id != current?.id).toList()..shuffle(random);
        _queue.clear();
        if (current != null) {
          _queue.add(current);
          _queueIndex = 0;
        }
        _queue.addAll(rest);
      }
    } else {
      if (_unshuffledQueue.isNotEmpty) {
        final current = _currentTrack;
        _queue.clear();
        _queue.addAll(_unshuffledQueue);
        _unshuffledQueue.clear();
        if (current != null) {
          final idx = _queue.indexWhere((t) => t.id == current.id);
          if (idx != -1) _queueIndex = idx;
        }
      }
    }
    notifyListeners();
    saveQueueState(flushImmediately: true);
  }

  /// Strips any previously auto-appended Autoplay tracks after the current position
  /// so looping a playlist (`RepeatMode.all`) loops the actual playlist tracks cleanly.
  void _pruneAutoplayTracksForRepeat() {
    if (_autoplayTrackIds.isEmpty) return;
    final currentId = _currentTrack?.id;
    // Remove autoplay tracks that appear after the currently playing index
    if (_queueIndex >= 0 && _queueIndex < _queue.length) {
      for (int i = _queue.length - 1; i > _queueIndex; i--) {
        final t = _queue[i];
        if (_autoplayTrackIds.contains(t.id) && t.id != currentId) {
          _queue.removeAt(i);
        }
      }
    }
    if (_unshuffledQueue.isNotEmpty) {
      _unshuffledQueue.removeWhere(
        (t) => _autoplayTrackIds.contains(t.id) && t.id != currentId,
      );
    }
    _autoplayTrackIds.removeWhere((id) => !_queue.any((t) => t.id == id));
  }

  void setRepeatMode(RepeatMode mode) {
    _repeatMode = mode;
    _isRepeat = mode != RepeatMode.off;
    if (mode != RepeatMode.off) {
      _pruneAutoplayTracksForRepeat();
    }
    notifyListeners();
    saveQueueState(flushImmediately: true);
  }

  void toggleRepeat() {
    switch (_repeatMode) {
      case RepeatMode.off:
        _repeatMode = RepeatMode.all;
        break;
      case RepeatMode.all:
        _repeatMode = RepeatMode.one;
        break;
      case RepeatMode.one:
        _repeatMode = RepeatMode.off;
        break;
    }
    _isRepeat = _repeatMode != RepeatMode.off;
    if (_repeatMode != RepeatMode.off) {
      _pruneAutoplayTracksForRepeat();
    }
    notifyListeners();
    saveQueueState(flushImmediately: true);
  }

  void setSpeed(double val) {
    _speed = val.clamp(0.5, 2.0);
    if (RustService.isRustReady && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        setPlaybackSpeed(speed: _speed);
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
    saveQueueState(flushImmediately: true);
  }

  Future<void> playTrackItem(
    Track track, {
    PlaybackContext? context,
    int? initialPositionMs,
  }) async {
    final int sessionToken = ++_playbackSessionToken;
    _isLoadingTrack = true;
    _loadingStartedAt = DateTime.now();
    _continuousProgressMs = 0;
    _pausedAt = null;
    try {
      if (context != null) {
        _playbackContext = context;
      }
      final prevTrack = _currentTrack;
      if (prevTrack != null && prevTrack.id != track.id) {
        final plan = IntelligentTransitionEngine.instance.planTransition(
          fromTrack: prevTrack,
          toTrack: track,
        );
        IntelligentTransitionEngine.instance.setActivePlan(plan);
      }
      final prevDwellSec = _peekActiveDwellSeconds(
        fallbackPositionMs: _positionMs,
        trackDurationMs: _durationMs > 0 ? _durationMs : prevTrack?.durationMs,
      );
      final prevPos = _positionMs;
      final prevDur = _durationMs;
      final hadLoggedComp = _hasLoggedCompletion;

      // Immediately silence previous audio stream synchronously so old track audio never bleeds behind new artwork
      if (prevTrack != null && RustService.isRustReady) {
        try {
          pauseTrack();
        } catch (_) {}
      }
      _engineLoadedTrackId = null;
      _activeStreamOrFilePath = null;
      _midTrackRecoveryAttempts = 0;
      _isRecoveringMidTrack = false;
      _trackStartedAt = DateTime.now();
      _lastPositionAdvanceAt = null;
      _lastObservedPosMs = -1;

      // Immediately update track state synchronously so getters reflect the new track without delay
      _currentTrack = track;
      DynamicThemeService().updateForTrackArtwork(track.coverUrl, albumKey: track.albumName);
      _durationMs = track.durationMs > 10000 ? track.durationMs : 0;
      _streamDecodedDurationMs = 0;
      final startPos = (initialPositionMs != null && initialPositionMs > 0) ? initialPositionMs : 0;
      _positionMs = startPos;
      positionNotifier.value = startPos;
      _playbackState = "buffering";
      _resetDwellClock(startRunning: false);
      _hasLoggedCompletion = false;
      _hasFlushedAfterEnd = false;

      // Immediately push initial metadata and buffering state to Android MediaSession & Notification (0ms delay)
      AndroidMediaSessionService().updateMetadata(track);
      AndroidMediaSessionService().updatePlaybackState(
        isPlaying: true,
        positionMs: startPos,
        durationMs: track.durationMs > 0 ? track.durationMs : null,
      );
      notifyListeners();

    if (!_queue.contains(track)) {
      _queue.clear();
      _queue.add(track);
      _queueIndex = 0;
      _userQueuedTrackIds.clear();
      _autoplayTrackIds.clear();
      if (context != null) {
        _playbackContext = context;
      } else {
        _playbackContext = PlaybackContext(title: '${track.title} Radio', type: PlaybackContextType.radio);
      }
    } else {
      if (_queueIndex < 0 || _queueIndex >= _queue.length || _queue[_queueIndex].id != track.id) {
        _queueIndex = _queue.indexOf(track);
      }
      if (context != null) {
        _playbackContext = context;
      }
    }

    final remaining = _queue.length - 1 - _queueIndex;
    if (remaining <= 4 && AppSettings().autoplay && _repeatMode == RepeatMode.off) {
      unawaited(extendQueueWithAutoplay());
    }

    // Log previous track event without blocking the critical playback start path
    if (prevTrack != null && !hadLoggedComp && !_hasFlushedAfterEnd) {
      final dwellSec = prevDwellSec;
      final fraction = prevDur > 0 ? (prevPos / prevDur).clamp(0.0, 1.0) : 0.0;
      final eventType = (fraction >= 0.85 || (prevDur == 0 && dwellSec >= 60))
          ? 'complete'
          : (dwellSec < 25 || (prevDur > 0 && fraction < 0.35) ? 'skip' : 'dwell');

      if (dwellSec > 0 || fraction > 0.0) {
        unawaited(() async {
          try {
            await database.logListeningEvent(
              trackId: prevTrack.id,
              title: prevTrack.title,
              artistName: prevTrack.artistName,
              albumName: prevTrack.albumName,
              coverUrl: prevTrack.coverUrl,
              durationMs: prevDur,
              sourceProviderId: prevTrack.sourceProviderId,
              eventType: eventType,
              playbackFraction: fraction,
              dwellSeconds: dwellSec,
            );
            if ((eventType == 'complete' || dwellSec >= 25) && !_isDisposed) {
              historyRevisionNotifier.value++;
            }
          } catch (_) {}
        }());
      }
    }

    unawaited(() async {
      try {
        await database.logListeningEvent(
          trackId: track.id,
          title: track.title,
          artistName: track.artistName,
          albumName: track.albumName,
          coverUrl: track.coverUrl,
          durationMs: track.durationMs,
          sourceProviderId: track.sourceProviderId,
          eventType: 'start',
          playbackFraction: 0.0,
          dwellSeconds: 0,
        );
      } catch (_) {}
    }());

    if (_playbackSessionToken != sessionToken || _isDisposed) return;

    // Requirement 3: Prefer lossless copy when available
    // Fast path: if this track was previously matched and cached, use it immediately
    Track effectiveTrack = track;
    if (AppSettings().preferLosslessCopy && !track.isLossless) {
      final cached = _losslessUpgradeCache[track.id];
      if (cached != null) {
        effectiveTrack = cached;
      }
    }

    final downloadedPathForLossless = DownloadManager.instance.getDownloadedPath(effectiveTrack.id);
    final candidatePathForLossless = effectiveTrack.localPath ?? downloadedPathForLossless;
    final bitPerfect = AppSettings().bitPerfectEnabled &&
        _isLosslessTrackOrPath(effectiveTrack, candidatePathForLossless);

    // Synchronize active DSP, output precision, Reverb, Karaoke, Volume Boost, AutoEQ, and EQ with Rust audio pipeline
    if (RustService.isRustReady) {
      try {
        final s = AppSettings();
        setOutputPrecision16Bit(is16Bit: !s.outputPrecision32Bit);
        setAudioVolume(volume: _volume);
        setVolumeBoostDb(boostDb: s.volumeBoostDb);
        setEqGains(gains: s.effectiveEqGains);
        setLoudnessNormalization(
          enabled: s.loudnessNormalization,
          targetLufs: -14.0,
        );
        setReverb(
          enabled: s.reverbEnabled,
          roomSize: s.reverbRoomSize,
          damping: s.reverbDamping,
          wetMix: s.reverbWetMix,
        );
        setKaraokeMode(
          enabled: s.karaokeModeEnabled,
          strength: s.karaokeVocalCutStrength,
        );
        if (s.karaokeModeEnabled) {
          unawaited(KaraokeAiBridge.instance.ensureModelPrepared());
        } else {
          KaraokeAiBridge.instance.unloadModel();
        }
        if (s.autoEqAutoDetect) {
          final devs = listAudioOutputDevices();
          _availableAudioDevices = devs;
          AutoEqService.instance.autoDetectAndApply(
            activeDeviceName: _currentSignalPath?.outputDevice,
            connectedDeviceNames: devs.map((d) => d.name).toList(),
          );
        } else {
          AutoEqService.instance.pushToRust();
        }
        final spatial = SpatialAudioService.instance.settings;
        setSpatialAudioProfile(
          enabled: spatial.isEnabled || s.spatialAudio,
          mode: spatial.mode.name,
          strengthPercent: spatial.strengthPercent,
          roomSizePercent: spatial.roomSizePercent,
        );
      } catch (_) {}
    }

    _playbackError = null;
    final isOnlineAuth = repository.youtubeProvider.isAuthenticated;
    _safeLogPlayback(
      "UI_PLAY_TRACK_CLICKED",
      "track_id=${track.id}, title='${track.title}', artist='${track.artistName}', is_lossless=${track.isLossless}, is_authenticated=$isOnlineAuth",
    );

    try {
      TrackMetadata? meta;
      AudioStreamSource? audioSource;
      final downloadedPath = DownloadManager.instance.getDownloadedPath(effectiveTrack.id);
      final effectiveLocalPath = effectiveTrack.localPath ?? downloadedPath;
      if (effectiveLocalPath != null && await File(effectiveLocalPath).exists()) {
        if (_playbackSessionToken != sessionToken || _isDisposed) return;
        effectiveTrack = effectiveTrack.copyWith(localPath: effectiveLocalPath);
        _currentTrack = effectiveTrack;
        _safeLogPlayback(
          "DART_LOCAL_PLAY",
          "path=$effectiveLocalPath, bit_perfect=$bitPerfect",
        );
        try {
          if (_playbackSessionToken != sessionToken || _isDisposed) return;
          _activeStreamOrFilePath = effectiveLocalPath;
          meta = await playTrack(path: effectiveLocalPath, bitPerfect: bitPerfect);
          if (_playbackSessionToken != sessionToken || _isDisposed) {
            if (RustService.isRustReady) {
              try { pauseTrack(); } catch (_) {}
            }
            return;
          }
        } catch (e) {
          if (e.toString().contains('flutter_rust_bridge has not been initialized')) {
            debugPrint('Native engine skipped in widget test (FRB not initialized)');
          } else {
            rethrow;
          }
        }
      } else if (effectiveLocalPath != null && effectiveTrack.sourceProviderId == 'local') {
        throw FileSystemException('Local audio file missing or deleted', effectiveLocalPath);
      } else {
        final streamQuality = await NetworkTypeService().getEffectiveStreamingQuality();
        if (_playbackSessionToken != sessionToken || _isDisposed) return;
        _safeLogPlayback(
          "DART_RESOLVE_STREAM_START",
          "track_id=${effectiveTrack.id}, quality=${streamQuality.name}, network_type=${NetworkTypeService().currentNetworkType.name}",
        );
        // 0. Check disk LRU audio cache first for instant zero-buffering playback
        final diskCachedPath = await PredictiveCacheService.instance
            .getCachedAudioPath(effectiveTrack.id);
        if (_playbackSessionToken != sessionToken || _isDisposed) return;

        if (diskCachedPath != null && File(diskCachedPath).existsSync()) {
          audioSource = AudioStreamSource(
            url: diskCachedPath,
            isLocalFile: true,
            codec: effectiveTrack.codec ?? (effectiveTrack.isLossless ? 'FLAC' : 'Opus'),
            bitrateKbps: effectiveTrack.bitrateKbps ?? 160,
            sampleRate: effectiveTrack.sampleRate ?? 48000,
            bitDepth: effectiveTrack.bitDepth ?? 16,
            isLossless: effectiveTrack.isLossless,
            durationMs: effectiveTrack.durationMs > 0 ? effectiveTrack.durationMs : null,
          );
          _safeLogPlayback(
            "DART_CACHE_HIT_DISK",
            "track_id=${effectiveTrack.id}, path=$diskCachedPath",
          );
        } else {
          try {
            audioSource = await repository.resolveStream(effectiveTrack, streamQuality);
            if (_playbackSessionToken != sessionToken || _isDisposed) return;
            if (!audioSource.isLocalFile && audioSource.url.startsWith('http')) {
              PredictiveCacheService.instance.cacheResolvedUrl(
                effectiveTrack.id,
                audioSource.url,
                downloadToDisk: AppSettings().predictiveCaching,
              );
            }
          } catch (e) {
            if (_playbackSessionToken != sessionToken || _isDisposed) return;
            // In unit/widget tests without scanned local files, allow test tracks to proceed
            if (Platform.environment.containsKey('FLUTTER_TEST')) {
              audioSource = AudioStreamSource(
                url: 'test://${effectiveTrack.id}',
                isLocalFile: false,
                codec: effectiveTrack.isLossless ? 'FLAC' : 'Opus',
                bitrateKbps: effectiveTrack.isLossless ? 1411 : 160,
                sampleRate: 44100,
                bitDepth: 16,
                isLossless: effectiveTrack.isLossless,
                durationMs: effectiveTrack.durationMs > 0 ? effectiveTrack.durationMs : null,
              );
            } else {
              rethrow;
            }
          }
        }
        if (audioSource.isLossless) {
          final upgraded = effectiveTrack.copyWith(
            isLossless: true,
            codec: audioSource.codec.isNotEmpty
                ? audioSource.codec.toUpperCase()
                : 'FLAC',
            sampleRate: audioSource.sampleRate,
            bitDepth: audioSource.bitDepth,
            bitrateKbps: audioSource.bitrateKbps,
          );
          effectiveTrack = upgraded;
          _currentTrack = upgraded;
          notifyListeners();
        }
        if (audioSource.durationMs != null && audioSource.durationMs! > 10000) {
          _durationMs = audioSource.durationMs!;
          notifyListeners();
        }

        _safeLogPlayback(
          "DART_RESOLVE_STREAM_RESULT",
          "track_id=${effectiveTrack.id}, is_local=${audioSource.isLocalFile}, url_preview=${audioSource.url.length > 50 ? audioSource.url.substring(0, 50) : audioSource.url}",
        );
        try {
          if (_playbackSessionToken != sessionToken || _isDisposed) return;
          _activeStreamOrFilePath = audioSource.url;
          _streamResolvedAt = DateTime.now();
          if (audioSource.isLocalFile || audioSource.isLossless) {
            final streamBitPerfect = AppSettings().bitPerfectEnabled &&
                (_isLosslessTrackOrPath(effectiveTrack, audioSource.url) || audioSource.isLossless);
            meta = await playTrack(path: audioSource.url, bitPerfect: streamBitPerfect);
          } else {
            meta = await playTrack(path: audioSource.url, bitPerfect: false);
          }
          if (_playbackSessionToken != sessionToken || _isDisposed) {
            if (RustService.isRustReady) {
              try { pauseTrack(); } catch (_) {}
            }
            return;
          }
          prefetchNextTrackStream();
        } catch (e) {
          if (_playbackSessionToken != sessionToken || _isDisposed) return;
          if (e.toString().contains('flutter_rust_bridge has not been initialized')) {
            debugPrint('Native engine skipped in widget test (FRB not initialized)');
          } else if (!audioSource.isLocalFile) {
            // If an alternate CDN (Monochrome FLAC / JioSaavn 320k / expired YouTube URL) failed to
            // open or decode on this device/region, evict cached URLs and fall back cleanly to the
            // direct catalog stream so playback never stalls on Android or Windows.
            _safeLogPlayback(
              "DART_STREAM_FALLBACK_RETRY",
              "track_id=${effectiveTrack.id}, failed_url_host=${Uri.tryParse(audioSource.url)?.host ?? 'unknown'}, err='$e'",
            );
            final failedUrl = audioSource.url.toLowerCase();
            final wasSecondarySource = audioSource.isLossless ||
                failedUrl.contains('saavncdn') ||
                failedUrl.contains('jiosaavn') ||
                failedUrl.contains('monochrome') ||
                failedUrl.contains('archive.org');
            LosslessModuleService.instance.invalidateCacheForTrack(effectiveTrack);
            JioSaavnAudioResolver.invalidateCache(effectiveTrack.id);
            repository.invalidateStreamCache(effectiveTrack.id);
            try {
              audioSource = await repository.resolveStream(
                effectiveTrack,
                streamQuality,
                skipLosslessModules: wasSecondarySource,
                skipJioSaavn: wasSecondarySource,
              );
              if (_playbackSessionToken != sessionToken || _isDisposed) return;
              effectiveTrack = effectiveTrack.copyWith(
                isLossless: audioSource.isLossless,
                codec: audioSource.codec.isNotEmpty ? audioSource.codec.toUpperCase() : effectiveTrack.codec,
                bitrateKbps: audioSource.bitrateKbps > 0 ? audioSource.bitrateKbps : effectiveTrack.bitrateKbps,
                sampleRate: audioSource.sampleRate > 0 ? audioSource.sampleRate : effectiveTrack.sampleRate,
                bitDepth: audioSource.bitDepth > 0 ? audioSource.bitDepth : effectiveTrack.bitDepth,
              );
              _currentTrack = effectiveTrack;
              _activeStreamOrFilePath = audioSource.url;
              meta = await playTrack(path: audioSource.url, bitPerfect: false);
              if (_playbackSessionToken != sessionToken || _isDisposed) return;
            } catch (reErr) {
              _safeLogPlayback("DART_STREAM_RERESOLVE_FAILED", "track_id=${effectiveTrack.id}, error='$reErr'");
              rethrow;
            }
          } else {
            rethrow;
          }
        }
      }

      // Authoritative track duration resolution:
      // 1. Catalog / search track metadata (effectiveTrack.durationMs) is authoritative if > 10s
      // 2. Stream format approxDurationMs (audioSource.durationMs) if > 10s
      // 3. Decoder / container metadata (meta.durationMs) only if plausible (> 10s)
      int resolvedDur = 0;
      final decDur = (meta != null && meta.durationMs > BigInt.from(10000))
          ? meta.durationMs.toInt()
          : 0;
      final sourceDur = audioSource?.durationMs ?? 0;
      _streamDecodedDurationMs = decDur > sourceDur ? decDur : sourceDur;
      if (effectiveTrack.durationMs > 10000) {
        resolvedDur = effectiveTrack.durationMs;
        // Refine with decoder duration only if it is a plausible full song (> 30s and within delta)
        if (decDur > 30000 && (decDur - effectiveTrack.durationMs).abs() < 15000) {
          resolvedDur = decDur;
        }
      } else if (sourceDur > 10000) {
        resolvedDur = sourceDur;
      } else if (decDur > 10000) {
        resolvedDur = decDur;
      }

      final finalCodec = (meta?.codec.isNotEmpty ?? false)
          ? meta!.codec
          : effectiveTrack.codec;
      final finalBitrate = (meta != null && meta.bitrateKbps > 0)
          ? meta.bitrateKbps
          : effectiveTrack.bitrateKbps;

      if (resolvedDur > 10000) {
        _durationMs = resolvedDur;
        effectiveTrack = effectiveTrack.copyWith(
          durationMs: resolvedDur,
          codec: finalCodec,
          bitrateKbps: finalBitrate,
        );
        _currentTrack = effectiveTrack;
        if (_queueIndex >= 0 && _queueIndex < _queue.length) {
          _queue[_queueIndex] = effectiveTrack;
        }
      } else if (finalCodec != null || finalBitrate != null) {
        effectiveTrack = effectiveTrack.copyWith(
          codec: finalCodec,
          bitrateKbps: finalBitrate,
        );
        _currentTrack = effectiveTrack;
        if (_queueIndex >= 0 && _queueIndex < _queue.length) {
          _queue[_queueIndex] = effectiveTrack;
        }
      }

      // Restore / smoothly fade in volume, DJ filter & tempo glide after an Automix transition
      _automixFadeInTimer?.cancel();
      _automixFadeInTimer = null;
      if (_automixFadingOut && RustService.isRustReady && AppSettings().automixLevel != 'Off') {
        _automixFadingOut = false;
        final double startTempoRatio = _automixIncomingStartRatio;
        _automixIncomingStartRatio = 1.0;
        int step = 0;
        const int totalSteps = 16;
        try {
          setAudioVolume(volume: (_volume * 0.14).clamp(0.0, 1.0));
          setAutomixFilter(mode: 0, intensity: 0.0);
          if ((startTempoRatio - 1.0).abs() > 0.005) {
            setPlaybackSpeed(speed: (_speed * startTempoRatio).clamp(0.5, 2.0));
          } else {
            setPlaybackSpeed(speed: _speed);
          }
        } catch (_) {}
        _automixFadeInTimer = Timer.periodic(const Duration(milliseconds: 55), (t) {
          step++;
          if (_isDisposed || step >= totalSteps) {
            t.cancel();
            if (!_isDisposed && RustService.isRustReady) {
              try {
                setAudioVolume(volume: _volume);
                setPlaybackSpeed(speed: _speed);
                setAutomixFilter(mode: 0, intensity: 0.0);
              } catch (_) {}
            }
            return;
          }
          final norm = (step / totalSteps).clamp(0.0, 1.0);
          final eased = math.sin(norm * math.pi * 0.5);
          try {
            setAudioVolume(volume: (_volume * (0.14 + 0.86 * eased)).clamp(0.0, 1.0));
            if ((startTempoRatio - 1.0).abs() > 0.005) {
              final curRatio = startTempoRatio + (1.0 - startTempoRatio) * eased;
              setPlaybackSpeed(speed: (_speed * curRatio).clamp(0.5, 2.0));
            }
          } catch (_) {}
        });
      } else if (RustService.isRustReady) {
        if (_automixFadingOut) {
          _automixFadingOut = false;
          _automixIncomingStartRatio = 1.0;
          try {
            setAudioVolume(volume: _volume);
          } catch (_) {}
        }
        try {
          setAutomixFilter(mode: 0, intensity: 0.0);
          setPlaybackSpeed(speed: _speed);
        } catch (_) {}
      }

      _playbackState = "playing";
      _trackStartedAt = DateTime.now();
      _lastPositionAdvanceAt = DateTime.now();
      _lastObservedPosMs = startPos;
      if (RustService.isRustReady) {
        try {
          _selectedAudioDeviceId = getSelectedAudioOutputDeviceId();
          _pendingAudioDeviceId = getPendingAudioOutputDeviceId();
        } catch (_) {}
      }
      _resumeDwellClock();
      _playbackError = null;
      if (RustService.isRustReady) {
        try { _currentSignalPath = getSignalPathInfo(); } catch (_) {}
        if (_currentSignalPath == null ||
            _currentSignalPath!.sourceCodec.isEmpty ||
            _currentSignalPath!.sourceCodec.toLowerCase() == 'none' ||
            _currentSignalPath!.sourceBitrateKbps == 0) {
          final probeCodec = (finalCodec != null && finalCodec.isNotEmpty)
              ? finalCodec
              : (audioSource?.codec.toUpperCase() ?? 'OPUS');
          final probeBitrate = (finalBitrate != null && finalBitrate > 0)
              ? finalBitrate
              : ((audioSource != null && audioSource.bitrateKbps > 0)
                  ? audioSource.bitrateKbps
                  : 160);
          final metaCodecUpper = (meta?.codec ?? '').toUpperCase();
          final isLosslessResolved = effectiveTrack.isLossless ||
              (audioSource?.isLossless ?? false) ||
              metaCodecUpper == 'FLAC' ||
              metaCodecUpper == 'ALAC' ||
              metaCodecUpper == 'WAV' ||
              metaCodecUpper == 'PCM';
          _currentSignalPath = SignalPathInfo(
            sourceTitle: effectiveTrack.title,
            sourceFormat: isLosslessResolved ? 'Lossless PCM' : 'Standard Encoded',
            sourceCodec: probeCodec,
            sourceContainer: audioSource?.isLocalFile == true
                ? 'Local'
                : (isLosslessResolved ? probeCodec : 'WebM/M4A'),
            sourceSampleRate: meta?.sampleRate ?? audioSource?.sampleRate ?? (isLosslessResolved ? 44100 : 48000),
            sourceBitDepth: meta?.bitDepth ?? audioSource?.bitDepth ?? 16,
            sourceChannels: meta?.channels ?? 2,
            sourceBitrateKbps: probeBitrate,
            isLossless: isLosslessResolved,
            decoderName: 'Symphonia v0.5 ($probeCodec)',
            processingStages: const ['32-bit Float Internal Precision'],
            outputDevice: 'Default Audio Device',
            outputSampleRate: 48000,
            outputBitDepth: 32,
            isBitPerfect: false,
            isExclusiveMode: false,
            statusNote: isLosslessResolved
                ? 'Lossless $probeCodec stream decoded to 32-bit float'
                : 'Lossy stream decoded to 32-bit float',
          );
        }
      }
      _engineLoadedTrackId = effectiveTrack.id;
      if (startPos > 0) {
        seek(startPos);
      }
      notifyListeners();

      _consecutiveErrors = 0;
      // Update Android MediaSession notification and Windows Discord Rich Presence
      AndroidMediaSessionService().updateMetadata(effectiveTrack);
      AndroidMediaSessionService().updatePlaybackState(
        isPlaying: true,
        positionMs: startPos,
        durationMs: _durationMs > 0 ? _durationMs : effectiveTrack.durationMs,
      );
      _syncDiscordActivity(effectiveTrack, isPlaying: true, positionMs: startPos);
      ListenTogetherService().broadcastPlayback(
        track: effectiveTrack,
        positionMs: startPos,
        isPlaying: true,
      );

      // Keep Windows/Android image cache trimmed across track transitions to prevent RAM creep
      AppPerformanceManager.trimImageCacheIfNeeded();

      // Background local/Subsonic lossless check only (never interrupt playing track for remote modules)
      if (AppSettings().preferLosslessCopy &&
          !effectiveTrack.isLossless &&
          effectiveTrack.localPath == null &&
          !TrackMatcher.isDerivativeOrMashup(effectiveTrack)) {
        _raceQualityUpgrade(track, sessionToken);
      }
    } catch (e, st) {
      if (_playbackSessionToken != sessionToken || _isDisposed) return;
      _engineLoadedTrackId = null;
      final errStr = e.toString();
      _playbackState = "error";
      _playbackError = errStr;
      _safeLogPlayback(
        "DART_PLAYBACK_EXCEPTION",
        "track_id=${track.id}, error='$errStr'",
      );
      debugPrint("[PlaybackError] Failed to play track ${track.id}: $errStr\n$st");

      // Broadcast user-facing notification for offline mode or unavailable track
      final isOfflineBlocked = errStr.toLowerCase().contains('offline mode is enabled');
      if (isOfflineBlocked) {
        _consecutiveErrors = 0;
        playbackMessageNotifier.value =
            'Offline Mode is ON — tap "Go Online" to play "${track.title}".';
      } else {
        _consecutiveErrors++;
        if (_consecutiveErrors < 2 && _queue.isNotEmpty && _queueIndex < _queue.length - 1) {
          playbackMessageNotifier.value = "Track unavailable: \"${track.title}\". Skipping...";
          Future.delayed(const Duration(milliseconds: 500), () {
            if (!_isDisposed && _playbackState == "error" && _currentTrack?.id == track.id) {
              next();
            }
          });
        } else {
          playbackMessageNotifier.value = "Could not play \"${track.title}\". Playback paused.";
        }
      }
    }

    if (_playbackSessionToken != sessionToken || _isDisposed) return;
    unawaited(_loadLyricsForTrack(effectiveTrack));
    notifyListeners();
  } finally {
    if (_playbackSessionToken == sessionToken) {
      _isLoadingTrack = false;
    }
  }
}

  Future<void> _loadLyricsForTrack(Track track) async {
    _lyricsData = null;
    _currentLyrics = null;
    _lyricsOffsetMs =
        _savedLyricsOffsets[track.id] ?? AppSettings().defaultLyricsOffsetMs;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      _lyricsData = LyricsData.empty;
      notifyListeners();
      return;
    }
    try {
      final lyrics = await lyricsRepository.getLyricsForTrack(track);
      if (_isDisposed || _currentTrack?.id != track.id) return;
      _lyricsData = lyrics;
      if (lyrics.isSynced && lyrics.lines.isNotEmpty) {
        _currentLyrics = lyrics.lines.map((l) => l.text).join('\n');
      } else if (lyrics.plainText != null && lyrics.plainText!.isNotEmpty) {
        _currentLyrics = lyrics.plainText;
      } else {
        _currentLyrics = "No synchronized lyrics found for \"${track.title}\"";
      }
    } catch (_) {
      if (_isDisposed || _currentTrack?.id != track.id) return;
      _currentLyrics = "Lyrics offline";
      _lyricsData = LyricsData.empty;
    }
    notifyListeners();
    _syncAndroidLiveLyricsWidget(force: true);
  }

  /// Pushes delta-only live synced lyrics to the Android Live Lyrics home screen widget.
  void _syncAndroidLiveLyricsWidget({bool force = false}) {
    if (!Platform.isAndroid && !AndroidMediaSessionService.isTestMode) return;
    final track = _currentTrack;
    if (track == null) {
      unawaited(AndroidMediaSessionService().updateLiveLyrics(
        prevLine: '',
        currentLine: 'Play a song for live synced lyrics',
        nextLine: '',
        isSynced: false,
        isPlaying: false,
        title: 'ArgonMusic',
        artist: 'Tap to play music',
        force: force,
      ));
      return;
    }

    String prevLine = '';
    String currentLine = '';
    String nextLine = '';
    final lyrics = _lyricsData;
    final isSynced = lyrics != null && lyrics.isSynced && lyrics.lines.isNotEmpty;

    if (isSynced) {
      final idx = activeLyricLineIndex;
      if (idx >= 0 && idx < lyrics.lines.length) {
        currentLine = lyrics.lines[idx].text.trim();
        if (idx - 1 >= 0) prevLine = lyrics.lines[idx - 1].text.trim();
        if (idx + 1 < lyrics.lines.length) nextLine = lyrics.lines[idx + 1].text.trim();
      } else {
        currentLine = track.title;
        nextLine = lyrics.lines.first.text.trim();
      }
    } else if (lyrics != null && (lyrics.plainText?.trim().isNotEmpty ?? false)) {
      final plainLines = lyrics.plainText!
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (plainLines.isNotEmpty) {
        currentLine = plainLines.first;
        if (plainLines.length > 1) nextLine = plainLines[1];
      }
    } else {
      currentLine = track.title;
      nextLine = 'Syncing lyrics...';
    }

    unawaited(AndroidMediaSessionService().updateLiveLyrics(
      prevLine: prevLine,
      currentLine: currentLine,
      nextLine: nextLine,
      isSynced: isSynced,
      isPlaying: isPlaying,
      title: track.title,
      artist: track.artistName,
      force: force,
    ));
  }

  void reloadLyrics() {
    if (_currentTrack != null) {
      lyricsRepository.clearCache();
      unawaited(_loadLyricsForTrack(_currentTrack!));
    }
  }

  /// Probes alternate enabled lyric providers for the active track if timing feels off;
  /// switches automatically to the highest-scoring sync match, or reverts cleanly to original.
  Future<String> smartSwitchLyricsProvider() async {
    final track = _currentTrack;
    if (track == null) return "No track playing";
    final res = await lyricsRepository.autoSwitchProviderForTrack(
      track,
      currentLyrics: _lyricsData,
    );
    if (_isDisposed || _currentTrack?.id != track.id) {
      return "Track changed";
    }
    _lyricsData = res.lyrics;
    if (res.lyrics.isSynced && res.lyrics.lines.isNotEmpty) {
      _currentLyrics = res.lyrics.lines.map((l) => l.text).join('\n');
    } else if (res.lyrics.plainText != null && res.lyrics.plainText!.isNotEmpty) {
      _currentLyrics = res.lyrics.plainText;
    }
    notifyListeners();
    _syncAndroidLiveLyricsWidget(force: true);
    if (res.switched) {
      return "Switched lyrics provider: ${res.originalSource} → ${res.lyrics.source}";
    }
    return "No tighter sync found — kept ${res.originalSource}";
  }

  Future<void> retryCurrentTrack() async {
    if (_currentTrack != null) {
      _playbackError = null;
      _playbackState = "playing";
      notifyListeners();
      await playTrackItem(_currentTrack!);
    }
  }

  /// Sets mock lyrics and active track state directly for testing lyrics UI without network side-effects.
  @visibleForTesting
  void setLyricsForTesting(LyricsData lyrics, {Track? track, int positionMs = 0}) {
    if (track != null) {
      _currentTrack = track;
    }
    _lyricsData = lyrics;
    if (lyrics.isSynced && lyrics.lines.isNotEmpty) {
      _currentLyrics = lyrics.lines.map((l) => l.text).join('\n');
    } else {
      _currentLyrics = lyrics.plainText;
    }
    _positionMs = positionMs;
    positionNotifier.value = positionMs;
    notifyListeners();
  }

  /// Sets playback state, track, and SignalPath directly for unit/widget tests without native Rust FFI.
  @visibleForTesting
  void setPlaybackStateForTesting({
    Track? track,
    SignalPathInfo? signalPath,
    String? playbackState,
    int? positionMs,
    int? durationMs,
  }) {
    if (track != null) _currentTrack = track;
    if (signalPath != null) _currentSignalPath = signalPath;
    if (playbackState != null) _playbackState = playbackState;
    if (positionMs != null) {
      _positionMs = positionMs;
      positionNotifier.value = positionMs;
    }
    if (durationMs != null) _durationMs = durationMs;
    notifyListeners();
  }

  /// Asynchronously checks fast local/Subsonic libraries for an exact lossless FLAC/ALAC
  /// copy without delaying initial playback or interrupting with remote version swaps.
  Future<void> _raceQualityUpgrade(Track initialTrack, int sessionToken) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (TrackMatcher.isDerivativeOrMashup(initialTrack)) return;
    try {
      // Only check verified local / Subsonic libraries mid-song (remote lossless modules
      // already ran prior to playback inside resolveStream — re-running them mid-song
      // causes audible stop/reload pauses and risks swapping to a different version).
      final losslessMatch = await repository.findLosslessMatch(
        initialTrack,
        includeRemoteModules: false,
      );

      // Verify that this playback session is still the active one
      if (_playbackSessionToken != sessionToken || _currentTrack?.id != initialTrack.id) {
        if (losslessMatch != null) {
          _losslessUpgradeCache[initialTrack.id] = losslessMatch;
        }
        return;
      }

      if (losslessMatch != null &&
          (losslessMatch.localPath != null || losslessMatch.sourceProviderId == 'subsonic')) {
        await _performSeamlessHotSwap(initialTrack, losslessMatch, sessionToken);
        return;
      }
    } catch (e) {
      debugPrint('[QualityUpgrade] Race finished without swap: $e');
    }
  }

  Future<void> _performSeamlessHotSwap(Track initialTrack, Track upgradedTrack, int sessionToken) async {
    _isLoadingTrack = true;
    try {
      final currentPos = _positionMs;
      final bitPerfect = AppSettings().bitPerfectEnabled && upgradedTrack.isLossless;

      _safeLogPlayback(
        "QUALITY_UPGRADE_HOTSWAP",
        "upgrading ${initialTrack.id} to lossless ${upgradedTrack.id} at pos=${currentPos}ms",
      );

      final upgradedDownload = DownloadManager.instance.getDownloadedPath(upgradedTrack.id);
      final upgradedPath = upgradedTrack.localPath ?? upgradedDownload;
      if (upgradedPath != null && await File(upgradedPath).exists()) {
        try {
          await playTrack(path: upgradedPath, bitPerfect: bitPerfect);
        } catch (e) {
          if (!e.toString().contains('flutter_rust_bridge has not been initialized')) rethrow;
        }
      } else {
        final streamQuality = await NetworkTypeService().getEffectiveStreamingQuality();
        final audioSource = await repository.resolveStream(upgradedTrack, streamQuality);
        try {
          await playTrack(
            path: audioSource.url,
            bitPerfect: bitPerfect && (audioSource.isLocalFile || audioSource.isLossless),
          );
        } catch (e) {
          if (!e.toString().contains('flutter_rust_bridge has not been initialized')) rethrow;
        }
      }

      if (currentPos > 0) {
        seek(currentPos);
      }

      if (_playbackSessionToken == sessionToken) {
        _currentTrack = upgradedTrack;
        _losslessUpgradeCache[initialTrack.id] = upgradedTrack;
        try { _currentSignalPath = getSignalPathInfo(); } catch (_) {}
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[QualityUpgrade] Hot-swap failed: $e');
    } finally {
      _isLoadingTrack = false;
    }
  }

  /// Seamlessly recovers a stalled or prematurely interrupted stream at the exact playback position
  /// by evicting stale CDN/lossless caches and re-resolving from the freshest available source.
  Future<void> _recoverMidTrackStream() async {
    if (_isRecoveringMidTrack || _isLoadingTrack || _currentTrack == null || _isDisposed) return;
    _isRecoveringMidTrack = true;
    _midTrackRecoveryAttempts++;
    final attempt = _midTrackRecoveryAttempts;
    final track = _currentTrack!;
    final resumePos = _positionMs;
    final sessionToken = _playbackSessionToken;

    try {
      // Evict potentially expired/broken secondary & primary URLs so we get a fresh working stream
      LosslessModuleService.instance.invalidateCacheForTrack(track);
      JioSaavnAudioResolver.invalidateCache(track.id);
      repository.invalidateStreamCache(track.id);
      PredictiveCacheService.instance.invalidateUrl(track.id);
      if (RustService.isRustReady) {
        try {
          setAutomixFilter(mode: 0, intensity: 0.0);
          pauseTrack();
        } catch (_) {}
      }
      await Future.delayed(const Duration(milliseconds: 220));
      if (_isDisposed || _playbackSessionToken != sessionToken || _currentTrack?.id != track.id) return;

      final downloadedPath = DownloadManager.instance.getDownloadedPath(track.id);
      final localPath = track.localPath ?? downloadedPath;
      String targetUrlOrPath;
      bool bp = false;
      if (localPath != null && await File(localPath).exists()) {
        targetUrlOrPath = localPath;
        bp = AppSettings().bitPerfectEnabled && _isLosslessTrackOrPath(track, localPath);
      } else {
        final streamQuality = await NetworkTypeService().getEffectiveStreamingQuality();
        final isDerivative = TrackMatcher.isDerivativeOrMashup(track);
        final audioSource = await repository.resolveStream(
          track,
          streamQuality,
          skipLosslessModules: isDerivative || attempt >= 1,
          skipJioSaavn: isDerivative || attempt >= 2,
        );
        if (_isDisposed || _playbackSessionToken != sessionToken || _currentTrack?.id != track.id) return;
        targetUrlOrPath = audioSource.url;
      }

      _activeStreamOrFilePath = targetUrlOrPath;
      _streamResolvedAt = DateTime.now();
      await playTrack(path: targetUrlOrPath, bitPerfect: bp);
      if (_isDisposed || _playbackSessionToken != sessionToken) return;

      if (resumePos > 1500) {
        seek(resumePos);
      }
      if (RustService.isRustReady) {
        try {
          setPlaybackSpeed(speed: _speed);
          setAutomixFilter(mode: 0, intensity: 0.0);
        } catch (_) {}
      }
      _playbackState = "playing";
      _playbackError = null;
      _trackStartedAt = DateTime.now();
      _lastPositionAdvanceAt = DateTime.now();
      _lastObservedPosMs = resumePos;
      try {
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
      notifyListeners();
    } catch (e) {
      debugPrint("[AudioRecovery] Mid-track recovery attempt $attempt failed: $e");
      if (attempt >= 2 && !_isDisposed && _currentTrack?.id == track.id) {
        // Fallback to full track reload if seamless mid-track recovery failed twice
        await recoverAudioEngine();
      }
    } finally {
      _isRecoveringMidTrack = false;
    }
  }

  Future<void> recoverAudioEngine() async {
    try {
      final track = _currentTrack;
      final resumePos = _positionMs;
      stop();
      await Future.delayed(const Duration(milliseconds: 200));
      if (track != null) {
        await playTrackItem(track, initialPositionMs: resumePos > 1500 ? resumePos : null);
      }
    } catch (e) {
      debugPrint("[AudioRecovery] Engine recovery note: $e");
    }
  }

  void updateSpatialAudio(bool enabled, {SpatialMode? mode}) {
    final svc = SpatialAudioService.instance;
    if (mode != null) {
      svc.setMode(mode, autoEnable: enabled);
    } else if (svc.isEnabled != enabled) {
      svc.setEnabled(enabled);
    }
    if (RustService.isRustReady) {
      try {
        final s = svc.settings;
        setSpatialAudioProfile(
          enabled: enabled,
          mode: s.mode.name,
          strengthPercent: s.strengthPercent,
          roomSizePercent: s.roomSizePercent,
        );
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateEightDAudio(bool enabled, {double? speedHz}) {
    final speed = (speedHz ?? AppSettings().eightDAudioSpeedHz).clamp(0.04, 1.0);
    if (RustService.isRustReady) {
      try {
        set8DAudio(enabled: enabled, speedHz: speed);
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateOutputPrecision({required bool is32Bit}) {
    if (RustService.isRustReady) {
      try {
        setOutputPrecision16Bit(is16Bit: !is32Bit);
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateVolumeBoostDb(double boostDb) {
    AppSettings().setVolumeBoostDb(boostDb);
    if (RustService.isRustReady) {
      try {
        setVolumeBoostDb(boostDb: AppSettings().volumeBoostDb);
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateReverb({
    required bool enabled,
    String? preset,
    double? roomSize,
    double? damping,
    double? wetMix,
  }) {
    final s = AppSettings();
    if (preset != null && roomSize == null && damping == null && wetMix == null) {
      s.applyReverbPreset(preset);
    } else {
      s.setReverb(
        enabled: enabled,
        preset: preset,
        roomSize: roomSize,
        damping: damping,
        wetMix: wetMix,
      );
    }
    if (RustService.isRustReady) {
      try {
        setReverb(
          enabled: s.reverbEnabled,
          roomSize: s.reverbRoomSize,
          damping: s.reverbDamping,
          wetMix: s.reverbWetMix,
        );
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateKaraokeMode(bool enabled, {double? strength}) {
    final s = AppSettings();
    s.setKaraokeMode(enabled, strength: strength);
    if (RustService.isRustReady) {
      try {
        if (s.karaokeModeEnabled) {
          unawaited(KaraokeAiBridge.instance.ensureModelPrepared());
        }
        setKaraokeMode(
          enabled: s.karaokeModeEnabled,
          strength: s.karaokeVocalCutStrength,
        );
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void addBookmarkAtCurrentPosition({String note = '', bool isChapter = false}) {
    if (_currentTrack != null) {
      AudioBookmarkService.instance.addBookmark(
        trackId: _currentTrack!.id,
        trackTitle: _currentTrack!.title,
        artist: _currentTrack!.artistName,
        positionMs: _positionMs,
        note: note,
        isChapter: isChapter,
      );
    }
  }

  void pause() {
    if (_playbackState == "playing" || _playbackState == "buffering") {
      _pausedAt = DateTime.now();
      _pauseDwellClock();
      if (RustService.isRustReady) {
        try {
          setAutomixFilter(mode: 0, intensity: 0.0);
          pauseTrack();
        } catch (_) {}
      }
      _playbackState = "paused";
      saveQueueState();
      AndroidMediaSessionService().updatePlaybackState(
        isPlaying: false,
        positionMs: _positionMs,
        durationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs,
        force: true,
      );
      _syncDiscordActivity(_currentTrack, isPlaying: false, positionMs: _positionMs);
      if (_currentTrack != null) {
        ListenTogetherService().broadcastPlayback(
          track: _currentTrack!,
          positionMs: _positionMs,
          isPlaying: false,
        );
      }
      notifyListeners();
    }
  }

  Future<void> resume() async {
    // Guard against stuck loading state if OS froze the app in background for hours
    if (_isLoadingTrack &&
        _loadingStartedAt != null &&
        DateTime.now().difference(_loadingStartedAt!) > const Duration(seconds: 18)) {
      _isLoadingTrack = false;
      _isRecoveringMidTrack = false;
    }

    // If the native audio engine has not loaded the current track yet
    // (e.g. app cold start after restored queue state), actively resolve and load it.
    if (_currentTrack != null && _engineLoadedTrackId != _currentTrack!.id) {
      final targetPos = _positionMs;
      await playTrackItem(_currentTrack!, context: _playbackContext, initialPositionMs: targetPos);
      return;
    }

    // Long-pause / stale signed URL recovery:
    // If left paused for >25 min (or remote HTTP stream is >45 min old), CDN signed URLs
    // and OS audio handles have usually expired. Proactively re-resolve a fresh stream and
    // seek to the exact saved position so pressing Play NEVER spins forever!
    final bool isRemoteStream = _activeStreamOrFilePath != null &&
        (_activeStreamOrFilePath!.startsWith('http://') ||
            _activeStreamOrFilePath!.startsWith('https://'));
    final bool pausedTooLong = _pausedAt != null &&
        DateTime.now().difference(_pausedAt!) > const Duration(minutes: 25);
    final bool streamTooOld = _streamResolvedAt != null &&
        DateTime.now().difference(_streamResolvedAt!) > const Duration(minutes: 45);
    if (_currentTrack != null && isRemoteStream && (pausedTooLong || streamTooOld)) {
      final track = _currentTrack!;
      final targetPos = _positionMs;
      _pausedAt = null;
      _midTrackRecoveryAttempts = 0;
      _safeLogPlayback(
        "LONG_PAUSE_FRESH_STREAM_RELOAD",
        "track_id=${track.id}, pos=$targetPos, pausedTooLong=$pausedTooLong, streamTooOld=$streamTooOld",
      );
      LosslessModuleService.instance.invalidateCacheForTrack(track);
      JioSaavnAudioResolver.invalidateCache(track.id);
      repository.invalidateStreamCache(track.id);
      PredictiveCacheService.instance.invalidateUrl(track.id);
      await playTrackItem(track, context: _playbackContext, initialPositionMs: targetPos);
      return;
    }

    if (_playbackState == "paused") {
      _pausedAt = null;
      final posBeforeResume = _positionMs;
      final sessionBeforeResume = _playbackSessionToken;
      if (RustService.isRustReady) {
        try {
          resumeTrack();
          setPlaybackSpeed(speed: _speed);
        } catch (_) {}
      }
      _playbackState = "playing";
      _trackStartedAt = DateTime.now();
      _lastPositionAdvanceAt = DateTime.now();
      _lastObservedPosMs = _positionMs;
      if (RustService.isRustReady) {
        try {
          _selectedAudioDeviceId = getSelectedAudioOutputDeviceId();
          _pendingAudioDeviceId = getPendingAudioOutputDeviceId();
        } catch (_) {}
      }
      _resumeDwellClock();
      AndroidMediaSessionService().updatePlaybackState(
        isPlaying: true,
        positionMs: _positionMs,
        durationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs,
        force: true,
      );
      _syncDiscordActivity(_currentTrack, isPlaying: true, positionMs: _positionMs);
      if (_currentTrack != null) {
        ListenTogetherService().broadcastPlayback(
          track: _currentTrack!,
          positionMs: _positionMs,
          isPlaying: true,
        );
      }
      notifyListeners();

      // Post-resume stall watchdog: if OS dropped the audio handle or stream expired silently
      // during a shorter pause, recover cleanly after 3.5s instead of spinning forever!
      if (isRemoteStream && !Platform.environment.containsKey('FLUTTER_TEST')) {
        unawaited(Future.delayed(const Duration(milliseconds: 3500), () {
          if (_isDisposed ||
              _playbackSessionToken != sessionBeforeResume ||
              _isLoadingTrack ||
              _isRecoveringMidTrack) {
            return;
          }
          if ((_playbackState == "playing" || _playbackState == "buffering") &&
              _positionMs == posBeforeResume) {
            _safeLogPlayback(
              "POST_RESUME_STALL_RECOVERY",
              "track_id=${_currentTrack?.id}, stuck_pos=$posBeforeResume",
            );
            _midTrackRecoveryAttempts = 0;
            unawaited(_recoverMidTrackStream());
          }
        }));
      }
    } else if (_currentTrack != null && _playbackState != "playing" && _playbackState != "buffering") {
      final targetPos = _positionMs;
      await playTrackItem(_currentTrack!, context: _playbackContext, initialPositionMs: targetPos);
    }
  }

  void togglePlayPause() {
    if (_playbackState == "playing" || _playbackState == "buffering") {
      pause();
    } else if (_currentTrack != null && _engineLoadedTrackId != _currentTrack!.id) {
      unawaited(resume());
    } else if (_playbackState == "paused") {
      unawaited(resume());
    } else if (_currentTrack != null) {
      playTrackItem(_currentTrack!, context: _playbackContext);
    }
  }

  void stop() {
    _playbackSessionToken++;
    _engineLoadedTrackId = null;
    _activeStreamOrFilePath = null;
    if (RustService.isRustReady) {
      try { stopTrack(); } catch (_) {}
    }
    if (!_isDisposed &&
        _currentTrack != null &&
        !_hasLoggedCompletion &&
        !_hasFlushedAfterEnd) {
      final dwellSec = _peekActiveDwellSeconds(
        fallbackPositionMs: _positionMs,
        trackDurationMs: _durationMs > 0 ? _durationMs : _currentTrack!.durationMs,
      );
      _pauseDwellClock();
      _activePlayMs = 0;
      final dur = _durationMs > 0 ? _durationMs : _currentTrack!.durationMs;
      final fraction = dur > 0 ? (_positionMs / dur).clamp(0.0, 1.0) : 0.0;
      final eventType = (fraction >= 0.85 || (dur == 0 && dwellSec >= 60))
          ? 'complete'
          : (dwellSec < 25 || (dur > 0 && fraction < 0.35) ? 'skip' : 'dwell');
      if (dwellSec > 0 || fraction > 0.0) {
        try {
          unawaited(database
              .logListeningEvent(
                trackId: _currentTrack!.id,
                title: _currentTrack!.title,
                artistName: _currentTrack!.artistName,
                albumName: _currentTrack!.albumName,
                coverUrl: _currentTrack!.coverUrl,
                durationMs: dur,
                sourceProviderId: _currentTrack!.sourceProviderId,
                eventType: eventType,
                playbackFraction: fraction,
                dwellSeconds: dwellSec,
              )
              .catchError((_) => 0));
          if (eventType == 'complete' || dwellSec >= 25) {
            if (!_isDisposed) {
              historyRevisionNotifier.value++;
            }
          }
        } catch (_) {}
      }
      _hasFlushedAfterEnd = true;
    }
    _pauseDwellClock();
    _playbackState = "stopped";
    _positionMs = 0;
    positionNotifier.value = 0;
    saveQueueState();
    AndroidMediaSessionService().stopService();
    DiscordRpcService().clearActivity();
    notifyListeners();
  }

  void seek(int targetMs) {
    final clamped = _durationMs > 0 ? targetMs.clamp(0, _durationMs) : targetMs.clamp(0, 86400000);
    if (RustService.isRustReady) {
      try { seekTrack(positionMs: BigInt.from(clamped)); } catch (_) {}
    }
    _positionMs = clamped;
    _lastUserSeekTargetMs = clamped;
    positionNotifier.value = clamped;
    userSeekNotifier.value++;
    AndroidMediaSessionService().updatePlaybackState(
      isPlaying: isPlaying,
      positionMs: clamped,
      durationMs: _durationMs > 0 ? _durationMs : _currentTrack?.durationMs,
      force: true,
    );
    _syncDiscordActivity(_currentTrack, isPlaying: isPlaying, positionMs: clamped);
    if (_currentTrack != null) {
      ListenTogetherService().broadcastPlayback(
        track: _currentTrack!,
        positionMs: clamped,
        isPlaying: isPlaying,
      );
    }
    notifyListeners();
  }

  void seekTo(int targetMs) => seek(targetMs);

  void _syncDiscordActivity(Track? track, {required bool isPlaying, required int positionMs}) {
    final lt = ListenTogetherService();
    DiscordRpcService().updateActivity(
      track,
      isPlaying: isPlaying,
      positionMs: positionMs,
      listenTogetherRoomCode: lt.isSessionActive ? lt.roomCode : null,
      listenTogetherPeerCount: lt.isSessionActive ? (lt.roomState?.peers.length ?? 1) : null,
    );
  }

  void setVolume(double val) {
    _volume = val.clamp(0.0, 1.0);
    if (RustService.isRustReady) {
      try {
        setAudioVolume(volume: _volume);
        _currentSignalPath = getSignalPathInfo();
      } catch (_) {}
    }
    notifyListeners();
  }

  void updateEqGains(List<double> gains) {
    if (RustService.isRustReady) {
      try {
        setEqGains(gains: gains);
        _currentSignalPath = getSignalPathInfo();
        notifyListeners();
      } catch (_) {}
    }
  }

  void updateLoudnessNormalization({required bool enabled, double targetLufs = -14.0}) {
    if (RustService.isRustReady) {
      try {
        setLoudnessNormalization(enabled: enabled, targetLufs: targetLufs);
        _currentSignalPath = getSignalPathInfo();
        notifyListeners();
      } catch (_) {}
    }
  }

  Future<bool> _isTrackPreviouslySkipped(String trackId) async {
    if (!AiAssistantService.instance.autoSkipPreviouslySkipped) return false;
    try {
      final events = await (db.select(db.listeningEvents)
            ..where((tbl) => tbl.trackId.equals(trackId) & tbl.eventType.equals('skip'))
            ..limit(1))
          .get();
      return events.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> next() async {
    if (_queue.isNotEmpty && _queueIndex < _queue.length - 1) {
      _queueIndex++;
      if (AiAssistantService.instance.autoSkipPreviouslySkipped) {
        if (await _isTrackPreviouslySkipped(_queue[_queueIndex].id) && _queueIndex < _queue.length - 1) {
          _queueIndex++;
        }
      }
      playTrackItem(_queue[_queueIndex]);
      final remaining = _queue.length - 1 - _queueIndex;
      if (remaining <= 4 && AppSettings().autoplay && _repeatMode == RepeatMode.off) {
        unawaited(extendQueueWithAutoplay());
      }
    } else if (_repeatMode == RepeatMode.all && _queue.isNotEmpty) {
      // Loop back to beginning of the playlist/queue
      jumpToQueueIndex(0);
    } else if (_repeatMode == RepeatMode.one && _currentTrack != null) {
      // Loop the single track
      playTrackItem(_currentTrack!);
    } else if (AppSettings().autoplay && _repeatMode == RepeatMode.off) {
      final extended = await extendQueueWithAutoplay();
      if (extended && _queueIndex < _queue.length - 1) {
        _queueIndex++;
        playTrackItem(_queue[_queueIndex]);
      } else {
        stop();
      }
    } else {
      stop();
    }
  }

  void previous() {
    if (_positionMs > 3000) {
      seekTo(0);
      return;
    }
    if (_queue.isNotEmpty && _queueIndex > 0) {
      _queueIndex--;
      playTrackItem(_queue[_queueIndex]);
    } else if (_repeatMode == RepeatMode.all && _queue.isNotEmpty) {
      jumpToQueueIndex(_queue.length - 1);
    } else if (_queue.isNotEmpty) {
      seekTo(0);
    }
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (_queue.isNotEmpty && index >= 0 && index < _queue.length) {
      _queueIndex = index;
      await playTrackItem(_queue[_queueIndex]);
      final remaining = _queue.length - 1 - _queueIndex;
      if (remaining <= 4 && AppSettings().autoplay && _repeatMode == RepeatMode.off) {
        unawaited(extendQueueWithAutoplay());
      }
    }
  }

  Future<void> playQueue(List<Track> tracks, {int startIndex = 0, PlaybackContext? context}) async {
    if (tracks.isEmpty) return;
    if (context != null) {
      _playbackContext = context;
    }
    _queue.clear();
    _queue.addAll(tracks);
    _userQueuedTrackIds.clear();
    _autoplayTrackIds.clear();
    _queueIndex = startIndex.clamp(0, _queue.length - 1);
    await playTrackItem(_queue[_queueIndex], context: _playbackContext);
    final remaining = _queue.length - 1 - _queueIndex;
    if (remaining <= 4 && AppSettings().autoplay && _repeatMode == RepeatMode.off) {
      unawaited(extendQueueWithAutoplay());
    }
  }

  Future<bool>? _activeAutoplayFuture;

  Future<bool> extendQueueWithAutoplay() async {
    if (!AppSettings().autoplay || _repeatMode != RepeatMode.off) return false;
    if (_activeAutoplayFuture != null) {
      return await _activeAutoplayFuture!;
    }
    final fut = _doExtendQueueWithAutoplay();
    _activeAutoplayFuture = fut;
    try {
      return await fut;
    } finally {
      _activeAutoplayFuture = null;
    }
  }

  Future<bool> _doExtendQueueWithAutoplay() async {
    _isFetchingAutoplay = true;
    notifyListeners();

    try {
      final seedTrack = _queue.isNotEmpty ? _queue.last : _currentTrack;
      if (seedTrack == null) {
        _isFetchingAutoplay = false;
        notifyListeners();
        return false;
      }

      _safeLogPlayback(
        "AUTOPLAY_FETCH_START",
        "seed_id=${seedTrack.id}, seed_title='${seedTrack.title}', current_queue_len=${_queue.length}, current_index=$_queueIndex",
      );

      List<Track> candidates = [];
      try {
        candidates = await repository.resolveRelated(seedTrack);
      } catch (e) {
        _safeLogPlayback("AUTOPLAY_FETCH_ERROR", "seed_id=${seedTrack.id}, error='$e'");
      }

      if (candidates.isEmpty && _currentTrack != null && _currentTrack!.id != seedTrack.id) {
        try {
          candidates = await repository.resolveRelated(_currentTrack!);
        } catch (_) {}
      }

      if (candidates.isEmpty) {
        try {
          final taste = await getTasteProfile();
          final recs = await candidatePool.retrieveAndFilter(
            tasteProfile: taste,
            seedTrack: seedTrack,
            maxCandidates: 25,
          );
          candidates = recs.map((c) => c.track).toList();
        } catch (_) {}
      }

      final rawCount = candidates.length;
      final recentEvents = await database.getRecentListeningEvents(limit: 50);
      final recentIds = recentEvents.map((e) => e.trackId).toSet();
      final existingQueueIds = _queue.map((t) => t.id).toSet();
      final disliked = await database.getAllDislikedItems();
      final dislikedIds = disliked.where((d) => d.itemType == 'track').map((d) => d.targetId).toSet();
      final dislikedArtists = disliked
          .where((d) => d.itemType == 'artist')
          .map((d) => d.targetId.toLowerCase().trim())
          .toSet();

      int durFiltered = 0;
      int dupFiltered = 0;
      int dislikedFiltered = 0;
      int recentFiltered = 0;
      int emptyArtistFiltered = 0;

      final validTracks = <Track>[];
      for (final c in candidates) {
        if (existingQueueIds.contains(c.id)) {
          dupFiltered++;
          continue;
        }
        if (dislikedIds.contains(c.id) || dislikedArtists.contains(c.artistName.toLowerCase().trim())) {
          dislikedFiltered++;
          continue;
        }
        if (PlaybackContext.isSeparator(c.title)) continue;
        if (c.title.trim().isEmpty || c.artistName.trim().isEmpty) {
          emptyArtistFiltered++;
          continue;
        }
        // Duration filter: Real songs (60s to 12min)
        if (c.durationMs > 0 && (c.durationMs < 60000 || c.durationMs > 720000)) {
          durFiltered++;
          continue;
        }
        if (recentIds.contains(c.id)) {
          recentFiltered++;
          continue;
        }

        validTracks.add(c);
        if (validTracks.length >= 15) break;
      }

      // If aggressive recent-history filtering depleted candidates, fall back to allow non-queue non-disliked tracks
      if (validTracks.length < 5) {
        for (final c in candidates) {
          if (existingQueueIds.contains(c.id)) continue;
          if (validTracks.any((v) => v.id == c.id)) continue;
          if (dislikedIds.contains(c.id) || dislikedArtists.contains(c.artistName.toLowerCase().trim())) continue;
          if (c.title.trim().isEmpty || c.artistName.trim().isEmpty) continue;
          if (c.durationMs > 0 && (c.durationMs < 60000 || c.durationMs > 720000)) continue;

          validTracks.add(c);
          if (validTracks.length >= 15) break;
        }
      }

      _safeLogPlayback(
        "AUTOPLAY_FILTER_RESULT",
        "raw=$rawCount, dur_removed=$durFiltered, dup_removed=$dupFiltered, disliked_removed=$dislikedFiltered, recent_removed=$recentFiltered, empty_artist_removed=$emptyArtistFiltered, added=${validTracks.length}",
      );

      if (validTracks.isNotEmpty && _repeatMode == RepeatMode.off) {
        for (final t in validTracks) {
          _queue.add(t);
          _autoplayTrackIds.add(t.id);
        }
        saveQueueState();
        _isFetchingAutoplay = false;
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('[Autoplay] Error extending queue: $e');
    } finally {
      _isFetchingAutoplay = false;
      notifyListeners();
    }
    return false;
  }

  void addToQueue(Track track) {
    final existingIdx = _queue.indexWhere((t) => t.id == track.id);
    if (existingIdx != -1) {
      return;
    }
    // Add above autoplay suggestions: find first autoplay track after _queueIndex
    int insertIdx = _queue.length;
    for (int i = _queueIndex + 1; i < _queue.length; i++) {
      if (_autoplayTrackIds.contains(_queue[i].id)) {
        insertIdx = i;
        break;
      }
    }
    _queue.insert(insertIdx, track);
    _userQueuedTrackIds.add(track.id);
    _autoplayTrackIds.remove(track.id);
    saveQueueState();
    if (ListenTogetherService().isSessionActive && ListenTogetherService().canControlPlayback) {
      ListenTogetherService().broadcastQueue(_queue);
    }
    notifyListeners();
  }

  void playNext(Track track) {
    if (_queue.isEmpty) {
      playTrackItem(track);
      return;
    }
    if (_queueIndex < 0) {
      final existingIdx = _queue.indexWhere((t) => t.id == track.id);
      if (existingIdx != -1) {
        _queue.removeAt(existingIdx);
      }
      _queue.insert(0, track);
      _userQueuedTrackIds.add(track.id);
      _autoplayTrackIds.remove(track.id);
      saveQueueState();
      notifyListeners();
      return;
    }
    final existingIdx = _queue.indexWhere((t) => t.id == track.id);
    if (existingIdx != -1) {
      _queue.removeAt(existingIdx);
      if (existingIdx < _queueIndex) {
        _queueIndex--;
      }
    }
    final insertIdx = (_queueIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertIdx, track);
    _userQueuedTrackIds.add(track.id);
    _autoplayTrackIds.remove(track.id);
    saveQueueState();
    if (ListenTogetherService().isSessionActive && ListenTogetherService().canControlPlayback) {
      ListenTogetherService().broadcastQueue(_queue);
    }
    notifyListeners();
  }

  void prefetchNextTrackStream() {
    PredictiveCacheService.instance.onTrackChanged(
      currentTrack: _currentTrack,
      queue: _queue,
      currentIndex: _queueIndex,
      streamUrlResolver: (nextTrack) async {
        final streamQuality = NetworkTypeService().isWifiOrBroadband
            ? AppSettings().wiFiQuality
            : AppSettings().cellularQuality;
        final res = await repository.resolveStream(nextTrack, streamQuality);
        return res.url;
      },
    );

    if (_queueIndex >= 0 && _queueIndex + 1 < _queue.length) {
      final streamQuality = NetworkTypeService().isWifiOrBroadband
          ? AppSettings().wiFiQuality
          : AppSettings().cellularQuality;
      // Prefetch next 2 queued tracks into UnifiedMusicRepository LRU cache for near-instant skips
      final endIdx = math.min(_queue.length, _queueIndex + 3);
      for (int i = _queueIndex + 1; i < endIdx; i++) {
        final nextTrack = _queue[i];
        unawaited(repository.resolveStream(nextTrack, streamQuality).catchError((_) {
          return const AudioStreamSource(
            url: '',
            isLocalFile: false,
            codec: 'opus',
            bitrateKbps: 0,
            sampleRate: 48000,
            bitDepth: 16,
            isLossless: false,
          );
        }));
      }
    }
  }

  void saveQueueState({bool flushImmediately = true}) {
    if (_queue.isEmpty && _currentTrack == null) return;
    try {
      final state = {
        'queueIndex': _queueIndex,
        'positionMs': _positionMs,
        'playbackContext': {
          'title': _playbackContext.title,
          'type': _playbackContext.type.name,
        },
        'userQueuedTrackIds': _userQueuedTrackIds.toList(),
        'autoplayTrackIds': _autoplayTrackIds.toList(),
        'autoplaySeeds': _autoplaySeeds,
        'isShuffle': _isShuffle,
        'shuffleSeed': _shuffleSeed,
        'unshuffledQueue': _unshuffledQueue.map((t) => t.toJson()).toList(),
        'repeatMode': _repeatMode.name,
        'volume': _volume,
        'speed': _speed,
        'queue': _queue.map((t) => t.toJson()).toList(),
        'currentTrack': _currentTrack?.toJson(),
      };

      if (flushImmediately) {
        QueuePersistenceManager.instance.flushImmediatelySync(state);
      } else {
        QueuePersistenceManager.instance.scheduleDebouncedSave(state);
      }
      WhereDidIHearThisService.recordQueueSnapshot(
        contextTitle: _playbackContext.title,
        tracks: _queue,
      );
    } catch (_) {}
  }

  Future<void> restoreQueueStateIfEnabled() async {
    StartupTracker().startStep('session_restore');
    if (!AppSettings().resumeOnLaunch) {
      StartupTracker().endStep('session_restore');
      return;
    }
    if (_currentTrack != null || _queue.isNotEmpty) {
      StartupTracker().endStep('session_restore');
      return;
    }
    final state = await QueuePersistenceManager.instance.loadState();
    if (state.isEmpty || _currentTrack != null || _queue.isNotEmpty) {
      StartupTracker().endStep('session_restore');
      return;
    }

    try {
      if (state['queue'] is List) {
        final list = (state['queue'] as List)
            .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        _queue.clear();
        _queue.addAll(list);
      }
      if (state['userQueuedTrackIds'] is List) {
        _userQueuedTrackIds = (state['userQueuedTrackIds'] as List).cast<String>().toSet();
      }
      if (state['autoplayTrackIds'] is List) {
        _autoplayTrackIds = (state['autoplayTrackIds'] as List).cast<String>().toSet();
      }
      if (state['autoplaySeeds'] is List) {
        _autoplaySeeds = (state['autoplaySeeds'] as List).cast<String>().toList();
      }
      if (state['isShuffle'] is bool) {
        _isShuffle = state['isShuffle'] as bool;
      }
      if (state['shuffleSeed'] is int) {
        _shuffleSeed = state['shuffleSeed'] as int;
      }
      if (state['unshuffledQueue'] is List) {
        _unshuffledQueue = (state['unshuffledQueue'] as List)
            .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      }
      if (state['repeatMode'] is String) {
        final modeName = state['repeatMode'] as String;
        _repeatMode = RepeatMode.values.firstWhere(
          (m) => m.name == modeName,
          orElse: () => RepeatMode.off,
        );
        _isRepeat = _repeatMode != RepeatMode.off;
      }
      if (state['volume'] is num) {
        _volume = (state['volume'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (state['speed'] is num) {
        _speed = (state['speed'] as num).toDouble().clamp(0.25, 3.0);
      }
      if (state['playbackContext'] is Map) {
        final ctx = state['playbackContext'] as Map;
        final typeStr = ctx['type'] as String? ?? 'search';
        final typeEnum = PlaybackContextType.values.firstWhere(
          (e) => e.name == typeStr,
          orElse: () => PlaybackContextType.search,
        );
        _playbackContext = PlaybackContext(
          title: ctx['title'] as String? ?? '',
          type: typeEnum,
        );
      }
      final savedIdx = state['queueIndex'] as int? ?? 0;
      if (_queue.isNotEmpty) {
        _queueIndex = savedIdx.clamp(0, _queue.length - 1);
        _currentTrack = _queue[_queueIndex];
      } else if (state['currentTrack'] != null) {
        final track = Track.fromJson(Map<String, dynamic>.from(state['currentTrack'] as Map));
        _currentTrack = track;
        _queue.add(track);
        _queueIndex = 0;
      }
      _positionMs = state['positionMs'] as int? ?? 0;
      positionNotifier.value = _positionMs;
      _playbackState = "paused";
      notifyListeners();

      // On launch restore it exactly, paused by default.
      // If user enabled "Resume playing on launch", begin playback from saved position.
      if (AppSettings().resumePlayingOnLaunch && _currentTrack != null) {
        final targetPos = _positionMs;
        await playTrackItem(_currentTrack!, initialPositionMs: targetPos);
      }
    } catch (_) {}
    StartupTracker().endStep('session_restore');
  }

  void removeFromQueue(int index) {
    if (index >= 0 && index < _queue.length) {
      final removed = _queue.removeAt(index);
      _userQueuedTrackIds.remove(removed.id);
      _autoplayTrackIds.remove(removed.id);
      if (index < _queueIndex) {
        _queueIndex--;
      } else if (index == _queueIndex && _queue.isNotEmpty) {
        _queueIndex = _queueIndex.clamp(0, _queue.length - 1);
        playTrackItem(_queue[_queueIndex]);
      }
      saveQueueState();
      if (ListenTogetherService().isSessionActive && ListenTogetherService().canControlPlayback) {
        ListenTogetherService().broadcastQueue(_queue);
      }
      notifyListeners();
    }
  }

  void clearQueue() {
    if (_currentTrack != null) {
      _queue.removeWhere((t) => t.id != _currentTrack!.id);
      _queueIndex = 0;
    } else {
      _queue.clear();
      _queueIndex = -1;
    }
    _userQueuedTrackIds.clear();
    _autoplayTrackIds.clear();
    saveQueueState();
    if (ListenTogetherService().isSessionActive && ListenTogetherService().canControlPlayback) {
      ListenTogetherService().broadcastQueue(_queue);
    }
    notifyListeners();
  }

  void setQueueItems(List<Track> items) {
    _queue.clear();
    _queue.addAll(items);
    if (_currentTrack != null) {
      final idx = _queue.indexWhere((t) => t.id == _currentTrack!.id);
      if (idx >= 0) {
        _queueIndex = idx;
      }
    }
    saveQueueState();
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length || newIndex < 0 || newIndex > _queue.length) return;
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    if (_currentTrack != null) {
      _queueIndex = _queue.indexOf(_currentTrack!);
    }
    saveQueueState();
    if (ListenTogetherService().isSessionActive && ListenTogetherService().canControlPlayback) {
      ListenTogetherService().broadcastQueue(_queue);
    }
    notifyListeners();
  }

  bool isTrackLikedSync(String trackId) {
    return _likedTrackIds.contains(trackId);
  }

  Future<void> _loadInitialLikedTrackIds() async {
    try {
      final liked = await database.getAllLikedTracks();
      _likedTrackIds.clear();
      _likedTrackIds.addAll(liked.map((t) => t.trackId));
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> isTrackLiked(String trackId) async {
    if (_likedTrackIds.isNotEmpty) {
      return _likedTrackIds.contains(trackId);
    }
    return await database.isTrackLiked(trackId);
  }

  Future<void> toggleLikeTrack(Track track) async {
    final willBeLiked = !_likedTrackIds.contains(track.id);
    if (willBeLiked) {
      _likedTrackIds.add(track.id);
    } else {
      _likedTrackIds.remove(track.id);
    }
    historyRevisionNotifier.value++;
    notifyListeners();

    try {
      await database.toggleLikeTrack(
        LocalLikedTracksCompanion(
          trackId: Value(track.id),
          title: Value(track.title),
          artistName: Value(track.artistName),
          albumName: Value(track.albumName),
          durationMs: Value(track.durationMs),
          coverUrl: Value(track.coverUrl),
          sourceProviderId: Value(track.sourceProviderId),
          isLossless: Value(track.isLossless),
          localPath: Value(track.localPath),
        ),
      );
      final isLikedNow = await database.isTrackLiked(track.id);
      if (isLikedNow) {
        _likedTrackIds.add(track.id);
        if (AppSettings().smartDownloadsLikedSongs) {
          DownloadManager.instance.download(track);
        }
      } else {
        _likedTrackIds.remove(track.id);
      }
      if (track.sourceProviderId == 'youtube' && repository.youtubeProvider.isAuthenticated) {
        unawaited(repository.youtubeProvider.likeTrack(track.id, isLikedNow));
      }
    } catch (_) {}
    historyRevisionNotifier.value++;
    notifyListeners();
  }

  Future<int> createPlaylist({required String name, String? description}) async {
    final id = 'pl_${DateTime.now().millisecondsSinceEpoch}';
    await database.createPlaylist(
      id: id,
      name: name,
      description: description,
    );
    notifyListeners();
    return 1;
  }

  Future<TasteProfile> getTasteProfile() async {
    final topArtistsRaw = await database.getTopArtistsFromHistory(limit: 12);
    final disliked = await database.getAllDislikedItems();
    final seeds = await database.getAllTasteSeeds();
    final events = await database.getRecentListeningEvents(limit: 60);
    final likedTracks = await database.getAllLikedTracks();
    final followedArtists = await database.getAllFollowedArtists();

    final dislikedTracks = <String>{};
    final dislikedArtists = <String>{};
    for (final d in disliked) {
      if (d.itemType == 'track') {
        dislikedTracks.add(d.targetId);
      } else if (d.itemType == 'artist') {
        dislikedArtists.add(d.targetId.toLowerCase().trim());
      }
    }

    // Build recency + engagement weighted artist scores combining history, likes, and follows
    final weightedArtists = <String, double>{};
    final canonicalNames = <String, String>{};

    void addArtistWeight(String rawName, double delta) {
      final clean = rawName.trim();
      if (clean.isEmpty || clean.toLowerCase() == 'unknown artist') return;
      final key = clean.toLowerCase();
      if (dislikedArtists.contains(key)) return;
      canonicalNames.putIfAbsent(key, () => clean);
      weightedArtists[key] = (weightedArtists[key] ?? 0.0) + delta;
    }

    for (final entry in topArtistsRaw.entries) {
      addArtistWeight(entry.key, entry.value * 2.0);
    }

    final now = DateTime.now();
    for (final ev in events) {
      final ageDays = now.difference(ev.timestamp).inHours / 24.0;
      final decay = ageDays <= 7 ? 1.5 : (ageDays <= 21 ? 1.0 : 0.6);
      if (ev.eventType == 'complete') {
        addArtistWeight(ev.artistName, 3.0 * decay);
      } else if (ev.eventType == 'dwell' || (ev.eventType == 'start' && ev.dwellSeconds >= 10)) {
        addArtistWeight(ev.artistName, 1.5 * decay);
      } else if (ev.eventType == 'skip' && ev.dwellSeconds < 12) {
        addArtistWeight(ev.artistName, -1.2 * decay);
      }
    }

    for (int i = 0; i < likedTracks.length && i < 60; i++) {
      // Newer likes carry higher weight
      final recencyBonus = i < 15 ? 4.0 : 2.5;
      addArtistWeight(likedTracks[i].artistName, recencyBonus);
    }

    for (final f in followedArtists) {
      addArtistWeight(f.artistName, 5.0);
    }

    for (final s in seeds.where((s) => s.seedType == 'artist')) {
      addArtistWeight(s.seedValue, 4.0 * s.weight);
    }

    final sortedArtists = weightedArtists.entries
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final mergedTopArtists = <String, int>{
      for (final e in sortedArtists.take(15))
        canonicalNames[e.key]!: e.value.round().clamp(1, 9999),
    };

    final seedGenres = seeds.where((s) => s.seedType == 'genre').map((s) => s.seedValue).toList();

    return TasteProfile(
      topArtists: mergedTopArtists,
      dislikedTrackIds: dislikedTracks,
      dislikedArtists: dislikedArtists,
      seedGenres: seedGenres,
      totalEventsCount: events.isNotEmpty ? events.first.id : likedTracks.length,
    );
  }

  Future<void> dislikeTrack(Track track) async {
    await database.dislikeTrack(track.id, title: track.title);
    notifyListeners();
  }

  Future<void> dislikeArtist(String artistName) async {
    await database.dislikeArtist(artistName);
    notifyListeners();
  }

  Future<bool> isTrackDisliked(String trackId) async {
    return await database.isTrackDisliked(trackId);
  }

  Future<bool> isArtistDisliked(String artistName) async {
    return await database.isArtistDisliked(artistName);
  }

  Future<List<ScoredCandidate>> getRecommendedCandidates({
    Track? seedTrack,
    int limit = 15,
  }) async {
    final tasteProfile = await getTasteProfile();
    final history = await database.getRecentListeningEvents(limit: 60);

    // When no explicit seedTrack is given, pick a fresh seed from recent completions or likes
    // so RelatedCandidateGenerator actively discovers tracks adjacent to what the user plays.
    Track? effectiveSeed = seedTrack;
    if (effectiveSeed == null) {
      final liked = await database.getAllLikedTracks();
      final recentGood = history.where((e) => e.eventType == 'complete' || e.eventType == 'dwell').toList();
      final seedPool = <Track>[
        for (final e in recentGood.take(6))
          Track(
            id: e.trackId,
            title: e.title,
            artistName: e.artistName,
            albumName: e.albumName ?? '',
            coverUrl: e.coverUrl,
            durationMs: e.durationMs,
            sourceProviderId: e.sourceProviderId,
          ),
        for (final l in liked.take(6))
          Track(
            id: l.trackId,
            title: l.title,
            artistName: l.artistName,
            albumName: l.albumName,
            coverUrl: l.coverUrl,
            durationMs: l.durationMs,
            sourceProviderId: l.sourceProviderId,
            isLossless: l.isLossless,
          ),
      ];
      if (seedPool.isNotEmpty) {
        // Rotate across top seeds by day & hour bucket so picks refresh organically
        final bucket = DateTime.now().day * 3 + (DateTime.now().hour ~/ 4);
        effectiveSeed = seedPool[bucket % seedPool.length];
      }
    }

    final candidates = await candidatePool.retrieveAndFilter(
      tasteProfile: tasteProfile,
      seedTrack: effectiveSeed,
      maxCandidates: 50,
    );
    final ranked = ranker.rankCandidates(
      candidates: candidates,
      tasteProfile: tasteProfile,
      recentHistory: history,
      activeQueue: _queue,
      preferLossless: AppSettings().bitPerfectEnabled,
    );
    return diversifier.diversify(rankedCandidates: ranked, targetCount: limit);
  }

  Future<RecommendationShelf> generatePromptMix(
    String prompt, {
    int limit = 15,
    bool instrumentalOnly = false,
    String energyLevel = 'All',
    String era = 'All',
  }) async {
    final tasteProfile = await getTasteProfile();
    return await promptMixGenerator.generateMixForPrompt(
      prompt: prompt,
      tasteProfile: tasteProfile,
      limit: limit,
      instrumentalOnly: instrumentalOnly,
      energyLevel: energyLevel,
      era: era,
    );
  }

  /// Generates a curated personalized mix playlist for a single [PersonalizedMixSpec].
  Future<Playlist> generatePersonalizedMixPlaylist(
    PersonalizedMixSpec spec, {
    Set<String>? excludeTrackKeys,
  }) async {
    final tasteProfile = await getTasteProfile();
    final history = await database.getRecentListeningEvents(limit: 40);
    final likedRows = await database.getAllLikedTracks();
    final likedTracks = likedRows
        .take(10)
        .map((t) => Track(
              id: t.trackId,
              title: t.title,
              artistName: t.artistName,
              albumName: t.albumName,
              durationMs: t.durationMs,
              coverUrl: t.coverUrl,
              sourceProviderId: t.sourceProviderId,
              isLossless: t.isLossless,
              localPath: t.localPath,
            ))
        .toList();

    final shelf = await personalizedMixService.generateMix(
      spec: spec,
      tasteProfile: tasteProfile,
      recentHistory: history,
      likedTracks: likedTracks,
      excludeTrackKeys: excludeTrackKeys,
    );

    return shelf.toPlaylist(
      overrideId: spec.id,
      overrideTitle: spec.title,
      description: '${spec.description} • ${shelf.subtitle}',
      mixVibe: spec.vibe,
    );
  }

  /// Generates multiple distinct personalized AI mixes with cross-mix deduplication.
  Future<Map<String, Playlist>> generateDistinctPersonalizedPlaylists(
    List<PersonalizedMixSpec> specs,
  ) async {
    final tasteProfile = await getTasteProfile();
    final history = await database.getRecentListeningEvents(limit: 40);
    final likedRows = await database.getAllLikedTracks();
    final likedTracks = likedRows
        .take(10)
        .map((t) => Track(
              id: t.trackId,
              title: t.title,
              artistName: t.artistName,
              albumName: t.albumName,
              durationMs: t.durationMs,
              coverUrl: t.coverUrl,
              sourceProviderId: t.sourceProviderId,
              isLossless: t.isLossless,
              localPath: t.localPath,
            ))
        .toList();

    final shelves = await personalizedMixService.generateDistinctMixes(
      specs: specs,
      tasteProfile: tasteProfile,
      recentHistory: history,
      likedTracks: likedTracks,
    );

    return shelves.map((id, shelf) {
      final spec = specs.firstWhere((s) => s.id == id);
      return MapEntry(
        id,
        shelf.toPlaylist(
          overrideId: spec.id,
          overrideTitle: spec.title,
          description: '${spec.description} • ${shelf.subtitle}',
          mixVibe: spec.vibe,
        ),
      );
    });
  }

  Future<List<GenreItem>> getMoodsAndGenres() async {
    return await repository.getMoodsAndGenres();
  }

  Future<GenreCategoryDetails> getGenreCategoryPage(String params, {String? genreName}) async {
    return await repository.getGenreCategoryPage(params, genreName: genreName);
  }

  Future<List<String>> getActiveGenreSeeds() async {
    final seeds = await database.getAllTasteSeeds();
    return seeds.where((s) => s.seedType == 'genre').map((s) => s.seedValue).toList();
  }

  /// Starts an endless Smart Radio station seeded from [seedTrack].
  /// Plays [seedTrack] immediately so the button never stalls, then gathers related
  /// watch-playlist tracks + recommendation candidates + artist search fallback
  /// in parallel and appends them cleanly to the active radio queue.
  Future<List<Track>> startSmartRadio(
    Track seedTrack, {
    int limit = 25,
    String? radioTitle,
  }) async {
    final ctx = PlaybackContext(
      type: PlaybackContextType.radio,
      title: radioTitle ?? '${seedTrack.title} Radio',
    );

    // Fetch real related tracks & recommendations in parallel with hard timeouts
    final relatedFuture = repository
        .resolveRelated(seedTrack)
        .timeout(const Duration(seconds: 6), onTimeout: () => <Track>[])
        .catchError((_) => <Track>[]);
    final recFuture = getRecommendedCandidates(seedTrack: seedTrack, limit: limit)
        .timeout(const Duration(seconds: 6), onTimeout: () => <ScoredCandidate>[])
        .catchError((_) => <ScoredCandidate>[]);

    final results = await Future.wait<dynamic>([relatedFuture, recFuture]);
    final related = (results[0] as List<Track>);
    final recs = (results[1] as List<ScoredCandidate>).map((c) => c.track).toList();

    final merged = <Track>[seedTrack];
    final seen = <String>{seedTrack.id};
    final seenTitleArtist = <String>{
      '${seedTrack.title.toLowerCase().trim()}|${seedTrack.artistName.toLowerCase().trim()}',
    };

    void addUnique(Iterable<Track> batch) {
      for (final t in batch) {
        if (merged.length >= limit) break;
        final key = '${t.title.toLowerCase().trim()}|${t.artistName.toLowerCase().trim()}';
        if (t.id.isEmpty || seen.contains(t.id) || seenTitleArtist.contains(key)) continue;
        seen.add(t.id);
        seenTitleArtist.add(key);
        merged.add(t);
      }
    }

    addUnique(related);
    addUnique(recs);

    // Fallback search if online watch-playlist + recommendation pool returned too few tracks
    if (merged.length < 6 && seedTrack.artistName.trim().isNotEmpty) {
      try {
        final searchRes = await repository
            .unifiedSearch('${seedTrack.artistName} ${seedTrack.title} radio')
            .timeout(const Duration(seconds: 5));
        addUnique(searchRes.tracks);
      } catch (_) {}
    }

    await playQueue(merged, startIndex: 0, context: ctx);
    return merged;
  }

  /// Starts a multi-artist Artist Radio station seeded from [artist].
  /// Works even when [popularSongs] is empty by searching top tracks first, then
  /// interleaving artist hits, watch-playlist related tracks, and similar-artist songs.
  Future<List<Track>> startArtistRadio(
    Artist artist, {
    List<Track> popularSongs = const [],
    List<Artist> similarArtists = const [],
    int limit = 30,
  }) async {
    final ctx = PlaybackContext(
      type: PlaybackContextType.radio,
      title: '${artist.name} Radio',
    );

    final seeds = <Track>[...popularSongs];
    if (seeds.isEmpty && artist.name.trim().isNotEmpty) {
      try {
        final res = await repository
            .unifiedSearch('${artist.name} top songs')
            .timeout(const Duration(seconds: 6));
        seeds.addAll(res.tracks.take(10));
      } catch (_) {}
    }

    if (seeds.isEmpty) return const [];

    final primarySeed = seeds.first;

    // Gather related radio tracks + similar-artist tracks + taste recommendations in parallel
    final relatedFuture = repository
        .resolveRelated(primarySeed)
        .timeout(const Duration(seconds: 6), onTimeout: () => <Track>[])
        .catchError((_) => <Track>[]);
    final recFuture = getRecommendedCandidates(seedTrack: primarySeed, limit: limit)
        .timeout(const Duration(seconds: 6), onTimeout: () => <ScoredCandidate>[])
        .catchError((_) => <ScoredCandidate>[]);
    final similarArtistQueries = similarArtists.take(3).map((sa) async {
      try {
        final res = await repository
            .unifiedSearch('${sa.name} songs')
            .timeout(const Duration(seconds: 5));
        return res.tracks.take(4).toList();
      } catch (_) {
        return <Track>[];
      }
    }).toList();

    final related = await relatedFuture;
    final recs = (await recFuture).map((c) => c.track).toList();
    final similarBatches = similarArtistQueries.isNotEmpty
        ? await Future.wait(similarArtistQueries)
        : const <List<Track>>[];
    final similarTracks = similarBatches.expand((b) => b).toList();

    // Interleave artist's own top tracks with related & similar-artist tracks for true radio variety
    final queue = <Track>[];
    final seenIds = <String>{};
    final seenKeys = <String>{};

    bool tryAdd(Track t) {
      if (queue.length >= limit || t.id.isEmpty) return false;
      final key = '${t.title.toLowerCase().trim()}|${t.artistName.toLowerCase().trim()}';
      if (seenIds.contains(t.id) || seenKeys.contains(key)) return false;
      seenIds.add(t.id);
      seenKeys.add(key);
      queue.add(t);
      return true;
    }

    tryAdd(primarySeed);
    final externalPool = <Track>[...related, ...similarTracks, ...recs];
    int seedIdx = 1;
    int extIdx = 0;
    while (queue.length < limit && (seedIdx < seeds.length || extIdx < externalPool.length)) {
      // 2 related/similar tracks for every 1 track by the seed artist
      for (int k = 0; k < 2 && extIdx < externalPool.length; k++) {
        tryAdd(externalPool[extIdx++]);
      }
      if (seedIdx < seeds.length) {
        tryAdd(seeds[seedIdx++]);
      }
    }

    if (queue.length < 5 && artist.name.trim().isNotEmpty) {
      try {
        final fallback = await repository
            .unifiedSearch('${artist.name} mix')
            .timeout(const Duration(seconds: 5));
        for (final t in fallback.tracks) {
          tryAdd(t);
        }
      } catch (_) {}
    }

    await playQueue(queue, startIndex: 0, context: ctx);
    return queue;
  }

  Future<void> windDownQueue({int count = 3}) async {
    try {
      final shelf = await generatePromptMix('ambient calm lo-fi sleep meditation', limit: count);
      for (final t in shelf.tracks) {
        if (!_queue.any((q) => q.id == t.id)) {
          addToQueue(t);
        }
      }
    } catch (_) {}
  }

  Future<List<Track>> getSimilarSongs(Track track, {int limit = 10}) async {
    try {
      final candidates = await getRecommendedCandidates(seedTrack: track, limit: limit);
      return candidates.map((c) => c.track).toList();
    } catch (_) {
      return [];
    }
  }

  /// Fetches deduplicated real listening history from local SQLite,
  /// merged with YouTube Music online history when authenticated.
  Future<List<Track>> getPreviouslyListenedTracks({int limit = 20}) async {
    final localEvents = await database.getPreviouslyListenedEvents(limit: limit);
    final localTracks = localEvents.map((e) => Track(
      id: e.trackId,
      title: e.title,
      artistName: e.artistName,
      albumName: e.albumName ?? '',
      durationMs: e.durationMs,
      coverUrl: e.coverUrl,
      sourceProviderId: e.sourceProviderId,
    )).toList();

    List<Track> remoteTracks = [];
    if (RustService.isRustReady && YouTubeAuthService().isAuthenticated) {
      try {
        final ytItems = await ytmBrowseAlbumOrPlaylist(browseId: "FEmusic_history");
        remoteTracks = ytItems.map((item) => Track(
          id: item.id,
          title: item.title,
          artistName: item.artist,
          albumName: item.album,
          durationMs: item.durationMs.toInt(),
          coverUrl: item.thumbnailUrl,
          sourceProviderId: 'youtube',
        )).toList();
      } catch (_) {}
    }

    final seen = <String>{};
    final merged = <Track>[];
    for (final t in [...localTracks, ...remoteTracks]) {
      final key = '${t.title.toLowerCase().trim()}|${t.artistName.toLowerCase().trim()}';
      if (seen.add(key)) {
        merged.add(t);
        if (merged.length >= limit) break;
      }
    }
    return merged;
  }

  /// Removes all listening events for a specific trackId.
  Future<void> removeTrackFromHistory(String trackId) async {
    await database.removeTrackFromHistory(trackId);
    historyRevisionNotifier.value++;
    notifyListeners();
  }

  /// Clears all listening history from SQLite.
  Future<void> clearListeningHistory() async {
    await database.clearListeningHistory();
    historyRevisionNotifier.value++;
    notifyListeners();
  }

  /// Immediately flushes the currently playing track's listening event with true dwell seconds.
  /// Called on app close, backgrounding, lifecycle pause, and teardown.
  Future<void> flushCurrentTrackListeningEvent() async {
    if (_currentTrack == null || _hasLoggedCompletion || _hasFlushedAfterEnd) return;
    final track = _currentTrack!;
    final dwellSec = _peekActiveDwellSeconds(
      fallbackPositionMs: _positionMs,
      trackDurationMs: _durationMs > 0 ? _durationMs : track.durationMs,
    );
    _pauseDwellClock();
    _activePlayMs = 0;
    if (dwellSec < 2) return;

    final dur = _durationMs > 0 ? _durationMs : track.durationMs;
    final fraction = dur > 0 ? (_positionMs / dur).clamp(0.0, 1.0) : 0.0;
    final eventType = (fraction >= 0.85 || (dur == 0 && dwellSec >= 60))
        ? 'complete'
        : (dwellSec >= 15 ? 'dwell' : 'skip');

    try {
      await database.logListeningEvent(
        trackId: track.id,
        title: track.title,
        artistName: track.artistName,
        albumName: track.albumName,
        coverUrl: track.coverUrl,
        durationMs: dur,
        sourceProviderId: track.sourceProviderId,
        eventType: eventType,
        playbackFraction: fraction,
        dwellSeconds: dwellSec,
      );
      if (eventType == 'complete') {
        _hasLoggedCompletion = true;
      }
      if (!_isDisposed) {
        historyRevisionNotifier.value++;
      }
    } catch (e) {
      debugPrint('[PlayerController] Error flushing current track event: $e');
    }
  }

  bool _isDisposed = false;

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    final flushFuture = Platform.environment.containsKey('FLUTTER_TEST')
        ? Future<void>.value()
        : flushCurrentTrackListeningEvent().catchError((_) {});
    saveQueueState(flushImmediately: true);
    AppSettings().saveToFileSync();
    QueuePersistenceManager.instance.cancelPendingSave();
    _pollTimer?.cancel();
    _pollTimer = null;
    _automixFadeInTimer?.cancel();
    _automixFadeInTimer = null;
    try {
      stop();
    } catch (_) {}
    DownloadManager.instance.pauseAllForAppClose();
    sleepTimer.dispose();
    positionNotifier.dispose();
    historyRevisionNotifier.dispose();
    playbackMessageNotifier.dispose();
    focusSearchRequestNotifier.dispose();
    toggleLyricsPanelRequestNotifier.dispose();
    openMusicVideoNotifier.dispose();
    userSeekNotifier.dispose();
    flushFuture.whenComplete(() {
      try {
        database.checkpoint();
      } catch (_) {}
      if (_ownsDatabase) {
        try {
          database.close();
        } catch (_) {}
      }
    });
    super.dispose();
  }
}
