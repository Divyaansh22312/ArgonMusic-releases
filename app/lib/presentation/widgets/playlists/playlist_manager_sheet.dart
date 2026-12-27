import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/playlists/playlist_backup_service.dart';
import '../../controllers/player_controller.dart';

/// Unlimited-Scale Playlist Backup, Restore, Export & Large-Playlist Manager (1,000+ songs!).
class PlaylistBackupManagerSheet extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback? onLibraryUpdated;

  const PlaylistBackupManagerSheet({
    super.key,
    required this.controller,
    this.onLibraryUpdated,
  });

  static Future<void> show(
    BuildContext context,
    PlayerController controller, {
    VoidCallback? onLibraryUpdated,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PlaylistBackupManagerSheet(
        controller: controller,
        onLibraryUpdated: onLibraryUpdated,
      ),
    );
  }

  @override
  State<PlaylistBackupManagerSheet> createState() => _PlaylistBackupManagerSheetState();
}

class _PlaylistBackupManagerSheetState extends State<PlaylistBackupManagerSheet> {
  bool _busy = false;
  PlaylistImportProgress? _progress;
  String? _statusNote;

  Future<void> _runFullBackup() async {
    setState(() {
      _busy = true;
      _statusNote = 'Exporting all playlists & liked songs...';
    });
    try {
      final res = await PlaylistBackupService.instance.exportFullBackup(widget.controller.database);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote =
            'Backed up ${res.playlistCount} playlists & ${res.totalTracks} tracks to:\n${res.filePath}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote = 'Backup failed: $e';
      });
    }
  }

  Future<void> _runFileImport() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'm3u', 'm3u8', 'csv'],
      );
      final path = picked.isNotEmpty ? picked.first.path : null;
      if (path == null || path.isEmpty) return;

      setState(() {
        _busy = true;
        _progress = const PlaylistImportProgress(
          processed: 0,
          total: 1,
          added: 0,
          skippedDuplicates: 0,
          status: 'Reading playlist file...',
        );
      });

      final finalRes = await PlaylistBackupService.instance.importFromFile(
        widget.controller.database,
        filePath: path,
        repository: widget.controller.repository,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      widget.onLibraryUpdated?.call();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote = finalRes.status;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote = 'Import failed: $e';
      });
    }
  }

  Future<void> _deduplicateAllPlaylists() async {
    setState(() {
      _busy = true;
      _statusNote = 'Scanning playlists for duplicates...';
    });
    try {
      final playlists = await widget.controller.database.getAllPlaylists();
      int totalRemoved = 0;
      for (final pl in playlists) {
        totalRemoved += await PlaylistBackupService.instance.deduplicatePlaylist(
          widget.controller.database,
          pl.id,
        );
      }
      widget.onLibraryUpdated?.call();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote = totalRemoved == 0
            ? 'All ${playlists.length} playlists are already clean (0 duplicates).'
            : 'Removed $totalRemoved duplicate tracks across ${playlists.length} playlists!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusNote = 'Deduplication note: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: BoxDecoration(
        color: theme.surfaceElevated,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          Row(
            children: [
              Icon(Icons.backup_rounded, color: theme.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Playlist Backup & 1k+ Manager',
                      style: TextStyle(color: theme.textPrimary, fontSize: 16.5, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Unlimited songs • JSON / M3U8 / CSV • Zero paywalls or caps',
                      style: TextStyle(color: theme.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_busy && _progress != null) ...[
            LinearProgressIndicator(
              value: _progress!.fraction > 0 ? _progress!.fraction : null,
              color: theme.accent,
              backgroundColor: theme.surfaceCard,
            ),
            const SizedBox(height: 8),
            Text(
              _progress!.status,
              style: TextStyle(color: theme.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
          ],
          if (_statusNote != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.accent.withValues(alpha: 0.30)),
              ),
              child: Text(
                _statusNote!,
                style: TextStyle(color: theme.textPrimary, fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 14),
          ],
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _busy ? null : _runFullBackup,
            icon: const Icon(Icons.save_alt_rounded, size: 19),
            label: const Text('Backup All Playlists & Liked Songs (JSON)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _busy ? null : _runFileImport,
            icon: const Icon(Icons.file_upload_rounded, size: 19),
            label: const Text('Import / Restore Playlist (JSON, M3U8, CSV)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _busy ? null : _deduplicateAllPlaylists,
            icon: const Icon(Icons.cleaning_services_rounded, size: 18),
            label: const Text('Clean Duplicate Tracks Across All Playlists'),
          ),
        ],
      ),
    );
  }
}
