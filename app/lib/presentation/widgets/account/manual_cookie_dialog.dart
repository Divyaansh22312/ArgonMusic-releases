import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/auth/youtube_auth_service.dart';

class ManualCookieDialog extends StatefulWidget {
  final bool isAddAccount;

  const ManualCookieDialog({super.key, this.isAddAccount = false});

  static Future<bool> show(BuildContext context, {bool isAddAccount = false}) async {
    final result = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => ManualCookieDialog(isAddAccount: isAddAccount),
    );
    return result ?? false;
  }

  @override
  State<ManualCookieDialog> createState() => _ManualCookieDialogState();
}

class _ManualCookieDialogState extends State<ManualCookieDialog> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  String? _error;
  bool _isSaving = false;

  @override
  void dispose() {
    _controller.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = "Please paste your cookie string.");
      return;
    }

    // Normalize header, "Cookie: ..." prefix, or Netscape cookies.txt format
    final normalized = YouTubeAuthService.normalizeCookieString(text);

    // Check for essential YouTube Music auth cookies
    final hasAuth = YouTubeAuthService.hasAuthCookies(normalized) || normalized.contains('SID=');

    if (!hasAuth) {
      setState(() => _error = "Cookie string must contain at least SAPISID, __Secure-3PAPISID, or LOGIN_INFO.");
      return;
    }

    setState(() {
      _error = null;
      _isSaving = true;
    });

    try {
      final customEmail = _emailController.text.trim();
      final email = customEmail.isNotEmpty
          ? customEmail
          : (widget.isAddAccount ? "Account (Manual)" : "Connected Google Account");

      await YouTubeAuthService().setSessionCookies(normalized, email: email);

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "Failed to save cookies: $e";
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: GlassContainer(
          useBackdropFilter: true,
          blurSigma: 24.0,
          padding: const EdgeInsets.all(24),
          borderRadius: BorderRadius.circular(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.vpn_key_rounded, color: theme.accent, size: 22),
                      const SizedBox(width: 10),
                      Text(
                        "Cookie Sign-In",
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                    onPressed: () => Navigator.of(context).pop(false),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              Text(
                "Sign in directly by pasting your YouTube Music cookies. This works on both PC and Android without browser restrictions.",
                style: TextStyle(
                  fontSize: 12,
                  color: theme.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),

              // Account Name / Label (Optional)
              TextField(
                controller: _emailController,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: "Account Name or Email (Optional)",
                  labelStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                  hintText: "e.g., yourname@gmail.com",
                  hintStyle: TextStyle(color: theme.textMuted.withValues(alpha: 0.5), fontSize: 12),
                  filled: true,
                  fillColor: theme.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.borderLight)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.borderLight)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.accent)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),

              // Cookie Multi-line input
              TextField(
                controller: _controller,
                maxLines: 5,
                style: TextStyle(color: theme.textPrimary, fontSize: 11, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: "YouTube Music Cookie Header",
                  labelStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                  hintText: "Paste full cookie string containing SAPISID, LOGIN_INFO, etc.",
                  hintStyle: TextStyle(color: theme.textMuted.withValues(alpha: 0.5), fontSize: 11),
                  filled: true,
                  fillColor: theme.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.borderLight)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.borderLight)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: theme.accent)),
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFEF4444), fontSize: 11),
                ),
              ],

              const SizedBox(height: 12),
              // Tips
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.2)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 14, color: theme.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "How to get cookies: Open music.youtube.com in your web browser. In DevTools (F12) > Application > Cookies, or use any cookie exporter extension to copy your cookies.",
                        style: TextStyle(fontSize: 10, color: theme.textSecondary, height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text("Cancel", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                    onPressed: _isSaving ? null : _submit,
                    child: _isSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : const Text("Sign In", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
