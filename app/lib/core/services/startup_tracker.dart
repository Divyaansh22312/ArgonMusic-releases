import 'package:flutter/foundation.dart';

/// Accurate, high-precision Startup Timeline & Performance Tracker.
/// Tracks every stage of the application lifecycle from process invocation
/// to first interactive frame and cached Home content rendering.
class StartupTracker {
  static final StartupTracker _instance = StartupTracker._internal();
  factory StartupTracker() => _instance;
  StartupTracker._internal();

  final Stopwatch _stopwatch = Stopwatch()..start();
  final Map<String, int> _milestonesMs = {};
  final Map<String, int> _durationsMs = {};
  final Map<String, int> _activeSteps = {};

  bool _firstFrameRecorded = false;
  bool _interactiveRecorded = false;
  bool _homeContentRendered = false;

  int get elapsedMs => _stopwatch.elapsedMilliseconds;

  void recordMilestone(String name) {
    final ms = _stopwatch.elapsedMilliseconds;
    _milestonesMs[name] = ms;
    debugPrint('[StartupTracker] Milestone: $name at ${ms}ms');
  }

  void startStep(String name) {
    _activeSteps[name] = _stopwatch.elapsedMilliseconds;
  }

  void endStep(String name) {
    final start = _activeSteps.remove(name);
    if (start != null) {
      final duration = _stopwatch.elapsedMilliseconds - start;
      _durationsMs[name] = duration;
      _milestonesMs['$name:end'] = _stopwatch.elapsedMilliseconds;
      debugPrint('[StartupTracker] Step: $name took ${duration}ms (ended at ${_stopwatch.elapsedMilliseconds}ms)');
    }
  }

  void recordFirstFrame() {
    if (_firstFrameRecorded) return;
    _firstFrameRecorded = true;
    recordMilestone('first_frame');
  }

  void recordInteractive() {
    if (_interactiveRecorded) return;
    _interactiveRecorded = true;
    recordMilestone('interactive_ready');
  }

  void recordHomeContentRendered({bool fromCache = false}) {
    if (_homeContentRendered) return;
    _homeContentRendered = true;
    recordMilestone(fromCache ? 'home_content_cached' : 'home_content_network');
  }

  Map<String, int> get milestones => Map.unmodifiable(_milestonesMs);
  Map<String, int> get durations => Map.unmodifiable(_durationsMs);

  int? get firstFrameMs => _milestonesMs['first_frame'];
  int? get interactiveMs => _milestonesMs['interactive_ready'];
  int? get homeContentMs => _milestonesMs['home_content_cached'] ?? _milestonesMs['home_content_network'];

  /// Generates a markdown breakdown of the startup timeline.
  String generateTimelineMarkdown() {
    final sb = StringBuffer();
    sb.writeln('| Startup Phase / Operation | Duration (ms) | Timeline Offset (ms) | Status |');
    sb.writeln('| :--- | :--- | :--- | :--- |');

    final operations = [
      ('process_start', 'Process Spawn & Dart VM Init'),
      ('crash_logger_init', 'Crash Logger Initialization'),
      ('image_cache_setup', 'Image Cache Budget Setup (40 MB)'),
      ('rust_init', 'Rust Native Library Load & Init (rust_core.dll)'),
      ('settings_init', 'Persistent Settings & Config Load'),
      ('database_open', 'SQLite Database & Migration Check'),
      ('session_restore', 'Playback Session & Queue Restore'),
      ('first_frame', 'Window Spawn & First Frame Rendered'),
      ('interactive_ready', 'App Shell Ready & Interactive'),
      ('home_content_cached', 'Home Content Visible (SQLite Cache)'),
      ('home_feed_network', 'Home Feed Background Revalidation (InnerTube)'),
      ('delayed_update_check', 'Engine & App Update Check (Deferred +5s)'),
      ('local_library_scan', 'Incremental Local Library Scan (Deferred)'),
    ];

    for (final op in operations) {
      final key = op.$1;
      final label = op.$2;
      final duration = _durationsMs[key] ?? 0;
      final offset = _milestonesMs[key] ?? _milestonesMs['$key:end'] ?? 0;
      final status = offset > 0 || duration > 0 ? 'COMPLETED' : 'DEFERRED / LAZY';
      sb.writeln('| **$label** | ${duration > 0 ? '${duration}ms' : '< 1ms'} | ${offset > 0 ? '${offset}ms' : 'Deferred'} | $status |');
    }

    return sb.toString();
  }
}
