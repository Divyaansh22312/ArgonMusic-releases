import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../../../core/services/update_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';

class UpdatePromptDialog extends StatefulWidget {
  final UpdateCheckResult updateResult;
  final http.Client? httpClientOverride;
  final Future<Directory> Function()? tempDirOverride;
  final bool? isAndroidOverride;
  final bool? isWindowsOverride;

  const UpdatePromptDialog({
    super.key,
    required this.updateResult,
    this.httpClientOverride,
    this.tempDirOverride,
    this.isAndroidOverride,
    this.isWindowsOverride,
  });

  @override
  State<UpdatePromptDialog> createState() => _UpdatePromptDialogState();
}

class _UpdatePromptDialogState extends State<UpdatePromptDialog> {
  static const MethodChannel _updaterChannel = MethodChannel('com.argonmusic.app/updater');

  bool _isDownloading = false;
  bool _isAwaitingSystemInstall = false;
  bool _needsInstallPermission = false;
  bool _permissionRefused = false;
  bool _hasPartialDownload = false;

  double _progress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  double _speedBps = 0.0;
  String? _statusText;
  String? _errorMessage;
  File? _verifiedUpdateFile;
  UpdateDownloadCancelToken? _cancelToken;

  bool get _isAndroid => widget.isAndroidOverride ?? Platform.isAndroid;
  bool get _isWindows => widget.isWindowsOverride ?? Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _updaterChannel.setMethodCallHandler(_handleNativeInstallStatus);
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _updaterChannel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _handleNativeInstallStatus(MethodCall call) async {
    if (call.method != 'onInstallStatus' || !mounted) return;
    final args = call.arguments as Map<dynamic, dynamic>?;
    final status = args?['status'] as String?;
    final msg = args?['message'] as String?;
    setState(() {
      switch (status) {
        case 'pending_user_confirmation':
          _isDownloading = false;
          _isAwaitingSystemInstall = true;
          _statusText =
              'Android is showing its own install confirmation dialog. Tap Install/Update on the system prompt to finish.';
          break;
        case 'success':
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _statusText = msg ?? 'Update installed successfully!';
          break;
        case 'incompatible_signature':
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _errorMessage = msg ??
              'This update is signed with a different key than the installed app and cannot be installed.';
          break;
        case 'aborted':
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _statusText = 'Android install confirmation was cancelled.';
          break;
        case 'failed':
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _errorMessage = msg ?? 'Android PackageInstaller failed.';
          break;
      }
    });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    int i = 0;
    double d = bytes.toDouble();
    while (d >= 1024 && i < suffixes.length - 1) {
      d /= 1024;
      i++;
    }
    return '${d.toStringAsFixed(1)} ${suffixes[i]}';
  }

  String _formatSpeed(double bps) {
    if (bps <= 0) return '—';
    return '${_formatBytes(bps.round())}/s';
  }

