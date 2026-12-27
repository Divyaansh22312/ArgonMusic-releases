import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/theme/collection_palette.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../controllers/player_controller.dart';
import '../widgets/common/argon_scrollable_shelf.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/player/track_context_menu.dart';
import '../widgets/player/track_share_dialog.dart';

/// Dedicated Artist/Singer screen styled after the editorial screenshot layout:
/// - Full-bleed hero artwork (mobile) / atmospheric backdrop + large portrait (desktop)
/// - Floating translucent Back, +, Share, More overlay controls
/// - Per-artist curated color palette (Obsidian Black, Light Sky Blue, and more)
/// - Centered Artist Name, Audience Size, Play & Shuffle SS pills, Follow & Artist Radio
/// - Editorial Bio blurb, clean numbered Popular Songs, Albums, Singles & EPs,
///   Playlists featuring artist, and Fans also like.
class ArtistScreen extends StatefulWidget {
  final Artist artist;
  final VoidCallback onBack;
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const ArtistScreen({
    super.key,
    required this.artist,
    required this.onBack,
    required this.controller,
    this.onOpenDetail,
  });

  @visibleForTesting
  static void seedCacheForTesting(String key, ArtistPageData data) {
    _ArtistScreenState._cache[key] = (
      songs: data.popularSongs,
      videos: data.videos,
      albums: data.albums,
      singles: data.singlesAndEps,
      playlists: data.playlists,
      related: data.relatedArtists,
      bio: data.bio,
      audienceSize: data.audienceSize,
      avatarUrl: data.avatarUrl,
      albumsBrowseId: data.albumsBrowseId,
      albumsParams: data.albumsParams,
      singlesBrowseId: data.singlesBrowseId,
      singlesParams: data.singlesParams,
      timestamp: DateTime.now(),
    );
  }

  @visibleForTesting
  static void clearCacheForTesting() {
    _ArtistScreenState._cache.clear();
  }

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  List<Track> _popularSongs = [];
  List<Track> _videos = [];
  List<Album> _albums = [];
  List<Album> _singlesAndEps = [];
  List<Playlist> _playlists = [];
  List<Artist> _relatedArtists = [];
  String? _bio;
  String? _audienceSize;
  String? _resolvedAvatar;
  String? _albumsBrowseId;
  String? _albumsParams;
  String? _singlesBrowseId;
  String? _singlesParams;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isFollowing = false;
  bool _startingRadio = false;
  bool _bioExpanded = false;
  Color? _artistColor;
  String? _artistColorUrl;

