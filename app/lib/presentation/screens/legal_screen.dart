import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_motion.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/glass_container.dart';

/// Shared Terms of Service & Non-Affiliation Disclaimer clauses displayed in
/// both the first-run mandatory gate and Settings > Legal Notices.
class ArgonTermsContent {
  ArgonTermsContent._();

  static const String currentTermsVersion = '3.9.30';

  static const List<({String heading, String body})> sections = [
    (
      heading: '1. Unofficial Client & Disclaimer of Affiliation',
      body:
          'ArgonMusic is an independent, open-source personal music player application. '
          'ArgonMusic is NOT affiliated with, authorized, maintained, sponsored, partnered with, or endorsed by '
          'Google LLC, YouTube, YouTube Music, Alphabet Inc., Spotify AB, Apple Inc., Tidal, Qobuz, Deezer, '
          'Discord Inc., Last.fm, Shazam, Dolby Laboratories, DTS, Dirac Research, Meridian Audio, THX Ltd., '
          'or any other third-party streaming service, media provider, software project, or brand. '
          'All trademarks, service marks, trade names, product names, album artwork, lyrics, and logos '
          'appearing in or accessed through the app remain the sole property of their respective owners.',
    ),
    (
      heading: '2. Personal & Educational Research Use',
      body:
          'This application is developed strictly for personal, non-commercial, and educational research purposes '
          'into bit-perfect digital signal processing (DSP), high-resolution audio playback architectures, and '
          'native Rust audio pipelines. ArgonMusic is provided "AS IS" without warranty of any kind, express or implied. '
          'Use of this software is entirely at your own risk.',
    ),
    (
      heading: '3. Copyright & Terms of Service Compliance',
      body:
          'ArgonMusic does not host, upload, store, scrape, redistribute, or monetize copyrighted media files on any central server. '
          'All audio streams are decoded client-side directly on your device from locally owned audio files, '
          'self-hosted personal servers (such as Subsonic or Navidrome), or publicly accessible media endpoints. '
          'You are solely responsible for ensuring that your playback, downloads, custom addons, and usage comply with '
          'all applicable copyright laws and third-party terms of service in your jurisdiction.',
    ),
    (
      heading: '4. Privacy & Local-First Data Security',
      body:
          'ArgonMusic prioritizes complete user privacy:\n'
          '• Zero telemetry, zero analytics tracking, zero advertising SDKs, and zero middleman servers.\n'
          '• Your playlists, listening history, settings, and optional sign-in cookies or API tokens remain stored strictly on your device.\n'
          '• Application crash and playback logs are sanitized to strip session tokens, authorization keys, and private URLs.',
    ),
    (
      heading: '5. Audio Safety, Car Mode & Limitation of Liability',
      body:
          'Prolonged listening at high volume may damage hearing. Use EQ, preamp gain, and Audio Lab DSP modules responsibly. '
          'When using Car Mode, always prioritize road safety and local traffic laws. '
          'The developers and contributors are not liable for any damages, hearing loss, data loss, hardware issues, '
          'or third-party account restrictions resulting from the use or misuse of this software.',
    ),
    (
      heading: '6. Open Source Software Licenses',
      body:
          'ArgonMusic is powered by open-source projects under permissive and copyleft licenses:\n'
          '• Symphonia Audio Decoding Engine (MPL-2.0)\n'
          '• CPAL Cross-Platform Audio Library (Apache-2.0)\n'
          '• Rubato High-Performance Resampling (MIT)\n'
          '• Drift SQLite ORM & Persistence (MIT)\n'
          '• Flutter Rust Bridge (MIT)\n'
          '• Reqwest HTTP Client (MIT/Apache-2.0)',
    ),
  ];
}

/// Full Legal Notices & Disclaimer dialog accessible anytime from Settings.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  static void show(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => const LegalScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final accepted = AppSettings().hasAcceptedTerms;
    final acceptedVersion = AppSettings().termsAcceptedVersion;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: GlassContainer(
        width: 680,
        padding: const EdgeInsets.all(28),
        borderRadius: ArgonRadii.radiusXl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.gavel_rounded, color: theme.accent, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Legal Notices & Disclaimer',
                    style: ArgonTypography.sectionTitleOf(context),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (accepted) ...[
              const SizedBox(height: 6),
              Text(
                acceptedVersion.isNotEmpty
                    ? 'Accepted Terms of Service (v$acceptedVersion)'
                    : 'Terms of Service accepted on this device',
                style: ArgonTypography.captionOf(context).copyWith(
                  color: theme.textMuted,
                ),
              ),
            ],
            Divider(color: theme.borderSubtle, height: 24),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < ArgonTermsContent.sections.length; i++) ...[
                      if (i > 0) const SizedBox(height: 18),
                      _buildSectionHeader(context, ArgonTermsContent.sections[i].heading),
                      Text(
                        ArgonTermsContent.sections[i].body,
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 13,
                          height: 1.52,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: _LegalFocusableButton(
                autofocus: true,
                enabled: true,
                theme: theme,
                label: 'I Understand',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    final theme = ArgonTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Text(
        title,
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: theme.textPrimary),
      ),
    );
  }
}

