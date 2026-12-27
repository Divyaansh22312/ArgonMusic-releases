import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/models/music_models.dart';
import '../../domain/search/search_relevance_ranker.dart';
import 'tv_focus_widgets.dart';

/// Remote-friendly 10-foot TV Search view featuring:
/// - System Android TV Voice Search intent button
/// - Fast on-screen D-pad A-Z / 0-9 keypad
/// - Recent Searches + dynamic prefix suggestions + quick discovery chips
/// - SearchRelevanceRanker Top Result hero card + virtualized Songs/Albums/Artists/Videos rows
/// - Long-press OK / Menu key context actions & Retryable empty/error states
class TvSearchView extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final TextEditingController searchController;
  final bool isSearching;
  final String? searchError;
  final SearchResults? searchResults;
  final SearchTopResult? topResult;
  final String? activeSearchQuery;
  final ValueChanged<String> onSearch;
  final ValueChanged<Track> onPlayTrack;
  final ValueChanged<Track> onPlayVideo;
  final ValueChanged<Track>? onTrackContextMenu;
  final ValueChanged<Album> onOpenAlbum;
  final ValueChanged<Artist> onOpenArtist;

  const TvSearchView({
    super.key,
    required this.theme,
    required this.metrics,
    required this.searchController,
    required this.isSearching,
    this.searchError,
    required this.searchResults,
    required this.topResult,
    required this.activeSearchQuery,
    required this.onSearch,
    required this.onPlayTrack,
    required this.onPlayVideo,
    this.onTrackContextMenu,
    required this.onOpenAlbum,
    required this.onOpenArtist,
  });

  @override
  State<TvSearchView> createState() => _TvSearchViewState();
}

class _TvSearchViewState extends State<TvSearchView> {
  static const List<String> _keyRows = [
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
  ];

  static const List<String> _suggestionCorpus = [
    'The Weeknd',
    'Blinding Lights',
    'Daft Punk',
    'Arijit Singh',
    'Diljit Dosanjh',
    'FE!N',
    'Lo-Fi Focus',
    'Midnight City',
    'Pink Floyd',
    'Chill Jazz',
    'Acoustic Evening',
    'Synthwave Drive',
    'Classical Piano',
    'Hans Zimmer',
    'Fred again..',
    'Arctic Monkeys',
    'Tame Impala',
    'Frank Ocean',
  ];

  bool _listeningVoice = false;

  void _appendKey(String ch) {
    final c = widget.searchController;
    c.text = '${c.text}$ch';
    c.selection = TextSelection.collapsed(offset: c.text.length);
    setState(() {});
  }

  void _backspace() {
    final c = widget.searchController;
    final cur = c.text;
    if (cur.isEmpty) return;
    c.text = cur.substring(0, cur.length - 1);
    c.selection = TextSelection.collapsed(offset: c.text.length);
    setState(() {});
  }

  void _clearQuery() {
    widget.searchController.clear();
    setState(() {});
  }

