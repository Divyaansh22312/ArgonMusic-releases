import 'package:flutter/material.dart';
import '../../../core/services/rust_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/sonic_match/audio_feature_extractor.dart';
import '../../../domain/sonic_match/audio_feature_models.dart';
import '../../../domain/sonic_match/sonic_match_engine.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import '../../../src/rust/api/player.dart' as rust_player;
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for exploring "Sonic Match" (songs that sound like this)
class SonicMatchSheet extends StatefulWidget {
  final PlayerController controller;
  final Track initialSeedTrack;

  const SonicMatchSheet({
    super.key,
    required this.controller,
    required this.initialSeedTrack,
  });

  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
    required Track track,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SonicMatchSheet(
        controller: controller,
        initialSeedTrack: track,
      ),
    );
  }

  @override
  State<SonicMatchSheet> createState() => _SonicMatchSheetState();
}

class _SonicMatchSheetState extends State<SonicMatchSheet> {
  late Track _seedTrack;
  final SonicMatchEngine _engine = SonicMatchEngine();
  final AudioFeatureExtractor _extractor = AudioFeatureExtractor.instance;

  SonicMatchFilter _filter = const SonicMatchFilter();
  List<SonicMatchResult> _results = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _seedTrack = widget.initialSeedTrack;
    VisualizerService.instance.addConsumer();
    _computeMatches();
  }

  @override
  void dispose() {
    VisualizerService.instance.removeConsumer();
    super.dispose();
  }

  void _toggleSonicBoom() {
    final settings = AppSettings();
    final next = !settings.sonicBoomEnabled;
    settings.setSonicBoomEnabled(next);
    if (RustService.isRustReady) {
      try {
        if (next) {
          rust_player.setEqGains(gains: const [5.5, 4.0, 1.5, 0.0, 1.5, 3.0, 4.0]);
          rust_player.setSpatialAudio(enabled: true);
        } else {
          rust_player.setEqGains(gains: settings.eqGains);
          rust_player.setSpatialAudio(enabled: settings.spatialAudio);
        }
      } catch (_) {}
    }
    setState(() {});
  }

  void _launchSonicBoomMix() {
    if (_results.isEmpty) return;
    final mixTracks = [_seedTrack, ..._results.take(18).map((r) => r.track)];
    widget.controller.playQueue(
      mixTracks,
      startIndex: 0,
      context: PlaybackContext(
        title: 'Sonic Boom Mix · ${_seedTrack.title}',
        type: PlaybackContextType.radio,
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _computeMatches() async {
    setState(() => _isLoading = true);

    try {
      // Gather candidates from history, library, and candidate pool
      final taste = await widget.controller.getTasteProfile();
      final candidates = await widget.controller.candidatePool.retrieveAndFilter(
        tasteProfile: taste,
        seedTrack: _seedTrack,
        maxCandidates: 60,
      );

      final candidateTracks = candidates.map((c) => c.track).toList();

      final ranked = _engine.rankSimilarTracks(
        seedTrack: _seedTrack,
        candidates: candidateTracks,
        filter: _filter,
        limit: 30,
      );

      if (mounted) {
        setState(() {
          _results = ranked;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _matchCurrentVibe() {
    final current = widget.controller.currentTrack;
    if (current != null && current.id != _seedTrack.id) {
      setState(() {
        _seedTrack = current;
      });
      _computeMatches();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.of(context).size;
    final seedFeatures = _extractor.getOrEstimateFeatures(_seedTrack);

    return Container(
      height: size.height * 0.88,
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.96),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Handle bar
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Top Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: theme.accentGradient,
                    ),
                    child: Icon(Icons.graphic_eq_rounded, size: 20, color: theme.onAccent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sonic Boom & Match',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: theme.textPrimary,
                            fontFamily: ArgonTypography.fontFamily,
                          ),
                        ),
                        Text(
                          'Sub-bass shockwave DSP • Tempo, key & dynamic energy matching',
                          style: TextStyle(fontSize: 11, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  // "Match My Current Vibe" button
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: theme.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    icon: const Icon(Icons.flash_on_rounded, size: 16),
                    label: const Text('Current Vibe', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: _matchCurrentVibe,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: theme.textSecondary,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 16, color: theme.dividerColor),

            // Sonic Boom Mode Interactive Banner + Live Shockwave Meter
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: ValueListenableBuilder(
                valueListenable: VisualizerService.instance.frameNotifier,
                builder: (context, fftFrame, _) {
                  final boomOn = AppSettings().sonicBoomEnabled;
                  final bass = widget.controller.isPlaying ? fftFrame.bassEnergy : 0.0;
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: boomOn
                          ? LinearGradient(
                              colors: [
                                const Color(0xFFFF3366).withValues(alpha: 0.30 + bass * 0.20),
                                theme.accent.withValues(alpha: 0.22),
                              ],
                            )
                          : null,
                      color: boomOn ? null : theme.surfaceElevated.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: boomOn
                            ? const Color(0xFFFF4D6D).withValues(alpha: 0.80)
                            : theme.borderSubtle,
                        width: boomOn ? 1.4 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: boomOn
                                ? const Color(0xFFFF3366)
                                : theme.accent.withValues(alpha: 0.16),
                          ),
                          child: Icon(
                            Icons.bolt_rounded,
                            color: boomOn ? Colors.white : theme.accent,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                boomOn ? 'SONIC BOOM ACTIVE' : 'Sonic Boom Mode',
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                boomOn
                                    ? 'Deep sub-bass punch, crisp clarity & wide spatial stage engaged'
                                    : 'Engage punchy sub-bass shockwave EQ + spatial stage',
                                style: TextStyle(color: theme.textSecondary, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: boomOn ? const Color(0xFFFF3366) : theme.accent,
                            foregroundColor: boomOn ? Colors.white : theme.onAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          ),
                          onPressed: _toggleSonicBoom,
                          child: Text(
                            boomOn ? 'ON' : 'Boost',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                        if (_results.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            tooltip: 'Play Sonic Boom Mix',
                            onPressed: _launchSonicBoomMix,
                            icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),

            // Seed Track Profile Card
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ArgonArtworkImage(
                          url: _seedTrack.coverUrl,
                          width: 48,
                          height: 48,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _seedTrack.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: theme.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                _seedTrack.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: theme.textSecondary, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Feature Pills
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _featurePill('${seedFeatures.tempo.round()} BPM', Icons.speed_rounded, theme),
                        _featurePill('Key: ${seedFeatures.camelotKey}', Icons.music_note_rounded, theme),
                        _featurePill('Energy: ${(seedFeatures.energy * 100).round()}%', Icons.bolt_rounded, theme),
                        _featurePill('Brightness: ${(seedFeatures.brightness * 100).round()}%', Icons.wb_sunny_outlined, theme),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      seedFeatures.sourceNote,
                      style: TextStyle(
                        fontSize: 10,
                        color: seedFeatures.isPcmAnalyzed ? Colors.greenAccent : theme.textSecondary.withValues(alpha: 0.7),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Filter Chips Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    _filterChip(
                      label: 'Tempo: ${_filter.tempoRange}',
                      onTap: () {
                        final options = ['All', 'Slow (<90 BPM)', 'Mid (90-130 BPM)', 'Fast (>130 BPM)'];
                        final next = options[(options.indexOf(_filter.tempoRange) + 1) % options.length];
                        setState(() => _filter = SonicMatchFilter(
                          tempoRange: next,
                          energyLevel: _filter.energyLevel,
                          era: _filter.era,
                        ));
                        _computeMatches();
                      },
                      isActive: _filter.tempoRange != 'All',
                      theme: theme,
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      label: 'Energy: ${_filter.energyLevel}',
                      onTap: () {
                        final options = ['All', 'Calm', 'Moderate', 'High Energy'];
                        final next = options[(options.indexOf(_filter.energyLevel) + 1) % options.length];
                        setState(() => _filter = SonicMatchFilter(
                          tempoRange: _filter.tempoRange,
                          energyLevel: next,
                          era: _filter.era,
                        ));
                        _computeMatches();
                      },
                      isActive: _filter.energyLevel != 'All',
                      theme: theme,
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      label: 'Era: ${_filter.era}',
                      onTap: () {
                        final options = ['All', '80s', '90s', '2000s', '2010s', 'Recent'];
                        final next = options[(options.indexOf(_filter.era) + 1) % options.length];
                        setState(() => _filter = SonicMatchFilter(
                          tempoRange: _filter.tempoRange,
                          energyLevel: _filter.energyLevel,
                          era: next,
                        ));
                        _computeMatches();
                      },
                      isActive: _filter.era != 'All',
                      theme: theme,
                    ),
                  ],
                ),
              ),
            ),

            // Results List
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? Center(
                          child: Text(
                            'No sonic matches found for current filters.',
                            style: TextStyle(color: theme.textSecondary, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                          itemBuilder: (context, index) {
                            final match = _results[index];
                            return _buildMatchTile(match, theme);
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _featurePill(String text, IconData icon, ArgonThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: theme.accent),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(color: theme.textPrimary, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required VoidCallback onTap,
    required bool isActive,
    required ArgonThemeData theme,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? theme.accent.withValues(alpha: 0.2) : theme.surfaceElevated.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isActive ? theme.accent : theme.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: isActive ? theme.accent : theme.textPrimary,
                fontSize: 11,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down_rounded, size: 16, color: isActive ? theme.accent : theme.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildMatchTile(SonicMatchResult match, ArgonThemeData theme) {
    final track = match.track;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ArgonArtworkImage(
            url: track.coverUrl,
            width: 44,
            height: 44,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13),
                ),
                Text(
                  track.artistName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.textSecondary, fontSize: 11),
                ),
                const SizedBox(height: 3),
                // Highlights
                Wrap(
                  spacing: 4,
                  children: match.matchHighlights.map((h) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(h, style: TextStyle(color: theme.textSecondary, fontSize: 9)),
                  )).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Match Percentage Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: match.matchPercentage >= 85
                  ? Colors.green.withValues(alpha: 0.20)
                  : theme.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: match.matchPercentage >= 85
                    ? Colors.greenAccent.withValues(alpha: 0.5)
                    : theme.accent.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              '${match.matchPercentage}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: match.matchPercentage >= 85 ? Colors.greenAccent : theme.accent,
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Action Buttons
          IconButton(
            icon: const Icon(Icons.playlist_add_rounded, size: 20),
            color: theme.textSecondary,
            tooltip: 'Add to queue',
            onPressed: () {
              widget.controller.addToQueue(track);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Added "${track.title}" to queue'), duration: const Duration(seconds: 1)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            color: theme.accent,
            tooltip: 'Play now',
            onPressed: () {
              widget.controller.playTrackItem(track);
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}
