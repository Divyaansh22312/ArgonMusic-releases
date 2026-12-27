import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/performance_manager.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../screens/artist_screen.dart';
import '../screens/constellation_ambient_screen.dart';
import '../screens/detail_screen.dart';
import '../widgets/account/account_management_dialog.dart';
import '../screens/explore_screen.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../screens/fullscreen_now_playing.dart';
import '../screens/history_screen.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import 'bottom_player_bar.dart';
import 'page_transition.dart';
import 'right_panel.dart';
import 'sidebar.dart';
import '../../core/platform/desktop_widget_service.dart';
import '../../core/platform/platform_media_service.dart';
import '../../core/platform/windows_integration_service.dart';
import '../../core/widgets/argon_shell_backdrop.dart';
import '../widgets/player/mini_player_dialog.dart';
import '../widgets/player/taskbar_expanded_player.dart';
import '../widgets/sleep/sleep_timer_modal.dart';
import '../../core/shortcuts/app_shortcuts.dart';
import '../widgets/settings/shortcuts_dialog.dart';
import '../widgets/listen_together/floating_reactions_overlay.dart';
import '../widgets/companion/argonman_companion.dart';

class DesktopShell extends StatefulWidget {
  final PlayerController controller;

  const DesktopShell({
    super.key,
    required this.controller,
  });

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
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
  bool _openInVisualizerMode = false;
  final FocusNode _keyboardFocus = FocusNode();
  final Map<ShellNavPage, Widget> _pageCache = {};
  Timer? _idleLockTimer;
  bool _idleLockTriggeredForCurrentPause = false;
  bool _sidebarCollapsed = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    PlatformMediaService.instance.attach(widget.controller);
    WindowsIntegrationService.instance.attach(playerController: widget.controller);
    DesktopWidgetService.instance.attach(widget.controller);
    WindowsIntegrationService.instance.openTaskbarExpandedPlayerNotifier
        .addListener(_onOpenTaskbarExpandedPlayer);
    widget.controller.openMusicVideoNotifier.addListener(_onOpenMusicVideoRequested);
    if (!kIsWeb &&
        Platform.isWindows &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      _idleLockTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_checkIdleAmbientLock()),
      );
    }
    // Lazy-initialize pages on demand so startup only builds HomeScreen
    // instead of keeping all 6 heavy screens resident in Windows RAM.
    _pageCache[ShellNavPage.home] = _createPage(ShellNavPage.home);
  }

  Widget _createPage(ShellNavPage page) {
    switch (page) {
      case ShellNavPage.home:
      case ShellNavPage.aiMixes:
        return HomeScreen(
          controller: widget.controller,
          onOpenDetail: _openDetail,
        );
      case ShellNavPage.explore:
        return ExploreScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.search:
        return SearchScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.library:
        return LibraryScreen(controller: widget.controller, onOpenDetail: _openDetail);
      case ShellNavPage.settings:
        return SettingsScreen(controller: widget.controller);
    }
  }

  @override
  void dispose() {
    _idleLockTimer?.cancel();
    _idleLockTimer = null;
    widget.controller.openMusicVideoNotifier.removeListener(_onOpenMusicVideoRequested);
    WindowsIntegrationService.instance.openTaskbarExpandedPlayerNotifier
        .removeListener(_onOpenTaskbarExpandedPlayer);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    PlatformMediaService.instance.detach();
    WindowsIntegrationService.instance.detach();
    DesktopWidgetService.instance.detach();
    _keyboardFocus.dispose();
    super.dispose();
  }

  Future<void> _checkIdleAmbientLock() async {
    if (!mounted) return;
    final mins = AppSettings().constellationAutoLockMinutes;
    if (mins <= 0 ||
        !widget.controller.isPlaying ||
        ConstellationAmbientScreen.isCurrentlyOpen) {
      return;
    }
    final idleSec =
        await WindowsIntegrationService.instance.getSystemIdleSeconds();
    if (!mounted || ConstellationAmbientScreen.isCurrentlyOpen) return;
    if (idleSec < mins * 60) {
      _idleLockTriggeredForCurrentPause = false;
      return;
    }
    if (_idleLockTriggeredForCurrentPause) return;
    _idleLockTriggeredForCurrentPause = true;
    await ConstellationAmbientScreen.show(
      context,
      widget.controller,
      startInLockMode: true,
      autoFullscreenOnDesktop: true,
    );
  }

  void _onOpenTaskbarExpandedPlayer() {
    if (!mounted) return;
    unawaited(TaskbarExpandedPlayerModal.show(context, widget.controller));
  }

  void _onOpenMusicVideoRequested() {
    if (!mounted) return;
    setState(() {
      _openInVideoMode = true;
      _showFullscreenNowPlaying = true;
    });
  }

  String? _activeShellGuideId() {
    if (_showFullscreenNowPlaying) return 'now_playing';
    if (_currentPage == ShellNavPage.settings) return null; // SettingsScreen handles its own section guides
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

  bool _handleGlobalKey(KeyEvent event) {
    // PC Fullscreen F11 -> Ambient Display Mode!
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.f11 &&
        !ConstellationAmbientScreen.isCurrentlyOpen &&
        (_showFullscreenNowPlaying || WindowsIntegrationService.instance.isFullscreen)) {
      unawaited(ConstellationAmbientScreen.show(
        context,
        widget.controller,
        autoFullscreenOnDesktop: true,
      ));
      return true;
    }
    return AppShortcutManager.instance.handleKeyEvent(
      event,
      widget.controller,
      onNavigate: _onSelectPage,
      onShellAction: _handleShellAction,
    );
  }

  bool _handleShellAction(AppShortcutAction action) {
    switch (action) {
      case AppShortcutAction.closeModal:
        if (_showFullscreenNowPlaying) {
          setState(() {
            _showFullscreenNowPlaying = false;
            _openInVideoMode = false;
            _openInVisualizerMode = false;
          });
          return true;
        } else if (_selectedDetail != null) {
          _closeDetail();
          return true;
        } else if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return true;
        }
        return false;
      case AppShortcutAction.fullscreenPlayer:
        if (widget.controller.currentTrack != null) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _showFullscreenNowPlaying = !_showFullscreenNowPlaying;
            if (!_showFullscreenNowPlaying) {
              _openInVideoMode = false;
              _openInVisualizerMode = false;
            }
          });
        }
        return true;
      case AppShortcutAction.miniPlayer:
        showMiniPlayerDialog(context, widget.controller);
        return true;
      case AppShortcutAction.sleepTimer:
        showSleepTimerModal(context, widget.controller);
        return true;
      case AppShortcutAction.cheatSheet:
        showShortcutsCheatSheetModal(context);
        return true;
      case AppShortcutAction.lyrics:
        if (AppSettings().openLyricsInFullscreenByDefault) {
          FullscreenLyricsScreen.show(context, widget.controller);
          return true;
        }
        if (_showFullscreenNowPlaying) {
          widget.controller.requestToggleLyricsPanel();
        } else {
          if (!widget.controller.isRightPanelOpen) {
            widget.controller.toggleRightPanel();
          }
          widget.controller.requestToggleLyricsPanel();
        }
        return true;
      case AppShortcutAction.fullscreenLyrics:
        FullscreenLyricsScreen.show(context, widget.controller);
        return true;
      case AppShortcutAction.visualizer:
        if (widget.controller.currentTrack != null) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            if (_showFullscreenNowPlaying && _openInVisualizerMode) {
              _showFullscreenNowPlaying = false;
              _openInVisualizerMode = false;
            } else {
              _openInVideoMode = false;
              _openInVisualizerMode = true;
              _showFullscreenNowPlaying = true;
            }
          });
        }
        return true;
      default:
        return false;
    }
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
    // Keep Home + active tab resident; evict heavy off-screen tabs (Explore, Search, Settings)
    // so steady-state RAM stays lean instead of accumulating all 5 full widget trees in memory.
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

  String? _activeSidebarPlaylistId() {
    final det = _selectedDetail;
    if (det is Playlist) return det.id;
    return null;
  }

  Future<void> _showQuickCreatePlaylistDialog() async {
    final theme = ArgonTheme.of(context);
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    try {
      final created = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: theme.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.borderLight),
          ),
          title: Text(
            'New Playlist',
            style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                autofocus: true,
                style: TextStyle(color: theme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Playlist name',
                  hintStyle: TextStyle(color: theme.textMuted),
                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Description (optional)',
                  hintStyle: TextStyle(color: theme.textMuted),
                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.accent,
                foregroundColor: theme.playButtonForeground,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (created == true && titleCtrl.text.trim().isNotEmpty && mounted) {
        final name = titleCtrl.text.trim();
        final desc = descCtrl.text.trim();
        final id = 'pl_${DateTime.now().millisecondsSinceEpoch}';
        await widget.controller.database.createPlaylist(
          id: id,
          name: name,
          description: desc.isNotEmpty ? desc : 'Created by ${AppSettings().effectiveCreatorName}',
          colorValue: theme.accent.toARGB32(),
          iconCode: Icons.music_note_rounded.codePoint,
        );
        if (mounted) {
          _openDetail(Playlist(
            id: id,
            title: name,
            description: desc.isNotEmpty ? desc : 'Created by ${AppSettings().effectiveCreatorName}',
            sourceProviderId: 'local',
          ));
        }
      }
    } finally {
      titleCtrl.dispose();
      descCtrl.dispose();
    }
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

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    // Global shortcuts are already handled once via HardwareKeyboard in _handleGlobalKey
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final theme = ArgonTheme.of(context);
        return Focus(
          focusNode: _keyboardFocus,
          autofocus: true,
          onKeyEvent: _handleKey,
          child: Scaffold(
            backgroundColor: theme.background,
            body: FloatingReactionsOverlay(
              child: ArgonShellBackdrop(
                controller: widget.controller,
                child: Stack(
                children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Responsive threshold: auto-hide right panel when width is constrained
                    final isCompact = constraints.maxWidth < 1050;
                    final isNarrow = constraints.maxWidth < 820;
                    final isRail = isNarrow || _sidebarCollapsed;

                    return SafeArea(
                      child: Column(
                        children: [
                          // Main Body: Seamless Glide Sidebar + Content Canvas + Optional Right Panel
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 1. Left Sidebar (glides smoothly between 244px and 72px rail)
                                AnimatedContainer(
                                  duration: settings.reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  width: isRail ? 72 : 244,
                                  child: ArgonSidebar(
                                    currentPage: _currentPage,
                                    onPageSelected: _onSelectPage,
                                    isRail: isRail,
                                    controller: widget.controller,
                                    activePlaylistId: _activeSidebarPlaylistId(),
                                    onToggleCollapse: isNarrow
                                        ? null
                                        : () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                                    onCreatePlaylist: _showQuickCreatePlaylistDialog,
                                    onLocalPlaylistSelected: (pl) {
                                      _openDetail(Playlist(
                                        id: pl.id,
                                        title: pl.name,
                                        description: pl.description,
                                        sourceProviderId: 'local',
                                      ));
                                    },
                                    onPlaylistSelected: (name) {
                                      if (name == "Account") {
                                        AccountManagementDialog.show(context, widget.controller);
                                      } else if (name == "History" || name == "Listening History") {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => HistoryScreen(controller: widget.controller),
                                          ),
                                        );
                                      } else if (name == "Liked Songs") {
                                        _openDetail(const Playlist(
                                          id: 'liked_songs',
                                          title: 'Liked Songs',
                                          description: 'Your favorite tracks',
                                          sourceProviderId: 'local',
                                        ));
                                      } else if (name == "Downloads") {
                                        _openDetail(const Playlist(
                                          id: 'downloads',
                                          title: 'Downloads',
                                          description: 'Downloaded tracks available offline',
                                          sourceProviderId: 'local',
                                        ));
                                      } else {
                                        _openDetail(Playlist(
                                          id: 'pl_${name.hashCode}',
                                          title: name,
                                          sourceProviderId: 'local',
                                        ));
                                      }
                                    },
                                  ),
                                ),

                                // 2. Center Content Canvas (instant 0ms lazy IndexedStack; zero saveLayer fades)
                                Expanded(
                                  child: _buildViewportContent(),
                                ),

                                // 3. Right Now-Playing Panel (Smooth Slide + Width Transition)
                                RepaintBoundary(
                                  child: ListenableBuilder(
                                    listenable: widget.controller,
                                    builder: (context, _) {
                                      final showRightPanel = widget.controller.isRightPanelOpen && !isCompact;
                                      return ArgonSlidePanelTransition(
                                        visible: showRightPanel,
                                        width: 320,
                                        builder: () => ArgonRightPanel(
                                          controller: widget.controller,
                                          onOpenSignalPath: () {},
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // 4. Bottom Liquid Player Bar (isolated RepaintBoundary)
                          RepaintBoundary(
                            child: SizedBox(
                              height: 98,
                              child: ListenableBuilder(
                                listenable: widget.controller,
                                builder: (context, _) => ArgonBottomPlayerBar(
                                  controller: widget.controller,
                                  onOpenSignalPath: () {},
                                  onOpenFullscreen: () {
                                    FocusManager.instance.primaryFocus?.unfocus();
                                    setState(() => _showFullscreenNowPlaying = true);
                                  },
                                  onOpenDetail: _openDetail,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                // Full-Screen Now Playing View (Smooth Rise + Morph Overlay)
                ArgonNowPlayingOverlayTransition(
                  visible: _showFullscreenNowPlaying,
                  builder: () => FullscreenNowPlaying(
                    controller: widget.controller,
                    startInMusicVideo: _openInVideoMode,
                    startInVisualizer: _openInVisualizerMode,
                    onClose: () => setState(() {
                      _showFullscreenNowPlaying = false;
                      _openInVideoMode = false;
                      _openInVisualizerMode = false;
                    }),
                    enableAmbientAnimation: !settings.reduceMotion,
                    onOpenDetail: _openDetail,
                  ),
                ),

                // ArgonMan One-Time Interactive Snowman Guide
                if (_activeShellGuideId() != null)
                  ArgonManGuideOverlay(
                    guideId: _activeShellGuideId()!,
                    padding: EdgeInsets.only(
                      right: 20,
                      left: 20,
                      bottom: _showFullscreenNowPlaying ? 24 : 112,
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