  void _triggerSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    AppSettings().addRecentSearch(trimmed);
    widget.onSearch(trimmed);
  }

  Future<void> _launchVoiceSearch() async {
    if (_listeningVoice) return;
    setState(() => _listeningVoice = true);
    try {
      final spoken = await SystemIntegrationService.instance.launchVoiceSearch(
        prompt: 'Speak a song, artist, or album',
      );
      if (!mounted) return;
      if (spoken != null && spoken.isNotEmpty) {
        widget.searchController.text = spoken;
        _triggerSearch(spoken);
      } else {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Voice search unavailable on this device — use the remote keypad.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _listeningVoice = false);
    }
  }

  List<String> _liveSuggestions() {
    final typed = widget.searchController.text.trim().toLowerCase();
    final recent = AppSettings().recentSearches;
    final combined = <String>[...recent, ..._suggestionCorpus];
    final seen = <String>{};
    final out = <String>[];
    for (final s in combined) {
      final key = s.toLowerCase();
      if (!seen.add(key)) continue;
      if (typed.isEmpty || key.contains(typed)) {
        out.add(s);
        if (out.length >= 8) break;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.metrics;
    final isEditorial = AppSettings().isTvEditorialMode;
    final res = widget.searchResults;
    final recent = AppSettings().recentSearches;
    final suggestions = _liveSuggestions();

    return SingleChildScrollView(
      padding: m.stagePadding,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TvFocusableTile(
                  key: const Key('tv_voice_search_btn'),
                  accent: t.accent,
                  backgroundColor: _listeningVoice
                      ? t.accent.withValues(alpha: 0.28)
                      : t.surfaceCard,
                  borderRadius: BorderRadius.circular(16),
                  semanticLabel: 'Voice Search',
                  onPressed: _launchVoiceSearch,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _listeningVoice ? Icons.mic_rounded : Icons.mic_none_rounded,
                          color: t.accent,
                          size: 24,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Voice',
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: m.captionFontSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent) {
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          node.focusInDirection(TraversalDirection.down);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                          node.focusInDirection(TraversalDirection.up);
                          return KeyEventResult.handled;
                        }
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      key: const Key('tv_search_input'),
                      controller: widget.searchController,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: m.bodyFontSize * 0.9,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search songs, artists, albums, or music videos...',
                        hintStyle: TextStyle(
                          color: t.textMuted,
                          fontSize: m.bodyFontSize * 0.8,
                        ),
                        prefixIcon: Icon(Icons.search_rounded, color: t.accent),
                        filled: true,
                        fillColor: t.surfaceCard,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: t.borderSubtle),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: t.accent, width: 2.6),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: t.borderLight),
                        ),
                      ),
                      onSubmitted: _triggerSearch,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                TvFocusableTile(
                  key: const Key('tv_search_submit_btn'),
                  accent: t.accent,
                  backgroundColor: t.accent,
                  borderRadius: BorderRadius.circular(16),
                  semanticLabel: 'Run Search',
                  onPressed: () => _triggerSearch(widget.searchController.text),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
                    child: Text(
                      'Search',
                      style: TextStyle(
                        color: t.playButtonForeground,
                        fontWeight: FontWeight.w800,
                        fontSize: m.bodyFontSize * 0.85,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // On-screen D-pad remote keyboard
            _buildOnScreenKeypad(t, m),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 16),
              TvShelfHeader(
                title: 'Recent Searches',
                color: t.textPrimary,
                accentColor: t.accent,
                fontSize: m.titleFontSize,
                editorial: isEditorial,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: recent.take(6).map((q) {
                  return TvFocusableTile(
                    accent: t.accent,
                    backgroundColor: t.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    semanticLabel: 'Recent search $q',
                    onPressed: () {
                      widget.searchController.text = q;
                      _triggerSearch(q);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_rounded, size: 16, color: t.textMuted),
                          const SizedBox(width: 8),
                          Text(
                            q,
                            style: TextStyle(
                              color: t.textPrimary,
                              fontWeight: FontWeight.w600,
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
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: suggestions.map((chip) {
                return TvFocusableTile(
                  accent: t.accent,
                  backgroundColor: t.surfaceCard,
                  borderRadius: BorderRadius.circular(20),
                  semanticLabel: 'Suggestion $chip',
                  onPressed: () {
                    widget.searchController.text = chip;
                    _triggerSearch(chip);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    child: Text(
                      chip,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: m.captionFontSize,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 22),
            if (widget.isSearching)
              TvSkeletonRow(theme: t, metrics: m, count: 4)
            else if (widget.searchError != null)
              TvEmptyErrorState(
                theme: t,
                metrics: m,
                icon: Icons.wifi_off_rounded,
                title: 'Search Unavailable',
                message: widget.searchError!,
                retryLabel: 'Retry Search',
                onRetry: () => _triggerSearch(widget.searchController.text),
              )
            else if (res != null) ...[
              if (res.tracks.isEmpty &&
                  res.albums.isEmpty &&
                  res.artists.isEmpty &&
                  res.videos.isEmpty)
                TvEmptyErrorState(
                  theme: t,
                  metrics: m,
                  icon: Icons.search_off_rounded,
                  title: 'No results for "${widget.activeSearchQuery ?? ''}"',
                  message: 'Try another artist, track title, or use Voice Search.',
                  retryLabel: 'Clear Search',
                  onRetry: _clearQuery,
                )
              else ...[
                if (widget.topResult != null) ...[
                  TvShelfHeader(
                    title: 'Top Result',
                    eyebrow: widget.activeSearchQuery != null
                        ? 'for "${widget.activeSearchQuery}"'
                        : null,
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.shelfTitleSize,
                    editorial: isEditorial,
                  ),
                  const SizedBox(height: 12),
                  _buildTopResultCard(t, m, widget.topResult!),
                  const SizedBox(height: 24),
                ],
                if (res.tracks.isNotEmpty) ...[
                  TvShelfHeader(
                    title: 'Songs',
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.shelfTitleSize,
                    editorial: isEditorial,
                  ),
                  const SizedBox(height: 12),
                  _buildTrackRow(t, m, res.tracks, isVideo: false),
                  const SizedBox(height: 24),
                ],
                if (res.videos.isNotEmpty) ...[
                  TvShelfHeader(
                    title: 'Music Videos',
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.shelfTitleSize,
                    editorial: isEditorial,
                  ),
                  const SizedBox(height: 12),
                  _buildTrackRow(t, m, res.videos, isVideo: true),
                  const SizedBox(height: 24),
                ],
                if (res.albums.isNotEmpty) ...[
                  TvShelfHeader(
                    title: 'Albums',
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.shelfTitleSize,
                    editorial: isEditorial,
                  ),
                  const SizedBox(height: 12),
                  _buildAlbumRow(t, m, res.albums),
                  const SizedBox(height: 24),
                ],
                if (res.artists.isNotEmpty) ...[
                  TvShelfHeader(
                    title: 'Artists',
                    color: t.textPrimary,
                    accentColor: t.accent,
                    fontSize: m.shelfTitleSize,
                    editorial: isEditorial,
                  ),
                  const SizedBox(height: 12),
                  _buildArtistRow(t, m, res.artists),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOnScreenKeypad(ArgonThemeData t, TvMetrics m) {
    final keyW = (m.scale * 46).clamp(38.0, 62.0);
    final keyH = (m.scale * 42).clamp(34.0, 54.0);
    final row1 = _keyRows.sublist(0, 13); // A-M
    final row2 = _keyRows.sublist(13, 26); // N-Z
    final row3 = _keyRows.sublist(26); // 0-9

    Widget buildKey(String ch) => TvFocusableTile(
          accent: t.accent,
          backgroundColor: t.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          enableParallax: false,
          semanticLabel: 'Key $ch',
          onPressed: () => _appendKey(ch.toLowerCase()),
          child: SizedBox(
            width: keyW,
            height: keyH,
            child: Center(
              child: Text(
                ch,
                style: TextStyle(
                  color: t.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: m.captionFontSize,
                ),
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surfaceCard.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: row1.map(buildKey).toList(),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: row2.map(buildKey).toList(),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...row3.map(buildKey),
              TvFocusableTile(
                accent: t.accent,
                backgroundColor: t.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                enableParallax: false,
                semanticLabel: 'Space',
                onPressed: () => _appendKey(' '),
                child: SizedBox(
                  width: keyW * 2.1,
                  height: keyH,
                  child: Center(
                    child: Text(
                      'SPACE',
                      style: TextStyle(
                        color: t.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: m.captionFontSize * 0.82,
                      ),
                    ),
                  ),
                ),
              ),
              TvFocusableTile(
                accent: t.accent,
                backgroundColor: t.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                enableParallax: false,
                semanticLabel: 'Backspace',
                onPressed: _backspace,
                child: SizedBox(
                  width: keyW * 1.5,
                  height: keyH,
                  child: Icon(Icons.backspace_outlined, color: t.textPrimary, size: 20),
                ),
              ),
              TvFocusableTile(
                accent: t.accent,
                backgroundColor: t.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                enableParallax: false,
                semanticLabel: 'Clear search',
                onPressed: _clearQuery,
                child: SizedBox(
                  width: keyW * 1.7,
                  height: keyH,
                  child: Center(
                    child: Text(
                      'CLEAR',
                      style: TextStyle(
                        color: t.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: m.captionFontSize * 0.82,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopResultCard(ArgonThemeData t, TvMetrics m, SearchTopResult top) {
    final String title;
    final String subtitle;
    final String? coverUrl;
    final VoidCallback onTap;
    VoidCallback? onLongPress;

    if (top.track != null) {
      title = top.track!.title;
      subtitle = 'Song • ${top.track!.artistName}';
      coverUrl = top.track!.coverUrl;
      onTap = () => widget.onPlayTrack(top.track!);
      if (widget.onTrackContextMenu != null) {
        onLongPress = () => widget.onTrackContextMenu!(top.track!);
      }
    } else if (top.artist != null) {
      title = top.artist!.name;
      subtitle = 'Artist';
      coverUrl = top.artist!.avatarUrl;
      onTap = () => widget.onOpenArtist(top.artist!);
    } else if (top.album != null) {
      title = top.album!.title;
      subtitle = 'Album • ${top.album!.artistName}';
      coverUrl = top.album!.coverUrl;
      onTap = () => widget.onOpenAlbum(top.album!);
    } else {
      return const SizedBox.shrink();
    }

    return TvFocusableTile(
      accent: t.accent,
      backgroundColor: t.surfaceCard,
      borderRadius: BorderRadius.circular(20),
      semanticLabel: 'Top Result: $title, $subtitle',
      onPressed: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            ArgonArtworkImage(
              url: coverUrl,
              width: 108,
              height: 108,
              targetResolution: 240,
              borderRadius: BorderRadius.circular(14),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: m.shelfTitleSize,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textSecondary,
                      fontSize: m.bodyFontSize * 0.82,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_circle_fill_rounded, color: t.accent, size: 52),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackRow(
    ArgonThemeData t,
    TvMetrics m,
    List<Track> tracks, {
    required bool isVideo,
  }) {
    return SizedBox(
      height: m.cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tracks.length.clamp(0, 16),
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (_, idx) {
          final tr = tracks[idx];
          return TvFocusableTile(
            accent: t.accent,
            backgroundColor: t.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            rowIndex: idx,
            semanticLabel: '${tr.title} by ${tr.artistName}',
            onPressed: () => isVideo ? widget.onPlayVideo(tr) : widget.onPlayTrack(tr),
            onLongPress: widget.onTrackContextMenu != null
                ? () => widget.onTrackContextMenu!(tr)
                : null,
            child: SizedBox(
              width: m.cardWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ArgonArtworkImage(
                      url: tr.coverUrl,
                      width: double.infinity,
                      height: double.infinity,
                      targetResolution: m.cardDecodePx,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(14),
                        topRight: Radius.circular(14),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: m.titleFontSize * 0.86,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: m.captionFontSize * 0.9,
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
    );
  }

  Widget _buildAlbumRow(ArgonThemeData t, TvMetrics m, List<Album> albums) {
    return SizedBox(
      height: m.cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: albums.length.clamp(0, 14),
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (_, idx) {
          final al = albums[idx];
          return TvFocusableTile(
            accent: t.accent,
            backgroundColor: t.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            rowIndex: idx,
            semanticLabel: 'Album ${al.title} by ${al.artistName}',
            onPressed: () => widget.onOpenAlbum(al),
            child: SizedBox(
              width: m.cardWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ArgonArtworkImage(
                      url: al.coverUrl,
                      width: double.infinity,
                      height: double.infinity,
                      targetResolution: m.cardDecodePx,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(14),
                        topRight: Radius.circular(14),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          al.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: m.titleFontSize * 0.86,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          al.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: m.captionFontSize * 0.9,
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
    );
  }

  Widget _buildArtistRow(ArgonThemeData t, TvMetrics m, List<Artist> artists) {
    return SizedBox(
      height: m.cardHeight * 0.88,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: artists.length.clamp(0, 14),
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (_, idx) {
          final ar = artists[idx];
          return TvFocusableTile(
            accent: t.accent,
            backgroundColor: t.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            rowIndex: idx,
            semanticLabel: 'Artist ${ar.name}',
            onPressed: () => widget.onOpenArtist(ar),
            child: SizedBox(
              width: m.cardWidth * 0.9,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Expanded(
                      child: ClipOval(
                        child: ArgonArtworkImage(
                          url: ar.avatarUrl,
                          width: m.cardWidth * 0.65,
                          height: m.cardWidth * 0.65,
                          targetResolution: m.cardDecodePx,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      ar.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: m.titleFontSize * 0.84,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
