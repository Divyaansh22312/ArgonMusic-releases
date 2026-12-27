import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Lightweight embedded in-app WebSocket relay server for ArgonMusic.
/// Allows Listen Together sessions to work flawlessly over local Wi-Fi / LAN
/// or on localhost without requiring an external internet server.
class EmbeddedListenRelay {
  static final EmbeddedListenRelay instance = EmbeddedListenRelay._internal();
  EmbeddedListenRelay._internal();

  static const int defaultPort = 8088;
  static const int udpBroadcastPort = 8089;

  HttpServer? _server;
  RawDatagramSocket? _udpSocket;
  Timer? _udpBroadcastTimer;
  bool get isRunning => _server != null;
  int? get port => _server?.port;

  // In-memory rooms: roomCode -> List of active WebSocket peers
  final Map<String, List<_RelayPeer>> _rooms = {};
  final Map<String, Map<String, dynamic>> _roomPlaybackStates = {};
  final Map<String, List<dynamic>> _roomQueues = {};

  /// Resolves the local machine's IPv4 address on the current network interface.
  static Future<String?> getLocalIpAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) {
            return addr.address;
          }
        }
      }
    } catch (e) {
      debugPrint('[EmbeddedListenRelay] Error resolving local IP: $e');
    }
    return '127.0.0.1';
  }

  static Future<List<({String roomCode, String host, int port})>> discoverLanRooms({
    Duration timeout = const Duration(milliseconds: 1400),
  }) async {
    final found = <String, ({String roomCode, String host, int port})>{};
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        udpBroadcastPort,
        reuseAddress: true,
      );
      sock.broadcastEnabled = true;
      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });
      final sub = sock.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = sock?.receive();
          if (dg == null) return;
          try {
            final map = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
            if (map['type'] == 'argon_listen_together') {
              final code = (map['roomCode'] as String? ?? '').trim();
              final host = (map['host'] as String? ?? dg.address.address).trim();
              final port = (map['port'] as num?)?.toInt() ?? defaultPort;
              if (code.isNotEmpty && host.isNotEmpty) {
                found['$host:$port'] = (roomCode: code, host: host, port: port);
              }
            }
          } catch (_) {}
        }
      });
      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (e) {
      debugPrint('[EmbeddedListenRelay] LAN discovery note: $e');
    } finally {
      sock?.close();
    }
    return found.values.toList();
  }

  /// Starts the embedded WebSocket relay server.
  Future<int> start({int listenPort = defaultPort}) async {
    if (_server != null) return _server!.port;

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, listenPort);
      debugPrint('[EmbeddedListenRelay] Server started on port ${_server!.port}');

      _server!.listen(_handleHttpRequest, onError: (e) {
        debugPrint('[EmbeddedListenRelay] Server error: $e');
      });

      return _server!.port;
    } catch (e) {
      debugPrint('[EmbeddedListenRelay] Failed to bind port $listenPort, attempting ephemeral: $e');
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        _server!.listen(_handleHttpRequest);
        return _server!.port;
      } catch (err) {
        debugPrint('[EmbeddedListenRelay] Critical server bind failure: $err');
        rethrow;
      }
    }
  }

  /// Begins broadcasting room discovery packets on the local subnet via UDP.
  Future<void> startLanBroadcast({required String roomCode, required int port}) async {
    stopLanBroadcast();
    try {
      final localIp = await getLocalIpAddress() ?? '127.0.0.1';
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _udpSocket!.broadcastEnabled = true;

      final payload = utf8.encode(jsonEncode({
        'type': 'argon_listen_together',
        'roomCode': roomCode,
        'host': localIp,
        'port': port,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      }));

      _udpBroadcastTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        try {
          _udpSocket?.send(payload, InternetAddress('255.255.255.255'), udpBroadcastPort);
        } catch (_) {}
      });
      debugPrint('[EmbeddedListenRelay] LAN UDP broadcast started for room $roomCode at $localIp:$port');
    } catch (e) {
      debugPrint('[EmbeddedListenRelay] LAN UDP broadcast init note: $e');
    }
  }

  void stopLanBroadcast() {
    _udpBroadcastTimer?.cancel();
    _udpBroadcastTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
  }

  /// Handles incoming HTTP and WebSocket upgrade requests.
  void _handleHttpRequest(HttpRequest request) async {
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        _handleNewClient(socket);
      } catch (e) {
        debugPrint('[EmbeddedListenRelay] WebSocket upgrade failed: $e');
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
      }
    } else {
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'status': 'online',
          'service': 'ArgonMusic Embedded Listen Relay',
          'rooms': _rooms.length,
        }));
      await request.response.close();
    }
  }

  void _handleNewClient(WebSocket socket) {
    _RelayPeer? peer;

    socket.listen(
      (data) {
        try {
          final msg = jsonDecode(data.toString()) as Map<String, dynamic>;
          final type = msg['type'] as String?;

          switch (type) {
            case 'ping':
              final cTs = msg['clientTimestamp'] ?? DateTime.now().millisecondsSinceEpoch;
              socket.add(jsonEncode({
                'type': 'pong',
                'clientTimestamp': cTs,
                'serverTimestamp': DateTime.now().millisecondsSinceEpoch,
              }));
              break;

            case 'create_room':
              final username = msg['username'] as String? ?? 'Host';
              final roomCode = msg['roomCode'] as String? ?? _generateCode();
              final peerId = 'peer_${DateTime.now().microsecondsSinceEpoch}';

              peer = _RelayPeer(
                id: peerId,
                username: username,
                role: 'host',
                roomCode: roomCode,
                socket: socket,
              );

              _rooms[roomCode] = [peer!];

              socket.add(jsonEncode({
                'type': 'room_joined',
                'roomCode': roomCode,
                'peerId': peerId,
                'role': 'host',
                'roomState': _buildRoomStateJson(roomCode),
              }));
              break;

            case 'join_room':
              var roomCode = (msg['roomCode'] as String? ?? '').toUpperCase().trim();
              if ((roomCode == 'ARGN-LAN' || roomCode.isEmpty) && _rooms.isNotEmpty) {
                roomCode = _rooms.keys.first;
              }
              final username = msg['username'] as String? ?? 'Listener';
              final peerId = 'peer_${DateTime.now().microsecondsSinceEpoch}';

              if (!_rooms.containsKey(roomCode)) {
                socket.add(jsonEncode({
                  'type': 'error',
                  'message': 'Room $roomCode was not found on this host.',
                }));
                break;
              }

              final roomList = _rooms[roomCode]!;
              final role = roomList.isEmpty ? 'host' : 'listener';

              peer = _RelayPeer(
                id: peerId,
                username: username,
                role: role,
                roomCode: roomCode,
                socket: socket,
              );

              roomList.add(peer!);

              socket.add(jsonEncode({
                'type': 'room_joined',
                'roomCode': roomCode,
                'peerId': peerId,
                'role': role,
                'roomState': _buildRoomStateJson(roomCode),
              }));

              _broadcastToRoom(roomCode, {
                'type': 'peer_joined',
                'peer': {
                  'id': peerId,
                  'username': username,
                  'role': role,
                  'isBuffering': false,
                },
              }, excludePeerId: peerId);

              // Send active state if room has one
              if (_roomPlaybackStates.containsKey(roomCode)) {
                socket.add(jsonEncode({
                  'type': 'playback_state',
                  'state': _roomPlaybackStates[roomCode],
                }));
              }
              if (_roomQueues.containsKey(roomCode)) {
                socket.add(jsonEncode({
                  'type': 'queue_state',
                  'tracks': _roomQueues[roomCode],
                }));
              }
              break;

            case 'sync_playback':
              if (peer != null) {
                final state = msg['state'] as Map<String, dynamic>?;
                if (state != null) {
                  _roomPlaybackStates[peer!.roomCode] = state;
                  _broadcastToRoom(peer!.roomCode, {
                    'type': 'playback_state',
                    'state': state,
                  }, excludePeerId: peer!.id);
                }
              }
              break;

            case 'queue_update':
              if (peer != null) {
                final tracks = msg['tracks'] as List<dynamic>?;
                if (tracks != null) {
                  _roomQueues[peer!.roomCode] = tracks;
                  _broadcastToRoom(peer!.roomCode, {
                    'type': 'queue_state',
                    'tracks': tracks,
                  }, excludePeerId: peer!.id);
                }
              }
              break;

            case 'chat_message':
              if (peer != null) {
                final text = msg['text'] as String? ?? '';
                _broadcastToRoom(peer!.roomCode, {
                  'type': 'chat_broadcast',
                  'id': 'msg_${DateTime.now().microsecondsSinceEpoch}',
                  'fromPeerId': peer!.id,
                  'username': peer!.username,
                  'text': text,
                  'timestamp': DateTime.now().millisecondsSinceEpoch,
                });
              }
              break;

            case 'reaction':
              if (peer != null) {
                final emoji = msg['emoji'] as String? ?? '❤️';
                _broadcastToRoom(peer!.roomCode, {
                  'type': 'reaction_broadcast',
                  'fromPeerId': peer!.id,
                  'username': peer!.username,
                  'emoji': emoji,
                  'timestamp': DateTime.now().millisecondsSinceEpoch,
                });
              }
              break;

            case 'buffering':
              if (peer != null) {
                final isBuffering = msg['isBuffering'] as bool? ?? false;
                peer!.isBuffering = isBuffering;
                final peers = _rooms[peer!.roomCode] ?? [];
                final anyBuffering = peers.any((p) => p.isBuffering);
                _broadcastToRoom(peer!.roomCode, {
                  'type': 'buffering_state',
                  'peerId': peer!.id,
                  'isBuffering': isBuffering,
                  'allReady': !anyBuffering,
                  'playAtServerMs': anyBuffering ? null : DateTime.now().millisecondsSinceEpoch + 400,
                });
              }
              break;

            case 'suggest_track':
              if (peer != null && msg['track'] != null) {
                _broadcastToRoom(peer!.roomCode, {
                  'type': 'track_suggested',
                  'track': msg['track'],
                  'suggestedBy': peer!.username,
                });
              }
              break;

            case 'leave_room':
              _cleanupPeer(peer);
              break;
          }
        } catch (e) {
          debugPrint('[EmbeddedListenRelay] Message handling error: $e');
        }
      },
      onError: (err) {
        _cleanupPeer(peer);
      },
      onDone: () {
        _cleanupPeer(peer);
      },
      cancelOnError: true,
    );
  }

  void _broadcastToRoom(String roomCode, Map<String, dynamic> data, {String? excludePeerId}) {
    final peers = _rooms[roomCode];
    if (peers == null) return;

    final encoded = jsonEncode(data);
    for (final p in peers) {
      if (excludePeerId != null && p.id == excludePeerId) continue;
      try {
        p.socket.add(encoded);
      } catch (_) {}
    }
  }

  Map<String, dynamic> _buildRoomStateJson(String roomCode) {
    final peers = _rooms[roomCode] ?? [];
    final hostPeer = peers.where((p) => p.role == 'host').firstOrNull ?? peers.firstOrNull;
    return {
      'code': roomCode,
      'hostPeerId': hostPeer?.id ?? '',
      'controlMode': 'hostOnly',
      'isLocked': false,
      'peers': peers.map((p) => {
        'id': p.id,
        'username': p.username,
        'role': p.role,
        'isBuffering': p.isBuffering,
      }).toList(),
      if (_roomPlaybackStates.containsKey(roomCode)) 'playbackState': _roomPlaybackStates[roomCode],
      if (_roomQueues.containsKey(roomCode)) 'queue': _roomQueues[roomCode],
    };
  }

  void _cleanupPeer(_RelayPeer? peer) {
    if (peer == null) return;
    final peers = _rooms[peer.roomCode];
    if (peers != null) {
      final wasHost = peer.role == 'host';
      peers.removeWhere((p) => p.id == peer.id);
      if (peers.isEmpty) {
        _rooms.remove(peer.roomCode);
        _roomPlaybackStates.remove(peer.roomCode);
        _roomQueues.remove(peer.roomCode);
      } else {
        _broadcastToRoom(peer.roomCode, {
          'type': 'peer_left',
          'peerId': peer.id,
        });
        if (wasHost) {
          peers.first.role = 'host';
          _broadcastToRoom(peer.roomCode, {
            'type': 'host_migrated',
            'newHostPeerId': peers.first.id,
          });
        }
      }
    }
  }

  String _generateCode() {
    const chars = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final rand = DateTime.now().microsecondsSinceEpoch;
    final s = StringBuffer('ARGN-');
    for (var i = 0; i < 4; i++) {
      s.write(chars[(rand + i * 17) % chars.length]);
    }
    return s.toString();
  }

  Future<void> stop() async {
    stopLanBroadcast();
    for (final peers in _rooms.values) {
      for (final p in peers) {
        try {
          await p.socket.close();
        } catch (_) {}
      }
    }
    _rooms.clear();
    _roomPlaybackStates.clear();
    _roomQueues.clear();
    await _server?.close(force: true);
    _server = null;
    debugPrint('[EmbeddedListenRelay] Server stopped');
  }
}

class _RelayPeer {
  final String id;
  final String username;
  String role;
  final String roomCode;
  final WebSocket socket;
  bool isBuffering = false;

  _RelayPeer({
    required this.id,
    required this.username,
    required this.role,
    required this.roomCode,
    required this.socket,
  });
}