/// Mandatory First-Run Terms & Conditions + Non-Affiliation Disclaimer Gate.
/// New users must explicitly tick both consent boxes before entering the app.
class TermsAgreementDialog extends StatefulWidget {
  final VoidCallback? onAccepted;

  const TermsAgreementDialog({
    super.key,
    this.onAccepted,
  });

  /// Shows the mandatory Terms & Agreements gate if the user has not yet accepted.
  /// Returns `true` if the gate was shown, `false` if already accepted.
  static bool showIfNeeded(
    BuildContext context, {
    VoidCallback? onAccepted,
  }) {
    if (AppSettings().hasAcceptedTerms) {
      return false;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TermsAgreementDialog(onAccepted: onAccepted),
    );
    return true;
  }

  @override
  State<TermsAgreementDialog> createState() => _TermsAgreementDialogState();
}

class _TermsAgreementDialogState extends State<TermsAgreementDialog> {
  bool _acceptedTerms = false;
  bool _acceptedNonAffiliation = false;
  bool _showTickReminder = false;
  bool _termsBoxFocused = false;
  final ScrollController _termsScrollController = ScrollController();

  bool get _canProceed => _acceptedTerms && _acceptedNonAffiliation;

  @override
  void dispose() {
    _termsScrollController.dispose();
    super.dispose();
  }

  void _confirmAndContinue() {
    if (!_canProceed) {
      setState(() => _showTickReminder = true);
      return;
    }
    AppSettings().setHasAcceptedTerms(
      true,
      version: ArgonTermsContent.currentTermsVersion,
    );
    Navigator.of(context).pop();
    widget.onAccepted?.call();
  }

