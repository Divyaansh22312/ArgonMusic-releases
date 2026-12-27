import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../models/music_models.dart';

/// Pure-Dart Protobuf wire encoder & decoder for the `listentogether.proto`
/// (RelayProto / OpenLyrics / Cloud Relay) public WebSocket relay protocol.
class RelayProtoCodec {
  const RelayProtoCodec._();

  static const int _wireVarint = 0;
  static const int _wireFixed64 = 1;
  static const int _wireBytes = 2;
  static const int _wireFixed32 = 5;

  // =========================================================================
  // Low-level Protobuf wire writer/reader
  // =========================================================================

  static void _writeVarint(BytesBuilder out, int value) {
    // Handle signed 64-bit values encoded as two's-complement varints
    var v = value;
    for (int i = 0; i < 10; i++) {
      final byte = v & 0x7F;
      v = (v >> 7) & 0x01FFFFFFFFFFFFFF; // logical shift for 64-bit Dart int
      if (v == 0) {
        out.addByte(byte);
        return;
      }
      out.addByte(byte | 0x80);
    }
  }

  static void _writeTag(BytesBuilder out, int field, int wireType) {
    _writeVarint(out, (field << 3) | wireType);
  }

  static void _writeString(BytesBuilder out, int field, String? value) {
    if (value == null || value.isEmpty) return;
    final bytes = utf8.encode(value);
    _writeTag(out, field, _wireBytes);
    _writeVarint(out, bytes.length);
    out.add(bytes);
  }

  static void _writeBytes(BytesBuilder out, int field, Uint8List value) {
    if (value.isEmpty) return;
    _writeTag(out, field, _wireBytes);
    _writeVarint(out, value.length);
    out.add(value);
  }

  static void _writeBool(BytesBuilder out, int field, bool value) {
    if (!value) return;
    _writeTag(out, field, _wireVarint);
    out.addByte(1);
  }

  static void _writeInt64(BytesBuilder out, int field, int value) {
    if (value == 0) return;
    _writeTag(out, field, _wireVarint);
    _writeVarint(out, value);
  }

  static void _writeFloat(BytesBuilder out, int field, double value) {
    if (value == 0.0) return;
    _writeTag(out, field, _wireFixed32);
    final bd = ByteData(4)..setFloat32(0, value, Endian.little);
    out.add(bd.buffer.asUint8List());
  }

  static Map<int, List<dynamic>> _decodeFields(Uint8List data) {
    final fields = <int, List<dynamic>>{};
    int offset = 0;

    int readVarint() {
      int result = 0;
      int shift = 0;
      while (offset < data.length) {
        final b = data[offset++];
        result |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) break;
        shift += 7;
        if (shift > 63) break;
      }
      return result;
    }

