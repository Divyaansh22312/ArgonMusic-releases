import 'package:flutter/material.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/recommendations/recommendation_models.dart';
import '../../controllers/player_controller.dart';

void showTasteProfileModal({
  required BuildContext context,
  required PlayerController controller,
}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _TasteProfileSheet(controller: controller),
  );
}

class _TasteProfileSheet extends StatefulWidget {
  final PlayerController controller;

  const _TasteProfileSheet({required this.controller});

  @override
  State<_TasteProfileSheet> createState() => _TasteProfileSheetState();
}

class _TasteProfileSheetState extends State<_TasteProfileSheet> {
  TasteProfile? _profile;
  List<DislikedItem> _dislikedItems = [];
  List<UserTasteSeed> _seeds = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final prof = await widget.controller.getTasteProfile();
    final disliked = await widget.controller.database.getAllDislikedItems();
    final seeds = await widget.controller.database.getAllTasteSeeds();
    if (mounted) {
      setState(() {
        _profile = prof;
        _dislikedItems = disliked;
        _seeds = seeds;
        _isLoading = false;
      });
    }
  }

  Future<void> _addGenreSeed() async {
    final textController = TextEditingController();
    final theme = ArgonTheme.of(context);
    final genre = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceCard,
        title: Text("Add Discovery Genre", style: TextStyle(color: theme.textPrimary)),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: TextStyle(color: theme.textPrimary),
          decoration: InputDecoration(
            hintText: "e.g. Synthwave, Ambient, Jazz...",
            hintStyle: TextStyle(color: theme.textSecondary),
          ),
        ),
        actions: [
          TextButton(
            child: const Text("Cancel"),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
            ),
            child: const Text("Add"),
            onPressed: () => Navigator.of(ctx).pop(textController.text.trim()),
          ),
        ],
      ),
    );

    if (genre != null && genre.isNotEmpty) {
      await widget.controller.database.addTasteSeed('genre', genre, weight: 1.5);
      await _loadData();
    }
  }

  Future<void> _resetHistory() async {
    final theme = ArgonTheme.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceCard,
        title: Text("Reset Taste Profile?", style: TextStyle(color: theme.textPrimary)),
        content: Text(
          "This will clear your listening history, event signals, and dislikes. Your saved playlists and liked tracks will remain safe.",
          style: TextStyle(color: theme.textSecondary),
        ),
        actions: [
          TextButton(
            child: const Text("Cancel"),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text("Reset All"),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirm == true) {
      // Clear listening events and dislikes
      await (widget.controller.database.delete(widget.controller.database.listeningEvents)).go();
      await (widget.controller.database.delete(widget.controller.database.dislikedItems)).go();
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Taste profile and listening history reset.")),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.96),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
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
            const SizedBox(height: 16),

            // Top Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: theme.accentGradient,
                      ),
                      child: Icon(Icons.psychology_rounded, color: theme.playButtonForeground, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      "Your Taste Profile",
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              "On-device listening signals and preferences that drive your AI recommendations.",
              style: TextStyle(color: theme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),

            if (_isLoading)
              Expanded(
                child: Center(
                  child: CircularProgressIndicator(color: theme.accent),
                ),
              )
            else
              Expanded(
                child: ListView(
                  children: [
                    // Top Artists Section
                    _buildSectionHeader("Top Artists by Historical Signal", Icons.leaderboard_rounded),
                    if (_profile == null || _profile!.topArtists.isEmpty)
                      _buildEmptyCard("No listening signals recorded yet. Play music to build your profile.")
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _profile!.topArtists.entries.map((e) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.surfaceElevated.withValues(alpha: 0.45),
                              borderRadius: ArgonRadii.radiusPill,
                              border: Border.all(color: theme.accent.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  e.key,
                                  style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.accent.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    "${e.value} plays",
                                    style: TextStyle(color: theme.accent, fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 24),

                    // Discovery Taste Seeds
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: _buildSectionHeader("Discovery Seeds & Preferred Genres", Icons.explore_rounded),
                        ),
                        IconButton(
                          icon: Icon(Icons.add_circle_outline_rounded, color: theme.accent, size: 20),
                          tooltip: "Add Genre Seed",
                          onPressed: _addGenreSeed,
                        ),
                      ],
                    ),
                    if (_seeds.isEmpty)
                      _buildEmptyCard("No custom discovery seeds set. Tap + to boost specific genres.")
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _seeds.map((s) {
                          return Chip(
                            backgroundColor: theme.surfaceElevated.withValues(alpha: 0.55),
                            side: BorderSide(color: theme.borderSubtle),
                            label: Text("${s.seedValue} (${s.weight}x)", style: TextStyle(color: theme.textPrimary, fontSize: 12)),
                            deleteIcon: Icon(Icons.close, size: 14, color: theme.textSecondary),
                            onDeleted: () async {
                              await widget.controller.database.removeTasteSeed(s.id);
                              await _loadData();
                            },
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 24),

                    // Not Interested / Blacklist Section
                    _buildSectionHeader("Excluded from Recommendations (\"Not Interested\")", Icons.block_rounded),
                    if (_dislikedItems.isEmpty)
                      _buildEmptyCard("No excluded items. Use \"Not interested\" on any track to train the model.")
                    else
                      Column(
                        children: _dislikedItems.map((item) {
                          final label = item.itemType == 'artist'
                              ? "Artist: ${item.title ?? item.targetId}"
                              : "Track: ${item.title ?? item.targetId}";
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.surfaceElevated.withValues(alpha: 0.4),
                              borderRadius: ArgonRadii.radiusMd,
                              border: Border.all(color: theme.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  item.itemType == 'artist' ? Icons.person_off_rounded : Icons.music_off_rounded,
                                  size: 16,
                                  color: Colors.redAccent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    label,
                                    style: TextStyle(color: theme.textSecondary, fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                TextButton(
                                  child: Text("Restore", style: TextStyle(color: theme.accent, fontSize: 12)),
                                  onPressed: () async {
                                    await widget.controller.database.removeDislike(item.id);
                                    await _loadData();
                                  },
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 32),

                    // Reset Button
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                        label: const Text(
                          "Reset Listening History & Taste Profile",
                          style: TextStyle(color: Colors.redAccent, fontSize: 13),
                        ),
                        onPressed: _resetHistory,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    final theme = ArgonTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: theme.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCard(String message) {
    final theme = ArgonTheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: 0.35),
        borderRadius: ArgonRadii.radiusMd,
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Text(
        message,
        style: TextStyle(color: theme.textSecondary, fontSize: 12),
      ),
    );
  }
}