  Future<void> _startDownloadAndInstall() async {
    final token = UpdateDownloadCancelToken();
    _cancelToken = token;

    setState(() {
      _isDownloading = true;
      _isAwaitingSystemInstall = false;
      _needsInstallPermission = false;
      _permissionRefused = false;
      _errorMessage = null;
      _statusText = 'Connecting to secure HTTPS download...';
    });

    final url = widget.updateResult.downloadUrl;
    final expectedSha = widget.updateResult.sha256;

    if (url == null || expectedSha == null) {
      setState(() {
        _isDownloading = false;
        _errorMessage = 'No valid download binary available for this platform.';
      });
      return;
    }

    try {
      final tempDir = await (widget.tempDirOverride?.call() ?? getTemporaryDirectory());
      final ext = _isWindows ? 'exe' : (_isAndroid ? 'apk' : 'bin');
      final targetFile = File(
        '${tempDir.path}/argon_update_${widget.updateResult.latestVersion}.$ext',
      );
      final partFile = File('${targetFile.path}.part');

      final downloadedFile = await UpdateService.downloadUpdate(
        downloadUrl: url,
        expectedSha256: expectedSha,
        targetFile: targetFile,
        manifest: widget.updateResult.manifest,
        cancelToken: token,
        client: widget.httpClientOverride,
        allowResume: true,
        onProgress: (_, __, ___) {},
        onDetailedProgress: (prog, downloaded, total, bps) {
          if (token.isCancelled || !mounted) return;
          setState(() {
            _progress = prog;
            _downloadedBytes = downloaded;
            _totalBytes = total > 0 ? total : (widget.updateResult.downloadSize ?? 0);
            _speedBps = bps;
            _hasPartialDownload = partFile.existsSync();
            final pct = (prog * 100).toStringAsFixed(0);
            _statusText =
                'Downloading: $pct% (${_formatBytes(downloaded)} / ${_formatBytes(_totalBytes)}) • ${_formatSpeed(bps)}';
          });
        },
      );

      if (token.isCancelled || !mounted) return;

      _verifiedUpdateFile = downloadedFile;
      setState(() {
        _progress = 1.0;
        _hasPartialDownload = false;
        _statusText = 'Signature & SHA-256 verified ✓. Preparing installer...';
      });

      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;

      if (_isWindows) {
        setState(() {
          _statusText = 'Launching silent per-user installer and restarting...';
        });
        await UpdateService.installWindowsUpdate(downloadedFile);
        return;
      }

      if (_isAndroid) {
        await _runAndroidPackageInstaller(downloadedFile);
        return;
      }

      setState(() {
        _isDownloading = false;
        _statusText = 'Verified update saved to ${downloadedFile.path}';
      });
    } on UpdateCancelledException {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _hasPartialDownload = true;
          _statusText = 'Download paused. Tap "Resume Update" to continue where you left off.';
        });
      }
    } on UpdateVerificationException catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _hasPartialDownload = false;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _hasPartialDownload = true;
          _errorMessage = e.toString().replaceFirst('UpdateException: ', '');
        });
      }
    }
  }

  Future<void> _runAndroidPackageInstaller(File apkFile, {bool fromRetry = false}) async {
    final canInstall = await UpdateService.canInstallAndroidPackages();
    if (!canInstall) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _needsInstallPermission = true;
        _permissionRefused = fromRetry;
        _statusText = fromRetry
            ? 'Install permission is still disabled for ArgonMusic.'
            : 'Permission required to install this update inside ArgonMusic.';
      });
      return;
    }

    try {
      setState(() {
        _needsInstallPermission = false;
        _permissionRefused = false;
        _isDownloading = false;
        _isAwaitingSystemInstall = true;
        _statusText =
            'Android is showing its own install confirmation dialog. Tap Install/Update on the system prompt to finish.';
      });
      await UpdateService.installAndroidUpdate(apkFile);
    } on UpdatePermissionDeniedException catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _needsInstallPermission = true;
          _permissionRefused = true;
          _errorMessage = e.message;
        });
      }
    } on UpdateVerificationException catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isAwaitingSystemInstall = false;
          _errorMessage = e.toString().replaceFirst('UpdateException: ', '');
        });
      }
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
  }

  void _skipThisVersion() {
    AppSettings().setSkippedUpdateVersion(widget.updateResult.latestVersion);
    Navigator.of(context).pop();
  }

  void _remindLater() {
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final res = widget.updateResult;
    final isMandatory = res.isMandatory;

    return PopScope(
      canPop: !isMandatory && !_isDownloading,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 490),
          decoration: BoxDecoration(
            color: theme.backgroundSecondary,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isMandatory
                  ? Colors.redAccent.withValues(alpha: 0.6)
                  : theme.accent.withValues(alpha: 0.4),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: (isMandatory ? Colors.redAccent : theme.accent).withValues(alpha: 0.25),
                blurRadius: 30,
                spreadRadius: 2,
              ),
            ],
          ),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Row
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isMandatory ? Colors.redAccent : theme.accent)
                            .withValues(alpha: 0.15),
                      ),
                      child: Icon(
                        isMandatory ? Icons.warning_rounded : Icons.system_update_rounded,
                        color: isMandatory ? Colors.redAccent : theme.accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMandatory ? 'Mandatory Update Required' : 'Update Available',
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: theme.surfaceElevated,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: theme.borderLight),
                                ),
                                child: Text(
                                  'v${res.currentVersion} → v${res.latestVersion}',
                                  style: TextStyle(
                                    color: theme.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (res.downloadSize != null && res.downloadSize! > 0)
                                Text(
                                  _formatBytes(res.downloadSize!),
                                  style: TextStyle(
                                    color: theme.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!isMandatory && !_isDownloading)
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textMuted, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                        tooltip: 'Close',
                      ),
                  ],
                ),
                const SizedBox(height: 18),

                // Mandatory warning banner
                if (isMandatory) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline_rounded, color: Colors.redAccent, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Your installed version (${res.currentVersion}) is below the minimum required version (${res.manifest?.minSupportedVersion ?? res.latestVersion}). An update is required to continue using ArgonMusic.',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Release Notes Box
                Text(
                  "What's New in v${res.latestVersion}",
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 150),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderLight),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      res.releaseNotes.isNotEmpty
                          ? res.releaseNotes
                              .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
                              .replaceAll('**', '')
                          : 'Bug fixes and performance improvements.',
                      style: TextStyle(
                        color: theme.textSecondary,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Android "Install unknown apps" permission explanation + manual fallback
                if (_needsInstallPermission) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.accent.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.verified_user_rounded, color: theme.accent, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _permissionRefused
                                    ? 'Manual Update Instructions'
                                    : 'Allow In-App Update Permission',
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _permissionRefused
                              ? 'Permission to install unknown apps was refused, so ArgonMusic cannot launch the system installer automatically. You can still allow it in Settings, copy the verified download link, or tap "Open download page" yourself.'
                              : 'To update without leaving ArgonMusic, enable "Allow from this source" in Android Settings for ArgonMusic, then return here and tap Continue Install. Android will always show its own final install confirmation.',
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              key: const Key('update_open_unknown_apps_settings'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: theme.accent,
                                foregroundColor: theme.playButtonForeground,
                              ),
                              icon: const Icon(Icons.settings_rounded, size: 16),
                              label: const Text('Allow in Settings'),
                              onPressed: UpdateService.openAndroidInstallPermissionSettings,
                            ),
                            OutlinedButton(
                              key: const Key('update_continue_install_button'),
                              onPressed: () {
                                if (_verifiedUpdateFile != null) {
                                  _runAndroidPackageInstaller(
                                    _verifiedUpdateFile!,
                                    fromRetry: true,
                                  );
                                }
                              },
                              child: const Text('Continue Install'),
                            ),
                            if (!_permissionRefused)
                              TextButton(
                                key: const Key('update_show_manual_fallback'),
                                onPressed: () => setState(() => _permissionRefused = true),
                                child: Text(
                                  'Permission refused? Manual options',
                                  style: TextStyle(color: theme.textMuted, fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                        if (_permissionRefused && res.downloadUrl != null) ...[
                          const SizedBox(height: 10),
                          Divider(color: theme.borderSubtle),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('update_copy_download_link'),
                                icon: const Icon(Icons.copy_rounded, size: 16),
                                label: const Text('Copy download link'),
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: res.downloadUrl!));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Download link copied to clipboard.'),
                                      ),
                                    );
                                  }
                                },
                              ),
                              OutlinedButton.icon(
                                key: const Key('update_manual_open_download_page'),
                                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                label: const Text('Open download page'),
                                onPressed: () =>
                                    UpdateService.openManualDownloadPage(res.downloadUrl!),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // System confirmation info banner on Android
                if (_isAwaitingSystemInstall) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.android_rounded, color: theme.accent, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _statusText ??
                                'Android is showing its own install confirmation dialog. Tap Install/Update to finish.',
                            style: TextStyle(color: theme.textPrimary, fontSize: 12.5, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Non-error status text (e.g. paused/resumable)
                if (!_isDownloading &&
                    !_isAwaitingSystemInstall &&
                    !_needsInstallPermission &&
                    _statusText != null &&
                    _errorMessage == null) ...[
                  Text(
                    _statusText!,
                    style: TextStyle(color: theme.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                ],

                // Error banner if any
                if (_errorMessage != null) ...[
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 110),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Download progress or action buttons
                if (_isDownloading) ...[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress : null,
                          backgroundColor: theme.surfaceElevated,
                          valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _statusText ?? 'Downloading...',
                                  style: TextStyle(color: theme.textPrimary, fontSize: 11.5),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (_totalBytes > 0)
                                  Text(
                                    '${(_progress * 100).toStringAsFixed(1)}% • ${_formatBytes(_downloadedBytes)} / ${_formatBytes(_totalBytes)} • ${_formatSpeed(_speedBps)}',
                                    style: TextStyle(color: theme.textMuted, fontSize: 11),
                                  ),
                              ],
                            ),
                          ),
                          TextButton(
                            key: const Key('update_cancel_button'),
                            onPressed: _cancelDownload,
                            child: const Text('Cancel', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ] else ...[
                  // Action Buttons
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!isMandatory) ...[
                        TextButton(
                          onPressed: _skipThisVersion,
                          child: Text(
                            'Skip this version',
                            style: TextStyle(color: theme.textMuted, fontSize: 13),
                          ),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.textPrimary,
                            side: BorderSide(color: theme.borderLight),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _remindLater,
                          child: const Text('Later', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                      ElevatedButton.icon(
                        key: const Key('update_now_button'),
                        autofocus: true,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isMandatory ? Colors.redAccent : theme.accent,
                          foregroundColor: isMandatory
                              ? Colors.white
                              : (theme.isLight ? Colors.white : Colors.black),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text(
                          _hasPartialDownload ? 'Resume Update' : 'Update now',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        onPressed: _startDownloadAndInstall,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
