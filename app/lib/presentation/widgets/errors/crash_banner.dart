import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/crash_logger.dart';
import '../../../core/theme/argon_colors.dart';

class CrashBanner extends StatefulWidget {
  final Widget child;

  const CrashBanner({super.key, required this.child});

  @override
  State<CrashBanner> createState() => _CrashBannerState();
}

class _CrashBannerState extends State<CrashBanner> {
  String? _crashReport;

  @override
  void initState() {
    super.initState();
    _crashReport = CrashLogger.previousCrashReport;
  }

  void _dismiss() {
    CrashLogger.acknowledgePreviousCrash();
    setState(() {
      _crashReport = null;
    });
  }

  void _copyReport() {
    final report = _crashReport ?? '';
    Clipboard.setData(ClipboardData(text: report));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Crash report copied to clipboard'),
        duration: Duration(seconds: 3),
      ),
    );
    _dismiss();
  }

  @override
  Widget build(BuildContext context) {
    if (_crashReport == null) {
      return widget.child;
    }

    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.redAccent.withValues(alpha: 0.85),
                  ArgonColors.surfaceDark.withValues(alpha: 0.95),
                ],
              ),
              border: Border(
                bottom: BorderSide(
                  color: Colors.redAccent.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'ArgonMusic closed unexpectedly, copy report',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _copyReport,
                  icon: const Icon(Icons.copy, size: 14, color: Colors.white),
                  label: const Text(
                    'Copy report',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: Size.zero,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.close, size: 16, color: Colors.white70),
                  onPressed: _dismiss,
                  tooltip: 'Dismiss',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
