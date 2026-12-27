import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'core/database/app_database.dart';
import 'core/l10n/app_localizations.dart';
import 'core/services/crash_logger.dart';
import 'core/services/performance_manager.dart';
import 'core/services/queue_persistence_manager.dart';
import 'core/services/rust_service.dart';
import 'core/services/startup_tracker.dart';
import 'core/settings/app_settings.dart';
import 'core/theme/argon_theme.dart';
import 'core/theme/argon_typography.dart';
import 'core/theme/dynamic_theme_service.dart';
import 'core/platform/desktop_widget_service.dart';
import 'core/platform/windows_integration_service.dart';
import 'core/services/file_open_service.dart';
import 'domain/auth/youtube_auth_service.dart';
import 'domain/auth/youtube_library_sync_service.dart';
import 'domain/cast/cast_service.dart';
import 'domain/downloads/download_manager.dart';
import 'domain/providers/lossless_module_service.dart';
import 'domain/providers/monochrome_session_service.dart';
import 'domain/services/aislist_filter_service.dart';
import 'domain/services/android_media_session_service.dart';
import 'domain/services/discord_rpc_service.dart';
import 'domain/video/video_stream_resolver.dart';
import 'presentation/controllers/player_controller.dart';
import 'presentation/shell/adaptive_shell.dart';
import 'presentation/widgets/errors/crash_report_screen.dart';
import 'presentation/widgets/errors/rust_init_error_screen.dart';
import 'presentation/widgets/onboarding/startup_splash_overlay.dart';

void main([List<String> args = const []]) {
  runZonedGuarded(() async {
    StartupTracker().recordMilestone('process_start');
    WidgetsFlutterBinding.ensureInitialized();
    // Enable high-refresh-rate (120Hz/165Hz) touch/pointer resampling so fast
    // scrolling aligns cleanly to display vsync without input judder.
    GestureBinding.instance.resamplingEnabled = true;
    // Note: Windows `fvp` (libmdk/FFmpeg) is registered lazily on first video playback
    // via FvpLazyRegistrar to keep startup & audio-only RAM lean.
    FileOpenService.instance.setInitialPathFromArgs(args);
    // Intercept and drop all accessibility channel messages from native engine
    // to keep AccessibilityBridge permanently inert on Windows/desktop, preventing
    // the flutter_windows.dll 0xC0000005 null-parent access violation.
    ServicesBinding.instance.defaultBinaryMessenger.setMessageHandler(
      'flutter/accessibility',
      (ByteData? message) async => null,
    );
    StartupTracker().startStep('crash_logger_init');
    CrashLogger.init();
    StartupTracker().endStep('crash_logger_init');

    // Global safe error boundary to permanently prevent white/gray error screen crashes in release mode
    ErrorWidget.builder = (FlutterErrorDetails details) {
      debugPrint('[FlutterError] Caught by ErrorWidget boundary: ${details.exception}');
      return const ColoredBox(
        color: Color(0xFF0A0E17),
        child: SizedBox.shrink(),
      );
    };

    // Pre-cache persistent directories early so all synchronous flushes work reliably
    try {
      final supportDir = await getApplicationSupportDirectory();
      AppSettings.cachedSupportDirPath = supportDir.path;
      QueuePersistenceManager.cachedBaseDirPath = supportDir.path;
      YouTubeAuthService.setCachedSupportDir(supportDir.path);
      unawaited(MonochromeSessionService.instance.init());
    } catch (e) {
      debugPrint("[Bootstrap] Pre-cache support dir note: $e");
    }

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      AppDatabase.cachedDocumentsDirPath = docsDir.path;
    } catch (e) {
      debugPrint("[Bootstrap] Pre-cache docs dir note: $e");
    }

    // Bounded image cache to enforce Section 2 performance budget (<40 MB images)
    StartupTracker().startStep('image_cache_setup');
    AppPerformanceManager.configurePerformanceLimits();
    StartupTracker().endStep('image_cache_setup');

    Object? rustInitError;
    String? attemptedDllPath;
    StackTrace? rustInitStackTrace;

    // Initialize native Rust core BEFORE runApp
    StartupTracker().startStep('rust_init');
    try {
      await RustService.initialize();
    } catch (e, st) {
      rustInitError = e;
      rustInitStackTrace = st;
      attemptedDllPath = RustService.resolvedDllPath;
      CrashLogger.logError('RUST_INIT', e.toString(), stackTrace: st);
    }
    StartupTracker().endStep('rust_init');

    // Initialize persistent settings on startup
    StartupTracker().startStep('settings_init');
    try {
      await AppSettings().init();
      // Re-apply image cache limits now that persisted Gaming / High Performance mode is loaded
      AppPerformanceManager.configurePerformanceLimits();
      if (AppSettings().hideAiGeneratedSongs) {
        // Defer 1.5 MB blocklist parsing off critical startup path so launch is instant & lean
        Future<void>.delayed(const Duration(seconds: 5), () {
          unawaited(AiSListFilterService.instance.ensureLoaded());
        });
      }
    } catch (e) {
      debugPrint("AppSettings init note: $e");
    }
    StartupTracker().endStep('settings_init');

    // Initialize YouTube Auth state from persistent storage
    StartupTracker().startStep('auth_init');
    try {
      await YouTubeAuthService().init();
    } catch (e) {
      debugPrint("YouTubeAuthService init note: $e");
    }
    StartupTracker().endStep('auth_init');

    // Initialize resilient download manager
    StartupTracker().startStep('downloads_init');
    try {
      await DownloadManager.instance.init();
    } catch (e) {
      debugPrint("DownloadManager init note: $e");
    }
    StartupTracker().endStep('downloads_init');

    runApp(ArgonMusicApp(
      initialRustError: rustInitError,
      attemptedDllPath: attemptedDllPath,
      rustInitStackTrace: rustInitStackTrace,
    ));
  }, (error, stack) {
    CrashLogger.logError('RUN_ZONED_GUARDED_ERROR', error.toString(), stackTrace: stack);
  });
}

