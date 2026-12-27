import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../widgets/remote/phone_remote_sheet.dart';
import '../../core/database/app_database.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/audio_engine/audio_bookmark_service.dart';
import '../../domain/models/genre_models.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../../domain/recommendations/personalized_mix_service.dart';
import '../../domain/search/search_relevance_ranker.dart';
import '../../domain/video/video_stream_resolver.dart';
import '../controllers/player_controller.dart';
import '../screens/artist_screen.dart';
import '../screens/detail_screen.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../screens/genre_screen.dart';
import '../screens/genre_universe_screen.dart';
import '../shell/page_transition.dart';
import '../widgets/player/music_video_player_widget.dart';
import 'tv_focus_widgets.dart';
import 'tv_kinetic_ambient.dart';
import 'tv_mode_chooser.dart';
import 'tv_now_playing_stage.dart';
import 'tv_search_view.dart';
import 'tv_settings_view.dart';

/// Focused preview descriptor shown in Minimalist mode's quiet dynamic header.
class _TvFocusedPreview {
  final String title;
  final String subtitle;
  final String? coverUrl;

  const _TvFocusedPreview({
    required this.title,
    required this.subtitle,
    this.coverUrl,
  });
}

/// Complete 10-foot Android TV / Google TV D-Pad Shell for ArgonMusic.
/// Supports two distinct visual presentations sharing one unified TV core:
/// 1. Minimalist Focus (auto-fading slim rail, quiet focused header, spring parallax & dimmed neighbours)
/// 2. Editorial Studio (magazine Cover Story, numbered features, editorial palettes & pull-quote lyrics)
/// Plus Kinetic Motion ambient display (with OLED burn-in drift), encrypted local Phone Pairing,
/// voice search intent, long-press context menus, adaptive low-end GPU quality, and zero focus traps.
class TvShell extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback? onExitTvMode;
  final bool showFirstRunChooser;

  const TvShell({
    super.key,
    required this.controller,
    this.onExitTvMode,
    this.showFirstRunChooser = false,
  });

  @override
  State<TvShell> createState() => TvShellState();
}

class TvShellState extends State<TvShell> with WidgetsBindingObserver {
  // 0:Home 1:Search 2:Explore 3:Library 4:Now Playing 5:Music Video 6:Settings
  // (All Mixes live inside the redesigned Home page cleanly without a separate Mixes nav item.)
  int _selectedNav = 0;
  bool _isLoadingHome = true;
  String? _homeError;
  bool _isForeground = true;
  bool _wakeLockActive = false;
  bool _hasMusicVideo = false;
  bool _isTvVideoFullscreen = false;
  bool _showAmbientIdle = false;
  bool _showModeChooser = false;
  bool _railHasFocus = true;
  String? _probedTrackKey;

  // Cached structural player snapshot so 250ms position ticks never rebuild the TV shell
  String? _lastKnownTrackId;
  bool _lastKnownPlaying = false;
  int _lastKnownQueueLen = 0;
  String _lastKnownPlaybackState = '';

  List<HomeSection> _homeSections = [];
  List<Track> _recentTracks = [];
  List<Track> _likedTracks = [];
  List<LocalPlaylist> _playlists = [];
  List<GenreItem> _genres = YouTubeMusicProvider.staticGenreCatalog;

  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String? _searchError;
  SearchResults? _searchResults;
  SearchTopResult? _topResult;
  String? _activeSearchQuery;

  final TvFocusMemory _focusMemory = TvFocusMemory();
  final TvAdaptiveQualityController _adaptiveQuality = TvAdaptiveQualityController();
  final List<FocusNode> _navFocusNodes = List.generate(7, (_) => FocusNode());
  final FocusScopeNode _contentFocusScope = FocusScopeNode();
  final Map<String, int?> _activeRowFocusIndex = {};

  _TvFocusedPreview? _focusedPreview;
  Timer? _idleTimer;

  @visibleForTesting
  bool get isWakeLockRequestedForTesting => _wakeLockActive;

  @visibleForTesting
  int get selectedNavForTesting => _selectedNav;

  @visibleForTesting
  bool get isAmbientIdleForTesting => _showAmbientIdle;

  @visibleForTesting
  TvFocusMemory get focusMemoryForTesting => _focusMemory;

