import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../../presentation/controllers/player_controller.dart';
import 'clock_sync.dart';
import 'drift_controller.dart';
import 'embedded_relay.dart';
import 'listen_together_models.dart';
import 'relay_proto_codec.dart';

abstract class IListenSocket {
  void send(String data);
  Stream<String> get stream;
  Future<void> close();
}

abstract class IBinaryListenSocket implements IListenSocket {
  void sendBytes(List<int> data);
  Stream<dynamic> get rawStream;
}

class IoListenSocket implements IBinaryListenSocket {
  final WebSocket _ws;
  late final Stream<dynamic> _broadcastStream = _ws.asBroadcastStream();

  IoListenSocket(this._ws);

  @override
  void send(String data) => _ws.add(data);

  @override
  void sendBytes(List<int> data) => _ws.add(data);

  @override
  Stream<String> get stream =>
      _broadcastStream.map((event) => event.toString());

  @override
  Stream<dynamic> get rawStream => _broadcastStream;

  @override
  Future<void> close() => _ws.close();
}

/// Core service for Listen With Friends (Listen Together) synchronised playback.
/// Supports both:
/// 1. Public internet WebSocket relays speaking the RelayProto (`listentogether.proto`)
///    binary Envelope protocol (e.g. `wss://relay.argonmusic.app/ws`, binary WebSocket), AND
/// 2. ArgonMusic's embedded LAN / self-hosted Rust JSON relay (`ws://<lan-ip>:8088/ws`).
class ListenTogetherService extends ChangeNotifier {
  static final ListenTogetherService _instance = ListenTogetherService._internal();
  factory ListenTogetherService() => _instance;
  ListenTogetherService._internal();

  static const String defaultPublicRelayUrl = 'wss://relay.argonmusic.app/ws';

  final AppSettings _settings = AppSettings();
  final ClockSyncEngine _clockSync = ClockSyncEngine();
  final DriftController _driftController = DriftController();

  IListenSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _pingTimer;
  Timer? _driftMonitorTimer;
  PlayerController? _playerController;

  // Session State
  bool _isConnected = false;
  bool _isConnecting = false;
  bool _isBinaryRelayMode = false;
  bool _isCloudRelay = false;
  String _activeRelayLabel = '';
  String? _myPeerId;
  ListenRole _myRole = ListenRole.listener;
  RoomState? _roomState;
  String? _errorMessage;
  String? _bufferingStatus;

  // RelayProto sequence & join request state
  int _lastPlaybackVersion = 0;
  int _hostSequence = 0;
  int _pingSequence = 0;
  int _requestIdCounter = 0;
  String? _lastBroadcastTrackId;
  bool _suppressLocalBroadcast = false;
  int _suppressDepth = 0;
  DateTime? _lastLocalControlSentAt;
  DateTime? _lastTrackChangeAppliedAt;
  String? _lastTrackChangeAppliedId;
  DateTime? _lastHardSeekAt;
  int _chatSeqCounter = 0;
  final Set<String> _seenChatMessageIds = {};
  bool _autoApproveJoins = true;
  final List<({String userId, String username})> _pendingJoinRequests = [];

  static const String _chatTrackPrefix = '__argn_chat__:';
  static const String _reactionTrackPrefix = '__argn_react__:';

  // Chat & Reactions
  final List<ChatMessage> _chatMessages = [];
  final List<ReactionEvent> _activeReactions = [];
  final List<Track> _suggestedTracks = [];

  // Getters
  bool get isConnected => _isConnected;
  bool get isConnecting => _isConnecting;
  bool get isSessionActive => _isConnected && _roomState != null;
  bool get isCloudRelay => _isCloudRelay;
  bool get isBinaryRelayMode => _isBinaryRelayMode;
  String get activeRelayLabel => _activeRelayLabel;
  bool get autoApproveJoins => _autoApproveJoins;
  List<({String userId, String username})> get pendingJoinRequests =>
      List.unmodifiable(_pendingJoinRequests);
  String? get myPeerId => _myPeerId;
  ListenRole get myRole => _myRole;
  bool get isHost => _myRole == ListenRole.host;
  bool get canControlPlayback {
    if (_roomState == null) return false;
    switch (_roomState!.controlMode) {
      case ListenControlMode.anyone:
        return true;
      case ListenControlMode.djsAndHost:
        return _myRole == ListenRole.host || _myRole == ListenRole.dj;
      case ListenControlMode.hostOnly:
        return _myRole == ListenRole.host;
    }
  }

  RoomState? get roomState => _roomState;
  String? get roomCode => _roomState?.code;
  String? get errorMessage => _errorMessage;
  String? get bufferingStatus => _bufferingStatus;
  int get estimatedRttMs => _clockSync.latestRttMs;
  int get clockOffsetMs => _clockSync.clockOffsetMs;
  List<ChatMessage> get chatMessages => List.unmodifiable(_chatMessages);
  List<ReactionEvent> get activeReactions => List.unmodifiable(_activeReactions);
  List<Track> get suggestedTracks => List.unmodifiable(_suggestedTracks);
  ClockSyncEngine get clockSync => _clockSync;
  DriftController get driftController => _driftController;

  void setAutoApproveJoins(bool val) {
    _autoApproveJoins = val;
    if (val && _pendingJoinRequests.isNotEmpty) {
      final copy = List.of(_pendingJoinRequests);
      for (final req in copy) {
        approveJoinRequest(req.userId);
      }
    }
    notifyListeners();
  }

  /// Attaches the main PlayerController for two-way synchronization.
  void attachPlayer(PlayerController player) {
    if (_playerController == player) return;
    _playerController = player;
  }

  /// Parses an invite link or raw room code into a clean uppercase code.
  static String sanitizeRoomCode(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';

    if (trimmed.startsWith('argonmusic://join/')) {
      return trimmed.replaceFirst('argonmusic://join/', '').toUpperCase().trim();
    }
    if (trimmed.contains('/join/')) {
      final parts = trimmed.split('/join/');
      if (parts.length > 1) {
        return parts.last.split('?').first.toUpperCase().trim();
      }
    }
    return trimmed.toUpperCase();
  }

  /// Formats the web invite link for a given room code.
  static String formatInviteLink(String code) {
    return 'https://argonmusic.vercel.app/join/$code';
  }

  static bool isBinaryRelayUrl(String url) {
    final lower = url.trim().toLowerCase();
    return lower.contains('hf.space') ||
        lower.startsWith('wss://');
  }

