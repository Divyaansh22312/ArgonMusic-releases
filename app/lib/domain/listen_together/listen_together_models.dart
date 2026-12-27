import '../models/music_models.dart';

enum ListenRole {
  host,
  dj,
  listener;

  static ListenRole fromString(String val) {
    switch (val.toLowerCase()) {
      case 'host':
        return ListenRole.host;
      case 'dj':
        return ListenRole.dj;
      default:
        return ListenRole.listener;
    }
  }

  String get displayName {
    switch (this) {
      case ListenRole.host:
        return 'Host';
      case ListenRole.dj:
        return 'DJ';
      case ListenRole.listener:
        return 'Listener';
    }
  }
}

enum ListenControlMode {
  hostOnly,
  djsAndHost,
  anyone;

  static ListenControlMode fromString(String val) {
    switch (val) {
      case 'djsAndHost':
        return ListenControlMode.djsAndHost;
      case 'anyone':
        return ListenControlMode.anyone;
      default:
        return ListenControlMode.hostOnly;
    }
  }

  String get wireName {
    switch (this) {
      case ListenControlMode.hostOnly:
        return 'hostOnly';
      case ListenControlMode.djsAndHost:
        return 'djsAndHost';
      case ListenControlMode.anyone:
        return 'anyone';
    }
  }

  String get title {
    switch (this) {
      case ListenControlMode.hostOnly:
        return 'Host Only';
      case ListenControlMode.djsAndHost:
        return 'DJs & Host';
      case ListenControlMode.anyone:
        return 'Anyone in Room';
    }
  }
}

class ListenPeer {
  final String id;
  final String username;
  final ListenRole role;
  final bool isBuffering;
  final int rttMs;
  final DateTime joinedAt;

  const ListenPeer({
    required this.id,
    required this.username,
    required this.role,
    this.isBuffering = false,
    this.rttMs = 0,
    required this.joinedAt,
  });

  ListenPeer copyWith({
    String? id,
    String? username,
    ListenRole? role,
    bool? isBuffering,
    int? rttMs,
    DateTime? joinedAt,
  }) {
    return ListenPeer(
      id: id ?? this.id,
      username: username ?? this.username,
      role: role ?? this.role,
      isBuffering: isBuffering ?? this.isBuffering,
      rttMs: rttMs ?? this.rttMs,
      joinedAt: joinedAt ?? this.joinedAt,
    );
  }

  factory ListenPeer.fromJson(Map<String, dynamic> json) {
    return ListenPeer(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? 'Listener',
      role: ListenRole.fromString(json['role'] as String? ?? 'listener'),
      isBuffering: json['isBuffering'] as bool? ?? false,
      rttMs: (json['rttMs'] as num?)?.toInt() ?? 0,
      joinedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'role': role.name,
      'isBuffering': isBuffering,
      'rttMs': rttMs,
    };
  }
}

class PlaybackSyncState {
  final Track? track;
  final int anchorPositionMs;
  final int anchorServerTimestampMs;
  final int receivedAtLocalMs;
  final bool isPlaying;
  final double playbackRate;
  final int version;

  const PlaybackSyncState({
    required this.track,
    required this.anchorPositionMs,
    required this.anchorServerTimestampMs,
    this.receivedAtLocalMs = 0,
    required this.isPlaying,
    this.playbackRate = 1.0,
    this.version = 1,
  });

  /// Computes the expected track position at current server timestamp.
  int calculateCurrentPositionMs(int currentServerTimestampMs) {
    if (!isPlaying || currentServerTimestampMs <= anchorServerTimestampMs) {
      return anchorPositionMs;
    }
    final elapsedMs = ((currentServerTimestampMs - anchorServerTimestampMs) * playbackRate).round();
    final total = anchorPositionMs + elapsedMs;
    if (track != null && track!.durationMs > 0 && total > track!.durationMs) {
      return track!.durationMs;
    }
    return total;
  }

  /// Computes target position safely even when the relay's `pong` doesn't return server timestamps.
  int calculateEffectivePositionMs({
    required int currentServerTimestampMs,
    required int currentLocalMs,
    required bool isClockSynchronized,
  }) {
    if (!isPlaying) return anchorPositionMs;
    if (!isClockSynchronized && receivedAtLocalMs > 0 && currentLocalMs >= receivedAtLocalMs) {
      final elapsedMs = ((currentLocalMs - receivedAtLocalMs) * playbackRate).round();
      final total = anchorPositionMs + elapsedMs;
      if (track != null && track!.durationMs > 0 && total > track!.durationMs) {
        return track!.durationMs;
      }
      return total;
    }
    return calculateCurrentPositionMs(currentServerTimestampMs);
  }

  factory PlaybackSyncState.fromJson(Map<String, dynamic> json) {
    Track? track;
    if (json['track'] is Map<String, dynamic>) {
      track = Track.fromJson(json['track'] as Map<String, dynamic>);
    }
    return PlaybackSyncState(
      track: track,
      anchorPositionMs: (json['anchorPositionMs'] as num?)?.toInt() ?? 0,
      anchorServerTimestampMs: (json['anchorServerTimestampMs'] as num?)?.toInt() ?? 0,
      isPlaying: json['isPlaying'] as bool? ?? false,
      playbackRate: (json['playbackRate'] as num?)?.toDouble() ?? 1.0,
      version: (json['version'] as num?)?.toInt() ?? 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (track != null) 'track': track!.toJson(),
      'anchorPositionMs': anchorPositionMs,
      'anchorServerTimestampMs': anchorServerTimestampMs,
      'isPlaying': isPlaying,
      'playbackRate': playbackRate,
      'version': version,
    };
  }
}

