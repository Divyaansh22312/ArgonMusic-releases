import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Interactive "Guess The Track" audio clip challenge displayed below Explore:
/// plays a short snippet from the user's liked/history/recommended pool and scores guesses.
class GuessTheTrackWidget extends StatefulWidget {
  final PlayerController controller;

  const GuessTheTrackWidget({super.key, required this.controller});

  @override
  State<GuessTheTrackWidget> createState() => _GuessTheTrackWidgetState();
}

class _GuessTheTrackWidgetState extends State<GuessTheTrackWidget> {
  List<Track> _pool = [];
  List<Track> _options = [];
  Track? _target;
  String? _selectedId;
  bool _loadingPool = false;
  bool _snippetPlaying = false;
  int _score = 0;
  int _streak = 0;
  Timer? _stopSnippetTimer;

  @override
  void initState() {
    super.initState();
    _loadPool();
  }

  Future<void> _loadPool() async {
    setState(() => _loadingPool = true);
    try {
      final liked = await widget.controller.database.getAllLikedTracks();
      final hist = await widget.controller.database.getAllListeningHistory();
      final Map<String, Track> unique = {};
      for (final t in widget.controller.queue) {
        unique[t.id] = t;
      }
      for (final l in liked) {
        unique.putIfAbsent(
          l.trackId,
          () => Track(
            id: l.trackId,
            title: l.title,
            artistName: l.artistName,
            albumName: l.albumName,
            coverUrl: l.coverUrl,
            durationMs: l.durationMs,
            sourceProviderId: l.sourceProviderId,
          ),
        );
      }
      for (final h in hist) {
        unique.putIfAbsent(
          h.trackId,
          () => Track(
            id: h.trackId,
            title: h.title,
            artistName: h.artistName,
            albumName: h.albumName ?? '',
            coverUrl: h.coverUrl,
            durationMs: h.durationMs,
            sourceProviderId: 'youtube',
          ),
        );
      }

      if (unique.length < 4) {
        final searchRes = await widget.controller.repository.unifiedSearch('top hits acoustic studio');
        for (final t in searchRes.tracks) {
          unique.putIfAbsent(t.id, () => t);
        }
      }

      if (!mounted) return;
      _pool = unique.values.toList();
      _prepareRound();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingPool = false);
    }
  }

  void _prepareRound() {
    _stopSnippetTimer?.cancel();
    if (_pool.length < 4) return;
    final shuffled = List<Track>.from(_pool)..shuffle(math.Random());
    _options = shuffled.take(4).toList();
    _target = _options[math.Random().nextInt(4)];
    _selectedId = null;
    _snippetPlaying = false;
    setState(() {});
  }

  Future<void> _playSnippet() async {
    if (_target == null) return;
    _stopSnippetTimer?.cancel();
    setState(() => _snippetPlaying = true);
    final jumpMs = _target!.durationMs > 60000 ? 35000 : 10000;
    await widget.controller.playTrackItem(_target!, initialPositionMs: jumpMs);
    _stopSnippetTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) {
        widget.controller.pause();
        setState(() => _snippetPlaying = false);
      }
    });
  }

  void _pickOption(Track t) {
    if (_selectedId != null || _target == null) return;
    _stopSnippetTimer?.cancel();
    final correct = t.id == _target!.id;
    setState(() {
      _selectedId = t.id;
      _snippetPlaying = false;
      if (correct) {
        _score += 10;
        _streak++;
      } else {
        _streak = 0;
      }
    });
  }

  @override
  void dispose() {
    _stopSnippetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return GlassContainer(
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.quiz_rounded, color: theme.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Guess The Track',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: theme.textPrimary),
                    ),
                    Text(
                      'Hear a 10s mystery snippet & name the song or artist',
                      style: TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Score $_score · Streak $_streak',
                  style: TextStyle(color: theme.accent, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_loadingPool || _options.length < 4)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: _loadingPool
                    ? CircularProgressIndicator(color: theme.accent)
                    : TextButton.icon(
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Load Quiz Tracks'),
                        onPressed: _loadPool,
                      ),
              ),
            )
          else ...[
            Row(
              children: [
                FilledButton.icon(
                  icon: Icon(_snippetPlaying ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded),
                  label: Text(_snippetPlaying ? 'Playing Snippet...' : 'Play 10s Mystery Clip'),
                  onPressed: _playSnippet,
                ),
                const SizedBox(width: 10),
                if (_selectedId != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: const Text('Next Round'),
                    onPressed: _prepareRound,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ..._options.map((opt) {
              final revealed = _selectedId != null;
              final isTarget = opt.id == _target?.id;
              final isPicked = opt.id == _selectedId;
              Color borderCol = theme.borderSubtle;
              if (revealed && isTarget) borderCol = ArgonColors.success;
              if (revealed && isPicked && !isTarget) borderCol = ArgonColors.error;

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderCol, width: revealed ? 1.5 : 0.8),
                ),
                child: ListTile(
                  dense: true,
                  leading: revealed
                      ? ArgonArtworkImage(url: opt.coverUrl, width: 38, height: 38, borderRadius: BorderRadius.circular(6))
                      : CircleAvatar(
                          backgroundColor: theme.accent.withValues(alpha: 0.14),
                          child: Icon(Icons.music_note_rounded, color: theme.accent, size: 18),
                        ),
                  title: Text(opt.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                  subtitle: Text(opt.artistName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  trailing: revealed && isTarget
                      ? const Icon(Icons.check_circle_rounded, color: ArgonColors.success)
                      : (revealed && isPicked && !isTarget
                          ? const Icon(Icons.cancel_rounded, color: ArgonColors.error)
                          : null),
                  onTap: () => _pickOption(opt),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
