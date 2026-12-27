/// Represents a saved audio point bookmark with notes and chapter identification
class AudioBookmark {
  final String id;
  final String trackId;
  final String trackTitle;
  final String artist;
  final int positionMs;
  final String note;
  final DateTime createdAt;
  final bool isChapterMarker;

  const AudioBookmark({
    required this.id,
    required this.trackId,
    required this.trackTitle,
    required this.artist,
    required this.positionMs,
    this.note = '',
    required this.createdAt,
    this.isChapterMarker = false,
  });

  String get formattedPosition {
    final totalSeconds = (positionMs / 1000).floor();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  AudioBookmark copyWith({
    String? id,
    String? trackId,
    String? trackTitle,
    String? artist,
    int? positionMs,
    String? note,
    DateTime? createdAt,
    bool? isChapterMarker,
  }) {
    return AudioBookmark(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      trackTitle: trackTitle ?? this.trackTitle,
      artist: artist ?? this.artist,
      positionMs: positionMs ?? this.positionMs,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      isChapterMarker: isChapterMarker ?? this.isChapterMarker,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'trackId': trackId,
        'trackTitle': trackTitle,
        'artist': artist,
        'positionMs': positionMs,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'isChapterMarker': isChapterMarker,
      };

  factory AudioBookmark.fromJson(Map<String, dynamic> json) {
    return AudioBookmark(
      id: json['id'] as String,
      trackId: json['trackId'] as String,
      trackTitle: json['trackTitle'] as String? ?? 'Unknown Title',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      positionMs: json['positionMs'] as int? ?? 0,
      note: json['note'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      isChapterMarker: json['isChapterMarker'] as bool? ?? false,
    );
  }
}

/// A-B Loop repetition interval
class AbLoop {
  final String trackId;
  final int? pointAMs;
  final int? pointBMs;
  final bool isActive;

  const AbLoop({
    required this.trackId,
    this.pointAMs,
    this.pointBMs,
    this.isActive = false,
  });

  bool get isReady => pointAMs != null && pointBMs != null && pointBMs! > pointAMs!;

  int get loopDurationMs {
    if (!isReady) return 0;
    return pointBMs! - pointAMs!;
  }

  String _formatTime(int? ms) {
    if (ms == null) return '--:--';
    final sec = (ms / 1000).floor();
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get formattedPointA => _formatTime(pointAMs);
  String get formattedPointB => _formatTime(pointBMs);

  AbLoop copyWith({
    String? trackId,
    int? pointAMs,
    int? pointBMs,
    bool? isActive,
    bool clearB = false,
  }) {
    return AbLoop(
      trackId: trackId ?? this.trackId,
      pointAMs: pointAMs ?? this.pointAMs,
      pointBMs: clearB ? null : (pointBMs ?? this.pointBMs),
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'pointAMs': pointAMs,
        'pointBMs': pointBMs,
        'isActive': isActive,
      };

  factory AbLoop.fromJson(Map<String, dynamic> json) {
    return AbLoop(
      trackId: json['trackId'] as String? ?? '',
      pointAMs: json['pointAMs'] as int?,
      pointBMs: json['pointBMs'] as int?,
      isActive: json['isActive'] as bool? ?? false,
    );
  }
}
