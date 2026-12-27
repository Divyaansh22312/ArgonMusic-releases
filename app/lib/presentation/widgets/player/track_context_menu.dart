import 'dart:async';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/addons/addons_registry_service.dart';
import '../../../domain/downloads/download_manager.dart';
import '../../../domain/listen_together/listen_together_service.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../library/add_to_playlist_dialog.dart';
import 'cast_controller_sheet.dart';
import 'song_info_dialog.dart';
import 'track_share_dialog.dart';

/// Top-level helper for opening the redesigned 3-dot track context menu.
Future<void> showTrackContextMenu(
  BuildContext context, {
  required PlayerController controller,
  required Track track,
  VoidCallback? onPlay,
  VoidCallback? onStartRadio,
  VoidCallback? onRemoveFromHistory,
  VoidCallback? onRemoveFromPlaylist,
}) {
  return TrackContextMenu.show(
    context,
    controller: controller,
    track: track,
    onPlay: onPlay,
    onStartRadio: onStartRadio,
    onRemoveFromHistory: onRemoveFromHistory,
    onRemoveFromPlaylist: onRemoveFromPlaylist,
  );
}

/// Redesigned, visually refined 3-dot track menu:
/// - Floating artwork header card with quality pill & inline Like toggle
/// - 4-action horizontal quick strip (Play Now, Play Next, Queue, Download)
/// - 1-tap Quick Add to Pinned Playlist & easy Remove from Current Playlist
/// - Clean grouped action cards with crisp icon badges and subtle borders
class TrackContextMenu extends StatelessWidget {
  final PlayerController controller;
  final Track track;
  final VoidCallback? onPlay;
  final VoidCallback? onStartRadio;
  final VoidCallback? onRemoveFromHistory;
  final VoidCallback? onRemoveFromPlaylist;

  const TrackContextMenu({
    super.key,
    required this.controller,
    required this.track,
    this.onPlay,
    this.onStartRadio,
    this.onRemoveFromHistory,
    this.onRemoveFromPlaylist,
  });

  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
    required Track track,
    VoidCallback? onPlay,
    VoidCallback? onStartRadio,
    VoidCallback? onRemoveFromHistory,
    VoidCallback? onRemoveFromPlaylist,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TrackContextMenu(
        controller: controller,
        track: track,
        onPlay: onPlay,
        onStartRadio: onStartRadio,
        onRemoveFromHistory: onRemoveFromHistory,
        onRemoveFromPlaylist: onRemoveFromPlaylist,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dm = DownloadManager.instance;
    final isDownloaded = dm.isDownloaded(track.id);
    final isLiked = controller.isTrackLikedSync(track.id);
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final quickPlId = settings.quickAddPlaylistId;
    final quickPlName = settings.quickAddPlaylistName;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(26),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.80,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Drag handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: theme.textMuted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),