  static String _normalizeRelayUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s == 'wss://relay.argonmusic.app/ws') {
      return defaultPublicRelayUrl;
    }
    if (s.startsWith('https://')) {
      s = 'wss://${s.substring('https://'.length)}';
    } else if (s.startsWith('http://')) {
      s = 'ws://${s.substring('http://'.length)}';
    }
    if (!s.startsWith('ws://') && !s.startsWith('wss://')) {
      s = 'wss://$s';
    }
    if (!s.endsWith('/ws') && !s.contains('/ws?')) {
      s = s.endsWith('/') ? '${s}ws' : '$s/ws';
    }
    return s;
  }

  /// Creates a new room on the public relay (falling back to local Wi-Fi host only if offline).
  Future<bool> createRoom({
    String? relayUrl,
    String? username,
    IListenSocket? testSocket,
    bool lanOnly = false,
  }) async {
    _isConnecting = true;
    _errorMessage = null;
    notifyListeners();

    final connected = await _connectSocket(
      relayUrl: relayUrl,
      testSocket: testSocket,
      allowLanFallback: true,
      forceLanHost: lanOnly,
    );
    if (!connected) {
      _isConnecting = false;
      _errorMessage = 'Failed to connect to relay server';
      notifyListeners();
      return false;
    }

    final name = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : _settings.listenTogetherUsername;

    if (_isBinaryRelayMode) {
      _sendRelayProto('create_room', RelayProtoCodec.encodeCreateRoom(name));
    } else {
      _sendJson({
        'type': 'create_room',
        'username': name,
      });
    }

    return true;
  }

  /// Joins an existing room over the internet relay OR an explicit LAN IP:port.
  /// Never silently spins up a separate localhost room when a remote room join fails.
  Future<bool> joinRoom(
    String rawCode, {
    String? relayUrl,
    String? username,
    IListenSocket? testSocket,
  }) async {
    String cleanCode = rawCode.trim();
    String? effectiveRelay = relayUrl;
    bool isExplicitLan = false;

    if (cleanCode.startsWith('ws://') || cleanCode.startsWith('wss://')) {
      final uri = Uri.tryParse(cleanCode);
      effectiveRelay = cleanCode;
      final codeParam = uri?.queryParameters['code'];
      cleanCode = (codeParam != null && codeParam.isNotEmpty)
          ? codeParam.toUpperCase()
          : 'ARGN-LAN';
      isExplicitLan = cleanCode.startsWith('ws://');
    } else if (cleanCode.contains(':') &&
        !cleanCode.startsWith('http://') &&
        !cleanCode.startsWith('https://')) {
      effectiveRelay = 'ws://$cleanCode/ws';
      cleanCode = 'ARGN-LAN';
      isExplicitLan = true;
    } else {
      cleanCode = sanitizeRoomCode(rawCode);
    }

    if (cleanCode.length < 4) {
      _errorMessage = 'Invalid room code';
      notifyListeners();
      return false;
    }

    _isConnecting = true;
    _errorMessage = null;
    notifyListeners();

    final connected = await _connectSocket(
      relayUrl: effectiveRelay,
      testSocket: testSocket,
      allowLanFallback: false, // Never silently connect to 127.0.0.1 when joining!
      forceJsonForLan: isExplicitLan,
    );
    if (!connected) {
      _isConnecting = false;
      _errorMessage ??= isExplicitLan
          ? 'Could not reach host on local Wi-Fi.'
          : 'Could not reach Listen Together server. Check your connection.';
      notifyListeners();
      return false;
    }

    final name = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : _settings.listenTogetherUsername;

    if (_isBinaryRelayMode) {
      _sendRelayProto('join_room', RelayProtoCodec.encodeJoinRoom(cleanCode, name));
    } else {
      _sendJson({
        'type': 'join_room',
        'roomCode': cleanCode,
        'username': name,
      });
    }

    return true;
  }

  /// Approves a pending RelayProto guest join request (Host only).
  void approveJoinRequest(String userId) {
    _pendingJoinRequests.removeWhere((r) => r.userId == userId);
    if (_isBinaryRelayMode) {
      _sendRelayProto('approve_join', RelayProtoCodec.encodeApproveJoin(userId));
    }
    notifyListeners();
  }

  /// Rejects a pending RelayProto guest join request (Host only).
  void rejectJoinRequest(String userId, {String reason = 'Declined by host'}) {
    _pendingJoinRequests.removeWhere((r) => r.userId == userId);
    if (_isBinaryRelayMode) {
      _sendRelayProto(
        'reject_join',
        RelayProtoCodec.encodeRejectJoin(userId, reason: reason),
      );
    }
    notifyListeners();
  }

  /// Leaves the current room session.
  Future<void> leaveRoom() async {
    EmbeddedListenRelay.instance.stopLanBroadcast();
    if (_isConnected && _socket != null) {
      if (_isBinaryRelayMode) {
        _sendRelayProto('leave_room', Uint8List(0));
      } else {
        _sendJson({'type': 'leave_room'});
      }
      await _socket?.close();
    }
    _teardownSession();
    notifyListeners();
  }

  /// Broadcasts playback state (called when user plays, pauses, seeks, or skips).
  void broadcastPlayback({
    required Track track,
    required int positionMs,
    required bool isPlaying,
    double playbackRate = 1.0,
  }) {
    if (!isSessionActive || !canControlPlayback || _suppressLocalBroadcast || _suppressDepth > 0) return;

    _lastPlaybackVersion++;
    _hostSequence++;
    _lastLocalControlSentAt = DateTime.now();

    if (_isBinaryRelayMode) {
      final trackChanged = _lastBroadcastTrackId != track.id;
      _lastBroadcastTrackId = track.id;
      if (trackChanged) {
        _sendRelayProto(
          'playback_action',
          RelayProtoCodec.encodePlaybackAction(
            action: 'change_track',
            trackId: track.id,
            trackInfo: track,
            positionMs: positionMs,
            queue: _playerController?.queue ?? const [],
            replaceQueue: true,
            hostSequence: _hostSequence,
          ),
        );
        if (!isPlaying) {
          _hostSequence++;
          _sendRelayProto(
            'playback_action',
            RelayProtoCodec.encodePlaybackAction(
              action: 'pause',
              trackId: track.id,
              positionMs: positionMs,
              hostSequence: _hostSequence,
            ),
          );
        } else if (positionMs > 1500) {
          _hostSequence++;
          _sendRelayProto(
            'playback_action',
            RelayProtoCodec.encodePlaybackAction(
              action: 'play',
              trackId: track.id,
              positionMs: positionMs,
              hostSequence: _hostSequence,
            ),
          );
        }
      } else {
        _sendRelayProto(
          'playback_action',
          RelayProtoCodec.encodePlaybackAction(
            action: isPlaying ? 'play' : 'pause',
            trackId: track.id,
            positionMs: positionMs,
            hostSequence: _hostSequence,
          ),
        );
      }
      return;
    }

    final serverAnchor = _clockSync.serverNowMs;
    final syncState = PlaybackSyncState(
      track: track,
      anchorPositionMs: positionMs,
      anchorServerTimestampMs: serverAnchor,
      receivedAtLocalMs: DateTime.now().millisecondsSinceEpoch,
      isPlaying: isPlaying,
      playbackRate: playbackRate,
      version: _lastPlaybackVersion,
    );

    _sendJson({
      'type': 'sync_playback',
      'state': syncState.toJson(),
    });
  }

  /// Broadcasts local buffering status to room peers.
  void notifyBuffering(bool isBuffering) {
    if (!isSessionActive) return;
    if (_isBinaryRelayMode) {
      if (!isBuffering && _playerController?.currentTrack != null) {
        _sendRelayProto(
          'buffer_ready',
          RelayProtoCodec.encodeBufferReady(
            _playerController!.currentTrack!.id,
            revision: _lastPlaybackVersion,
          ),
        );
      }
      return;
    }
    _sendJson({
      'type': 'buffering',
      'isBuffering': isBuffering,
    });
  }

  /// Broadcasts updated queue tracks.
  void broadcastQueue(List<Track> queue) {
    if (!isSessionActive || !canControlPlayback) return;
    if (_isBinaryRelayMode) {
      final current = _playerController?.currentTrack;
      if (current != null) {
        _hostSequence++;
        _sendRelayProto(
          'playback_action',
          RelayProtoCodec.encodePlaybackAction(
            action: 'change_track',
            trackId: current.id,
            trackInfo: current,
            positionMs: _playerController?.positionMs ?? 0,
            queue: queue,
            replaceQueue: true,
            hostSequence: _hostSequence,
          ),
        );
      }
      return;
    }
    _sendJson({
      'type': 'queue_update',
      'tracks': queue.map((t) => t.toJson()).toList(),
    });
  }

  /// Suggests a track to the room.
  void suggestTrack(Track track) {
    if (!isSessionActive) return;
    if (_isBinaryRelayMode) {
      _sendRelayProto('suggest_track', RelayProtoCodec.encodeSuggestTrack(track));
      return;
    }
    _sendJson({
      'type': 'suggest_track',
      'track': track.toJson(),
    });
  }

  /// Accepts a suggested track and appends it to the queue.
  void acceptSuggestion(Track track) {
    _suggestedTracks.removeWhere((t) => t.id == track.id);
    if (_playerController != null && canControlPlayback) {
      _playerController!.addToQueue(track);
      broadcastQueue(_playerController!.queue);
    }
    notifyListeners();
  }

  /// Casts or retracts a vote to skip.
  void voteToSkip(bool vote) {
    if (!isSessionActive) return;
    if (_isBinaryRelayMode) {
      if (canControlPlayback && vote) {
        _playerController?.next();
      }
      return;
    }
    _sendJson({
      'type': 'vote_skip',
      'vote': vote,
    });
  }

  String get _myDisplayName {
    final selfPeer = _roomState?.peers.where((p) => p.id == _myPeerId).firstOrNull;
    if (selfPeer != null && selfPeer.username.trim().isNotEmpty) {
      return selfPeer.username.trim();
    }
    return _settings.listenTogetherUsername;
  }

  void _appendLocalReaction(String fromPeerId, String username, String emoji, int timestampMs) {
    final evt = ReactionEvent(
      fromPeerId: fromPeerId,
      username: username,
      emoji: emoji,
      timestampMs: timestampMs,
    );
    _activeReactions.add(evt);
    notifyListeners();
    Timer(const Duration(milliseconds: 2500), () {
      _activeReactions.remove(evt);
      notifyListeners();
    });
  }

  void _appendChatMessage({
    required String id,
    required String fromPeerId,
    required String username,
    required String text,
    required int timestampMs,
  }) {
    if (text.trim().isEmpty) return;
    if (_seenChatMessageIds.contains(id)) return;
    _seenChatMessageIds.add(id);
    if (_seenChatMessageIds.length > 250) {
      _seenChatMessageIds.remove(_seenChatMessageIds.first);
    }
    _chatMessages.add(ChatMessage(
      id: id,
      fromPeerId: fromPeerId,
      username: username.isNotEmpty ? username : 'Friend',
      text: text.trim(),
      timestampMs: timestampMs,
    ));
    if (_chatMessages.length > 120) _chatMessages.removeAt(0);
    notifyListeners();
  }

  void _relayMetroChatOrReactionToGuests({
    required bool isReaction,
    required String msgId,
    required String username,
    required String content,
    required int timestampMs,
  }) {
    if (!isHost || !_isBinaryRelayMode) return;
    final prefix = isReaction ? _reactionTrackPrefix : _chatTrackPrefix;
    final payload = jsonEncode({
      'id': msgId,
      'u': username,
      't': content,
      'ts': timestampMs,
    });
    _sendRelayProto(
      'playback_action',
      RelayProtoCodec.encodePlaybackAction(
        action: 'set_volume',
        trackId: '$prefix$payload',
        volume: _playerController?.volume ?? 1.0,
      ),
    );
  }

  /// Sends a live floating emoji reaction.
  void sendReaction(String emoji) {
    if (!isSessionActive || emoji.trim().isEmpty) return;
    final cleanEmoji = emoji.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId = '${_myPeerId ?? 'me'}_${++_chatSeqCounter}_$now';

    if (_isBinaryRelayMode) {
      _appendLocalReaction(_myPeerId ?? 'local', _myDisplayName, cleanEmoji, now);
      if (isHost) {
        _relayMetroChatOrReactionToGuests(
          isReaction: true,
          msgId: msgId,
          username: _myDisplayName,
          content: cleanEmoji,
          timestampMs: now,
        );
      } else {
        _sendRelayProto(
          'suggest_track',
          RelayProtoCodec.encodeSuggestTrack(
            Track(
              id: '$_reactionTrackPrefix$msgId',
              title: cleanEmoji,
              artistName: _myDisplayName,
              albumName: '__argn_react__',
              durationMs: 1000,
              sourceProviderId: 'youtube',
            ),
          ),
        );
      }
      return;
    }

    _appendLocalReaction(_myPeerId ?? 'local', _myDisplayName, cleanEmoji, now);
    _sendJson({
      'type': 'reaction',
      'id': msgId,
      'emoji': cleanEmoji,
    });
  }

  /// Updates room customization: title, accent color, audio quality tier, and synchronized
  /// Music Video Watch-Together theater mode (Host only).
  void updateRoomMeta({
    String? roomName,
    String? accentHex,
    RoomAudioQuality? audioQuality,
    bool? watchVideoMode,
  }) {
    if (!isSessionActive || !isHost || _roomState == null) return;
    _roomState = _roomState!.copyWith(
      roomName: roomName ?? _roomState!.roomName,
      accentHex: accentHex ?? _roomState!.accentHex,
      audioQuality: audioQuality ?? _roomState!.audioQuality,
      watchVideoMode: watchVideoMode ?? _roomState!.watchVideoMode,
    );
    notifyListeners();
    if (!_isBinaryRelayMode) {
      _sendJson({
        'type': 'update_room_meta',
        'roomName': _roomState!.roomName,
        'accentHex': _roomState!.accentHex,
        'audioQuality': _roomState!.audioQuality.wireName,
        'watchVideoMode': _roomState!.watchVideoMode,
      });
    } else if (watchVideoMode != null) {
      sendChatMessage(
        watchVideoMode
            ? '🎬 Started Watch Music Video Together mode'
            : '🎵 Returned room to Audio Studio mode',
      );
    }
  }

  /// Sends a chat message.
  void sendChatMessage(String text) {
    final trimmed = text.trim();
    if (!isSessionActive || trimmed.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId = '${_myPeerId ?? 'me'}_${++_chatSeqCounter}_$now';

    if (_isBinaryRelayMode) {
      _appendChatMessage(
        id: msgId,
        fromPeerId: _myPeerId ?? 'local',
        username: _myDisplayName,
        text: trimmed,
        timestampMs: now,
      );
      if (isHost) {
        _relayMetroChatOrReactionToGuests(
          isReaction: false,
          msgId: msgId,
          username: _myDisplayName,
          content: trimmed,
          timestampMs: now,
        );
      } else {
        _sendRelayProto(
          'suggest_track',
          RelayProtoCodec.encodeSuggestTrack(
            Track(
              id: '$_chatTrackPrefix$msgId',
              title: trimmed,
              artistName: _myDisplayName,
              albumName: '__argn_chat__',
              durationMs: 1000,
              sourceProviderId: 'youtube',
            ),
          ),
        );
      }
      return;
    }

    _appendChatMessage(
      id: msgId,
      fromPeerId: _myPeerId ?? 'local',
      username: _myDisplayName,
      text: trimmed,
      timestampMs: now,
    );
    _sendJson({
      'type': 'chat_message',
      'id': msgId,
      'text': trimmed,
    });
  }

  /// Promotes or demotes a peer's role (Host only).
  void setPeerRole(String targetPeerId, ListenRole role) {
    if (!isHost) return;
    if (_isBinaryRelayMode) {
      if (role == ListenRole.host) {
        _sendRelayProto(
          'transfer_host',
          RelayProtoCodec.encodeTransferHost(targetPeerId),
        );
      }
      return;
    }
    _sendJson({
      'type': 'set_role',
      'targetPeerId': targetPeerId,
      'role': role.name,
    });
  }

  /// Changes the room control policy (Host only).
  void setControlMode(ListenControlMode mode) {
    if (!isHost || _isBinaryRelayMode) return;
    _sendJson({
      'type': 'set_control_mode',
      'mode': mode.wireName,
    });
  }

  /// Toggles room lock (Host only).
  void lockRoom(bool locked) {
    if (!isHost || _isBinaryRelayMode) return;
    _sendJson({
      'type': 'lock_room',
      'locked': locked,
    });
  }

  /// Kicks a peer from the room (Host only).
  void kickPeer(String targetPeerId) {
    if (!isHost) return;
    if (_isBinaryRelayMode) {
      _sendRelayProto('kick_user', RelayProtoCodec.encodeKickUser(targetPeerId));
      return;
    }
    _sendJson({
      'type': 'kick_peer',
      'targetPeerId': targetPeerId,
    });
  }

  // ==========================================
  // INTERNAL PROTOCOL & NETWORKING
  // ==========================================

  Future<bool> _connectSocket({
    String? relayUrl,
    IListenSocket? testSocket,
    bool allowLanFallback = true,
    bool forceLanHost = false,
    bool forceJsonForLan = false,
  }) async {
    if (_isConnected && _socket != null) return true;

    try {
      if (testSocket != null) {
        _socket = testSocket;
        _isBinaryRelayMode = false;
        _isCloudRelay = false;
        _activeRelayLabel = 'Test Socket';
      } else if (forceLanHost) {
        final port = await EmbeddedListenRelay.instance.start();
        final localWsUri = Uri.parse('ws://127.0.0.1:$port/ws');
        final ws = await WebSocket.connect(localWsUri.toString())
            .timeout(const Duration(seconds: 5));
        _socket = IoListenSocket(ws);
        _isBinaryRelayMode = false;
        _isCloudRelay = false;
        _activeRelayLabel = 'Local Wi-Fi';
      } else {
        final rawInput = (relayUrl != null && relayUrl.trim().isNotEmpty)
            ? relayUrl.trim()
            : _settings.listenTogetherRelayUrl;
        final normalizedUrl = _normalizeRelayUrl(rawInput);

        WebSocket? ws;
        try {
          ws = await WebSocket.connect(normalizedUrl)
              .timeout(const Duration(seconds: 7));
          _isBinaryRelayMode = !forceJsonForLan && isBinaryRelayUrl(normalizedUrl);
          _isCloudRelay = normalizedUrl.startsWith('wss://');
          _activeRelayLabel = _isCloudRelay ? 'Online' : 'Local Wi-Fi';
        } catch (e) {
          if (!allowLanFallback) {
            debugPrint('[ListenTogetherService] Relay ($normalizedUrl) failed: $e');
            _errorMessage = 'Could not reach Listen Together server. Check your connection.';
            _isConnecting = false;
            return false;
          }
          debugPrint('[ListenTogetherService] Relay ($normalizedUrl) unavailable: $e. Falling back to local Wi-Fi relay...');
          final port = await EmbeddedListenRelay.instance.start();
          final localWsUri = Uri.parse('ws://127.0.0.1:$port/ws');
          ws = await WebSocket.connect(localWsUri.toString())
              .timeout(const Duration(seconds: 5));
          _isBinaryRelayMode = false;
          _isCloudRelay = false;
          _activeRelayLabel = 'Local Wi-Fi';
          EmbeddedListenRelay.instance.startLanBroadcast(
            roomCode: _settings.listenTogetherRoomCode,
            port: port,
          );
        }

        _socket = IoListenSocket(ws);
      }

      _isConnected = true;
      _isConnecting = false;
      _settings.setListenTogetherActive(true);

      final streamToListen = (_socket is IBinaryListenSocket)
          ? (_socket! as IBinaryListenSocket).rawStream
          : _socket!.stream;
      _socketSub = streamToListen.listen(
        _handleIncomingFrame,
        onError: (err) {
          debugPrint('[ListenTogetherService] Socket error: $err');
          _handleDisconnect('Connection lost: $err');
        },
        onDone: () {
          debugPrint('[ListenTogetherService] Socket closed');
          _handleDisconnect('Disconnected from session');
        },
      );

      _startPeriodicPing();
      _startDriftMonitoring();
      return true;
    } catch (e) {
      debugPrint('[ListenTogetherService] Connect exception: $e');
      _errorMessage = 'Could not connect: $e';
      _isConnecting = false;
      return false;
    }
  }

  void _sendRelayProto(String type, Uint8List payload) {
    if (_socket == null || !_isConnected) return;
    try {
      _requestIdCounter++;
      final frame = RelayProtoCodec.encodeEnvelope(
        type,
        payload,
        requestId: _requestIdCounter,
      );
      if (_socket is IBinaryListenSocket) {
        (_socket! as IBinaryListenSocket).sendBytes(frame);
      } else {
        _socket!.send(String.fromCharCodes(frame));
      }
    } catch (e) {
      debugPrint('[ListenTogetherService] RelayProto send error: $e');
    }
  }

  void _sendJson(Map<String, dynamic> data) {
    if (_socket == null || !_isConnected) return;
    try {
      final str = jsonEncode(data);
      _socket!.send(str);
    } catch (e) {
      debugPrint('[ListenTogetherService] send error: $e');
    }
  }

  void _handleIncomingFrame(dynamic raw) {
    if (raw is List<int>) {
      _handleIncomingBinaryRelay(Uint8List.fromList(raw));
      return;
    }
    if (raw is String) {
      _handleIncomingMessage(raw);
    } else {
      _handleIncomingMessage(raw.toString());
    }
  }

  void _tryHandleMetroChatTrack({
    required String rawId,
    required String rawTitle,
    required String fallbackUsername,
    String? albumMarker,
    int? timestampMs,
  }) {
    final isChat = rawId.startsWith(_chatTrackPrefix) || albumMarker == '__argn_chat__';
    final isReact = rawId.startsWith(_reactionTrackPrefix) || albumMarker == '__argn_react__';
    if (!isChat && !isReact) return;

    final prefix = isChat ? _chatTrackPrefix : _reactionTrackPrefix;
    final body = rawId.startsWith(prefix) ? rawId.substring(prefix.length) : '';
    String msgId = body.isNotEmpty ? body : 'm_${DateTime.now().microsecondsSinceEpoch}';
    String username = fallbackUsername.isNotEmpty ? fallbackUsername : 'Friend';
    String content = rawTitle;
    int ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

    if (body.startsWith('{')) {
      try {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        msgId = decoded['id']?.toString() ?? msgId;
        username = decoded['u']?.toString() ?? username;
        content = decoded['t']?.toString() ?? content;
        ts = (decoded['ts'] as num?)?.toInt() ?? ts;
      } catch (_) {}
    }

    if (content.trim().isEmpty) return;

    if (isChat) {
      if (_seenChatMessageIds.contains(msgId)) return;
      _appendChatMessage(
        id: msgId,
        fromPeerId: '',
        username: username,
        text: content,
        timestampMs: ts,
      );
      if (isHost) {
        _relayMetroChatOrReactionToGuests(
          isReaction: false,
          msgId: msgId,
          username: username,
          content: content,
          timestampMs: ts,
        );
      }
    } else {
      if (_seenChatMessageIds.contains('r_$msgId')) return;
      _seenChatMessageIds.add('r_$msgId');
      _appendLocalReaction('', username, content, ts);
      if (isHost) {
        _relayMetroChatOrReactionToGuests(
          isReaction: true,
          msgId: msgId,
          username: username,
          content: content,
          timestampMs: ts,
        );
      }
    }
  }

  void _calibrateClockFromServerHint(int serverTimestampMs) {
    if (serverTimestampMs <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final diff = serverTimestampMs - now;
    // Ignore absurd/epoch-mismatched hints (> 1 hour)
    if (diff.abs() > 3600000) return;
    if (!_clockSync.isSynchronized) {
      _clockSync.recordSample(t0: now - 40, t1: serverTimestampMs, t3: now);
    }
  }

  void _handleIncomingBinaryRelay(Uint8List frame) {
    try {
      final env = RelayProtoCodec.decodeEnvelope(frame);
      switch (env.type) {
        case 'capabilities':
          break;

        case 'pong':
          final pong = RelayProtoCodec.decodePong(env.payload);
          final t3 = DateTime.now().millisecondsSinceEpoch;
          final serverMid = pong.serverSendMs > 0
              ? pong.serverSendMs
              : pong.serverReceiveMs;
          if (pong.clientTimeMs > 0 && serverMid > 0) {
            _clockSync.recordSample(t0: pong.clientTimeMs, t1: serverMid, t3: t3);
          }
          notifyListeners();
          break;

        case 'room_created':
          final rc = RelayProtoCodec.decodeRoomCreated(env.payload);
          _myPeerId = rc.userId;
          _myRole = ListenRole.host;
          _settings.setListenTogetherRoomCode(rc.roomCode);
          _roomState = RoomState(
            code: rc.roomCode,
            hostPeerId: rc.userId,
            controlMode: ListenControlMode.hostOnly,
            isLocked: false,
            peers: [
              ListenPeer(
                id: rc.userId,
                username: _settings.listenTogetherUsername,
                role: ListenRole.host,
                joinedAt: DateTime.now(),
              ),
            ],
          );
          _isConnecting = false;
          _errorMessage = null;
          if (_playerController?.currentTrack != null) {
            broadcastPlayback(
              track: _playerController!.currentTrack!,
              positionMs: _playerController!.positionMs,
              isPlaying: _playerController!.isPlaying,
            );
          }
          notifyListeners();
          break;

        case 'join_request':
          final req = RelayProtoCodec.decodeUserEvent(env.payload);
          if (_autoApproveJoins) {
            approveJoinRequest(req.userId);
          } else {
            _pendingJoinRequests.removeWhere((r) => r.userId == req.userId);
            _pendingJoinRequests.add(req);
            notifyListeners();
          }
          break;

        case 'join_approved':
          final ja = RelayProtoCodec.decodeJoinApproved(env.payload);
          _myPeerId = ja.userId;
          final st = ja.state;
          final isMeHost = st != null && st.hostId == ja.userId;
          _myRole = isMeHost ? ListenRole.host : ListenRole.listener;
          _settings.setListenTogetherRoomCode(ja.roomCode);
          if (st != null && st.lastUpdateMs > 0) {
            _calibrateClockFromServerHint(st.lastUpdateMs);
          }

          final peers = (st?.users ?? const [])
              .map((u) => ListenPeer(
                    id: u.userId,
                    username: u.username.isNotEmpty ? u.username : 'Listener',
                    role: u.isHost ? ListenRole.host : ListenRole.listener,
                    joinedAt: DateTime.now(),
                  ))
              .toList();

          PlaybackSyncState? syncState;
          if (st?.currentTrack != null) {
            final nowLocal = DateTime.now().millisecondsSinceEpoch;
            syncState = PlaybackSyncState(
              track: st!.currentTrack,
              anchorPositionMs: st.positionMs,
              anchorServerTimestampMs:
                  st.lastUpdateMs > 0 ? st.lastUpdateMs : _clockSync.serverNowMs,
              receivedAtLocalMs: nowLocal,
              isPlaying: st.isPlaying,
              version: st.revision > 0 ? st.revision : 1,
            );
          }

          _roomState = RoomState(
            code: ja.roomCode,
            hostPeerId: st?.hostId ?? '',
            controlMode: ListenControlMode.hostOnly,
            isLocked: false,
            peers: peers,
            playbackState: syncState,
            queue: st?.queue ?? const [],
          );
          _isConnecting = false;
          _errorMessage = null;
          if (syncState != null) {
            _applyPlaybackSyncState(syncState);
          }
          notifyListeners();
          break;

        case 'join_rejected':
          final reason = RelayProtoCodec.decodeReason(env.payload);
          _errorMessage = reason.isNotEmpty ? reason : 'Join request declined';
          _isConnecting = false;
          notifyListeners();
          break;

        case 'user_joined':
          final uj = RelayProtoCodec.decodeUserEvent(env.payload);
          if (_roomState != null) {
            final updated = List<ListenPeer>.from(_roomState!.peers)
              ..removeWhere((p) => p.id == uj.userId)
              ..add(ListenPeer(
                id: uj.userId,
                username: uj.username.isNotEmpty ? uj.username : 'Friend',
                role: ListenRole.listener,
                joinedAt: DateTime.now(),
              ));
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updated,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'user_left':
        case 'user_disconnected':
          final ul = RelayProtoCodec.decodeUserEvent(env.payload);
          if (_roomState != null) {
            final updated = List<ListenPeer>.from(_roomState!.peers)
              ..removeWhere((p) => p.id == ul.userId);
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updated,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'host_changed':
          final hc = RelayProtoCodec.decodeHostChanged(env.payload);
          if (_roomState != null) {
            if (_myPeerId == hc.newHostId) {
              _myRole = ListenRole.host;
            }
            final updated = _roomState!.peers
                .map((p) => p.copyWith(
                      role: p.id == hc.newHostId
                          ? ListenRole.host
                          : ListenRole.listener,
                    ))
                .toList();
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: hc.newHostId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updated,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'sync_playback':
        case 'playback_action':
          final pa = RelayProtoCodec.decodePlaybackAction(env.payload);
          // 1. Intercept ArgonMusic Live Chat & Reactions tunnelled in set_volume
          if (pa.trackId.startsWith(_chatTrackPrefix) ||
              pa.trackId.startsWith(_reactionTrackPrefix)) {
            _tryHandleMetroChatTrack(
              rawId: pa.trackId,
              rawTitle: '',
              fallbackUsername: 'Friend',
            );
            return;
          }
          if (pa.action == 'set_volume') {
            return;
          }

          // 2. Ignore our own echoed playback commands (relays often omit originUserId)
          if (pa.originUserId.isNotEmpty && pa.originUserId == _myPeerId) {
            return;
          }
          if (isHost && _roomState?.controlMode == ListenControlMode.hostOnly) {
            return;
          }
          if (_lastLocalControlSentAt != null &&
              DateTime.now().difference(_lastLocalControlSentAt!).inMilliseconds < 1500) {
            return;
          }

          if (pa.serverTimeMs > 0) {
            _calibrateClockFromServerHint(pa.serverTimeMs);
          }

          // 3. Cloud Relay relays emit synthetic pause(0) + seek(0) immediately after change_track
          // while awaiting buffer_ready; guests must not double-pause or rewind while loading.
          final justChangedSameTrack = _lastTrackChangeAppliedId == pa.trackId &&
              _lastTrackChangeAppliedAt != null &&
              DateTime.now().difference(_lastTrackChangeAppliedAt!).inMilliseconds < 3000;
          if (justChangedSameTrack &&
              ((pa.action == 'pause' || pa.action == 'seek') && pa.positionMs == 0)) {
            return;
          }

          final prevTrack = _roomState?.playbackState?.track;
          final activeTrack = pa.trackInfo ?? prevTrack ?? _playerController?.currentTrack;
          final nowLocal = DateTime.now().millisecondsSinceEpoch;
          final serverTs = pa.serverTimeMs > 0
              ? pa.serverTimeMs
              : _clockSync.serverNowMs;
          final isPlayAction = pa.action == 'play' ||
              pa.action == 'change_track' ||
              (pa.action == 'seek' &&
                  (_roomState?.playbackState?.isPlaying ?? true));

          if (pa.queue.isNotEmpty && _roomState != null) {
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: _roomState!.peers,
              playbackState: _roomState!.playbackState,
              queue: pa.queue,
            );
            _suppressDepth++;
            try {
              _playerController?.setQueueItems(pa.queue);
            } finally {
              _suppressDepth--;
            }
          }

          if (pa.action == 'change_track' && activeTrack != null) {
            _lastTrackChangeAppliedId = activeTrack.id;
            _lastTrackChangeAppliedAt = DateTime.now();
          }

          if (activeTrack != null) {
            final rev = _lastPlaybackVersion + 1;
            _applyPlaybackSyncState(
              PlaybackSyncState(
                track: activeTrack,
                anchorPositionMs: pa.positionMs,
                anchorServerTimestampMs: serverTs,
                receivedAtLocalMs: nowLocal,
                isPlaying: pa.action == 'pause' ? false : isPlayAction,
                version: rev,
              ),
            );
          }
          break;

        case 'sync_state':
          final ss = RelayProtoCodec.decodeSyncState(env.payload);
          if (ss.lastUpdateMs > 0) {
            _calibrateClockFromServerHint(ss.lastUpdateMs);
          }
          if (ss.queue.isNotEmpty && _roomState != null) {
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: _roomState!.peers,
              playbackState: _roomState!.playbackState,
              queue: ss.queue,
            );
            _suppressDepth++;
            try {
              _playerController?.setQueueItems(ss.queue);
            } finally {
              _suppressDepth--;
            }
          }
          if (ss.currentTrack != null) {
            final rev = ss.revision > _lastPlaybackVersion
                ? ss.revision
                : _lastPlaybackVersion + 1;
            _applyPlaybackSyncState(
              PlaybackSyncState(
                track: ss.currentTrack,
                anchorPositionMs: ss.positionMs,
                anchorServerTimestampMs: ss.lastUpdateMs > 0
                    ? ss.lastUpdateMs
                    : _clockSync.serverNowMs,
                receivedAtLocalMs: DateTime.now().millisecondsSinceEpoch,
                isPlaying: ss.isPlaying,
                version: rev,
              ),
            );
          }
          break;

        case 'buffer_wait':
          if (isHost) return;
          final bw = RelayProtoCodec.decodeBufferWait(env.payload);
          _bufferingStatus = bw.waitingFor.isNotEmpty
              ? 'Syncing with ${bw.waitingFor.length} friend(s)...'
              : 'Syncing playback...';
          notifyListeners();
          break;

        case 'buffer_complete':
          _bufferingStatus = null;
          if (!isHost &&
              _playerController != null &&
              !_playerController!.isLoadingTrack &&
              _playerController!.playbackState == 'paused' &&
              (_roomState?.playbackState?.isPlaying ?? true)) {
            _suppressDepth++;
            unawaited(_playerController!.resume().whenComplete(() {
              Future.delayed(const Duration(milliseconds: 250), () {
                if (_suppressDepth > 0) _suppressDepth--;
              });
            }));
          }
          notifyListeners();
          break;

        case 'suggestion_received':
          final sr = RelayProtoCodec.decodeSuggestionReceived(env.payload);
          if (sr.track != null) {
            if (sr.track!.id.startsWith(_chatTrackPrefix) ||
                sr.track!.id.startsWith(_reactionTrackPrefix) ||
                sr.track!.albumName == '__argn_chat__' ||
                sr.track!.albumName == '__argn_react__') {
              _tryHandleMetroChatTrack(
                rawId: sr.track!.id,
                rawTitle: sr.track!.title,
                fallbackUsername: sr.fromUsername,
                albumMarker: sr.track!.albumName,
              );
              return;
            }
            if (!_suggestedTracks.any((t) => t.id == sr.track!.id)) {
              _suggestedTracks.add(sr.track!);
              notifyListeners();
            }
          }
          break;

        case 'kicked':
          final reason = RelayProtoCodec.decodeReason(env.payload);
          _errorMessage =
              reason.isNotEmpty ? reason : 'You were removed from the room';
          leaveRoom();
          break;

        case 'error':
          final err = RelayProtoCodec.decodeError(env.payload);
          if (err.code == 'unknown_message_type') {
            debugPrint('[ListenTogetherService] Ignored unsupported relay frame: ${err.message}');
            return;
          }
          _errorMessage =
              err.message.isNotEmpty ? err.message : 'Relay error (${err.code})';
          _isConnecting = false;
          notifyListeners();
          break;
      }
    } catch (e) {
      debugPrint('[ListenTogetherService] RelayProto decode error: $e');
    }
  }

  void _handleIncomingMessage(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final type = map['type'] as String? ?? '';

      switch (type) {
        case 'pong':
          final t0 = (map['clientTimestamp'] as num?)?.toInt() ?? 0;
          final t1 = (map['serverTimestamp'] as num?)?.toInt() ?? 0;
          final t3 = DateTime.now().millisecondsSinceEpoch;
          _clockSync.recordSample(t0: t0, t1: t1, t3: t3);
          notifyListeners();
          break;

        case 'room_joined':
          final code = map['roomCode'] as String? ?? '';
          _myPeerId = map['peerId'] as String?;
          _myRole = ListenRole.fromString(map['role'] as String? ?? 'listener');
          if (map['roomState'] is Map<String, dynamic>) {
            _roomState = RoomState.fromJson(map['roomState'] as Map<String, dynamic>);
          }
          _settings.setListenTogetherRoomCode(code);
          if (EmbeddedListenRelay.instance.isRunning &&
              EmbeddedListenRelay.instance.port != null &&
              code.isNotEmpty) {
            EmbeddedListenRelay.instance.startLanBroadcast(
              roomCode: code,
              port: EmbeddedListenRelay.instance.port!,
            );
          }
          _isConnecting = false;
          _errorMessage = null;

          if (_roomState?.playbackState != null) {
            _applyPlaybackSyncState(_roomState!.playbackState!);
          }
          notifyListeners();
          break;

        case 'room_meta_updated':
          if (_roomState != null) {
            _roomState = _roomState!.copyWith(
              roomName: map['roomName'] as String? ?? _roomState!.roomName,
              accentHex: map['accentHex'] as String? ?? _roomState!.accentHex,
              audioQuality: map['audioQuality'] is String
                  ? RoomAudioQuality.fromString(map['audioQuality'] as String)
                  : _roomState!.audioQuality,
              watchVideoMode: map['watchVideoMode'] as bool? ?? _roomState!.watchVideoMode,
            );
            notifyListeners();
          }
          break;

        case 'peer_joined':
          if (map['peer'] is Map<String, dynamic>) {
            final newPeer = ListenPeer.fromJson(map['peer'] as Map<String, dynamic>);
            if (_roomState != null) {
              final updated = List<ListenPeer>.from(_roomState!.peers)
                ..removeWhere((p) => p.id == newPeer.id)
                ..add(newPeer);
              _roomState = RoomState(
                code: _roomState!.code,
                hostPeerId: _roomState!.hostPeerId,
                controlMode: _roomState!.controlMode,
                isLocked: _roomState!.isLocked,
                peers: updated,
                playbackState: _roomState!.playbackState,
                queue: _roomState!.queue,
                skipVotesCount: _roomState!.skipVotesCount,
                skipVotesTotal: updated.length,
              );
              notifyListeners();
            }
          }
          break;

        case 'peer_left':
          final leftId = map['peerId'] as String?;
          if (_roomState != null && leftId != null) {
            final updated = List<ListenPeer>.from(_roomState!.peers)
              ..removeWhere((p) => p.id == leftId);
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updated,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
              skipVotesCount: _roomState!.skipVotesCount,
              skipVotesTotal: updated.length,
            );
            notifyListeners();
          }
          break;

        case 'host_migrated':
          final newHostId = map['newHostPeerId'] as String?;
          if (_roomState != null && newHostId != null) {
            if (_myPeerId == newHostId) {
              _myRole = ListenRole.host;
            }
            final updatedPeers = _roomState!.peers.map((p) {
              if (p.id == newHostId) {
                return p.copyWith(role: ListenRole.host);
              }
              return p;
            }).toList();

            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: newHostId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updatedPeers,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'playback_state':
          if (map['state'] is Map<String, dynamic>) {
            final state = PlaybackSyncState.fromJson(map['state'] as Map<String, dynamic>);
            _applyPlaybackSyncState(state);
          }
          break;

        case 'buffering_state':
          final allReady = map['allReady'] as bool? ?? true;
          final peerId = map['peerId'] as String? ?? '';
          final playAt = (map['playAtServerMs'] as num?)?.toInt();

          if (!allReady) {
            final peer = _roomState?.peers.firstWhere(
              (p) => p.id == peerId,
              orElse: () => ListenPeer(
                id: '',
                username: 'Peer',
                role: ListenRole.listener,
                joinedAt: DateTime.now(),
              ),
            );
            _bufferingStatus = 'Waiting for ${peer?.username ?? 'friends'}...';
          } else {
            _bufferingStatus = null;
            if (playAt != null &&
                _playerController != null &&
                !_playerController!.isPlaying) {
              final delayMs = playAt - _clockSync.serverNowMs;
              if (delayMs > 0) {
                Timer(Duration(milliseconds: delayMs), () {
                  _playerController?.resume();
                });
              } else {
                _playerController?.resume();
              }
            }
          }
          notifyListeners();
          break;

        case 'queue_state':
          if (map['tracks'] is List && _playerController != null) {
            final tracks = (map['tracks'] as List)
                .whereType<Map<String, dynamic>>()
                .map((j) => Track.fromJson(j))
                .toList();
            if (_roomState != null) {
              _roomState = RoomState(
                code: _roomState!.code,
                hostPeerId: _roomState!.hostPeerId,
                controlMode: _roomState!.controlMode,
                isLocked: _roomState!.isLocked,
                peers: _roomState!.peers,
                playbackState: _roomState!.playbackState,
                queue: tracks,
              );
            }
            _playerController!.setQueueItems(tracks);
            notifyListeners();
          }
          break;

        case 'track_suggested':
          if (map['track'] is Map<String, dynamic>) {
            final track = Track.fromJson(map['track'] as Map<String, dynamic>);
            if (!_suggestedTracks.any((t) => t.id == track.id)) {
              _suggestedTracks.add(track);
              notifyListeners();
            }
          }
          break;

        case 'skip_vote_update':
          final votes = (map['votes'] as num?)?.toInt() ?? 0;
          final req = (map['required'] as num?)?.toInt() ?? 0;
          if (_roomState != null) {
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: _roomState!.peers,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
              skipVotesCount: votes,
              skipVotesTotal: req * 2,
            );
            notifyListeners();
          }
          break;

        case 'skip_triggered':
          _playerController?.next();
          notifyListeners();
          break;

        case 'reaction_broadcast':
          final r = ReactionEvent.fromJson(map);
          final rid = map['id']?.toString() ?? '${r.fromPeerId}_${r.emoji}_${r.timestampMs}';
          if (_seenChatMessageIds.add('r_$rid')) {
            _activeReactions.add(r);
            notifyListeners();
            Timer(const Duration(milliseconds: 2500), () {
              _activeReactions.remove(r);
              notifyListeners();
            });
          }
          break;

        case 'chat_broadcast':
          final c = ChatMessage.fromJson(map);
          _appendChatMessage(
            id: c.id,
            fromPeerId: c.fromPeerId,
            username: c.username,
            text: c.text,
            timestampMs: c.timestampMs,
          );
          break;

        case 'control_mode_updated':
          final mode =
              ListenControlMode.fromString(map['mode'] as String? ?? 'hostOnly');
          if (_roomState != null) {
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: mode,
              isLocked: _roomState!.isLocked,
              peers: _roomState!.peers,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'room_lock_updated':
          final locked = map['isLocked'] as bool? ?? false;
          if (_roomState != null) {
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: locked,
              peers: _roomState!.peers,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'peer_role_updated':
          final targetId = map['peerId'] as String?;
          final roleStr = map['role'] as String? ?? 'listener';
          if (targetId != null && _roomState != null) {
            if (_myPeerId == targetId) {
              _myRole = ListenRole.fromString(roleStr);
            }
            final updated = _roomState!.peers.map((p) {
              if (p.id == targetId) {
                return p.copyWith(role: ListenRole.fromString(roleStr));
              }
              return p;
            }).toList();
            _roomState = RoomState(
              code: _roomState!.code,
              hostPeerId: _roomState!.hostPeerId,
              controlMode: _roomState!.controlMode,
              isLocked: _roomState!.isLocked,
              peers: updated,
              playbackState: _roomState!.playbackState,
              queue: _roomState!.queue,
            );
            notifyListeners();
          }
          break;

        case 'kicked':
          _errorMessage =
              map['reason'] as String? ?? 'You were removed from the room';
          leaveRoom();
          break;

        case 'error':
          _errorMessage = map['message'] as String? ?? 'Unknown error';
          _isConnecting = false;
          notifyListeners();
          break;
      }
    } catch (e) {
      debugPrint('[ListenTogetherService] Message parse error: $e');
    }
  }

  void _applyPlaybackSyncState(PlaybackSyncState state) {
    if (state.version <= _lastPlaybackVersion && _lastPlaybackVersion > 0) {
      return;
    }
    _lastPlaybackVersion = state.version;

    final stampedState = state.receivedAtLocalMs > 0
        ? state
        : PlaybackSyncState(
            track: state.track,
            anchorPositionMs: state.anchorPositionMs,
            anchorServerTimestampMs: state.anchorServerTimestampMs,
            receivedAtLocalMs: DateTime.now().millisecondsSinceEpoch,
            isPlaying: state.isPlaying,
            playbackRate: state.playbackRate,
            version: state.version,
          );

    if (_roomState != null) {
      _roomState = RoomState(
        code: _roomState!.code,
        hostPeerId: _roomState!.hostPeerId,
        controlMode: _roomState!.controlMode,
        isLocked: _roomState!.isLocked,
        peers: _roomState!.peers,
        playbackState: stampedState,
        queue: _roomState!.queue,
      );
    }

    if (_playerController == null || stampedState.track == null) return;

    final pc = _playerController!;
    final currentTrack = pc.currentTrack;
    final targetPosMs = stampedState.calculateEffectivePositionMs(
      currentServerTimestampMs: _clockSync.serverNowMs,
      currentLocalMs: DateTime.now().millisecondsSinceEpoch,
      isClockSynchronized: _clockSync.isSynchronized,
    );

    if (currentTrack?.id != stampedState.track!.id) {
      _suppressLocalBroadcast = true;
      _suppressDepth++;
      _lastTrackChangeAppliedId = stampedState.track!.id;
      _lastTrackChangeAppliedAt = DateTime.now();

      unawaited(() async {
        try {
          await pc.playTrackItem(
            stampedState.track!,
            initialPositionMs: targetPosMs > 1200 ? targetPosMs : null,
          );
          if (!isSessionActive) return;
          final latest = _roomState?.playbackState;
          final shouldPlay = latest?.isPlaying ?? stampedState.isPlaying;
          if (!shouldPlay && pc.playbackState != 'paused') {
            pc.pause();
          }
          if (_isBinaryRelayMode && stampedState.track != null) {
            _sendRelayProto(
              'buffer_ready',
              RelayProtoCodec.encodeBufferReady(
                stampedState.track!.id,
                revision: stampedState.version,
              ),
            );
          }
        } finally {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (_suppressDepth > 0) _suppressDepth--;
            if (_suppressDepth == 0) _suppressLocalBroadcast = false;
          });
        }
      }());
      return;
    }

    // Same track: if playTrackItem is still resolving/loading the stream, let it finish cleanly
    // instead of firing a duplicate resume() or mid-init seek() that cuts playback.
    if (pc.isLoadingTrack) {
      return;
    }

    _suppressLocalBroadcast = true;
    _suppressDepth++;
    try {
      if (stampedState.isPlaying && pc.playbackState == 'paused') {
        unawaited(pc.resume());
      } else if (!stampedState.isPlaying && pc.isPlaying) {
        pc.pause();
      }

      if ((targetPosMs - pc.positionMs).abs() > 2200) {
        final now = DateTime.now();
        if (_lastHardSeekAt == null || now.difference(_lastHardSeekAt!).inMilliseconds >= 3000) {
          _lastHardSeekAt = now;
          pc.seek(targetPosMs);
        }
      }
    } finally {
      Future.delayed(const Duration(milliseconds: 450), () {
        if (_suppressDepth > 0) _suppressDepth--;
        if (_suppressDepth == 0) _suppressLocalBroadcast = false;
      });
    }
  }

  void _sendPing() {
    if (!_isConnected) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_isBinaryRelayMode) {
      _pingSequence++;
      final track = _playerController?.currentTrack;
      _sendRelayProto(
        'ping',
        RelayProtoCodec.encodePing(
          clientTimeMs: now,
          sequence: _pingSequence,
          trackId: track?.id,
          positionMs: track != null ? _playerController?.positionMs : null,
          capturedAtServerMs: _clockSync.serverNowMs,
        ),
      );
    } else {
      _sendJson({
        'type': 'ping',
        'clientTimestamp': now,
      });
    }
  }

  void _startPeriodicPing() {
    _pingTimer?.cancel();
    _sendPing();
    _pingTimer = Timer.periodic(const Duration(seconds: 8), (_) => _sendPing());
  }

  void _startDriftMonitoring() {
    _driftMonitorTimer?.cancel();
    _driftMonitorTimer = Timer.periodic(const Duration(milliseconds: 2000), (_) {
      if (!isSessionActive || _playerController == null || isHost) return;
      final pc = _playerController!;
      if (pc.isLoadingTrack || pc.playbackState != 'playing') return;
      final state = _roomState?.playbackState;
      if (state == null || !state.isPlaying || state.track?.id != pc.currentTrack?.id) return;

      // Give freshly started tracks 3 seconds to settle before evaluating drift
      if (_lastTrackChangeAppliedAt != null &&
          DateTime.now().difference(_lastTrackChangeAppliedAt!).inMilliseconds < 3000) {
        return;
      }

      final nowLocal = DateTime.now().millisecondsSinceEpoch;
      final targetPosMs = state.calculateEffectivePositionMs(
        currentServerTimestampMs: _clockSync.serverNowMs,
        currentLocalMs: nowLocal,
        isClockSynchronized: _clockSync.isSynchronized,
      );

      final dur = pc.durationMs > 0 ? pc.durationMs : (state.track?.durationMs ?? 0);
      if (targetPosMs < 0 || (dur > 0 && targetPosMs >= dur - 2000)) return;

      final absDrift = (pc.positionMs - targetPosMs).abs();
      if (absDrift <= 2500) return;

      // Enforce 7s cooldown between hard seeks so unstable buffers never cut audio repeatedly
      final now = DateTime.now();
      if (_lastHardSeekAt != null && now.difference(_lastHardSeekAt!).inMilliseconds < 7000) {
        return;
      }

      _lastHardSeekAt = now;
      _suppressLocalBroadcast = true;
      _suppressDepth++;
      try {
        pc.seek(targetPosMs);
      } finally {
        Future.delayed(const Duration(milliseconds: 450), () {
          if (_suppressDepth > 0) _suppressDepth--;
          if (_suppressDepth == 0) _suppressLocalBroadcast = false;
        });
      }
    });
  }

  void _handleDisconnect(String reason) {
    _isConnected = false;
    _isConnecting = false;
    _errorMessage = reason;
    _teardownSession();
    notifyListeners();
  }

  void _teardownSession() {
    _pingTimer?.cancel();
    _driftMonitorTimer?.cancel();
    _socketSub?.cancel();
    _socket = null;
    _isConnected = false;
    _isConnecting = false;
    _isBinaryRelayMode = false;
    _isCloudRelay = false;
    _activeRelayLabel = '';
    _roomState = null;
    _myPeerId = null;
    _myRole = ListenRole.listener;
    _lastPlaybackVersion = 0;
    _hostSequence = 0;
    _lastBroadcastTrackId = null;
    _suppressLocalBroadcast = false;
    _suppressDepth = 0;
    _lastLocalControlSentAt = null;
    _lastTrackChangeAppliedAt = null;
    _lastTrackChangeAppliedId = null;
    _lastHardSeekAt = null;
    _seenChatMessageIds.clear();
    _pendingJoinRequests.clear();
    _chatMessages.clear();
    _activeReactions.clear();
    _suggestedTracks.clear();
    _clockSync.reset();
    _driftController.reset();
    _settings.setListenTogetherActive(false);

    if (_playerController != null && _playerController!.speed != 1.0) {
      _playerController!.setSpeed(1.0);
    }
  }

  @override
  void dispose() {
    _teardownSession();
    super.dispose();
  }
}