    while (offset < data.length) {
      final tag = readVarint();
      final field = tag >> 3;
      final wire = tag & 0x07;
      if (field == 0) break;

      switch (wire) {
        case _wireVarint:
          fields.putIfAbsent(field, () => []).add(readVarint());
          break;
        case _wireFixed64:
          if (offset + 8 > data.length) return fields;
          final bd = ByteData.sublistView(data, offset, offset + 8);
          fields.putIfAbsent(field, () => []).add(bd.getInt64(0, Endian.little));
          offset += 8;
          break;
        case _wireBytes:
          final len = readVarint();
          if (len < 0 || offset + len > data.length) return fields;
          fields.putIfAbsent(field, () => []).add(
                Uint8List.sublistView(data, offset, offset + len),
              );
          offset += len;
          break;
        case _wireFixed32:
          if (offset + 4 > data.length) return fields;
          final bd = ByteData.sublistView(data, offset, offset + 4);
          fields.putIfAbsent(field, () => []).add(bd.getFloat32(0, Endian.little));
          offset += 4;
          break;
        default:
          return fields;
      }
    }
    return fields;
  }

  static String _str(Map<int, List<dynamic>> f, int id) {
    final v = f[id]?.lastOrNull;
    if (v is Uint8List) return utf8.decode(v, allowMalformed: true);
    return '';
  }

  static int _int(Map<int, List<dynamic>> f, int id) {
    final v = f[id]?.lastOrNull;
    return v is int ? v : 0;
  }

  static bool _bool(Map<int, List<dynamic>> f, int id) {
    final v = f[id]?.lastOrNull;
    return v is int ? v != 0 : false;
  }

  static Uint8List? _bytes(Map<int, List<dynamic>> f, int id) {
    final v = f[id]?.lastOrNull;
    return v is Uint8List ? v : null;
  }

  static List<Uint8List> _bytesList(Map<int, List<dynamic>> f, int id) {
    return (f[id] ?? const []).whereType<Uint8List>().toList();
  }

  static List<String> _strList(Map<int, List<dynamic>> f, int id) {
    return (f[id] ?? const [])
        .whereType<Uint8List>()
        .map((b) => utf8.decode(b, allowMalformed: true))
        .toList();
  }

  // =========================================================================
  // Envelope encode / decode
  // =========================================================================

  static Uint8List encodeEnvelope(
    String type,
    Uint8List payload, {
    int requestId = 0,
  }) {
    final out = BytesBuilder();
    _writeString(out, 1, type);
    _writeBytes(out, 2, payload);
    _writeInt64(out, 4, requestId);
    return out.toBytes();
  }

  static ({String type, Uint8List payload, int requestId}) decodeEnvelope(
    Uint8List frame,
  ) {
    final f = _decodeFields(frame);
    final type = _str(f, 1);
    var payload = _bytes(f, 2) ?? Uint8List(0);
    final compressed = _bool(f, 3);
    final requestId = _int(f, 4);
    if (compressed && payload.isNotEmpty) {
      payload = Uint8List.fromList(gzip.decode(payload));
    }
    return (type: type, payload: payload, requestId: requestId);
  }

  // =========================================================================
  // Client -> Server payloads
  // =========================================================================

  static Uint8List encodeCapabilities({
    String clientVersion = '3.5.1',
    List<String> features = const ['request_id', 'drift_report'],
  }) {
    final out = BytesBuilder();
    _writeBool(out, 1, true); // supports_protobuf
    _writeBool(out, 2, true); // supports_compression
    _writeString(out, 3, clientVersion);
    for (final feat in features) {
      _writeString(out, 4, feat);
    }
    return out.toBytes();
  }

  static Uint8List encodeCreateRoom(String username) {
    final out = BytesBuilder();
    _writeString(out, 1, username);
    return out.toBytes();
  }

  static Uint8List encodeJoinRoom(String roomCode, String username) {
    final out = BytesBuilder();
    _writeString(out, 1, roomCode);
    _writeString(out, 2, username);
    return out.toBytes();
  }

  static Uint8List encodeApproveJoin(String userId) {
    final out = BytesBuilder();
    _writeString(out, 1, userId);
    return out.toBytes();
  }

  static Uint8List encodeRejectJoin(String userId, {String reason = 'Declined by host'}) {
    final out = BytesBuilder();
    _writeString(out, 1, userId);
    _writeString(out, 2, reason);
    return out.toBytes();
  }

  static Uint8List encodeKickUser(String userId, {String reason = 'Removed by host'}) {
    final out = BytesBuilder();
    _writeString(out, 1, userId);
    _writeString(out, 2, reason);
    return out.toBytes();
  }

  static Uint8List encodeTransferHost(String newHostId) {
    final out = BytesBuilder();
    _writeString(out, 1, newHostId);
    return out.toBytes();
  }

  static Uint8List encodeTrackInfo(Track t, {String? suggestedBy}) {
    final out = BytesBuilder();
    _writeString(out, 1, t.id);
    _writeString(out, 2, t.title);
    _writeString(out, 3, t.artistName);
    _writeString(out, 4, t.albumName);
    _writeInt64(out, 5, t.durationMs > 0 ? t.durationMs : 180000);
    _writeString(out, 6, t.coverUrl ?? '');
    _writeString(out, 7, suggestedBy ?? '');
    return out.toBytes();
  }

  static Uint8List encodePlaybackAction({
    required String action,
    String? trackId,
    int positionMs = 0,
    Track? trackInfo,
    bool insertNext = false,
    List<Track> queue = const [],
    String? queueTitle,
    double volume = 1.0,
    int hostSequence = 0,
    bool replaceQueue = false,
  }) {
    final out = BytesBuilder();
    _writeString(out, 1, action);
    _writeString(out, 2, trackId ?? trackInfo?.id ?? '');
    _writeInt64(out, 3, positionMs);
    if (trackInfo != null) {
      _writeBytes(out, 4, encodeTrackInfo(trackInfo));
    }
    _writeBool(out, 5, insertNext);
    for (final qt in queue) {
      _writeBytes(out, 6, encodeTrackInfo(qt));
    }
    _writeString(out, 7, queueTitle ?? '');
    _writeFloat(out, 8, volume);
    _writeBool(out, 12, replaceQueue);
    _writeInt64(out, 14, hostSequence);
    return out.toBytes();
  }

  static Uint8List encodePing({
    required int clientTimeMs,
    int sequence = 0,
    String? trackId,
    int? positionMs,
    int? capturedAtServerMs,
  }) {
    final out = BytesBuilder();
    _writeInt64(out, 1, clientTimeMs);
    _writeInt64(out, 2, sequence);
    if (trackId != null && positionMs != null) {
      _writeBool(out, 3, true);
      _writeString(out, 4, trackId);
      _writeInt64(out, 5, positionMs);
      _writeInt64(out, 6, capturedAtServerMs ?? clientTimeMs);
    }
    return out.toBytes();
  }

  static Uint8List encodeBufferReady(String trackId, {int revision = 0}) {
    final out = BytesBuilder();
    _writeString(out, 1, trackId);
    _writeInt64(out, 2, revision);
    return out.toBytes();
  }

  static Uint8List encodeSuggestTrack(Track track) {
    final out = BytesBuilder();
    _writeBytes(out, 1, encodeTrackInfo(track));
    return out.toBytes();
  }

  // =========================================================================
  // Server -> Client decoders
  // =========================================================================

  static Track decodeTrackInfo(Uint8List data) {
    final f = _decodeFields(data);
    final cover = _str(f, 6);
    return Track(
      id: _str(f, 1),
      title: _str(f, 2),
      artistName: _str(f, 3).isNotEmpty ? _str(f, 3) : 'Unknown Artist',
      albumName: _str(f, 4),
      durationMs: _int(f, 5),
      coverUrl: cover.isNotEmpty ? cover : null,
      sourceProviderId: 'youtube',
    );
  }

  static ({String userId, String username, bool isHost, bool isConnected})
      decodeUserInfo(Uint8List data) {
    final f = _decodeFields(data);
    return (
      userId: _str(f, 1),
      username: _str(f, 2),
      isHost: _bool(f, 3),
      isConnected: _bool(f, 4),
    );
  }

  static ({
    String roomCode,
    String hostId,
    List<({String userId, String username, bool isHost, bool isConnected})> users,
    Track? currentTrack,
    bool isPlaying,
    int positionMs,
    int lastUpdateMs,
    List<Track> queue,
    int revision,
  }) decodeRoomState(Uint8List data) {
    final f = _decodeFields(data);
    final users = _bytesList(f, 3).map(decodeUserInfo).toList();
    final ctBytes = _bytes(f, 4);
    final currentTrack = ctBytes != null ? decodeTrackInfo(ctBytes) : null;
    final queue = _bytesList(f, 9).map(decodeTrackInfo).toList();
    return (
      roomCode: _str(f, 1),
      hostId: _str(f, 2),
      users: users,
      currentTrack: (currentTrack != null && currentTrack.id.isNotEmpty) ? currentTrack : null,
      isPlaying: _bool(f, 5),
      positionMs: _int(f, 6),
      lastUpdateMs: _int(f, 7),
      queue: queue,
      revision: _int(f, 10),
    );
  }

  static ({String roomCode, String userId, String sessionToken})
      decodeRoomCreated(Uint8List data) {
    final f = _decodeFields(data);
    return (
      roomCode: _str(f, 1),
      userId: _str(f, 2),
      sessionToken: _str(f, 3),
    );
  }

  static ({String userId, String username}) decodeUserEvent(Uint8List data) {
    final f = _decodeFields(data);
    return (userId: _str(f, 1), username: _str(f, 2));
  }

  static ({
    String roomCode,
    String userId,
    String sessionToken,
    ({
      String roomCode,
      String hostId,
      List<({String userId, String username, bool isHost, bool isConnected})> users,
      Track? currentTrack,
      bool isPlaying,
      int positionMs,
      int lastUpdateMs,
      List<Track> queue,
      int revision,
    })? state,
  }) decodeJoinApproved(Uint8List data) {
    final f = _decodeFields(data);
    final stBytes = _bytes(f, 4);
    return (
      roomCode: _str(f, 1),
      userId: _str(f, 2),
      sessionToken: _str(f, 3),
      state: stBytes != null ? decodeRoomState(stBytes) : null,
    );
  }

  static ({
    String action,
    String trackId,
    int positionMs,
    Track? trackInfo,
    List<Track> queue,
    String queueTitle,
    int serverTimeMs,
    int revision,
    bool replaceQueue,
    String originUserId,
  }) decodePlaybackAction(Uint8List data) {
    final f = _decodeFields(data);
    final tiBytes = _bytes(f, 4);
    final ti = tiBytes != null ? decodeTrackInfo(tiBytes) : null;
    return (
      action: _str(f, 1),
      trackId: _str(f, 2),
      positionMs: _int(f, 3),
      trackInfo: (ti != null && ti.id.isNotEmpty) ? ti : null,
      queue: _bytesList(f, 6).map(decodeTrackInfo).toList(),
      queueTitle: _str(f, 7),
      serverTimeMs: _int(f, 9),
      revision: _int(f, 10),
      replaceQueue: _bool(f, 12),
      originUserId: _str(f, 13),
    );
  }

  static ({
    Track? currentTrack,
    bool isPlaying,
    int positionMs,
    int lastUpdateMs,
    List<Track> queue,
    int revision,
  }) decodeSyncState(Uint8List data) {
    final f = _decodeFields(data);
    final ctBytes = _bytes(f, 1);
    final ct = ctBytes != null ? decodeTrackInfo(ctBytes) : null;
    return (
      currentTrack: (ct != null && ct.id.isNotEmpty) ? ct : null,
      isPlaying: _bool(f, 2),
      positionMs: _int(f, 3),
      lastUpdateMs: _int(f, 4),
      queue: _bytesList(f, 5).map(decodeTrackInfo).toList(),
      revision: _int(f, 7),
    );
  }

  static ({int clientTimeMs, int serverReceiveMs, int serverSendMs})
      decodePong(Uint8List data) {
    final f = _decodeFields(data);
    return (
      clientTimeMs: _int(f, 1),
      serverReceiveMs: _int(f, 2),
      serverSendMs: _int(f, 3),
    );
  }

  static ({String code, String message}) decodeError(Uint8List data) {
    final f = _decodeFields(data);
    return (code: _str(f, 1), message: _str(f, 2));
  }

  static ({String trackId, List<String> waitingFor}) decodeBufferWait(
      Uint8List data) {
    final f = _decodeFields(data);
    return (trackId: _str(f, 1), waitingFor: _strList(f, 2));
  }

  static String decodeTrackIdOnly(Uint8List data) => _str(_decodeFields(data), 1);

  static String decodeReason(Uint8List data) => _str(_decodeFields(data), 1);

  static ({String newHostId, String newHostName}) decodeHostChanged(
      Uint8List data) {
    final f = _decodeFields(data);
    return (newHostId: _str(f, 1), newHostName: _str(f, 2));
  }

  static ({String suggestionId, String fromUsername, Track? track})
      decodeSuggestionReceived(Uint8List data) {
    final f = _decodeFields(data);
    final tBytes = _bytes(f, 4);
    return (
      suggestionId: _str(f, 1),
      fromUsername: _str(f, 3),
      track: tBytes != null ? decodeTrackInfo(tBytes) : null,
    );
  }
}
