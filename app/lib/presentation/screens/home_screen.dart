import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/services/startup_tracker.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../../domain/recommendations/personalized_mix_service.dart';
import '../../domain/recommendations/recommendation_models.dart';
import '../../domain/services/aislist_filter_service.dart';
import '../controllers/player_controller.dart';
import 'detail_screen.dart';
import '../widgets/common/argon_scrollable_shelf.dart';
import '../widgets/common/quick_style_switcher.dart';
import '../widgets/home/editorial_magazine_home.dart';
import '../widgets/home/home_shelf_card.dart';
import '../widgets/home/previously_listened_section.dart';
import '../widgets/playlists/animated_playlist_cover.dart';
import '../widgets/recommendations/taste_profile_modal.dart';
import '../widgets/recommendations/why_this_song_dialog.dart';
import 'genre_browse_screen.dart';
import 'genre_screen.dart';
import 'history_screen.dart';
import 'ai_dj_screen.dart';
import 'argon_hub_screen.dart';

class HomeScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;
  final VoidCallback? onNavigateToAIMixes;

  /// Developer-only flag used exclusively in unit/widget tests.
  /// Strictly false by default; unreachable from UI in production.
  static bool devMockDataEnabled = false;

  const HomeScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
    this.onNavigateToAIMixes,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  bool _isLoading = false;
  List<CandidateTrack> _personalizedCandidates = [];
  String _selectedVibe = 'all';
  HomeFeed? _realHomeFeed;
  List<Track> _recentLikedTracks = [];
  List<String> _userGenres = [];
  Map<String, Playlist> _aiPlaylists = {};
  Map<String, String> _recommendedYtCovers = {};

  static HomeFeed? _cachedFeed;
  static List<CandidateTrack>? _cachedCandidates;
  static List<String>? _cachedGenres;
  static Map<String, Playlist>? _cachedAiPlaylists;
  static Map<String, String>? _cachedRecommendedYtCovers;
  static DateTime? _lastNetworkFetch;
  int _historyUpdatesSinceRecRefresh = 0;
  String _lastUiLayoutSig = '';
  String _lastUserDisplayName = '';

  @override
  void initState() {
    super.initState();
    final s = AppSettings();
    _lastUiLayoutSig = s.uiLayoutSignature;
    _lastUserDisplayName = s.userDisplayName;
    s.addListener(_onSettingsChanged);
    widget.controller.historyRevisionNotifier.addListener(_onHistoryOrLikesChanged);
    _loadData();
  }

  @override
  void dispose() {
    AppSettings().removeListener(_onSettingsChanged);
    widget.controller.historyRevisionNotifier.removeListener(_onHistoryOrLikesChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final s = AppSettings();
    final nextSig = s.uiLayoutSignature;
    final nextName = s.userDisplayName;
    if (nextSig != _lastUiLayoutSig || nextName != _lastUserDisplayName) {
      _lastUiLayoutSig = nextSig;
      _lastUserDisplayName = nextName;
      setState(() {});
    }
  }

  void _onHistoryOrLikesChanged() {
    if (!mounted) return;
    _refreshLikedTracks();
    _historyUpdatesSinceRecRefresh++;
    if (_historyUpdatesSinceRecRefresh >= 2) {
      _historyUpdatesSinceRecRefresh = 0;
      _lastNetworkFetch = null;
      _revalidateFromNetwork();
      _loadDistinctAiPlaylists();
    }
  }

  Future<void> _refreshLikedTracks() async {
    try {
      final liked = await widget.controller.database.getAllLikedTracks();
      if (!mounted) return;
      setState(() {
        _recentLikedTracks = liked.take(6).map((item) => Track(
          id: item.trackId,
          title: item.title,
          artistName: item.artistName,
          albumName: item.albumName,
          durationMs: item.durationMs,
          coverUrl: item.coverUrl,
          sourceProviderId: item.sourceProviderId,
          isLossless: item.isLossless,
          localPath: item.localPath,
        )).toList();
      });
    } catch (_) {}
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    // 0. Use in-memory cache if available and fresh (< 5 minutes old) to eliminate lag on tab switch
    if (!forceRefresh &&
        _cachedFeed != null &&
        _lastNetworkFetch != null &&
        DateTime.now().difference(_lastNetworkFetch!) < const Duration(minutes: 5)) {
      setState(() {
        _realHomeFeed = _cachedFeed;
        if (_cachedCandidates != null) _personalizedCandidates = _cachedCandidates!;
        if (_cachedGenres != null) _userGenres = _cachedGenres!;
        if (_cachedAiPlaylists != null) _aiPlaylists = Map<String, Playlist>.from(_cachedAiPlaylists!);
        _isLoading = false;
      });
      if (_aiPlaylists.isEmpty) {
        _loadDistinctAiPlaylists();
      }
      return;
    }

    // 1. Stale: Instantly load cached shelves, candidates, and genres from SQLite (< 50ms)
    await _loadFromLocalCache();

    // 2. Revalidate: Fetch fresh content asynchronously in background without blocking UI.
    // Defer heavy AI playlist generation slightly past startup splash to prevent t=1.5s RAM spike.
    _revalidateFromNetwork();
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      _loadDistinctAiPlaylists();
    } else {
      Future<void>.delayed(const Duration(milliseconds: 1600), () {
        if (mounted) {
          _loadDistinctAiPlaylists();
        }
      });
    }
  }

  Future<void> _loadDistinctAiPlaylists() async {
    try {
      final generated = await widget.controller.generateDistinctPersonalizedPlaylists(
        PersonalizedMixService.homePresetSpecs(),
      );
      // Also build Daily Replay Mix from the user's most-played songs
      try {
        final taste = await widget.controller.getTasteProfile();
        final mostPlayed = await widget.controller.database.getMostPlayedTracks(limit: 22);
        final replayShelf = await widget.controller.personalizedMixService.generateDailyReplayMix(
          mostPlayedEvents: mostPlayed,
          tasteProfile: taste,
        );
        if (replayShelf.candidates.isNotEmpty) {
          generated['contextual_daily_replay_mix'] = replayShelf.toPlaylist(
            description: replayShelf.subtitle,
            mixVibe: 'replay',
          );
        }
      } catch (_) {}

      if (generated.isNotEmpty) {
        _cachedAiPlaylists = Map<String, Playlist>.from(generated);
      }
      if (mounted && generated.isNotEmpty) {
        setState(() {
          _aiPlaylists = generated;
        });
      }

      // Enrich recommended playlists with authentic YouTube Music playlist covers asynchronously
      final specsToCover = [
        PersonalizedMixService.dailyReplayMixSpec(),
        ...PersonalizedMixService.homePresetSpecs(),
      ];
      final ytm = YouTubeMusicProvider();
      final fetchedCovers = Map<String, String>.from(_cachedRecommendedYtCovers ?? const {});
      await Future.wait(specsToCover.map((spec) async {
        if (fetchedCovers.containsKey(spec.id)) return;
        final url = await ytm.fetchRecommendedPlaylistCover('${spec.title} music playlist');
        if (url != null && url.isNotEmpty) {
          fetchedCovers[spec.id] = url;
        }
      }));
      if (fetchedCovers.isNotEmpty) {
        _cachedRecommendedYtCovers = Map<String, String>.from(fetchedCovers);
        if (mounted) {
          setState(() {
            _recommendedYtCovers = fetchedCovers;
          });
        }
      }
    } catch (e) {
      debugPrint('[HomeScreen] _loadDistinctAiPlaylists error: $e');
    }
  }

  Future<void> _loadFromLocalCache() async {
    try {
      StartupTracker().startStep('home_cache_load');
      final cachedFeedFuture = widget.controller.contentCache.getCachedHomeFeed();
      final cachedCandidatesFuture = widget.controller.contentCache.getCachedPersonalizedCandidates();
      final cachedGenresFuture = widget.controller.contentCache.getCachedUserGenres();
      final likedTracksFuture = widget.controller.database.getAllLikedTracks();

      final results = await Future.wait([
        cachedFeedFuture,
        cachedCandidatesFuture,
        cachedGenresFuture,
        likedTracksFuture,
      ]);

      final cachedFeed = results[0] as HomeFeed?;
      final cachedCandidates = results[1] as List<CandidateTrack>?;
      final cachedGenres = results[2] as List<String>?;
      final liked = results[3] as List<dynamic>?;

      if (!mounted) return;

      final likedTracks = (liked ?? []).take(6).map((item) => Track(
        id: item.trackId as String,
        title: item.title as String,
        artistName: item.artistName as String,
        albumName: item.albumName as String? ?? '',
        durationMs: item.durationMs as int? ?? 0,
        coverUrl: item.coverUrl as String?,
        sourceProviderId: item.sourceProviderId as String? ?? 'local',
        isLossless: item.isLossless as bool? ?? false,
        localPath: item.localPath as String?,
      )).toList();

      final hasCachedContent = (cachedFeed != null && cachedFeed.sections.isNotEmpty) ||
          (cachedCandidates != null && cachedCandidates.isNotEmpty) ||
          likedTracks.isNotEmpty;

      setState(() {
        if (cachedFeed != null && cachedFeed.sections.isNotEmpty) {
          _realHomeFeed = cachedFeed;
        }
        if (cachedCandidates != null && cachedCandidates.isNotEmpty) {
          _personalizedCandidates = cachedCandidates;
        }
        if (cachedGenres != null && cachedGenres.isNotEmpty) {
          _userGenres = cachedGenres;
        }
        _recentLikedTracks = likedTracks;
        if (hasCachedContent) {
          _isLoading = false;
          StartupTracker().recordHomeContentRendered(fromCache: true);
        } else {
          _isLoading = true;
        }
      });
      StartupTracker().endStep('home_cache_load');
    } catch (e) {
      debugPrint('[HomeScreen] _loadFromLocalCache error: $e');
    }
  }

  Future<void> _revalidateFromNetwork() async {
    try {
      StartupTracker().startStep('home_feed_network');
      final tasteProfile = await widget.controller.getTasteProfile();
      final feedFuture = widget.controller.repository.unifiedHomeFeed(
        tasteProfile: tasteProfile,
      );
      final recommendationsFuture = widget.controller.getRecommendedCandidates(limit: 24);
      final genresFuture = widget.controller.getActiveGenreSeeds();
      final likedFuture = widget.controller.database.getAllLikedTracks();

      final results = await Future.wait([
        feedFuture,
        recommendationsFuture,
        genresFuture,
        likedFuture,
      ]);

      final freshFeed = results[0] as HomeFeed;
      final freshCandidates = results[1] as List<dynamic>;
      final freshGenres = results[2] as List<String>;
      final liked = results[3] as List<dynamic>;

      StartupTracker().endStep('home_feed_network');
      StartupTracker().recordHomeContentRendered(fromCache: false);

      // Persist fresh results to SQLite cache
      if (freshFeed.sections.isNotEmpty) {
        widget.controller.contentCache.saveHomeFeed(freshFeed);
      }
      if (freshGenres.isNotEmpty) {
        widget.controller.contentCache.saveUserGenres(freshGenres);
      }

      final likedTracks = liked.take(6).map((item) => Track(
        id: item.trackId as String,
        title: item.title as String,
        artistName: item.artistName as String,
        albumName: item.albumName as String? ?? '',
        durationMs: item.durationMs as int? ?? 0,
        coverUrl: item.coverUrl as String?,
        sourceProviderId: item.sourceProviderId as String? ?? 'local',
        isLossless: item.isLossless as bool? ?? false,
        localPath: item.localPath as String?,
      )).toList();

      final historyTracks = await widget.controller.getPreviouslyListenedTracks(limit: 20);
      final historyKeys = historyTracks.map((t) => '${t.title.toLowerCase().trim()}|${t.artistName.toLowerCase().trim()}').toSet();
      final historyIds = historyTracks.map((t) => t.id).toSet();

      final List<CandidateTrack> nonDuplicateCandidates = [];
      final aiFilter = AiSListFilterService.instance;
      for (final item in freshCandidates) {
        final CandidateTrack cand = (item is CandidateTrack) ? item : (item as dynamic).candidate as CandidateTrack;
        if (aiFilter.isBlockedTrack(cand.track)) continue;
        final trackKey = '${cand.track.title.toLowerCase().trim()}|${cand.track.artistName.toLowerCase().trim()}';
        if (!historyIds.contains(cand.track.id) && !historyKeys.contains(trackKey)) {
          nonDuplicateCandidates.add(cand);
          if (nonDuplicateCandidates.length >= 15) break;
        }
      }

      if (nonDuplicateCandidates.isNotEmpty) {
        widget.controller.contentCache.savePersonalizedCandidates(nonDuplicateCandidates);
      }

      if (freshFeed.sections.isNotEmpty) {
        _cachedFeed = freshFeed;
      }
      if (nonDuplicateCandidates.isNotEmpty) {
        _cachedCandidates = nonDuplicateCandidates;
      }
      if (freshGenres.isNotEmpty) {
        _cachedGenres = freshGenres;
      }
      _lastNetworkFetch = DateTime.now();

      if (mounted) {
        setState(() {
          if (freshFeed.sections.isNotEmpty) {
            _realHomeFeed = freshFeed;
          }
          if (nonDuplicateCandidates.isNotEmpty) {
            _personalizedCandidates = nonDuplicateCandidates;
          }
          if (freshGenres.isNotEmpty) {
            _userGenres = freshGenres;
          }
          _recentLikedTracks = likedTracks;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[HomeScreen] _revalidateFromNetwork note (kept cache): $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _getTimeGreeting() {
    final hour = DateTime.now().hour;
    final base = hour < 12
        ? "Good morning"
        : (hour < 17 ? "Good afternoon" : "Good evening");
    final name = AppSettings().userDisplayName.trim();
    if (name.isNotEmpty) {
      return "$base, $name";
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    if (HomeScreen.devMockDataEnabled) {
      return _buildMockScreenForTesting();
    }

    final hasContent = _personalizedCandidates.isNotEmpty ||
        (_realHomeFeed != null && _realHomeFeed!.sections.isNotEmpty) ||
        _recentLikedTracks.isNotEmpty;

    if (AppSettings().editorialStudioMode) {
      return EditorialMagazineHome(
        controller: widget.controller,
        greeting: _getTimeGreeting(),
        homeFeed: _realHomeFeed,
        personalizedCandidates: _personalizedCandidates,
        recentLikedTracks: _recentLikedTracks,
        userGenres: _userGenres,
        aiPlaylists: _aiPlaylists,
        recommendedYtCovers: _recommendedYtCovers,
        onOpenDetail: widget.onOpenDetail,
        onNavigateToAIMixes: widget.onNavigateToAIMixes,
      );
    }

    // Wrap scrollable viewport in LayoutBuilder so HomeScreen adapts to the actual pane width
    // inside split desktop/TV shells as well as narrow mobile viewports.
    return LayoutBuilder(
      builder: (context, paneConstraints) {
        final paneW = paneConstraints.maxWidth.isFinite
            ? paneConstraints.maxWidth
            : MediaQuery.of(context).size.width;
        if (paneW < 120) {
          return const SizedBox.shrink();
        }
        final isMobile = paneW < 560;
        final horizontalPad = paneW < 260 ? 8.0 : (isMobile ? 16.0 : (paneW >= 960 ? 44.0 : 32.0));

        // Mobile & Desktop unified clean header (no cluttered icon soup)
        Widget buildAccountAvatar({double size = 32}) {
      return ListenableBuilder(
        listenable: YouTubeAuthService(),
        builder: (context, _) {
          final auth = YouTubeAuthService();
          final isAuth = auth.isAuthenticated;
          final initial = (auth.userEmail?.isNotEmpty ?? false)
              ? auth.userEmail![0].toUpperCase()
              : (AppSettings().userDisplayName.trim().isNotEmpty
                  ? AppSettings().userDisplayName.trim()[0].toUpperCase()
                  : "A");

          return PressableScale(
            onPressed: () => ArgonHubScreen.show(context, widget.controller),
            child: Tooltip(
              message: isAuth ? "My Space · ${auth.userEmail}" : "My Space & Account",
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isAuth
                      ? theme.accent.withValues(alpha: 0.20)
                      : theme.surfaceElevated,
                  border: Border.all(
                    color: isAuth ? theme.accent.withValues(alpha: 0.55) : theme.borderLight,
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: isAuth ? theme.accent : theme.textPrimary,
                      fontSize: size * 0.41,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    Widget buildHeaderPillButton({
      Key? key,
      required IconData icon,
      required String label,
      required String tooltip,
      required VoidCallback onTap,
      bool compact = false,
    }) {
      return Tooltip(
        message: tooltip,
        child: Material(
          key: key,
          color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.86 : 0.72),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 9 : 12,
                vertical: compact ? 7 : 8,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: theme.borderSubtle, width: 0.9),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: theme.textSecondary),
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: theme.textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return CustomScrollView(
      physics: AppSettings().scrollPhysics,
      cacheExtent: 250,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(horizontalPad, isMobile ? 20 : 28, horizontalPad, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMobile) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: AppSettings().appleFluidUiMode
                            ? const Text(
                                'LISTEN NOW',
                                key: Key('apple_editorial_eyebrow'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.8,
                                  color: Color(0xFFFA2D48),
                                ),
                              )
                            : Text(
                                'ARGONMUSIC',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.6,
                                  color: theme.textMuted,
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              buildHeaderPillButton(
                                key: const Key('home_quick_style_switcher_btn'),
                                icon: Icons.tune_rounded,
                                label: 'Styles',
                                tooltip: 'Appearance & Visuals',
                                compact: true,
                                onTap: () => QuickStyleSwitcherDialog.show(context, widget.controller),
                              ),
                              const SizedBox(width: 6),
                              buildHeaderPillButton(
                                key: const Key('home_mobile_dj_btn'),
                                icon: Icons.radio_rounded,
                                label: 'DJ',
                                tooltip: 'Start Argon AI DJ',
                                compact: true,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => AiDjScreen(controller: widget.controller),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              buildHeaderPillButton(
                                icon: Icons.graphic_eq_rounded,
                                label: 'Taste',
                                tooltip: 'Your Taste Profile',
                                compact: true,
                                onTap: () => showTasteProfileModal(context: context, controller: widget.controller),
                              ),
                              const SizedBox(width: 8),
                              buildAccountAvatar(size: 32),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _getTimeGreeting(),
                    style: AppSettings().appleFluidUiMode
                        ? ArgonTypography.heroTitleOf(context).copyWith(
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1.4,
                          )
                        : (AppSettings().minimalistMode
                            ? ArgonTypography.heroTitleOf(context).copyWith(
                                fontSize: 23,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.3,
                              )
                            : ArgonTypography.heroTitleOf(context).copyWith(
                                fontSize: 27,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.7,
                              )),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ] else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (AppSettings().appleFluidUiMode)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 3),
                                child: Text(
                                  'LISTEN NOW',
                                  key: Key('apple_editorial_eyebrow'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.8,
                                    color: Color(0xFFFA2D48),
                                  ),
                                ),
                              ),
                            Text(
                              _getTimeGreeting(),
                              style: AppSettings().appleFluidUiMode
                                  ? ArgonTypography.heroTitleOf(context).copyWith(
                                      fontSize: 38,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -1.3,
                                    )
                                  : AppSettings().minimalistMode
                                      ? ArgonTypography.heroTitleOf(context).copyWith(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.3,
                                        )
                                      : ArgonTypography.heroTitleOf(context).copyWith(
                                          fontSize: 30,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.8,
                                        ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              buildHeaderPillButton(
                                key: const Key('home_quick_style_switcher_btn'),
                                icon: Icons.tune_rounded,
                                label: 'Styles',
                                tooltip: 'Appearance & Visuals',
                                onTap: () => QuickStyleSwitcherDialog.show(context, widget.controller),
                              ),
                              const SizedBox(width: 8),
                              buildHeaderPillButton(
                                icon: Icons.graphic_eq_rounded,
                                label: 'Taste',
                                tooltip: 'Your Taste Profile',
                                onTap: () => showTasteProfileModal(context: context, controller: widget.controller),
                              ),
                              const SizedBox(width: 8),
                              buildHeaderPillButton(
                                icon: Icons.radio_rounded,
                                label: 'DJ',
                                tooltip: 'Start DJ Session',
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => AiDjScreen(controller: widget.controller),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 10),
                              buildAccountAvatar(size: 34),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 18),

                // Apple Fluid Tall Editorial Featured Hero Carousel (distinct from Minimalist Mode)
                if (AppSettings().appleFluidUiMode) ...[
                  _buildAppleEditorialHeroShelf(context, theme),
                  const SizedBox(height: 22),
                ],

                // Prominent Argon AI DJ Studio Launcher Card (visible in ALL modes including Minimalist & Mobile!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: PressableScale(
                    key: const Key('home_featured_dj_banner'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AiDjScreen(controller: widget.controller),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        gradient: AppSettings().minimalistMode
                            ? null
                            : LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  theme.accent.withValues(alpha: 0.22),
                                  theme.surfaceCard.withValues(alpha: 0.90),
                                ],
                              ),
                        color: AppSettings().minimalistMode ? theme.surfaceCard : null,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: theme.accent.withValues(alpha: AppSettings().minimalistMode ? 0.55 : 0.45),
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: theme.accentGradient,
                            ),
                            child: Icon(Icons.radio_rounded, color: theme.onAccent, size: 22),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Argon AI DJ',
                                      style: TextStyle(
                                        color: theme.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: theme.accent,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'LIVE MIX',
                                        style: TextStyle(
                                          color: theme.onAccent,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Live personalized beats, smart Automix transitions & Sonic Boom',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.play_circle_filled_rounded, color: theme.accent, size: 30),
                        ],
                      ),
                    ),
                  ),
                ),

                // Quick Access "Jump Back In" 2-column grid from recent liked tracks
                if (_recentLikedTracks.isNotEmpty) ...[
                  _buildJumpBackInGrid(),
                  const SizedBox(height: 26),
                ],

                // 1. FIRST SECTION: Previously listened (replaces "Made for you" at the top)
                PreviouslyListenedSection(
                  key: const Key('previously_listened_section'),
                  controller: widget.controller,
                  onShowAll: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HistoryScreen(controller: widget.controller),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 32),

                // 2. SECOND SECTION: Made for You (Personalized Discovery)
                if (_personalizedCandidates.isNotEmpty) ...[
                  _buildSectionHeader("Made for you"),
                  const SizedBox(height: 12),
                  _buildVibeFilterBar(theme),
                  const SizedBox(height: 16),
                  _buildHorizontalShelf(
                    items: _filteredPersonalizedCandidates.map((c) {
                      final isLossless = c.track.isLossless;
                      final tint = ArtworkColorExtractor.fallbackTintForSeed(c.track.title, fallback: theme.accent);
                      return ShelfItemData(
                        title: c.track.title,
                        subtitle: c.track.artistName,
                        icon: Icons.music_note_rounded,
                        coverUrl: c.track.coverUrl,
                        gradient: LinearGradient(
                          colors: [
                            Color.lerp(theme.surfaceElevated, tint, 0.28)!,
                            theme.surfaceCard,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        isLossless: isLossless,
                        track: c.track,
                        explainableReason: c.reason,
                        onPlay: () => widget.controller.playTrackItem(c.track),
                        onTap: () => widget.controller.playTrackItem(c.track),
                        onStartRadio: () => widget.controller.startSmartRadio(c.track),
                        onWhyThisSong: () => showWhyThisSongDialog(
                          context: context,
                          track: c.track,
                          controller: widget.controller,
                          customReason: c.reason,
                        ),
                        onNotInterested: () async {
                          await widget.controller.dislikeTrack(c.track);
                          setState(() {
                            _personalizedCandidates.removeWhere((item) => item.track.id == c.track.id);
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 32),
                ],

                // All Mixes shifted directly onto Home (Daily Replay + Personalized Mood/Vibe Mixes)
                _buildSectionHeader("Mixes"),
                const SizedBox(height: 16),
                _buildAIPersonalizedPlaylistsShelf(theme),
                const SizedBox(height: 32),

                // "Your genres" Shelf (from active taste seeds)
                if (_userGenres.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(child: _buildSectionHeader("Your genres")),
                      TextButton(
                        key: const Key('home_browse_all_genres_button'),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => GenreBrowseScreen(
                                controller: widget.controller,
                                onOpenDetail: widget.onOpenDetail,
                              ),
                            ),
                          );
                        },
                        child: Text(
                          "Browse all",
                          style: TextStyle(
                            color: theme.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ArgonScrollableShelf(
                    height: 52,
                    builder: (context, scrollController) {
                      return ListView.separated(
                        controller: scrollController,
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _userGenres.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final genre = _userGenres[index];
                          final isAppleUi = AppSettings().appleFluidUiMode;
                          final isMinHairline = AppSettings().isMinimalistHairline;
                          final genreTint = ArtworkColorExtractor.fallbackTintForSeed(genre);
                          return InkWell(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => GenreScreen(
                                    controller: widget.controller,
                                    genreTitle: genre,
                                    onOpenDetail: widget.onOpenDetail,
                                  ),
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(isAppleUi ? 999 : 12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: isAppleUi
                                    ? LinearGradient(
                                        colors: [
                                          Color.lerp(theme.surfaceCard, genreTint, 0.24)!.withValues(alpha: 0.90),
                                          Color.lerp(theme.surfaceCard, const Color(0xFFFA2D48), 0.14)!.withValues(alpha: 0.92),
                                        ],
                                      )
                                    : (isMinHairline
                                        ? null
                                        : (theme.isLight
                                            ? const LinearGradient(colors: [Color(0xFFFBF8F1), Color(0xFFF3ECE0)])
                                            : const LinearGradient(colors: [Color(0xFF1E222B), Color(0xFF13151A)]))),
                                color: isMinHairline
                                    ? theme.surfaceCard.withValues(alpha: theme.isLight ? 0.92 : 0.72)
                                    : null,
                                borderRadius: BorderRadius.circular(isAppleUi ? 999 : 12),
                                border: Border.all(
                                  color: isAppleUi
                                      ? genreTint.withValues(alpha: 0.35)
                                      : (isMinHairline
                                          ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.09 : 0.10)
                                          : theme.borderSubtle),
                                  width: isMinHairline ? 0.8 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.music_note_rounded,
                                    size: 16,
                                    color: isAppleUi ? const Color(0xFFFA2D48) : theme.accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    genre,
                                    style: TextStyle(
                                      color: theme.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: isAppleUi ? FontWeight.w700 : (isMinHairline ? FontWeight.w500 : FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 36),
                ],
              ],
            ),
          ),
        ),

        // Lazy SliverList for dynamic sections from Native InnerTube
        if (_realHomeFeed != null && _realHomeFeed!.sections.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPad),
            sliver: SliverList.builder(
              itemCount: _realHomeFeed!.sections.length,
              itemBuilder: (context, index) {
                final section = _realHomeFeed!.sections[index];
                if (section.items.isEmpty) return const SizedBox.shrink();

                // Separate Widescreen Music Videos Shelf (v3.0)
                if (section.title == 'Music Videos') {
                  final videoTracks = section.items.whereType<Track>().toList();
                  if (videoTracks.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader('Music Videos'),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 188 + (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0.0, 24.0) * 2.5,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: videoTracks.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 14),
                            itemBuilder: (_, vIdx) {
                              final vt = videoTracks[vIdx];
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  widget.controller.playTrackItem(vt);
                                  widget.controller.requestOpenMusicVideo();
                                },
                                child: SizedBox(
                                  width: 240,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: Stack(
                                          children: [
                                            ArgonArtworkImage(
                                              url: vt.coverUrl,
                                              width: 240,
                                              height: 135,
                                              fit: BoxFit.cover,
                                            ),
                                            Positioned(
                                              right: 8,
                                              bottom: 8,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(alpha: 0.72),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.play_circle_filled_rounded, color: theme.accent, size: 14),
                                                    const SizedBox(width: 4),
                                                    const Text('VIDEO', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        vt.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
                                      ),
                                      Text(
                                        vt.artistName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                }

                // Remove Trending sections from Home page (v3.9.37)
                final lowerTitle = section.title.toLowerCase();
                if (lowerTitle.contains('trending') || lowerTitle == 'charts' || lowerTitle.contains('top charts')) {
                  return const SizedBox.shrink();
                }

                String displayTitle = section.title;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSectionHeader(displayTitle),
                      const SizedBox(height: 16),
                      _buildHorizontalShelf(
                        items: section.items.map((item) {
                          if (item is Track) {
                            return ShelfItemData(
                              title: item.title,
                              subtitle: item.artistName,
                              icon: Icons.music_note_rounded,
                              coverUrl: item.coverUrl,
                              gradient: LinearGradient(
                                colors: [theme.surfaceElevated, theme.surfaceCard],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              isLossless: item.isLossless,
                              track: item,
                              onPlay: () => widget.controller.playTrackItem(item),
                              onTap: () => widget.controller.playTrackItem(item),
                              onStartRadio: () => widget.controller.startSmartRadio(item),
                              onNotInterested: () async {
                                await widget.controller.dislikeTrack(item);
                                setState(() {
                                  section.items.removeWhere((x) => x is Track && x.id == item.id);
                                });
                              },
                            );
                          } else if (item is Album) {
                            return ShelfItemData(
                              title: item.title,
                              subtitle: item.artistName,
                              icon: Icons.album_rounded,
                              coverUrl: item.coverUrl,
                              gradient: LinearGradient(
                                colors: [theme.surfaceElevated, theme.surfaceCard],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              isLossless: false,
                              onPlay: () => widget.onOpenDetail?.call(item),
                              onTap: () => widget.onOpenDetail?.call(item),
                            );
                          } else if (item is Playlist) {
                            return ShelfItemData(
                              title: item.title,
                              subtitle: item.ownerName ?? 'Playlist',
                              icon: Icons.queue_music_rounded,
                              coverUrl: item.coverUrl,
                              gradient: LinearGradient(
                                colors: [theme.surfaceElevated, theme.surfaceCard],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              isLossless: false,
                              onPlay: () => widget.onOpenDetail?.call(item),
                              onTap: () => widget.onOpenDetail?.call(item),
                            );
                          }
                          return null;
                        }).whereType<ShelfItemData>().toList(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

        // Skeleton Loader while home feed is loading
        if (_isLoading && !hasContent)
          SliverToBoxAdapter(
            child: _buildSkeletonShelf(horizontalPad),
          ),

        // Honest Empty State if no feeds or local files configured
        if (!hasContent && !_isLoading)
          SliverToBoxAdapter(
            child: _buildHonestEmptyState(),
          ),

        const SliverToBoxAdapter(
          child: SizedBox(height: 40),
        ),
      ],
    );
      },
    );
  }

  Widget _buildSkeletonShelf(double horizontalPad) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AlbumArtSkeletonShimmer(
            width: 156,
            height: 18,
            borderRadius: BorderRadius.circular(6),
            tintColor: theme.accent,
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 196,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: 5,
              itemBuilder: (context, i) {
                final cardTint = Color.lerp(
                  theme.accent,
                  ArtworkColorExtractor.fallbackTintForSeed('home_skel_$i', fallback: theme.accent),
                  0.38,
                );
                return Container(
                  width: 150,
                  margin: const EdgeInsets.only(right: 14),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: AlbumArtSkeletonShimmer(
                          width: double.infinity,
                          borderRadius: BorderRadius.circular(10),
                          tintColor: cardTint,
                          centerIcon: Icons.album_rounded,
                        ),
                      ),
                      const SizedBox(height: 10),
                      AlbumArtSkeletonShimmer(
                        width: 104,
                        height: 12,
                        borderRadius: BorderRadius.circular(4),
                        tintColor: cardTint,
                      ),
                      const SizedBox(height: 6),
                      AlbumArtSkeletonShimmer(
                        width: 68,
                        height: 10,
                        borderRadius: BorderRadius.circular(4),
                        tintColor: cardTint,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHonestEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.accent.withValues(alpha: 0.1),
                border: Border.all(color: theme.accent.withValues(alpha: 0.3)),
              ),
              child: Icon(Icons.music_note_rounded, size: 48, color: theme.accent),
            ),
            const SizedBox(height: 20),
            Text("Welcome to ArgonMusic", style: ArgonTypography.heroTitleOf(context)),
            const SizedBox(height: 8),
            Text(
              "Your home feed is currently empty. Connect your music sources below to start listening.",
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 28),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              alignment: WrapAlignment.center,
              children: [
                _buildSetupCard(
                  icon: Icons.login_rounded,
                  title: "Sign in with Google",
                  description: "Personalized streaming feed & likes",
                  buttonText: "Sign in",
                  color: ArgonColors.argonPink,
                  onTap: () async {
                    if (!mounted) return;
                    final auth = YouTubeAuthService();
                    await auth.init();
                    if (!mounted) return;
                    final ok = await auth.signInWithGoogle(context: context);
                    if (ok && mounted) {
                      _loadData();
                    }
                  },
                ),
                _buildSetupCard(
                  icon: Icons.folder_open_rounded,
                  title: "Add Local Music Folder",
                  description: "Bit-perfect FLAC, ALAC, WAV library",
                  buttonText: "Add folder",
                  color: theme.accent,
                  onTap: () async {
                    final path = await FilePicker.getDirectoryPath();
                    if (path != null && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text("Added folder: $path")),
                      );
                      _loadData();
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupCard({
    required IconData icon,
    required String title,
    required String description,
    required String buttonText,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GlassContainer(
      useBackdropFilter: false,
      width: 280,
      padding: const EdgeInsets.all(20),
      borderRadius: ArgonRadii.radiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: theme.textPrimary)),
          const SizedBox(height: 4),
          Text(description, style: TextStyle(color: theme.textSecondary, fontSize: 12)),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color.withValues(alpha: 0.2),
              foregroundColor: theme.textPrimary,
              side: BorderSide(color: color.withValues(alpha: 0.5)),
              minimumSize: const Size(double.infinity, 36),
            ),
            onPressed: onTap,
            child: Text(buttonText),
          ),
        ],
      ),
    );
  }

  Widget _buildAIPersonalizedPlaylistsShelf(ArgonThemeData theme) {
    final replaySpec = PersonalizedMixService.dailyReplayMixSpec();
    final specs = [replaySpec, ...PersonalizedMixService.homePresetSpecs()];
    const visuals = <String, ({LinearGradient gradient, IconData icon})>{
      'contextual_daily_replay_mix': (
        gradient: LinearGradient(
          colors: [Color(0xFF31222C), Color(0xFF1A1419)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.replay_rounded,
      ),
      'ai_daily_mix': (
        gradient: LinearGradient(
          colors: [Color(0xFF232533), Color(0xFF151722)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.album_rounded,
      ),
      'ai_focus_flow': (
        gradient: LinearGradient(
          colors: [Color(0xFF1B2B2B), Color(0xFF121A1B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.headphones_rounded,
      ),
      'ai_energy_surge': (
        gradient: LinearGradient(
          colors: [Color(0xFF30231D), Color(0xFF1B1412)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.bolt_rounded,
      ),
      'ai_nightfall_chill': (
        gradient: LinearGradient(
          colors: [Color(0xFF241F30), Color(0xFF15131E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.nights_stay_rounded,
      ),
      'ai_discovery_radar': (
        gradient: LinearGradient(
          colors: [Color(0xFF1C2733), Color(0xFF121820)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        icon: Icons.explore_rounded,
      ),
    };

    return _buildHorizontalShelf(
      items: specs.map((spec) {
        final v = visuals[spec.id]!;
        final resolved = _aiPlaylists[spec.id];
        final trackCovers = resolved?.coverUrls ?? const <String>[];
        final ytCover = trackCovers.isEmpty ? (_recommendedYtCovers[spec.id] ?? resolved?.coverUrl) : null;
        final meta = _AIPlaylistMeta(
          id: spec.id,
          title: spec.title,
          subtitle: resolved?.description ?? spec.subtitle,
          description: spec.description,
          gradient: v.gradient,
          icon: v.icon,
          vibe: spec.vibe,
        );
        return ShelfItemData(
          title: spec.title,
          subtitle: resolved != null && (resolved.tracks?.isNotEmpty ?? false)
              ? '${resolved.tracks!.length} tracks · Curated for you'
              : spec.subtitle,
          coverUrl: ytCover,
          icon: v.icon,
          gradient: v.gradient,
          isLossless: false,
          customArtwork: (ytCover != null && ytCover.isNotEmpty)
              ? null
              : AnimatedPlaylistCover(
                  playlistId: spec.id,
                  title: spec.title,
                  fallbackIconCode: v.icon.codePoint,
                  trackCoverUrls: trackCovers,
                  borderRadius: BorderRadius.circular(12),
                  showEditorialTitle: true,
                ),
          explainableReason: spec.description,
          onPlay: () => _playAIPlaylist(meta),
          onTap: () => _openAIPlaylist(spec),
          onStartRadio: () => _playAIPlaylist(meta),
          onWhyThisSong: () => showTasteProfileModal(context: context, controller: widget.controller),
        );
      }).toList(),
    );
  }

  List<CandidateTrack> get _filteredPersonalizedCandidates {
    if (_selectedVibe == 'all') return _personalizedCandidates;
    final filtered = _personalizedCandidates.where((c) {
      final t = '${c.track.title} ${c.track.artistName} ${c.reason}'.toLowerCase();
      if (_selectedVibe == 'energy') {
        return t.contains('energy') || t.contains('beat') || t.contains('dance') ||
               t.contains('rock') || t.contains('bass') || t.contains('fast') || t.contains('workout');
      } else if (_selectedVibe == 'chill') {
        return t.contains('chill') || t.contains('acoustic') || t.contains('unwind') ||
               t.contains('night') || t.contains('relax') || t.contains('mellow') || t.contains('calm');
      } else if (_selectedVibe == 'focus') {
        return t.contains('focus') || t.contains('ambient') || t.contains('flow') ||
               t.contains('lo-fi') || t.contains('lofi') || t.contains('instrumental') || t.contains('study');
      } else if (_selectedVibe == 'rotation') {
        return c.reason.toLowerCase().contains('affinity') ||
               c.reason.toLowerCase().contains('repeat') ||
               c.reason.toLowerCase().contains('favor') ||
               c.reason.toLowerCase().contains('rotation');
      } else if (_selectedVibe == 'discovery') {
        return c.reason.toLowerCase().contains('acoustic') ||
               c.reason.toLowerCase().contains('discover') ||
               c.reason.toLowerCase().contains('match') ||
               c.reason.toLowerCase().contains('gem');
      }
      return true;
    }).toList();
    return filtered.isNotEmpty ? filtered : _personalizedCandidates;
  }

  Widget _buildVibeFilterBar(ArgonThemeData theme) {
    const filters = <({String id, String label, IconData icon})>[
      (id: 'all', label: 'All Picks', icon: Icons.auto_awesome_outlined),
      (id: 'energy', label: 'Energy Surge', icon: Icons.bolt_rounded),
      (id: 'chill', label: 'Chill & Unwind', icon: Icons.nights_stay_outlined),
      (id: 'focus', label: 'Deep Focus', icon: Icons.center_focus_strong_outlined),
      (id: 'rotation', label: 'Heavy Rotation', icon: Icons.favorite_border_rounded),
      (id: 'discovery', label: 'Discovery Radar', icon: Icons.radar_rounded),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: filters.map((f) {
          final isSelected = _selectedVibe == f.id;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: PressableScale(
              onPressed: () {
                setState(() {
                  _selectedVibe = f.id;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  gradient: AppSettings().appleFluidUiMode && isSelected
                      ? const LinearGradient(colors: [Color(0xFFFA2D48), Color(0xFFD61E3A)])
                      : null,
                  color: AppSettings().appleFluidUiMode
                      ? (isSelected ? null : theme.surfaceCard.withValues(alpha: theme.isLight ? 0.84 : 0.65))
                      : (AppSettings().isMinimalistHairline
                          ? (isSelected
                              ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.08 : 0.10)
                              : Colors.transparent)
                          : (isSelected
                              ? theme.accent.withValues(alpha: 0.18)
                              : theme.surfaceElevated.withValues(alpha: 0.45))),
                  borderRadius: BorderRadius.circular(AppSettings().appleFluidUiMode ? 999 : 20),
                  border: Border.all(
                    color: AppSettings().appleFluidUiMode
                        ? (isSelected
                            ? const Color(0xFFFA2D48)
                            : Colors.white.withValues(alpha: theme.isLight ? 0.25 : 0.14))
                        : (AppSettings().isMinimalistHairline
                            ? theme.textPrimary.withValues(alpha: isSelected ? 0.28 : 0.10)
                            : (isSelected ? theme.accent : theme.borderSubtle)),
                    width: AppSettings().isMinimalistHairline ? 0.8 : (isSelected ? 1.4 : 1.0),
                  ),
                  boxShadow: AppSettings().appleFluidUiMode && isSelected
                      ? [
                          BoxShadow(
                            color: const Color(0xFFFA2D48).withValues(alpha: 0.28),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      f.icon,
                      size: 14,
                      color: AppSettings().appleFluidUiMode && isSelected
                          ? Colors.white
                          : (isSelected ? theme.accent : theme.textMuted),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      f.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        letterSpacing: 0.1,
                        color: AppSettings().appleFluidUiMode && isSelected
                            ? Colors.white
                            : (isSelected ? theme.accent : theme.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  void _openAIPlaylist(PersonalizedMixSpec spec) {
    final playlist = _aiPlaylists[spec.id] ??
        Playlist(
          id: spec.id,
          title: spec.title,
          description: spec.description,
          ownerName: 'Made for You • Argon AI',
          sourceProviderId: 'ai_mix',
          isAiGenerated: true,
          mixVibe: spec.vibe,
        );

    if (widget.onOpenDetail != null) {
      widget.onOpenDetail!(playlist);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailScreen(
            item: playlist,
            onBack: () => Navigator.of(context).pop(),
            controller: widget.controller,
            onOpenDetail: widget.onOpenDetail,
          ),
        ),
      );
    }
  }

  Future<void> _playAIPlaylist(_AIPlaylistMeta meta) async {
    Playlist? playlist = _aiPlaylists[meta.id];
    if (playlist == null || (playlist.tracks?.isEmpty ?? true)) {
      final spec = PersonalizedMixService.findPresetById(meta.id) ??
          PersonalizedMixSpec(
            id: meta.id,
            title: meta.title,
            subtitle: meta.subtitle,
            description: meta.description,
            vibe: meta.vibe,
          );
      playlist = await widget.controller.generatePersonalizedMixPlaylist(spec);
      if (mounted && (playlist.tracks?.isNotEmpty ?? false)) {
        setState(() {
          _aiPlaylists[meta.id] = playlist!;
        });
      }
    }

    final queueTracks = playlist.tracks ?? <Track>[];
    if (queueTracks.isNotEmpty) {
      widget.controller.playQueue(
        queueTracks,
        context: PlaybackContext(
          title: meta.title,
          type: PlaybackContextType.playlist,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("▶ Playing AI Playlist: ${meta.title} (${queueTracks.length} tracks)"),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } else if (mounted) {
      widget.onNavigateToAIMixes?.call();
    }
  }

  Widget _buildSectionHeader(String title) {
    final isAppleUi = AppSettings().appleFluidUiMode;
    final isMinimal = AppSettings().minimalistMode;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: isAppleUi
                      ? ArgonTypography.sectionTitleOf(context).copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.7,
                        )
                      : isMinimal
                          ? ArgonTypography.sectionTitleOf(context).copyWith(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            )
                          : ArgonTypography.sectionTitleOf(context),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isAppleUi) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: theme.textMuted.withValues(alpha: 0.75),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Apple Fluid tall featured editorial hero shelf with color-matched frosted bottom captions.
  Widget _buildAppleEditorialHeroShelf(BuildContext context, ArgonThemeData theme) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final cardWidth = isMobile ? 252.0 : 288.0;
    final cardHeight = isMobile ? 316.0 : 346.0;

    final cards = <({
      String tag,
      String title,
      String subtitle,
      String? coverUrl,
      Color fallbackColor,
      VoidCallback onTap,
      VoidCallback onPlay,
    })>[];

    // 1. Pull rich Albums / Playlists / Tracks from live home feed sections
    if (_realHomeFeed != null) {
      for (final section in _realHomeFeed!.sections) {
        for (final item in section.items) {
          if (cards.length >= 4) break;
          if (item is Album) {
            cards.add((
              tag: 'FEATURED ALBUM',
              title: item.title,
              subtitle: item.artistName,
              coverUrl: item.coverUrl,
              fallbackColor: ArtworkColorExtractor.fallbackTintForSeed(item.title),
              onTap: () => widget.onOpenDetail?.call(item),
              onPlay: () => widget.onOpenDetail?.call(item),
            ));
          } else if (item is Playlist) {
            cards.add((
              tag: 'EDITORIAL PLAYLIST',
              title: item.title,
              subtitle: item.ownerName ?? section.title,
              coverUrl: item.coverUrl,
              fallbackColor: ArtworkColorExtractor.fallbackTintForSeed(item.title),
              onTap: () => widget.onOpenDetail?.call(item),
              onPlay: () => widget.onOpenDetail?.call(item),
            ));
          } else if (item is Track && cards.length < 3) {
            cards.add((
              tag: item.isLossless ? 'HI-RES PICK' : 'TOP PICK',
              title: item.title,
              subtitle: item.artistName,
              coverUrl: item.coverUrl,
              fallbackColor: ArtworkColorExtractor.fallbackTintForSeed(item.title),
              onTap: () => widget.controller.playTrackItem(item),
              onPlay: () => widget.controller.playTrackItem(item),
            ));
          }
        }
        if (cards.length >= 4) break;
      }
    }

    // 2. Supplement with Personalized Candidates & Curated AI Editorial Mixes
    for (final cand in _personalizedCandidates.take(3)) {
      if (cards.length >= 6) break;
      if (cards.any((c) => c.title == cand.track.title)) continue;
      cards.add((
        tag: cand.track.isLossless ? 'LOSSLESS FOCUS' : 'MADE FOR YOU',
        title: cand.track.title,
        subtitle: '${cand.track.artistName} • ${cand.reason}',
        coverUrl: cand.track.coverUrl,
        fallbackColor: ArtworkColorExtractor.fallbackTintForSeed(cand.track.title),
        onTap: () => widget.controller.playTrackItem(cand.track),
        onPlay: () => widget.controller.playTrackItem(cand.track),
      ));
    }

    if (cards.length < 3) {
      for (final spec in PersonalizedMixService.madeForYouSpecs().take(4)) {
        if (cards.length >= 5) break;
        final resolved = _aiPlaylists[spec.id];
        final coverUrl = (resolved?.coverUrls.isNotEmpty ?? false)
            ? resolved!.coverUrls.first
            : null;
        cards.add((
          tag: 'ARGON EDITORIAL',
          title: spec.title,
          subtitle: spec.subtitle,
          coverUrl: coverUrl,
          fallbackColor: ArtworkColorExtractor.fallbackTintForSeed(spec.title),
          onTap: () => _openAIPlaylist(spec),
          onPlay: () => _openAIPlaylist(spec),
        ));
      }
    }

    if (cards.isEmpty) return const SizedBox.shrink();

    return Column(
      key: const Key('apple_editorial_hero_shelf'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArgonScrollableShelf(
          height: cardHeight,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              physics: AppSettings().scrollPhysics,
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final card = cards[index];
                if ((card.coverUrl ?? '').isNotEmpty &&
                    ArtworkColorExtractor.peekCached(card.coverUrl) == null) {
                  ArtworkColorExtractor.extract(card.coverUrl);
                }
                final matchedColor = ArtworkColorExtractor.peekCached(card.coverUrl) ??
                    card.fallbackColor;
                final deepCaptionColor = Color.lerp(matchedColor, Colors.black, 0.42)!;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 2, bottom: 6),
                      child: Text(
                        card.tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: theme.textMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: PressableScale(
                        onPressed: card.onTap,
                        scaleDown: 0.98,
                        child: Container(
                          key: Key('apple_editorial_hero_card_$index'),
                          width: cardWidth,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: matchedColor.withValues(alpha: theme.isLight ? 0.24 : 0.34),
                                blurRadius: 22,
                                spreadRadius: -4,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (card.coverUrl != null && card.coverUrl!.isNotEmpty)
                                  ArgonArtworkImage(
                                    url: card.coverUrl,
                                    width: cardWidth,
                                    height: cardHeight,
                                    targetResolution: 480,
                                    fit: BoxFit.cover,
                                    borderRadius: BorderRadius.zero,
                                    showDepthShadow: false,
                                    showGlassBorder: false,
                                  )
                                else
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          matchedColor,
                                          deepCaptionColor,
                                          const Color(0xFF14151D),
                                        ],
                                      ),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 54,
                                        color: Colors.white.withValues(alpha: 0.72),
                                      ),
                                    ),
                                  ),

                                // Subtle top glass rim
                                Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(22),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.18),
                                        width: 1.0,
                                      ),
                                    ),
                                  ),
                                ),

                                // Color-matched frosted bottom caption
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(16, 26, 14, 14),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          deepCaptionColor.withValues(alpha: 0.80),
                                          deepCaptionColor.withValues(alpha: 0.94),
                                        ],
                                        stops: const [0.0, 0.38, 1.0],
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                card.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.4,
                                                  height: 1.15,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                card.subtitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white.withValues(alpha: 0.84),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        GestureDetector(
                                          onTap: card.onPlay,
                                          child: Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Colors.white.withValues(alpha: 0.22),
                                              border: Border.all(
                                                color: Colors.white.withValues(alpha: 0.36),
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildHorizontalShelf({required List<ShelfItemData> items}) {
    final textExtra = ((MediaQuery.textScalerOf(context).scale(16) / 16.0) - 1.0).clamp(0.0, 1.0) * 34.0;
    final shelfHeight = (238 + textExtra).ceilToDouble();

    if (_isLoading) {
      return SizedBox(
        height: shelfHeight,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: 4,
          itemBuilder: (context, i) => SkeletonShelfCard(seedIndex: i),
        ),
      );
    }

    return ArgonScrollableShelf(
      height: shelfHeight,
      builder: (context, scrollController) {
        return ListView.builder(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: AppSettings().scrollPhysics,
          itemExtent: 180,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return HoverableAlbumCard(item: item);
          },
        );
      },
    );
  }

  Widget _buildJumpBackInGrid() {
    final quickTracks = _recentLikedTracks.take(6).toList();
    if (quickTracks.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Jump Back In"),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth > 900 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: constraints.maxWidth > 600 ? 4.2 : 3.2,
              ),
              itemCount: quickTracks.length,
              itemBuilder: (context, index) {
                final t = quickTracks[index];
                return _buildQuickPickCard(
                  title: t.title,
                  subtitle: t.artistName,
                  gradient: theme.accentGradient,
                  icon: Icons.music_note_rounded,
                  coverUrl: t.coverUrl,
                  onTap: () => widget.controller.playTrackItem(t),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildQuickPickCard({
    required String title,
    required String subtitle,
    required Gradient gradient,
    required IconData icon,
    String? coverUrl,
    required VoidCallback onTap,
  }) {
    final theme = ArgonTheme.of(context);
    return GlassContainer(
      useBackdropFilter: false,
      padding: EdgeInsets.zero,
      borderRadius: ArgonRadii.radiusMd,
      onTap: onTap,
      child: Row(
        children: [
          if (coverUrl != null && coverUrl.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(ArgonRadii.md)),
              child: SizedBox(
                width: 58,
                height: 58,
                child: ArgonArtworkImage(
                  url: coverUrl,
                  width: 58,
                  height: 58,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(ArgonRadii.md)),
                  fallbackIcon: icon,
                ),
              ),
            )
          else
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                gradient: gradient,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(ArgonRadii.md)),
              ),
              child: Icon(icon, color: Colors.white, size: 26),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(right: 12),
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.isLight ? Colors.black12 : Colors.white12,
            ),
            child: Icon(Icons.play_arrow_rounded, color: theme.isLight ? Colors.black87 : Colors.white, size: 20),
          ),
        ],
      ),
    );
  }

  /// Mock screen provided strictly for test harnesses expecting test album taps.
  Widget _buildMockScreenForTesting() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _getTimeGreeting(),
                  style: ArgonTypography.heroTitleOf(context).copyWith(fontSize: 24),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: Icon(Icons.psychology_rounded, color: theme.accent),
                onPressed: () => showTasteProfileModal(context: context, controller: widget.controller),
                tooltip: "Your Taste Profile",
              ),
            ],
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, constraints) {
              return GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: 3.2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildQuickPickCard(
                    title: "Daft Punk — Random Access Memories",
                    subtitle: "Album • 2013",
                    gradient: const LinearGradient(colors: [Color(0xFF7209B7), Color(0xFF3A0CA3)]),
                    icon: Icons.album_rounded,
                    onTap: () {
                      const album = Album(
                        id: 'ram_album',
                        title: 'Random Access Memories',
                        artistName: 'Daft Punk',
                        releaseYear: 2013,
                        trackCount: 13,
                        sourceProviderId: 'local',
                      );
                      widget.onOpenDetail?.call(album);
                    },
                  ),
                  _buildQuickPickCard(
                    title: "Pink Floyd — The Dark Side of the Moon",
                    subtitle: "Album • 1973",
                    gradient: const LinearGradient(colors: [Color(0xFF00F5D4), Color(0xFF00BBF9)]),
                    icon: Icons.graphic_eq_rounded,
                    onTap: () {
                      const album = Album(
                        id: 'pf_album',
                        title: 'The Dark Side of the Moon',
                        artistName: 'Pink Floyd',
                        releaseYear: 1973,
                        trackCount: 10,
                        sourceProviderId: 'local',
                      );
                      widget.onOpenDetail?.call(album);
                    },
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 32),
          _buildSectionHeader("Mixes"),
          const SizedBox(height: 16),
          _buildAIPersonalizedPlaylistsShelf(theme),
          const SizedBox(height: 32),
          _buildSectionHeader("Made for you"),
          const SizedBox(height: 16),
          _buildHorizontalShelf(
            items: [
              for (final entry in PersonalizedMixService.madeForYouSpecs().asMap().entries)
                () {
                  final spec = entry.value;
                  const icons = [
                    Icons.radar_rounded,
                    Icons.graphic_eq_rounded,
                    Icons.electric_bolt_rounded,
                    Icons.nightlight_round,
                    Icons.nature_people_rounded,
                  ];
                  const gradients = [
                    LinearGradient(colors: [Color(0xFF9D4EDD), Color(0xFF00F5D4)]),
                    LinearGradient(colors: [Color(0xFF00F5D4), Color(0xFF00BBF9)]),
                    LinearGradient(colors: [Color(0xFFFF007F), Color(0xFF7928CA)]),
                    LinearGradient(colors: [Color(0xFF3A0CA3), Color(0xFF4361EE)]),
                    LinearGradient(colors: [Color(0xFFF77F00), Color(0xFFD62828)]),
                  ];
                  return ShelfItemData(
                    title: spec.title,
                    subtitle: spec.subtitle,
                    icon: icons[entry.key % icons.length],
                    gradient: gradients[entry.key % gradients.length],
                    isLossless: spec.preferLossless,
                    explainableReason: spec.description,
                    onPlay: () => _openAIPlaylist(spec),
                    onTap: () => _openAIPlaylist(spec),
                    onStartRadio: () => showTasteProfileModal(context: context, controller: widget.controller),
                    onWhyThisSong: () => showTasteProfileModal(context: context, controller: widget.controller),
                  );
                }(),
            ],
          ),
        ],
      ),
    );
  }
}

class _AIPlaylistMeta {
  final String id;
  final String title;
  final String subtitle;
  final String description;
  final LinearGradient gradient;
  final IconData icon;
  final String vibe;

  const _AIPlaylistMeta({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.gradient,
    required this.icon,
    required this.vibe,
  });
}
