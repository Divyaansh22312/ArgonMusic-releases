import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../../domain/recommendations/personalized_mix_service.dart';
import '../../domain/recommendations/recommendation_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/ai_assistant/ai_assistant_sheet.dart';
import '../widgets/radio_builder_sheet.dart';
import '../widgets/recommendations/taste_profile_modal.dart';
import '../widgets/recommendations/why_this_song_dialog.dart';
import 'detail_screen.dart';
import 'music_dna_screen.dart';

/// AI Mixes screen - dedicated section for AI-powered music discovery
/// Features:
/// 1. Prompt bar with suggestion chips and controls
/// 2. Generated mix result with cover collage, explanation, actions
/// 3. Saved and recent mixes
/// 4. Daily mixes, time-of-day mixes, sleep wind-down mix
/// 5. Taste Profile entry and "Why this song?" explanations
class AIMixesScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const AIMixesScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<AIMixesScreen> createState() => _AIMixesScreenState();
}

class _AIMixesScreenState extends State<AIMixesScreen> {
  final TextEditingController _promptController = TextEditingController();

  // State for generated mix
  RecommendationShelf? _generatedMix;
  bool _isGenerating = false;
  String? _errorMessage;

  // Controls
  bool _instrumentalOnly = false;
  String _energyLevel = 'All';
  String _era = 'All';
  int _mixLength = 20;

  // Saved mixes (in-memory for now, could persist to DB)
  final List<RecommendationShelf> _savedMixes = [];
  final List<RecommendationShelf> _recentMixes = [];

  // Daily / Time-of-day mixes
  RecommendationShelf? _dailyMix;
  RecommendationShelf? _dailyReplayMix;
  RecommendationShelf? _timeOfDayMix;
  RecommendationShelf? _sleepWindDownMix;
  RecommendationShelf? _becauseYouListenedMix;
  String _becauseYouListenedArtist = '';

  @override
  void initState() {
    super.initState();
    _loadContextualMixes();
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  void _openShelfAsPlaylist(
    RecommendationShelf shelf, {
    String? mixVibe,
    String? description,
  }) {
    final playlist = shelf.toPlaylist(
      description: description ?? shelf.subtitle,
      mixVibe: mixVibe ?? 'daily',
    );
    if (widget.onOpenDetail != null) {
      widget.onOpenDetail!(playlist);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailScreen(
            item: playlist,
            onBack: () => Navigator.of(context).pop(),
            controller: widget.controller,
          ),
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Contextual mix generators (distinct pools + cross-mix deduplication)
  // ---------------------------------------------------------------------------

  Future<void> _loadContextualMixes() async {
    try {
      final taste = await widget.controller.getTasteProfile();
      final history = await widget.controller.database.getRecentListeningEvents(limit: 40);
      final likedRows = await widget.controller.database.getAllLikedTracks();
      final likedTracks = likedRows
          .take(10)
          .map((t) => Track(
                id: t.trackId,
                title: t.title,
                artistName: t.artistName,
                albumName: t.albumName,
                durationMs: t.durationMs,
                coverUrl: t.coverUrl,
                sourceProviderId: t.sourceProviderId,
                isLossless: t.isLossless,
                localPath: t.localPath,
              ))
          .toList();

      String? topArtist;
      if (taste.topArtists.isNotEmpty) {
        topArtist = taste.topArtists.entries.reduce((a, b) => a.value > b.value ? a : b).key;
      }

      final usedKeys = <String>{};

      const dailySpec = PersonalizedMixSpec(
        id: 'contextual_daily_mix',
        title: 'Daily Mix',
        subtitle: 'Your personalized daily mix',
        description: 'Built from your top artists, liked songs & favorite genres',
        vibe: 'daily',
        seedQueries: ['top hits mix', 'indie pop favorites'],
        targetCount: 20,
      );
      final todSpec = PersonalizedMixService.timeOfDaySpec(DateTime.now().hour);
      final sleepSpec = PersonalizedMixService.sleepWindDownSpec();
      final artistSpec = (topArtist != null && topArtist.isNotEmpty)
          ? PersonalizedMixService.becauseYouListenedSpec(topArtist)
          : null;

      final daily = await widget.controller.personalizedMixService.generateMix(
        spec: dailySpec,
        tasteProfile: taste,
        recentHistory: history,
        likedTracks: likedTracks,
        excludeTrackKeys: usedKeys,
      );
      if (mounted) setState(() => _dailyMix = daily);

      final mostPlayed = await widget.controller.database.getMostPlayedTracks(limit: 22);
      final replay = await widget.controller.personalizedMixService.generateDailyReplayMix(
        mostPlayedEvents: mostPlayed,
        tasteProfile: taste,
        likedTracks: likedTracks,
      );
      if (mounted) setState(() => _dailyReplayMix = replay);

      final tod = await widget.controller.personalizedMixService.generateMix(
        spec: todSpec,
        tasteProfile: taste,
        recentHistory: history,
        likedTracks: likedTracks,
        excludeTrackKeys: usedKeys,
      );
      if (mounted) setState(() => _timeOfDayMix = tod);

      final sleep = await widget.controller.personalizedMixService.generateMix(
        spec: sleepSpec,
        tasteProfile: taste,
        recentHistory: history,
        likedTracks: likedTracks,
        excludeTrackKeys: usedKeys,
      );
      if (mounted) setState(() => _sleepWindDownMix = sleep);

      if (artistSpec != null && topArtist != null) {
        final artistMix = await widget.controller.personalizedMixService.generateMix(
          spec: artistSpec,
          tasteProfile: taste,
          recentHistory: history,
          likedTracks: likedTracks,
          excludeTrackKeys: usedKeys,
        );
        if (mounted) {
          setState(() {
            _becauseYouListenedArtist = topArtist!;
            _becauseYouListenedMix = artistMix;
          });
        }
      }
    } catch (_) {
      // Safe no-op when offline/uninitialized
    }
  }

  // ---------------------------------------------------------------------------
  // Prompt mix generation
  // ---------------------------------------------------------------------------

  Future<void> _generatePromptMix() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty) return;

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
    });

