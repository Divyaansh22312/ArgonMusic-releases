import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/settings_screen.dart';

/// Opens the Gemini Track Insights dialog for the given track
void showGeminiTrackInsightsDialog(
  BuildContext context, {
  required Track track,
  required PlayerController controller,
  String? lyrics,
}) {
  showDialog(
    context: context,
    builder: (ctx) => _GeminiTrackInsightsDialog(
      track: track,
      controller: controller,
      lyrics: lyrics,
    ),
  );
}

class _GeminiTrackInsightsDialog extends StatefulWidget {
  final Track track;
  final PlayerController controller;
  final String? lyrics;

  const _GeminiTrackInsightsDialog({
    required this.track,
    required this.controller,
    this.lyrics,
  });

  @override
  State<_GeminiTrackInsightsDialog> createState() => _GeminiTrackInsightsDialogState();
}

class _GeminiTrackInsightsDialogState extends State<_GeminiTrackInsightsDialog>
    with SingleTickerProviderStateMixin {
  late Future<GeminiTrackInsights> _insightsFuture;
  late final AnimationController _pulseController;
  int _selectedTabIndex = 0; // 0 = Story & Meaning, 1 = Production & Lore, 2 = Acoustic Radar

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _loadInsights();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _loadInsights({bool forceRefresh = false}) {
    setState(() {
      _insightsFuture = GeminiService.instance.getTrackInsights(
        widget.track,
        lyrics: widget.lyrics,
        forceRefresh: forceRefresh,
      );
    });
  }

  void _copyToClipboard(GeminiTrackInsights insights) {
    final buffer = StringBuffer();
    buffer.writeln("=== Track Insights: ${insights.title} by ${insights.artist} ===");
    buffer.writeln("Vibe Tags: ${insights.moodTags.join(', ')}");
    buffer.writeln("\nSummary:\n${insights.summary}");
    buffer.writeln("\nLyrical Meaning:\n${insights.lyricalMeaning}");
    buffer.writeln("\nMusical Arrangement:\n${insights.musicalArrangement}");
    buffer.writeln("\nBehind the Music:\n${insights.artistTrivia}");
    buffer.writeln("\nAcoustic Scores: ${insights.radarScores.entries.map((e) => '${e.key}: ${e.value}/10').join(', ')}");
    buffer.writeln("\nAnalyzed with Argon Music Intelligence on ArgonMusic");

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Track Insights copied to clipboard!"),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isConfigured = GeminiService.instance.isConfigured;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 720),
        child: GlassContainer(
          borderRadius: ArgonRadii.radiusXl,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Title Bar
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          theme.accent,
                          ArgonColors.argonViolet,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: theme.accent.withValues(alpha: 0.35),
                          blurRadius: 12,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      color: Colors.black,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Deep Track & Lyric Insights",
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            fontFamily: ArgonTypography.fontFamily,
                          ),
                        ),
                        Text(
                          "Multimodal Musical & Lyrical Intelligence",
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Text(
                      "Neural Engine",
                      style: TextStyle(
                        color: theme.accent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Track Mini Banner
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: ArgonRadii.radiusMd,
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: ArgonRadii.radiusSm,
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: widget.track.isLossless
                              ? ArgonColors.goldGradient
                              : ArgonColors.accentGradient,
                        ),
                        child: widget.track.coverUrl != null && widget.track.coverUrl!.isNotEmpty
                            ? ArgonArtworkImage(
                                url: widget.track.coverUrl,
                                width: 50,
                                height: 50,
                              )
                            : const Icon(Icons.music_note_rounded, color: Colors.white, size: 28),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.track.title,
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.track.artistName,
                            style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (widget.track.isLossless)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: ArgonColors.mintGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: ArgonColors.mintGreen),
                        ),
                        child: const Text(
                          "BIT-PERFECT",
                          style: TextStyle(
                            color: ArgonColors.mintGreen,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              if (!isConfigured) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: ArgonRadii.radiusMd,
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.key_rounded, color: Colors.amber, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          "Configure your AI API key in Settings for full real-time live insights.",
                          style: TextStyle(color: theme.textPrimary, fontSize: 12),
                        ),
                      ),
                      PressableScale(
                        onPressed: () {
                          Navigator.of(context).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SettingsScreen(controller: widget.controller),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.amber,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            "Settings",
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Main Body: Insights Content
              Expanded(
                child: FutureBuilder<GeminiTrackInsights>(
                  future: _insightsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return _buildLoadingState(theme);
                    }

                    if (snapshot.hasError) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 40),
                            const SizedBox(height: 12),
                            Text(
                              "Failed to analyze track: ${snapshot.error}",
                              style: TextStyle(color: theme.textSecondary, fontSize: 13),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed: () => _loadInsights(forceRefresh: true),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text("Retry Analysis"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: theme.accent,
                                foregroundColor: Colors.black,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    final insights = snapshot.data!;
                    return _buildInsightsContent(theme, insights);
                  },
                ),
              ),

              const SizedBox(height: 16),

              // Bottom Actions Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Powered by Argon Intelligence",
                    style: TextStyle(
                      color: theme.textMuted,
                      fontSize: 11,
                      letterSpacing: 0.3,
                    ),
                  ),
                  Row(
                    children: [
                      PressableScale(
                        onPressed: () => _loadInsights(forceRefresh: true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: theme.surfaceCard,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.refresh_rounded, color: theme.textPrimary, size: 16),
                              const SizedBox(width: 6),
                              Text("Refresh", style: TextStyle(color: theme.textPrimary, fontSize: 12, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FutureBuilder<GeminiTrackInsights>(
                        future: _insightsFuture,
                        builder: (context, snap) {
                          if (!snap.hasData) return const SizedBox();
                          return PressableScale(
                            onPressed: () => _copyToClipboard(snap.data!),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [theme.accent, theme.accent.withValues(alpha: 0.8)],
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.copy_rounded, color: Colors.black, size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    "Share / Copy",
                                    style: TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState(ArgonThemeData theme) {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, _) {
        final opacity = 0.3 + (_pulseController.value * 0.4);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      theme.accent.withValues(alpha: opacity),
                      ArgonColors.argonViolet.withValues(alpha: opacity * 0.5),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Center(
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    color: theme.accent,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                "Analyzing & synthesizing acoustic insights...",
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFamily: ArgonTypography.fontFamily,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                "Analyzing chord structures, lyrical semantics, and genre heritage",
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInsightsContent(ArgonThemeData theme, GeminiTrackInsights insights) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mood Tags
          if (insights.moodTags.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: insights.moodTags.map((tag) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tag_rounded, size: 12, color: theme.accent),
                      const SizedBox(width: 4),
                      Text(
                        tag,
                        style: TextStyle(
                          color: theme.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
          ],

          // Summary Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.surfaceElevated,
              borderRadius: ArgonRadii.radiusMd,
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline_rounded, color: theme.accent, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    insights.summary,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Custom Segmented Pill Selector
          Row(
            children: [
              _buildTabPill(0, "Lyrical Meaning", Icons.lyrics_rounded, theme),
              const SizedBox(width: 8),
              _buildTabPill(1, "Musical Architecture", Icons.album_rounded, theme),
              const SizedBox(width: 8),
              _buildTabPill(2, "Acoustic Radar", Icons.graphic_eq_rounded, theme),
            ],
          ),
          const SizedBox(height: 14),

          // Tab Body
          if (_selectedTabIndex == 0) ...[
            _buildSectionCard(
              title: "Story, Narrative & Symbolic Themes",
              content: insights.lyricalMeaning,
              icon: Icons.menu_book_rounded,
              theme: theme,
            ),
          ] else if (_selectedTabIndex == 1) ...[
            _buildSectionCard(
              title: "Composition & Production Dynamics",
              content: insights.musicalArrangement,
              icon: Icons.speaker_rounded,
              theme: theme,
            ),
            const SizedBox(height: 12),
            _buildSectionCard(
              title: "Artist Context & Track Lore",
              content: insights.artistTrivia,
              icon: Icons.history_edu_rounded,
              theme: theme,
            ),
          ] else if (_selectedTabIndex == 2) ...[
            _buildRadarCard(insights.radarScores, theme),
          ],
        ],
      ),
    );
  }

  Widget _buildTabPill(int index, String label, IconData icon, ArgonThemeData theme) {
    final isSelected = _selectedTabIndex == index;
    return Expanded(
      child: PressableScale(
        onPressed: () => setState(() => _selectedTabIndex = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected ? theme.accent : theme.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? theme.accent : theme.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? Colors.black : theme.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected ? Colors.black : theme.textPrimary,
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required String content,
    required IconData icon,
    required ArgonThemeData theme,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: ArgonRadii.radiusMd,
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: theme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: theme.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            content.isNotEmpty ? content : "No additional information available.",
            style: TextStyle(
              color: theme.textPrimary,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarCard(Map<String, int> scores, ArgonThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: ArgonRadii.radiusMd,
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, size: 16, color: theme.accent),
              const SizedBox(width: 8),
              Text(
                "Acoustic & Perceptual Spectrum",
                style: TextStyle(
                  color: theme.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...scores.entries.map((entry) {
            final val = entry.value.clamp(1, 10);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        entry.key,
                        style: TextStyle(color: theme.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        "$val / 10",
                        style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: val / 10.0,
                      minHeight: 6,
                      backgroundColor: theme.surfaceElevated,
                      valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
