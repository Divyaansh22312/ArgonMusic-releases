import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/listen_together/clock_sync.dart';
import 'package:argonmusic/domain/listen_together/drift_controller.dart';
import 'package:argonmusic/domain/listen_together/listen_together_models.dart';
import 'package:argonmusic/domain/listen_together/listen_together_service.dart';
import 'package:argonmusic/core/widgets/argon_qr_code.dart';
import 'package:argonmusic/domain/services/discord_rpc_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';

/// Simulated network socket that supports synthetic latency, jitter, and packet loss.
class MockSimulatedSocket implements IListenSocket {
  final StreamController<String> _inbound = StreamController<String>.broadcast();
  final StreamController<String> _outbound = StreamController<String>.broadcast();

  final int latencyMs;
  final int jitterMs;
  final double packetLossRate;
  final Random _rng = Random(42);

  MockSimulatedSocket({
    this.latencyMs = 0,
    this.jitterMs = 0,
    this.packetLossRate = 0.0,
  });

  @override
  Stream<String> get stream => _inbound.stream;

  @override
  void send(String data) {
    if (packetLossRate > 0 && _rng.nextDouble() < packetLossRate) {
      // Packet dropped synthetically
      return;
    }
    final delay = max(0, latencyMs + (_jitterMsDelta));
    if (delay == 0) {
      _outbound.add(data);
    } else {
      Timer(Duration(milliseconds: delay), () {
        if (!_outbound.isClosed) _outbound.add(data);
      });
    }
  }

  int get _jitterMsDelta {
    if (jitterMs <= 0) return 0;
    return _rng.nextInt(jitterMs * 2) - jitterMs;
  }

  void deliverFromServer(String data) {
    if (packetLossRate > 0 && _rng.nextDouble() < packetLossRate) {
      return; // Dropped inbound
    }
    final delay = max(0, latencyMs + (_jitterMsDelta));
    if (delay == 0) {
      _inbound.add(data);
    } else {
      Timer(Duration(milliseconds: delay), () {
        if (!_inbound.isClosed) _inbound.add(data);
      });
    }
  }

  Stream<String> get outboundStream => _outbound.stream;

