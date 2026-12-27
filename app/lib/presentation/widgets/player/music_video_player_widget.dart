import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../../core/services/fvp_registrar.dart';
import '../../../core/services/rust_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/video/video_stream_resolver.dart';
import '../../../src/rust/api/player.dart' as rust_player;
import '../../controllers/player_controller.dart';
import '../../tv/tv_focus_widgets.dart';

/// Deterministic master-clock drift correction decision for [MusicVideoPlayerWidget].
class VideoSyncAction {
  final int? seekToMs;
  final double? playbackSpeed;

  const VideoSyncAction({this.seekToMs, this.playbackSpeed});
}

/// Synchronized official music video canvas driven strictly by [PlayerController]
/// as the audio master clock (Priority 0: audio quality and continuity are untouched).
class MusicVideoPlayerWidget extends StatefulWidget {
  final String videoId;
  final String title;
  final String artist;
  final int trackDurationMs;
  final PlayerController controller;
  final BorderRadius? borderRadius;
  final bool isFullscreen;
  final bool isLandscapeLocked;
  final bool isTvMode;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onToggleLandscape;
  final VoidCallback? onBackToSong;
  final ValueChanged<bool>? onVideoPlayingChanged;

  const MusicVideoPlayerWidget({
    super.key,
    required this.videoId,
    required this.title,
    required this.artist,
    this.trackDurationMs = 0,
    required this.controller,
    this.borderRadius,
    this.isFullscreen = false,
    this.isLandscapeLocked = false,
    this.isTvMode = false,
    this.onToggleFullscreen,
    this.onToggleLandscape,
    this.onBackToSong,
    this.onVideoPlayingChanged,
  });

  @override
  State<MusicVideoPlayerWidget> createState() => MusicVideoPlayerWidgetState();
}

