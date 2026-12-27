import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/crash_logger.dart';
import '../../../core/services/update_service.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';

/// Screen displayed on launch if the previous session closed unexpectedly.
/// Meets PATCH_BUGS_2 Part 2 requirement: "a 'closed unexpectedly, copy report' screen on the next launch".
class CrashReportScreen extends StatefulWidget {
  final String report;
  final VoidCallback onDismiss;

  const CrashReportScreen({
    super.key,
    required this.report,
    required this.onDismiss,
  });

  @override
  State<CrashReportScreen> createState() => _CrashReportScreenState();
}

class _CrashReportScreenState extends State<CrashReportScreen> {
  bool _copied = false;

  void _copyReport() {
    Clipboard.setData(ClipboardData(text: widget.report));
    setState(() {
      _copied = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Crash report copied to clipboard'),
        duration: Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _clearAndContinue() async {
    await CrashLogger.clearLogs();
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ArgonColors.surfaceDark,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  // Header icon and title
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.redAccent,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ArgonMusic closed unexpectedly',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                fontFamily: ArgonTypography.fontFamily,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'A crash or unclean shutdown occurred in the previous session.',
                              style: TextStyle(
                                color: ArgonColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Privacy Notice
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ArgonColors.surfaceElevated.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ArgonColors.borderSubtle),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: ArgonColors.gold,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'No private data or credentials are logged. You can copy this report to diagnose or share the issue.',
                            style: TextStyle(
                              color: ArgonColors.textSecondary,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Diagnostics code viewer
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: ArgonColors.borderSubtle),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          widget.report,
                          style: const TextStyle(
                            color: Color(0xFFE0E0E0),
                            fontSize: 12,
                            fontFamily: 'monospace',
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Action Buttons
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Copy Report Button
                      ElevatedButton.icon(
                        onPressed: _copyReport,
                        icon: Icon(
                          _copied ? Icons.check_circle_outline : Icons.copy,
                          size: 16,
                          color: Colors.black,
                        ),
                        label: Text(
                          _copied ? 'Report copied' : 'Copy report',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ArgonColors.gold,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),

                      // Continue to App Button
                      OutlinedButton.icon(
                        onPressed: widget.onDismiss,
                        icon: const Icon(Icons.arrow_forward, size: 16, color: Colors.white),
                        label: const Text(
                          'Continue to ArgonMusic',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: ArgonColors.borderLight),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),

                      // Check for Updates Button
                      OutlinedButton.icon(
                        onPressed: () async {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Checking for ArgonMusic updates...')),
                          );
                          final info = await UpdateService.checkForUpdates(isManual: true);
                          if (!context.mounted) return;
                          if (info.hasUpdate) {
                            UpdateService.showUpdatePromptDialog(context, info);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(info.error ?? 'ArgonMusic is up to date (v${info.currentVersion})')),
                            );
                          }
                        },
                        icon: const Icon(Icons.system_update_rounded, size: 16, color: Color(0xFF00F5D4)),
                        label: const Text(
                          'Check for updates',
                          style: TextStyle(
                            color: Color(0xFF00F5D4),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF00F5D4),
                          side: const BorderSide(color: Color(0xFF00F5D4)),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),

                      // Clear and Continue Button
                      TextButton(
                        onPressed: _clearAndContinue,
                        child: const Text(
                          'Clear log & continue',
                          style: TextStyle(
                            color: ArgonColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
