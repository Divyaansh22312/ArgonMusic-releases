import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/ai_assistant/ai_assistant_models.dart';
import '../../../domain/ai_assistant/ai_assistant_service.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet presenting the Local-First AI Assistant
class AiAssistantSheet extends StatefulWidget {
  final PlayerController controller;

  const AiAssistantSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiAssistantSheet(controller: controller),
    );
  }

  @override
  State<AiAssistantSheet> createState() => _AiAssistantSheetState();
}

class _AiAssistantSheetState extends State<AiAssistantSheet> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final AiAssistantService _assistant = AiAssistantService.instance;

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage([String? presetText]) {
    final text = presetText ?? _textController.text.trim();
    if (text.isEmpty) return;
    if (presetText == null) _textController.clear();

    _assistant.sendMessage(
      text,
      currentTrack: widget.controller.currentTrack,
    );
    _scrollToBottom();
  }

  void _showPreferencesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => _PreferencesDialog(assistant: _assistant),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width >= 700;

    return Container(
      height: size.height * 0.85,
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
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Header Row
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
                    child: Icon(Icons.smart_toy_rounded, size: 20, color: theme.playButtonForeground),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI Music Assistant',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: theme.textPrimary,
                            fontFamily: ArgonTypography.fontFamily,
                          ),
                        ),
                        Text(
                          'Local-First • On-Device Intent Engine',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.accent,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Manage Preferences button
                  IconButton(
                    icon: const Icon(Icons.tune_rounded, size: 20),
                    tooltip: 'Remembered Preferences',
                    color: theme.textSecondary,
                    onPressed: _showPreferencesDialog,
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

            // Chat Messages List
            Expanded(
              child: AnimatedBuilder(
                animation: _assistant,
                builder: (context, _) {
                  final messages = _assistant.messages;
                  if (messages.isEmpty) {
                    return _buildEmptyState(theme);
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
                      return _buildMessageBubble(msg, theme, isDesktop);
                    },
                  );
                },
              ),
            ),

            // Quick suggestion chips
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  _suggestionChip('Play calm music for study', theme),
                  _suggestionChip('Queue 5 songs like this', theme),
                  _suggestionChip('Make a gym playlist', theme),
                  _suggestionChip('Why did you recommend this?', theme),
                  _suggestionChip('Turn on sleep timer for 30 minutes', theme),
                  _suggestionChip('Skip songs I skipped before', theme),
                ],
              ),
            ),

            // Input Bar
            Padding(
              padding: EdgeInsets.fromLTRB(16, 6, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: theme.surfaceElevated.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: theme.borderSubtle),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        controller: _textController,
                        style: TextStyle(color: theme.textPrimary, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Ask anything (e.g. "play calm lo-fi for reading")...',
                          hintStyle: TextStyle(color: theme.textSecondary.withValues(alpha: 0.6), fontSize: 13),
                          border: InputBorder.none,
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: theme.accentGradient,
                    ),
                    child: IconButton(
                      icon: Icon(Icons.arrow_upward_rounded, color: theme.playButtonForeground, size: 20),
                      onPressed: () => _sendMessage(),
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

  Widget _buildEmptyState(ArgonThemeData theme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 40, color: theme.accent.withValues(alpha: 0.7)),
            const SizedBox(height: 12),
            Text(
              'How can I help you today?',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: theme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ask to play music for any vibe, queue similar tracks, manage playlists, set sleep timers, or configure listening preferences.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: theme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _suggestionChip(String label, ArgonThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        label: Text(label, style: TextStyle(color: theme.textPrimary, fontSize: 11)),
        backgroundColor: theme.surfaceElevated.withValues(alpha: 0.55),
        side: BorderSide(color: theme.borderSubtle),
        onPressed: () => _sendMessage(label),
      ),
    );
  }

  Widget _buildMessageBubble(AssistantMessage msg, ArgonThemeData theme, bool isDesktop) {
    final isUser = msg.isUser;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.accent.withValues(alpha: 0.15),
              ),
              child: Icon(Icons.auto_awesome_rounded, size: 14, color: theme.accent),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser
                        ? theme.accent.withValues(alpha: 0.20)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16).copyWith(
                      bottomRight: isUser ? const Radius.circular(4) : const Radius.circular(16),
                      bottomLeft: !isUser ? const Radius.circular(4) : const Radius.circular(16),
                    ),
                    border: Border.all(
                      color: isUser ? theme.accent.withValues(alpha: 0.35) : Colors.white12,
                    ),
                  ),
                  child: Text(
                    msg.content,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 13,
                      height: 1.35,
                      fontFamily: ArgonTypography.fontFamily,
                    ),
                  ),
                ),

                // Proposed Action Card (if any)
                if (msg.proposedAction != null) ...[
                  const SizedBox(height: 8),
                  _buildActionCard(msg.proposedAction!, msg.actionExecuted, theme),
                ],

                // Engine attribution tag
                if (!isUser) ...[
                  const SizedBox(height: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      msg.sourceEngine == 'local_rule_engine'
                          ? 'Offline Intent Engine'
                          : msg.sourceEngine,
                      style: TextStyle(fontSize: 10, color: theme.textSecondary.withValues(alpha: 0.5)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (isUser) const SizedBox(width: 24),
        ],
      ),
    );
  }

  Widget _buildActionCard(AssistantAction action, bool executed, ArgonThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: action.isDestructive
            ? Colors.redAccent.withValues(alpha: 0.12)
            : theme.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: action.isDestructive
              ? Colors.redAccent.withValues(alpha: 0.35)
              : theme.accent.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                action.isDestructive ? Icons.warning_amber_rounded : Icons.play_arrow_rounded,
                size: 16,
                color: action.isDestructive ? Colors.redAccent : theme.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  action.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: action.isDestructive ? Colors.redAccent : theme.textPrimary,
                  ),
                ),
              ),
              if (executed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('Executed', style: TextStyle(color: Colors.greenAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            action.description,
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
          if (!executed) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (action.isDestructive)
                  TextButton(
                    onPressed: () {},
                    child: Text('Cancel', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: action.isDestructive ? Colors.redAccent : theme.accent,
                    foregroundColor: action.isDestructive ? Colors.white : theme.playButtonForeground,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    _assistant.executeAction(
                      action,
                      controller: widget.controller,
                      confirmed: true,
                    );
                  },
                  child: Text(action.isDestructive ? 'Confirm & Execute' : 'Execute Action', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Dialog for viewing and deleting remembered AI preferences
class _PreferencesDialog extends StatelessWidget {
  final AiAssistantService assistant;

  const _PreferencesDialog({required this.assistant});

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(20),
          child: AnimatedBuilder(
            animation: assistant,
            builder: (context, _) {
              final prefs = assistant.preferences;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.tune_rounded, color: theme.accent, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Remembered Preferences',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: theme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        color: theme.textSecondary,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'ArgonMusic stores these preferences locally on your device to personalize playback and recommendation behavior.',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                  Divider(height: 20, color: theme.dividerColor),

                  if (prefs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No custom preferences remembered yet.\nTry asking: "skip songs I skipped before".',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.textSecondary, fontSize: 13),
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: prefs.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: theme.dividerColor),
                        itemBuilder: (context, index) {
                          final p = prefs[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              p.label,
                              style: TextStyle(color: theme.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Key: ${p.key} • Value: ${p.value}',
                              style: TextStyle(color: theme.textSecondary, fontSize: 11),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                              tooltip: 'Delete preference',
                              onPressed: () => assistant.deletePreference(p.key),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
