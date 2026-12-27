import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/services/file_open_service.dart';
import '../../core/services/startup_tracker.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/services/update_service.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/downloads/download_manager.dart';
import '../controllers/player_controller.dart';
import '../screens/car_mode_screen.dart';
import '../screens/legal_screen.dart';
import '../tv/tv_shell.dart';
import '../widgets/onboarding/onboarding_modal.dart';
import '../widgets/errors/crash_banner.dart';
import '../widgets/remote/phone_remote_sheet.dart';
import 'desktop_shell.dart';
import 'mobile_shell.dart';

class AdaptiveShell extends StatefulWidget {
  final PlayerController controller;
  final bool enableOnboarding;

  const AdaptiveShell({
    super.key,
    required this.controller,
    this.enableOnboarding = true,
  });

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  bool _drivingPrompted = false;
  bool _isAndroidTv = false;

  @override
  void initState() {
    super.initState();
    DownloadManager.instance.inAppDownloadEvent.addListener(_onDownloadEvent);
    widget.controller.playbackMessageNotifier.addListener(_onPlaybackMessage);
    FileOpenService.instance.incomingPhoneRemoteUri.addListener(_onIncomingPhoneRemote);
    _detectAndroidTv();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupTracker().recordFirstFrame();
      StartupTracker().recordInteractive();
      UpdateService.scheduleDeferredCheck(context);
      SystemIntegrationService.instance.syncFunNotificationsSchedule(
        onDesktopNotify: (msg) {
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
          );
        },
      );
      _checkDrivingMode();
      _ensureAndroidStartupPermissions();
      if (mounted && widget.enableOnboarding) {
        final s = AppSettings();
        if (!s.hasCompletedOnboarding && !s.hasAcceptedTerms) {
          // Unified first-run flow: Logo pop-in -> Username -> Terms & Conditions -> Permissions -> Vibe
          _maybeShowPostTermsOnboarding();
        } else {
          final showedTerms = TermsAgreementDialog.showIfNeeded(
            context,
            onAccepted: () {
              if (mounted) {
                setState(() {});
                _maybeShowPostTermsOnboarding();
              }
            },
          );
          if (!showedTerms) {
            _maybeShowPostTermsOnboarding();
          }
        }
      }
    });
  }

  Future<void> _maybeShowPostTermsOnboarding() async {
    if (!mounted || !widget.enableOnboarding) return;
    const isBuiltTv = bool.fromEnvironment('ARGON_TV');
    bool isTv = _isAndroidTv || AppSettings().tvModeEnabled || isBuiltTv;
    if (!isTv && !Platform.environment.containsKey('FLUTTER_TEST')) {
      isTv = await SystemIntegrationService.instance.isAndroidTv();
    }
    if (!mounted) return;
    if (isTv) {
      // TV uses TvModeChooserOverlay as its dedicated first-run experience
      // instead of the touch/desktop OnboardingModal.
      if (!AppSettings().hasCompletedOnboarding) {
        AppSettings().setHasCompletedOnboarding(true);
      }
      if (!AppSettings().v3PermissionsPrompted) {
        AppSettings().setV3PermissionsPrompted(true);
      }
      setState(() {});
      return;
    }
    OnboardingModal.showIfNeeded(context, widget.controller);
  }

  @override
  void dispose() {
    DownloadManager.instance.inAppDownloadEvent.removeListener(_onDownloadEvent);
    widget.controller.playbackMessageNotifier.removeListener(_onPlaybackMessage);
    FileOpenService.instance.incomingPhoneRemoteUri.removeListener(_onIncomingPhoneRemote);
    super.dispose();
  }

  void _onIncomingPhoneRemote() {
    final uri = FileOpenService.instance.incomingPhoneRemoteUri.value;
    if (!mounted || uri == null || uri.isEmpty) return;
    FileOpenService.instance.incomingPhoneRemoteUri.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      PhoneRemoteSheet.show(
        context,
        controller: widget.controller,
        startInControllerMode: true,
      );
    });
  }

  void _onPlaybackMessage() {
    final msg = widget.controller.playbackMessageNotifier.value;
    if (!mounted || msg == null || msg.isEmpty) return;
    final isOffline = msg.toLowerCase().contains('offline mode');
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.clearSnackBars();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: Duration(seconds: isOffline ? 6 : 4),
        action: isOffline
            ? SnackBarAction(
                label: 'Go Online',
                onPressed: () {
                  AppSettings().setOfflineMode(false);
                  final cur = widget.controller.currentTrack;
                  if (cur != null) {
                    widget.controller.playTrackItem(cur);
                  }
                },
              )
            : null,
      ),
    );
  }

  void _onDownloadEvent() {
    final msg = DownloadManager.instance.inAppDownloadEvent.value;
    if (!mounted || msg == null || msg.isEmpty) return;
    if (msg.startsWith('Paused ') || msg.startsWith('Download failed ') || msg.endsWith('downloaded!')) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.clearSnackBars();
      messenger?.showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
      );
    }
  }

  Future<void> _detectAndroidTv() async {
    final isTv = await SystemIntegrationService.instance.isAndroidTv();
    if (mounted && isTv != _isAndroidTv) {
      setState(() => _isAndroidTv = isTv);
    }
  }

  Future<void> _ensureAndroidStartupPermissions() async {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final current = await SystemIntegrationService.instance.checkPermissions();
    final hasStorage = current['storage'] == true;
    final hasNotif = current['notifications'] == true;
    if (!hasStorage || !hasNotif) {
      final res = await SystemIntegrationService.instance.requestPermissions();
      if (res['notifications'] == true) {
        await SystemIntegrationService.instance.syncFunNotificationsSchedule();
      }
    }
  }

  Future<void> _checkDrivingMode() async {
    if (_drivingPrompted || !AppSettings().carModeAutoDetect) return;
    final status = await SystemIntegrationService.instance.detectDrivingMode();
    if (!mounted || status['isDriving'] != true) return;
    _drivingPrompted = true;
    final dev = status['deviceName']?.toString() ?? '';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          dev.isNotEmpty
              ? 'Car Audio detected ($dev). Switch to Car Mode?'
              : 'Driving mode detected. Open Car Mode?',
        ),
        action: SnackBarAction(
          label: 'Car Mode',
          onPressed: () => CarModeScreen.show(context, widget.controller, deviceName: dev),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CrashBanner(
      child: ListenableBuilder(
        listenable: AppSettings(),
        builder: (context, _) {
          const isBuiltTv = bool.fromEnvironment('ARGON_TV');
          if (_isAndroidTv || AppSettings().tvModeEnabled || isBuiltTv) {
            return TvShell(
              controller: widget.controller,
              showFirstRunChooser: widget.enableOnboarding &&
                  AppSettings().hasAcceptedTerms &&
                  !Platform.environment.containsKey('FLUTTER_TEST'),
              onExitTvMode: (_isAndroidTv || isBuiltTv)
                  ? null
                  : () => AppSettings().setTvModeEnabled(false),
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              // Responsive adaptive layout breakpoint:
              // Keep phones (shortestSide < 600dp) in MobileShell across BOTH portrait & landscape
              // so rotating for fullscreen landscape music video never unmounts MobileShell/FullscreenNowPlaying.
              // Tablets and desktop windows (>= 650px width on desktop, shortestSide >= 600dp on mobile) use DesktopShell.
              final useMobileShell = (Platform.isAndroid || Platform.isIOS)
                  ? constraints.biggest.shortestSide < 600
                  : constraints.maxWidth < 650;
              final shell = useMobileShell
                  ? MobileShell(controller: widget.controller)
                  : DesktopShell(controller: widget.controller);
              if (!AppSettings().offlineMode) {
                return shell;
              }
              return Column(
                children: [
                  Material(
                    color: const Color(0xFF2B1C0E),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.cloud_off_rounded, size: 16, color: Color(0xFFF5B74F)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Offline Mode is ON — streaming is paused',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFF5B74F),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => AppSettings().setOfflineMode(false),
                              child: const Text(
                                'Go Online',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: shell),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