class ArgonMusicApp extends StatefulWidget {
  final PlayerController? playerController;
  final Object? initialRustError;
  final String? attemptedDllPath;
  final StackTrace? rustInitStackTrace;

  const ArgonMusicApp({
    super.key,
    this.playerController,
    this.initialRustError,
    this.attemptedDllPath,
    this.rustInitStackTrace,
  });

  @override
  State<ArgonMusicApp> createState() => _ArgonMusicAppState();
}

class _ArgonMusicAppState extends State<ArgonMusicApp>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _settings = AppSettings();
  late final PlayerController _playerController;
  late final bool _ownsController;
  late final AnimationController _resumeFadeCtrl;
  late final Animation<double> _resumeOpacity;
  late final Animation<double> _resumeScale;
  Timer? _autoDayNightTimer;
  Timer? _memoryHygieneTimer;
  bool _wasBackgrounded = false;
  bool _lastAutoIsLight = false;
  Object? _rustError;
  bool _continuedDegraded = false;
  bool _dismissedCrashReport = false;
  bool _shutdownStarted = false;
  DateTime _lastLifecyclePersistAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rustError = widget.initialRustError;
    _ownsController = widget.playerController == null;
    _playerController = widget.playerController ?? PlayerController();
    _resumeFadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
    _resumeOpacity = CurvedAnimation(parent: _resumeFadeCtrl, curve: Curves.easeOutCubic);
    _resumeScale = Tween<double>(begin: 0.985, end: 1.0).animate(
      CurvedAnimation(parent: _resumeFadeCtrl, curve: Curves.easeOutCubic),
    );
    _lastAutoIsLight = _settings.isLightMode();
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _autoDayNightTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        if (!mounted || !_settings.autoThemeByTimeOfDay) return;
        final nowIsLight = _settings.isLightMode();
        if (nowIsLight != _lastAutoIsLight) {
          _lastAutoIsLight = nowIsLight;
          setState(() {});
        }
      });
      // Periodic low-overhead RAM hygiene (every 90s): trims excess raster bitmaps
      // without touching visible frames or animations, keeping long-session RAM flat!
      _memoryHygieneTimer = Timer.periodic(const Duration(seconds: 90), (_) {
        AppPerformanceManager.trimImageCacheIfNeeded(aggressive: false);
      });
    }
    WindowsIntegrationService.instance.attach(playerController: _playerController);
    FileOpenService.instance.attach(_playerController);
    YouTubeLibrarySyncService.instance.bindDatabase(_playerController.database);
    // Register centralized cold-cache purgers so RAM stays ultra-lean (~120-220 MB, never 1 GB)
    AppPerformanceManager.registerCachePurger(() {
      VideoStreamResolver().trimCaches();
      LosslessModuleService.instance.clearCache();
      _playerController.lyricsRepository.clearCache();
    });
    if (!Platform.environment.containsKey('FLUTTER_TEST') && YouTubeAuthService().isAuthenticated) {
      unawaited(YouTubeLibrarySyncService.instance.syncNow(_playerController.database));
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    AppPerformanceManager.trimImageCacheIfNeeded(aggressive: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      DownloadManager.instance.onLifecycleResumed();
      if (_settings.autoThemeByTimeOfDay) {
        final nowIsLight = _settings.isLightMode();
        if (nowIsLight != _lastAutoIsLight) {
          _lastAutoIsLight = nowIsLight;
          if (mounted) setState(() {});
        }
      }
      if (_wasBackgrounded && !_settings.reduceMotion && !Platform.environment.containsKey('FLUTTER_TEST')) {
        _wasBackgrounded = false;
        _resumeFadeCtrl.forward(from: 0.0);
      } else {
        _wasBackgrounded = false;
      }
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      AppPerformanceManager.trimImageCacheIfNeeded(aggressive: true);
    } else if (state == AppLifecycleState.detached) {
      DownloadManager.instance.pauseAllForAppClose();
    }
    if (state == AppLifecycleState.detached ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      final now = DateTime.now();
      if (state == AppLifecycleState.detached ||
          now.difference(_lastLifecyclePersistAt).inMilliseconds >= 1500) {
        _lastLifecyclePersistAt = now;
        _playerController.flushCurrentTrackListeningEvent();
        _playerController.saveQueueState(flushImmediately: true);
        AppSettings().saveToFileSync();
        AppSettings().saveToFile();
        YouTubeAuthService().persistAccountsSync();
        _playerController.database.checkpoint();
      }
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await _performCleanShutdown().timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
    return AppExitResponse.exit;
  }

  Future<void> _performCleanShutdown() async {
    if (_shutdownStarted) return;
    _shutdownStarted = true;
    // Mark clean exit immediately before async teardown so normal window closure
    // NEVER triggers a false "ArgonMusic closed unexpectedly" report on next launch.
    CrashLogger.markCleanExit();
    try {
      await _playerController.flushCurrentTrackListeningEvent();
      _playerController.saveQueueState(flushImmediately: true);
      AppSettings().saveToFileSync();
      await AppSettings().saveToFile();
      YouTubeAuthService().persistAccountsSync();
      await _playerController.database.checkpoint();
    } catch (e) {
      debugPrint("Shutdown saveQueueState note: $e");
    }

    try {
      await DownloadManager.instance.pauseAllForAppClose();
    } catch (e) {
      debugPrint("Shutdown pauseAllForAppClose note: $e");
    }

    try {
      await VideoStreamResolver().closeServer();
    } catch (e) {
      debugPrint("Shutdown VideoStreamResolver note: $e");
    }

    try {
      await LosslessModuleService.instance.closeProxy();
    } catch (e) {
      debugPrint("Shutdown LosslessModuleService proxy note: $e");
    }

    try {
      await CastService.instance.disposeServer();
    } catch (_) {}

    try {
      DesktopWidgetService.instance.detach();
      WindowsIntegrationService.instance.detach();
      FileOpenService.instance.detach();
      DiscordRpcService().disconnect();
    } catch (e) {
      debugPrint("Shutdown discord disconnect note: $e");
    }

    try {
      _playerController.sleepTimer.cancel();
      if (_ownsController) {
        _playerController.dispose();
      } else {
        _playerController.stop();
      }
    } catch (e) {
      debugPrint("Shutdown playerController note: $e");
    }
  }

  @override
  void dispose() {
    _autoDayNightTimer?.cancel();
    _memoryHygieneTimer?.cancel();
    _resumeFadeCtrl.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _performCleanShutdown();
    super.dispose();
  }

  int? _lastNotifiedAccent;
  int? _lastNotifiedSurface;

  void _syncAndroidNotificationTheme(ArgonThemeData theme) {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final acc = theme.accent.toARGB32();
    final surf = theme.notificationColor.toARGB32();
    if (_lastNotifiedAccent == acc && _lastNotifiedSurface == surf) return;
    _lastNotifiedAccent = acc;
    _lastNotifiedSurface = surf;
    AndroidMediaSessionService().updateThemeColors(
      accentColor: acc,
      surfaceColor: surf,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_settings, DynamicThemeService()]),
      builder: (context, _) {
        final baseDark = ArgonTheme.resolveTheme(settings: _settings, isLightOverride: false);
        final baseLight = ArgonTheme.resolveTheme(settings: _settings, isLightOverride: true);
        final currentTheme = ArgonTheme.resolveTheme(settings: _settings, context: context);
        _syncAndroidNotificationTheme(currentTheme);

        final themeAnimDuration = _settings.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 320);

        return AnimatedArgonTheme(
          theme: currentTheme,
          uiLayoutSignature: _settings.uiLayoutSignature,
          duration: themeAnimDuration,
          curve: Curves.easeInOutCubic,
          child: MaterialApp(
            title: 'ArgonMusic',
            debugShowCheckedModeBanner: false,
            themeMode: _settings.materialThemeMode,
            theme: baseLight.toMaterialTheme(),
            darkTheme: baseDark.toMaterialTheme(),
            themeAnimationDuration: themeAnimDuration,
            themeAnimationCurve: Curves.easeInOutCubic,
            builder: (context, child) {
              // Respect Auto by Time of Day (07:00-19:00 Light / 19:00-07:00 Dark) as well as Dark/Light/System
              final isLight = _settings.isLightMode(context);
              final resolvedTheme = ArgonTheme.resolveTheme(
                settings: _settings,
                context: context,
                isLightOverride: isLight,
              );
              return ExcludeSemantics(
                excluding: true,
                child: AnimatedArgonTheme(
                  theme: resolvedTheme,
                  uiLayoutSignature: _settings.uiLayoutSignature,
                  duration: themeAnimDuration,
                  curve: Curves.easeInOutCubic,
                  child: Builder(
                    builder: (innerCtx) {
                      final animTheme = ArgonTheme.of(innerCtx);
                      final content = Directionality(
                        textDirection: AppL10n.isRtl(_settings.appLanguage)
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: StartupLogoOverlay(
                          child: child ?? const SizedBox.shrink(),
                        ),
                      );
                      // Keep widget topology stable across app resume animations so
                      // StartupLogoOverlay and child navigators are never unmounted/recreated.
                      return ColoredBox(
                        color: animTheme.background,
                        child: DefaultTextStyle(
                          style: TextStyle(
                            color: animTheme.textPrimary,
                            fontFamily: ArgonTypography.fontFamily,
                            fontSize: 14,
                          ),
                          child: FadeTransition(
                            opacity: _resumeOpacity,
                            child: ScaleTransition(
                              scale: _resumeScale,
                              child: content,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
            home: (_rustError != null && !_continuedDegraded)
              ? RustInitErrorScreen(
                  error: _rustError!,
                  attemptedDllPath: widget.attemptedDllPath,
                  stackTrace: widget.rustInitStackTrace,
                  onRetrySuccess: () {
                    setState(() {
                      _rustError = null;
                    });
                  },
                  onContinueDegraded: () {
                    setState(() {
                      _continuedDegraded = true;
                    });
                  },
                )
              : (CrashLogger.previousCrashReport != null && !_dismissedCrashReport)
                  ? CrashReportScreen(
                      report: CrashLogger.previousCrashReport!,
                      onDismiss: () {
                        CrashLogger.acknowledgePreviousCrash();
                        setState(() {
                          _dismissedCrashReport = true;
                        });
                      },
                    )
                  : AdaptiveShell(controller: _playerController),
          ),
        );
      },
    );
  }
}