class MusicVideoPlayerWidgetState extends State<MusicVideoPlayerWidget>
    with WidgetsBindingObserver {
  static const bool isVideoFeatureAvailable = true;
  static const List<String> qualityOptions = [
    'Auto',
    '2160p',
    '1440p',
    '1080p',
    '720p',
    '480p',
    '360p',
    'Data Saver',
  ];

  static String qualityOptionDisplayLabel(String quality, {bool isTv = false}) {
    switch (AppSettings.normalizeMusicVideoQuality(quality)) {
      case '2160p':
        return '4K (2160p)';
      case '1440p':
        return '2K (1440p)';
      case '1080p':
        return '1080p (Full HD)';
      case '720p':
        return '720p (HD)';
      case '480p':
        return '480p';
      case '360p':
        return '360p';
      case 'Data Saver':
        return 'Data Saver';
      case 'Auto':
      default:
        return isTv ? 'Auto (Up to 4K)' : 'Auto';
    }
  }

  static int? _deviceMaxSupportedHeight;

  VideoPlayerController? _videoController;
  ResolvedVideoStream? _resolvedStream;
  VideoAlignmentInfo _activeAlignment = const VideoAlignmentInfo();
  List<ResolvedVideoStream> _activeCandidates = const [];
  int _activeCandidateIndex = 0;
  bool _isLoading = true;
  String? _unavailableMessage;
  bool _showOverlay = true;
  bool _showSyncControls = false;
  bool _fillWidescreen = false;
  bool _hasActiveVideo = false;
  bool _isAppForeground = true;
  bool _batterySaverOverride = false;
  bool _isSyncing = false;
  bool _isRecoveringVideo = false;
  bool _isComputingAcousticAlignment = false;
  bool _suppressNextUserSeekSignal = false;
  int _loadEpoch = 0;
  int _recoveryAttempts = 0;
  double _currentSpeed = 1.0;
  bool? _lastReportedVideoPlaying;
  bool? _lastObservedAudioPlaying;
  bool _lastHasSyncedLyrics = false;
  String _lastLyricsPosition = AppSettings().musicVideoLyricsPosition;
  DateTime _lastAutoSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _bufferingSince;
  int _lastObservedVideoPosMs = -1;
  DateTime? _lastVideoProgressAt;
  DateTime? _healthyPlaybackSince;
  DateTime _lastSyncLogAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _softKickAttemptedForCurrentStall = false;
  int _consecutiveDriftCount = 0;
  int _lastDriftSign = 0;
  double? _scrubProgress;
  Timer? _hideOverlayTimer;
  Timer? _syncTimer;

  bool get hasActiveVideo =>
      _hasActiveVideo && _videoController?.value.isInitialized == true;
  bool get isVideoPlaying => _videoController?.value.isPlaying == true;
  int get currentPositionMs => widget.controller.positionMs;
  String? get activeQualityBadge => _resolvedStream?.qualityLabel;
  bool get _isAudioActivelyPlaying => widget.controller.playbackState == 'playing';

  void _reportVideoPlaying(bool playing) {
    if (_lastReportedVideoPlaying == playing) return;
    _lastReportedVideoPlaying = playing;
    widget.onVideoPlayingChanged?.call(playing);
  }

  /// Computes deterministic seek/speed correction so muted video tracks the Rust audio clock.
  @visibleForTesting
  static VideoSyncAction computeSyncAction({
    required int audioPosMs,
    required int videoPosMs,
    required int avSyncOffsetMs,
    required int videoDurationMs,
    int seekThresholdMs = 350,
    int speedThresholdMs = 120,
    int lockedThresholdMs = 60,
    double speedDelta = 0.04,
  }) {
    final maxDur = videoDurationMs > 0 ? videoDurationMs : 86400000;
    final targetMs = (audioPosMs + avSyncOffsetMs).clamp(0, maxDur);
    final driftMs = videoPosMs - targetMs;
    final absDrift = driftMs.abs();

    if (absDrift > seekThresholdMs) {
      return VideoSyncAction(seekToMs: targetMs, playbackSpeed: 1.0);
    }
    if (absDrift > speedThresholdMs) {
      return VideoSyncAction(
        seekToMs: null,
        playbackSpeed: driftMs > 0 ? (1.0 - speedDelta) : (1.0 + speedDelta),
      );
    }
    if (absDrift <= lockedThresholdMs) {
      return const VideoSyncAction(seekToMs: null, playbackSpeed: 1.0);
    }
    return const VideoSyncAction();
  }

  /// Evaluates whether the video decoder has stalled, errored, or hung buffering
  /// while the Rust audio clock is actively playing.
  @visibleForTesting
  static String? evaluateStallReason({
    required bool audioPlaying,
    required bool hasError,
    required bool isBuffering,
    required int bufferingDurationMs,
    required int frozenDurationMs,
    required int videoPosMs,
    required int videoDurationMs,
    int bufferingTimeoutMs = 12000,
    int freezeTimeoutMs = 9500,
  }) {
    if (hasError) return 'player_error';
    if (!audioPlaying) return null;
    if (videoDurationMs > 0 && videoPosMs >= videoDurationMs - 1500) {
      return null;
    }
    if (isBuffering && bufferingDurationMs >= bufferingTimeoutMs) {
      return 'buffering_timeout';
    }
    if (!isBuffering && frozenDurationMs >= freezeTimeoutMs) {
      return 'frame_freeze';
    }
    return null;
  }

  /// Controls always drive the audio master clock; video follows automatically.
  Future<void> togglePlayPause() async {
    widget.controller.togglePlayPause();
    await _syncVideoToAudioClock(forcePlayPause: true);
  }

  Future<void> seekToMs(int ms) async {
    final durMs = widget.controller.durationMs;
    final clamped = durMs > 0 ? ms.clamp(0, durMs) : ms.clamp(0, 36000000);
    _suppressNextUserSeekSignal = true;
    widget.controller.seek(clamped);
    await _syncVideoToAudioClock(forceSeekMs: clamped);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastObservedAudioPlaying = _isAudioActivelyPlaying;
    widget.controller.addListener(_onAudioControllerChanged);
    widget.controller.userSeekNotifier.addListener(_onAudioUserSeek);
    AppSettings().addListener(_onSettingsChanged);
    _loadVideoStream();
  }

  @override
  void didUpdateWidget(MusicVideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onAudioControllerChanged);
      oldWidget.controller.userSeekNotifier.removeListener(_onAudioUserSeek);
      widget.controller.addListener(_onAudioControllerChanged);
      widget.controller.userSeekNotifier.addListener(_onAudioUserSeek);
      _lastObservedAudioPlaying = _isAudioActivelyPlaying;
    }
    if (oldWidget.videoId != widget.videoId ||
        oldWidget.title != widget.title) {
      _batterySaverOverride = false;
      _recoveryAttempts = 0;
      _activeCandidates = const [];
      _activeCandidateIndex = 0;
      _disposeCurrentPlayer();
      _loadVideoStream();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onAudioControllerChanged);
    widget.controller.userSeekNotifier.removeListener(_onAudioUserSeek);
    AppSettings().removeListener(_onSettingsChanged);
    _hideOverlayTimer?.cancel();
    _syncTimer?.cancel();
    _disposeCurrentPlayer();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextForeground = state == AppLifecycleState.resumed;
    if (nextForeground == _isAppForeground) return;
    _isAppForeground = nextForeground;

    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;

    if (!_isAppForeground) {
      // Pause video decoder when hidden/backgrounded/screen-off while Rust audio continues!
      if (vc.value.isPlaying) {
        unawaited(vc.pause());
        _reportVideoPlaying(false);
      }
    } else {
      unawaited(_syncVideoToAudioClock(
        forcePlayPause: true,
        forceSeekMs: widget.controller.positionMs,
      ));
    }
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (AppSettings().batterySaverMode && !_batterySaverOverride) {
      _disposeCurrentPlayer();
      setState(() {
        _isLoading = false;
        _hasActiveVideo = false;
      });
      return;
    }
    final nextPos = AppSettings().musicVideoLyricsPosition;
    if (nextPos != _lastLyricsPosition) {
      _lastLyricsPosition = nextPos;
      setState(() {});
    }
  }

  void _onAudioControllerChanged() {
    if (!mounted) return;
    final playing = _isAudioActivelyPlaying;
    if (playing != _lastObservedAudioPlaying) {
      _lastObservedAudioPlaying = playing;
      if (playing) {
        _lastVideoProgressAt = DateTime.now();
        _bufferingSince = null;
        _softKickAttemptedForCurrentStall = false;
      }
      unawaited(_syncVideoToAudioClock(forcePlayPause: true));
    }
    final lyrics = widget.controller.lyricsData;
    final hasSynced =
        lyrics != null && lyrics.isSynced && lyrics.lines.isNotEmpty;
    if (hasSynced != _lastHasSyncedLyrics) {
      _lastHasSyncedLyrics = hasSynced;
      setState(() {});
    }
  }

  /// Responds ONLY to explicit user/system seeks from [PlayerController.seek],
  /// eliminating false hard-seeks caused by brief UI hiccups or audio rebuffers.
  void _onAudioUserSeek() {
    if (!mounted || !_hasActiveVideo) return;
    if (_suppressNextUserSeekSignal) {
      _suppressNextUserSeekSignal = false;
      return;
    }
    final targetMs = widget.controller.lastUserSeekTargetMs;
    unawaited(_syncVideoToAudioClock(forceSeekMs: targetMs));
  }

  void _onVideoControllerValueChanged() {
    if (!mounted) return;
    final vc = _videoController;
    if (vc == null) return;
    if (vc.value.hasError && !_isRecoveringVideo) {
      debugPrint('[MusicVideo] Native player error: ${vc.value.errorDescription}');
      unawaited(_recoverVideoStream(reason: 'player_error'));
    }
  }

  void _disposeCurrentPlayer() {
    _syncTimer?.cancel();
    _syncTimer = null;
    final vc = _videoController;
    _videoController = null;
    _hasActiveVideo = false;
    _currentSpeed = 1.0;
    _consecutiveDriftCount = 0;
    _lastDriftSign = 0;
    _bufferingSince = null;
    _lastObservedVideoPosMs = -1;
    _lastVideoProgressAt = null;
    _healthyPlaybackSince = null;
    _softKickAttemptedForCurrentStall = false;
    _scrubProgress = null;
    _reportVideoPlaying(false);
    if (vc != null) {
      vc.removeListener(_onVideoControllerValueChanged);
      unawaited(vc.pause());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(vc.dispose().timeout(const Duration(seconds: 2), onTimeout: () {}));
      });
    }
  }

  Future<void> _syncVideoToAudioClock({
    bool forcePlayPause = false,
    int? forceSeekMs,
  }) async {
    if (_isSyncing || _isRecoveringVideo || !mounted) return;
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.hasError) {
      unawaited(_recoverVideoStream(reason: 'player_error'));
      return;
    }
    if (!_isAppForeground ||
        (AppSettings().batterySaverMode && !_batterySaverOverride)) {
      if (vc.value.isPlaying) {
        await vc.pause();
        _reportVideoPlaying(false);
      }
      return;
    }

    _isSyncing = true;
    try {
      final now = DateTime.now();
      final audioPlaying = _isAudioActivelyPlaying;
      final vidPlaying = vc.value.isPlaying;
      if (audioPlaying && !vidPlaying) {
        await vc.play();
        _reportVideoPlaying(true);
      } else if (!audioPlaying && vidPlaying) {
        await vc.pause();
        _reportVideoPlaying(false);
      } else if (forcePlayPause) {
        _reportVideoPlaying(vidPlaying);
      }

      final videoDurMs = vc.value.duration.inMilliseconds;
      final userOffsetMs = AppSettings().videoAvSyncOffsetMs;

      // Explicit seek (user scrub, skip ±10s, resume from background, or explicit audio seek)
      if (forceSeekMs != null) {
        final targetMs = _activeAlignment.mapAudioToVideoMs(
          forceSeekMs,
          userOffsetMs: userOffsetMs,
          maxVideoDurationMs: videoDurMs,
        );
        _lastAutoSeekAt = now;
        _consecutiveDriftCount = 0;
        _lastDriftSign = 0;
        _bufferingSince = null;
        _lastObservedVideoPosMs = targetMs;
        _lastVideoProgressAt = now;
        _softKickAttemptedForCurrentStall = false;
        if ((_currentSpeed - 1.0).abs() > 0.005) {
          _currentSpeed = 1.0;
          try {
            await vc.setPlaybackSpeed(1.0);
          } catch (_) {}
        }
        await vc.seekTo(Duration(milliseconds: targetMs));
        return;
      }

      if (!audioPlaying) {
        _consecutiveDriftCount = 0;
        _bufferingSince = null;
        _lastVideoProgressAt = now;
        return;
      }

      // Query the actual native video clock (vc.value.position can lag by up to 500ms).
      final liveVideoPos = await vc.position;
      if (!mounted || !identical(vc, _videoController)) return;
      final videoPosMs = (liveVideoPos ?? vc.value.position).inMilliseconds;
      final audioPosMs = widget.controller.positionMs;
      final isBuffering = vc.value.isBuffering;

      // Track decoder progress & buffering duration for stall recovery
      if (isBuffering) {
        _bufferingSince ??= now;
      } else {
        _bufferingSince = null;
      }

      if (_lastObservedVideoPosMs < 0 ||
          (videoPosMs - _lastObservedVideoPosMs).abs() >= 150) {
        _lastObservedVideoPosMs = videoPosMs;
        _lastVideoProgressAt = now;
        _softKickAttemptedForCurrentStall = false;
        _healthyPlaybackSince ??= now;
        // After 10s of smooth uninterrupted playback, reset recovery budget.
        if (_recoveryAttempts > 0 &&
            now.difference(_healthyPlaybackSince!).inSeconds >= 10) {
          _recoveryAttempts = 0;
        }
      }

      final bufferingMs = _bufferingSince == null
          ? 0
          : now.difference(_bufferingSince!).inMilliseconds;
      final frozenMs = _lastVideoProgressAt == null
          ? 0
          : now.difference(_lastVideoProgressAt!).inMilliseconds;

      final stallReason = evaluateStallReason(
        audioPlaying: audioPlaying,
        hasError: vc.value.hasError,
        isBuffering: isBuffering,
        bufferingDurationMs: bufferingMs,
        frozenDurationMs: frozenMs,
        videoPosMs: videoPosMs,
        videoDurationMs: videoDurMs,
      );

      if (stallReason != null) {
        if (stallReason == 'frame_freeze' && !_softKickAttemptedForCurrentStall) {
          // One gentle resume kick before tearing down the stream
          _softKickAttemptedForCurrentStall = true;
          _lastVideoProgressAt = now;
          debugPrint('[MusicVideo] Soft-kicking stalled video decoder at ${videoPosMs}ms');
          try {
            if ((_currentSpeed - 1.0).abs() > 0.005) {
              _currentSpeed = 1.0;
              await vc.setPlaybackSpeed(1.0);
            }
            await vc.play();
          } catch (_) {}
          return;
        }
        debugPrint('[MusicVideo] Watchdog triggered recovery ($stallReason) at ${videoPosMs}ms');
        _isSyncing = false;
        unawaited(_recoverVideoStream(reason: stallReason));
        return;
      }

      // Never fight the decoder while actively buffering or right at end-of-video.
      final targetMs = _activeAlignment.mapAudioToVideoMs(
        audioPosMs,
        userOffsetMs: userOffsetMs,
        maxVideoDurationMs: videoDurMs,
      );
      if (isBuffering ||
          (videoDurMs > 0 && targetMs >= videoDurMs - 1200)) {
        _consecutiveDriftCount = 0;
        return;
      }

      // Smooth PLL sync without periodic seekTo() freezes:
      // - Within +/-180ms: deadzone at 1.0x (zero jitter/micro-adjustments).
      // - 180ms..3200ms: smoothly ramp playbackSpeed (0.88x..1.12x) so Android ExoPlayer
      //   and Windows fvp glide into lock with ZERO MediaCodec flushes or stalls.
      // - >3200ms (e.g. crossing a SponsorBlock/segmentMap skit boundary): jump seek with latency lead.
      final driftMs = videoPosMs - targetMs;
      final absDrift = driftMs.abs();
      final driftSign = driftMs == 0 ? 0 : (driftMs > 0 ? 1 : -1);
      if (now.difference(_lastSyncLogAt).inMilliseconds >= 4500) {
        _lastSyncLogAt = now;
        debugPrint(
          '[MusicVideo] sync: mv=${_resolvedStream?.resolvedVideoId} '
          'align=${_activeAlignment.source}(${_activeAlignment.autoOffsetMs}ms,segs=${_activeAlignment.segments.length}) '
          'audio=${audioPosMs}ms video=${videoPosMs}ms target=${targetMs}ms drift=${driftMs}ms spd=${_currentSpeed.toStringAsFixed(2)}',
        );
      }

      if (absDrift <= 180) {
        _consecutiveDriftCount = 0;
        _lastDriftSign = 0;
        if ((_currentSpeed - 1.0).abs() > 0.005) {
          _currentSpeed = 1.0;
          try {
            await vc.setPlaybackSpeed(1.0);
          } catch (_) {}
        }
        return;
      }

      // Platform-aware drift lock:
      // - Mobile/iOS/ExoPlayer: smooth playbackSpeed glide (0.88x..1.12x) for 180..3200ms eliminates
      //   MediaCodec flush stalls completely; only jump-seek above 3200ms.
      // - Windows fvp (libmdk): altering playback speed on video-only tracks causes frame-pacing drift,
      //   so hold steady 1.0x pacing and use a single latency-compensated seek above 1100ms.
      final seekThresholdMs = Platform.isWindows ? 1100 : 3200;
      if (!Platform.isWindows && absDrift <= 3200) {
        _consecutiveDriftCount = 0;
        _lastDriftSign = driftSign;
        final double stepDelta;
        if (absDrift > 1400) {
          stepDelta = 0.12;
        } else if (absDrift > 550) {
          stepDelta = 0.07;
        } else {
          stepDelta = 0.03;
        }
        final desiredSpeed = driftMs > 0 ? (1.0 - stepDelta) : (1.0 + stepDelta);
        if ((desiredSpeed - _currentSpeed).abs() >= 0.02) {
          _currentSpeed = desiredSpeed;
          try {
            await vc.setPlaybackSpeed(desiredSpeed);
          } catch (_) {}
        }
        return;
      }

      if (absDrift <= seekThresholdMs) {
        _consecutiveDriftCount = 0;
        _lastDriftSign = 0;
        if ((_currentSpeed - 1.0).abs() > 0.005) {
          _currentSpeed = 1.0;
          try {
            await vc.setPlaybackSpeed(1.0);
          } catch (_) {}
        }
        return;
      }

      // Large jump (>seekThresholdMs) -> clean seek directly onto beat with latency lead
      if ((_currentSpeed - 1.0).abs() > 0.005) {
        _currentSpeed = 1.0;
        try {
          await vc.setPlaybackSpeed(1.0);
        } catch (_) {}
      }
      if (driftSign == _lastDriftSign) {
        _consecutiveDriftCount++;
      } else {
        _lastDriftSign = driftSign;
        _consecutiveDriftCount = 1;
      }
      final sinceLastSeekMs = now.difference(_lastAutoSeekAt).inMilliseconds;
      final isHugeGap = absDrift >= 3500;
      if ((isHugeGap && sinceLastSeekMs >= 2500) ||
          (_consecutiveDriftCount >= 2 && sinceLastSeekMs >= 5000)) {
        _lastAutoSeekAt = now;
        _consecutiveDriftCount = 0;
        _lastVideoProgressAt = now;
        final leadMs = (targetMs + (Platform.isWindows ? 650 : 350))
            .clamp(0, videoDurMs > 0 ? videoDurMs : 86400000);
        await vc.seekTo(Duration(milliseconds: leadMs));
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Recovers a stalled, frozen, or errored video stream seamlessly by switching
  /// to the next fallback candidate (e.g. HLS <-> adaptive MP4) or evicting stale
  /// signed CDN URLs and re-resolving at the current Rust audio clock position.
  Future<void> _recoverVideoStream({required String reason}) async {
    if (_isRecoveringVideo || !mounted) return;
    if (_recoveryAttempts >= 4) {
      debugPrint('[MusicVideo] Max recovery attempts reached ($reason)');
      return;
    }
    _isRecoveringVideo = true;
    _recoveryAttempts++;
    final epoch = ++_loadEpoch;
    _healthyPlaybackSince = null;

    try {
      final hasNextCandidate =
          _activeCandidateIndex + 1 < _activeCandidates.length;
      if (hasNextCandidate) {
        final nextIndex = _activeCandidateIndex + 1;
        final nextCandidates = _activeCandidates.sublist(nextIndex);
        debugPrint(
          '[MusicVideo] Switching to fallback video stream #$nextIndex ($reason)',
        );
        final opened = await _openFirstWorkingCandidate(
          nextCandidates,
          epoch: epoch,
          baseIndex: nextIndex,
        );
        if (opened) {
          return;
        }
      }

      // Candidates exhausted or failed: evict cached signed URLs & re-resolve fresh stream
      if (!mounted || epoch != _loadEpoch) return;
      debugPrint('[MusicVideo] Re-resolving fresh stream for ${widget.videoId} ($reason)');
      VideoStreamResolver().invalidateCache(widget.videoId);
      _disposeCurrentPlayer();
      await _loadVideoStream(preserveRecoveryCount: true);
    } finally {
      _isRecoveringVideo = false;
    }
  }

  Future<bool> _openFirstWorkingCandidate(
    List<ResolvedVideoStream> candidates, {
    required int epoch,
    int baseIndex = 0,
  }) async {
    VideoPlayerController? initializedVc;
    ResolvedVideoStream? activeStream;
    int chosenOffset = 0;

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      if (_deviceMaxSupportedHeight != null &&
          candidate.height > _deviceMaxSupportedHeight!) {
        continue;
      }
      VideoPlayerController? vc;
      try {
        FvpLazyRegistrar.ensureRegistered();
        final isLocalFile = !candidate.url.startsWith('http://') &&
            !candidate.url.startsWith('https://');
        vc = isLocalFile
            ? VideoPlayerController.file(
                File(candidate.url),
                videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
              )
            : VideoPlayerController.networkUrl(
                Uri.parse(candidate.url),
                httpHeaders: candidate.httpHeaders,
                videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
              );
        await vc.initialize().timeout(const Duration(seconds: 12));
        if (!mounted || epoch != _loadEpoch) {
          await vc.dispose();
          return false;
        }
        if (!vc.value.isInitialized) {
          await vc.dispose();
          continue;
        }
        // Strictly mute video output so Rust audio remains the sole audio path.
        await vc.setVolume(0.0);
        initializedVc = vc;
        activeStream = candidate;
        chosenOffset = i;
        break;
      } catch (e) {
        final errStr = e.toString();
        if ((errStr.contains('NO_EXCEEDS_CAPABILITIES') ||
                errStr.contains('EXCEEDS_CAPABILITIES')) &&
            candidate.height > 1080) {
          _deviceMaxSupportedHeight = 1080;
        }
        debugPrint('[MusicVideo] Candidate #$i failed (${candidate.qualityLabel}, ${candidate.mimeType}): $e');
        await vc
            ?.dispose()
            .timeout(const Duration(seconds: 3), onTimeout: () {});
      }
    }

    if (!mounted || epoch != _loadEpoch) {
      await initializedVc?.dispose();
      return false;
    }
    if (initializedVc == null || activeStream == null) {
      return false;
    }

    final durMs = initializedVc.value.duration.inMilliseconds;
    _activeAlignment = activeStream.alignment;
    final targetStartMs = _activeAlignment.mapAudioToVideoMs(
      widget.controller.positionMs,
      userOffsetMs: AppSettings().videoAvSyncOffsetMs,
      maxVideoDurationMs: durMs,
    );
    if (targetStartMs > 400) {
      _lastAutoSeekAt = DateTime.now();
      final leadStartMs = (targetStartMs + 350).clamp(0, durMs > 0 ? durMs : 86400000);
      await initializedVc.seekTo(Duration(milliseconds: leadStartMs));
    }

    if (_isAppForeground && _isAudioActivelyPlaying) {
      await initializedVc.play();
      _lastAutoSeekAt = DateTime.now();
    }

    // Swap out old controller only after the new one is ready and positioned
    _disposeCurrentPlayer();
    final now = DateTime.now();
    _resolvedStream = activeStream;
    _activeCandidateIndex = baseIndex + chosenOffset;
    _videoController = initializedVc;
    initializedVc.addListener(_onVideoControllerValueChanged);
    _reportVideoPlaying(initializedVc.value.isPlaying);
    _hasActiveVideo = true;
    _isLoading = false;
    _unavailableMessage = null;
    _showOverlay = true;
    _lastObservedAudioPlaying = _isAudioActivelyPlaying;
    _lastObservedVideoPosMs = targetStartMs;
    _lastVideoProgressAt = now;
    _healthyPlaybackSince = now;
    _bufferingSince = null;
    _softKickAttemptedForCurrentStall = false;
    _resetHideOverlayTimer();
    debugPrint(
      '[MusicVideo] opened cand#$chosenOffset ${activeStream.qualityLabel} '
      'mime=${activeStream.mimeType} align=${_activeAlignment.source}(${_activeAlignment.autoOffsetMs}ms,segs=${_activeAlignment.segments.length}) '
      'start=${targetStartMs}ms dur=${durMs}ms',
    );

    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
      const Duration(milliseconds: 750),
      (_) => unawaited(_syncVideoToAudioClock()),
    );

    // Run Rust acoustic cross-correlation whenever official YTM segmentMap isn't present so
    // any unmapped intro skit or inaccurate SponsorBlock timing auto-locks cleanly onto the beat!
    if (_activeAlignment.source != 'segmentMap' &&
        activeStream.companionAudioUrl != null &&
        activeStream.companionAudioUrl!.isNotEmpty &&
        RustService.isRustReady &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      final trackDurMs = widget.trackDurationMs > 0
          ? widget.trackDurationMs
          : widget.controller.durationMs;
      final isDifferentId = activeStream.resolvedVideoId != null &&
          activeStream.resolvedVideoId != widget.videoId;
      final durationDiffers = durMs > 0 && trackDurMs > 0 && (durMs - trackDurMs).abs() >= 1800;
      if (isDifferentId || durationDiffers || !_activeAlignment.hasAlignment) {
        unawaited(_runAcousticAlignmentInBackground(
          mvAudioUrl: activeStream.companionAudioUrl!,
          epoch: epoch,
        ));
      }
    }

    _reportVideoPlaying(initializedVc.value.isPlaying);
    if (mounted) setState(() {});
    return true;
  }

  Future<void> _runAcousticAlignmentInBackground({
    required String mvAudioUrl,
    required int epoch,
  }) async {
    if (_isComputingAcousticAlignment) return;
    final activeAudio = widget.controller.activeStreamOrFilePath;
    if (activeAudio == null || activeAudio.isEmpty) return;
    _isComputingAcousticAlignment = true;
    try {
      final offsetMs = await rust_player
          .computeAvSyncOffsetMs(
            audioUrl: activeAudio,
            videoAudioUrl: mvAudioUrl,
          )
          .timeout(const Duration(seconds: 24));
      if (!mounted || epoch != _loadEpoch) return;
      if (offsetMs.abs() >= 180 && offsetMs.abs() <= 120000) {
        final mvDurMs = _videoController?.value.duration.inMilliseconds ?? 0;
        final trackDurMs = widget.trackDurationMs > 0
            ? widget.trackDurationMs
            : widget.controller.durationMs;
        final maxNegativeShiftMs =
            ((trackDurMs > 0 && mvDurMs > 0 && trackDurMs > mvDurMs)
                    ? (trackDurMs - mvDurMs)
                    : 0) +
                4500;
        if (offsetMs < -maxNegativeShiftMs) {
          debugPrint(
            '[MusicVideo] Ignored implausible negative acoustic offset: ${offsetMs}ms (mvDur=$mvDurMs, trackDur=$trackDurMs)',
          );
          return;
        }
        if (_activeAlignment.segments.isNotEmpty) {
          final currentIntro = _activeAlignment.segments.first.counterpartStartMs -
              _activeAlignment.segments.first.primaryStartMs;
          final delta = offsetMs - currentIntro;
          if (delta.abs() >= 1200) {
            final adjusted = _activeAlignment.segments
                .map((s) => VideoSyncSegment(
                      primaryStartMs: s.primaryStartMs,
                      counterpartStartMs: (s.counterpartStartMs + delta).clamp(0, 86400000),
                      durationMs: s.durationMs,
                    ))
                .toList();
            _activeAlignment = VideoAlignmentInfo(
              segments: adjusted,
              autoOffsetMs: offsetMs,
              source: 'acoustic+sponsorBlock',
            );
            await _syncVideoToAudioClock(forceSeekMs: widget.controller.positionMs);
            if (mounted) setState(() {});
          }
          return;
        }
        if ((offsetMs - _activeAlignment.autoOffsetMs).abs() >= 800 || !_activeAlignment.hasAlignment) {
          _activeAlignment = VideoAlignmentInfo(
            autoOffsetMs: offsetMs,
            source: 'acoustic',
          );
          debugPrint('[MusicVideo] Acoustic alignment locked: ${offsetMs}ms');
          await _syncVideoToAudioClock(forceSeekMs: widget.controller.positionMs);
          if (mounted) setState(() {});
        }
      }
    } catch (e) {
      debugPrint('[MusicVideo] Acoustic alignment note: $e');
    } finally {
      _isComputingAcousticAlignment = false;
    }
  }

  Future<void> _loadVideoStream({bool preserveRecoveryCount = false}) async {
    if (!mounted) return;
    final epoch = ++_loadEpoch;
    if (!preserveRecoveryCount) {
      _recoveryAttempts = 0;
    }
    if (AppSettings().batterySaverMode && !_batterySaverOverride) {
      setState(() {
        _isLoading = false;
        _unavailableMessage = null;
        _hasActiveVideo = false;
        _resolvedStream = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _unavailableMessage = null;
      _hasActiveVideo = false;
      _resolvedStream = null;
    });

    try {
      final pref = AppSettings.normalizeMusicVideoQuality(
        AppSettings().musicVideoQuality,
      );
      final bounds = VideoStreamResolver.qualityBounds(
        pref,
        isMobile: !widget.isTvMode && !kIsWeb && Platform.isAndroid,
        isTv: widget.isTvMode,
      );
      final effectiveMaxH = _deviceMaxSupportedHeight != null &&
              bounds.maxHeight > _deviceMaxSupportedHeight!
          ? _deviceMaxSupportedHeight!
          : bounds.maxHeight;
      final effectiveMinH =
          bounds.minHeight > effectiveMaxH ? effectiveMaxH : bounds.minHeight;
      var stream = await VideoStreamResolver().resolveVideoStream(
        widget.videoId,
        qualityPreference: pref,
        title: widget.title,
        artist: widget.artist,
        trackDurationMs: widget.trackDurationMs > 0
            ? widget.trackDurationMs
            : widget.controller.durationMs,
        strictOfficialMatch: true,
        minHeight: effectiveMinH,
        maxHeight: effectiveMaxH,
        preferHls: !Platform.isWindows,
        preferVideoOnly: true,
        isTv: widget.isTvMode,
      );
      if (!mounted || epoch != _loadEpoch) return;

      // If no stream met bounds.minHeight (e.g. older official MV capped at 360p/480p), relax to 240p
      if (stream == null && effectiveMinH > 240) {
        stream = await VideoStreamResolver().resolveVideoStream(
          widget.videoId,
          qualityPreference: pref,
          title: widget.title,
          artist: widget.artist,
          trackDurationMs: widget.trackDurationMs > 0
              ? widget.trackDurationMs
              : widget.controller.durationMs,
          strictOfficialMatch: true,
          minHeight: 240,
          maxHeight: effectiveMaxH,
          preferHls: !Platform.isWindows,
          preferVideoOnly: true,
          isTv: widget.isTvMode,
        );
        if (!mounted || epoch != _loadEpoch) return;
      }

      if (stream == null) {
        setState(() {
          _isLoading = false;
          _hasActiveVideo = false;
          _unavailableMessage = 'Video not available';
        });
        _reportVideoPlaying(false);
        return;
      }

      final candidates = [
        stream,
        ...stream.fallbacks,
      ];
      _activeCandidates = candidates;
      _activeCandidateIndex = 0;

      final opened = await _openFirstWorkingCandidate(
        candidates,
        epoch: epoch,
        baseIndex: 0,
      );
      if (!mounted || epoch != _loadEpoch) return;

      if (!opened) {
        setState(() {
          _isLoading = false;
          _hasActiveVideo = false;
          _unavailableMessage = 'Video not available';
        });
        _reportVideoPlaying(false);
      }
    } catch (_) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _isLoading = false;
        _hasActiveVideo = false;
        _unavailableMessage = 'Video not available';
      });
      _reportVideoPlaying(false);
    }
  }

  void _resetHideOverlayTimer() {
    _hideOverlayTimer?.cancel();
    _hideOverlayTimer = Timer(Duration(seconds: widget.isTvMode ? 5 : 3), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    if (_showOverlay) {
      _resetHideOverlayTimer();
    } else {
      _hideOverlayTimer?.cancel();
    }
  }

  Future<void> _showTvQualityDialog() async {
    _hideOverlayTimer?.cancel();
    final t = ArgonTheme.of(context);
    final m = TvMetrics.fromSize(
      MediaQuery.of(context).size,
      largeText: AppSettings().tvLargeText,
    );
    final currentQuality = AppSettings.normalizeMusicVideoQuality(
      AppSettings().musicVideoQuality,
    );
    final availableHeights = _resolvedStream?.availableHeights ?? const <int>[];
    final activeHeight = _resolvedStream?.height ?? 0;

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 540),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: t.backgroundSecondary,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.borderLight, width: 1.5),
            ),
            child: FocusTraversalGroup(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.hd_rounded, color: t.accent, size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Music Video Quality',
                                style: TextStyle(
                                  color: t.textPrimary,
                                  fontSize: m.shelfTitleSize,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              if (activeHeight > 0)
                                Text(
                                  'Currently playing: ${VideoStreamResolver.formatQualityBadge(activeHeight)}',
                                  style: TextStyle(
                                    color: t.accent,
                                    fontSize: m.captionFontSize * 0.9,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    for (final q in qualityOptions) ...[
                      Builder(
                        builder: (_) {
                          final isSelected = q == currentQuality;
                          final targetH = int.tryParse(q.replaceAll('p', ''));
                          final isOffered = targetH == null ||
                              availableHeights.isEmpty ||
                              availableHeights.contains(targetH);
                          final detailText = q == 'Auto'
                              ? (activeHeight > 0
                                  ? 'Active: ${VideoStreamResolver.formatQualityBadge(activeHeight)}'
                                  : 'Up to 4K')
                              : (isOffered ? 'Available' : 'Steps down if absent');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TvFocusableTile(
                              key: Key('tv_video_quality_$q'),
                              autofocus: isSelected,
                              selected: isSelected,
                              enableParallax: false,
                              accent: t.accent,
                              backgroundColor: isSelected
                                  ? t.accent.withValues(alpha: 0.18)
                                  : t.surfaceCard,
                              borderRadius: BorderRadius.circular(14),
                              semanticLabel: qualityOptionDisplayLabel(q, isTv: true),
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                if (q != currentQuality) {
                                  AppSettings().setMusicVideoQuality(q);
                                  _disposeCurrentPlayer();
                                  _loadVideoStream();
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        qualityOptionDisplayLabel(q, isTv: true),
                                        style: TextStyle(
                                          color: isSelected
                                              ? t.accent
                                              : (isOffered ? t.textPrimary : t.textSecondary),
                                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                          fontSize: m.titleFontSize * 0.88,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      detailText,
                                      style: TextStyle(
                                        color: t.textMuted,
                                        fontSize: m.captionFontSize * 0.85,
                                      ),
                                    ),
                                    if (isSelected) ...[
                                      const SizedBox(width: 10),
                                      Icon(Icons.check_rounded, color: t.accent, size: 22),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) _resetHideOverlayTimer();
  }

  String _fmtMs(int ms) {
    final sec = (ms / 1000).floor().clamp(0, 86400);
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.isFullscreen
        ? BorderRadius.zero
        : (widget.borderRadius ?? BorderRadius.circular(16));
    final vc = _videoController;
    final isReady = vc != null && vc.value.isInitialized;
    final batteryPaused =
        AppSettings().batterySaverMode && !_batterySaverOverride;

    return CallbackShortcuts(
      bindings: {
        if (widget.isFullscreen && widget.onToggleFullscreen != null)
          const SingleActivator(LogicalKeyboardKey.escape):
              widget.onToggleFullscreen!,
        if (widget.onToggleFullscreen != null)
          const SingleActivator(LogicalKeyboardKey.keyF):
              widget.onToggleFullscreen!,
        if (widget.onToggleFullscreen != null)
          const SingleActivator(LogicalKeyboardKey.f11):
              widget.onToggleFullscreen!,
        if (!widget.isTvMode || !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.space): () {
            _resetHideOverlayTimer();
            togglePlayPause();
          },
        if (!widget.isTvMode || !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.arrowRight): () {
            _resetHideOverlayTimer();
            final durMs = widget.controller.durationMs;
            seekToMs((widget.controller.positionMs + 10000)
                .clamp(0, durMs > 0 ? durMs : widget.controller.positionMs + 10000));
          },
        if (!widget.isTvMode || !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
            _resetHideOverlayTimer();
            seekToMs((widget.controller.positionMs - 10000).clamp(0, 86400000));
          },
        if (widget.isTvMode && !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.arrowUp): () {
            setState(() => _showOverlay = true);
            _resetHideOverlayTimer();
          },
        if (widget.isTvMode && !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.arrowDown): () {
            setState(() => _showOverlay = true);
            _resetHideOverlayTimer();
          },
        if (widget.isTvMode && !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.select): () {
            setState(() => _showOverlay = true);
            _resetHideOverlayTimer();
          },
        if (widget.isTvMode && !_showOverlay)
          const SingleActivator(LogicalKeyboardKey.enter): () {
            setState(() => _showOverlay = true);
            _resetHideOverlayTimer();
          },
      },
      child: MouseRegion(
        onHover: (_) {
          if (!_showOverlay && isReady) {
            setState(() => _showOverlay = true);
          }
          if (isReady) _resetHideOverlayTimer();
        },
        child: ClipRRect(
          borderRadius: radius,
          child: Container(
            color: Colors.black,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final posPref = AppSettings().musicVideoLyricsPosition;
                final lyrics = widget.controller.lyricsData;
                final hasSyncedLyrics = lyrics != null &&
                    lyrics.isSynced &&
                    lyrics.lines.isNotEmpty;
                final useSideBySide = isReady &&
                    hasSyncedLyrics &&
                    (posPref == 'right' || posPref == 'left') &&
                    constraints.maxWidth >= 340;

                final videoStack = Stack(
                  alignment: Alignment.center,
                  children: [
                    if (batteryPaused)
                      SafeArea(
                        top: widget.isFullscreen,
                        bottom: widget.isFullscreen,
                        left: widget.isFullscreen,
                        right: widget.isFullscreen,
                        child: _buildBatterySaverNotice(),
                      )
                    else if (isReady)
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: FittedBox(
                            fit: _fillWidescreen ? BoxFit.cover : BoxFit.contain,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: vc.value.size.width > 0 ? vc.value.size.width : 1280,
                              height: vc.value.size.height > 0 ? vc.value.size.height : 720,
                              child: VideoPlayer(vc, key: ValueKey(vc)),
                            ),
                          ),
                        ),
                      )
                    else if (_isLoading)
                      SafeArea(
                        top: widget.isFullscreen,
                        bottom: widget.isFullscreen,
                        left: widget.isFullscreen,
                        right: widget.isFullscreen,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 32,
                                height: 32,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: ArgonColors.argonCyan,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'Syncing Official Music Video...',
                                style: ArgonTypography.bodySmall
                                    .copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (_unavailableMessage != null)
                      SafeArea(
                        top: widget.isFullscreen,
                        bottom: widget.isFullscreen,
                        left: widget.isFullscreen,
                        right: widget.isFullscreen,
                        child: _buildUnavailableState(),
                      ),

                    if (!batteryPaused && !_isLoading && _unavailableMessage == null)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _toggleOverlay,
                          onDoubleTap: widget.onToggleFullscreen,
                        ),
                      ),

                    if ((_resolvedStream != null && (_showOverlay || _isLoading)) || isReady)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          top: widget.isFullscreen,
                          left: widget.isFullscreen,
                          right: widget.isFullscreen,
                          bottom: false,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              12,
                              widget.isFullscreen ? 10 : 8,
                              10,
                              0,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: _resolvedStream != null
                                      ? AnimatedOpacity(
                                          opacity: (_showOverlay || _isLoading) ? 1.0 : 0.0,
                                          duration: const Duration(milliseconds: 200),
                                          child: IgnorePointer(
                                            ignoring: !(_showOverlay || _isLoading),
                                            child: _buildTopBadgeOverlay(),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                if (isReady) ...[
                                  const SizedBox(width: 8),
                                  AnimatedOpacity(
                                    opacity: _showOverlay ? 1.0 : (widget.isTvMode ? 0.0 : 0.45),
                                    duration: const Duration(milliseconds: 200),
                                    child: IgnorePointer(
                                      ignoring: widget.isTvMode && !_showOverlay,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (widget.isTvMode)
                                            _buildTvCircleButton(
                                              key: const Key('video_aspect_fill_toggle_button'),
                                              icon: _fillWidescreen
                                                  ? Icons.fit_screen_rounded
                                                  : Icons.crop_free_rounded,
                                              active: _fillWidescreen,
                                              label: _fillWidescreen ? 'Fit Frame' : 'Fill Screen',
                                              onPressed: () {
                                                _resetHideOverlayTimer();
                                                setState(() => _fillWidescreen = !_fillWidescreen);
                                              },
                                            )
                                          else
                                            Material(
                                              color: Colors.black.withValues(alpha: 0.55),
                                              shape: const CircleBorder(),
                                              child: IconButton(
                                                key: const Key('video_aspect_fill_toggle_button'),
                                                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                                                padding: const EdgeInsets.all(7),
                                                icon: Icon(
                                                  _fillWidescreen
                                                      ? Icons.fit_screen_rounded
                                                      : Icons.crop_free_rounded,
                                                  color: _fillWidescreen
                                                      ? ArgonColors.argonCyan
                                                      : Colors.white,
                                                  size: widget.isFullscreen ? 22 : 19,
                                                ),
                                                onPressed: () {
                                                  _resetHideOverlayTimer();
                                                  setState(() => _fillWidescreen = !_fillWidescreen);
                                                },
                                                tooltip: _fillWidescreen
                                                    ? 'Fit to Frame (16:9)'
                                                    : 'Fill Widescreen',
                                              ),
                                            ),
                                          if (widget.onToggleLandscape != null) ...[
                                            const SizedBox(width: 6),
                                            Material(
                                              color: Colors.black.withValues(alpha: 0.55),
                                              shape: const CircleBorder(),
                                              child: IconButton(
                                                key: const Key('video_landscape_toggle_button'),
                                                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                                                padding: const EdgeInsets.all(7),
                                                icon: Icon(
                                                  widget.isLandscapeLocked
                                                      ? Icons.stay_current_portrait_rounded
                                                      : Icons.screen_rotation_rounded,
                                                  color: widget.isLandscapeLocked
                                                      ? ArgonColors.argonCyan
                                                      : Colors.white,
                                                  size: widget.isFullscreen ? 22 : 19,
                                                ),
                                                onPressed: () {
                                                  _resetHideOverlayTimer();
                                                  widget.onToggleLandscape!();
                                                },
                                                tooltip: widget.isLandscapeLocked
                                                    ? 'Switch to Portrait'
                                                    : 'Landscape Mode',
                                              ),
                                            ),
                                          ],
                                          if (widget.onToggleFullscreen != null) ...[
                                            const SizedBox(width: 6),
                                            if (widget.isTvMode)
                                              _buildTvCircleButton(
                                                key: const Key('video_fullscreen_toggle_button'),
                                                icon: widget.isFullscreen
                                                    ? Icons.fullscreen_exit_rounded
                                                    : Icons.fullscreen_rounded,
                                                active: widget.isFullscreen,
                                                label: widget.isFullscreen ? 'Exit Fullscreen' : 'Fullscreen',
                                                onPressed: () {
                                                  _resetHideOverlayTimer();
                                                  widget.onToggleFullscreen!();
                                                },
                                              )
                                            else
                                              Material(
                                                color: Colors.black.withValues(alpha: 0.55),
                                                shape: const CircleBorder(),
                                                child: IconButton(
                                                  key: const Key('video_fullscreen_toggle_button'),
                                                  constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                                                  padding: const EdgeInsets.all(7),
                                                  icon: Icon(
                                                    widget.isFullscreen
                                                        ? Icons.fullscreen_exit_rounded
                                                        : Icons.fullscreen_rounded,
                                                    color: Colors.white,
                                                    size: widget.isFullscreen ? 24 : 21,
                                                  ),
                                                  onPressed: () {
                                                    _resetHideOverlayTimer();
                                                    widget.onToggleFullscreen!();
                                                  },
                                                  tooltip: widget.isFullscreen
                                                      ? 'Exit Fullscreen (Esc)'
                                                      : 'Fullscreen Landscape Video (F)',
                                                ),
                                              ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),

                    if (isReady && _showOverlay) _buildCenterTransport(),

                    // Overlay synced lyrics directly OVER the full-bleed video (no box/panel!)
                    // keeping the exact same smooth slide/scale/fade animations for left, right, and bottom.
                    if (isReady && useSideBySide)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: posPref == 'left' ? 12 : null,
                        right: posPref == 'right' ? 12 : null,
                        width: (constraints.maxWidth * (widget.isFullscreen ? 0.38 : 0.44))
                            .clamp(160.0, 480.0),
                        child: IgnorePointer(
                          child: _buildSideBySideAnimatedLyricsPanel(
                            posPref: posPref,
                          ),
                        ),
                      )
                    else if (isReady && !useSideBySide)
                      _buildMusicVideoLyricsOverlay(),

                    if (isReady && _showOverlay) _buildBottomBar(vc),
                  ],
                );

                return videoStack;
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBatterySaverNotice() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.battery_saver_rounded,
                color: ArgonColors.argonCyan, size: 40),
            const SizedBox(height: 12),
            const Text(
              'Video paused in Battery Saver',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Bit-perfect audio playback continues uninterrupted.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              children: [
                if (widget.isTvMode) ...[
                  TvFocusableTile(
                    autofocus: true,
                    enableParallax: false,
                    accent: ArgonColors.argonCyan,
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    semanticLabel: 'Play Video Anyway',
                    onPressed: () {
                      setState(() => _batterySaverOverride = true);
                      _loadVideoStream();
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      child: Text(
                        'Play Video Anyway',
                        style: TextStyle(
                          color: ArgonColors.argonCyan,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                  if (widget.onBackToSong != null)
                    TvFocusableTile(
                      enableParallax: false,
                      accent: ArgonColors.argonCyan,
                      backgroundColor: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                      semanticLabel: 'Song View',
                      onPressed: widget.onBackToSong!,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Text(
                          'Song View',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                ] else ...[
                  OutlinedButton(
                    onPressed: () {
                      setState(() => _batterySaverOverride = true);
                      _loadVideoStream();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ArgonColors.argonCyan,
                      side: const BorderSide(color: ArgonColors.argonCyan),
                    ),
                    child: const Text('Play Video Anyway'),
                  ),
                  if (widget.onBackToSong != null)
                    TextButton(
                      onPressed: widget.onBackToSong,
                      child: const Text('Song View',
                          style: TextStyle(color: Colors.white70)),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnavailableState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_rounded,
                color: Colors.white54, size: 42),
            const SizedBox(height: 12),
            Text(
              _unavailableMessage!,
              textAlign: TextAlign.center,
              style: ArgonTypography.bodyMedium.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'No official music video is available for this track.',
              textAlign: TextAlign.center,
              style: ArgonTypography.bodySmall.copyWith(color: Colors.white60),
            ),
            if (widget.onBackToSong != null) ...[
              const SizedBox(height: 18),
              if (widget.isTvMode)
                TvFocusableTile(
                  autofocus: true,
                  enableParallax: false,
                  accent: ArgonColors.argonCyan,
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  semanticLabel: 'Back to Song',
                  onPressed: widget.onBackToSong!,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.music_note_rounded, size: 18, color: ArgonColors.argonCyan),
                        SizedBox(width: 8),
                        Text(
                          'Back to Song',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                      onPressed: () {
                        VideoStreamResolver().invalidateCache(widget.videoId);
                        _loadVideoStream();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.music_note_rounded, size: 16),
                      label: const Text('Back to Song'),
                      onPressed: widget.onBackToSong,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ArgonColors.argonCyan,
                        side: const BorderSide(color: ArgonColors.argonCyan),
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTvCircleButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool active = false,
    bool autofocus = false,
    double iconSize = 24,
    double padding = 10,
  }) {
    final t = ArgonTheme.of(context);
    return TvFocusableTile(
      key: key,
      autofocus: autofocus,
      selected: active,
      enableParallax: false,
      accent: t.accent,
      backgroundColor: active
          ? t.accent.withValues(alpha: 0.28)
          : Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(999),
      semanticLabel: label,
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: Icon(
          icon,
          color: active ? t.accent : Colors.white,
          size: iconSize,
        ),
      ),
    );
  }

  Widget _buildTopBadgeOverlay() {
    final currentQuality = AppSettings.normalizeMusicVideoQuality(
      AppSettings().musicVideoQuality,
    );
    final t = ArgonTheme.of(context);
    final activeQualityText = _resolvedStream!.qualityLabel.toUpperCase();
    final qualityBtnLabel = currentQuality == 'Auto'
        ? (widget.isTvMode ? 'Auto · $activeQualityText' : 'Auto')
        : qualityOptionDisplayLabel(currentQuality, isTv: widget.isTvMode);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: widget.isTvMode ? 12 : 8,
              vertical: widget.isTvMode ? 7 : 4,
            ),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(widget.isTvMode ? 10 : 6),
              border: Border.all(color: Colors.white24, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hd_rounded,
                    color: ArgonColors.argonCyan, size: widget.isTvMode ? 20 : 16),
                const SizedBox(width: 6),
                Text(
                  activeQualityText,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: widget.isTvMode ? 14 : 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: ArgonColors.argonCyan.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'MASTER AUDIO SYNC',
                    style: TextStyle(
                      color: ArgonColors.argonCyan,
                      fontSize: widget.isTvMode ? 11 : 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (widget.isTvMode) ...[
            TvFocusableTile(
              key: const Key('tv_video_quality_picker_btn'),
              enableParallax: false,
              accent: t.accent,
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
              semanticLabel: 'Music Video Quality: $qualityBtnLabel',
              onPressed: _showTvQualityDialog,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.high_quality_rounded, color: t.accent, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      'Quality: $qualityBtnLabel',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            TvFocusableTile(
              enableParallax: false,
              accent: t.accent,
              selected: _showSyncControls,
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
              semanticLabel: 'A/V Sync Offset',
              onPressed: () {
                _resetHideOverlayTimer();
                setState(() => _showSyncControls = !_showSyncControls);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(
                  'Sync ${AppSettings().videoAvSyncOffsetMs >= 0 ? "+" : ""}${AppSettings().videoAvSyncOffsetMs}ms',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ] else ...[
            PopupMenuButton<String>(
              tooltip: 'Video Quality',
              onSelected: (val) {
                AppSettings().setMusicVideoQuality(val);
                _disposeCurrentPlayer();
                _loadVideoStream();
              },
              itemBuilder: (_) {
                final avail = _resolvedStream?.availableHeights ?? const <int>[];
                return qualityOptions.map((q) {
                  final targetH = int.tryParse(q.replaceAll('p', ''));
                  final isOffered = targetH == null || avail.isEmpty || avail.contains(targetH);
                  final textColor = isOffered ? null : Colors.white38;
                  return PopupMenuItem(
                    value: q,
                    child: Row(
                      children: [
                        if (q == currentQuality)
                          const Icon(Icons.check_rounded, size: 16)
                        else
                          const SizedBox(width: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            qualityOptionDisplayLabel(q),
                            style: textColor != null ? TextStyle(color: textColor) : null,
                          ),
                        ),
                        if (!isOffered)
                          const Text(
                            'N/A',
                            style: TextStyle(fontSize: 10, color: Colors.white38),
                          ),
                      ],
                    ),
                  );
                }).toList();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.white24, width: 0.8),
                ),
                child: Text(
                  _resolvedStream != null
                      ? (_resolvedStream!.qualityLabel
                              .toLowerCase()
                              .contains(currentQuality.toLowerCase())
                          ? _resolvedStream!.qualityLabel
                          : '$currentQuality · ${_resolvedStream!.qualityLabel}')
                      : qualityOptionDisplayLabel(currentQuality),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              key: const Key('video_lyrics_position_toggle_button'),
              onTap: () {
                _resetHideOverlayTimer();
                const order = AppSettings.allowedMvLyricsPositions;
                final cur = AppSettings().musicVideoLyricsPosition;
                final next = order[(order.indexOf(cur) + 1) % order.length];
                AppSettings().setMusicVideoLyricsPosition(next);
                setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppSettings().musicVideoLyricsPosition != 'off'
                      ? ArgonColors.argonCyan.withValues(alpha: 0.24)
                      : Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppSettings().musicVideoLyricsPosition != 'off'
                        ? ArgonColors.argonCyan.withValues(alpha: 0.65)
                        : Colors.white24,
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lyrics_rounded,
                      size: 13,
                      color: AppSettings().musicVideoLyricsPosition != 'off'
                          ? ArgonColors.argonCyan
                          : Colors.white70,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Lyrics: ${AppSettings().musicVideoLyricsPosition.toUpperCase()}',
                      style: TextStyle(
                        color: AppSettings().musicVideoLyricsPosition != 'off'
                            ? Colors.white
                            : Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: () {
                _resetHideOverlayTimer();
                setState(() => _showSyncControls = !_showSyncControls);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.white24, width: 0.8),
                ),
                child: Text(
                  'Sync ${AppSettings().videoAvSyncOffsetMs >= 0 ? "+" : ""}${AppSettings().videoAvSyncOffsetMs}ms',
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
          if (widget.isFullscreen) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                '${widget.title} • ${widget.artist}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: widget.isTvMode ? 16 : 13,
                  fontWeight: FontWeight.w600,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Borderless, fluidly animated side-by-side lyrics stage that plays cleanly
  /// alongside the music video (no floating dark box covering the video canvas).
  Widget _buildSideBySideAnimatedLyricsPanel({required String posPref}) {
    final accent = ArgonTheme.of(context).accent;
    final isLeft = posPref == 'left';

    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.positionNotifier,
      builder: (context, posMs, _) {
        final lyrics = widget.controller.lyricsData;
        if (lyrics == null || !lyrics.isSynced || lyrics.lines.isEmpty) {
          return const SizedBox.shrink();
        }
        final effectiveMs = posMs + widget.controller.lyricsOffsetMs;
        int activeIdx = 0;
        bool hasStarted = false;
        for (int i = 0; i < lyrics.lines.length; i++) {
          if (lyrics.lines[i].startMs <= effectiveMs) {
            activeIdx = i;
            hasStarted = true;
          } else {
            break;
          }
        }
        final displayIdx = hasStarted ? activeIdx : 0;

        // Calculate live karaoke progress (0..1) across the current lyric line
        double lineProgress = 0.0;
        if (hasStarted) {
          final currStart = lyrics.lines[displayIdx].startMs;
          final nextStart = (displayIdx + 1 < lyrics.lines.length)
              ? lyrics.lines[displayIdx + 1].startMs
              : (widget.controller.durationMs > currStart
                  ? widget.controller.durationMs
                  : currStart + 4000);
          final span = (nextStart - currStart).clamp(400, 15000);
          lineProgress = ((effectiveMs - currStart) / span).clamp(0.0, 1.0);
        }

        String lineText(int idx) {
          if (idx < 0 || idx >= lyrics.lines.length) return '';
          final l = lyrics.lines[idx];
          if (l.isInstrumentalBreak) return '♪  •  •  •  ♪';
          return l.text.trim();
        }

        final textAlign = isLeft ? TextAlign.right : TextAlign.left;
        final crossAlign =
            isLeft ? CrossAxisAlignment.end : CrossAxisAlignment.start;
        final baseSize = widget.isFullscreen ? 21.0 : 15.5;
        final adjSize = widget.isFullscreen ? 14.5 : 11.5;
        final farSize = widget.isFullscreen ? 12.0 : 10.0;

        Widget buildLineSlot(int offset) {
          final idx = displayIdx + offset;
          final text = lineText(idx);
          if (text.isEmpty) return const SizedBox(height: 10);
          final isCurrent = offset == 0 && hasStarted;
          final isImmediate = offset == -1 || offset == 1;
          final targetOpacity = isCurrent
              ? 1.0
              : (offset == 1
                  ? 0.58
                  : (offset == -1 ? 0.36 : 0.16));

          final content = isCurrent
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (!isLeft)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        width: 3.5,
                        height: widget.isFullscreen ? 26 : 18,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              accent,
                              Colors.white,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.7),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                      ),
                    Flexible(
                      child: ShaderMask(
                        shaderCallback: (bounds) {
                          final sweep = (0.18 + lineProgress * 0.82).clamp(0.0, 1.0);
                          return LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.white,
                              Colors.white,
                              Color.lerp(Colors.white, accent, 0.25)!.withValues(alpha: 0.72),
                            ],
                            stops: [
                              0.0,
                              sweep,
                              (sweep + 0.18).clamp(0.0, 1.0),
                            ],
                          ).createShader(bounds);
                        },
                        blendMode: BlendMode.srcIn,
                        child: Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: textAlign,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: baseSize,
                            fontWeight: FontWeight.w800,
                            height: 1.24,
                            letterSpacing: -0.35,
                            shadows: [
                              Shadow(
                                color: accent.withValues(alpha: 0.52),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (isLeft)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        width: 3.5,
                        height: widget.isFullscreen ? 26 : 18,
                        margin: const EdgeInsets.only(left: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [accent, Colors.white],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.7),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                      ),
                  ],
                )
              : Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: targetOpacity),
                    fontSize: isImmediate ? adjSize : farSize,
                    fontWeight: isImmediate ? FontWeight.w600 : FontWeight.w500,
                    height: 1.28,
                    letterSpacing: -0.1,
                  ),
                );

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (idx >= 0 && idx < lyrics.lines.length) {
                unawaited(seekToMs(lyrics.lines[idx].startMs));
              }
            },
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: isCurrent ? (widget.isFullscreen ? 10 : 7) : 5,
              ),
              child: content,
            ),
          );
        }

        // Boxless transparent overlay floating directly over the music video
        return Container(
          key: Key('mv_lyrics_overlay_$posPref'),
          color: Colors.transparent,
          child: SafeArea(
            top: widget.isFullscreen,
            bottom: widget.isFullscreen,
            left: widget.isFullscreen && isLeft,
            right: widget.isFullscreen && !isLeft,
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, 0.14, 0.86, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.isFullscreen ? 26 : 16,
                  vertical: widget.isFullscreen ? 24 : 12,
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 340),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final slide = Tween<Offset>(
                        begin: const Offset(0, 0.16),
                        end: Offset.zero,
                      ).animate(animation);
                      final scale = Tween<double>(
                        begin: 0.96,
                        end: 1.0,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: slide,
                          child: ScaleTransition(
                            scale: scale,
                            alignment: isLeft
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Column(
                      key: ValueKey('mv_side_lyrics_$displayIdx'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: crossAlign,
                      children: [
                        buildLineSlot(-2),
                        buildLineSlot(-1),
                        buildLineSlot(0),
                        buildLineSlot(1),
                        buildLineSlot(2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Borderless cinematic floating lyric typography used for 'bottom' mode or
  /// ultra-narrow viewports where side-by-side split isn't wide enough.
  Widget _buildMusicVideoLyricsOverlay() {
    final posPref = AppSettings().musicVideoLyricsPosition;
    if (posPref == 'off') return const SizedBox.shrink();
    final accent = ArgonTheme.of(context).accent;

    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.positionNotifier,
      builder: (context, posMs, _) {
        final lyrics = widget.controller.lyricsData;
        if (lyrics == null || !lyrics.isSynced || lyrics.lines.isEmpty) {
          return const SizedBox.shrink();
        }
        final effectiveMs = posMs + widget.controller.lyricsOffsetMs;
        int activeIdx = -1;
        for (int i = 0; i < lyrics.lines.length; i++) {
          if (lyrics.lines[i].startMs <= effectiveMs) {
            activeIdx = i;
          } else {
            break;
          }
        }
        if (activeIdx < 0) return const SizedBox.shrink();

        String cleanLine(int idx) {
          if (idx < 0 || idx >= lyrics.lines.length) return '';
          final l = lyrics.lines[idx];
          if (l.isInstrumentalBreak) return '♪ • • • ♪';
          return l.text.trim();
        }

        final prevText = cleanLine(activeIdx - 1);
        final currText = cleanLine(activeIdx);
        final nextText = cleanLine(activeIdx + 1);
        if (currText.isEmpty && prevText.isEmpty && nextText.isEmpty) {
          return const SizedBox.shrink();
        }

        final textAlign = posPref == 'right'
            ? TextAlign.right
            : (posPref == 'left' ? TextAlign.left : TextAlign.center);
        final crossAlign = posPref == 'right'
            ? CrossAxisAlignment.end
            : (posPref == 'left' ? CrossAxisAlignment.start : CrossAxisAlignment.center);

        final lyricFlow = IgnorePointer(
          key: Key('mv_lyrics_overlay_$posPref'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              final slide = Tween<Offset>(
                begin: const Offset(0, 0.22),
                end: Offset.zero,
              ).animate(animation);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(position: slide, child: child),
              );
            },
            child: Column(
              key: ValueKey('mv_lyric_line_$activeIdx'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: crossAlign,
              children: [
                if (prevText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      prevText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: textAlign,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: widget.isFullscreen ? 13.5 : 11.0,
                        fontWeight: FontWeight.w500,
                        height: 1.22,
                        shadows: const [
                          Shadow(color: Colors.black, blurRadius: 8),
                        ],
                      ),
                    ),
                  ),
                Text(
                  currText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: widget.isFullscreen ? 20.0 : 15.0,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                    letterSpacing: -0.25,
                    shadows: [
                      const Shadow(color: Colors.black, blurRadius: 12),
                      Shadow(color: accent.withValues(alpha: 0.65), blurRadius: 16),
                    ],
                  ),
                ),
                if (nextText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      nextText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: textAlign,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.56),
                        fontSize: widget.isFullscreen ? 13.5 : 11.0,
                        fontWeight: FontWeight.w500,
                        height: 1.22,
                        shadows: const [
                          Shadow(color: Colors.black, blurRadius: 8),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );

        return Positioned(
          left: 20,
          right: 20,
          bottom: _showOverlay ? 88 : 22,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.isFullscreen ? 620 : 420,
              ),
              child: lyricFlow,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCenterTransport() {
    final posMs = widget.controller.positionMs;
    final durMs = widget.controller.durationMs;
    if (widget.isTvMode) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildTvCircleButton(
              icon: Icons.replay_10_rounded,
              label: 'Rewind 10 seconds',
              iconSize: 32,
              padding: 14,
              onPressed: () {
                _resetHideOverlayTimer();
                seekToMs((posMs - 10000).clamp(0, durMs > 0 ? durMs : posMs));
              },
            ),
            const SizedBox(width: 24),
            _buildTvCircleButton(
              autofocus: true,
              icon: widget.controller.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              label: widget.controller.isPlaying ? 'Pause' : 'Play',
              iconSize: 44,
              padding: 18,
              active: true,
              onPressed: () {
                _resetHideOverlayTimer();
                togglePlayPause();
              },
            ),
            const SizedBox(width: 24),
            _buildTvCircleButton(
              icon: Icons.forward_10_rounded,
              label: 'Forward 10 seconds',
              iconSize: 32,
              padding: 14,
              onPressed: () {
                _resetHideOverlayTimer();
                seekToMs(
                    (posMs + 10000).clamp(0, durMs > 0 ? durMs : posMs + 10000));
              },
            ),
          ],
        ),
      );
    }
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.black.withValues(alpha: 0.55),
            shape: const CircleBorder(),
            child: IconButton(
              icon: const Icon(Icons.replay_10_rounded,
                  color: Colors.white, size: 28),
              onPressed: () {
                _resetHideOverlayTimer();
                seekToMs((posMs - 10000).clamp(0, durMs > 0 ? durMs : posMs));
              },
            ),
          ),
          const SizedBox(width: 18),
          Material(
            color: Colors.black.withValues(alpha: 0.68),
            shape: const CircleBorder(),
            child: IconButton(
              iconSize: 40,
              icon: Icon(
                widget.controller.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                color: Colors.white,
              ),
              onPressed: () {
                _resetHideOverlayTimer();
                togglePlayPause();
              },
            ),
          ),
          const SizedBox(width: 18),
          Material(
            color: Colors.black.withValues(alpha: 0.55),
            shape: const CircleBorder(),
            child: IconButton(
              icon: const Icon(Icons.forward_10_rounded,
                  color: Colors.white, size: 28),
              onPressed: () {
                _resetHideOverlayTimer();
                seekToMs(
                    (posMs + 10000).clamp(0, durMs > 0 ? durMs : posMs + 10000));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(VideoPlayerController vc) {
    if (!widget.isFullscreen && !_showSyncControls) {
      return const SizedBox.shrink();
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        left: widget.isFullscreen,
        right: widget.isFullscreen,
        bottom: widget.isFullscreen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.8,
              ),
            ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_showSyncControls)
              Row(
                children: [
                  const Text('A/V Offset',
                      style: TextStyle(color: Colors.white70, fontSize: 11)),
                  Expanded(
                    child: Slider(
                      value: AppSettings().videoAvSyncOffsetMs.toDouble(),
                      min: -500,
                      max: 500,
                      divisions: 40,
                      activeColor: ArgonColors.argonCyan,
                      onChanged: (v) {
                        _resetHideOverlayTimer();
                        AppSettings().setVideoAvSyncOffsetMs(v.round());
                        setState(() {});
                      },
                      onChangeEnd: (_) {
                        unawaited(_syncVideoToAudioClock(
                          forceSeekMs: widget.controller.positionMs,
                        ));
                      },
                    ),
                  ),
                  Text('${AppSettings().videoAvSyncOffsetMs} ms',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            if (widget.isFullscreen)
              ValueListenableBuilder<int>(
                valueListenable: widget.controller.positionNotifier,
                builder: (context, livePosMs, _) {
                  final ctrlDur = widget.controller.durationMs;
                  final vcDur = vc.value.duration.inMilliseconds;
                  final durMs = (ctrlDur > 0 && vcDur > 0)
                      ? ((livePosMs > ctrlDur || (vcDur - ctrlDur).abs() < 90000) && vcDur > ctrlDur
                          ? vcDur
                          : ctrlDur)
                      : (vcDur > 0 ? vcDur : ctrlDur);
                  final posMs = _scrubProgress != null && durMs > 0
                      ? (_scrubProgress! * durMs).round()
                      : livePosMs.clamp(0, durMs > 0 ? durMs : 86400000);
                  final sliderVal = _scrubProgress ??
                      (durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0);
                  return Row(
                    children: [
                      Text(_fmtMs(posMs),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11)),
                      Expanded(
                        child: SizedBox(
                          height: 26,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.8,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
                              activeTrackColor: ArgonColors.argonCyan,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: Colors.white,
                            ),
                            child: Slider(
                              value: sliderVal,
                              onChanged: (v) {
                                _resetHideOverlayTimer();
                                setState(() => _scrubProgress = v);
                              },
                              onChangeEnd: (v) {
                                setState(() => _scrubProgress = null);
                                if (durMs > 0) seekToMs((v * durMs).toInt());
                              },
                            ),
                          ),
                        ),
                      ),
                      Text(_fmtMs(durMs),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11)),
                      if (widget.onBackToSong != null) ...[
                        const SizedBox(width: 8),
                        if (widget.isTvMode)
                          TvFocusableTile(
                            enableParallax: false,
                            accent: ArgonTheme.of(context).accent,
                            backgroundColor: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            semanticLabel: 'Switch to Song Audio',
                            onPressed: widget.onBackToSong!,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.music_note_rounded, size: 16, color: Colors.white),
                                  SizedBox(width: 6),
                                  Text(
                                    'Song Audio',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.music_note_rounded,
                                size: 15, color: Colors.white),
                            label: const Text('Song',
                                style:
                                    TextStyle(color: Colors.white, fontSize: 11)),
                            onPressed: widget.onBackToSong,
                          ),
                      ],
                    ],
                  );
                },
              ),
          ],
        ),
          ),
        ),
      ),
    );
  }
}
