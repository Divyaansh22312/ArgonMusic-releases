import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/models/music_models.dart';

/// Hierarchical tree node preserving nested folder/directory paths for playlists
/// (e.g. `Work/Deep Focus/Lo-Fi` or local directory hierarchies).
class PlaylistTreeNode {
  final String name;
  final String fullPath;
  final Map<String, PlaylistTreeNode> children = {};
  final List<Playlist> playlists = [];

  PlaylistTreeNode({required this.name, required this.fullPath});

  int get totalPlaylistCount {
    int count = playlists.length;
    for (final c in children.values) {
      count += c.totalPlaylistCount;
    }
    return count;
  }

  /// Builds a nested directory tree from flat playlists whose titles or descriptions
  /// contain `/` or `\` folder paths (e.g. `Moods/Late Night/Synthwave`).
  static PlaylistTreeNode buildTree(List<Playlist> allPlaylists) {
    final root = PlaylistTreeNode(name: 'All Playlists', fullPath: '');
    for (final pl in allPlaylists) {
      final normalized = pl.title.replaceAll('\\', '/').trim();
      final parts = normalized.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      if (parts.length <= 1) {
        root.playlists.add(pl);
        continue;
      }
      var cursor = root;
      final pathAcc = <String>[];
      for (int i = 0; i < parts.length - 1; i++) {
        final seg = parts[i];
        pathAcc.add(seg);
        final key = seg.toLowerCase();
        cursor = cursor.children.putIfAbsent(
          key,
          () => PlaylistTreeNode(name: seg, fullPath: pathAcc.join('/')),
        );
      }
      cursor.playlists.add(pl);
    }
    return root;
  }
}

/// Interactive collapsible Folder Tree View for playlists & directory-structured collections.
class PlaylistFolderTreeView extends StatefulWidget {
  final List<Playlist> playlists;
  final ValueChanged<Playlist> onOpenPlaylist;
  final VoidCallback? onCreateInFolder;

  const PlaylistFolderTreeView({
    super.key,
    required this.playlists,
    required this.onOpenPlaylist,
    this.onCreateInFolder,
  });

  @override
  State<PlaylistFolderTreeView> createState() => _PlaylistFolderTreeViewState();
}

class _PlaylistFolderTreeViewState extends State<PlaylistFolderTreeView> {
  final Set<String> _expandedPaths = <String>{};

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final root = PlaylistTreeNode.buildTree(widget.playlists);

    if (widget.playlists.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(
            'Tip: Name playlists like "Moods/Chill/Late Night" to organize into nested folders.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Folder Tree View · Use "/" in playlist names (e.g. Chill/Night) to nest folders',
            style: TextStyle(fontSize: 11.5, color: theme.textMuted),
          ),
        ),
        ..._buildNodeWidgets(root, depth: 0, theme: theme),
      ],
    );
  }

  List<Widget> _buildNodeWidgets(
    PlaylistTreeNode node, {
    required int depth,
    required ArgonThemeData theme,
  }) {
    final widgets = <Widget>[];
    final sortedFolders = node.children.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    for (final folder in sortedFolders) {
      final isExpanded = _expandedPaths.contains(folder.fullPath);
      widgets.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 18.0, bottom: 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedPaths.remove(folder.fullPath);
                } else {
                  _expandedPaths.add(folder.fullPath);
                }
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.surfaceCard.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Row(
                children: [
                  Icon(
                    isExpanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                    color: theme.textSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    isExpanded ? Icons.folder_open_rounded : Icons.folder_rounded,
                    color: theme.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${folder.totalPlaylistCount}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (isExpanded) {
        widgets.addAll(_buildNodeWidgets(folder, depth: depth + 1, theme: theme));
      }
    }

    for (final pl in node.playlists) {
      final leafName = pl.title.replaceAll('\\', '/').split('/').last.trim();
      widgets.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 18.0 + (depth > 0 ? 12.0 : 0.0), bottom: 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.onOpenPlaylist(pl),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.surfaceCard.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Row(
                children: [
                  Icon(Icons.queue_music_rounded, color: theme.textSecondary, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          leafName.isNotEmpty ? leafName : pl.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: theme.textPrimary,
                          ),
                        ),
                        Text(
                          '${(pl.tracks ?? const []).length} track${(pl.tracks ?? const []).length == 1 ? '' : 's'}',
                          style: TextStyle(fontSize: 11.5, color: theme.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: theme.textMuted, size: 18),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return widgets;
  }
}