  ArgonThemeData get theme => ArgonTheme.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    AppSettings().addListener(_onSettingsChanged);
    _adaptiveQuality.attach();
    _showModeChooser = widget.showFirstRunChooser && !AppSettings().tvModeChosen;
    _lockLandscapeIfAndroidTv();
    _syncWakeLock();
    _lastKnownTrackId = widget.controller.currentTrack?.id;
    _lastKnownPlaying = widget.controller.isPlaying;
    _lastKnownQueueLen = widget.controller.queue.length;
    _lastKnownPlaybackState = widget.controller.playbackState;
    _probeVideoAvailability(widget.controller.currentTrack);
    _loadInitialData();
    _checkSystemSearchIntent();
    _resetIdleTimer();
  }

  @override
  void didUpdateWidget(covariant TvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showFirstRunChooser &&
        !oldWidget.showFirstRunChooser &&
        !AppSettings().tvModeChosen &&
        !_showModeChooser) {
      setState(() => _showModeChooser = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    AppSettings().removeListener(_onSettingsChanged);
    _idleTimer?.cancel();
    _adaptiveQuality.dispose();
    _searchController.dispose();
    _contentFocusScope.dispose();
    for (final n in _navFocusNodes) {
      n.dispose();
    }
    _setWakeLock(false);
    super.dispose();
  }

  void _onSettingsChanged() {
    _resetIdleTimer();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextFg = state == AppLifecycleState.resumed;
    if (nextFg != _isForeground) {
      _isForeground = nextFg;
      _adaptiveQuality.setPaused(!nextFg);
      _syncWakeLock();
      if (!nextFg) {
        _idleTimer?.cancel();
      } else {
        _resetIdleTimer();
        _checkSystemSearchIntent();
      }
    }
  }

  Future<void> _checkSystemSearchIntent() async {
    final pendingQuery = await SystemIntegrationService.instance.consumePendingSearchQuery();
    if (!mounted || pendingQuery == null || pendingQuery.isEmpty) return;
    _searchController.text = pendingQuery;
    setState(() => _selectedNav = 1);
    unawaited(_performSearch(pendingQuery));
  }

  void _lockLandscapeIfAndroidTv() {
    if (Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]));
    }
  }

  void _setWakeLock(bool enabled) {
    if (_wakeLockActive == enabled) return;
    _wakeLockActive = enabled;
    unawaited(SystemIntegrationService.instance.setKeepScreenOn(enabled));
  }

  void _syncWakeLock() {
    final shouldKeepAwake = _isForeground && widget.controller.isPlaying;
    _setWakeLock(shouldKeepAwake);
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (!_isForeground || _showAmbientIdle) return;
    final delaySec = AppSettings().tvIdleDelaySeconds;
    if (delaySec <= 0 || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _idleTimer = Timer(Duration(seconds: delaySec), () {
      if (mounted &&
          _isForeground &&
          widget.controller.isPlaying &&
          _selectedNav != 4 &&
          _selectedNav != 5 &&
          !_showModeChooser) {
        setState(() => _showAmbientIdle = true);
      }
    });
  }

  void _onUserActivity() {
    if (_showAmbientIdle && mounted) {
      setState(() => _showAmbientIdle = false);
    }
    _resetIdleTimer();
  }

  void _onControllerChanged() {
    _syncWakeLock();
    _probeVideoAvailability(widget.controller.currentTrack);
    if (!widget.controller.isPlaying && _showAmbientIdle) {
      _showAmbientIdle = false;
    }
    _resetIdleTimer();

    final curTrackId = widget.controller.currentTrack?.id;
    final curPlaying = widget.controller.isPlaying;
    final curQueueLen = widget.controller.queue.length;
    final curPbState = widget.controller.playbackState;
    if (curTrackId != _lastKnownTrackId ||
        curPlaying != _lastKnownPlaying ||
        curQueueLen != _lastKnownQueueLen ||
        curPbState != _lastKnownPlaybackState) {
      _lastKnownTrackId = curTrackId;
      _lastKnownPlaying = curPlaying;
      _lastKnownQueueLen = curQueueLen;
      _lastKnownPlaybackState = curPbState;
      if (mounted) setState(() {});
    }
  }

  Future<void> _probeVideoAvailability(Track? track) async {
    if (track == null) {
      if (_hasMusicVideo || _probedTrackKey != null) {
        _probedTrackKey = null;
        if (mounted) setState(() => _hasMusicVideo = false);
      }
      return;
    }
    final key = '${track.id}_${track.title}_${track.artistName}';
    if (_probedTrackKey == key) return;
    _probedTrackKey = key;
    if (track.musicVideoType == 'MUSIC_VIDEO_TYPE_OMV' ||
        track.musicVideoType == 'MUSIC_VIDEO_TYPE_UGC') {
      if (mounted) setState(() => _hasMusicVideo = true);
      return;
    }
    final resolved = await VideoStreamResolver().probeVideoAvailability(
      videoId: track.id,
      title: track.title,
      artist: track.artistName,
      trackDurationMs: track.durationMs,
      musicVideoType: track.musicVideoType,
    );
    if (!mounted || _probedTrackKey != key) return;
    setState(() => _hasMusicVideo = resolved != null);
  }

  Future<void> _loadInitialData() async {
    if (mounted) {
      setState(() {
        _isLoadingHome = true;
        _homeError = null;
      });
    }
    try {
      final isFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');
      final likedFuture = widget.controller.database.getAllLikedTracks();
      final playlistsFuture = widget.controller.database.getAllPlaylists();
      final recentFuture =
          widget.controller.database.getPreviouslyListenedEvents(limit: 16);
      final genresFuture = isFlutterTest
          ? Future.value(<GenreItem>[])
          : widget.controller
              .getMoodsAndGenres()
              .timeout(const Duration(seconds: 6), onTimeout: () => <GenreItem>[]);
      final feedFuture = isFlutterTest
          ? Future.value(const HomeFeed())
          : widget.controller.repository
              .unifiedHomeFeed()
              .timeout(const Duration(seconds: 10), onTimeout: () => const HomeFeed());

      final likedRows = await likedFuture;
      final playlists = await playlistsFuture;
      final recentEvents = await recentFuture;
      final genres = await genresFuture;
      final feed = await feedFuture;

      if (!mounted) return;
      setState(() {
        _likedTracks = likedRows
            .map(
              (r) => Track(
                id: r.trackId,
                title: r.title,
                artistName: r.artistName,
                albumName: r.albumName,
                coverUrl: r.coverUrl,
                durationMs: r.durationMs,
                sourceProviderId: r.sourceProviderId,
              ),
            )
            .toList();
        _playlists = playlists;
        _recentTracks = recentEvents
            .map(
              (e) => Track(
                id: e.trackId,
                title: e.title,
                artistName: e.artistName,
                albumName: e.albumName ?? '',
                coverUrl: e.coverUrl,
                durationMs: e.durationMs,
                sourceProviderId: e.sourceProviderId,
              ),
            )
            .toList();
        if (genres.isNotEmpty) {
          _genres = genres;
        }
        _homeSections = feed.sections;
        _isLoadingHome = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingHome = false;
          _homeError = 'Could not load Home feed. Check your network connection and retry.';
        });
      }
    }
  }

  Future<void> _performSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _isSearching = true;
      _searchError = null;
      _activeSearchQuery = trimmed;
    });
    try {
      final res = await widget.controller.repository.unifiedSearch(trimmed);
      if (!mounted) return;
      final top = SearchRelevanceRanker.pickTopResult(trimmed, res);
      setState(() {
        _searchResults = res;
        _topResult = top;
        _isSearching = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSearching = false;
          _searchError = 'Search request failed. Check your connection and press Retry.';
        });
      }
    }
  }

  void _openArtist(Artist artist) {
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => ArtistScreen(
          controller: widget.controller,
          artist: artist,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  void _openAlbum(Album album) {
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => DetailScreen(
          controller: widget.controller,
          item: album,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  void _openPlaylist(Playlist playlist) {
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => DetailScreen(
          controller: widget.controller,
          item: playlist,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  void _openGenre(GenreItem genre) {
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => GenreScreen(
          controller: widget.controller,
          genreTitle: genre.title,
          params: genre.params.isNotEmpty ? genre.params : null,
          initialCoverUrl: genre.thumbnailUrl,
        ),
      ),
    );
  }

  void _openLocalPlaylist(LocalPlaylist lp) {
    _openPlaylist(
      Playlist(
        id: 'local_pl_${lp.id}',
        title: lp.name,
        sourceProviderId: 'local_db',
        description: lp.description,
      ),
    );
  }

  void _showTrackContextMenu(Track tr) {
    final t = theme;
    final m = TvMetrics.fromSize(MediaQuery.of(context).size, largeText: AppSettings().tvLargeText);
    final isLiked = widget.controller.isTrackLikedSync(tr.id);
    showTvContextMenu(
      context,
      theme: t,
      metrics: m,
      title: tr.title,
      subtitle: tr.artistName,
      actions: [
        TvContextAction(
          icon: Icons.play_arrow_rounded,
          label: 'Play Now',
          onSelected: () {
            widget.controller.playTrackItem(tr);
            setState(() => _selectedNav = 4);
          },
        ),
        TvContextAction(
          icon: Icons.queue_play_next_rounded,
          label: 'Play Next',
          onSelected: () => widget.controller.playNext(tr),
        ),
        TvContextAction(
          icon: Icons.playlist_add_rounded,
          label: 'Add to Queue',
          onSelected: () => widget.controller.addToQueue(tr),
        ),
        TvContextAction(
          icon: isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: isLiked ? 'Remove from Liked Songs' : 'Like Song',
          onSelected: () => widget.controller.toggleLikeTrack(tr),
        ),
        if (tr.artistName.isNotEmpty)
          TvContextAction(
            icon: Icons.person_rounded,
            label: 'View Artist (${tr.artistName})',
            onSelected: () => _openArtist(
              Artist(
                id: tr.artistName,
                name: tr.artistName,
                sourceProviderId: tr.sourceProviderId,
              ),
            ),
          ),
        TvContextAction(
          icon: Icons.bookmark_add_rounded,
          label: 'Bookmark Track',
          onSelected: () {
            AudioBookmarkService.instance.addBookmark(
              trackId: tr.id,
              trackTitle: tr.title,
              artist: tr.artistName,
              positionMs: widget.controller.currentTrack?.id == tr.id
                  ? widget.controller.positionMs
                  : 0,
              note: 'Bookmarked on ArgonMusic TV',
            );
          },
        ),
      ],
    );
  }

  void _flipTvMode() {
    _onUserActivity();
    AppSettings().toggleTvInterfaceMode();
    final modeName = AppSettings().isTvEditorialMode
        ? 'Editorial Studio'
        : 'Minimalist Focus';
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.clearSnackBars();
    messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(540, 0, 120, 96),
        backgroundColor: theme.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Text(
          'TV Mode · $modeName',
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _handleBackAction() {
    _onUserActivity();
    if (_showModeChooser) {
      AppSettings().setTvModeChosen(true);
      setState(() => _showModeChooser = false);
      return;
    }
    if (_showAmbientIdle) {
      setState(() => _showAmbientIdle = false);
      return;
    }
    if (_isTvVideoFullscreen) {
      setState(() => _isTvVideoFullscreen = false);
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    final activeRailHasFocus = _navFocusNodes.any((n) => n.hasFocus);
    if (!activeRailHasFocus) {
      setState(() => _railHasFocus = true);
      _navFocusNodes[_selectedNav].requestFocus();
    } else if (_selectedNav != 0) {
      setState(() => _selectedNav = 0);
      _navFocusNodes[0].requestFocus();
    }
  }

  void _preloadAroundFocus(List<dynamic> items, int focusedIndex, int decodePx) {
    if (!mounted || Platform.environment.containsKey('FLUTTER_TEST')) return;
    for (final delta in const [-1, 1, 2]) {
      final idx = focusedIndex + delta;
      if (idx < 0 || idx >= items.length) continue;
      final item = items[idx];
      final url = item is Track
          ? item.coverUrl
          : (item is Album
              ? item.coverUrl
              : (item is Playlist ? item.coverUrl : null));
      if (url != null && url.startsWith('http')) {
        precacheImage(
          ResizeImage(NetworkImage(url), width: decodePx),
          context,
        ).catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final settings = AppSettings();
    final isEditorial = settings.isTvEditorialMode;
    final mq = MediaQuery.of(context);
    final m = TvMetrics.fromSize(mq.size, largeText: settings.tvLargeText);
    final clampedScaler = mq.textScaler.clamp(
      minScaleFactor: 0.9,
      maxScaleFactor: 1.12,
    );

    if (_showModeChooser) {
      return MediaQuery(
        data: mq.copyWith(textScaler: clampedScaler),
        child: TvModeChooserOverlay(
          theme: t,
          metrics: m,
          onSelected: (_) => setState(() => _showModeChooser = false),
        ),
      );
    }

    if (_showAmbientIdle) {
      return MediaQuery(
        data: mq.copyWith(textScaler: clampedScaler),
        child: TvKineticAmbientView(
          theme: t,
          metrics: m,
          controller: widget.controller,
          adaptiveQuality: _adaptiveQuality,
          asBackground: false,
          isVisible: true,
          onDismiss: _onUserActivity,
        ),
      );
    }

    return MediaQuery(
      data: mq.copyWith(textScaler: clampedScaler),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBackAction();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () {
              _onUserActivity();
              widget.controller.togglePlayPause();
            },
            const SingleActivator(LogicalKeyboardKey.mediaPlay): () {
              _onUserActivity();
              unawaited(widget.controller.resume());
            },
            const SingleActivator(LogicalKeyboardKey.mediaPause): () {
              _onUserActivity();
              widget.controller.pause();
            },
            const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () {
              _onUserActivity();
              widget.controller.next();
            },
            const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () {
              _onUserActivity();
              widget.controller.previous();
            },
            const SingleActivator(LogicalKeyboardKey.mediaFastForward): () {
              _onUserActivity();
              widget.controller.seek(widget.controller.positionMs + 10000);
            },
            const SingleActivator(LogicalKeyboardKey.mediaRewind): () {
              _onUserActivity();
              widget.controller.seek(math.max(0, widget.controller.positionMs - 10000));
            },
            const SingleActivator(LogicalKeyboardKey.keyL): () {
              _onUserActivity();
              FullscreenLyricsScreen.show(context, widget.controller);
            },
            const SingleActivator(LogicalKeyboardKey.find): () {
              _onUserActivity();
              setState(() => _selectedNav = 1);
            },
            const SingleActivator(LogicalKeyboardKey.browserSearch): () {
              _onUserActivity();
              setState(() => _selectedNav = 1);
            },
            const SingleActivator(LogicalKeyboardKey.f3): () {
              _onUserActivity();
              setState(() => _selectedNav = 1);
            },
            // Instant remote mode-flip shortcuts (keeps playback, position & tab intact!)
            const SingleActivator(LogicalKeyboardKey.f2): _flipTvMode,
            const SingleActivator(LogicalKeyboardKey.channelUp): _flipTvMode,
            const SingleActivator(LogicalKeyboardKey.keyM, control: true): _flipTvMode,
            const SingleActivator(LogicalKeyboardKey.escape): _handleBackAction,
            const SingleActivator(LogicalKeyboardKey.goBack): _handleBackAction,
          },
          child: Listener(
            onPointerDown: (_) => _onUserActivity(),
            child: Scaffold(
              backgroundColor: t.background,
              body: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isEditorial
                        ? [
                            t.background,
                            Color.lerp(t.background, t.backgroundSecondary, 0.55) ?? t.background,
                          ]
                        : [
                            t.background,
                            Color.lerp(t.background, t.accent, 0.06) ?? t.background,
                          ],
                  ),
                ),
                child: Row(
                  children: [
                    // Hide left sidebar completely on Fullscreen Now Playing (uses floating top bar)
                    // and Fullscreen Music Video so the stage breathes 100% edge-to-edge.
                    if (_selectedNav != 4 && !(_selectedNav == 5 && _isTvVideoFullscreen))
                      _buildTvNavRail(t, m, isEditorial: isEditorial),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: FocusScope(
                              node: _contentFocusScope,
                              child: ArgonPageTransition(
                                pageKey: ValueKey('tv_tab_${_selectedNav}_${settings.tvInterfaceMode}'),
                                child: switch (_selectedNav) {
                                  0 => _buildHomeTab(t, m, isEditorial: isEditorial),
                                  1 => TvSearchView(
                                      theme: t,
                                      metrics: m,
                                      searchController: _searchController,
                                      isSearching: _isSearching,
                                      searchError: _searchError,
                                      searchResults: _searchResults,
                                      topResult: _topResult,
                                      activeSearchQuery: _activeSearchQuery,
                                      onSearch: _performSearch,
                                      onPlayTrack: (tr) {
                                        widget.controller.playTrackItem(tr);
                                        setState(() => _selectedNav = 4);
                                      },
                                      onPlayVideo: (tr) {
                                        widget.controller.playTrackItem(tr);
                                        setState(() {
                                          _selectedNav = 5;
                                          _isTvVideoFullscreen = true;
                                        });
                                      },
                                      onTrackContextMenu: _showTrackContextMenu,
                                      onOpenAlbum: _openAlbum,
                                      onOpenArtist: _openArtist,
                                    ),
                                  2 => _buildExploreTab(t, m, isEditorial: isEditorial),
                                  3 => _buildLibraryTab(t, m, isEditorial: isEditorial),
                                  4 => TvNowPlayingStage(
                                      theme: t,
                                      metrics: m,
                                      controller: widget.controller,
                                      adaptiveQuality: _adaptiveQuality,
                                      hasMusicVideo: _hasMusicVideo,
                                      topBar: _buildFloatingTopNavBar(
                                        t,
                                        m,
                                        isEditorial: isEditorial,
                                      ),
                                      onOpenMusicVideo: () => setState(() {
                                        _selectedNav = 5;
                                        _isTvVideoFullscreen = true;
                                      }),
                                      onOpenAmbient: () =>
                                          setState(() => _showAmbientIdle = true),
                                    ),
                                  5 => _buildMusicVideoTab(t, m),
                                  _ => TvSettingsView(
                                      theme: t,
                                      metrics: m,
                                      controller: widget.controller,
                                      onOpenModeChooser: () =>
                                          setState(() => _showModeChooser = true),
                                      onOpenAmbientPreview: () =>
                                          setState(() => _showAmbientIdle = true),
                                    ),
                                },
                              ),
                            ),
                          ),
                          if (_selectedNav != 4 &&
                              _selectedNav != 5 &&
                              widget.controller.currentTrack != null)
                            _buildTvMiniPlayerBar(t, m),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const List<({IconData icon, String label})> _tvNavItems = [
    (icon: Icons.home_rounded, label: 'Home'),
    (icon: Icons.search_rounded, label: 'Search'),
    (icon: Icons.explore_rounded, label: 'Explore'),
    (icon: Icons.library_music_rounded, label: 'Library'),
    (icon: Icons.album_rounded, label: 'Now Playing'),
    (icon: Icons.ondemand_video_rounded, label: 'Music Video'),
    (icon: Icons.tune_rounded, label: 'Settings'),
  ];

  /// Sleek floating top bar rendered inside Fullscreen Now Playing (inspired by Image 0),
  /// carrying exact `Key('tv_nav_*')` targets so all remote & test navigation works seamlessly.
  Widget _buildFloatingTopNavBar(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    final compact = m.scale < 0.9;
    final track = widget.controller.currentTrack;

    return Container(
      padding: EdgeInsets.fromLTRB(
        m.overscanX,
        compact ? 12 : 18,
        m.overscanX,
        compact ? 6 : 10,
      ),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 185 : 260),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (track != null)
                  ArgonArtworkImage(
                    url: track.coverUrl,
                    width: compact ? 28 : 34,
                    height: compact ? 28 : 34,
                    targetResolution: 96,
                    borderRadius: BorderRadius.circular(7),
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: compact ? 28 : 34,
                      height: compact ? 28 : 34,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(Icons.graphic_eq_rounded, color: t.accent),
                    ),
                  ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    track?.title ?? 'ArgonMusic',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textPrimary.withValues(alpha: 0.92),
                      fontSize: compact ? 13 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: _tvNavItems.take(6).toList().asMap().entries.map((entry) {
                  final idx = entry.key;
                  final item = entry.value;
                  final selected = _selectedNav == idx;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TvFocusableTile(
                      key: Key('tv_nav_${item.label}'),
                      focusNode: _navFocusNodes[idx],
                      selected: selected,
                      enableParallax: false,
                      accent: t.accent,
                      borderRadius: BorderRadius.circular(18),
                      backgroundColor: selected
                          ? Colors.white.withValues(alpha: 0.16)
                          : Colors.transparent,
                      semanticLabel: '${item.label} tab',
                      onPressed: () {
                        _onUserActivity();
                        setState(() => _selectedNav = idx);
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 10 : 14,
                          vertical: compact ? 7 : 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.icon,
                              size: compact ? 16 : 18,
                              color: selected ? t.accent : t.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              item.label,
                              style: TextStyle(
                                fontSize: compact ? 12 : 14,
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                color: selected ? t.textPrimary : t.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          const SizedBox(width: 8),
          TvFocusableTile(
            key: const Key('tv_mode_flip_btn'),
            accent: t.accent,
            enableParallax: false,
            borderRadius: BorderRadius.circular(18),
            backgroundColor: Colors.white.withValues(alpha: 0.10),
            semanticLabel: 'Flip between Minimalist and Editorial Studio mode',
            onPressed: _flipTvMode,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 7 : 9,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isEditorial ? Icons.auto_awesome_mosaic_rounded : Icons.menu_book_rounded,
                    size: 16,
                    color: t.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isEditorial ? 'Studio' : 'Minimal',
                    style: TextStyle(
                      fontSize: compact ? 11.5 : 13,
                      fontWeight: FontWeight.w700,
                      color: t.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          TvFocusableTile(
            key: const Key('tv_nav_Settings'),
            focusNode: _navFocusNodes[6],
            selected: _selectedNav == 6,
            accent: t.accent,
            enableParallax: false,
            borderRadius: BorderRadius.circular(20),
            backgroundColor: Colors.white.withValues(alpha: 0.10),
            semanticLabel: 'Settings tab',
            onPressed: () {
              _onUserActivity();
              setState(() => _selectedNav = 6);
            },
            child: Padding(
              padding: EdgeInsets.all(compact ? 7 : 9),
              child: Icon(Icons.settings_rounded, size: compact ? 18 : 20, color: t.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTvNavRail(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    final compact = m.scale < 0.9;
    final bool slimCollapsed = !isEditorial && !_railHasFocus;
    final double width = slimCollapsed ? m.railCollapsedWidth : m.railWidth;

    return Focus(
      canRequestFocus: false,
      onFocusChange: (hasFocus) {
        if (mounted && _railHasFocus != hasFocus) {
          setState(() => _railHasFocus = hasFocus);
        }
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _onUserActivity();
          _contentFocusScope.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedOpacity(
        opacity: slimCollapsed ? 0.72 : 1.0,
        duration: AppSettings().reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        child: AnimatedContainer(
          duration: AppSettings().reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: width,
          decoration: BoxDecoration(
            color: t.backgroundSecondary.withValues(alpha: slimCollapsed ? 0.78 : 0.94),
            border: Border(right: BorderSide(color: t.borderSubtle)),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: slimCollapsed ? 10 : (compact ? 14 : 18),
            vertical: compact ? 14 : m.overscanY,
          ),
          child: FocusTraversalGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: slimCollapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/images/logo.png',
                        width: compact ? 34 : 40,
                        height: compact ? 34 : 40,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: compact ? 34 : 40,
                          height: compact ? 34 : 40,
                          color: t.accent,
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            color: t.playButtonForeground,
                          ),
                        ),
                      ),
                    ),
                    if (!slimCollapsed) ...[
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ArgonMusic',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              style: TextStyle(
                                fontFamily: isEditorial
                                    ? ArgonTypography.displayFontFamily
                                    : ArgonTypography.fontFamily,
                                color: t.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: compact ? 16 : 19,
                              ),
                            ),
                            Text(
                              isEditorial ? 'TV STUDIO' : 'ARGON TV',
                              maxLines: 1,
                              style: TextStyle(
                                color: t.accent,
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: compact ? 14 : 20),

                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: _tvNavItems.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final selected = _selectedNav == idx;
                      return Padding(
                        padding: EdgeInsets.only(bottom: compact ? 3 : 6),
                        child: TvFocusableTile(
                          key: Key('tv_nav_${item.label}'),
                          focusNode: _navFocusNodes[idx],
                          autofocus: idx == 0,
                          selected: selected,
                          enableParallax: false,
                          accent: t.accent,
                          borderRadius: BorderRadius.circular(12),
                          backgroundColor: selected
                              ? t.navSelectedBackground
                              : Colors.transparent,
                          semanticLabel: '${item.label} tab',
                          onPressed: () {
                            _onUserActivity();
                            setState(() => _selectedNav = idx);
                          },
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: slimCollapsed ? 8 : (compact ? 11 : 14),
                              vertical: compact ? 8 : 11,
                            ),
                            child: Row(
                              mainAxisAlignment: slimCollapsed
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.start,
                              children: [
                                Icon(
                                  item.icon,
                                  size: compact ? 20 : 23,
                                  color: selected ? t.accent : t.textSecondary,
                                ),
                                if (!slimCollapsed) ...[
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: compact ? 13.5 : (m.bodyFontSize * 0.78).clamp(14.0, 22.0),
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: selected
                                            ? t.textPrimary
                                            : t.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                if (!slimCollapsed) ...[
                  TvFocusableTile(
                    key: const Key('tv_phone_remote_btn'),
                    accent: t.accent,
                    enableParallax: false,
                    borderRadius: BorderRadius.circular(11),
                    backgroundColor: t.surfaceCard,
                    semanticLabel: 'Open Phone Remote QR Code',
                    onPressed: () => PhoneRemoteSheet.show(
                      context,
                      controller: widget.controller,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: compact ? 7 : 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.phonelink_rounded,
                            size: compact ? 16 : 18,
                            color: t.accent,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              'Phone Remote',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 12.5 : 14,
                                fontWeight: FontWeight.w700,
                                color: t.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TvFocusableTile(
                    key: const Key('tv_mode_flip_btn'),
                    accent: t.accent,
                    enableParallax: false,
                    borderRadius: BorderRadius.circular(11),
                    backgroundColor: t.surfaceCard,
                    semanticLabel: 'Flip between Minimalist and Editorial Studio mode',
                    onPressed: _flipTvMode,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: compact ? 7 : 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isEditorial ? Icons.auto_awesome_mosaic_rounded : Icons.menu_book_rounded,
                            size: compact ? 16 : 18,
                            color: t.accent,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              isEditorial ? 'Minimalist' : 'Editorial',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 12.5 : 14,
                                fontWeight: FontWeight.w700,
                                color: t.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.onExitTvMode != null) ...[
                    const SizedBox(height: 6),
                    TvFocusableTile(
                      accent: t.accent,
                      enableParallax: false,
                      borderRadius: BorderRadius.circular(11),
                      backgroundColor: t.surfaceCard,
                      semanticLabel: 'Exit TV Mode to Standard UI',
                      onPressed: widget.onExitTvMode!,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: compact ? 7 : 10,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.devices_rounded, size: compact ? 16 : 18, color: t.textSecondary),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Standard UI',
                                style: TextStyle(
                                  fontSize: compact ? 12.5 : 14,
                                  color: t.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== HOME TAB (MINIMALIST vs EDITORIAL STUDIO) ====================

  Widget _buildHomeTab(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    final current = widget.controller.currentTrack;
    final heroTrack = current ??
        (_recentTracks.isNotEmpty
            ? _recentTracks.first
            : (_homeSections
                .expand((s) => s.items)
                .whereType<Track>()
                .firstOrNull));

    if (_homeError != null && _homeSections.isEmpty && _recentTracks.isEmpty) {
      return TvEmptyErrorState(
        theme: t,
        metrics: m,
        icon: Icons.cloud_off_rounded,
        title: 'Home Feed Offline',
        message: _homeError!,
        retryLabel: 'Retry Home Feed',
        onRetry: _loadInitialData,
      );
    }

    int issueIdx = 1;
    String nextIssue() => '0${issueIdx++}';

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(vertical: m.overscanY),
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: m.overscanX),
              child: isEditorial
                  ? _buildEditorialCoverStory(t, m, heroTrack)
                  : _buildMinimalistFeaturedHeader(t, m, heroTrack),
            ),
            const SizedBox(height: 24),
            if (_recentTracks.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: m.overscanX),
                child: TvShelfHeader(
                  title: 'Previously Listened',
                  eyebrow: isEditorial ? 'RECENT ROTATION' : '${_recentTracks.length} tracks',
                  issueNumber: isEditorial ? nextIssue() : null,
                  color: t.textPrimary,
                  accentColor: t.accent,
                  fontSize: m.shelfTitleSize,
                  editorial: isEditorial,
                ),
              ),
              const SizedBox(height: 12),
              _buildHorizontalShelf(t, m, 'home_recent', _recentTracks, isEditorial: isEditorial),
              const SizedBox(height: 24),
            ],
            Padding(
              padding: EdgeInsets.symmetric(horizontal: m.overscanX),
              child: TvShelfHeader(
                title: 'Personalized Mixes',
                eyebrow: isEditorial ? 'CURATED MIXES' : 'All your personal mixes',
                issueNumber: isEditorial ? nextIssue() : null,
                color: t.textPrimary,
                accentColor: t.accent,
                fontSize: m.shelfTitleSize,
                editorial: isEditorial,
              ),
            ),
            const SizedBox(height: 12),
            _buildTvMixesShelf(t, m, isEditorial: isEditorial),
            const SizedBox(height: 24),
            if (_isLoadingHome && _homeSections.isEmpty) ...[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: m.overscanX),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TvShelfHeader(
                      title: 'Loading Your Feed…',
                      color: t.textSecondary,
                      fontSize: m.shelfTitleSize,
                      editorial: isEditorial,
                    ),
                    const SizedBox(height: 14),
                    TvSkeletonRow(theme: t, metrics: m),
                  ],
                ),
              ),
            ] else
              ..._homeSections.take(7).toList().asMap().entries.map((entry) {
                final sIdx = entry.key;
                final sec = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: m.overscanX),
                        child: TvShelfHeader(
                          title: sec.title,
                          issueNumber: isEditorial ? nextIssue() : null,
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize,
                          editorial: isEditorial,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildHorizontalShelf(
                        t,
                        m,
                        'home_sec_$sIdx',
                        sec.items,
                        isEditorial: isEditorial,
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  /// Redesigned Home Featured Header: shows NOW PLAYING only for the active song,
  /// and FOCUSED PREVIEW when hovering/browsing shelf items.
  Widget _buildMinimalistFeaturedHeader(
    ArgonThemeData t,
    TvMetrics m,
    Track? heroTrack,
  ) {
    final compact = m.scale < 0.9;
    final preview = _focusedPreview;
    final current = widget.controller.currentTrack;
    final showingCurrentPlaying = current != null && preview == null;
    final String title = preview?.title ?? heroTrack?.title ?? 'ArgonMusic TV';
    final String subtitle = preview?.subtitle ??
        heroTrack?.artistName ??
        'High-fidelity listening crafted for the living room';
    final String eyebrow = showingCurrentPlaying
        ? 'NOW PLAYING'
        : (preview != null ? 'SELECTED ITEM' : 'FEATURED');
    final String? cover = preview?.coverUrl ?? heroTrack?.coverUrl;
    final artSize = compact ? 104.0 : 138.0;

    return ClipRRect(
      key: const Key('tv_cinematic_spotlight_hero'),
      borderRadius: BorderRadius.circular(24),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: t.accent.withValues(alpha: 0.28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.34),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Crossfading full-bleed blurred ambient artwork (Cinema/Streaming TV inspired)
            if (cover != null)
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  child: ImageFiltered(
                    key: ValueKey('tv_hero_bg_$cover'),
                    imageFilter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
                    child: Opacity(
                      opacity: 0.36,
                      child: ArgonArtworkImage(
                        url: cover,
                        fit: BoxFit.cover,
                        targetResolution: 320,
                        showGlassBorder: false,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      t.surfaceCard.withValues(alpha: 0.84),
                      t.backgroundSecondary.withValues(alpha: 0.68),
                      t.accent.withValues(alpha: 0.16),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 22 : 30,
                vertical: compact ? 18 : 26,
              ),
              child: Row(
                children: [
                  if (cover != null) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: ArgonArtworkImage(
                        url: cover,
                        width: artSize,
                        height: artSize,
                        targetResolution: 360,
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    SizedBox(width: compact ? 20 : 28),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: t.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: t.accent.withValues(alpha: 0.42)),
                          ),
                          child: Text(
                            eyebrow,
                            style: TextStyle(
                              color: t.accent,
                              fontSize: compact ? 10 : m.captionFontSize * 0.80,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: compact ? 26 : m.heroTitleSize * 1.02,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: compact ? 14 : m.bodyFontSize * 0.86,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (heroTrack != null) ...[
                    const SizedBox(width: 14),
                    TvFocusableTile(
                      accent: t.accent,
                      backgroundColor: t.accent,
                      borderRadius: BorderRadius.circular(24),
                      semanticLabel: 'Play or Open Now Playing Stage',
                      onPressed: () {
                        if (widget.controller.currentTrack?.id != heroTrack.id) {
                          widget.controller.playTrackItem(heroTrack);
                        }
                        setState(() => _selectedNav = 4);
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 18 : 22,
                          vertical: compact ? 10 : 13,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.controller.isPlaying
                                  ? Icons.graphic_eq_rounded
                                  : Icons.play_arrow_rounded,
                              color: t.playButtonForeground,
                              size: compact ? 20 : 24,
                            ),
                    const SizedBox(width: 7),
                    Text(
                      widget.controller.currentTrack != null ? 'Now Playing' : 'Play',
                      style: TextStyle(
                        color: t.playButtonForeground,
                        fontWeight: FontWeight.w900,
                        fontSize: compact ? 13.5 : m.titleFontSize * 0.88,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
            ),
          ],
        ),
      ),
    );
  }

  /// PART 5: Editorial Studio Cover Story hero spread on Home.
  Widget _buildEditorialCoverStory(
    ArgonThemeData t,
    TvMetrics m,
    Track? heroTrack,
  ) {
    final title = heroTrack?.title ?? 'The Living-Room Listening Issue';
    final artist = heroTrack?.artistName ?? 'ArgonMusic Editorial Studio';

    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: t.surfaceCard.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: t.borderLight, width: 1.4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (heroTrack != null) ...[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                border: Border.all(color: t.accent.withValues(alpha: 0.55)),
              ),
              child: ArgonArtworkImage(
                url: heroTrack.coverUrl,
                width: 172,
                height: 172,
                targetResolution: 380,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 28),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'COVER STORY  ·  ISSUE 01',
                      style: TextStyle(
                        color: t.accent,
                        fontSize: m.captionFontSize * 0.88,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.2,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Container(height: 1, color: t.accent.withValues(alpha: 0.35)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    color: t.textPrimary,
                    fontSize: m.heroTitleSize * 1.05,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  heroTrack != null && heroTrack.albumName.isNotEmpty
                      ? '$artist  —  ${heroTrack.albumName}'
                      : artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    fontStyle: FontStyle.italic,
                    color: t.textSecondary,
                    fontSize: m.bodyFontSize * 0.9,
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    if (heroTrack != null)
                      TvFocusableTile(
                        accent: t.accent,
                        tvStyle: 'editorial_studio',
                        backgroundColor: t.accent,
                        borderRadius: BorderRadius.circular(8),
                        onPressed: () {
                          if (widget.controller.currentTrack?.id != heroTrack.id) {
                            widget.controller.playTrackItem(heroTrack);
                          }
                          setState(() => _selectedNav = 4);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                          child: Text(
                            'Play Feature',
                            style: TextStyle(
                              color: t.playButtonForeground,
                              fontWeight: FontWeight.w900,
                              fontSize: m.titleFontSize * 0.86,
                            ),
                          ),
                        ),
                      ),
                    TvFocusableTile(
                      accent: t.accent,
                      tvStyle: 'editorial_studio',
                      backgroundColor: t.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                      onPressed: () => setState(() => _selectedNav = 2),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Text(
                          'Genre Spread',
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: m.titleFontSize * 0.86,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalShelf(
    ArgonThemeData t,
    TvMetrics m,
    String rowId,
    List<dynamic> items, {
    required bool isEditorial,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final focusedIdx = _activeRowFocusIndex[rowId];

    return TvFocusRowScope(
      focusedIndex: focusedIdx,
      child: SizedBox(
        height: m.cardHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: m.overscanX),
          itemCount: items.length.clamp(0, 18),
          separatorBuilder: (_, _) => const SizedBox(width: 20),
          itemBuilder: (_, idx) {
            final item = items[idx];
            final String title;
            final String subtitle;
            final String? coverUrl;
            final VoidCallback onTap;
            VoidCallback? onLongPress;

            if (item is Track) {
              title = item.title;
              subtitle = item.artistName;
              coverUrl = item.coverUrl;
              onTap = () {
                widget.controller.playTrackItem(item);
                setState(() => _selectedNav = 4);
              };
              onLongPress = () => _showTrackContextMenu(item);
            } else if (item is Album) {
              title = item.title;
              subtitle = item.artistName;
              coverUrl = item.coverUrl;
              onTap = () => _openAlbum(item);
            } else if (item is Playlist) {
              title = item.title;
              subtitle = item.description ?? 'Playlist';
              coverUrl = item.coverUrl;
              onTap = () => _openPlaylist(item);
            } else if (item is Artist) {
              title = item.name;
              subtitle = 'Artist';
              coverUrl = item.avatarUrl;
              onTap = () => _openArtist(item);
            } else {
              return const SizedBox.shrink();
            }

            return TvFocusableTile(
              accent: t.accent,
              backgroundColor: isEditorial
                  ? t.surfaceCard
                  : t.surfaceCard.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(16),
              rowIndex: idx,
              enableParallax: _adaptiveQuality.allowParallax,
              semanticLabel: '$title by $subtitle',
              onFocusChange: (focused) {
                if (!mounted) return;
                if (focused) {
                  _onUserActivity();
                  _focusMemory.recordRowFocus('home', rowId, idx);
                  _preloadAroundFocus(items, idx, m.cardDecodePx);
                  setState(() {
                    _activeRowFocusIndex[rowId] = idx;
                    _focusedPreview = _TvFocusedPreview(
                      title: title,
                      subtitle: subtitle,
                      coverUrl: coverUrl,
                    );
                  });
                } else if (_activeRowFocusIndex[rowId] == idx) {
                  setState(() => _activeRowFocusIndex[rowId] = null);
                }
              },
              onPressed: onTap,
              onLongPress: onLongPress,
              child: SizedBox(
                width: m.cardWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ArgonArtworkImage(
                            url: coverUrl,
                            width: double.infinity,
                            height: double.infinity,
                            targetResolution: m.cardDecodePx,
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(isEditorial ? 4 : 14),
                              topRight: Radius.circular(isEditorial ? 4 : 14),
                            ),
                          ),
                          if (isEditorial)
                            Positioned(
                              top: 8,
                              left: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                color: Colors.black.withValues(alpha: 0.74),
                                child: Text(
                                  (idx + 1).toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontFamily: ArgonTypography.displayFontFamily,
                                    color: t.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: isEditorial
                                  ? ArgonTypography.displayFontFamily
                                  : ArgonTypography.fontFamily,
                              color: t.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: m.titleFontSize * 0.86,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: t.textSecondary,
                              fontSize: m.captionFontSize * 0.88,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ==================== MIXES SHELF (ON HOME PAGE) ====================

  static const List<List<Color>> _mixGradients = [
    [Color(0xFF422C5A), Color(0xFF171320)],
    [Color(0xFF1E4058), Color(0xFF0E1721)],
    [Color(0xFF532833), Color(0xFF1B1114)],
    [Color(0xFF1F4739), Color(0xFF0E1B17)],
    [Color(0xFF4C3920), Color(0xFF1A150E)],
    [Color(0xFF2B3858), Color(0xFF121622)],
  ];

  static const List<IconData> _mixIcons = [
    Icons.auto_awesome_rounded,
    Icons.explore_rounded,
    Icons.bolt_rounded,
    Icons.headphones_rounded,
    Icons.nights_stay_rounded,
    Icons.favorite_rounded,
  ];

  Widget _buildTvMixesShelf(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    final specs = PersonalizedMixService.homePresetSpecs();
    final compact = m.scale < 0.9;
    return SizedBox(
      height: compact ? 138 : 158,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.symmetric(horizontal: m.overscanX),
        itemCount: specs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (_, idx) {
          final spec = specs[idx];
          final colors = _mixGradients[idx % _mixGradients.length];
          final icon = _mixIcons[idx % _mixIcons.length];
          final badgeColor = Color.lerp(colors.first, t.accent, 0.25) ?? colors.first;
          return TvFocusableTile(
            accent: t.accent,
            backgroundColor: colors.first,
            borderRadius: BorderRadius.circular(isEditorial ? 8 : 18),
            enableParallax: _adaptiveQuality.allowParallax,
            semanticLabel: 'Play ${spec.title}',
            onFocusChange: (focused) {
              if (focused && mounted) {
                _onUserActivity();
                setState(() {
                  _focusedPreview = _TvFocusedPreview(
                    title: spec.title,
                    subtitle: spec.subtitle,
                  );
                });
              }
            },
            onPressed: () => _playMixSpec(spec),
            child: Container(
              width: compact ? 236 : 272,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
              child: Stack(
                children: [
                  // Subtle layered ambient accent glow + disc silhouette (replaces flat solid boxes)
                  Positioned(
                    right: -24,
                    top: -24,
                    child: Container(
                      width: 108,
                      height: 108,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            badgeColor.withValues(alpha: 0.42),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          icon,
                          size: 40,
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.all(compact ? 14 : 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.34),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, size: 12, color: t.accent),
                                  const SizedBox(width: 4),
                                  Text(
                                    'MIX ${(idx + 1).toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              spec.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: isEditorial
                                    ? ArgonTypography.displayFontFamily
                                    : ArgonTypography.fontFamily,
                                color: Colors.white,
                                fontSize: compact ? 15.5 : m.titleFontSize,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              spec.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.84),
                                fontSize: compact ? 11.5 : m.captionFontSize * 0.9,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _playMixSpec(PersonalizedMixSpec spec) async {
    try {
      final playlist = await widget.controller.generatePersonalizedMixPlaylist(spec);
      if (!mounted) return;
      final tracks = playlist.tracks ?? const <Track>[];
      if (tracks.isNotEmpty) {
        widget.controller.playQueue(tracks, startIndex: 0);
        setState(() => _selectedNav = 4);
      } else {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('No tracks resolved for ${spec.title} yet.')),
        );
      }
    } catch (_) {}
  }

  // ==================== EXPLORE & GENRE UNIVERSE (PARTS 3 & 5) ====================

  Widget _buildExploreTab(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    return SingleChildScrollView(
      padding: m.stagePadding,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TvShelfHeader(
                    title: 'Explore Genres & Moods',
                    eyebrow: isEditorial ? 'GENRE SPREAD' : null,
                    issueNumber: isEditorial ? '01' : null,
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.heroTitleSize * 0.82,
                    editorial: isEditorial,
                  ),
                ),
                const SizedBox(width: 16),
                TvFocusableTile(
                  key: const Key('tv_genre_universe_btn'),
                  accent: t.accent,
                  backgroundColor: t.accent,
                  borderRadius: BorderRadius.circular(22),
                  semanticLabel: 'Open Genre Universe',
                  onPressed: () {
                    Navigator.of(context).push(
                      ArgonFluidRoute(
                        builder: (_) => GenreUniverseScreen(controller: widget.controller),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.public_rounded, color: t.playButtonForeground, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          'Genre Universe',
                          style: TextStyle(
                            color: t.playButtonForeground,
                            fontWeight: FontWeight.w900,
                            fontSize: m.captionFontSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: m.scale >= 1.2 ? 5 : 4,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                childAspectRatio: isEditorial ? 1.85 : 2.1,
              ),
              itemCount: _genres.length,
              itemBuilder: (_, idx) {
                final g = _genres[idx];
                final tint = _mixGradients[idx % _mixGradients.length].first;
                return TvFocusableTile(
                  accent: t.accent,
                  backgroundColor: t.surfaceCard,
                  borderRadius: BorderRadius.circular(isEditorial ? 6 : 16),
                  enableParallax: _adaptiveQuality.allowParallax,
                  semanticLabel: 'Genre ${g.title}',
                  onPressed: () => _openGenre(g),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          tint.withValues(alpha: 0.34),
                          t.surfaceCard,
                        ],
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 34,
                          decoration: BoxDecoration(
                            color: tint,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            g.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: isEditorial
                                  ? ArgonTypography.displayFontFamily
                                  : ArgonTypography.fontFamily,
                              color: t.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: m.titleFontSize * 0.88,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ==================== LIBRARY TAB (PART 3) ====================

  Widget _buildLibraryTab(
    ArgonThemeData t,
    TvMetrics m, {
    required bool isEditorial,
  }) {
    final bookmarks = AudioBookmarkService.instance.allBookmarks;
    return SingleChildScrollView(
      padding: m.stagePadding,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TvShelfHeader(
              title: 'Your Playlists (${_playlists.length})',
              issueNumber: isEditorial ? '01' : null,
              color: t.textPrimary,
              accentColor: t.accent,
              fontSize: m.shelfTitleSize,
              editorial: isEditorial,
            ),
            const SizedBox(height: 14),
            if (_playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Text(
                  'No local playlists yet. Create playlists in your library or pair your account in Settings.',
                  style: TextStyle(color: t.textSecondary, fontSize: m.bodyFontSize * 0.82),
                ),
              )
            else ...[
              SizedBox(
                height: 132,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _playlists.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 16),
                  itemBuilder: (_, idx) {
                    final lp = _playlists[idx];
                    return TvFocusableTile(
                      accent: t.accent,
                      backgroundColor: t.surfaceCard,
                      borderRadius: BorderRadius.circular(16),
                      semanticLabel: 'Playlist ${lp.name}',
                      onPressed: () => _openLocalPlaylist(lp),
                      child: SizedBox(
                        width: 248,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.queue_music_rounded, color: t.accent, size: 28),
                              const SizedBox(height: 10),
                              Text(
                                lp.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: t.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: m.titleFontSize * 0.88,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 28),
            ],
            TvShelfHeader(
              title: 'Liked Songs (${_likedTracks.length})',
              issueNumber: isEditorial ? '02' : null,
              color: t.textPrimary,
              accentColor: t.accent,
              fontSize: m.shelfTitleSize,
              editorial: isEditorial,
            ),
            const SizedBox(height: 14),
            if (_likedTracks.isEmpty)
              Text(
                'Songs you like on phone, PC, or TV will appear here.',
                style: TextStyle(color: t.textSecondary, fontSize: m.bodyFontSize * 0.82),
              )
            else
              _buildHorizontalShelf(t, m, 'lib_liked', _likedTracks, isEditorial: isEditorial),
            if (bookmarks.isNotEmpty) ...[
              const SizedBox(height: 28),
              TvShelfHeader(
                title: 'Audio Bookmarks (${bookmarks.length})',
                issueNumber: isEditorial ? '03' : null,
                color: t.textPrimary,
                accentColor: t.accent,
                fontSize: m.shelfTitleSize,
                editorial: isEditorial,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 14,
                runSpacing: 12,
                children: bookmarks.take(12).map((bm) {
                  final mm = (bm.positionMs ~/ 60000).toString();
                  final ss = ((bm.positionMs ~/ 1000) % 60).toString().padLeft(2, '0');
                  return TvFocusableTile(
                    accent: t.accent,
                    backgroundColor: t.surfaceCard,
                    borderRadius: BorderRadius.circular(14),
                    semanticLabel: 'Bookmark ${bm.trackTitle} at $mm:$ss',
                    onPressed: () {
                      widget.controller.playTrackItem(
                        Track(
                          id: bm.trackId,
                          title: bm.trackTitle,
                          artistName: bm.artist,
                          albumName: '',
                          durationMs: 0,
                          sourceProviderId: 'youtube',
                        ),
                        initialPositionMs: bm.positionMs,
                      );
                      setState(() => _selectedNav = 4);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bookmark_rounded, color: t.accent, size: 20),
                          const SizedBox(width: 10),
                          Text(
                            '${bm.trackTitle} · $mm:$ss',
                            style: TextStyle(
                              color: t.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: m.captionFontSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ==================== MUSIC VIDEO TAB (PART 3) ====================

  Widget _buildMusicVideoTab(ArgonThemeData t, TvMetrics m) {
    final track = widget.controller.currentTrack;
    if (AppSettings().batterySaverMode) {
      return TvEmptyErrorState(
        theme: t,
        metrics: m,
        icon: Icons.battery_saver_rounded,
        title: 'Video paused in Battery Saver',
        message: 'Turn off Battery Saver Mode to stream Music Videos on TV.',
        retryLabel: 'Disable Battery Saver',
        onRetry: () {
          AppSettings().setBatterySaverMode(false);
          setState(() {});
        },
      );
    }
    if (track == null) {
      return TvEmptyErrorState(
        theme: t,
        metrics: m,
        icon: Icons.ondemand_video_rounded,
        title: 'No Active Music Video',
        message: 'Start playing a track with an official video to watch it here.',
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: MusicVideoPlayerWidget(
            videoId: track.id,
            title: track.title,
            artist: track.artistName,
            trackDurationMs: track.durationMs,
            controller: widget.controller,
            isFullscreen: _isTvVideoFullscreen,
            isTvMode: true,
            onToggleFullscreen: () =>
                setState(() => _isTvVideoFullscreen = !_isTvVideoFullscreen),
            onBackToSong: () => setState(() {
              _isTvVideoFullscreen = false;
              _selectedNav = 4;
            }),
          ),
        ),
      ],
    );
  }

  // ==================== MINI PLAYER BAR ====================

  Widget _buildTvMiniPlayerBar(ArgonThemeData t, TvMetrics m) {
    final track = widget.controller.currentTrack;
    if (track == null) return const SizedBox.shrink();
    final compact = m.scale < 0.9;
    final dur = widget.controller.durationMs.clamp(1, 36000000);
    return Container(
      decoration: BoxDecoration(
        color: t.backgroundSecondary.withValues(alpha: 0.96),
        border: Border(top: BorderSide(color: t.borderSubtle)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<int>(
            valueListenable: widget.controller.positionNotifier,
            builder: (_, posMs, _) {
              final progress = (posMs.clamp(0, dur) / dur).clamp(0.0, 1.0);
              return LinearProgressIndicator(
                value: progress,
                minHeight: 2.5,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation(t.accent),
              );
            },
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: m.overscanX,
              vertical: compact ? 8 : 11,
            ),
            child: Row(
              children: [
                ArgonArtworkImage(
                  url: track.coverUrl,
                  width: compact ? 44 : 52,
                  height: compact ? 44 : 52,
                  targetResolution: 140,
                  borderRadius: BorderRadius.circular(10),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: compact ? 14 : m.titleFontSize * 0.86,
                        ),
                      ),
                      Text(
                        track.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: compact ? 12 : m.captionFontSize * 0.9,
                        ),
                      ),
                    ],
                  ),
                ),
                TvFocusableTile(
                  accent: t.accent,
                  enableParallax: false,
                  backgroundColor: t.surfaceCard,
                  borderRadius: BorderRadius.circular(24),
                  semanticLabel: widget.controller.isPlaying ? 'Pause' : 'Play',
                  onPressed: widget.controller.togglePlayPause,
                  child: Padding(
                    padding: EdgeInsets.all(compact ? 8 : 10),
                    child: Icon(
                      widget.controller.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: t.textPrimary,
                      size: compact ? 20 : 24,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                TvFocusableTile(
                  accent: t.accent,
                  enableParallax: false,
                  backgroundColor: t.accent,
                  borderRadius: BorderRadius.circular(20),
                  semanticLabel: 'Open Now Playing',
                  onPressed: () => setState(() => _selectedNav = 4),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 14 : 16,
                      vertical: compact ? 8 : 10,
                    ),
                    child: Text(
                      'Now Playing',
                      style: TextStyle(
                        color: t.playButtonForeground,
                        fontWeight: FontWeight.w800,
                        fontSize: compact ? 12 : m.captionFontSize * 0.9,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