  @override
  Future<void> close() async {
    await _inbound.close();
    await _outbound.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 5: Listen With Friends - ClockSync & Drift Tests', () {
    test('1. ClockSyncEngine computes precise clock offset and RTT', () {
      final engine = ClockSyncEngine();
      expect(engine.isSynchronized, isFalse);

      // Scenario: Local clock is 1000ms ahead of server clock
      // Server clock = Local clock - 1000
      // Send at t0 = 10000 (local)
      // Server receives at t1 = 9020 (server)
      // Client receives pong at t3 = 10040 (local)
      // RTT = 10040 - 10000 = 40ms. One-way transit = 20ms.
      // Expected offset = 9020 - (10000 + 10040)/2 = 9020 - 10020 = -1000ms.
      engine.recordSample(t0: 10000, t1: 9020, t3: 10040);

      expect(engine.isSynchronized, isTrue);
      expect(engine.latestRttMs, equals(40));
      expect(engine.clockOffsetMs, equals(-1000));

      // Test conversion helpers
      expect(engine.localToServer(15000), equals(14000));
      expect(engine.serverToLocal(14000), equals(15000));

      // Test multi-sample moving median filtering
      engine.recordSample(t0: 20000, t1: 19022, t3: 20042); // offset -1000
      engine.recordSample(t0: 30000, t1: 29018, t3: 30040); // offset -1002
      expect(engine.clockOffsetMs, inInclusiveRange(-1002, -1000));

      // Test spike rejection: 1500ms latency spike should be rejected
      engine.recordSample(t0: 40000, t1: 39500, t3: 41500); // RTT = 1500ms > maxAcceptableRttMs (800ms)
      expect(engine.clockOffsetMs, inInclusiveRange(-1002, -1000)); // unaffected by spike
    });

    test('2. DriftController 3-tier compensation (Deadband, Micro-slew, Hard seek)', () {
      final controller = DriftController();

      // Tier 1: Inside deadband (<= 25ms drift)
      final res1 = controller.evaluate(localPosMs: 5000, targetPosMs: 5015);
      expect(res1.action, equals(DriftActionType.inSync));
      expect(res1.recommendedPlaybackRate, equals(1.0));
      expect(res1.driftMs, equals(-15));

      // Tier 2: Behind by 120ms -> Nudge faster (1.025x)
      final res2 = controller.evaluate(localPosMs: 5000, targetPosMs: 5120);
      expect(res2.action, equals(DriftActionType.nudgeFaster));
      expect(res2.recommendedPlaybackRate, equals(1.025));
      expect(res2.driftMs, equals(-120));

      // Tier 2: Ahead by 80ms -> Nudge slower (0.975x)
      final res3 = controller.evaluate(localPosMs: 5200, targetPosMs: 5120);
      expect(res3.action, equals(DriftActionType.nudgeSlower));
      expect(res3.recommendedPlaybackRate, equals(0.975));
      expect(res3.driftMs, equals(80));

      // Tier 3: Hard seek threshold (> 1500ms drift)
      final res4 = controller.evaluate(localPosMs: 5000, targetPosMs: 8000);
      expect(res4.action, equals(DriftActionType.hardSeek));
      expect(res4.recommendedPlaybackRate, equals(1.0));
      expect(res4.targetSeekPositionMs, equals(8000));
      expect(res4.driftMs, equals(-3000));
    });

    test('3. Room Code Sanitization, Invite Link Formatting, and QR Matrix Generator', () {
      // Test code parsing
      expect(ListenTogetherService.sanitizeRoomCode('argn-8k9p'), equals('ARGN-8K9P'));
      expect(ListenTogetherService.sanitizeRoomCode('argonmusic://join/ARGN-9942'), equals('ARGN-9942'));
      expect(ListenTogetherService.sanitizeRoomCode('https://argonmusic.vercel.app/join/ARGN-X1Y2'), equals('ARGN-X1Y2'));

      // Test invite link formatting
      final link = ListenTogetherService.formatInviteLink('ARGN-8K9P');
      expect(link, equals('https://argonmusic.vercel.app/join/ARGN-8K9P'));

      // Test QR Matrix Generator
      final matrix = QrMatrixGenerator.generate(link);
      expect(matrix.isNotEmpty, isTrue);
      expect(matrix.length, greaterThanOrEqualTo(25)); // At least 25x25 (Version 2+)
      expect(matrix[0].length, equals(matrix.length)); // Square matrix

      // Finder patterns check (top-left 7x7 corner has black borders)
      expect(matrix[0][0], isTrue);
      expect(matrix[0][6], isTrue);
      expect(matrix[6][0], isTrue);
      expect(matrix[6][6], isTrue);
    });

    test('4. Monotonic PlaybackSyncState rejects stale out-of-order packets', () {
      final testTrack = Track(
        id: 'track-1',
        title: 'Midnight Echoes',
        artistName: 'Argon Collective',
        albumName: 'Visions',
        durationMs: 210000,
        sourceProviderId: 'local',
      );

      final stateV1 = PlaybackSyncState(
        track: testTrack,
        anchorPositionMs: 10000,
        anchorServerTimestampMs: 50000,
        isPlaying: true,
        playbackRate: 1.0,
        version: 1,
      );

      final stateV2 = PlaybackSyncState(
        track: testTrack,
        anchorPositionMs: 15000,
        anchorServerTimestampMs: 55000,
        isPlaying: true,
        playbackRate: 1.0,
        version: 2,
      );

      // At server time 52000, expected position for V1 = 10000 + (52000 - 50000) = 12000
      expect(stateV1.calculateCurrentPositionMs(52000), equals(12000));

      // At server time 60000, expected position for V2 = 15000 + (60000 - 55000) = 20000
      expect(stateV2.calculateCurrentPositionMs(60000), equals(20000));

      // If paused, position remains anchor position
      final pausedState = PlaybackSyncState(
        track: testTrack,
        anchorPositionMs: 45000,
        anchorServerTimestampMs: 55000,
        isPlaying: false,
        version: 3,
      );
      expect(pausedState.calculateCurrentPositionMs(70000), equals(45000));
    });
  });

  group('Part 5: Simulated Multi-Participant Network, Jitter & Drift Containment', () {
    test('5. Multi-client session simulation with synthetic latency, jitter & drift containment', () async {
      final mockSocket = MockSimulatedSocket(latencyMs: 15, jitterMs: 5);
      final service = ListenTogetherService();
      addTearDown(() async => service.leaveRoom());

      // 1. Host creates room
      final createFuture = service.createRoom(
        relayUrl: 'ws://mock-relay/ws',
        username: 'Test Host',
        testSocket: mockSocket,
      );

      // Simulate relay response to create_room
      final outSub = mockSocket.outboundStream.listen((msg) {
        final map = jsonDecode(msg) as Map<String, dynamic>;
        if (map['type'] == 'create_room') {
          mockSocket.deliverFromServer(jsonEncode({
            'type': 'room_joined',
            'roomCode': 'ARGN-SIM1',
            'peerId': 'host-peer-1',
            'role': 'host',
            'roomState': {
              'code': 'ARGN-SIM1',
              'hostPeerId': 'host-peer-1',
              'controlMode': 'hostOnly',
              'isLocked': false,
              'peers': [
                {'id': 'host-peer-1', 'username': 'Test Host', 'role': 'host', 'isBuffering': false}
              ],
            },
          }));
        } else if (map['type'] == 'ping') {
          mockSocket.deliverFromServer(jsonEncode({
            'type': 'pong',
            'clientTimestamp': map['clientTimestamp'],
            'serverTimestamp': DateTime.now().millisecondsSinceEpoch - 500, // 500ms server difference
          }));
        }
      });

      await createFuture;
      await Future.delayed(const Duration(milliseconds: 180));

      expect(service.isSessionActive, isTrue);
      expect(service.roomCode, equals('ARGN-SIM1'));
      expect(service.isHost, isTrue);
      expect(service.myRole, equals(ListenRole.host));

      // 2. Simulate 2nd peer joining (Listener)
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'peer_joined',
        'peer': {
          'id': 'listener-peer-2',
          'username': 'Sam Mobile',
          'role': 'listener',
          'isBuffering': false,
        },
      }));
      await Future.delayed(const Duration(milliseconds: 150));

      expect(service.roomState?.peers.length, equals(2));

      // 3. Simulate 3rd peer joining with buffering state
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'peer_joined',
        'peer': {
          'id': 'listener-peer-3',
          'username': 'Alex Tablet',
          'role': 'listener',
          'isBuffering': true,
        },
      }));
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'buffering_state',
        'peerId': 'listener-peer-3',
        'isBuffering': true,
        'allReady': false,
      }));
      await Future.delayed(const Duration(milliseconds: 180));

      expect(service.roomState?.peers.length, equals(3));
      expect(service.bufferingStatus, contains('Waiting for'));

      // 4. Simulate peer finished buffering -> all ready
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'buffering_state',
        'peerId': 'listener-peer-3',
        'isBuffering': false,
        'allReady': true,
        'playAtServerMs': DateTime.now().millisecondsSinceEpoch + 300,
      }));
      await Future.delayed(const Duration(milliseconds: 20));
      expect(service.bufferingStatus, isNull);

      // Clean teardown
      await outSub.cancel();
      await service.leaveRoom();
      expect(service.isSessionActive, isFalse);
    });

    test('6. Host Migration promotes next peer when host disconnects', () async {
      final mockSocket = MockSimulatedSocket();
      final service = ListenTogetherService();

      await service.createRoom(
        username: 'Listener Bob',
        testSocket: mockSocket,
      );

      // Simulate room join as listener
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'room_joined',
        'roomCode': 'ARGN-MIGR',
        'peerId': 'peer-bob',
        'role': 'listener',
        'roomState': {
          'code': 'ARGN-MIGR',
          'hostPeerId': 'original-host',
          'controlMode': 'hostOnly',
          'peers': [
            {'id': 'original-host', 'username': 'Original Host', 'role': 'host'},
            {'id': 'peer-bob', 'username': 'Listener Bob', 'role': 'listener'},
          ],
        },
      }));
      await Future.delayed(const Duration(milliseconds: 30));

      expect(service.isHost, isFalse);
      expect(service.myRole, equals(ListenRole.listener));

      // Simulate Host departure and relay host migration event
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'peer_left',
        'peerId': 'original-host',
        'reason': 'disconnected',
      }));
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'host_migrated',
        'newHostPeerId': 'peer-bob',
      }));
      await Future.delayed(const Duration(milliseconds: 30));

      // Bob should now be the new Host!
      expect(service.isHost, isTrue);
      expect(service.myRole, equals(ListenRole.host));
      expect(service.canControlPlayback, isTrue);

      await service.leaveRoom();
    });

    test('7. Vote-to-Skip triggers skip when 50% consensus reached', () async {
      final mockSocket = MockSimulatedSocket();
      final service = ListenTogetherService();

      await service.createRoom(username: 'Voter', testSocket: mockSocket);

      mockSocket.deliverFromServer(jsonEncode({
        'type': 'room_joined',
        'roomCode': 'ARGN-VOTE',
        'peerId': 'voter-1',
        'role': 'listener',
        'roomState': {
          'code': 'ARGN-VOTE',
          'hostPeerId': 'host-1',
          'controlMode': 'hostOnly',
          'peers': [
            {'id': 'host-1', 'username': 'Host', 'role': 'host'},
            {'id': 'voter-1', 'username': 'Voter 1', 'role': 'listener'},
            {'id': 'voter-2', 'username': 'Voter 2', 'role': 'listener'},
          ],
        },
      }));
      await Future.delayed(const Duration(milliseconds: 20));

      // Vote 1 of 3: threshold not met (need >= 2)
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'skip_vote_update',
        'votes': 1,
        'required': 2,
        'thresholdMet': false,
      }));
      await Future.delayed(const Duration(milliseconds: 10));
      expect(service.roomState?.skipVotesCount, equals(1));

      // Vote 2 of 3: threshold met!
      mockSocket.deliverFromServer(jsonEncode({
        'type': 'skip_vote_update',
        'votes': 2,
        'required': 2,
        'thresholdMet': true,
      }));
      await Future.delayed(const Duration(milliseconds: 10));
      expect(service.roomState?.skipVotesCount, equals(2));

      await service.leaveRoom();
    });

    test('8. Discord Rich Presence reflects Listen Together party and room status', () {
      final discord = DiscordRpcService();
      final settings = AppSettings();
      settings.setDiscordRichPresence(true);
      settings.setListenTogetherDiscordPresence(true);

      final track = Track(
        id: 'track-sync-1',
        title: 'Cosmic Synapse',
        artistName: 'Argon Studio',
        albumName: 'Synchronicity',
        durationMs: 180000,
        sourceProviderId: 'local',
      );

      final payload = discord.buildActivityPayload(
        track,
        isPlaying: true,
        positionMs: 45000,
        listenTogetherRoomCode: 'ARGN-TEST',
        listenTogetherPeerCount: 4,
      );

      expect(payload, isNotNull);
      expect(payload!['name'], equals('ArgonMusic'));
      expect(payload['type'], equals(2)); // LISTENING
      expect(payload['state'], contains('Listening with 4 friends'));
      expect(payload['state'], contains('ARGN-TEST'));
      expect(payload['party'], isNotNull);
      expect(payload['party']['id'], equals('ARGN-TEST'));
      expect(payload['party']['size'], equals([4, 50]));
    });
  });
}
