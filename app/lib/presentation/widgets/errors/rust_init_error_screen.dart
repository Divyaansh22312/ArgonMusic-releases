import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/rust_service.dart';
import '../../../core/services/update_service.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';

class RustInitErrorScreen extends StatefulWidget {
  final Object error;
  final String? attemptedDllPath;
  final StackTrace? stackTrace;
  final VoidCallback onRetrySuccess;
  final VoidCallback onContinueDegraded;

  const RustInitErrorScreen({
    super.key,
    required this.error,
    this.attemptedDllPath,
    this.stackTrace,
    required this.onRetrySuccess,
    required this.onContinueDegraded,
  });

  @override
  State<RustInitErrorScreen> createState() => _RustInitErrorScreenState();
}

class _RustInitErrorScreenState extends State<RustInitErrorScreen> {
  bool _isRetrying = false;
  bool _isCheckingUpdate = false;
  String? _retryErrorMessage;
  bool _showStackTrace = false;

  Future<void> _handleCheckUpdate() async {
    setState(() {
      _isCheckingUpdate = true;
    });
    try {
      final res = await UpdateService.checkForUpdates(isManual: true);
      if (!mounted) return;
      if (res.hasUpdate) {
        UpdateService.showUpdatePromptDialog(context, res);
      } else if (res.error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update check note: ${res.error}')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('You are running the latest version (v${res.currentVersion}).')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not check updates: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingUpdate = false;
        });
      }
    }
  }

  Future<void> _handleRetry() async {
    setState(() {
      _isRetrying = true;
      _retryErrorMessage = null;
    });

    try {
      await RustService.initialize();
      if (mounted) {
        widget.onRetrySuccess();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRetrying = false;
          _retryErrorMessage = e.toString();
        });
      }
    }
  }

  void _copyToClipboard() {
    final buffer = StringBuffer();
    buffer.writeln('=== ArgonMusic Native Engine Diagnostics ===');
    buffer.writeln('Error: ${widget.error}');
    buffer.writeln('Attempted DLL Path: ${widget.attemptedDllPath ?? "Unknown"}');
    buffer.writeln('Platform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
    buffer.writeln('Executable: ${Platform.resolvedExecutable}');
    if (widget.stackTrace != null) {
      buffer.writeln('StackTrace:');
      buffer.writeln(widget.stackTrace);
    }
    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Diagnostic details copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dllPath = widget.attemptedDllPath ?? 'Standard system library path';
    final isAndroid = Platform.isAndroid;
    final libName = isAndroid ? 'librust_core.so' : 'rust_core.dll';
    final descriptionText = isAndroid
        ? 'ArgonMusic could not link to $libName. Audio decoding, DSP processing, and online catalog parsing require this native module.'
        : 'ArgonMusic could not link to $libName. Playback, bit-perfect streaming, and online catalog parsing require this native module.';

    return Scaffold(
      backgroundColor: ArgonColors.background,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4), width: 2),
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.redAccent,
                    size: 44,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Native Audio Engine Initialization Failed',
                  textAlign: TextAlign.center,
                  style: ArgonTypography.heroTitle.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  descriptionText,
                  textAlign: TextAlign.center,
                  style: ArgonTypography.body.copyWith(
                    color: ArgonColors.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: ArgonColors.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ArgonColors.borderLight),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.folder_open_rounded, size: 18, color: ArgonColors.argonCyan),
                          const SizedBox(width: 8),
                          Text(
                            'Attempted Library Path:',
                            style: ArgonTypography.caption.copyWith(
                              color: ArgonColors.argonCyan,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        dllPath,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: ArgonColors.textPrimary,
                        ),
                      ),
                      const Divider(color: ArgonColors.borderLight, height: 28),
                      Row(
                        children: [
                          const Icon(Icons.bug_report_rounded, size: 18, color: Colors.redAccent),
                          const SizedBox(width: 8),
                          Text(
                            'Cause / Exception:',
                            style: ArgonTypography.caption.copyWith(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        widget.error.toString(),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: ArgonColors.textSecondary,
                        ),
                      ),
                      if (_retryErrorMessage != null) ...[
                        const SizedBox(height: 12),
                        SelectableText(
                          'Retry failed: $_retryErrorMessage',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.stackTrace != null) ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _showStackTrace = !_showStackTrace),
                    icon: Icon(
                      _showStackTrace ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: ArgonColors.textSecondary,
                    ),
                    label: Text(
                      _showStackTrace ? 'Hide Stack Trace' : 'View Stack Trace',
                      style: ArgonTypography.caption.copyWith(color: ArgonColors.textSecondary),
                    ),
                  ),
                  if (_showStackTrace)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ArgonColors.borderLight),
                      ),
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          widget.stackTrace.toString(),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: ArgonColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _isRetrying ? null : _handleRetry,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ArgonColors.argonCyan,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: _isRetrying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(_isRetrying ? 'Retrying...' : 'Retry Initialization'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isCheckingUpdate ? null : _handleCheckUpdate,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00F5D4),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: _isCheckingUpdate
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.system_update_rounded, size: 18),
                      label: Text(_isCheckingUpdate ? 'Checking Updates...' : 'Check for Updates'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _copyToClipboard,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ArgonColors.textPrimary,
                        side: const BorderSide(color: ArgonColors.borderLight),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy Diagnostic Details'),
                    ),
                    TextButton(
                      onPressed: widget.onContinueDegraded,
                      style: TextButton.styleFrom(
                        foregroundColor: ArgonColors.textSecondary,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                      child: const Text('Continue in Degraded Mode'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
