import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';

/// Fullscreen, high-contrast Car Mode with full-bleed cover art background,
/// persistent right-hand Up Next queue, and an in-mode Back/Browse & Search view
/// so you can scroll and search for new songs effortlessly while keeping controls huge.
class CarModeScreen extends StatefulWidget {
  final PlayerController controller;
  final String? connectedDeviceName;

  const CarModeScreen({
    super.key,
    required this.controller,
    this.connectedDeviceName,
  });

  static Future<void> show(
    BuildContext context,
    PlayerController controller, {
    String? deviceName,
  }) {
    AppSettings().setCarModeEnabled(true);
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, __, ___) => CarModeScreen(
          controller: controller,
          connectedDeviceName: deviceName,
        ),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            child: child,
          );
        },
      ),
    ).whenComplete(() => AppSettings().setCarModeEnabled(false));
  }

  @override
  State<CarModeScreen> createState() => _CarModeScreenState();
}

class _CarModeScreenState extends State<CarModeScreen> {
  static const Color _driveBg = Color(0xFF050608);
  static const Color _driveSurface = Color(0xCC12151C);
  static const Color _driveBorder = Color(0x44FFFFFF);
  static const Color _driveAccent = Color(0xFFF6C244);
  static const Color _driveAccentInk = Color(0xFF090A0D);
  static const Color _driveLossless = Color(0xFF34D399);