class ChatMessage {
  final String id;
  final String fromPeerId;
  final String username;
  final String text;
  final int timestampMs;

  const ChatMessage({
    required this.id,
    required this.fromPeerId,
    required this.username,
    required this.text,
    required this.timestampMs,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      fromPeerId: json['fromPeerId'] as String? ?? '',
      username: json['username'] as String? ?? 'User',
      text: json['text'] as String? ?? '',
      timestampMs: (json['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class ReactionEvent {
  final String fromPeerId;
  final String username;
  final String emoji;
  final int timestampMs;

  const ReactionEvent({
    required this.fromPeerId,
    required this.username,
    required this.emoji,
    required this.timestampMs,
  });

  factory ReactionEvent.fromJson(Map<String, dynamic> json) {
    return ReactionEvent(
      fromPeerId: json['fromPeerId'] as String? ?? '',
      username: json['username'] as String? ?? 'User',
      emoji: json['emoji'] as String? ?? '❤️',
      timestampMs: (json['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

enum RoomAudioQuality {
  standard('standard', 'Standard (128 kbps)'),
  high256('high256', 'High Quality (256 kbps Opus)'),
  lossless('lossless', 'Lossless FLAC (Studio)');

  final String wireName;
  final String label;
  const RoomAudioQuality(this.wireName, this.label);

  static RoomAudioQuality fromString(String? raw) {
    return RoomAudioQuality.values.firstWhere(
      (q) => q.wireName == raw,
      orElse: () => RoomAudioQuality.high256,
    );
  }
}

class RoomState {
  final String code;
  final String hostPeerId;
  final ListenControlMode controlMode;
  final bool isLocked;
  final String roomName;
  final String accentHex;
  final RoomAudioQuality audioQuality;
  final bool watchVideoMode;
  final List<ListenPeer> peers;
  final PlaybackSyncState? playbackState;
  final List<Track> queue;
  final int skipVotesCount;
  final int skipVotesTotal;

  const RoomState({
    required this.code,
    required this.hostPeerId,
    required this.controlMode,
    this.isLocked = false,
    this.roomName = 'Argon Listening Room',
    this.accentHex = '#D4AF37',
    this.audioQuality = RoomAudioQuality.high256,
    this.watchVideoMode = false,
    required this.peers,
    this.playbackState,
    this.queue = const [],
    this.skipVotesCount = 0,
    this.skipVotesTotal = 0,
  });

  RoomState copyWith({
    String? code,
    String? hostPeerId,
    ListenControlMode? controlMode,
    bool? isLocked,
    String? roomName,
    String? accentHex,
    RoomAudioQuality? audioQuality,
    bool? watchVideoMode,
    List<ListenPeer>? peers,
    PlaybackSyncState? playbackState,
    List<Track>? queue,
    int? skipVotesCount,
    int? skipVotesTotal,
  }) {
    return RoomState(
      code: code ?? this.code,
      hostPeerId: hostPeerId ?? this.hostPeerId,
      controlMode: controlMode ?? this.controlMode,
      isLocked: isLocked ?? this.isLocked,
      roomName: roomName ?? this.roomName,
      accentHex: accentHex ?? this.accentHex,
      audioQuality: audioQuality ?? this.audioQuality,
      watchVideoMode: watchVideoMode ?? this.watchVideoMode,
      peers: peers ?? this.peers,
      playbackState: playbackState ?? this.playbackState,
      queue: queue ?? this.queue,
      skipVotesCount: skipVotesCount ?? this.skipVotesCount,
      skipVotesTotal: skipVotesTotal ?? this.skipVotesTotal,
    );
  }

  factory RoomState.fromJson(Map<String, dynamic> json) {
    final peersList = <ListenPeer>[];
    if (json['peers'] is List) {
      for (final p in json['peers'] as List) {
        if (p is Map<String, dynamic>) {
          peersList.add(ListenPeer.fromJson(p));
        }
      }
    }

    final queueList = <Track>[];
    if (json['queue'] is List) {
      for (final q in json['queue'] as List) {
        if (q is Map<String, dynamic>) {
          queueList.add(Track.fromJson(q));
        }
      }
    }

    PlaybackSyncState? syncState;
    if (json['playbackState'] is Map<String, dynamic>) {
      syncState = PlaybackSyncState.fromJson(json['playbackState'] as Map<String, dynamic>);
    }

    return RoomState(
      code: json['code'] as String? ?? '',
      hostPeerId: json['hostPeerId'] as String? ?? '',
      controlMode: ListenControlMode.fromString(json['controlMode'] as String? ?? 'hostOnly'),
      isLocked: json['isLocked'] as bool? ?? false,
      roomName: (json['roomName'] as String?)?.trim().isNotEmpty == true
          ? (json['roomName'] as String).trim()
          : 'Argon Listening Room',
      accentHex: (json['accentHex'] as String?)?.startsWith('#') == true
          ? (json['accentHex'] as String)
          : '#D4AF37',
      audioQuality: RoomAudioQuality.fromString(json['audioQuality'] as String?),
      watchVideoMode: json['watchVideoMode'] as bool? ?? false,
      peers: peersList,
      playbackState: syncState,
      queue: queueList,
      skipVotesCount: (json['skipVotesCount'] as num?)?.toInt() ?? 0,
      skipVotesTotal: (json['skipVotesTotal'] as num?)?.toInt() ?? peersList.length,
    );
  }
}
