import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_pill_switch.dart';
import '../../../domain/auth/youtube_auth_service.dart';
import '../../../domain/downloads/download_manager.dart';
import '../../../domain/models/quality_tier.dart';
import '../../../domain/providers/lossless_module_service.dart';
import '../../../domain/providers/qobuz_tidal_auth_service.dart';
import '../../controllers/player_controller.dart';

/// Convenience entry point used from Home/Library/Settings quick shortcuts.
void showLosslessSourcesSheet(BuildContext context, {PlayerController? controller}) {
  LosslessSourcesCard.showLosslessSourcesScreen(context, controller: controller);
}

/// Displays the clean **Lossless Sources** control card (Master "Lossless Audio"
/// switch + "Playback Provider Order" row opening the drag-reorderable sheet),
/// modeled closely after modern high-res streaming source priority controls.
class LosslessSourcesCard extends StatelessWidget {
  final PlayerController? controller;
  final bool isTvMode;

  const LosslessSourcesCard({
    super.key,
    this.controller,
    this.isTvMode = false,
  });

  static void showLosslessSourcesScreen(
    BuildContext context, {
    PlayerController? controller,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LosslessSourcesScreen(controller: controller),
      ),
    );
  }

  static Future<void> showPlaybackProviderOrderSheet(
    BuildContext context, {
    PlayerController? controller,
  }) {
    final theme = ArgonTheme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.82,
          maxWidth: 560,
        ),
        decoration: BoxDecoration(
          color: theme.backgroundSecondary,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: _PlaybackProviderOrderSheetBody(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final modService = LosslessModuleService.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, modService]),
      builder: (context, _) {
        final summary = settings.playbackProviderSummary(modService.modules);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card 1: Master Lossless Audio Switch
            Container(
              decoration: BoxDecoration(
                color: theme.surfaceCard.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: theme.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: theme.accent, width: 1.5),
                          ),
                          child: Text(
                            'HQ',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: theme.accent,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lossless Audio',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Fallback to standard stream',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ArgonPillSwitch(
                      key: const Key('lossless_sources_master_switch'),
                      value: settings.losslessModulesEnabled,
                      activeColor: theme.accent,
                      onChanged: (val) {
                        settings.setLosslessModulesEnabled(val);
                        if (controller != null) {
                          unawaited(controller!.reloadCurrentTrackForQualityChange());
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Card 2: Playback Provider Order trigger
            InkWell(
              key: const Key('playback_provider_order_button'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => showPlaybackProviderOrderSheet(context, controller: controller),
              child: Container(
                decoration: BoxDecoration(
                  color: theme.surfaceCard.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.borderSubtle),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Icon(
                        Icons.swap_vert_rounded,
                        color: theme.textSecondary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Playback Provider Order',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.textMuted,
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QobuzTidalAccountsSection extends StatefulWidget {
  const _QobuzTidalAccountsSection();

  @override
  State<_QobuzTidalAccountsSection> createState() => _QobuzTidalAccountsSectionState();
}

class _QobuzTidalAccountsSectionState extends State<_QobuzTidalAccountsSection> {
  final _auth = QobuzTidalAuthService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_auth.init());
  }

  Future<void> _showTidalLoginDialog() async {
    final tokenCtrl = TextEditingController();
    final countryCtrl = TextEditingController(text: 'US');
    String? errorMsg;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final theme = ArgonTheme.of(ctx);
          return AlertDialog(
            backgroundColor: theme.surfaceCard,
            title: Text('Sign in to Tidal Lossless', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter your Tidal OAuth2 Bearer access token. ArgonMusic verifies your active Tidal Lossless / Hi-Res subscription directly with api.tidal.com.',
                  style: TextStyle(fontSize: 12, color: theme.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Tidal OAuth Access Token',
                    labelStyle: TextStyle(color: theme.textSecondary),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: countryCtrl,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Country Code (e.g. US, IN, GB)',
                    labelStyle: TextStyle(color: theme.textSecondary),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errorMsg!, style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDlg(() {
                          busy = true;
                          errorMsg = null;
                        });
                        final res = await _auth.signInTidal(
                          accessToken: tokenCtrl.text,
                          countryCode: countryCtrl.text.trim().isEmpty ? 'US' : countryCtrl.text.trim(),
                        );
                        if (!ctx.mounted) return;
                        if (res.ok) {
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                          }
                        } else {
                          setDlg(() {
                            busy = false;
                            errorMsg = res.message;
                          });
                        }
                      },
                child: Text(busy ? 'Verifying...' : 'Sign In'),
              ),
            ],
          );
        },
      ),
    );
    tokenCtrl.dispose();
    countryCtrl.dispose();
  }

  Future<void> _showQobuzLoginDialog() async {
    final appIdCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    String? errorMsg;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final theme = ArgonTheme.of(ctx);
          return AlertDialog(
            backgroundColor: theme.surfaceCard,
            title: Text('Sign in to Qobuz Hi-Res', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sign in with your own Qobuz Hi-Res / Studio account. ArgonMusic checks your active lossless entitlement before unlocking FLAC playback.',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: appIdCtrl,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'Qobuz App ID',
                      labelStyle: TextStyle(color: theme.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tokenCtrl,
                    obscureText: true,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'User Auth Token (optional if using email)',
                      labelStyle: TextStyle(color: theme.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: emailCtrl,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'Qobuz Email',
                      labelStyle: TextStyle(color: theme.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: true,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'Qobuz Password',
                      labelStyle: TextStyle(color: theme.textSecondary),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(errorMsg!, style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDlg(() {
                          busy = true;
                          errorMsg = null;
                        });
                        final res = await _auth.signInQobuz(
                          appId: appIdCtrl.text,
                          userAuthToken: tokenCtrl.text,
                          email: emailCtrl.text,
                          passwordMd5OrPlain: passwordCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        if (res.ok) {
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                          }
                        } else {
                          setDlg(() {
                            busy = false;
                            errorMsg = res.message;
                          });
                        }
                      },
                child: Text(busy ? 'Verifying...' : 'Sign In'),
              ),
            ],
          );
        },
      ),
    );
    appIdCtrl.dispose();
    emailCtrl.dispose();
    passwordCtrl.dispose();
    tokenCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return ListenableBuilder(
      listenable: _auth,
      builder: (context, _) {
        Widget accountCard({
          required String title,
          required String badge,
          required Color color,
          required bool signedIn,
          required bool entitled,
          required String? user,
          required String? tier,
          required VoidCallback onSignIn,
          required VoidCallback onSignOut,
        }) {
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: entitled ? color.withValues(alpha: 0.55) : theme.borderSubtle,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      badge,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        signedIn
                            ? '${user ?? 'Connected'} Â· ${tier ?? 'Account'} ${entitled ? '(Lossless Active)' : '(No Lossless Plan)'}'
                            : 'Sign in with your own lossless subscription',
                        style: TextStyle(
                          fontSize: 12,
                          color: entitled ? const Color(0xFF10B981) : theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (signedIn)
                  OutlinedButton(
                    onPressed: onSignOut,
                    child: const Text('Sign Out', style: TextStyle(fontSize: 12)),
                  )
                else
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: color),
                    onPressed: onSignIn,
                    child: const Text('Log In', style: TextStyle(fontSize: 12, color: Colors.white)),
                  ),
              ],
            ),
          );
        }

        return Column(
          children: [
            accountCard(
              title: 'Tidal Lossless',
              badge: 'TDL',
              color: const Color(0xFF0EA5E9),
              signedIn: _auth.isTidalSignedIn,
              entitled: _auth.isTidalLosslessEntitled,
              user: _auth.tidalDisplayName,
              tier: _auth.tidalSubscriptionTier,
              onSignIn: _showTidalLoginDialog,
              onSignOut: _auth.signOutTidal,
            ),
            const SizedBox(height: 10),
            accountCard(
              title: 'Qobuz Hi-Res',
              badge: 'QBZ',
              color: const Color(0xFF6366F1),
              signedIn: _auth.isQobuzSignedIn,
              entitled: _auth.isQobuzLosslessEntitled,
              user: _auth.qobuzDisplayName,
              tier: _auth.qobuzSubscriptionTier,
              onSignIn: _showQobuzLoginDialog,
              onSignOut: _auth.signOutQobuz,
            ),
            const SizedBox(height: 10),
            _buildArgonHiResDirectCard(context),
          ],
        );
      },
    );
  }

  Widget _buildArgonHiResDirectCard(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final modService = LosslessModuleService.instance;
    final existing = modService.modules
        .where((m) => m.id == 'argon_hires_direct')
        .firstOrNull;
    final isConfigured = existing != null && existing.enabled;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isConfigured
              ? const Color(0xFF10B981).withValues(alpha: 0.55)
              : theme.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Text(
                'HRS',
                style: TextStyle(
                  color: Color(0xFF10B981),
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Argon Hi-Res Direct (Addon)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isConfigured
                      ? 'Active · ${existing.baseUrl}'
                      : 'Connect a video-ID /api/v1/stream/lossless Hi-Res FLAC addon server',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isConfigured ? const Color(0xFF10B981) : theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
            onPressed: () async {
              final urlCtrl = TextEditingController(
                text: existing?.baseUrl ?? 'https://data.kouzu.in',
              );
              final keyCtrl = TextEditingController(text: existing?.apiKey ?? '');
              await showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: theme.surfaceCard,
                  title: Text(
                    'Configure Argon Hi-Res Direct',
                    style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold),
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enter your /api/v1/stream/lossless or manifest.json Hi-Res FLAC addon server URL and optional API key.',
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: urlCtrl,
                        style: TextStyle(color: theme.textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Server Base URL',
                          labelStyle: TextStyle(color: theme.textSecondary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: keyCtrl,
                        obscureText: true,
                        style: TextStyle(color: theme.textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'API Key / Bearer Token (Optional)',
                          labelStyle: TextStyle(color: theme.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
                    ),
                    FilledButton(
                      onPressed: () {
                        final rawUrl = urlCtrl.text.trim();
                        if (rawUrl.isNotEmpty) {
                          modService.removeModule('argon_hires_direct');
                          modService.addModule(
                            id: 'argon_hires_direct',
                            name: 'Argon Hi-Res Direct',
                            baseUrl: LosslessModuleService.normalizeBaseUrl(rawUrl),
                            apiKey: keyCtrl.text.trim().isEmpty ? null : keyCtrl.text.trim(),
                            description: 'Direct Hi-Res FLAC streaming addon',
                          );
                          unawaited(AppSettings().saveToFile());
                          if (mounted) setState(() {});
                        }
                        Navigator.of(ctx).pop();
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
              );
              urlCtrl.dispose();
              keyCtrl.dispose();
            },
            child: Text(
              isConfigured ? 'Edit' : 'Setup',
              style: const TextStyle(fontSize: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class LosslessSourcesScreen extends StatelessWidget {
  final PlayerController? controller;

  const LosslessSourcesScreen({super.key, this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final modService = LosslessModuleService.instance;

    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: theme.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Quality & sources',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: theme.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([settings, modService, DownloadManager.instance]),
          builder: (context, _) {
            final currentQuality = settings.wiFiQuality;
            final isLosslessSel = currentQuality == AudioQualityTier.lossless ||
                currentQuality == AudioQualityTier.ultra;
            final isHighSel = currentQuality == AudioQualityTier.high;
            final isAutoSel = !isLosslessSel && !isHighSel;

            Widget qualityPill(String label, bool active, VoidCallback onTap) {
              return Expanded(
                child: GestureDetector(
                  onTap: onTap,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: active ? theme.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: active ? theme.playButtonForeground : theme.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Quality Segmented Card (Wave-inspired)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: theme.background.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Row(
                            children: [
                              qualityPill('Automatic', isAutoSel, () {
                                settings.setWiFiQuality(AudioQualityTier.medium);
                                settings.setCellularQuality(AudioQualityTier.medium);
                                controller?.reloadCurrentTrackForQualityChange();
                              }),
                              qualityPill('High', isHighSel, () {
                                settings.setWiFiQuality(AudioQualityTier.high);
                                controller?.reloadCurrentTrackForQualityChange();
                              }),
                              qualityPill('Lossless', isLosslessSel, () {
                                settings.setWiFiQuality(AudioQualityTier.lossless);
                                settings.setLosslessModulesEnabled(true);
                                controller?.reloadCurrentTrackForQualityChange();
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isLosslessSel
                              ? 'ArgonMusic searches for lossless FLAC audio first (Qobuz, Local, Monochrome). If none is found, it plays a high-quality compressed version.'
                              : (isHighSel
                                  ? 'Streams up to 320 kbps high-bitrate audio with minimal data overhead.'
                                  : 'Adapts quality automatically to your connection and source order.'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // SOURCE ORDER Section (Inline Drag-Reorderable)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'SOURCE ORDER',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: theme.textMuted,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: Text(
                            'Within each quality, ArgonMusic follows your source order. Lossless searches all active lossless sources first; outside Wi-Fi, lossless can be restricted to files on this device.',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                        _PlaybackProviderOrderSheetBody(
                          controller: controller,
                          embedded: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // PREFERENCES Section (Wave-inspired)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'PREFERENCES',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: theme.textMuted,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Lossless only on Wi-Fi',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: theme.textPrimary,
                                  ),
                                ),
                              ),
                              ArgonPillSwitch(
                                key: const Key('lossless_only_on_wifi_switch'),
                                value: settings.losslessOnlyOnWifi,
                                activeColor: theme.accent,
                                onChanged: settings.setLosslessOnlyOnWifi,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: theme.borderSubtle),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Allow alternative source',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: theme.textPrimary,
                                  ),
                                ),
                              ),
                              ArgonPillSwitch(
                                key: const Key('allow_alternative_source_switch'),
                                value: settings.allowAlternativeSource,
                                activeColor: theme.accent,
                                onChanged: settings.setAllowAlternativeSource,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  LosslessSourcesCard(controller: controller),
                  const SizedBox(height: 24),
                  Text(
                    'Lossless Streaming Accounts (Addons)',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Optionally sign in with your own Qobuz or Tidal subscription for personal lossless streaming.',
                    style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  const _QobuzTidalAccountsSection(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PlaybackProviderOrderSheetBody extends StatefulWidget {
  final PlayerController? controller;
  final bool embedded;

  const _PlaybackProviderOrderSheetBody({
    this.controller,
    this.embedded = false,
  });

  @override
  State<_PlaybackProviderOrderSheetBody> createState() =>
      _PlaybackProviderOrderSheetBodyState();
}

class _PlaybackProviderOrderSheetBodyState
    extends State<_PlaybackProviderOrderSheetBody> {
  final AppSettings _settings = AppSettings();
  final LosslessModuleService _modService = LosslessModuleService.instance;

  void _onReorder(List<String> currentOrder, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final updated = List<String>.from(currentOrder);
    final moved = updated.removeAt(oldIndex);
    updated.insert(newIndex, moved);
    _settings.setPlaybackProviderOrder(updated);
    if (widget.controller != null) {
      unawaited(widget.controller!.reloadCurrentTrackForQualityChange());
    }
  }

  ({
    String title,
    String subtitle,
    IconData icon,
    Color badgeColor,
    String badgeText,
    String? pillLabel,
    Color? pillColor,
    bool enabled,
    bool hasToggle,
    ValueChanged<bool>? onToggle,
  }) _describeEntry(String key, Map<String, LosslessModuleSource> modById) {
    if (key == 'downloads') {
      final count = DownloadManager.instance.completedTasks.length;
      return (
        title: 'Downloads',
        subtitle: count == 1
            ? '1 song downloaded in ArgonMusic'
            : '$count songs downloaded in ArgonMusic',
        icon: Icons.download_done_rounded,
        badgeColor: const Color(0xFF10B981),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: _settings.downloadsSourceEnabled,
        hasToggle: true,
        onToggle: (v) => _settings.setDownloadsSourceEnabled(v),
      );
    }
    if (key == 'local') {
      final folderCount = _settings.libraryFolders.length;
      return (
        title: 'Local files',
        subtitle: folderCount > 0
            ? '$folderCount folder${folderCount == 1 ? '' : 's'} · FLAC / WAV / ALAC / CUE'
            : 'Bit-exact FLAC / WAV / ALAC on device',
        icon: Icons.folder_rounded,
        badgeColor: const Color(0xFF4B7BFF),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: _settings.localLibraryEnabled,
        hasToggle: true,
        onToggle: (v) {
          _settings.setLocalLibraryEnabled(v);
          _modService.clearCache();
        },
      );
    }
    if (key == 'jiosaavn') {
      return (
        title: 'JioSaavn',
        subtitle: 'AAC up to 320 kbps · Indian & Global',
        icon: Icons.graphic_eq_rounded,
        badgeColor: const Color(0xFF1BB79B),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: _settings.jiosaavnEnabled,
        hasToggle: true,
        onToggle: (v) {
          _settings.setJiosaavnEnabled(v);
          if (widget.controller != null) {
            unawaited(widget.controller!.reloadCurrentTrackForQualityChange());
          }
        },
      );
    }
    if (key == AppSettings.fallbackOnlineProviderId) {
      final signedIn = YouTubeAuthService().isAuthenticated;
      return (
        title: 'Standard Online Catalog',
        subtitle: signedIn ? 'Account connected · Lossy fallback' : 'No account connected · Always available',
        icon: Icons.play_arrow_rounded,
        badgeColor: const Color(0xFFE11D2E),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: true,
        hasToggle: false,
        onToggle: null,
      );
    }

    final modId = key.startsWith('mod:') ? key.substring(4) : key;
    final mod = modById[modId];
    if (mod == null) {
      return (
        title: modId,
        subtitle: 'Lossless addon',
        icon: Icons.extension_rounded,
        badgeColor: const Color(0xFF5D6B2A),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: false,
        hasToggle: false,
        onToggle: null,
      );
    }

    if (mod.id == 'com.igameten10.qobuz') {
      return (
        title: 'Qobuz',
        subtitle: 'FLAC · Hi-Res · Lossless',
        icon: Icons.high_quality_rounded,
        badgeColor: const Color(0xFF2563EB),
        badgeText: 'Q',
        pillLabel: 'Hi-Res',
        pillColor: const Color(0xFF10B981),
        enabled: mod.enabled,
        hasToggle: true,
        onToggle: (v) {
          _modService.setModuleEnabled(mod.id, v);
          _settings.setQobuzEnabled(v);
          _settings.persistExternalAddons();
          if (widget.controller != null) {
            unawaited(widget.controller!.reloadCurrentTrackForQualityChange());
          }
        },
      );
    }
    if (mod.id == 'org.monochrome.music') {
      return (
        title: 'Monochrome',
        subtitle: 'Hi-Res FLAC up to 24-bit / 192 kHz',
        icon: Icons.graphic_eq_rounded,
        badgeColor: const Color(0xFF1A1B1E),
        badgeText: '',
        pillLabel: 'FLAC',
        pillColor: const Color(0xFF38BDF8),
        enabled: mod.enabled,
        hasToggle: true,
        onToggle: (v) {
          _modService.setModuleEnabled(mod.id, v);
          _settings.persistExternalAddons();
        },
      );
    }
    if (mod.id == 'in.kouzu.data.muzo') {
      final hasKey = (mod.apiKey ?? '').trim().isNotEmpty;
      return (
        title: 'Muzo Data',
        subtitle: hasKey ? 'Key configured · Lossless FLAC' : 'Configure key for priority FLAC',
        icon: Icons.album_rounded,
        badgeColor: const Color(0xFF635BFF),
        badgeText: '',
        pillLabel: hasKey ? 'Ready' : 'Requires key',
        pillColor: hasKey ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        enabled: mod.enabled,
        hasToggle: true,
        onToggle: (v) {
          _modService.setModuleEnabled(mod.id, v);
          _settings.persistExternalAddons();
        },
      );
    }
    if (mod.id == 'archive_org_flac') {
      return (
        title: 'Internet Archive Open FLAC',
        subtitle: 'Open public-domain & live concert FLAC',
        icon: Icons.library_music_rounded,
        badgeColor: const Color(0xFF3E6347),
        badgeText: '',
        pillLabel: null,
        pillColor: null,
        enabled: mod.enabled,
        hasToggle: true,
        onToggle: (v) {
          _modService.setModuleEnabled(mod.id, v);
          _settings.persistExternalAddons();
        },
      );
    }

    final cleanName = mod.name.trim();
    final letter = cleanName.isNotEmpty ? cleanName[0].toUpperCase() : 'M';
    final sub = mod.isSubsonic
        ? 'OpenSubsonic / Navidrome FLAC server'
        : 'HTTP Addon · ${mod.baseUrl.replaceFirst(RegExp(r'^https?://'), '')}';

    return (
      title: cleanName,
      subtitle: sub,
      icon: mod.isSubsonic ? Icons.dns_rounded : Icons.extension_rounded,
      badgeColor: const Color(0xFF53661A),
      badgeText: mod.isSubsonic ? '' : letter,
      pillLabel: null,
      pillColor: null,
      enabled: mod.enabled,
      hasToggle: true,
      onToggle: (v) {
        _modService.setModuleEnabled(mod.id, v);
        _settings.persistExternalAddons();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_settings, _modService]),
      builder: (context, _) {
        final modById = {for (final m in _modService.modules) m.id: m};
        final order = _settings.effectivePlaybackProviderOrder(_modService.modules);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.embedded) ...[
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 8),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Playback Provider Order',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: theme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Drag a handle to change priority. Songs play from the first available active source.',
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Flexible(
              fit: widget.embedded ? FlexFit.loose : FlexFit.loose,
              child: ReorderableListView.builder(
                shrinkWrap: true,
                physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
                buildDefaultDragHandles: false,
                padding: EdgeInsets.fromLTRB(widget.embedded ? 10 : 16, 4, widget.embedded ? 10 : 16, widget.embedded ? 12 : 24),
                itemCount: order.length,
                onReorder: (oldIndex, newIndex) =>
                    _onReorder(order, oldIndex, newIndex),
                proxyDecorator: (child, index, animation) => Material(
                  color: Colors.transparent,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(18),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  final key = order[index];
                  final info = _describeEntry(key, modById);

                  return Container(
                    key: ValueKey('provider_order_$key'),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: widget.embedded ? 0.45 : 0.85),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              color: theme.textMuted,
                              size: 20,
                            ),
                          ),
                        ),
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: info.badgeColor,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Center(
                            child: info.badgeText.isNotEmpty
                                ? Text(
                                    info.badgeText,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  )
                                : Icon(
                                    info.icon,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      info.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (info.pillLabel != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: (info.pillColor ?? theme.accent).withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: (info.pillColor ?? theme.accent).withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: Text(
                                        info.pillLabel!,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: info.pillColor ?? theme.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                info.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (info.hasToggle && info.onToggle != null) ...[
                          const SizedBox(width: 8),
                          ArgonPillSwitch(
                            value: info.enabled,
                            activeColor: theme.accent,
                            onChanged: info.onToggle!,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
