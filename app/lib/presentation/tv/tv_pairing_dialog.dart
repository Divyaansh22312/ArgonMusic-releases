import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/utils/qr_matrix.dart';
import '../../domain/auth/tv_pairing_service.dart';
import '../../domain/auth/youtube_auth_service.dart';
import 'tv_focus_widgets.dart';

/// 10-foot TV Sign-In Pairing Dialog: displays QR code + short one-time code,
/// handles encrypted LAN submission + explicit TV confirmation, plus secondary
/// WebView Google Sign-In and Signed-Out continuation.
class TvPairingDialog extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;

  const TvPairingDialog({
    super.key,
    required this.theme,
    required this.metrics,
  });

  static Future<void> show(
    BuildContext context, {
    required ArgonThemeData theme,
    required TvMetrics metrics,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (_) => TvPairingDialog(theme: theme, metrics: metrics),
    );
  }

  @override
  State<TvPairingDialog> createState() => _TvPairingDialogState();
}

class _TvPairingDialogState extends State<TvPairingDialog> {
  final TvPairingService _pairing = TvPairingService();

  @override
  void initState() {
    super.initState();
    _pairing.addListener(_onChanged);
    unawaited(_pairing.startTvSession());
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pairing.removeListener(_onChanged);
    _pairing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.metrics;
    final target = _pairing.activeTarget;
    final pending = _pairing.pendingConfirmation;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 860),
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: t.backgroundSecondary,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: t.borderLight, width: 1.5),
          ),
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.qr_code_2_rounded, color: t.accent, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Sign In with ArgonMusic Phone',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: m.shelfTitleSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    TvFocusableTile(
                      accent: t.accent,
                      backgroundColor: t.surfaceCard,
                      borderRadius: BorderRadius.circular(14),
                      semanticLabel: 'Close pairing dialog',
                      onPressed: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Text(
                          'Close',
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: m.captionFontSize,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (_pairing.status == 'awaiting_confirm' && pending != null)
                  _buildConfirmationStep(t, m, pending)
                else if (_pairing.status == 'paired')
                  _buildPairedSuccess(t, m)
                else
                  _buildQrAndCodeStep(t, m, target),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQrAndCodeStep(
    ArgonThemeData t,
    TvMetrics m,
    TvPairingTarget? target,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: target != null
              ? ArgonQrCodeWidget(
                  data: target.toQrUri(),
                  size: 210,
                )
              : const SizedBox(
                  width: 210,
                  height: 210,
                  child: Center(child: CircularProgressIndicator()),
                ),
        ),
        const SizedBox(width: 28),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1. Open ArgonMusic on your phone on the same Wi-Fi.\n'
                '2. Go to Settings → Account → Pair with ArgonMusic TV.\n'
                '3. Scan the QR code or enter this one-time code:',
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: m.bodyFontSize * 0.8,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              if (target != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  decoration: BoxDecoration(
                    color: t.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: t.accent.withValues(alpha: 0.6), width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${target.code.substring(0, 3)}-${target.code.substring(3)}',
                        key: const Key('tv_pairing_code_text'),
                        style: TextStyle(
                          color: t.accent,
                          fontSize: m.heroTitleSize * 0.85,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'TV Address: ${target.host}:${target.port}  •  Expires in ${_pairing.remainingSeconds}s  •  End-to-end encrypted LAN',
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: m.captionFontSize * 0.9,
                  ),
                ),
              ],
              if (_pairing.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _pairing.errorMessage!,
                  style: TextStyle(color: Colors.amberAccent, fontSize: m.captionFontSize),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  TvFocusableTile(
                    autofocus: true,
                    accent: t.accent,
                    backgroundColor: t.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    semanticLabel: 'Generate new pairing code',
                    onPressed: () => unawaited(_pairing.startTvSession()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      child: Text(
                        'New Code',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: m.captionFontSize,
                        ),
                      ),
                    ),
                  ),
                  TvFocusableTile(
                    accent: t.accent,
                    backgroundColor: t.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    semanticLabel: 'Sign in with embedded WebView instead',
                    onPressed: () async {
                      Navigator.of(context).pop();
                      await YouTubeAuthService().signInWithGoogle(context: context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      child: Text(
                        'Use WebView Sign-In',
                        style: TextStyle(
                          color: t.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: m.captionFontSize,
                        ),
                      ),
                    ),
                  ),
                  TvFocusableTile(
                    accent: t.accent,
                    backgroundColor: t.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    semanticLabel: 'Continue signed out',
                    onPressed: () => Navigator.of(context).pop(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      child: Text(
                        'Stay Signed Out',
                        style: TextStyle(
                          color: t.textMuted,
                          fontWeight: FontWeight.w600,
                          fontSize: m.captionFontSize,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmationStep(
    ArgonThemeData t,
    TvMetrics m,
    TvPairingPendingConfirmation pending,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: t.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.accent, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Confirm Sign-In on This TV',
            style: TextStyle(
              color: t.textPrimary,
              fontSize: m.shelfTitleSize,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Allow "${pending.deviceName}" (${pending.email}) to sign into ArgonMusic TV? The session will be stored encrypted on this TV and never logged.',
            style: TextStyle(
              color: t.textSecondary,
              fontSize: m.bodyFontSize * 0.85,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              TvFocusableTile(
                key: const Key('tv_pairing_confirm_btn'),
                autofocus: true,
                accent: const Color(0xFF00E676),
                backgroundColor: const Color(0xFF00E676),
                borderRadius: BorderRadius.circular(18),
                semanticLabel: 'Confirm pairing and sign in',
                onPressed: () => unawaited(_pairing.confirmPendingPairing()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                  child: Text(
                    'Confirm & Sign In',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: m.titleFontSize,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              TvFocusableTile(
                key: const Key('tv_pairing_deny_btn'),
                accent: Colors.redAccent,
                backgroundColor: t.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                semanticLabel: 'Deny pairing request',
                onPressed: _pairing.denyPendingPairing,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  child: Text(
                    'Deny',
                    style: TextStyle(
                      color: t.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: m.titleFontSize,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPairedSuccess(ArgonThemeData t, TvMetrics m) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF00E676).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF00E676)),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_rounded, color: Color(0xFF00E676), size: 42),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Signed In Successfully!',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: m.shelfTitleSize,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your session is encrypted on this TV and ready to use.',
                  style: TextStyle(
                    color: t.textSecondary,
                    fontSize: m.bodyFontSize * 0.82,
                  ),
                ),
              ],
            ),
          ),
          TvFocusableTile(
            autofocus: true,
            accent: t.accent,
            backgroundColor: t.accent,
            borderRadius: BorderRadius.circular(18),
            onPressed: () => Navigator.of(context).pop(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Text(
                'Done',
                style: TextStyle(
                  color: t.playButtonForeground,
                  fontWeight: FontWeight.w900,
                  fontSize: m.titleFontSize,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Phone/Desktop companion dialog (Settings → Account → Pair with ArgonMusic TV)
/// to send the signed-in session over encrypted LAN with explicit user confirmation.
class PhoneToTvPairDialog extends StatefulWidget {
  const PhoneToTvPairDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const PhoneToTvPairDialog(),
    );
  }

  @override
  State<PhoneToTvPairDialog> createState() => _PhoneToTvPairDialogState();
}

class _PhoneToTvPairDialogState extends State<PhoneToTvPairDialog> {
  final _uriOrHostCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  bool _confirmed = false;
  bool _sending = false;
  String? _statusMsg;
  bool _statusOk = false;

  @override
  void dispose() {
    _uriOrHostCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = YouTubeAuthService();
    if (!auth.isAuthenticated || (auth.activeCookies?.isEmpty ?? true)) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Sign in to your account on this device first.';
      });
      return;
    }

    final rawInput = _uriOrHostCtrl.text.trim();
    String host = '';
    int port = 0;
    String code = _codeCtrl.text.trim().replaceAll('-', '').toUpperCase();
    String? salt;
    String? sid;

    final parsedQr = TvPairingTarget.parseQrUri(rawInput);
    if (parsedQr != null) {
      host = parsedQr.host;
      port = parsedQr.port;
      code = parsedQr.code;
      salt = parsedQr.saltB64;
      sid = parsedQr.sessionId;
    } else if (rawInput.contains(':')) {
      final parts = rawInput.split(':');
      host = parts[0].trim();
      port = int.tryParse(parts[1].trim()) ?? 0;
    }

    setState(() {
      _sending = true;
      _statusMsg = null;
    });

    final res = await TvPairingService.sendSessionToTv(
      host: host,
      port: port,
      pairingCode: code,
      saltB64: salt,
      sessionId: sid,
      cookies: auth.activeCookies ?? '',
      email: auth.userEmail ?? 'ArgonMusic Account',
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _statusOk = res.ok;
      _statusMsg = res.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ArgonTheme.of(context);
    return AlertDialog(
      backgroundColor: t.backgroundSecondary,
      title: Text(
        'Pair with ArgonMusic TV',
        style: TextStyle(color: t.textPrimary, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter the TV Address (e.g. 192.168.1.20:54321) and 6-character code shown on your TV, or paste the scanned QR link.',
                style: TextStyle(color: t.textSecondary, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _uriOrHostCtrl,
                style: TextStyle(color: t.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'TV Address (IP:Port) or QR Link',
                  hintText: '192.168.1.20:54321',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                style: TextStyle(color: t.textPrimary),
                decoration: const InputDecoration(
                  labelText: '6-Character TV Code',
                  hintText: 'ABC-123',
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _confirmed,
                onChanged: (v) => setState(() => _confirmed = v ?? false),
                title: Text(
                  'I confirm sending my encrypted session over local Wi-Fi to this TV.',
                  style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                ),
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMsg!,
                  style: TextStyle(
                    color: _statusOk ? const Color(0xFF00E676) : Colors.amberAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        ElevatedButton(
          onPressed: (_confirmed && !_sending) ? _submit : null,
          child: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Send Encrypted Session'),
        ),
      ],
    );
  }
}
