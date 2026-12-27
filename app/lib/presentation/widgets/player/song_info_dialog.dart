import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/providers/youtube_music_provider.dart';
import '../../controllers/player_controller.dart';
import 'gemini_track_insights_dialog.dart';

class SongInfoDialog extends StatefulWidget {
  final PlayerController controller;
  final Track track;

  const SongInfoDialog({
    super.key,
    required this.controller,
    required this.track,
  });

  static void show(BuildContext context, PlayerController controller, Track track) {
    showDialog(
      context: context,
      builder: (_) => SongInfoDialog(controller: controller, track: track),
    );
  }

  @override
  State<SongInfoDialog> createState() => _SongInfoDialogState();
}

class _SongInfoDialogState extends State<SongInfoDialog> {
  TrackCredits? _credits;
  bool _loadingCredits = true;

  @override
  void initState() {
    super.initState();
    _loadCredits();
  }

  Future<void> _loadCredits() async {
    try {
      final fetched = await YouTubeMusicProvider().fetchTrackCredits(widget.track);
      if (mounted) {
        setState(() {
          _credits = fetched;
          _loadingCredits = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingCredits = false);
    }
  }

  String _formatDuration(int ms) {
    final dur = Duration(milliseconds: ms);
    final min = dur.inMinutes;
    final sec = dur.inSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = widget.controller.currentTrack?.id == widget.track.id;
    final track = isCurrent ? (widget.controller.currentTrack ?? widget.track) : widget.track;
    final theme = ArgonTheme.of(context);
    final c = _credits;
    final effectiveAlbum = (c != null && c.album.isNotEmpty)
        ? c.album
        : (track.albumName.isNotEmpty ? track.albumName : 'Single');
    final performedBy = (c != null && c.performedBy.isNotEmpty)
        ? c.performedBy
        : track.artistName;

    // Clean musical metadata & credits only (technical stream/codec/device telemetry
    // lives exclusively in Audio Signal Path, never in Track Info).
    final infoItems = <Map<String, String>>[
      {'label': 'Title', 'value': track.title},
      {'label': 'Artist', 'value': performedBy},
      {'label': 'Album', 'value': effectiveAlbum},
      if (c != null && c.releaseDate.isNotEmpty)
        {'label': 'Release Date', 'value': c.releaseDate},
      if (c != null && c.producedBy.isNotEmpty)
        {'label': 'Produced by', 'value': c.producedBy},
      if (c != null && c.writtenBy.isNotEmpty)
        {'label': 'Written by', 'value': c.writtenBy},
      if (c != null && c.label.isNotEmpty)
        {'label': 'Label', 'value': c.label},
      {'label': 'Duration', 'value': _formatDuration(track.durationMs)},
    ];

    return AlertDialog(
      backgroundColor: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: ArgonRadii.radiusLg,
        side: BorderSide(color: theme.borderSubtle),
      ),
      title: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: theme.accent, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "Track Info",
              style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
          if (_loadingCredits)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
            ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: infoItems.map((item) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 124,
                      child: Text(
                        item['label']!,
                        style: TextStyle(color: theme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Expanded(
                      child: SelectableText(
                        item['value']!,
                        style: TextStyle(color: theme.textPrimary, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.accent,
            side: BorderSide(color: theme.accent),
          ),
          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
          label: const Text("AI Track Insights"),
          onPressed: () {
            Navigator.of(context).pop();
            showGeminiTrackInsightsDialog(context, track: track, controller: widget.controller);
          },
        ),
        TextButton(
          onPressed: () {
            final buffer = StringBuffer('Track Info: ${track.title} - ${track.artistName}\n');
            for (final item in infoItems) {
              buffer.writeln('${item['label']}: ${item['value']}');
            }
            Clipboard.setData(ClipboardData(text: buffer.toString()));
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text("Track information copied to clipboard")),
            );
          },
          child: Text("Copy Info", style: TextStyle(color: theme.accent)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.surfaceElevated,
            foregroundColor: theme.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text("Close"),
        ),
      ],
    );
  }
}
