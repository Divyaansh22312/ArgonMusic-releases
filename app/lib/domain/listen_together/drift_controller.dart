enum DriftActionType {
  inSync,
  nudgeFaster,
  nudgeSlower,
  hardSeek,
}

class DriftEvaluationResult {
  final DriftActionType action;
  final int driftMs;
  final double recommendedPlaybackRate;
  final int? targetSeekPositionMs;

  const DriftEvaluationResult({
    required this.action,
    required this.driftMs,
    required this.recommendedPlaybackRate,
    this.targetSeekPositionMs,
  });
}

/// Computes multi-tier drift compensation recommendations between local player position
/// and remote synchronized timeline.
class DriftController {
  static const int deadbandMs = 25;
  static const int hardSeekThresholdMs = 1500;
  static const double nudgeFasterRate = 1.025;
  static const double nudgeSlowerRate = 0.975;
  static const double normalRate = 1.0;

  bool _isCurrentlyNudging = false;

  bool get isCurrentlyNudging => _isCurrentlyNudging;

  /// Pure evaluation method:
  /// [localPosMs]: Current playback position reported by the local player.
  /// [targetPosMs]: Master position calculated from the synchronized anchor.
  /// [autoNudgeEnabled]: Whether micro-slew rate adjustments are permitted by user settings.
  DriftEvaluationResult evaluate({
    required int localPosMs,
    required int targetPosMs,
    bool autoNudgeEnabled = true,
  }) {
    // Drift is: localPos - targetPos.
    // If drift is negative: local player is BEHIND target (needs to speed up or seek forward).
    // If drift is positive: local player is AHEAD of target (needs to slow down or seek backward).
    final driftMs = localPosMs - targetPosMs;
    final absDrift = driftMs.abs();

    // 1. Tier 3: Hard Seek beyond threshold
    if (absDrift > hardSeekThresholdMs) {
      _isCurrentlyNudging = false;
      return DriftEvaluationResult(
        action: DriftActionType.hardSeek,
        driftMs: driftMs,
        recommendedPlaybackRate: normalRate,
        targetSeekPositionMs: targetPosMs,
      );
    }

    // 2. Tier 1: Inside deadband -> inSync
    if (absDrift <= deadbandMs) {
      _isCurrentlyNudging = false;
      return DriftEvaluationResult(
        action: DriftActionType.inSync,
        driftMs: driftMs,
        recommendedPlaybackRate: normalRate,
      );
    }

    // 3. Tier 2: Micro-slew rate adjustments
    if (!autoNudgeEnabled) {
      // If nudging disabled, remain normal unless hard seek occurs
      return DriftEvaluationResult(
        action: DriftActionType.inSync,
        driftMs: driftMs,
        recommendedPlaybackRate: normalRate,
      );
    }

    _isCurrentlyNudging = true;
    if (driftMs < 0) {
      // Behind -> play slightly faster
      return DriftEvaluationResult(
        action: DriftActionType.nudgeFaster,
        driftMs: driftMs,
        recommendedPlaybackRate: nudgeFasterRate,
      );
    } else {
      // Ahead -> play slightly slower
      return DriftEvaluationResult(
        action: DriftActionType.nudgeSlower,
        driftMs: driftMs,
        recommendedPlaybackRate: nudgeSlowerRate,
      );
    }
  }

  void reset() {
    _isCurrentlyNudging = false;
  }
}