    try {
      final tasteProfile = await widget.controller.getTasteProfile();
      final candidates = await widget.controller.candidatePool.retrieveAndFilter(
        tasteProfile: tasteProfile,
        seedTrack: null,
        maxCandidates: 100,
      );

      // Filter by instrumental only heuristic
      var filtered = candidates.where((c) {
        if (_instrumentalOnly) {
          final title = c.track.title.toLowerCase();
          if (title.contains('vocal') || title.contains('feat') || title.contains('lyric')) {
            return false;
          }
        }
        return true;
      }).toList();

      if (filtered.isEmpty) filtered = candidates;

      // Use prompt mix generator for semantic parsing with active controls
      final mix = await widget.controller.promptMixGenerator.generateMixForPrompt(
        prompt: _promptController.text,
        tasteProfile: tasteProfile,
        limit: _mixLength,
        instrumentalOnly: _instrumentalOnly,
        energyLevel: _energyLevel,
        era: _era,
      );

      if (mix.candidates.isEmpty) {
        // Fallback to ranked candidates
        final ranked = widget.controller.ranker.rankCandidates(
          candidates: candidates,
          tasteProfile: await widget.controller.getTasteProfile(),
          preferLossless: false,
        );
        final diversified = widget.controller.diversifier.diversify(
          rankedCandidates: ranked,
          targetCount: _mixLength,
        );
        final newMix = RecommendationShelf(
          id: mix.id,
          title: mix.title,
          subtitle: mix.subtitle,
          iconCode: mix.iconCode,
          candidates: diversified.map((c) => c.candidate).toList(),
        );

        if (mounted) {
          setState(() {
            _generatedMix = newMix;
            _recentMixes.insert(0, newMix);
            if (_recentMixes.length > 10) _recentMixes.removeLast();
            _isGenerating = false;
          });
        }
        return;
      }

      if (mounted) {
        setState(() {
          _generatedMix = mix;
          _recentMixes.insert(0, mix);
          if (_recentMixes.length > 10) _recentMixes.removeLast();
          _isGenerating = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to generate mix: $e';
          _isGenerating = false;
        });
      }
    }
  }

  void _saveGeneratedMix() {
    if (_generatedMix != null) {
      setState(() {
        _savedMixes.insert(0, _generatedMix!);
        if (_savedMixes.length > 20) _savedMixes.removeLast();
      });
    }
  }

  void _regenerateMix() => _generatePromptMix();

  void _tweakMix(String tweak) {
    final currentPrompt = _promptController.text;
    _promptController.text = '$currentPrompt $tweak';
    _generatePromptMix();
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Scaffold(
      backgroundColor: theme.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.of(context).size.width;
          final isMobile = availWidth < 640;
          final stackHeader = availWidth < 780;
          final hPad = isMobile ? 16.0 : 32.0;

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // ---- Header ----
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 16),
                  child: Builder(
                    builder: (context) {
                      final titleBlock = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mixes',
                            style: TextStyle(
                              fontSize: isMobile ? 28 : 36,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              color: theme.textPrimary,
                              fontFamily: ArgonTypography.fontFamily,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Describe your vibe and let AI craft the perfect mix',
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.textSecondary,
                              fontFamily: ArgonTypography.fontFamily,
                            ),
                          ),
                        ],
                      );
                      final actionChips = Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            avatar: Icon(Icons.smart_toy_rounded, size: 16, color: theme.playButtonForeground),
                            label: Text(
                              'Assistant',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.playButtonForeground),
                            ),
                            backgroundColor: theme.accent,
                            onPressed: () => AiAssistantSheet.show(context, controller: widget.controller),
                          ),
                          ActionChip(
                            avatar: Icon(Icons.radio_rounded, size: 16, color: theme.accent),
                            label: Text('Radio Builder', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.textPrimary)),
                            backgroundColor: theme.surfaceCard,
                            side: BorderSide(color: theme.borderSubtle),
                            onPressed: () => RadioBuilderSheet.show(
                              context,
                              controller: widget.controller,
                              onStationBuilt: (station) {
                                if (mounted) {
                                  setState(() {
                                    _generatedMix = station;
                                    _savedMixes.insert(0, station);
                                  });
                                }
                              },
                            ),
                          ),
                          ActionChip(
                            avatar: Icon(Icons.fingerprint_rounded, size: 16, color: theme.accent),
                            label: Text('Music DNA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.textPrimary)),
                            backgroundColor: theme.surfaceCard,
                            side: BorderSide(color: theme.borderSubtle),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => MusicDnaScreen(controller: widget.controller)),
                            ),
                          ),
                        ],
                      );

                      if (stackHeader) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleBlock,
                            const SizedBox(height: 14),
                            actionChips,
                          ],
                        );
                      }

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: titleBlock),
                          const SizedBox(width: 16),
                          actionChips,
                        ],
                      );
                    },
                  ),
                ),
              ),

          // ---- 1. Prompt Bar ----
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: _buildPromptBar(theme),
            ),
          ),

          // ---- Suggestion Chips ----
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildSuggestionChip('Chill evening', theme),
                  _buildSuggestionChip('Workout energy', theme),
                  _buildSuggestionChip('Focus & study', theme),
                  _buildSuggestionChip('Road trip', theme),
                  _buildSuggestionChip('Rainy day', theme),
                  _buildSuggestionChip('Late night coding', theme),
                  _buildSuggestionChip('90s nostalgia', theme),
                ],
              ),
            ),
          ),

          // ---- Controls Row ----
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // Instrumental Only
                  FilterChip(
                    label: const Text('Instrumental Only'),
                    selected: _instrumentalOnly,
                    onSelected: (v) => setState(() => _instrumentalOnly = v),
                    selectedColor: theme.accent.withValues(alpha: 0.2),
                    checkmarkColor: theme.accent,
                    labelStyle: TextStyle(color: theme.textPrimary, fontSize: 12),
                    side: BorderSide(color: theme.borderSubtle),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  // Energy Level
                  _buildDropdown<String>(
                    value: _energyLevel,
                    items: ['All', 'Low', 'Medium', 'High'],
                    label: 'Energy',
                    theme: theme,
                    onChanged: (v) => setState(() => _energyLevel = v!),
                  ),
                  // Era
                  _buildDropdown<String>(
                    value: _era,
                    items: ['All', '80s', '90s', '2000s', '2010s', 'Recent'],
                    label: 'Era',
                    theme: theme,
                    onChanged: (v) => setState(() => _era = v!),
                  ),
                  // Mix Length
                  _buildDropdown<int>(
                    value: _mixLength,
                    items: [10, 15, 20, 25, 30, 40, 50],
                    label: 'Length',
                    theme: theme,
                    onChanged: (v) => setState(() => _mixLength = v!),
                    format: (v) => '$v tracks',
                  ),
                ],
              ),
            ),
          ),

          // ---- Error Message ----
          if (_errorMessage != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: Colors.red, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.red, size: 18),
                        onPressed: () => setState(() => _errorMessage = null),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // ---- 2. Generated Mix Result ----
          if (_generatedMix != null || _isGenerating)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 16),
                child: _buildGeneratedMixCard(theme, isMobile),
              ),
            ),

          // ---- Personalized Mix Playlists Row (Spotify-style) ----
          if ([
            _dailyReplayMix,
            _dailyMix,
            _timeOfDayMix,
            _sleepWindDownMix,
            _becauseYouListenedMix,
          ].any((m) => m != null && m.candidates.isNotEmpty))
            _buildMixListSliver(
              'Made For You Playlists',
              [
                if (_dailyReplayMix != null && _dailyReplayMix!.candidates.isNotEmpty) _dailyReplayMix!,
                if (_dailyMix != null && _dailyMix!.candidates.isNotEmpty) _dailyMix!,
                if (_timeOfDayMix != null && _timeOfDayMix!.candidates.isNotEmpty) _timeOfDayMix!,
                if (_sleepWindDownMix != null && _sleepWindDownMix!.candidates.isNotEmpty)
                  _sleepWindDownMix!,
                if (_becauseYouListenedMix != null && _becauseYouListenedMix!.candidates.isNotEmpty)
                  _becauseYouListenedMix!,
              ],
              theme,
              isMobile,
              hPad,
            ),

          // ---- Daily Replay Mix ----
          if (_dailyReplayMix != null && _dailyReplayMix!.candidates.isNotEmpty)
            _buildShelfSliver('Daily Replay Mix', _dailyReplayMix!, theme, isMobile, hPad),

          // ---- 4. Daily Mix ----
          if (_dailyMix != null && _dailyMix!.candidates.isNotEmpty)
            _buildShelfSliver('Daily Mix', _dailyMix!, theme, isMobile, hPad),

          // ---- Time-of-Day Mix ----
          if (_timeOfDayMix != null && _timeOfDayMix!.candidates.isNotEmpty)
            _buildShelfSliver('Time of Day', _timeOfDayMix!, theme, isMobile, hPad),

          // ---- Sleep Wind-Down Mix ----
          if (_sleepWindDownMix != null && _sleepWindDownMix!.candidates.isNotEmpty)
            _buildShelfSliver('Sleep Wind-Down', _sleepWindDownMix!, theme, isMobile, hPad),

          // ---- Because you listened to X ----
          if (_becauseYouListenedMix != null && _becauseYouListenedMix!.candidates.isNotEmpty)
            _buildShelfSliver(
              'Because you listened to $_becauseYouListenedArtist',
              _becauseYouListenedMix!,
              theme,
              isMobile,
              hPad,
            ),

          // ---- 3. Saved Mixes ----
          if (_savedMixes.isNotEmpty) _buildMixListSliver('Saved Mixes', _savedMixes, theme, isMobile, hPad),

          // ---- Recent Mixes ----
          if (_recentMixes.isNotEmpty) _buildMixListSliver('Recent Mixes', _recentMixes, theme, isMobile, hPad),

          // ---- 5. Taste Profile Entry ----
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 32),
              child: _buildTasteProfileCard(theme),
            ),
          ),
        ],
      );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Widget builders
  // ---------------------------------------------------------------------------

  Widget _buildPromptBar(ArgonThemeData theme) {
    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: theme.accentGradient,
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: theme.isLight ? Colors.white : Colors.black,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Describe your vibe',
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    fontFamily: ArgonTypography.fontFamily,
                  ),
                ),
              ),
              if (_isGenerating)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: theme.isLight
                        ? Colors.black.withValues(alpha: 0.04)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: TextField(
                    controller: _promptController,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: "e.g. 'chill lo-fi no vocals for studying'...",
                      hintStyle: TextStyle(color: theme.textSecondary, fontSize: 13),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _generatePromptMix(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.isLight ? Colors.white : Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                ),
                onPressed: _isGenerating ? null : _generatePromptMix,
                child: const Text('Create', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSuggestionChip(String label, ArgonThemeData theme) {
    return ActionChip(
      label: Text(label, style: TextStyle(fontSize: 11, color: theme.textPrimary)),
      backgroundColor: theme.surfaceCard,
      side: BorderSide(color: theme.borderSubtle),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      onPressed: _isGenerating
          ? null
          : () {
              _promptController.text = label;
              _generatePromptMix();
            },
    );
  }

  Widget _buildDropdown<T>({
    required T value,
    required List<T> items,
    required String label,
    required ArgonThemeData theme,
    required ValueChanged<T?> onChanged,
    String Function(T)? format,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: TextStyle(fontSize: 12, color: theme.textSecondary)),
        DropdownButton<T>(
          value: value,
          items: items
              .map((v) => DropdownMenuItem(
                    value: v,
                    child: Text(
                      format != null ? format(v) : v.toString(),
                      style: TextStyle(fontSize: 12, color: theme.textPrimary),
                    ),
                  ))
              .toList(),
          onChanged: onChanged,
          dropdownColor: theme.surfaceCard,
          underline: const SizedBox(),
          icon: Icon(Icons.arrow_drop_down, color: theme.textSecondary, size: 18),
          isDense: true,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Generated Mix Card
  // ---------------------------------------------------------------------------

  Widget _buildGeneratedMixCard(ArgonThemeData theme, bool isMobile) {
    if (_isGenerating) {
      return GlassContainer(
        useBackdropFilter: false,
        padding: const EdgeInsets.all(24),
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Generating your mix...', style: TextStyle(fontSize: 14, color: theme.textSecondary)),
          ],
        ),
      );
    }

    if (_generatedMix == null) return const SizedBox.shrink();

    final mix = _generatedMix!;
    final tracks = mix.candidates.map((c) => c.track).toList();

    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cover Collage (2x2 GridView)
          if (tracks.isNotEmpty)
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: _buildCoverCollage(tracks.take(4).toList()),
              ),
            ),
          const SizedBox(height: 16),

          // Title
          Text(
            mix.title,
            style: TextStyle(
              fontSize: isMobile ? 20 : 24,
              fontWeight: FontWeight.w800,
              color: theme.textPrimary,
              fontFamily: ArgonTypography.fontFamily,
            ),
          ),
          const SizedBox(height: 4),

          // Subtitle / Explanation
          Text(
            mix.subtitle,
            style: TextStyle(fontSize: 13, color: theme.textSecondary),
          ),
          const SizedBox(height: 8),

          // Explanation bubble
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb_outline_rounded, color: theme.accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Generated from your prompt: "${_promptController.text}"',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Track Count & Duration
          Row(
            children: [
              Icon(Icons.queue_music_rounded, size: 16, color: theme.textMuted),
              const SizedBox(width: 4),
              Text(
                '${mix.candidates.length} tracks • ${_formatTotalDuration(tracks)}',
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Action buttons: Play, Shuffle, Save, Regenerate
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  if (tracks.isNotEmpty) {
                    widget.controller.playQueue(tracks, startIndex: 0);
                  }
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play', style: TextStyle(fontWeight: FontWeight.w800)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.isLight ? Colors.white : Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  if (tracks.isNotEmpty) {
                    final shuffled = List<Track>.from(tracks)..shuffle();
                    widget.controller.playQueue(shuffled, startIndex: 0);
                  }
                },
                icon: const Icon(Icons.shuffle_rounded, size: 16),
                label: const Text('Shuffle'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _saveGeneratedMix,
                icon: const Icon(Icons.bookmark_add_rounded, size: 16),
                label: const Text('Save Mix'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _regenerateMix,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Regenerate'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _openShelfAsPlaylist(mix, mixVibe: 'prompt'),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open Playlist'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.accent,
                  side: BorderSide(color: theme.accent.withValues(alpha: 0.5)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
            ],
          ),

          // Quick Tweaks
          const SizedBox(height: 16),
          Text(
            'Quick tweaks:',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildTweakChip('More upbeat', theme),
              _buildTweakChip('No vocals', theme),
              _buildTweakChip('More acoustic', theme),
              _buildTweakChip('Longer', theme),
              _buildTweakChip('Focus only', theme),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTweakChip(String label, ArgonThemeData theme) {
    return ActionChip(
      label: Text(label, style: TextStyle(fontSize: 11, color: theme.textPrimary)),
      backgroundColor: theme.surfaceCard,
      side: BorderSide(color: theme.borderSubtle),
      onPressed: () => _tweakMix(label),
    );
  }

  // ---------------------------------------------------------------------------
  // Cover Collage – 2×2 GridView
  // ---------------------------------------------------------------------------

  Widget _buildCoverCollage(List<Track> tracks) {
    final theme = ArgonTheme.of(context);
    if (tracks.isEmpty) {
      return Container(
        color: theme.surfaceCard,
        child: Icon(Icons.queue_music_rounded, color: theme.textMuted, size: 48),
      );
    }

    if (tracks.length == 1) {
      return ArgonArtworkImage(
        url: tracks.first.coverUrl,
        width: double.infinity,
        height: double.infinity,
        targetResolution: 1200,
        borderRadius: BorderRadius.zero,
        fallbackIcon: Icons.album_rounded,
      );
    }

    // Pad to 4 entries by repeating
    final padded = List<Track>.generate(
      4,
      (i) => tracks[i % tracks.length],
    );

    return GridView.count(
      crossAxisCount: 2,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 0,
      crossAxisSpacing: 0,
      children: padded.map((track) {
        return ArgonArtworkImage(
          url: track.coverUrl,
          width: double.infinity,
          height: double.infinity,
          targetResolution: 600,
          borderRadius: BorderRadius.zero,
          fallbackIcon: Icons.album_rounded,
        );
      }).toList(),
    );
  }

  // ---------------------------------------------------------------------------
  // Shelf / Mix list slivers
  // ---------------------------------------------------------------------------

  Widget _buildShelfSliver(
    String title,
    RecommendationShelf shelf,
    ArgonThemeData theme,
    bool isMobile,
    double hPad,
  ) {
    if (shelf.candidates.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _openShelfAsPlaylist(shelf),
                    borderRadius: BorderRadius.circular(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: isMobile ? 18 : 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: theme.textPrimary,
                            fontFamily: ArgonTypography.fontFamily,
                          ),
                        ),
                        Text(
                          shelf.subtitle,
                          style: TextStyle(fontSize: 12, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _openShelfAsPlaylist(shelf),
                  child: Text('Open Playlist', style: TextStyle(color: theme.textSecondary, fontWeight: FontWeight.w600)),
                ),
                TextButton(
                  onPressed: () {
                    if (shelf.candidates.isNotEmpty) {
                      widget.controller.playQueue(
                        shelf.candidates.map((c) => c.track).toList(),
                        startIndex: 0,
                        context: PlaybackContext(title: shelf.title, type: PlaybackContextType.playlist),
                      );
                    }
                  },
                  child: Text('Play All', style: TextStyle(color: theme.accent, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 260,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: shelf.candidates.length.clamp(0, 10),
                separatorBuilder: (context, index) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final candidate = shelf.candidates[index];
                  final track = candidate.track;
                  final isCurrentTrack = widget.controller.currentTrack?.id == track.id;
                  return _buildTrackCard(track, isCurrentTrack, theme, isMobile);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMixListSliver(
    String title,
    List<RecommendationShelf> mixes,
    ArgonThemeData theme,
    bool isMobile,
    double hPad,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: isMobile ? 18 : 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: theme.textPrimary,
                fontFamily: ArgonTypography.fontFamily,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 260,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: mixes.length.clamp(0, 10),
                separatorBuilder: (context, index) => const SizedBox(width: 14),
                itemBuilder: (context, index) => _buildMixCard(mixes[index], theme, isMobile),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Track card
  // ---------------------------------------------------------------------------

  Widget _buildTrackCard(Track track, bool isCurrentTrack, ArgonThemeData theme, bool isMobile) {
    return InkWell(
      onTap: () => widget.controller.playTrackItem(track),
      onLongPress: () => showWhyThisSongDialog(
        context: context,
        track: track,
        controller: widget.controller,
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: isMobile ? 150 : 180,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cover Art
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  child: ArgonArtworkImage(
                    url: track.coverUrl,
                    width: isMobile ? 150 : 180,
                    height: isMobile ? 150 : 180,
                    targetResolution: 600,
                    borderRadius: BorderRadius.zero,
                    fallbackIcon: Icons.album_rounded,
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => showWhyThisSongDialog(
                        context: context,
                        track: track,
                        controller: widget.controller,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                      ),
                    ),
                  ),
                ),
                if (isCurrentTrack)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: theme.accent.withValues(alpha: 0.2),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                      ),
                      child: Center(
                        child: EqualizerBars(
                          isPlaying: widget.controller.isPlaying,
                          color: theme.accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Title
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                track.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isMobile ? 12 : 13,
                  fontWeight: FontWeight.w600,
                  color: theme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 2),
            // Artist
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                track.artistName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: theme.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mix card (for saved / recent mixes)
  // ---------------------------------------------------------------------------

  Widget _buildMixCard(RecommendationShelf mix, ArgonThemeData theme, bool isMobile) {
    return InkWell(
      onTap: () => _openShelfAsPlaylist(mix),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: isMobile ? 150 : 180,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cover Collage with quick Play button overlay (tap card = open playlist)
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                    child: _buildCoverCollage(mix.candidates.map((c) => c.track).take(4).toList()),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Material(
                      color: theme.accent,
                      shape: const CircleBorder(),
                      elevation: 4,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          if (mix.candidates.isNotEmpty) {
                            widget.controller.playQueue(
                              mix.candidates.map((c) => c.track).toList(),
                              startIndex: 0,
                              context: PlaybackContext(
                                title: mix.title,
                                type: PlaybackContextType.playlist,
                              ),
                            );
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: theme.isLight ? Colors.white : Colors.black,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mix.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isMobile ? 12 : 13,
                      fontWeight: FontWeight.w600,
                      color: theme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    mix.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: theme.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${mix.candidates.length} tracks',
                    style: TextStyle(fontSize: 10, color: theme.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Taste Profile card
  // ---------------------------------------------------------------------------

  Widget _buildTasteProfileCard(ArgonThemeData theme) {
    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.psychology_rounded, color: theme.accent, size: 22),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Your Taste Profile',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                    fontFamily: ArgonTypography.fontFamily,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'View, edit, export, or reset your listening preferences',
            style: TextStyle(fontSize: 13, color: theme.textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            'Use "Why this song?" on any track in a mix to understand why it was recommended.',
            style: TextStyle(fontSize: 12, color: theme.textMuted, fontStyle: FontStyle.italic),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () => _showTasteProfile(context),
                icon: const Icon(Icons.visibility_rounded, size: 18),
                label: const Text('View'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.isLight ? Colors.white : Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _showTasteProfile(context),
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('Edit'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Taste profile exported')),
                  );
                },
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Taste profile reset')),
                  );
                },
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Reset'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showTasteProfile(BuildContext context) {
    showTasteProfileModal(context: context, controller: widget.controller);
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  String _formatTotalDuration(List<Track> tracks) {
    final totalMs = tracks.fold<int>(0, (sum, t) => sum + t.durationMs);
    final totalSec = totalMs ~/ 1000;
    final totalMin = totalSec ~/ 60;
    final hours = totalMin ~/ 60;
    final mins = totalMin % 60;

    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }
}
