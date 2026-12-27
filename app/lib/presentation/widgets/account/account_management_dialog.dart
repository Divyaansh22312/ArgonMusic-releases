import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/auth/youtube_auth_service.dart';
import '../../controllers/player_controller.dart';
import 'manual_cookie_dialog.dart';

class AccountManagementDialog extends StatefulWidget {
  final PlayerController controller;

  const AccountManagementDialog({super.key, required this.controller});

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => AccountManagementDialog(controller: controller),
    );
  }

  @override
  State<AccountManagementDialog> createState() => _AccountManagementDialogState();
}

class _AccountManagementDialogState extends State<AccountManagementDialog> {
  bool _showAdvancedOptions = false;

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final auth = YouTubeAuthService();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: GlassContainer(
          useBackdropFilter: true,
          blurSigma: 24.0,
          padding: const EdgeInsets.all(24),
          borderRadius: BorderRadius.circular(24),
          child: ListenableBuilder(
            listenable: auth,
            builder: (context, _) {
              final isAuth = auth.isAuthenticated;
              final email = auth.userEmail ?? (isAuth ? "Connected Account" : "Guest User");
              final saved = auth.savedAccounts;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.manage_accounts_rounded, color: theme.accent, size: 22),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                "Account Management",
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: theme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Active Account Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isAuth
                          ? theme.accent.withValues(alpha: 0.12)
                          : (theme.isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.06)),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isAuth ? theme.accent.withValues(alpha: 0.4) : theme.borderLight,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: isAuth ? theme.accent : theme.textMuted,
                          child: Text(
                            email.isNotEmpty ? email[0].toUpperCase() : "G",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isAuth ? theme.playButtonForeground : Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: theme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isAuth ? ArgonColors.success : theme.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    isAuth ? "Active • Streaming Account" : "Anonymous Guest Mode",
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: isAuth ? ArgonColors.success : theme.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Saved Accounts List (for Switching)
                  if (saved.length > 1) ...[
                    const SizedBox(height: 16),
                    Text(
                      "SWITCH ACCOUNT",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: theme.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 140),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: saved.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, i) {
                          final acc = saved[i];
                          final accEmail = acc['email'] ?? '';
                          final isCurrent = accEmail == auth.userEmail;

                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: isCurrent ? null : () => auth.switchAccount(accEmail),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isCurrent
                                      ? theme.accent.withValues(alpha: 0.15)
                                      : theme.surfaceElevated.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isCurrent ? theme.accent.withValues(alpha: 0.3) : theme.borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isCurrent ? Icons.check_circle_rounded : Icons.account_circle_outlined,
                                      size: 18,
                                      color: isCurrent ? theme.accent : theme.textMuted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        accEmail,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.normal,
                                          color: isCurrent ? theme.textPrimary : theme.textSecondary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isCurrent)
                                      Text(
                                        "Active",
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: theme.accent,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Action Buttons
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Sign in with Google / Login with another account
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: Text(
                          isAuth ? "Log in with Another Account" : "Sign in with Google",
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                        onPressed: auth.isLoading
                            ? null
                            : () async {
                                final ok = await auth.signInWithGoogle(context: context, isAddAccount: isAuth);
                                if (context.mounted) {
                                  final err = auth.lastSignInError;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? "Account connected! Syncing your library..."
                                            : (err ?? "Sign-in cancelled"),
                                      ),
                                    ),
                                  );
                                }
                              },
                      ),
                      const SizedBox(height: 6),

                      // Subtle collapsible advanced fallback so cookies don't overwhelm new users
                      Align(
                        alignment: Alignment.center,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: theme.textMuted,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            _showAdvancedOptions ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            size: 16,
                          ),
                          label: const Text(
                            "Trouble signing in? Advanced options",
                            style: TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () => setState(() => _showAdvancedOptions = !_showAdvancedOptions),
                        ),
                      ),
                      if (_showAdvancedOptions) ...[
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.textSecondary,
                            side: BorderSide(color: theme.borderLight),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.vpn_key_outlined, size: 16),
                          label: const Text(
                            "Manual Cookie Sign-In",
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                          ),
                          onPressed: () async {
                            final ok = await ManualCookieDialog.show(context, isAddAccount: isAuth);
                            if (ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text("Account connected! Syncing your library...")),
                              );
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: 10),

                      // Sign Out Button (if authenticated)
                      if (isAuth)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFEF4444),
                            side: BorderSide(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: const Text("Log Out", style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          onPressed: () => _confirmSignOut(context, auth),
                        ),
                    ],
                  ),

                  const SizedBox(height: 14),
                  // Privacy & Safety reassurance
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.shield_outlined, size: 14, color: theme.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Logging out never deletes your local library, downloaded music, or custom playlists.",
                          style: TextStyle(
                            fontSize: 10,
                            color: theme.textMuted,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _confirmSignOut(BuildContext context, YouTubeAuthService auth) {
    final theme = ArgonTheme.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text("Confirm Sign Out", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          "Are you sure you want to log out of your Google account?\n\nYour local music, downloads, and playlists will be preserved.",
          style: TextStyle(color: theme.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text("Log Out"),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await auth.signOut();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Logged out. Local library preserved.")),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
