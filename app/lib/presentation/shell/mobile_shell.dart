import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/platform/platform_media_service.dart';
import '../../core/services/performance_manager.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/shortcuts/app_shortcuts.dart';
import '../../core/widgets/argon_shell_backdrop.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../screens/artist_screen.dart';
import '../screens/detail_screen.dart';
import '../screens/explore_screen.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../screens/fullscreen_now_playing.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import '../widgets/settings/shortcuts_dialog.dart';
import '../widgets/listen_together/floating_reactions_overlay.dart';
import '../widgets/companion/argonman_companion.dart';
import 'mobile_bottom_nav.dart';
import 'mobile_mini_player.dart';
import 'page_transition.dart';
import 'sidebar.dart';

class MobileShell extends StatefulWidget {
  final PlayerController controller;

  const MobileShell({
    super.key,
    required this.controller,
  });

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  static const List<ShellNavPage> _tabPages = [
    ShellNavPage.home,
    ShellNavPage.explore,
    ShellNavPage.library,
    ShellNavPage.search,
    ShellNavPage.settings,
  ];

  ShellNavPage _currentPage = ShellNavPage.home;
  dynamic _selectedDetail;
  bool _showFullscreenNowPlaying = false;
  bool _openInVideoMode = false;
  late final Map<ShellNavPage, Widget> _pageCache = {};
  late final ValueNotifier<bool> _hasTrackNotifier;

  @override
  void initState() {
    super.initState();
    _hasTrackNotifier = ValueNotifier<bool>(widget.controller.currentTrack != null);
    widget.controller.addListener(_syncHasTrack);
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    PlatformMediaService.instance.attach(widget.controller);
    widget.controller.openMusicVideoNotifier.addListener(_onOpenMusicVideoRequested);
    // Lazy-initialize pages on demand (cuts Android startup RAM & eliminates cold-start lag)
    _pageCache[ShellNavPage.home] = _createPage(ShellNavPage.home);
  }

  void _syncHasTrack() {
    final hasTrack = widget.controller.currentTrack != null;
    if (_hasTrackNotifier.value != hasTrack) {
      _hasTrackNotifier.value = hasTrack;
    }
  }

  Widget _createPage(ShellNavPage page) {
    switch (page) {
      case ShellNavPage.home:
        return HomeScreen(
          controller: widget.controller,
          onOpenDetail: _openDetail,
          onNavigateToAIMixes: () => _onSelectPage(ShellNavPage.home),
        );
      case ShellNavPage.explore:
        return ExploreScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.search:
        return SearchScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.library:
        return LibraryScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.aiMixes:
        return HomeScreen(
          controller: widget.controller,
          onOpenDetail: _openDetail,
        );
      case ShellNavPage.settings:
        return SettingsScreen(controller: widget.controller);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncHasTrack);
    _hasTrackNotifier.dispose();
    widget.controller.openMusicVideoNotifier.removeListener(_onOpenMusicVideoRequested);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    PlatformMediaService.instance.detach();
    super.dispose();
  }

  String? _activeShellGuideId() {
    if (_showFullscreenNowPlaying) return 'now_playing';
    if (_currentPage == ShellNavPage.settings) return null;
    switch (_currentPage) {
      case ShellNavPage.home:
        return 'home';
      case ShellNavPage.explore:
        return 'explore';
      case ShellNavPage.search:
        return 'search';
      case ShellNavPage.library:
        return 'library';
      case ShellNavPage.aiMixes:
        return 'mixes';
      case ShellNavPage.settings:
        return null;
    }
  }

  void _onOpenMusicVideoRequested() {
    if (!mounted) return;
    setState(() {
      _openInVideoMode = true;
      _showFullscreenNowPlaying = true;
    });
  }