  bool _browseOpen = false;
  bool _showCompactQueue = true;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  bool _isSearching = false;
  List<Track> _searchResults = const [];
  List<Track> _recentTracks = const [];

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    }
    _loadQuickBrowseTracks();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  Future<void> _loadQuickBrowseTracks() async {
    try {
      final recent = await widget.controller.database.getDeduplicatedListeningHistory(limit: 24);
      if (!mounted) return;
      setState(() {
        _recentTracks = recent
            .map((h) => Track(
                  id: h.trackId,
                  title: h.title,
                  artistName: h.artistName,
                  albumName: h.albumName ?? '',
                  durationMs: h.durationMs,
                  coverUrl: h.coverUrl,
                  sourceProviderId: h.sourceProviderId,
                ))
            .toList();
      });
    } catch (_) {}
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _searchResults = const [];
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final res = await widget.controller.repository.unifiedSearch(q);
        if (!mounted) return;
        setState(() {
          _searchResults = res.tracks.take(20).toList();
          _isSearching = false;
        });
      } catch (_) {
        if (mounted) setState(() => _isSearching = false);
      }
    });
  }

  String _fmtMs(int ms) {
    final s = (ms ~/ 1000).clamp(0, 36000);
    final min = s ~/ 60;
    final sec = s % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  Color _ambientForTrack(Track? track, Color fallback) {
    if (track == null) return fallback;
    final extracted = ArtworkColorExtractor.peekCached(track.coverUrl);
    if (extracted != null) return extracted;
    ArtworkColorExtractor.extract(track.coverUrl);
    return Color.lerp(fallback, const Color(0xFF1F2430), 0.5) ?? fallback;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Scaffold(
      backgroundColor: _driveBg,
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final track = widget.controller.currentTrack;
          final isPlaying = widget.controller.isPlaying;
          final queue = widget.controller.queue;
          final currentIdx = widget.controller.queueIndex;
          final ambientColor = _ambientForTrack(track, _driveAccent);

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Fullscreen Cover Art Background (ambient blurred-look wash + dark scrim)
              if (track != null && (track.coverUrl ?? '').trim().isNotEmpty)
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 520),
                    child: SizedBox.expand(
                      key: ValueKey('car_bg_${track.id}'),
                      child: Image.network(
                        ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 640),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => const ColoredBox(color: _driveBg),
                      ),
                    ),
                  ),
                ),

              // 2. Deep cinematic scrim & ambient color vignette for road-safe AAA legibility
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        ambientColor.withValues(alpha: 0.34),
                        Colors.black.withValues(alpha: 0.86),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),

              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final showSplitQueue = constraints.maxWidth >= 620;

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      child: Column(
                        children: [
                          _buildTopBar(context, theme, showSplitQueue: showSplitQueue),
                          const SizedBox(height: 12),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 260),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: _browseOpen
                                  ? _buildBrowseAndSearchPanel(theme)
                                  : _buildMainPlayerStage(
                                      context: context,
                                      theme: theme,
                                      track: track,
                                      isPlaying: isPlaying,
                                      queue: queue,
                                      currentIdx: currentIdx,
                                      showSplitQueue: showSplitQueue,
                                      constraints: constraints,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    ArgonThemeData theme, {
    required bool showSplitQueue,
  }) {
    final compact = !showSplitQueue;
    return Row(
      children: [
        // Back / Search & Browse toggle button
        FilledButton.icon(
          key: const Key('car_mode_browse_btn'),
          onPressed: () {
            setState(() => _browseOpen = !_browseOpen);
            if (_browseOpen && _recentTracks.isEmpty) {
              _loadQuickBrowseTracks();
            }
          },
          icon: Icon(
            _browseOpen ? Icons.arrow_back_rounded : Icons.search_rounded,
            size: 18,
          ),
          label: Text(
            _browseOpen ? (compact ? 'Back' : 'Back to Player') : (compact ? 'Search' : 'Browse & Search'),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 12.5 : 14),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: _browseOpen ? _driveAccent : _driveSurface,
            foregroundColor: _browseOpen ? _driveAccentInk : Colors.white,
            side: BorderSide(
              color: _browseOpen ? _driveAccent : _driveBorder,
              width: 1.2,
            ),
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: compact ? 8 : 12),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        SizedBox(width: compact ? 4 : 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 13, vertical: compact ? 6 : 9),
              decoration: BoxDecoration(
                color: _driveSurface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: _driveAccent.withValues(alpha: 0.55), width: 1.2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.directions_car_filled_rounded, color: _driveAccent, size: 16),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      (widget.connectedDeviceName != null && widget.connectedDeviceName!.isNotEmpty)
                          ? (compact ? widget.connectedDeviceName! : 'Car Mode · ${widget.connectedDeviceName}')
                          : 'Car Mode',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: compact ? 12 : 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!showSplitQueue && !_browseOpen) ...[
          const SizedBox(width: 6),
          IconButton.filledTonal(
            tooltip: _showCompactQueue ? 'Hide Queue' : 'Show Queue',
            style: IconButton.styleFrom(
              backgroundColor: _showCompactQueue ? _driveAccent : _driveSurface,
              foregroundColor: _showCompactQueue ? _driveAccentInk : Colors.white,
              padding: const EdgeInsets.all(8),
              minimumSize: const Size(36, 36),
            ),
            onPressed: () => setState(() => _showCompactQueue = !_showCompactQueue),
            icon: const Icon(Icons.queue_music_rounded, size: 19),
          ),
        ],
        const SizedBox(width: 6),
        FilledButton.icon(
          key: const Key('car_mode_exit_btn'),
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded, size: 18),
          label: Text('Exit', style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 12.5 : 14)),
          style: FilledButton.styleFrom(
            backgroundColor: _driveSurface,
            foregroundColor: Colors.white,
            side: const BorderSide(color: _driveBorder, width: 1.2),
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: compact ? 8 : 12),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  Widget _buildMainPlayerStage({
    required BuildContext context,
    required ArgonThemeData theme,
    required Track? track,
    required bool isPlaying,
    required List<Track> queue,
    required int currentIdx,
    required bool showSplitQueue,
    required BoxConstraints constraints,
  }) {
    final shortHeight = constraints.maxHeight < 520;
    final playerColumn = GestureDetector(
      key: const ValueKey('car_mode_player_stage'),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -320) widget.controller.next();
        if (v > 320) widget.controller.previous();
      },
      child: LayoutBuilder(
        builder: (context, pConstraints) {
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: pConstraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildArtworkAndMetadata(track, isWide: showSplitQueue, compactHeight: shortHeight),
                  const SizedBox(height: 8),
                  _buildProgressBar(track),
                  const SizedBox(height: 8),
                  _buildTransportControls(
                    isPlaying,
                    track: track,
                    isCompact: constraints.maxWidth < 400 || shortHeight,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (showSplitQueue) {
      // Landscape / Tablet / Desktop: Player on Left, Live Scrollable Queue on Right!
      return Row(
        key: const ValueKey('car_mode_split_stage'),
        children: [
          Expanded(flex: 6, child: playerColumn),
          const SizedBox(width: 22),
          Expanded(
            flex: 5,
            child: _buildRightQueuePanel(queue, currentIdx),
          ),
        ],
      );
    }

    // Portrait Phone: Player on top + Optional Side/Lower Up Next Queue drawer so Up Next is always 1 tap away!
    return Column(
      key: const ValueKey('car_mode_portrait_stage'),
      children: [
        Expanded(flex: _showCompactQueue ? 6 : 10, child: playerColumn),
        if (_showCompactQueue) ...[
          const SizedBox(height: 12),
          Expanded(
            flex: 4,
            child: _buildRightQueuePanel(queue, currentIdx, compact: true),
          ),
        ],
      ],
    );
  }

  Widget _buildRightQueuePanel(List<Track> queue, int currentIdx, {bool compact = false}) {
    // Show upcoming tracks after the currently playing track so the active title isn't duplicated
    final upcomingEntries = <({int queueIndex, Track track})>[
      for (int i = 0; i < queue.length; i++)
        if (i != currentIdx) (queueIndex: i, track: queue[i]),
    ];
    return Container(
      key: const Key('car_mode_right_queue'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
            child: Row(
              children: [
                const Icon(Icons.queue_music_rounded, color: _driveAccent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Up Next (${upcomingEntries.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: _driveAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () {
                    setState(() => _browseOpen = true);
                    if (_recentTracks.isEmpty) _loadQuickBrowseTracks();
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Find Songs', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: upcomingEntries.isEmpty
                ? Center(
                    child: TextButton.icon(
                      onPressed: () => setState(() => _browseOpen = true),
                      icon: const Icon(Icons.search_rounded, color: _driveAccent),
                      label: const Text(
                        'Queue empty · Tap to search songs',
                        style: TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: upcomingEntries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final entry = upcomingEntries[idx];
                      final t = entry.track;
                      return Material(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => widget.controller.jumpToQueueIndex(entry.queueIndex),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: compact ? 8 : 11,
                            ),
                            child: Row(
                              children: [
                                ArgonArtworkImage(
                                  url: t.coverUrl,
                                  width: compact ? 42 : 48,
                                  height: compact ? 42 : 48,
                                  borderRadius: BorderRadius.circular(10),
                                  showGlassBorder: false,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: compact ? 14.5 : 15.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        t.artistName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.play_arrow_rounded, color: _driveAccent, size: 22),
                              ],
                            ),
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

  Widget _buildBrowseAndSearchPanel(ArgonThemeData theme) {
    final activeList = _searchCtrl.text.trim().isNotEmpty ? _searchResults : _recentTracks;
    final sectionTitle = _searchCtrl.text.trim().isNotEmpty
        ? 'Search Results (${_searchResults.length})'
        : 'Jump Back In & Recently Played';

    return Container(
      key: const ValueKey('car_mode_browse_panel'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Big road-safe Search input
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _driveAccent.withValues(alpha: 0.55), width: 1.3),
            ),
            child: TextField(
              key: const Key('car_mode_search_field'),
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'Search any song, artist, or mix...',
                hintStyle: const TextStyle(color: Colors.white54, fontSize: 17),
                prefixIcon: const Icon(Icons.search_rounded, color: _driveAccent, size: 26),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, color: Colors.white70),
                        onPressed: () {
                          _searchCtrl.clear();
                          _onSearchChanged('');
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                sectionTitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_isSearching) ...[
                const SizedBox(width: 12),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: _driveAccent),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: activeList.isEmpty && !_isSearching
                ? const Center(
                    child: Text(
                      'Type above to search millions of songs',
                      style: TextStyle(color: Colors.white60, fontSize: 16),
                    ),
                  )
                : ListView.separated(
                    itemCount: activeList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final t = activeList[index];
                      return Material(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            widget.controller.playTrackItem(t);
                            setState(() => _browseOpen = false);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(
                              children: [
                                ArgonArtworkImage(
                                  url: t.coverUrl,
                                  width: 54,
                                  height: 54,
                                  borderRadius: BorderRadius.circular(12),
                                  showGlassBorder: false,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        t.artistName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Add to Queue',
                                  onPressed: () {
                                    widget.controller.addToQueue(t);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Added "${t.title}" to queue'),
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.playlist_add_rounded, color: _driveAccent, size: 26),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.play_circle_fill_rounded, color: _driveAccent, size: 34),
                              ],
                            ),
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

  Widget _buildArtworkAndMetadata(Track? track, {required bool isWide, bool compactHeight = false}) {
    final artSize = compactHeight ? 96.0 : (isWide ? 168.0 : 120.0);
    final isLossless = track?.isLossless == true;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.24), width: 1.4),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.65),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ArgonArtworkImage(
            url: track?.coverUrl,
            width: artSize,
            height: artSize,
            borderRadius: BorderRadius.circular(23),
            showGlassBorder: false,
          ),
        ),
        SizedBox(height: compactHeight ? 8 : (isWide ? 16 : 10)),
        Text(
          track?.title ?? 'Nothing Playing',
          maxLines: compactHeight ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: compactHeight ? 20 : (isWide ? 26 : 23),
            fontWeight: FontWeight.w900,
            color: Colors.white,
            height: 1.12,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                track?.artistName ?? 'Swipe to skip · Tap Browse & Search',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compactHeight ? 14 : (isWide ? 17 : 15.5),
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFDCE3ED),
                ),
              ),
            ),
            if (isLossless) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _driveLossless.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _driveLossless.withValues(alpha: 0.7), width: 1.1),
                ),
                child: const Text(
                  'LOSSLESS',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: _driveLossless,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildProgressBar(Track? track) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.positionNotifier,
      builder: (context, posMs, _) {
        final totalMs = widget.controller.durationMs > 0
            ? widget.controller.durationMs
            : (track?.durationMs ?? 0);
        final progress = totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0;
        return Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  valueColor: const AlwaysStoppedAnimation<Color>(_driveAccent),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _fmtMs(posMs),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  _fmtMs(totalMs),
                  style: const TextStyle(
                    color: Color(0xFFC5CEDA),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildTransportControls(
    bool isPlaying, {
    required Track? track,
    required bool isCompact,
  }) {
    final prevNextSize = isCompact ? 56.0 : 76.0;
    final playSize = isCompact ? 72.0 : 98.0;

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FutureBuilder<bool>(
            future: track != null ? widget.controller.isTrackLiked(track.id) : Future.value(false),
            builder: (context, snap) {
              final liked = snap.data ?? false;
              return _CarButton(
                icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: isCompact ? 46 : 58,
                iconSize: isCompact ? 22 : 28,
                color: liked ? const Color(0x38FF5A7A) : _driveSurface,
                iconColor: liked ? const Color(0xFFFF5A7A) : Colors.white,
                borderColor: liked ? const Color(0xAAFF5A7A) : _driveBorder,
                onTap: () {
                  if (track != null) widget.controller.toggleLikeTrack(track);
                },
              );
            },
          ),
          const SizedBox(width: 12),
          _CarButton(
            icon: Icons.skip_previous_rounded,
            size: prevNextSize,
            iconSize: isCompact ? 32 : 40,
            color: _driveSurface,
            borderColor: _driveBorder,
            onTap: widget.controller.previous,
          ),
          const SizedBox(width: 14),
          _CarButton(
            icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: playSize,
            iconSize: isCompact ? 40 : 52,
            color: _driveAccent,
            iconColor: _driveAccentInk,
            onTap: widget.controller.togglePlayPause,
          ),
          const SizedBox(width: 14),
          _CarButton(
            icon: Icons.skip_next_rounded,
            size: prevNextSize,
            iconSize: isCompact ? 32 : 40,
            color: _driveSurface,
            borderColor: _driveBorder,
            onTap: widget.controller.next,
          ),
        ],
      ),
    );
  }
}

class _CarButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final double iconSize;
  final Color color;
  final Color iconColor;
  final Color? borderColor;
  final VoidCallback onTap;

  const _CarButton({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.color,
    this.iconColor = Colors.white,
    this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: CircleBorder(
        side: borderColor != null
            ? BorderSide(color: borderColor!, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
  }
}
