import 'dart:math';

/// High-precision SNTP-style clock offset estimator for multi-device synchronization.
class ClockSyncEngine {
  static const int maxSamples = 10;
  static const int maxAcceptableRttMs = 800; // discard heavy network lag spikes

  final List<int> _offsetSamples = [];
  final List<int> _rttSamples = [];

  int _clockOffsetMs = 0;
  int _latestRttMs = 0;
  bool _isSynchronized = false;

  int get clockOffsetMs => _clockOffsetMs;
  int get latestRttMs => _latestRttMs;
  bool get isSynchronized => _isSynchronized;

  /// Returns the current estimated server epoch timestamp in milliseconds.
  int get serverNowMs {
    return DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
  }

  /// Converts a local timestamp into server epoch milliseconds.
  int localToServer(int localMs) {
    return localMs + _clockOffsetMs;
  }

  /// Converts a server epoch timestamp into local timestamp milliseconds.
  int serverToLocal(int serverMs) {
    return serverMs - _clockOffsetMs;
  }

  /// Processes an SNTP ping-pong exchange.
  /// [t0]: Client send timestamp (local)
  /// [t1]: Server receive/reply timestamp (server)
  /// [t3]: Client receive timestamp (local)
  void recordSample({required int t0, required int t1, required int t3}) {
    final rtt = max(0, t3 - t0);
    _latestRttMs = rtt;

    // Reject samples with extreme latency spikes if we already have stable baseline
    if (_isSynchronized && rtt > maxAcceptableRttMs) {
      return;
    }

    // Offset = t1 - (t0 + t3)/2
    final midpoint = (t0 + t3) ~/ 2;
    final offset = t1 - midpoint;

    _offsetSamples.add(offset);
    _rttSamples.add(rtt);

    if (_offsetSamples.length > maxSamples) {
      _offsetSamples.removeAt(0);
      _rttSamples.removeAt(0);
    }

    // Compute median offset to reject outliers
    final sorted = List<int>.from(_offsetSamples)..sort();
    final median = sorted[sorted.length ~/ 2];
    _clockOffsetMs = median;
    _isSynchronized = true;
  }

  /// Resets all clock sync state.
  void reset() {
    _offsetSamples.clear();
    _rttSamples.clear();
    _clockOffsetMs = 0;
    _latestRttMs = 0;
    _isSynchronized = false;
  }
}
