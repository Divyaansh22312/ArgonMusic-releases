import 'package:flutter/material.dart';

import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/models/genre_models.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/common/argon_scrollable_shelf.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/player/track_context_menu.dart';
import 'detail_screen.dart';

/// Full Genre page featuring collapsing hero header with gradient,
/// Play and Shuffle buttons, Popular songs with equalizer bars, Albums & singles,
/// Playlists & mixes, Artists, and Related genre chips.
class GenreScreen extends StatefulWidget {
  final PlayerController controller;
  final String genreTitle;
  final String? params;
  final String? initialCoverUrl;
  final ValueChanged<dynamic>? onOpenDetail;

  const GenreScreen({
    super.key,
    required this.controller,
    required this.genreTitle,
    this.params,
    this.initialCoverUrl,
    this.onOpenDetail,
  });

  @override
  State<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends State<GenreScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  bool _isLoading = true;
  String? _errorMessage;
  GenreCategoryDetails? _details;
  bool _showAllSongs = false;
  int? _hoveredSongIndex;
  bool _isTasteMatched = false;

  @override
  void initState() {
    super.initState();
    _loadGenreData();
  }

  Future<void> _loadGenreData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final details = await widget.controller.getGenreCategoryPage(
        widget.params ?? '',
        genreName: widget.genreTitle,
      );

      final tasteProfile = await widget.controller.getTasteProfile();
      final titleLower = widget.genreTitle.toLowerCase();
      final isSeedGenre = tasteProfile.seedGenres.any((s) => s.toLowerCase().contains(titleLower));