  bool _handleGlobalKey(KeyEvent event) {
    return AppShortcutManager.instance.handleKeyEvent(
      event,
      widget.controller,
      onNavigate: _onSelectPage,
      onShellAction: (action) {
        if (action == AppShortcutAction.closeModal) {
          if (_showFullscreenNowPlaying) {
            setState(() {
              _showFullscreenNowPlaying = false;
              _openInVideoMode = false;
            });
            return true;
          } else if (_selectedDetail != null) {
            _closeDetail();
            return true;
          } else if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
            return true;
          }
        } else if (action == AppShortcutAction.fullscreenPlayer) {
          if (widget.controller.currentTrack != null) {
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() {
              _showFullscreenNowPlaying = !_showFullscreenNowPlaying;
              if (!_showFullscreenNowPlaying) _openInVideoMode = false;
            });
            return true;
          }
        } else if (action == AppShortcutAction.lyrics) {
          if (AppSettings().openLyricsInFullscreenByDefault) {
            FullscreenLyricsScreen.show(context, widget.controller);
            return true;
          }
          if (_showFullscreenNowPlaying) {
            widget.controller.requestToggleLyricsPanel();
            return true;
          }
        } else if (action == AppShortcutAction.fullscreenLyrics) {
          FullscreenLyricsScreen.show(context, widget.controller);
          return true;
        } else if (action == AppShortcutAction.cheatSheet) {
          showShortcutsCheatSheetModal(context);
          return true;
        }
        return false;
      },
    );
  }

  void _openDetail(dynamic item) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selectedDetail = item;
    });
  }

  void _closeDetail() {
    setState(() {
      _selectedDetail = null;
    });
  }

  void _onSelectPage(ShellNavPage page) {
    FocusManager.instance.primaryFocus?.unfocus();
    final normalized = page == ShellNavPage.aiMixes ? ShellNavPage.home : page;
    // Keep Home + active tab resident; evict off-screen secondary tabs to keep Android RAM lean.
    _pageCache.removeWhere(
      (k, _) => k != normalized && k != ShellNavPage.home,
    );
    _pageCache.putIfAbsent(normalized, () => _createPage(normalized));
    AppPerformanceManager.trimImageCacheIfNeeded();
    if (_selectedDetail == null && _currentPage == normalized) return;
    setState(() {
      _selectedDetail = null;
      _currentPage = normalized;
    });
  }

  Widget _buildViewportContent() {
    final activePage = _currentPage == ShellNavPage.aiMixes ? ShellNavPage.home : _currentPage;
    _pageCache.putIfAbsent(activePage, () => _createPage(activePage));
    final activeIndex = _tabPages.indexOf(activePage).clamp(0, _tabPages.length - 1);

    final tabsStack = IndexedStack(
      index: activeIndex,
      children: _tabPages.map((page) {
        final cached = _pageCache[page];
        if (cached == null) return const SizedBox.shrink();
        final isActive = page == activePage &&
            _selectedDetail == null &&
            !_showFullscreenNowPlaying;
        return TickerMode(
          enabled: isActive,
          child: RepaintBoundary(child: cached),
        );
      }).toList(growable: false),
    );

    final Widget? detailWidget = _selectedDetail == null
        ? null
        : (_selectedDetail is Artist
            ? ArtistScreen(
                key: ValueKey('artist_${_selectedDetail.hashCode}'),
                artist: _selectedDetail as Artist,
                onBack: _closeDetail,
                controller: widget.controller,
                onOpenDetail: _openDetail,
              )
            : DetailScreen(
                key: ValueKey('detail_${_selectedDetail.hashCode}'),
                item: _selectedDetail,
                onBack: _closeDetail,
                controller: widget.controller,
                onOpenDetail: _openDetail,
              ));

    return ArgonDetailOverlayTransition(
      detailChild: detailWidget,
      detailIdentity: _selectedDetail,
      backgroundChild: tabsStack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final theme = ArgonTheme.of(context);
        return PopScope(
          canPop: !_showFullscreenNowPlaying && _selectedDetail == null && _currentPage == ShellNavPage.home,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_showFullscreenNowPlaying) {
              setState(() {
                _showFullscreenNowPlaying = false;
                _openInVideoMode = false;
              });
            } else if (_selectedDetail != null) {
              _closeDetail();
            } else if (_currentPage != ShellNavPage.home) {
              _onSelectPage(ShellNavPage.home);
            }
          },
          child: Scaffold(
            backgroundColor: theme.background,
            body: FloatingReactionsOverlay(
              child: ArgonShellBackdrop(
                controller: widget.controller,
                child: Stack(
                children: [
                  // 1. Permanently Viewport-Anchored Main Layout: Content + Bottom Player/Nav
                  Positioned.fill(
                    child: Column(
                      children: [
                        // Scrollable Center Content constrained cleanly to the remaining viewport
                        Expanded(
                          child: SafeArea(
                            bottom: false,
                            child: _buildViewportContent(),
                          ),
                        ),

                        // Permanently Anchored Bottom Elements (Mini-Player + Pill Nav)
                        SafeArea(
                          top: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Floating Mini-Player (isolated from position ticks; only toggles on track presence)
                              ValueListenableBuilder<bool>(
                                valueListenable: _hasTrackNotifier,
                                builder: (context, hasTrack, _) {
                                  if (!hasTrack) {
                                    return const SizedBox.shrink(
                                      key: ValueKey('mobile_mini_player_hidden'),
                                    );
                                  }
                                  return RepaintBoundary(
                                    key: const ValueKey('mobile_mini_player_visible'),
                                    child: ListenableBuilder(
                                      listenable: widget.controller,
                                      builder: (context, _) => MobileMiniPlayer(
                                        controller: widget.controller,
                                        onOpenFullscreen: () => setState(() => _showFullscreenNowPlaying = true),
                                        onOpenDetail: _openDetail,
                                      ),
                                    ),
                                  );
                                },
                              ),

                              // Floating Glass Pill Bottom Nav
                              RepaintBoundary(
                                child: MobileBottomNav(
                                  currentPage: _currentPage,
                                  onPageSelected: _onSelectPage,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 2. Full-Screen Now Playing View Overlay (Smooth Rise + Morph)
                  ArgonNowPlayingOverlayTransition(
                    visible: _showFullscreenNowPlaying,
                    builder: () => FullscreenNowPlaying(
                      controller: widget.controller,
                      startInMusicVideo: _openInVideoMode,
                      onClose: () => setState(() {
                        _showFullscreenNowPlaying = false;
                        _openInVideoMode = false;
                      }),
                      enableAmbientAnimation: !settings.reduceMotion,
                      onOpenDetail: _openDetail,
                    ),
                  ),

                  // 3. ArgonMan One-Time Interactive Snowman Guide
                  if (_activeShellGuideId() != null)
                    ArgonManGuideOverlay(
                      guideId: _activeShellGuideId()!,
                      padding: EdgeInsets.only(
                        right: 14,
                        left: 14,
                        bottom: _showFullscreenNowPlaying ? 20 : 148,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      },
    );
  }
}
