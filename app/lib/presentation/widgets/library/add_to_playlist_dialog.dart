import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/auth/youtube_library_sync_service.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

class AddToPlaylistDialog extends StatefulWidget {
  final PlayerController controller;
  final Track track;

  const AddToPlaylistDialog({
    super.key,
    required this.controller,
    required this.track,
  });

  static Future<void> show(BuildContext context, PlayerController controller, Track track) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => AddToPlaylistDialog(controller: controller, track: track),
    );
  }

  @override
  State<AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<AddToPlaylistDialog> {
  List<LocalPlaylist> _playlists = [];
  final Set<String> _containingPlaylistIds = {};
  bool _isLoading = true;

  IconData _resolveIcon(int code) {
    if (code == Icons.album_rounded.codePoint) return Icons.album_rounded;
    if (code == Icons.nightlight_round.codePoint) return Icons.nightlight_round;
    if (code == Icons.graphic_eq_rounded.codePoint) return Icons.graphic_eq_rounded;
    if (code == Icons.auto_awesome.codePoint) return Icons.auto_awesome;
    return Icons.music_note_rounded;
  }

  @override
  void initState() {
    super.initState();
    _loadPlaylists();
  }

  static String _normTrackSig(String title, String artist) {
    final t = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '').trim();
    final a = artist.toLowerCase().split(RegExp(r',|&|feat\.?|ft\.?')).first.replaceAll(RegExp(r'[^a-z0-9]+'), '').trim();
    return '$t|$a';
  }

  Future<void> _loadPlaylists() async {
    final playlists = await widget.controller.database.getAllPlaylists();
    final containing = <String>{};
    final targetSig = _normTrackSig(widget.track.title, widget.track.artistName);

    for (final pl in playlists) {
      final tracks = await widget.controller.database.getTracksForPlaylist(pl.id);
      final alreadyIn = tracks.any((t) =>
          t.trackId == widget.track.id ||
          (targetSig.length > 3 && _normTrackSig(t.trackTitle, t.artistName) == targetSig));
      if (alreadyIn) {
        containing.add(pl.id);
      }
    }

    if (mounted) {
      setState(() {
        _playlists = playlists;
        _containingPlaylistIds.addAll(containing);
        _isLoading = false;
      });
    }
  }

  Future<void> _addTrackToPlaylist(LocalPlaylist pl) async {
    final isContained = _containingPlaylistIds.contains(pl.id);
    if (isContained) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${widget.track.title}" is already in "${pl.name}"'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    // CRITICAL: If this is a synced YouTube playlist (`yt_pl_*`), hydrate its remote
    // tracks into SQLite BEFORE inserting the new track so existing remote songs never
    // disappear behind a single locally-inserted row.
    List<Track> currentTracks = const [];
    if (YouTubeLibrarySyncService.isSyncedPlaylistId(pl.id)) {
      currentTracks = await YouTubeLibrarySyncService.hydrateSyncedPlaylistTracks(
        widget.controller.database,
        playlistId: pl.id,
        description: pl.description,
      );
      final targetSig = _normTrackSig(widget.track.title, widget.track.artistName);
      final alreadyInRemote = currentTracks.any((t) =>
          t.id == widget.track.id ||
          (targetSig.length > 3 && _normTrackSig(t.title, t.artistName) == targetSig));
      if (alreadyInRemote) {
        if (mounted) {
          setState(() => _containingPlaylistIds.add(pl.id));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('"${widget.track.title}" is already in "${pl.name}"'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
    } else {
      final dbExisting = await widget.controller.database.getTracksForPlaylist(pl.id);
      currentTracks = dbExisting
          .map((t) => Track(
                id: t.trackId,
                title: t.trackTitle,
                artistName: t.artistName,
                albumName: t.albumName,
                durationMs: t.durationMs,
                coverUrl: t.coverUrl,
                sourceProviderId: t.sourceProviderId,
              ))
          .toList();
    }

    final entryId = 'plt_${DateTime.now().millisecondsSinceEpoch}_${widget.track.id}';
    await widget.controller.database.addTrackToPlaylist(
      LocalPlaylistTracksCompanion(
        id: Value(entryId),
        playlistId: Value(pl.id),
        trackId: Value(widget.track.id),
        trackTitle: Value(widget.track.title),
        artistName: Value(widget.track.artistName),
        albumName: Value(widget.track.albumName),
        durationMs: Value(widget.track.durationMs),
        coverUrl: Value(widget.track.coverUrl),
        sourceProviderId: Value(widget.track.sourceProviderId),
        isLossless: Value(widget.track.isLossless),
        localPath: Value(widget.track.localPath),
        sortOrder: Value(currentTracks.length),
      ),
    );
    if (!mounted) return;
    setState(() {
      _containingPlaylistIds.add(pl.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added to "${pl.name}"')),
    );
  }

  void _showNewPlaylistDialog() {
    final nameCtrl = TextEditingController();
    final theme = ArgonTheme.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
        title: Text("New Playlist", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          style: TextStyle(color: theme.textPrimary),
          decoration: InputDecoration(
            hintText: "Playlist Name",
            hintStyle: TextStyle(color: theme.textMuted),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isNotEmpty) {
                final id = 'pl_${DateTime.now().millisecondsSinceEpoch}';
                await widget.controller.database.createPlaylist(
                  id: id,
                  name: name,
                  description: "Created by ${AppSettings().effectiveCreatorName}",
                );
                if (ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
                _loadPlaylists();
              }
            },
            child: const Text("Create", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return GlassContainer(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Add to Playlist", style: ArgonTypography.sectionTitleOf(context)),
                  const SizedBox(height: 4),
                  Text(
                    widget.track.title,
                    style: TextStyle(color: theme.textSecondary, fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: _showNewPlaylistDialog,
                icon: Icon(Icons.add, size: 18, color: theme.accent),
                label: Text("New Playlist", style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          Divider(color: theme.borderSubtle, height: 24),
          if (_isLoading)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: CircularProgressIndicator(color: theme.accent, strokeWidth: 2),
              ),
            )
          else if (_playlists.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24.0),
                child: Column(
                  children: [
                    Icon(Icons.playlist_add_rounded, size: 40, color: theme.textMuted),
                    const SizedBox(height: 8),
                    Text("No playlists created yet", style: TextStyle(color: theme.textSecondary)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                      ),
                      onPressed: _showNewPlaylistDialog,
                      child: const Text("Create First Playlist"),
                    ),
                  ],
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _playlists.length,
                itemBuilder: (context, index) {
                  final pl = _playlists[index];
                  final isContained = _containingPlaylistIds.contains(pl.id);
                  return Opacity(
                    opacity: isContained ? 0.68 : 1.0,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Color(pl.colorValue).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(_resolveIcon(pl.iconCode), color: Color(pl.colorValue), size: 20),
                      ),
                      title: Text(pl.name, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        isContained
                            ? 'Already in this playlist'
                            : (pl.description ?? 'Tap to add'),
                        style: TextStyle(
                          color: isContained ? theme.accent : theme.textMuted,
                          fontSize: 11.5,
                          fontWeight: isContained ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                      trailing: isContained
                          ? Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: theme.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: theme.accent.withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_rounded, color: theme.accent, size: 15),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Added',
                                    style: TextStyle(
                                      color: theme.accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Icon(
                              Icons.add_circle_outline_rounded,
                              color: theme.textMuted,
                              size: 24,
                            ),
                      onTap: isContained ? null : () => _addTrackToPlaylist(pl),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
