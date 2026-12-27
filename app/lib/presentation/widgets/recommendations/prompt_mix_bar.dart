import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/recommendations/recommendation_models.dart';
import '../../controllers/player_controller.dart';

class PromptMixBar extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<RecommendationShelf> onMixGenerated;

  const PromptMixBar({
    super.key,
    required this.controller,
    required this.onMixGenerated,
  });

  @override
  State<PromptMixBar> createState() => _PromptMixBarState();
}

class _PromptMixBarState extends State<PromptMixBar> {
  final TextEditingController _textController = TextEditingController();
  bool _isGenerating = false;

  final List<String> _quickPrompts = const [
    "Chill Lo-Fi, no vocals",
    "Energetic Synthwave gym",
    "Acoustic morning coffee",
    "Late night jazz",
    "Focus piano study",
  ];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _submitPrompt(String prompt) async {
    final clean = prompt.trim();
    if (clean.isEmpty) return;

    setState(() => _isGenerating = true);
    try {
      final shelf = await widget.controller.generatePromptMix(clean);
      if (mounted) {
        widget.onMixGenerated(shelf);
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return GlassContainer(
      padding: const EdgeInsets.all(16),
      borderRadius: ArgonRadii.radiusLg,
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
                  color: theme.playButtonForeground,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "AI Natural Language Mix",
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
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

          // Input Row
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.surfaceElevated.withValues(alpha: 0.45),
                    borderRadius: ArgonRadii.radiusPill,
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: TextField(
                    controller: _textController,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: "Describe your vibe (e.g. 'chill lo-fi no vocals')...",
                      hintStyle: TextStyle(color: theme.textSecondary, fontSize: 13),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      isDense: true,
                    ),
                    onSubmitted: _submitPrompt,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                  shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusPill),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: _isGenerating ? null : () => _submitPrompt(_textController.text),
                child: const Text("Create", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Quick Prompt Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _quickPrompts.map((p) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    backgroundColor: theme.surfaceElevated.withValues(alpha: 0.45),
                    side: BorderSide(color: theme.borderSubtle),
                    shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusPill),
                    label: Text(
                      p,
                      style: TextStyle(color: theme.textSecondary, fontSize: 11),
                    ),
                    onPressed: _isGenerating
                        ? null
                        : () {
                            _textController.text = p;
                            _submitPrompt(p);
                          },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