                  // Rich Track Hero Header Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.surfaceElevated.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        ArgonArtworkImage(
                          url: track.coverUrl,
                          width: 54,
                          height: 54,
                          targetResolution: 160,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: theme.textPrimary,
                                  fontSize: 15,
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                track.albumName.isNotEmpty
                                    ? '${track.artistName} • ${track.albumName}'
                                    : track.artistName,
                                style: TextStyle(
                                  color: theme.textSecondary,
                                  fontSize: 12.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Material(
                          color: isLiked
                              ? Colors.pinkAccent.withValues(alpha: 0.16)
                              : theme.surfaceCard.withValues(alpha: 0.8),
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: isLiked ? 'Remove from Liked Songs' : 'Like Song',
                            icon: Icon(
                              isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              color: isLiked ? Colors.pinkAccent : theme.textSecondary,
                              size: 20,
                            ),
                            onPressed: () {
                              controller.toggleLikeTrack(track);
                              Navigator.of(context).pop();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 4-Tile Horizontal Quick Action Strip
                  Row(
                    children: [
                      Expanded(
                        child: _QuickTile(
                          icon: Icons.play_arrow_rounded,
                          label: 'Play',
                          color: theme.accent,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            if (onPlay != null) {
                              onPlay!();
                            } else {
                              controller.playTrackItem(track);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickTile(
                          icon: Icons.playlist_play_rounded,
                          label: 'Next',
                          color: theme.textPrimary,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            controller.playNext(track);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Playing next: "${track.title}"')),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickTile(
                          icon: Icons.queue_music_rounded,
                          label: 'Queue',
                          color: theme.textPrimary,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            controller.addToQueue(track);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Added to queue: "${track.title}"')),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickTile(
                          icon: isDownloaded ? Icons.delete_outline_rounded : Icons.download_rounded,
                          label: isDownloaded ? 'Remove' : 'Save',
                          color: isDownloaded ? Colors.redAccent : theme.accent,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            if (isDownloaded) {
                              dm.deleteDownload(track.id);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Deleted download: "${track.title}"')),
                              );
                            } else {
                              dm.queueDownload(track);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Queued for download: "${track.title}"')),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Grouped Actions Card 1: Playlists & Discovery
                  _MenuGroupCard(
                    theme: theme,
                    children: [
                      if (quickPlId != null && quickPlName != null && quickPlName.isNotEmpty)
                        _MenuRowTile(
                          icon: Icons.bolt_rounded,
                          iconColor: theme.accent,
                          title: 'Quick Add to "$quickPlName"',
                          subtitle: '1-tap pinned playlist',
                          theme: theme,
                          onTap: () async {
                            Navigator.of(context).pop();
                            final existing = await controller.database.getTracksForPlaylist(quickPlId);
                            await controller.database.addTrackToPlaylist(
                              LocalPlaylistTracksCompanion(
                                id: Value('${quickPlId}_${track.id}_${DateTime.now().millisecondsSinceEpoch}'),
                                playlistId: Value(quickPlId),
                                trackId: Value(track.id),
                                trackTitle: Value(track.title),
                                artistName: Value(track.artistName),
                                albumName: Value(track.albumName),
                                durationMs: Value(track.durationMs),
                                coverUrl: Value(track.coverUrl),
                                sourceProviderId: Value(track.sourceProviderId),
                                isLossless: Value(track.isLossless),
                                localPath: Value(track.localPath),
                                sortOrder: Value(existing.length),
                              ),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Added "${track.title}" to $quickPlName')),
                              );
                            }
                          },
                        ),
                      _MenuRowTile(
                        icon: Icons.playlist_add_rounded,
                        iconColor: theme.textPrimary,
                        title: 'Add to Playlist',
                        theme: theme,
                        onTap: () {
                          Navigator.of(context).pop();
                          AddToPlaylistDialog.show(context, controller, track);
                        },
                      ),
                      if (onRemoveFromPlaylist != null)
                        _MenuRowTile(
                          icon: Icons.playlist_remove_rounded,
                          iconColor: Colors.orangeAccent,
                          title: 'Remove from this Playlist',
                          titleColor: Colors.orangeAccent,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            onRemoveFromPlaylist!();
                          },
                        ),
                      if (onStartRadio != null)
                        _MenuRowTile(
                          icon: Icons.radio_rounded,
                          iconColor: theme.accent,
                          title: 'Start Song Radio',
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            onStartRadio!();
                          },
                        ),
                      _MenuRowTile(
                        icon: Icons.cast_rounded,
                        iconColor: theme.textSecondary,
                        title: 'Cast to Sound System',
                        theme: theme,
                        onTap: () {
                          Navigator.of(context).pop();
                          CastControllerSheet.show(context, controller);
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // Grouped Actions Card 2: Info, Share & Social
                  _MenuGroupCard(
                    theme: theme,
                    children: [
                      _MenuRowTile(
                        icon: Icons.info_outline_rounded,
                        iconColor: theme.textSecondary,
                        title: 'Song Info & Audio Details',
                        theme: theme,
                        onTap: () {
                          Navigator.of(context).pop();
                          SongInfoDialog.show(context, controller, track);
                        },
                      ),
                      _MenuRowTile(
                        icon: Icons.share_rounded,
                        iconColor: theme.textSecondary,
                        title: 'Share Track',
                        theme: theme,
                        onTap: () {
                          Navigator.of(context).pop();
                          TrackShareDialog.show(context, track);
                        },
                      ),
                      if (ListenTogetherService().isSessionActive)
                        _MenuRowTile(
                          icon: Icons.group_work_rounded,
                          iconColor: theme.accent,
                          title: 'Suggest in Listen Together',
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            ListenTogetherService().suggestTrack(track);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Suggested "${track.title}" to Listen Together room')),
                            );
                          },
                        ),
                      for (final addon in AddonsRegistryService.instance.enabledHandoffAddons)
                        _MenuRowTile(
                          icon: Icons.open_in_new_rounded,
                          iconColor: theme.accent,
                          title: 'Open in ${addon.name}',
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            AddonsRegistryService.instance.openTrackInAddon(addon, track);
                          },
                        ),
                      if (onRemoveFromHistory != null)
                        _MenuRowTile(
                          icon: Icons.history_toggle_off_rounded,
                          iconColor: Colors.orangeAccent,
                          title: 'Remove from History',
                          titleColor: Colors.orangeAccent,
                          theme: theme,
                          onTap: () {
                            Navigator.of(context).pop();
                            onRemoveFromHistory!();
                          },
                        ),
                      _MenuRowTile(
                        icon: Icons.thumb_down_outlined,
                        iconColor: Colors.redAccent,
                        title: 'Not Interested',
                        titleColor: Colors.redAccent,
                        theme: theme,
                        onTap: () {
                          Navigator.of(context).pop();
                          controller.database.dislikeTrack(track.id, title: track.title);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Marked "${track.title}" as not interested')),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final ArgonThemeData theme;
  final VoidCallback onTap;

  const _QuickTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.surfaceElevated.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.borderLight.withValues(alpha: 0.35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuGroupCard extends StatelessWidget {
  final ArgonThemeData theme;
  final List<Widget> children;

  const _MenuGroupCard({required this.theme, required this.children});

  @override
  Widget build(BuildContext context) {
    final visible = children.where((w) => w is! SizedBox).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.borderLight.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < visible.length; i++) ...[
            visible[i],
            if (i < visible.length - 1)
              Divider(
                height: 1,
                indent: 52,
                endIndent: 14,
                color: theme.borderSubtle.withValues(alpha: 0.45),
              ),
          ],
        ],
      ),
    );
  }
}

class _MenuRowTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Color? titleColor;
  final ArgonThemeData theme;
  final VoidCallback onTap;

  const _MenuRowTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.titleColor,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: iconColor, size: 17),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: titleColor ?? theme.textPrimary,
                      fontSize: 13.8,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(color: theme.textMuted, fontSize: 11.2),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: theme.textMuted.withValues(alpha: 0.5), size: 18),
          ],
        ),
      ),
    );
  }
}