  KeyEventResult _handleTermsScrollKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!_termsScrollController.hasClients) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final pos = _termsScrollController.position;
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown) {
      if (pos.pixels < pos.maxScrollExtent - 4) {
        final step = key == LogicalKeyboardKey.pageDown ? 240.0 : 90.0;
        _termsScrollController.animateTo(
          (pos.pixels + step).clamp(0.0, pos.maxScrollExtent),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
        );
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
      if (pos.pixels > 4) {
        final step = key == LogicalKeyboardKey.pageUp ? 240.0 : 90.0;
        _termsScrollController.animateTo(
          (pos.pixels - step).clamp(0.0, pos.maxScrollExtent),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
        );
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 600;
    final isTvViewport = size.width >= 900 && (AppSettings().tvModeEnabled || const bool.fromEnvironment('ARGON_TV') || size.width >= 1400);
    final subtleRule = theme.borderLight.withValues(alpha: theme.isLight ? 0.30 : 0.22);

    return PopScope(
      canPop: false,
      child: Dialog(
        key: const Key('terms_agreement_dialog'),
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isMobile ? 14 : (isTvViewport ? 64 : 32),
          vertical: isMobile ? 16 : (isTvViewport ? 36 : 24),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isTvViewport ? 820 : 640,
            maxHeight: size.height * 0.90,
          ),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Container(
              padding: EdgeInsets.all(isMobile ? 18 : (isTvViewport ? 30 : 26)),
              decoration: BoxDecoration(
                color: theme.surfaceSolid,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: subtleRule, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: theme.isLight ? 0.16 : 0.50),
                    blurRadius: 40,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: isTvViewport ? 44 : 38,
                        height: isTvViewport ? 44 : 38,
                        decoration: BoxDecoration(
                          color: theme.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.verified_user_outlined,
                          color: theme.accent,
                          size: isTvViewport ? 24 : 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Terms & Disclaimer',
                              style: ArgonTypography.sectionTitleOf(context).copyWith(
                                fontSize: isMobile ? 20 : (isTvViewport ? 28 : 23),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isTvViewport
                                  ? 'Use D-pad to tick both boxes, then press Agree & Continue.'
                                  : 'Please review and accept before using the app.',
                              style: ArgonTypography.captionOf(context).copyWith(
                                fontSize: isTvViewport ? 16 : 12,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(height: 0.8, color: subtleRule),
                  const SizedBox(height: 12),

                  // Scrollable Terms & Non-Affiliation Document (D-pad scrollable)
                  Flexible(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(0),
                      child: Focus(
                        onKeyEvent: _handleTermsScrollKey,
                        onFocusChange: (f) {
                          if (mounted) setState(() => _termsBoxFocused = f);
                        },
                        child: AnimatedContainer(
                          duration: ArgonMotion.scaled(const Duration(milliseconds: 160)),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: theme.background.withValues(alpha: theme.isLight ? 0.65 : 0.55),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _termsBoxFocused ? theme.accent : subtleRule,
                              width: _termsBoxFocused ? 2.2 : 0.9,
                            ),
                          ),
                          child: Scrollbar(
                            controller: _termsScrollController,
                            thumbVisibility: isTvViewport,
                            child: SingleChildScrollView(
                              controller: _termsScrollController,
                              physics: const BouncingScrollPhysics(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (int i = 0; i < ArgonTermsContent.sections.length; i++) ...[
                                    if (i > 0) const SizedBox(height: 14),
                                    Text(
                                      ArgonTermsContent.sections[i].heading,
                                      style: TextStyle(
                                        fontFamily: ArgonTypography.fontFamily,
                                        fontSize: isTvViewport ? 16.5 : 13,
                                        fontWeight: FontWeight.w700,
                                        color: theme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      ArgonTermsContent.sections[i].body,
                                      style: TextStyle(
                                        fontFamily: ArgonTypography.fontFamily,
                                        fontSize: isTvViewport ? 15 : 12.2,
                                        height: 1.48,
                                        color: theme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Mandatory Checkbox 1: Terms & Privacy
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: _TermsCheckboxRow(
                      checkboxKey: const Key('terms_checkbox_tos'),
                      autofocus: true,
                      value: _acceptedTerms,
                      isTvViewport: isTvViewport,
                      showAttention: _showTickReminder && !_acceptedTerms,
                      label:
                          'I have read and agree to the Terms of Service, Copyright Compliance notice, and zero-telemetry Privacy Policy.',
                      theme: theme,
                      ruleColor: subtleRule,
                      onChanged: (v) => setState(() {
                        _acceptedTerms = v;
                        if (_canProceed) _showTickReminder = false;
                      }),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Mandatory Checkbox 2: Non-Affiliation Disclaimer
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(2),
                    child: _TermsCheckboxRow(
                      checkboxKey: const Key('terms_checkbox_non_affiliation'),
                      value: _acceptedNonAffiliation,
                      isTvViewport: isTvViewport,
                      showAttention: _showTickReminder && !_acceptedNonAffiliation,
                      label:
                          'I understand this is an independent, unofficial client and is NOT affiliated with, endorsed by, or sponsored by any third-party streaming service or brand.',
                      theme: theme,
                      ruleColor: subtleRule,
                      onChanged: (v) => setState(() {
                        _acceptedNonAffiliation = v;
                        if (_canProceed) _showTickReminder = false;
                      }),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Action Bar
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _canProceed
                              ? 'Ready — press OK / Enter on Agree & Continue'
                              : (_showTickReminder
                                  ? 'Please tick BOTH boxes above first'
                                  : 'Tick both boxes above to continue'),
                          style: ArgonTypography.captionOf(context).copyWith(
                            fontSize: isTvViewport ? 15 : 11.5,
                            color: _canProceed
                                ? theme.accent
                                : (_showTickReminder ? Colors.amberAccent : theme.textMuted),
                            fontWeight: (_canProceed || _showTickReminder)
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(3),
                        child: _LegalFocusableButton(
                          buttonKey: const Key('terms_accept_continue_btn'),
                          enabled: _canProceed,
                          isTvViewport: isTvViewport,
                          theme: theme,
                          label: 'Agree & Continue',
                          onPressed: _confirmAndContinue,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegalFocusableButton extends StatefulWidget {
  final Key? buttonKey;
  final bool autofocus;
  final bool enabled;
  final bool isTvViewport;
  final ArgonThemeData theme;
  final String label;
  final VoidCallback onPressed;

  const _LegalFocusableButton({
    this.buttonKey,
    this.autofocus = false,
    required this.enabled,
    this.isTvViewport = false,
    required this.theme,
    required this.label,
    required this.onPressed,
  });

  @override
  State<_LegalFocusableButton> createState() => _LegalFocusableButtonState();
}

class _LegalFocusableButtonState extends State<_LegalFocusableButton> {
  bool _focused = false;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA) {
      widget.onPressed();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final focusRingColor = t.isLight ? Colors.black : Colors.white;
    final fillColor = widget.enabled
        ? (_focused ? t.accent : t.textPrimary)
        : t.textPrimary.withValues(alpha: _focused ? 0.24 : 0.14);
    final labelColor = widget.enabled
        ? (_focused ? t.playButtonForeground : t.background)
        : t.textMuted.withValues(alpha: _focused ? 0.95 : 0.65);

    return Focus(
      autofocus: widget.autofocus,
      onKeyEvent: _handleKey,
      onFocusChange: (f) {
        if (mounted) setState(() => _focused = f);
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: ArgonMotion.scaled(const Duration(milliseconds: 140)),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            key: widget.buttonKey,
            duration: ArgonMotion.scaled(const Duration(milliseconds: 160)),
            curve: ArgonMotion.outExpo,
            padding: EdgeInsets.symmetric(
              horizontal: widget.isTvViewport ? 28 : 22,
              vertical: widget.isTvViewport ? 14 : 11,
            ),
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _focused ? focusRingColor : Colors.transparent,
                width: _focused ? 2.8 : 1.0,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: (widget.enabled ? t.accent : focusRingColor)
                            .withValues(alpha: 0.42),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                fontSize: widget.isTvViewport ? 17 : 13.5,
                fontWeight: FontWeight.w800,
                color: labelColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TermsCheckboxRow extends StatefulWidget {
  final Key checkboxKey;
  final bool autofocus;
  final bool value;
  final bool isTvViewport;
  final bool showAttention;
  final String label;
  final ArgonThemeData theme;
  final Color ruleColor;
  final ValueChanged<bool> onChanged;

  const _TermsCheckboxRow({
    required this.checkboxKey,
    this.autofocus = false,
    required this.value,
    this.isTvViewport = false,
    this.showAttention = false,
    required this.label,
    required this.theme,
    required this.ruleColor,
    required this.onChanged,
  });

  @override
  State<_TermsCheckboxRow> createState() => _TermsCheckboxRowState();
}

class _TermsCheckboxRowState extends State<_TermsCheckboxRow> {
  bool _focused = false;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA) {
      widget.onChanged(!widget.value);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final focusRing = theme.isLight ? Colors.black : Colors.white;
    final borderColor = _focused
        ? focusRing
        : (widget.showAttention
            ? Colors.amberAccent
            : (widget.value ? theme.accent.withValues(alpha: 0.65) : widget.ruleColor));
    final borderWidth = _focused ? 2.6 : (widget.value || widget.showAttention ? 1.4 : 0.9);

    return Focus(
      autofocus: widget.autofocus,
      onKeyEvent: _handleKey,
      onFocusChange: (f) {
        if (mounted) setState(() => _focused = f);
      },
      child: GestureDetector(
        key: widget.checkboxKey,
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onChanged(!widget.value),
        child: AnimatedScale(
          scale: _focused ? 1.015 : 1.0,
          duration: ArgonMotion.scaled(const Duration(milliseconds: 140)),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: ArgonMotion.scaled(const Duration(milliseconds: 160)),
            curve: ArgonMotion.outExpo,
            padding: EdgeInsets.symmetric(
              horizontal: widget.isTvViewport ? 14 : 10,
              vertical: widget.isTvViewport ? 12 : 9,
            ),
            decoration: BoxDecoration(
              color: _focused
                  ? theme.accent.withValues(alpha: theme.isLight ? 0.14 : 0.22)
                  : (widget.value
                      ? theme.accent.withValues(alpha: theme.isLight ? 0.08 : 0.12)
                      : theme.surfaceElevated.withValues(alpha: 0.50)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: borderWidth,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: theme.accent.withValues(alpha: 0.28),
                        blurRadius: 16,
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeFocus(
                  child: SizedBox(
                    width: widget.isTvViewport ? 26 : 22,
                    height: widget.isTvViewport ? 26 : 22,
                    child: Checkbox(
                      value: widget.value,
                      onChanged: (v) => widget.onChanged(v ?? false),
                      activeColor: theme.accent,
                      checkColor: theme.playButtonForeground,
                      side: BorderSide(
                        color: _focused ? focusRing : theme.textMuted,
                        width: 1.6,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: widget.isTvViewport ? 15.5 : 12.2,
                      height: 1.38,
                      fontWeight: (widget.value || _focused) ? FontWeight.w600 : FontWeight.w500,
                      color: theme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