      if (mounted) {
        setState(() {
          _details = details;
          _isTasteMatched = isSeedGenre;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _playAll({bool shuffle = false}) {
    if (_details == null || _details!.popularSongs.isEmpty) return;
    final songs = List<Track>.from(_details!.popularSongs);
    if (shuffle) {
      songs.shuffle();
    }
    widget.controller.playQueue(songs);
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return "--:--";
    final totalSec = ms ~/ 1000;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return "$m:${s.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            // Collapsing Header
            _buildCollapsingHeader(),

            // Content Area
            if (_isLoading)
              SliverToBoxAdapter(child: _buildSkeletonLoader())
            else if (_errorMessage != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildErrorState(),
              )
            else if (_details == null || (_details!.popularSongs.isEmpty && _details!.playlists.isEmpty && _details!.albums.isEmpty))
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyState(),
              )
            else ...[
              // Popular Songs Section
              if (_details!.popularSongs.isNotEmpty) ...[
                SliverToBoxAdapter(child: _buildPopularSongsHeader()),
                _buildPopularSongsList(),
              ],

              // Albums & Singles Section
              if (_details!.albums.isNotEmpty)
                SliverToBoxAdapter(child: _buildAlbumsShelf()),

              // Playlists & Mixes Section
              if (_details!.playlists.isNotEmpty)
                SliverToBoxAdapter(child: _buildPlaylistsShelf()),

              // Artists Section (if returned)
              if (_details!.artists.isNotEmpty)
                SliverToBoxAdapter(child: _buildArtistsShelf()),

              // Related Genres & Moods Chips
              if (_details!.relatedChips.isNotEmpty)
                SliverToBoxAdapter(child: _buildRelatedChipsShelf()),

              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsingHeader() {
    final heroCover = _details?.heroThumbnail ?? widget.initialCoverUrl;

    return SliverAppBar(
      expandedHeight: 250,
      pinned: true,
      backgroundColor: theme.background,
      leading: Padding(
        padding: const EdgeInsets.all(8.0),
        child: PressableScale(
          onPressed: () => Navigator.of(context).pop(),
          child: Container(
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.85),
              shape: BoxShape.circle,
              border: Border.all(color: theme.borderSubtle, width: 1),
            ),
            child: Icon(Icons.arrow_back_rounded, color: theme.textPrimary, size: 20),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            // Background Artwork / Gradient
            if (heroCover != null && heroCover.isNotEmpty)
              ArgonArtworkImage(
                url: heroCover,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                showGlassBorder: false,
              )
            else
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [theme.surfaceElevated, theme.background],
                  ),
                ),
              ),

            // Deep Gradient Overlays for Argon Identity (adapts to light/dark theme)
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: theme.isLight
                      ? [
                          theme.background.withValues(alpha: 0.15),
                          theme.background.withValues(alpha: 0.72),
                          theme.background,
                        ]
                      : [
                          Colors.black.withValues(alpha: 0.25),
                          Colors.black.withValues(alpha: 0.65),
                          theme.background,
                        ],
                  stops: const [0.0, 0.55, 1.0],
                ),
              ),
            ),

            // Genre Title & Action Buttons
            Positioned(
              left: 24,
              right: 24,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: theme.borderSubtle, width: 1),
                    ),
                    child: Text(
                      _isTasteMatched ? "GENRE • BASED ON YOUR TASTE" : "GENRE EXPLORATION",
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: theme.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.genreTitle,
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                      letterSpacing: -0.8,
                      fontFamily: ArgonTypography.fontFamily,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      // Play Button
                      ElevatedButton.icon(
                        key: const Key('genre_play_button'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        ),
                        onPressed: () => _playAll(shuffle: false),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: const Text("Play", style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 12),
                      // Shuffle Button
                      ElevatedButton.icon(
                        key: const Key('genre_shuffle_button'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.surfaceCard,
                          foregroundColor: theme.textPrimary,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                            side: BorderSide(color: theme.borderSubtle),
                          ),
                        ),
                        onPressed: () => _playAll(shuffle: true),
                        icon: const Icon(Icons.shuffle_rounded, size: 18),
                        label: const Text("Shuffle", style: TextStyle(fontWeight: FontWeight.w600)),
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
  }

  Widget _buildPopularSongsHeader() {
    final title = _isTasteMatched ? "Songs for you" : "Popular songs";
    final songCount = _details!.popularSongs.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                "($songCount)",
                style: TextStyle(fontSize: 13, color: theme.textMuted),
              ),
            ],
          ),
          if (songCount > 10)
            TextButton(
              onPressed: () => setState(() => _showAllSongs = !_showAllSongs),
              child: Text(
                _showAllSongs ? "Show less" : "Show all",
                style: TextStyle(color: theme.accent, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPopularSongsList() {
    final allSongs = _details!.popularSongs;
    final displaySongs = _showAllSongs ? allSongs : allSongs.take(10).toList();

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final track = displaySongs[index];
            final isPlaying = widget.controller.currentTrack?.id == track.id && widget.controller.isPlaying;
            final isHovered = _hoveredSongIndex == index;

            return SwipeableTrackRow(
              track: track,
              controller: widget.controller,
              borderRadius: BorderRadius.circular(10),
              backgroundMargin: const EdgeInsets.only(bottom: 6),
              child: MouseRegion(
              onEnter: (_) => setState(() => _hoveredSongIndex = index),
              onExit: (_) => setState(() => _hoveredSongIndex = null),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: isHovered
                      ? theme.surfaceElevated.withValues(alpha: 0.5)
                      : (isPlaying ? theme.accent.withValues(alpha: 0.08) : Colors.transparent),
                  borderRadius: BorderRadius.circular(10),
                  border: isPlaying
                      ? Border.all(color: theme.accent.withValues(alpha: 0.3), width: 1)
                      : null,
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 28,
                        child: isPlaying
                            ? (isHovered
                                ? Icon(Icons.pause_rounded, color: theme.accent, size: 20)
                                : RepaintBoundary(
                                    child: EqualizerBars(
                                      isPlaying: true,
                                      color: theme.accent,
                                    ),
                                  ))
                            : (isHovered
                                ? Icon(Icons.play_arrow_rounded, color: theme.accent, size: 20)
                                : Text(
                                    "${index + 1}",
                                    style: TextStyle(color: theme.textMuted, fontSize: 13),
                                    textAlign: TextAlign.center,
                                  )),
                      ),
                      const SizedBox(width: 8),
                      ArgonArtworkImage(
                        url: track.coverUrl,
                        width: 44,
                        height: 44,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ],
                  ),
                  title: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isPlaying ? FontWeight.w700 : FontWeight.w600,
                      color: isPlaying ? theme.accent : theme.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    track.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _formatDuration(track.durationMs),
                        style: TextStyle(fontSize: 12, color: theme.textMuted),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                        onPressed: () => TrackContextMenu.show(
                          context,
                          controller: widget.controller,
                          track: track,
                        ),
                      ),
                    ],
                  ),
                  onTap: () {
                    if (isPlaying) {
                      widget.controller.togglePlayPause();
                    } else {
                      widget.controller.playQueue(displaySongs, startIndex: index);
                    }
                  },
                ),
              ),
              ),
            );
          },
          childCount: displaySongs.length,
        ),
      ),
    );
  }

  Widget _buildAlbumsShelf() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 14),
          child: Text(
            "Albums & singles",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
              letterSpacing: -0.4,
            ),
          ),
        ),
        ArgonScrollableShelf(
          height: 195,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _details!.albums.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final album = _details!.albums[index];
                return PressableScale(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DetailScreen(
                          item: album,
                          onBack: () => Navigator.of(context).pop(),
                          controller: widget.controller,
                        ),
                      ),
                    );
                  },
                  child: Container(
                    width: 135,
                    decoration: BoxDecoration(
                      color: theme.surfaceCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.borderSubtle, width: 1),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArgonArtworkImage(
                          url: album.coverUrl,
                          width: 115,
                          height: 115,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          album.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildPlaylistsShelf() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 14),
          child: Text(
            "Playlists & mixes",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
              letterSpacing: -0.4,
            ),
          ),
        ),
        ArgonScrollableShelf(
          height: 195,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _details!.playlists.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final playlist = _details!.playlists[index];
                return PressableScale(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DetailScreen(
                          item: playlist,
                          onBack: () => Navigator.of(context).pop(),
                          controller: widget.controller,
                        ),
                      ),
                    );
                  },
                  child: Container(
                    width: 135,
                    decoration: BoxDecoration(
                      color: theme.surfaceCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.borderSubtle, width: 1),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArgonArtworkImage(
                          url: playlist.coverUrl,
                          width: 115,
                          height: 115,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          playlist.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          playlist.description ?? "Playlist",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildArtistsShelf() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 14),
          child: Text(
            "Artists in this genre",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
              letterSpacing: -0.4,
            ),
          ),
        ),
        ArgonScrollableShelf(
          height: 140,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _details!.artists.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final artist = _details!.artists[index];
                return PressableScale(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DetailScreen(
                          item: artist,
                          onBack: () => Navigator.of(context).pop(),
                          controller: widget.controller,
                        ),
                      ),
                    );
                  },
                  child: Column(
                    children: [
                      ArgonArtworkImage(
                        url: artist.avatarUrl,
                        width: 90,
                        height: 90,
                        borderRadius: BorderRadius.circular(45),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 90,
                        child: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildRelatedChipsShelf() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 14),
          child: Text(
            "Related genres & moods",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
              letterSpacing: -0.4,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _details!.relatedChips.map((chip) {
              return PressableScale(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => GenreScreen(
                        controller: widget.controller,
                        genreTitle: chip,
                      ),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.borderSubtle, width: 1),
                  ),
                  child: Text(
                    chip,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.textPrimary),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildSkeletonLoader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(6, (index) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          height: 52,
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
        )),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 52, color: theme.textMuted),
            const SizedBox(height: 16),
            Text(
              "Could not load genre content",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: theme.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? "Check your internet connection or try again",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: theme.textSecondary),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.accent,
                foregroundColor: theme.playButtonForeground,
              ),
              onPressed: _loadGenreData,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text("Retry"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.music_off_rounded, size: 52, color: theme.textMuted),
            const SizedBox(height: 16),
            Text(
              "No items found for this genre",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: theme.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