  void _ensureArtistColor(String? url) {
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty || _artistColorUrl == trimmed) return;
    _artistColorUrl = trimmed;
    final cached = ArtworkColorExtractor.peekCached(trimmed);
    if (cached != null) {
      _artistColor = cached;
      return;
    }
    ArtworkColorExtractor.extract(trimmed).then((col) {
      if (mounted && col != null && _artistColorUrl == trimmed && _artistColor != col) {
        setState(() => _artistColor = col);
      }
    });
  }

  String? _showAllSection;
  List<Album>? _discographyAlbums;
  bool _loadingDiscography = false;

  final ScrollController _scrollController = ScrollController();
  bool _hasLoadedMore = false;
  final int _showingPopularCount = 5;

  static final Map<String, ({
    List<Track> songs,
    List<Track> videos,
    List<Album> albums,
    List<Album> singles,
    List<Playlist> playlists,
    List<Artist> related,
    String? bio,
    String? audienceSize,
    String? avatarUrl,
    String? albumsBrowseId,
    String? albumsParams,
    String? singlesBrowseId,
    String? singlesParams,
    DateTime timestamp
  })> _cache = {};
  static const Duration _cacheTtl = Duration(hours: 12);

  ArgonThemeData get theme => ArgonTheme.of(context);

  @override
  void initState() {
    super.initState();
    _checkFollowingStatus();
    _loadArtistData();
  }

  @override
  void didUpdateWidget(covariant ArtistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artist.id != widget.artist.id ||
        oldWidget.artist.name != widget.artist.name) {
      _bioExpanded = false;
      _showAllSection = null;
      _hasLoadedMore = false;
      _artistColor = null;
      _artistColorUrl = null;
      _checkFollowingStatus();
      _loadArtistData();
    }
  }

  Future<void> _checkFollowingStatus() async {
    final db = widget.controller.database;
    final followed = await db.isArtistFollowed(widget.artist.name);
    if (mounted) setState(() => _isFollowing = followed);
  }

  Future<void> _toggleFollow() async {
    final db = widget.controller.database;
    if (_isFollowing) {
      await db.unfollowArtist(widget.artist.name);
    } else {
      await db.followArtist(
        widget.artist.name,
        artistId: widget.artist.id.isNotEmpty ? widget.artist.id : null,
        avatarUrl: _resolvedAvatar ?? widget.artist.avatarUrl,
      );
    }
    if (mounted) {
      setState(() => _isFollowing = !_isFollowing);
    }
  }

  Future<void> _loadArtistData({bool forceRefresh = false}) async {
    final cacheKey =
        widget.artist.id.isNotEmpty ? widget.artist.id : widget.artist.name;
    final now = DateTime.now();

    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      final cached = _cache[cacheKey]!;
      if (now.difference(cached.timestamp) < _cacheTtl) {
        if (mounted) {
          setState(() {
            _popularSongs = cached.songs;
            _videos = cached.videos;
            _albums = cached.albums;
            _singlesAndEps = cached.singles;
            _playlists = cached.playlists;
            _relatedArtists = cached.related;
            _bio = cached.bio;
            _audienceSize = cached.audienceSize;
            _resolvedAvatar = cached.avatarUrl;
            _albumsBrowseId = cached.albumsBrowseId;
            _albumsParams = cached.albumsParams;
            _singlesBrowseId = cached.singlesBrowseId;
            _singlesParams = cached.singlesParams;
            _isLoading = false;
          });
        }
        return;
      }
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final ytProvider = YouTubeMusicProvider();
      final pageData = await ytProvider.getArtistPage(
          widget.artist.id.isNotEmpty ? widget.artist.id : widget.artist.name);

      if (pageData != null &&
          (pageData.popularSongs.isNotEmpty ||
              pageData.videos.isNotEmpty ||
              pageData.albums.isNotEmpty ||
              pageData.singlesAndEps.isNotEmpty)) {
        var resolvedAlbums = pageData.albums;
        var resolvedSingles = pageData.singlesAndEps;

        // Supplement missing albums/singles if artist browse returned songs without full discography shelves
        if (resolvedAlbums.isEmpty && pageData.albumsBrowseId != null) {
          resolvedAlbums = await ytProvider.getArtistDiscography(
            pageData.albumsBrowseId!,
            pageData.albumsParams ?? '',
            artistName: pageData.name.isNotEmpty ? pageData.name : widget.artist.name,
            artistId: widget.artist.id.startsWith('UC') ? widget.artist.id : null,
          );
        }
        if (resolvedAlbums.isEmpty) {
          resolvedAlbums = await _loadAlbums(ytProvider);
        }
        if (resolvedSingles.isEmpty && pageData.singlesBrowseId != null) {
          resolvedSingles = await ytProvider.getArtistDiscography(
            pageData.singlesBrowseId!,
            pageData.singlesParams ?? '',
            artistName: pageData.name.isNotEmpty ? pageData.name : widget.artist.name,
            artistId: widget.artist.id.startsWith('UC') ? widget.artist.id : null,
          );
        }
        if (resolvedSingles.isEmpty && resolvedAlbums.isEmpty) {
          resolvedSingles = await _loadSinglesAndEps(ytProvider);
        }

        _cache[cacheKey] = (
          songs: pageData.popularSongs,
          videos: pageData.videos,
          albums: resolvedAlbums,
          singles: resolvedSingles,
          playlists: pageData.playlists,
          related: pageData.relatedArtists,
          bio: pageData.bio,
          audienceSize: pageData.audienceSize,
          avatarUrl: pageData.avatarUrl,
          albumsBrowseId: pageData.albumsBrowseId,
          albumsParams: pageData.albumsParams,
          singlesBrowseId: pageData.singlesBrowseId,
          singlesParams: pageData.singlesParams,
          timestamp: now,
        );

        if (mounted) {
          setState(() {
            _popularSongs = pageData.popularSongs;
            _videos = pageData.videos;
            _albums = resolvedAlbums;
            _singlesAndEps = resolvedSingles;
            _playlists = pageData.playlists;
            _relatedArtists = pageData.relatedArtists;
            _bio = pageData.bio;
            _audienceSize = pageData.audienceSize;
            _albumsBrowseId = pageData.albumsBrowseId;
            _albumsParams = pageData.albumsParams;
            _singlesBrowseId = pageData.singlesBrowseId;
            _singlesParams = pageData.singlesParams;
            if (pageData.avatarUrl != null && pageData.avatarUrl!.isNotEmpty) {
              _resolvedAvatar = pageData.avatarUrl;
            }
            _isLoading = false;
          });
        }
        return;
      }

      final results = await Future.wait([
        _loadPopularSongs(ytProvider),
        _loadAlbums(ytProvider),
        _loadSinglesAndEps(ytProvider),
        _loadPlaylists(ytProvider),
        _loadRelatedArtists(ytProvider),
        _loadBio(ytProvider),
      ]);

      final songs = results[0] as List<Track>;
      final albums = results[1] as List<Album>;
      final singles = results[2] as List<Album>;
      final playlists = results[3] as List<Playlist>;
      final related = results[4] as List<Artist>;
      final bio = results[5] as String?;

      _cache[cacheKey] = (
        songs: songs,
        videos: const [],
        albums: albums,
        singles: singles,
        playlists: playlists,
        related: related,
        bio: bio,
        audienceSize: null,
        avatarUrl: null,
        albumsBrowseId: null,
        albumsParams: null,
        singlesBrowseId: null,
        singlesParams: null,
        timestamp: now,
      );

      if (mounted) {
        setState(() {
          _popularSongs = songs;
          _videos = const [];
          _albums = albums;
          _singlesAndEps = singles;
          _playlists = playlists;
          _relatedArtists = related;
          _bio = bio;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to load artist data: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<List<Track>> _loadPopularSongs(YouTubeMusicProvider ytProvider) async {
    try {
      final results = await widget.controller.repository
          .unifiedSearch('${widget.artist.name} songs');
      var tracks = results.tracks
          .where((t) =>
              t.artistName.toLowerCase().contains(widget.artist.name.toLowerCase()))
          .toList();

      tracks = tracks
          .where((t) =>
              t.durationMs >= 50000 &&
              t.durationMs <= 720000 &&
              t.artistName.isNotEmpty &&
              !_isDisallowedContent(t.title))
          .toList();

      tracks.sort((a, b) => _rankTrack(b).compareTo(_rankTrack(a)));

      final dislikedTracks = <String>[];
      for (final track in tracks) {
        final isDisliked = await widget.controller.isTrackDisliked(track.id);
        if (isDisliked) {
          dislikedTracks.add(track.id);
        }
      }
      if (dislikedTracks.isNotEmpty) {
        tracks = tracks.where((t) => !dislikedTracks.contains(t.id)).toList();
      }

      return tracks.take(50).toList();
    } catch (_) {
      return [];
    }
  }

  double _rankTrack(Track t) {
    double score = 0;
    if (t.isLossless) score += 10;
    if (t.durationMs >= 180000 && t.durationMs <= 360000) score += 5;
    return score;
  }

  bool _isDisallowedContent(String title) {
    final lower = title.toLowerCase();
    const disallowed = [
      '8 hour',
      '10 hour',
      'full album',
      'audiobook',
      'podcast',
      'sleep rain',
      'rain sounds',
      'white noise',
      'meditation',
      'loop',
      'mix ',
      'version)',
      'edit)',
      'remix)',
      'sped up',
      'slowed'
    ];
    return disallowed.any((d) => lower.contains(d));
  }

  Future<List<Album>> _loadAlbums(YouTubeMusicProvider ytProvider) async {
    try {
      final normName = widget.artist.name.toLowerCase().trim();
      final results = await widget.controller.repository
          .unifiedSearch('${widget.artist.name} albums');
      var matched = results.albums.where((a) {
        final ar = a.artistName.toLowerCase().trim();
        return ar.contains(normName) || normName.contains(ar) || a.artistId == widget.artist.id;
      }).toList();
      if (matched.isEmpty) {
        final direct = await widget.controller.repository.unifiedSearch(widget.artist.name);
        matched = direct.albums.where((a) {
          final ar = a.artistName.toLowerCase().trim();
          return ar.contains(normName) || normName.contains(ar) || a.artistId == widget.artist.id;
        }).toList();
      }
      return matched.take(24).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Album>> _loadSinglesAndEps(YouTubeMusicProvider ytProvider) async {
    try {
      final results = await widget.controller.repository
          .unifiedSearch('${widget.artist.name} singles');
      return results.albums
          .where((a) =>
              a.artistName.toLowerCase().contains(widget.artist.name.toLowerCase()))
          .take(20)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Playlist>> _loadPlaylists(YouTubeMusicProvider ytProvider) async {
    try {
      final results = await widget.controller.repository
          .unifiedSearch('${widget.artist.name} playlists');
      return results.playlists
          .where((p) =>
              p.title.toLowerCase().contains(widget.artist.name.toLowerCase()))
          .take(10)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _startArtistRadio() async {
    if (_startingRadio) return;
    setState(() => _startingRadio = true);
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Starting ${widget.artist.name} Radio…'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    try {
      final tracks = await widget.controller.startArtistRadio(
        widget.artist,
        popularSongs: _popularSongs,
        similarArtists: _relatedArtists,
        limit: 40,
      );
      if (mounted && tracks.isEmpty) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text('Could not start ${widget.artist.name} Radio right now.'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _startingRadio = false);
    }
  }

  Future<List<Artist>> _loadRelatedArtists(
      YouTubeMusicProvider ytProvider) async {
    try {
      final results = await widget.controller.repository
          .unifiedSearch('artists like ${widget.artist.name}');
      return results.artists
          .where((a) => a.name.toLowerCase() != widget.artist.name.toLowerCase())
          .take(10)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<String?> _loadBio(YouTubeMusicProvider ytProvider) async => null;

  void _showAllPopularSongs() {
    setState(() {
      _showingPopularCount;
      _hasLoadedMore = true;
    });
  }

  Future<void> _openShowAll(String section) async {
    setState(() {
      _showAllSection = section;
      _discographyAlbums = null;
    });

    if (section == 'albums' &&
        _albumsBrowseId != null &&
        _albumsParams != null) {
      setState(() => _loadingDiscography = true);
      try {
        final full = await YouTubeMusicProvider().getArtistDiscography(
          _albumsBrowseId!,
          _albumsParams!,
          artistName: widget.artist.name,
        );
        if (mounted && _showAllSection == 'albums' && full.isNotEmpty) {
          setState(() {
            _discographyAlbums = full;
            _loadingDiscography = false;
          });
          return;
        }
      } catch (_) {}
      if (mounted) setState(() => _loadingDiscography = false);
    } else if (section == 'singlesAndEps' &&
        _singlesBrowseId != null &&
        _singlesParams != null) {
      setState(() => _loadingDiscography = true);
      try {
        final full = await YouTubeMusicProvider().getArtistDiscography(
          _singlesBrowseId!,
          _singlesParams!,
          artistName: widget.artist.name,
        );
        if (mounted && _showAllSection == 'singlesAndEps' && full.isNotEmpty) {
          setState(() {
            _discographyAlbums = full;
            _loadingDiscography = false;
          });
          return;
        }
      } catch (_) {}
      if (mounted) setState(() => _loadingDiscography = false);
    }
  }

  Widget _buildShowAllView(CollectionPalette palette, bool isMobile) {
    String title = '';
    int count = 0;
    Widget content;

    switch (_showAllSection) {
      case 'popularSongs':
        title = 'Popular songs';
        count = _popularSongs.length;
        content = _buildPopularSongsList(palette, isMobile, showAll: true);
        break;
      case 'albums':
        title = 'Albums';
        final items = _discographyAlbums ?? _albums;
        count = items.length;
        content = _loadingDiscography
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            : _buildGridShelf(
                isMobile,
                items.map((a) => _buildAlbumCard(palette, a, isMobile)).toList(),
              );
        break;
      case 'singlesAndEps':
        title = 'Singles & EPs';
        final items = _discographyAlbums ?? _singlesAndEps;
        count = items.length;
        content = _loadingDiscography
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            : _buildGridShelf(
                isMobile,
                items.map((a) => _buildAlbumCard(palette, a, isMobile)).toList(),
              );
        break;
      case 'videos':
        title = 'Videos';
        count = _videos.length;
        content = _buildGridShelf(
          isMobile,
          _videos.map((v) => _buildVideoCard(palette, v, isMobile)).toList(),
        );
        break;
      case 'playlists':
        title = 'Playlists';
        count = _playlists.length;
        content = _buildGridShelf(
          isMobile,
          _playlists
              .map((p) => _buildPlaylistCard(palette, p, isMobile))
              .toList(),
        );
        break;
      case 'relatedArtists':
        title = 'Fans also like';
        count = _relatedArtists.length;
        content = _buildGridShelf(
          isMobile,
          _relatedArtists
              .map((a) => _buildArtistCard(palette, a, isMobile))
              .toList(),
          isCircle: true,
        );
        break;
      default:
        content = const SizedBox.shrink();
    }

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded,
              color: palette.textPrimary, size: 22),
          onPressed: () => setState(() => _showAllSection = null),
          tooltip: 'Back',
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.artist.name} — $title',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '$count items',
              style: TextStyle(color: palette.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 16 : 32,
          vertical: 20,
        ),
        physics: AppSettings().scrollPhysics,
        child: content,
      ),
    );
  }

  Widget _buildGridShelf(bool isMobile, List<Widget> children,
      {bool isCircle = false}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final int crossAxisCount = width < 480
            ? 2
            : (width < 720 ? 3 : (width < 980 ? 4 : (width < 1280 ? 5 : 6)));
        final double itemWidth =
            (width - ((crossAxisCount - 1) * 16)) / crossAxisCount;
        final double itemHeight = isCircle ? itemWidth + 40 : itemWidth + 80;
        final double childAspectRatio = (itemWidth / itemHeight).clamp(0.4, 1.2);

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 16,
            mainAxisSpacing: 20,
            childAspectRatio: childAspectRatio,
          ),
          itemCount: children.length,
          itemBuilder: (context, index) => children[index],
        );
      },
    );
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return '-';
    final sec = ms ~/ 1000;
    final min = sec ~/ 60;
    final remSec = sec % 60;
    return '$min:${remSec.toString().padLeft(2, '0')}';
  }

  Widget _buildSkeletonRow(CollectionPalette palette) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.divider)),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 12,
            decoration: BoxDecoration(
              color: palette.textPrimary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: palette.textPrimary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 24),
          Container(
            width: 36,
            height: 12,
            decoration: BoxDecoration(
              color: palette.textPrimary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturedReleaseCard(CollectionPalette palette, Album release) {
    final badge = [
      if (release.albumType != null && release.albumType!.isNotEmpty)
        release.albumType!.toUpperCase()
      else
        'FEATURED RELEASE',
      if (release.releaseYear != null) '${release.releaseYear}',
    ].join(' • ');
    return InkWell(
      onTap: () => widget.onOpenDetail?.call(release),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: palette.textPrimary.withValues(alpha: 0.12),
            width: 0.9,
          ),
        ),
        child: Row(
          children: [
            ArgonArtworkImage(
              url: release.coverUrl,
              width: 72,
              height: 72,
              targetResolution: 400,
              borderRadius: BorderRadius.circular(12),
              showDepthShadow: true,
              fallbackIcon: Icons.album_rounded,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    badge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: palette.accentHighlight,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    release.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: palette.textPrimary,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Tap to explore full release',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: palette.playButtonBg.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chevron_right_rounded,
                color: palette.textPrimary,
                size: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCircleOverlayButton({
    required CollectionPalette palette,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color? iconColor,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.overlayButtonBg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon,
                color: iconColor ?? palette.overlayButtonFg, size: 20),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final heroUrl = _resolvedAvatar ?? widget.artist.avatarUrl;
    _ensureArtistColor(heroUrl);
    final palette = CollectionPalette.resolve(
      key: widget.artist.name,
      theme: theme,
      artworkTint: _artistColor,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final heroExpandedHeight = isMobile ? 375.0 : 56.0;

        if (_showAllSection != null) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _showAllSection != null) {
                setState(() => _showAllSection = null);
              }
            },
            child: _buildShowAllView(palette, isMobile),
          );
        }

        return Scaffold(
          backgroundColor: palette.background,
          body: CustomScrollView(
            controller: _scrollController,
            cacheExtent: 1200,
            physics: AppSettings().scrollPhysics,
            slivers: [
              // 1. Immersive Full-Bleed Hero (Mobile) / Compact Atmospheric Top Bar (Desktop)
              SliverAppBar(
                pinned: true,
                expandedHeight: heroExpandedHeight,
                backgroundColor: isMobile ? palette.background : palette.heroTop,
                surfaceTintColor: Colors.transparent,
                leadingWidth: 58,
                leading: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 6, bottom: 6),
                  child: _buildCircleOverlayButton(
                    palette: palette,
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: widget.onBack,
                  ),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _buildCircleOverlayButton(
                      palette: palette,
                      icon:
                          _isFollowing ? Icons.check_rounded : Icons.add_rounded,
                      tooltip: _isFollowing ? 'Following' : 'Follow artist',
                      iconColor: _isFollowing
                          ? palette.accentHighlight
                          : palette.overlayButtonFg,
                      onPressed: _toggleFollow,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _buildCircleOverlayButton(
                      palette: palette,
                      icon: Icons.share_rounded,
                      tooltip: 'Share artist',
                      onPressed: () {
                        TrackShareDialog.showArtist(
                          context,
                          name: widget.artist.name,
                          coverUrl: _resolvedAvatar ?? widget.artist.avatarUrl,
                          id: widget.artist.id,
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: PopupMenuButton<String>(
                      tooltip: 'More options',
                      color: theme.surfaceCard,
                      icon: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: palette.overlayButtonBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.more_vert_rounded,
                          color: palette.overlayButtonFg,
                          size: 20,
                        ),
                      ),
                      onSelected: (val) {
                        if (val == 'radio') {
                          _startArtistRadio();
                        } else if (val == 'refresh') {
                          _loadArtistData(forceRefresh: true);
                        } else if (val == 'follow') {
                          _toggleFollow();
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(
                          value: 'follow',
                          child: Text(
                            _isFollowing ? 'Unfollow artist' : 'Follow artist',
                            style: TextStyle(color: theme.textPrimary),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'radio',
                          child: Text(
                            'Start Artist Radio',
                            style: TextStyle(color: theme.textPrimary),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'refresh',
                          child: Text(
                            'Refresh artist page',
                            style: TextStyle(color: theme.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                flexibleSpace: isMobile
                    ? FlexibleSpaceBar(
                        collapseMode: CollapseMode.parallax,
                        titlePadding: const EdgeInsetsDirectional.only(
                            start: 60, bottom: 14, end: 136),
                        title: LayoutBuilder(
                          builder: (context, flexConstraints) {
                            final isCollapsed =
                                flexConstraints.maxHeight <= 104;
                            if (!isCollapsed) return const SizedBox.shrink();
                            return Row(
                              children: [
                                ClipOval(
                                  child: ArgonArtworkImage(
                                    url: heroUrl,
                                    width: 28,
                                    height: 28,
                                    targetResolution: 256,
                                    fallbackIcon: Icons.person_rounded,
                                    showDepthShadow: false,
                                    showGlassBorder: false,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    widget.artist.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        background: Stack(
                          fit: StackFit.expand,
                          children: [
                            ArgonArtworkImage(
                              url: heroUrl,
                              width: constraints.maxWidth,
                              height: heroExpandedHeight,
                              fit: BoxFit.cover,
                              targetResolution: 1200,
                              preserveAspect: true,
                              borderRadius: BorderRadius.zero,
                              showGlassBorder: false,
                              fallbackIcon: Icons.person_rounded,
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.25),
                                    Colors.transparent,
                                    palette.heroMid.withValues(alpha: 0.56),
                                    palette.background,
                                  ],
                                  stops: const [0.0, 0.36, 0.74, 1.0],
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : null,
              ),

              // 2. Editorial Artist Header (Centered Mobile SS layout / Sleek Atmospheric Desktop Hero)
              SliverToBoxAdapter(
                child: isMobile
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              widget.artist.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: ArgonTypography.fontFamily,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              children: [
                                Text(
                                  'ARTIST',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: palette.textMuted,
                                  ),
                                ),
                                if (_audienceSize != null &&
                                    _audienceSize!.isNotEmpty) ...[
                                  Text('•',
                                      style:
                                          TextStyle(color: palette.textMuted)),
                                  Text(
                                    _audienceSize!,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: palette.playButtonBg,
                                        foregroundColor: palette.playButtonFg,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      icon: const Icon(Icons.play_arrow_rounded,
                                          size: 22),
                                      label: const Text(
                                        'Play',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      onPressed: () {
                                        if (_popularSongs.isNotEmpty) {
                                          widget.controller.playQueue(
                                            _popularSongs,
                                            startIndex: 0,
                                            context: PlaybackContext(
                                              title: widget.artist.name,
                                              type: PlaybackContextType.artist,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: TextButton.icon(
                                      style: TextButton.styleFrom(
                                        backgroundColor:
                                            palette.secondaryButtonBg,
                                        foregroundColor:
                                            palette.secondaryButtonFg,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      icon: const Icon(Icons.shuffle_rounded,
                                          size: 19),
                                      label: const Text(
                                        'Shuffle',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      onPressed: () {
                                        if (_popularSongs.isNotEmpty) {
                                          final shuffled =
                                              List<Track>.from(_popularSongs)
                                                ..shuffle();
                                          widget.controller.playQueue(
                                            shuffled,
                                            startIndex: 0,
                                            context: PlaybackContext(
                                              title: widget.artist.name,
                                              type: PlaybackContextType.artist,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    backgroundColor: _isFollowing
                                        ? palette.accentHighlight
                                            .withValues(alpha: 0.20)
                                        : palette.surfaceElevated,
                                    foregroundColor: _isFollowing
                                        ? palette.accentHighlight
                                        : palette.textPrimary,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: Icon(
                                    _isFollowing
                                        ? Icons.check_circle_rounded
                                        : Icons.person_add_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _isFollowing ? 'Following' : 'Follow',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13),
                                  ),
                                  onPressed: _toggleFollow,
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    backgroundColor: palette.surfaceElevated,
                                    foregroundColor: palette.textPrimary,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon:
                                      const Icon(Icons.radio_rounded, size: 16),
                                  label: const Text(
                                    'Artist Radio',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13),
                                  ),
                                  onPressed: _startArtistRadio,
                                ),
                              ],
                            ),
                                if (_bio != null && _bio!.trim().isNotEmpty) ...[
                              const SizedBox(height: 14),
                              GestureDetector(
                                onTap: () => setState(
                                    () => _bioExpanded = !_bioExpanded),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _bio!.trim(),
                                    maxLines: _bioExpanded ? 20 : 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: palette.textSecondary,
                                      height: 1.45,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (_albums.isNotEmpty || _singlesAndEps.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              _buildFeaturedReleaseCard(
                                palette,
                                _albums.isNotEmpty ? _albums.first : _singlesAndEps.first,
                              ),
                            ],
                          ],
                        ),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              palette.heroTop,
                              palette.heroMid,
                              palette.background,
                            ],
                            stops: const [0.0, 0.55, 1.0],
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(32, 12, 32, 22),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: AppSettings().reduceMotion ? 1.0 : 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (context, animVal, child) => Opacity(
                            opacity: animVal.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, (1 - animVal) * 14),
                              child: child,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                width: 156,
                                height: 156,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: palette.accentHighlight
                                        .withValues(alpha: 0.45),
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          palette.heroTop.withValues(alpha: 0.55),
                                      blurRadius: 30,
                                      spreadRadius: 4,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: ArgonArtworkImage(
                                    url: heroUrl,
                                    width: 156,
                                    height: 156,
                                    targetResolution: 1200,
                                    fallbackIcon: Icons.person_rounded,
                                    showDepthShadow: false,
                                    showGlassBorder: false,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: palette.accentHighlight
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: palette.accentHighlight
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Text(
                                        'ARTIST',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.2,
                                          color: palette.accentHighlight,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  Text(
                                    widget.artist.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: ArgonTypography.fontFamily,
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.6,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  if (_audienceSize != null &&
                                      _audienceSize!.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _audienceSize!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                  if (_bio != null &&
                                      _bio!.trim().isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    GestureDetector(
                                      onTap: () => setState(
                                          () => _bioExpanded = !_bioExpanded),
                                      child: Text(
                                        _bio!.trim(),
                                        maxLines: _bioExpanded ? 8 : 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: palette.textSecondary,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      SizedBox(
                                        height: 40,
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                palette.playButtonBg,
                                            foregroundColor:
                                                palette.playButtonFg,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 20),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(
                                              Icons.play_arrow_rounded,
                                              size: 20),
                                          label: const Text('Play',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14)),
                                          onPressed: () {
                                            if (_popularSongs.isNotEmpty) {
                                              widget.controller.playQueue(
                                                _popularSongs,
                                                startIndex: 0,
                                                context: PlaybackContext(
                                                  title: widget.artist.name,
                                                  type: PlaybackContextType
                                                      .artist,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                      SizedBox(
                                        height: 40,
                                        child: TextButton.icon(
                                          style: TextButton.styleFrom(
                                            backgroundColor:
                                                palette.secondaryButtonBg,
                                            foregroundColor:
                                                palette.secondaryButtonFg,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 18),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(
                                              Icons.shuffle_rounded,
                                              size: 18),
                                          label: const Text('Shuffle',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14)),
                                          onPressed: () {
                                            if (_popularSongs.isNotEmpty) {
                                              final shuffled =
                                                  List<Track>.from(
                                                      _popularSongs)
                                                    ..shuffle();
                                              widget.controller.playQueue(
                                                shuffled,
                                                startIndex: 0,
                                                context: PlaybackContext(
                                                  title: widget.artist.name,
                                                  type: PlaybackContextType
                                                      .artist,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                      SizedBox(
                                        height: 40,
                                        child: TextButton.icon(
                                          style: TextButton.styleFrom(
                                            backgroundColor: _isFollowing
                                                ? palette.accentHighlight
                                                    .withValues(alpha: 0.20)
                                                : palette.surfaceElevated,
                                            foregroundColor: _isFollowing
                                                ? palette.accentHighlight
                                                : palette.textPrimary,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 16),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: Icon(
                                            _isFollowing
                                                ? Icons.check_circle_rounded
                                                : Icons.person_add_rounded,
                                            size: 16,
                                          ),
                                          label: Text(
                                            _isFollowing
                                                ? 'Following'
                                                : 'Follow',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13),
                                          ),
                                          onPressed: _toggleFollow,
                                        ),
                                      ),
                                      SizedBox(
                                        height: 40,
                                        child: TextButton.icon(
                                          style: TextButton.styleFrom(
                                            backgroundColor:
                                                palette.surfaceElevated,
                                            foregroundColor:
                                                palette.textPrimary,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 16),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(Icons.radio_rounded,
                                              size: 16),
                                          label: const Text('Artist Radio',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13)),
                                          onPressed: _startArtistRadio,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (constraints.maxWidth >= 880 &&
                                (_albums.isNotEmpty || _singlesAndEps.isNotEmpty)) ...[
                              const SizedBox(width: 24),
                              SizedBox(
                                width: 280,
                                child: _buildLatestReleaseCard(palette, false, inHero: true),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
              ),

              // 3. Body: Loading, Error, or Sections
              if (_isLoading)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 16 : 32, vertical: 16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildSkeletonRow(palette),
                      childCount: 5,
                    ),
                  ),
                )
              else if (_errorMessage != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline_rounded,
                              color: palette.textMuted, size: 48),
                          const SizedBox(height: 16),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: palette.textSecondary, fontSize: 14),
                          ),
                          const SizedBox(height: 20),
                          OutlinedButton.icon(
                            onPressed: () =>
                                _loadArtistData(forceRefresh: true),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.textPrimary,
                              side: BorderSide(color: palette.divider),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                      isMobile ? 16 : 32, 10, isMobile ? 16 : 32, 40),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      if (_popularSongs.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Popular songs',
                          isMobile,
                          onShowAll: _popularSongs.length > 5
                              ? () => _openShowAll('popularSongs')
                              : null,
                        ),
                        _buildPopularSongsList(palette, isMobile),
                        const SizedBox(height: 28),
                      ],
                      if (_albums.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Albums',
                          isMobile,
                          onShowAll: () => _openShowAll('albums'),
                        ),
                        Builder(builder: (_) {
                          final withYears = _albums
                              .where((a) => (a.releaseYear ?? 0) > 1900)
                              .toList()
                            ..sort((a, b) => (b.releaseYear ?? 0)
                                .compareTo(a.releaseYear ?? 0));
                          if (withYears.isNotEmpty) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  height: 40,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: withYears.length,
                                    separatorBuilder: (_, __) => Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      child: Icon(Icons.arrow_forward_rounded,
                                          size: 13, color: palette.textMuted),
                                    ),
                                    itemBuilder: (_, idx) {
                                      final alb = withYears[idx];
                                      return ActionChip(
                                        backgroundColor:
                                            palette.surfaceElevated,
                                        side:
                                            BorderSide(color: palette.divider),
                                        avatar: Icon(Icons.history_rounded,
                                            size: 14,
                                            color: palette.accentHighlight),
                                        label: Text(
                                          '${alb.releaseYear} · ${alb.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: palette.textPrimary),
                                        ),
                                        onPressed: () =>
                                            widget.onOpenDetail?.call(alb),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                            );
                          }
                          return const SizedBox.shrink();
                        }),
                        _buildAlbumsShelf(palette, isMobile, _albums),
                        const SizedBox(height: 28),
                      ],
                      if (_singlesAndEps.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Singles & EPs',
                          isMobile,
                          onShowAll: () => _openShowAll('singlesAndEps'),
                        ),
                        _buildAlbumsShelf(palette, isMobile, _singlesAndEps),
                        const SizedBox(height: 28),
                      ],
                      if (_playlists.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Playlists featuring ${widget.artist.name}',
                          isMobile,
                          onShowAll: () => _openShowAll('playlists'),
                        ),
                        _buildPlaylistsShelf(palette, isMobile),
                        const SizedBox(height: 28),
                      ],
                      if (_relatedArtists.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Fans also like',
                          isMobile,
                          onShowAll: () => _openShowAll('relatedArtists'),
                        ),
                        _buildRelatedArtistsShelf(palette, isMobile),
                        const SizedBox(height: 28),
                      ],
                      if (_videos.isNotEmpty) ...[
                        _buildSectionHeader(
                          palette,
                          'Videos',
                          isMobile,
                          onShowAll: () => _openShowAll('videos'),
                        ),
                        _buildVideosShelf(palette, isMobile),
                        const SizedBox(height: 28),
                      ],
                      if (_popularSongs.isEmpty &&
                          _videos.isEmpty &&
                          _albums.isEmpty &&
                          _singlesAndEps.isEmpty &&
                          _playlists.isEmpty &&
                          _relatedArtists.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(Icons.person_search_rounded,
                                    color: palette.textMuted, size: 48),
                                const SizedBox(height: 16),
                                Text(
                                  'No data available for this artist',
                                  style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Check back later or try another artist',
                                  style: TextStyle(
                                      color: palette.textMuted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 80),
                    ]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(
    CollectionPalette palette,
    String title,
    bool isMobile, {
    VoidCallback? onShowAll,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: isMobile ? 18 : 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: palette.textPrimary,
                fontFamily: ArgonTypography.fontFamily,
              ),
            ),
          ),
          if (onShowAll != null)
            TextButton(
              onPressed: onShowAll,
              child: Text(
                'Show all',
                style: TextStyle(
                  color: palette.accentHighlight,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPopularSongsList(CollectionPalette palette, bool isMobile,
      {bool showAll = false}) {
    final displayCount = (showAll || _hasLoadedMore)
        ? _popularSongs.length
        : _showingPopularCount.clamp(0, _popularSongs.length);
    final tracksToShow = _popularSongs.take(displayCount).toList();

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => Column(
        children: [
          ...List.generate(tracksToShow.length, (index) {
            final track = tracksToShow[index];
            final isCurrentTrack =
                widget.controller.currentTrack?.id == track.id;

            return SwipeableTrackRow(
              track: track,
              controller: widget.controller,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
              onTap: () {
                if (isCurrentTrack) {
                  widget.controller.togglePlayPause();
                } else {
                  widget.controller.playQueue(
                    _popularSongs,
                    startIndex: index,
                    context: PlaybackContext(
                      title: widget.artist.name,
                      type: PlaybackContextType.artist,
                    ),
                  );
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 4 : 10,
                  vertical: isMobile ? 12 : 10,
                ),
                decoration: BoxDecoration(
                  color: isCurrentTrack
                      ? palette.accentHighlight.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius:
                      isCurrentTrack ? BorderRadius.circular(10) : null,
                  border: isCurrentTrack
                      ? Border.all(
                          color:
                              palette.accentHighlight.withValues(alpha: 0.35),
                        )
                      : Border(
                          bottom: BorderSide(color: palette.divider, width: 0.8),
                        ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: isCurrentTrack
                          ? EqualizerBars(
                              isPlaying: widget.controller.isPlaying,
                              color: palette.accentHighlight,
                            )
                          : Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: palette.textMuted,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    ArgonArtworkImage(
                      url: track.coverUrl,
                      width: 42,
                      height: 42,
                      targetResolution: 200,
                      borderRadius: BorderRadius.circular(8),
                      fallbackIcon: Icons.music_note_rounded,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: ArgonTypography.fontFamily,
                                    fontSize: isMobile ? 15 : 14,
                                    fontWeight: FontWeight.w600,
                                    color: isCurrentTrack
                                        ? palette.accentHighlight
                                        : palette.textPrimary,
                                  ),
                                ),
                              ),
                              OfflineBadge(trackId: track.id),
                            ],
                          ),
                          const SizedBox(height: 2),
                          InkWell(
                            onTap: () {
                              widget.onOpenDetail?.call(Artist(
                                id: track.artistName,
                                name: track.artistName,
                                sourceProviderId: track.sourceProviderId,
                              ));
                            },
                            child: Text(
                              track.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isMobile) ...[
                      Expanded(
                        flex: 4,
                        child: InkWell(
                          onTap: () {
                            if (track.albumName.trim().isNotEmpty) {
                              widget.onOpenDetail?.call(Album(
                                id: track.albumName,
                                title: track.albumName,
                                artistName: track.artistName,
                                coverUrl: track.coverUrl,
                                sourceProviderId: track.sourceProviderId,
                              ));
                            }
                          },
                          child: Text(
                            track.albumName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: palette.textSecondary),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 70,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: track.isLossless
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: palette.accentHighlight
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: palette.accentHighlight
                                          .withValues(alpha: 0.4),
                                      width: 1,
                                    ),
                                  ),
                                  child: Text(
                                    'FLAC',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: palette.accentHighlight,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                    SizedBox(
                      width: 44,
                      child: Text(
                        _formatDuration(track.durationMs),
                        textAlign: TextAlign.right,
                        style:
                            TextStyle(fontSize: 12, color: palette.textMuted),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.more_vert_rounded,
                          color: palette.textMuted, size: 19),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      onPressed: () => TrackContextMenu.show(
                        context,
                        controller: widget.controller,
                        track: track,
                      ),
                    ),
                  ],
                ),
              ),
              ),
            );
          }),
          if (!showAll && !_hasLoadedMore && _popularSongs.length > 5)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: TextButton(
                onPressed: _showAllPopularSongs,
                child: Text(
                  'Show ${_popularSongs.length - _showingPopularCount} more songs',
                  style: TextStyle(
                      color: palette.accentHighlight,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAlbumsShelf(
      CollectionPalette palette, bool isMobile, List<Album> albums) {
    return ArgonScrollableShelf(
      height: 235,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: albums.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final album = albums[index];
            return SizedBox(
              width: 155,
              child: _buildAlbumCard(palette, album, isMobile),
            );
          },
        );
      },
    );
  }

  Widget _buildLatestReleaseCard(CollectionPalette palette, bool isMobile,
      {bool inHero = false}) {
    final candidates = [..._albums, ..._singlesAndEps];
    if (candidates.isEmpty) return const SizedBox.shrink();
    candidates.sort((a, b) => (b.releaseYear ?? 0).compareTo(a.releaseYear ?? 0));
    final latest = candidates.first;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: AppSettings().reduceMotion ? 1.0 : 0.0, end: 1.0),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - v) * 10),
          child: child,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: inHero ? 0 : 24),
        child: _HoverElevationCard(
          borderRadius: BorderRadius.circular(18),
          onTap: () => widget.onOpenDetail?.call(latest),
          child: Container(
            padding: EdgeInsets.all(inHero ? 12 : 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.heroMid.withValues(alpha: 0.42),
                  palette.surfaceElevated.withValues(alpha: 0.82),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: palette.accentHighlight.withValues(alpha: 0.24),
              ),
            ),
            child: Row(
              children: [
                ArgonArtworkImage(
                  url: latest.coverUrl,
                  width: inHero ? 58 : (isMobile ? 68 : 78),
                  height: inHero ? 58 : (isMobile ? 68 : 78),
                  targetResolution: 400,
                  borderRadius: BorderRadius.circular(12),
                  showDepthShadow: true,
                  depthShadowColor: palette.heroTop,
                  fallbackIcon: Icons.album_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        latest.releaseYear != null
                            ? 'LATEST RELEASE • ${latest.releaseYear}'
                            : 'LATEST RELEASE',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: palette.accentHighlight,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        latest.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: inHero ? 14 : (isMobile ? 16 : 18),
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latest.albumType ?? 'Album',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.playButtonBg,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: palette.playButtonFg,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlbumCard(
      CollectionPalette palette, Album album, bool isMobile) {
    return _HoverElevationCard(
      onTap: () => widget.onOpenDetail?.call(album),
      borderRadius: BorderRadius.circular(14),
      overlayBadge: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: palette.playButtonBg,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 10,
            ),
          ],
        ),
        child: Icon(Icons.play_arrow_rounded, color: palette.playButtonFg, size: 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ArgonArtworkImage(
            url: album.coverUrl,
            width: 155,
            height: 155,
            targetResolution: 400,
            borderRadius: BorderRadius.circular(12),
            showDepthShadow: true,
            depthShadowColor: palette.heroTop,
            showGlassBorder: true,
            fallbackIcon: Icons.album_rounded,
          ),
          const SizedBox(height: 8),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isMobile ? 13 : 14,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            album.releaseYear != null
                ? '${album.artistName} • ${album.releaseYear}'
                : album.artistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildVideosShelf(CollectionPalette palette, bool isMobile) {
    return ArgonScrollableShelf(
      height: 185,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: _videos.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final video = _videos[index];
            return SizedBox(
              width: 220,
              child: _buildVideoCard(palette, video, isMobile),
            );
          },
        );
      },
    );
  }

  Widget _buildVideoCard(
      CollectionPalette palette, Track video, bool isMobile) {
    return InkWell(
      onTap: () {
        if (widget.controller.currentTrack?.id != video.id) {
          widget.controller.playTrackItem(video);
        } else if (!widget.controller.isPlaying) {
          widget.controller.togglePlayPause();
        }
        widget.controller.requestOpenMusicVideo();
      },
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              ArgonArtworkImage(
                url: video.coverUrl,
                width: 220,
                height: 124,
                targetResolution: 480,
                borderRadius: BorderRadius.circular(12),
                showDepthShadow: true,
                depthShadowColor: palette.heroTop,
                showGlassBorder: true,
                fallbackIcon: Icons.ondemand_video_rounded,
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.56),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            video.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isMobile ? 13 : 14,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            video.durationMs > 0
                ? '${video.artistName} • ${video.formattedDuration}'
                : video.artistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistsShelf(CollectionPalette palette, bool isMobile) {
    return ArgonScrollableShelf(
      height: 230,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: _playlists.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final playlist = _playlists[index];
            return SizedBox(
              width: 155,
              child: _buildPlaylistCard(palette, playlist, isMobile),
            );
          },
        );
      },
    );
  }

  Widget _buildPlaylistCard(
      CollectionPalette palette, Playlist playlist, bool isMobile) {
    return InkWell(
      onTap: () => widget.onOpenDetail?.call(playlist),
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ArgonArtworkImage(
            url: playlist.coverUrl,
            width: 155,
            height: 155,
            targetResolution: 400,
            borderRadius: BorderRadius.circular(12),
            showDepthShadow: true,
            depthShadowColor: palette.heroTop,
            showGlassBorder: true,
            fallbackIcon: Icons.queue_music_rounded,
          ),
          const SizedBox(height: 8),
          Text(
            playlist.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isMobile ? 13 : 14,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            playlist.ownerName ?? 'Playlist',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildRelatedArtistsShelf(CollectionPalette palette, bool isMobile) {
    return ArgonScrollableShelf(
      height: 185,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: _relatedArtists.length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, index) {
            final artist = _relatedArtists[index];
            return SizedBox(
              width: 126,
              child: _buildArtistCard(palette, artist, isMobile),
            );
          },
        );
      },
    );
  }

  Widget _buildArtistCard(
      CollectionPalette palette, Artist artist, bool isMobile) {
    return _HoverElevationCard(
      onTap: () => widget.onOpenDetail?.call(artist),
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 116,
            height: 116,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: palette.divider, width: 1),
            ),
            child: ClipOval(
              child: ArgonArtworkImage(
                url: artist.avatarUrl,
                width: 116,
                height: 116,
                targetResolution: 300,
                fallbackIcon: Icons.person_rounded,
                showDepthShadow: true,
                depthShadowColor: palette.heroTop,
                showGlassBorder: false,
              ),
            ),
          ),
          Text(
            artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: isMobile ? 12 : 13,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _HoverElevationCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final Widget? overlayBadge;

  const _HoverElevationCard({
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.overlayBadge,
  });

  @override
  State<_HoverElevationCard> createState() => _HoverElevationCardState();
}

class _HoverElevationCardState extends State<_HoverElevationCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = AppSettings().reduceMotion;
    final scale = reduce
        ? 1.0
        : (_pressed ? 0.97 : (_hovered ? 1.03 : 1.0));
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: widget.borderRadius,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            child: Stack(
              children: [
                widget.child,
                if (widget.overlayBadge != null)
                  Positioned(
                    right: 8,
                    bottom: 46,
                    child: AnimatedOpacity(
                      opacity: _hovered ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 150),
                      child: AnimatedSlide(
                        offset: _hovered ? Offset.zero : const Offset(0, 0.2),
                        duration: const Duration(milliseconds: 150),
                        child: widget.overlayBadge!,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
