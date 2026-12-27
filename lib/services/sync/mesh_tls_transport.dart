// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/tables/sync_outbox_table.dart';
import 'package:billbench/services/sync/lan_sync_service.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/peer_registry.dart';

/// Wire frame types for length-prefixed BillBench TLS mesh framing (`Phase 103`).
enum MeshFrameType {
  pairRequest(1),
  pairResponse(2),
  sessionChallenge(3),
  sessionAuth(4),
  sessionAck(5),
  heartbeatPing(6),
  heartbeatPong(7),
  deltaChunk(8),
  deltaAck(9),
  errorClose(255);

  const MeshFrameType(this.code);
  final int code;

  static MeshFrameType fromCode(int code) {
    for (final value in MeshFrameType.values) {
      if (value.code == code) return value;
    }
    throw ValidationFailure('Unknown mesh wire frame code: $code');
  }
}

/// Decoded length-prefixed wire frame (`BM01` + `type` + `uint32 BE length` + payload).
class MeshWireFrame {
  const MeshWireFrame({
    required this.type,
    required this.payloadBytes,
  });

  factory MeshWireFrame.json(MeshFrameType type, Map<String, dynamic> body) {
    return MeshWireFrame(
      type: type,
      payloadBytes: Uint8List.fromList(utf8.encode(jsonEncode(body))),
    );
  }

  final MeshFrameType type;
  final Uint8List payloadBytes;

  Map<String, dynamic> decodeJson() =>
      jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
}

/// Stateless length-prefixed frame encoder (`BM01` header = 9 bytes) (`Phase 103`).
abstract final class MeshFrameCodec {
  static const List<int> magic = <int>[0x42, 0x4D, 0x30, 0x31]; // "BM01"
  static const int headerSize = 9;
  static const int defaultMaxFrameBytes = 256 * 1024; // 256 KiB cap

  static Uint8List encode(
    MeshWireFrame frame, {
    int maxFrameBytes = defaultMaxFrameBytes,
  }) {
    final payloadLen = frame.payloadBytes.length;
    if (payloadLen > maxFrameBytes) {
      throw ValidationFailure(
        'Mesh frame payload ($payloadLen bytes) exceeds $maxFrameBytes limit.',
      );
    }
    final out = Uint8List(headerSize + payloadLen);
    out.setRange(0, 4, magic);
    out[4] = frame.type.code;
    final view = ByteData.sublistView(out);
    view.setUint32(5, payloadLen, Endian.big);
    out.setRange(headerSize, out.length, frame.payloadBytes);
    return out;
  }
}

/// Incremental TCP stream decoder handling partial reads and coalesced frames
/// without copying per-byte unnecessarily (`Phase 103`).
class MeshFrameDecoder {
  MeshFrameDecoder({this.maxFrameBytes = MeshFrameCodec.defaultMaxFrameBytes});

  final int maxFrameBytes;
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  List<MeshWireFrame> addChunk(List<int> chunk) {
    if (chunk.isNotEmpty) {
      _buffer.add(chunk);
    }
    final frames = <MeshWireFrame>[];
    var data = _buffer.toBytes();
    var offset = 0;

    while (data.length - offset >= MeshFrameCodec.headerSize) {
      if (data[offset] != MeshFrameCodec.magic[0] ||
          data[offset + 1] != MeshFrameCodec.magic[1] ||
          data[offset + 2] != MeshFrameCodec.magic[2] ||
          data[offset + 3] != MeshFrameCodec.magic[3]) {
        throw const ValidationFailure(
          'Invalid mesh frame magic header on TLS stream.',
        );
      }

      final type = MeshFrameType.fromCode(data[offset + 4]);
      final view = ByteData.sublistView(data, offset, data.length);
      final payloadLength = view.getUint32(5, Endian.big);
      if (payloadLength > maxFrameBytes) {
        throw ValidationFailure(
          'Incoming mesh frame length $payloadLength exceeds $maxFrameBytes.',
        );
      }

      final totalFrameBytes = MeshFrameCodec.headerSize + payloadLength;
      if (data.length - offset < totalFrameBytes) {
        break;
      }

      final payload = Uint8List.fromList(
        data.sublist(offset + MeshFrameCodec.headerSize, offset + totalFrameBytes),
      );
      frames.add(MeshWireFrame(type: type, payloadBytes: payload));
      offset += totalFrameBytes;
    }

    _buffer.clear();
    if (offset < data.length) {
      _buffer.add(data.sublist(offset));
    }
    return frames;
  }
}

/// Result returned when sending a chunked delta transfer over TLS (`Phase 103`).
class MeshDeltaAck {
  const MeshDeltaAck({
    required this.transferId,
    required this.accepted,
    required this.ackedIds,
    required this.totalChunksReceived,
    required this.payloadSha256Hex,
  });

  factory MeshDeltaAck.fromJson(Map<String, dynamic> json) {
    return MeshDeltaAck(
      transferId: json['transferId'] as String,
      accepted: json['accepted'] as bool? ?? false,
      ackedIds:
          (json['ackedIds'] as List<dynamic>? ?? const <dynamic>[]).cast<String>(),
      totalChunksReceived: json['totalChunksReceived'] as int? ?? 0,
      payloadSha256Hex: (json['payloadSha256Hex'] as String? ?? '').toLowerCase(),
    );
  }

  final String transferId;
  final bool accepted;
  final List<String> ackedIds;
  final int totalChunksReceived;
  final String payloadSha256Hex;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'transferId': transferId,
        'accepted': accepted,
        'ackedIds': ackedIds,
        'totalChunksReceived': totalChunksReceived,
        'payloadSha256Hex': payloadSha256Hex,
      };
}

/// Reassembles incoming `deltaChunk` frames into verified payloads (`Phase 103`).
class DeltaChunkReassembler {
  final Map<String, _ChunkAccumulator> _inFlight =
      <String, _ChunkAccumulator>{};

  Future<Map<String, dynamic>?> ingestChunk(Map<String, dynamic> chunkJson) async {
    final transferId = (chunkJson['transferId'] as String? ?? '').trim();
    final chunkIndex = chunkJson['chunkIndex'] as int? ?? -1;
    final totalChunks = chunkJson['totalChunks'] as int? ?? 0;
    final expectedSha = (chunkJson['wholeSha256Hex'] as String? ?? '').toLowerCase();
    final dataB64 = chunkJson['dataBase64'] as String? ?? '';

    if (transferId.isEmpty ||
        totalChunks <= 0 ||
        chunkIndex < 0 ||
        chunkIndex >= totalChunks) {
      throw const ValidationFailure('Invalid deltaChunk metadata.');
    }

    final acc = _inFlight.putIfAbsent(
      transferId,
      () => _ChunkAccumulator(
        totalChunks: totalChunks,
        wholeSha256Hex: expectedSha,
      ),
    );
    if (acc.totalChunks != totalChunks || acc.wholeSha256Hex != expectedSha) {
      _inFlight.remove(transferId);
      throw ValidationFailure(
        'Inconsistent deltaChunk headers for transfer "$transferId".',
      );
    }

    acc.chunks[chunkIndex] = Uint8List.fromList(base64.decode(dataB64));
    if (acc.chunks.length < totalChunks) {
      return null;
    }

    _inFlight.remove(transferId);
    final merged = BytesBuilder(copy: false);
    for (var i = 0; i < totalChunks; i++) {
      final part = acc.chunks[i];
      if (part == null) {
        throw ValidationFailure(
          'Missing chunk #$i for delta transfer "$transferId".',
        );
      }
      merged.add(part);
    }

    final rawBytes = merged.toBytes();
    final actualSha = await sha256Hex(rawBytes);
    if (!constantTimeStringEquals(actualSha, expectedSha)) {
      throw ValidationFailure(
        'Chunked delta SHA-256 mismatch for transfer "$transferId".',
      );
    }

    return jsonDecode(utf8.decode(rawBytes)) as Map<String, dynamic>;
  }
}

class _ChunkAccumulator {
  _ChunkAccumulator({
    required this.totalChunks,
    required this.wholeSha256Hex,
  });

  final int totalChunks;
  final String wholeSha256Hex;
  final Map<int, Uint8List> chunks = <int, Uint8List>{};
}

/// Callback invoked on [MeshTlsServer] after a complete, SHA-256-verified
/// encrypted delta payload has been reassembled from an authenticated peer.
typedef MeshDeltaHandler = Future<List<String>> Function(
  String peerNodeId,
  Map<String, dynamic> deltaPayload,
);

/// Mutual-authenticated TLS socket server listening on local Wi-Fi LAN (`Phase 103`).
class MeshTlsServer {
  MeshTlsServer({
    required this.identity,
    required this.pairingCoordinator,
    required this.onDeltaReceived,
    this.peerRegistry,
    this.clock = const SystemClock(),
    this.maxFrameBytes = MeshFrameCodec.defaultMaxFrameBytes,
    this.onTlsError,
  });

  final MeshNodeIdentity identity;
  final PairingHandshakeCoordinator pairingCoordinator;
  final MeshDeltaHandler onDeltaReceived;
  final PeerRegistry? peerRegistry;
  final AppClock clock;
  final int maxFrameBytes;
  final void Function(Object error, StackTrace stack)? onTlsError;

  SecureServerSocket? _server;
  StreamSubscription<SecureSocket>? _acceptSub;
  final Map<SecureSocket, StreamSubscription<Uint8List>> _clientSubscriptions =
      <SecureSocket, StreamSubscription<Uint8List>>{};
  final Random _random = Random.secure();
  bool _stopped = false;

  bool get isListening => _server != null;
  int? get boundPort => _server?.port;
  String? get boundHost => _server?.address.address;

  Future<int> start({
    dynamic address,
    int port = 0,
  }) async {
    if (_server != null) return _server!.port;
    _stopped = false;
    final bindAddr = address ?? InternetAddress.loopbackIPv4;
    final context = identity.createSecurityContext();
    final server = await SecureServerSocket.bind(
      bindAddr,
      port,
      context,
      requestClientCertificate: false,
      requireClientCertificate: false,
    );
    _server = server;
    _acceptSub = server.listen(
      _handleClientSocket,
      onError: (Object error, StackTrace stack) {
        onTlsError?.call(error, stack);
      },
      cancelOnError: false,
    );
    return server.port;
  }

  Future<void> stop() async {
    _stopped = true;
    await _acceptSub?.cancel();
    _acceptSub = null;
    for (final entry in _clientSubscriptions.entries.toList()) {
      await entry.value.cancel();
      entry.key.destroy();
    }
    _clientSubscriptions.clear();
    await _server?.close();
    _server = null;
  }

  void _handleClientSocket(SecureSocket socket) {
    if (_stopped) {
      socket.destroy();
      return;
    }
    unawaited(socket.done.catchError((Object _) {}));
    final decoder = MeshFrameDecoder(maxFrameBytes: maxFrameBytes);
    final reassembler = DeltaChunkReassembler();
    final challenge = List<int>.generate(32, (_) => _random.nextInt(256));
    String? authenticatedNodeId;

    // Immediately issue a fresh session challenge so already-paired peers can
    // mutually authenticate without re-entering a 6-digit PIN.
    _sendFrame(
      socket,
      MeshWireFrame.json(MeshFrameType.sessionChallenge, <String, dynamic>{
        'serverNodeId': identity.nodeId,
        'challengeBase64': base64.encode(challenge),
      }),
    );

    final sub = socket.listen(
      (Uint8List data) async {
        if (_stopped) return;
        try {
          final frames = decoder.addChunk(data);
          for (final frame in frames) {
            if (_stopped) return;
            if (frame.type == MeshFrameType.pairRequest) {
              final req = PairingRequestMessage.fromJson(frame.decodeJson());
              final outcome = await pairingCoordinator.verifyAndAcceptClientPairing(
                request: req,
                remoteHost: socket.remoteAddress.address,
                remotePort: socket.remotePort,
              );
              _sendFrame(
                socket,
                MeshWireFrame.json(
                  MeshFrameType.pairResponse,
                  outcome.response.toJson(),
                ),
              );
              if (outcome.pairedPeer != null) {
                authenticatedNodeId = outcome.pairedPeer!.nodeId;
                peerRegistry?.markPaired(
                  nodeId: outcome.pairedPeer!.nodeId,
                  displayName: outcome.pairedPeer!.displayName,
                  host: socket.remoteAddress.address,
                  port: socket.remotePort,
                  certFingerprintSha256: outcome.pairedPeer!.certFingerprintSha256,
                );
              } else {
                await socket.flush().catchError((Object _) {});
                await socket.close().catchError((Object _) {});
                return;
              }
              continue;
            }

            if (frame.type == MeshFrameType.sessionAuth) {
              final peer = await pairingCoordinator.verifySessionAuthHello(
                hello: frame.decodeJson(),
                sessionChallenge: challenge,
              );
              authenticatedNodeId = peer.nodeId;
              peerRegistry?.recordHeartbeat(nodeId: peer.nodeId);
              _sendFrame(
                socket,
                MeshWireFrame.json(MeshFrameType.sessionAck, <String, dynamic>{
                  'accepted': true,
                  'serverNodeId': identity.nodeId,
                }),
              );
              continue;
            }

            final peerNodeId = authenticatedNodeId;
            if (peerNodeId == null) {
              _sendErrorAndClose(
                socket,
                'Unauthenticated mesh session; complete pairing or sessionAuth first.',
              );
              return;
            }

            switch (frame.type) {
              case MeshFrameType.heartbeatPing:
                final ping = frame.decodeJson();
                peerRegistry?.recordHeartbeat(nodeId: peerNodeId);
                _sendFrame(
                  socket,
                  MeshWireFrame.json(MeshFrameType.heartbeatPong, <String, dynamic>{
                    'seq': ping['seq'] ?? 0,
                    'sentAtMs': ping['sentAtMs'] ?? 0,
                    'serverNowMs': clock.now().toUtc().millisecondsSinceEpoch,
                    'nodeId': identity.nodeId,
                  }),
                );
              case MeshFrameType.deltaChunk:
                final chunk = frame.decodeJson();
                final assembled = await reassembler.ingestChunk(chunk);
                if (assembled != null) {
                  final acked = await onDeltaReceived(peerNodeId, assembled);
                  final ack = MeshDeltaAck(
                    transferId: chunk['transferId'] as String,
                    accepted: true,
                    ackedIds: acked,
                    totalChunksReceived: chunk['totalChunks'] as int,
                    payloadSha256Hex: chunk['wholeSha256Hex'] as String,
                  );
                  _sendFrame(
                    socket,
                    MeshWireFrame.json(MeshFrameType.deltaAck, ack.toJson()),
                  );
                }
              default:
                _sendErrorAndClose(
                  socket,
                  'Unsupported client frame type ${frame.type.name}.',
                );
                return;
            }
          }
        } on Object catch (e) {
          _sendErrorAndClose(socket, e.toString());
        }
      },
      onDone: () {
        _clientSubscriptions.remove(socket);
      },
      onError: (_) {
        _clientSubscriptions.remove(socket);
      },
      cancelOnError: true,
    );
    _clientSubscriptions[socket] = sub;
  }

  void _sendFrame(SecureSocket socket, MeshWireFrame frame) {
    socket.add(MeshFrameCodec.encode(frame, maxFrameBytes: maxFrameBytes));
  }

  void _sendErrorAndClose(SecureSocket socket, String reason) {
    try {
      _sendFrame(
        socket,
        MeshWireFrame.json(MeshFrameType.errorClose, <String, dynamic>{
          'reason': reason,
        }),
      );
    } on Object {
      // Socket may already be closing.
    }
    unawaited(socket.close().catchError((Object _) {}));
  }
}

/// Lifecycle state of an outbound [MeshTlsClient] connection (`Phase 103`).
enum MeshClientConnectionState {
  disconnected,
  connecting,
  authenticating,
  connected,
  reconnecting,
}

/// Persistent mutual-TLS mesh client with chunked delta streaming, heartbeat
/// RTT tracking, and exponential backoff auto-reconnect (`Phase 103`).
///
/// Implements [LanPeerTransport] so existing `LanSyncService` outbox queues
/// seamlessly stream over encrypted self-signed TLS.
class MeshTlsClient implements LanPeerTransport {
  MeshTlsClient({
    required this.identity,
    required this.pairingCoordinator,
    required this.targetHost,
    required this.targetPort,
    required this.expectedPeerFingerprintSha256,
    this.targetNodeId,
    this.peerRegistry,
    this.clock = const SystemClock(),
    this.maxChunkBytes = 32 * 1024,
    this.initialReconnectDelay = const Duration(milliseconds: 50),
    this.maxReconnectDelay = const Duration(seconds: 4),
    this.maxReconnectAttempts = 6,
    this.requestTimeout = const Duration(seconds: 5),
  });

  final MeshNodeIdentity identity;
  final PairingHandshakeCoordinator pairingCoordinator;
  final String targetHost;
  final int targetPort;
  final String expectedPeerFingerprintSha256;
  final String? targetNodeId;
  final PeerRegistry? peerRegistry;
  final AppClock clock;
  final int maxChunkBytes;
  final Duration initialReconnectDelay;
  final Duration maxReconnectDelay;
  final int maxReconnectAttempts;
  final Duration requestTimeout;

  final StreamController<MeshClientConnectionState> _stateController =
      StreamController<MeshClientConnectionState>.broadcast();
  final StreamController<MeshWireFrame> _incomingFrames =
      StreamController<MeshWireFrame>.broadcast();

  MeshClientConnectionState _state = MeshClientConnectionState.disconnected;
  SecureSocket? _socket;
  StreamSubscription<Uint8List>? _socketSub;
  Completer<void>? _socketDisconnectSignal;
  Future<void>? _reconnectingFuture;
  bool _explicitlyClosed = false;
  int _transferCounter = 0;
  int _pingSeq = 0;

  MeshClientConnectionState get state => _state;
  Stream<MeshClientConnectionState> watchState() => _stateController.stream;

  /// Connects via TLS, verifies the peer's exact SHA-256 certificate
  /// fingerprint synchronously, and pairs via 6-digit QR/PIN handshake.
  Future<PairedPeerRecord> pairWithOffer({
    required PairingInviteQrPayload offer,
    required String enteredPinCode,
  }) async {
    _explicitlyClosed = false;
    _setState(MeshClientConnectionState.connecting);

    String? observedServerFp;
    final socket = await SecureSocket.connect(
      offer.host,
      offer.port,
      context: identity.createSecurityContext(),
      onBadCertificate: (X509Certificate cert) {
        observedServerFp = sha256HexSync(cert.der);
        return constantTimeStringEquals(
          observedServerFp!,
          offer.certFingerprintSha256,
        );
      },
    ).timeout(requestTimeout);

    if (observedServerFp == null && socket.peerCertificate != null) {
      observedServerFp = sha256HexSync(socket.peerCertificate!.der);
    }

    _attachSocket(socket);
    _setState(MeshClientConnectionState.authenticating);

    try {
      // Wait for initial server sessionChallenge banner (synchronizes frame stream)
      await _waitForFrame(MeshFrameType.sessionChallenge);

      final reqBundle = await pairingCoordinator.buildClientPairingRequest(
        offer: offer,
        enteredPinCode: enteredPinCode,
      );

      _sendFrame(
        socket,
        MeshWireFrame.json(
          MeshFrameType.pairRequest,
          reqBundle.message.toJson(),
        ),
      );

      final replyFrame = await _waitForFrame(MeshFrameType.pairResponse);
      final response = PairingResponseMessage.fromJson(replyFrame.decodeJson());

      final paired = await pairingCoordinator.finalizeClientPairing(
        offer: offer,
        clientNonceBase64: reqBundle.message.clientNonceBase64,
        derivedSharedKey: reqBundle.derivedSharedKey,
        response: response,
        observedTlsCertFingerprintSha256: observedServerFp ?? '',
      );

      peerRegistry?.markPaired(
        nodeId: paired.nodeId,
        displayName: paired.displayName,
        host: offer.host,
        port: offer.port,
        certFingerprintSha256: paired.certFingerprintSha256,
      );
      _setState(MeshClientConnectionState.connected);
      return paired;
    } on Object {
      await _teardownSocket();
      _setState(MeshClientConnectionState.disconnected);
      rethrow;
    }
  }

  /// Opens a mutually authenticated session against an already-paired counter.
  Future<void> connect() async {
    _explicitlyClosed = false;
    if (_state == MeshClientConnectionState.connected && _socket != null) {
      return;
    }
    await _connectAndAuthenticate();
  }

  /// Measures round-trip latency and updates [PeerRegistry] liveness.
  Future<int> sendHeartbeatPing() async {
    final socket = await _ensureConnectedSocket();
    final seq = ++_pingSeq;
    final startMs = clock.now().toUtc().millisecondsSinceEpoch;
    _sendFrame(
      socket,
      MeshWireFrame.json(MeshFrameType.heartbeatPing, <String, dynamic>{
        'seq': seq,
        'sentAtMs': startMs,
      }),
    );
    final pong = await _waitForFrame(
      MeshFrameType.heartbeatPong,
      where: (MeshWireFrame frame) => frame.decodeJson()['seq'] == seq,
    );
    final endMs = clock.now().toUtc().millisecondsSinceEpoch;
    final rtt = (endMs - startMs) < 0 ? 0 : (endMs - startMs);
    final peerId = pong.decodeJson()['nodeId'] as String? ?? targetNodeId;
    if (peerId != null) {
      peerRegistry?.recordHeartbeat(
        nodeId: peerId,
        rttMs: rtt,
        host: targetHost,
        port: targetPort,
      );
    }
    return rtt;
  }

  /// Streams [payload] as SHA-256-verified chunks over TLS, automatically
  /// reconnecting if the socket drops mid-transfer or between calls.
  Future<MeshDeltaAck> sendChunkedDelta(Map<String, dynamic> payload) async {
    Object? lastError;
    for (var attempt = 0; attempt <= maxReconnectAttempts; attempt++) {
      try {
        final socket = await _ensureConnectedSocket();
        final transferId = '${identity.nodeId}-${++_transferCounter}';
        final rawBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
        final wholeSha = await sha256Hex(rawBytes);

        final totalChunks = rawBytes.isEmpty
            ? 1
            : ((rawBytes.length + maxChunkBytes - 1) ~/ maxChunkBytes);

        for (var idx = 0; idx < totalChunks; idx++) {
          final start = idx * maxChunkBytes;
          final end = (start + maxChunkBytes < rawBytes.length)
              ? start + maxChunkBytes
              : rawBytes.length;
          final chunkBytes =
              rawBytes.isEmpty ? Uint8List(0) : rawBytes.sublist(start, end);

          _sendFrame(
            socket,
            MeshWireFrame.json(MeshFrameType.deltaChunk, <String, dynamic>{
              'transferId': transferId,
              'chunkIndex': idx,
              'totalChunks': totalChunks,
              'wholeSha256Hex': wholeSha,
              'dataBase64': base64.encode(chunkBytes),
            }),
          );
        }

        final ackFrame = await _waitForFrame(
          MeshFrameType.deltaAck,
          where: (MeshWireFrame frame) =>
              frame.decodeJson()['transferId'] == transferId,
        );
        return MeshDeltaAck.fromJson(ackFrame.decodeJson());
      } on SocketException catch (e) {
        lastError = e;
      } on TimeoutException catch (e) {
        lastError = e;
      } on StateError catch (e) {
        lastError = e;
      }

      if (_explicitlyClosed || attempt >= maxReconnectAttempts) break;
      await _teardownSocket();
      await reconnectWithBackoff(attempt: attempt);
    }
    throw PeripheralFailure(
      'Failed to stream encrypted delta to $targetHost:$targetPort.',
      cause: lastError,
    );
  }

  /// Interoperates with existing [LanSyncService] outbox batching.
  @override
  Future<Set<String>> sendBatch(List<SyncOutboxEvent> events) async {
    final ack = await sendChunkedDelta(<String, dynamic>{
      'events': events.map((SyncOutboxEvent e) => e.toJson()).toList(),
    });
    return ack.ackedIds.toSet();
  }

  Future<void> reconnectWithBackoff({int attempt = 0}) {
    final existing = _reconnectingFuture;
    if (existing != null) return existing;

    final completer = Completer<void>();
    _reconnectingFuture = completer.future;

    () async {
      try {
        _setState(MeshClientConnectionState.reconnecting);
        final mult = 1 << (attempt > 6 ? 6 : attempt);
        final baseMs = initialReconnectDelay.inMilliseconds * mult;
        final clampedMs = baseMs > maxReconnectDelay.inMilliseconds
            ? maxReconnectDelay.inMilliseconds
            : baseMs;
        final jitterMs = Random().nextInt(clampedMs ~/ 4 + 1);
        await Future<void>.delayed(Duration(milliseconds: clampedMs + jitterMs));
        if (_explicitlyClosed) {
          throw StateError('Client closed while reconnecting.');
        }
        await _connectAndAuthenticate();
        completer.complete();
      } on Object catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _reconnectingFuture = null;
      }
    }();

    return completer.future;
  }

  Future<void> close() async {
    _explicitlyClosed = true;
    await _teardownSocket();
    _setState(MeshClientConnectionState.disconnected);
    await _incomingFrames.close();
    await _stateController.close();
  }

  Future<SecureSocket> _ensureConnectedSocket() async {
    final existing = _socket;
    if (existing != null && _state == MeshClientConnectionState.connected) {
      return existing;
    }
    await _connectAndAuthenticate();
    return _socket!;
  }

  Future<void> _connectAndAuthenticate() async {
    _setState(MeshClientConnectionState.connecting);
    final peer = pairingCoordinator.peerByFingerprint(
          expectedPeerFingerprintSha256,
        ) ??
        (targetNodeId != null
            ? pairingCoordinator.peerByNodeId(targetNodeId!)
            : null);
    if (peer == null) {
      _setState(MeshClientConnectionState.disconnected);
      throw AuthFailure(
        'Cannot connect to unpaired peer ($expectedPeerFingerprintSha256).',
      );
    }

    final socket = await SecureSocket.connect(
      targetHost,
      targetPort,
      context: identity.createSecurityContext(),
      onBadCertificate: (X509Certificate cert) {
        final actualFp = sha256HexSync(cert.der);
        return constantTimeStringEquals(actualFp, expectedPeerFingerprintSha256);
      },
    ).timeout(requestTimeout);

    _attachSocket(socket);
    _setState(MeshClientConnectionState.authenticating);

    try {
      final challengeFrame = await _waitForFrame(MeshFrameType.sessionChallenge);
      final challengeB64 =
          challengeFrame.decodeJson()['challengeBase64'] as String;
      final hello = await pairingCoordinator.buildSessionAuthHello(
        peer: peer,
        sessionChallenge: base64.decode(challengeB64),
      );
      _sendFrame(socket, MeshWireFrame.json(MeshFrameType.sessionAuth, hello));

      final ackFrame = await _waitForFrame(MeshFrameType.sessionAck);
      if (ackFrame.decodeJson()['accepted'] != true) {
        throw const AuthFailure('Peer rejected TLS session authentication.');
      }
      _setState(MeshClientConnectionState.connected);
    } on Object {
      await _teardownSocket();
      rethrow;
    }
  }

  void _attachSocket(SecureSocket socket) {
    _socket = socket;
    final disconnectSignal = Completer<void>();
    _socketDisconnectSignal = disconnectSignal;
    // Prevent unhandled Zone errors if the underlying IOSink.done rejects on
    // abrupt TCP teardown / peer restart before reconnect completes.
    unawaited(
      socket.done.catchError((Object _) {
        _socket = null;
        if (!disconnectSignal.isCompleted) {
          disconnectSignal.complete();
        }
      }),
    );
    final decoder = MeshFrameDecoder();
    _socketSub = socket.listen(
      (Uint8List chunk) {
        try {
          for (final frame in decoder.addChunk(chunk)) {
            if (frame.type == MeshFrameType.errorClose) {
              final reason =
                  frame.decodeJson()['reason'] as String? ?? 'Unknown error';
              _incomingFrames.addError(AuthFailure(reason));
              continue;
            }
            if (!_incomingFrames.isClosed) {
              _incomingFrames.add(frame);
            }
          }
        } on Object catch (e, st) {
          if (!_incomingFrames.isClosed) {
            _incomingFrames.addError(e, st);
          }
        }
      },
      onDone: () {
        _socket = null;
        if (!disconnectSignal.isCompleted) {
          disconnectSignal.complete();
        }
        if (!_explicitlyClosed &&
            _state != MeshClientConnectionState.reconnecting) {
          _setState(MeshClientConnectionState.disconnected);
        }
      },
      onError: (_) {
        _socket = null;
        if (!disconnectSignal.isCompleted) {
          disconnectSignal.complete();
        }
        if (!_explicitlyClosed &&
            _state != MeshClientConnectionState.reconnecting) {
          _setState(MeshClientConnectionState.disconnected);
        }
      },
      cancelOnError: false,
    );
  }

  Future<MeshWireFrame> _waitForFrame(
    MeshFrameType expectedType, {
    bool Function(MeshWireFrame frame)? where,
  }) {
    final frameFuture = _incomingFrames.stream.firstWhere(
      (MeshWireFrame frame) =>
          frame.type == expectedType && (where == null || where(frame)),
    );
    final disconnectSignal = _socketDisconnectSignal;
    if (disconnectSignal == null) {
      return frameFuture.timeout(requestTimeout);
    }
    return Future.any<MeshWireFrame>(<Future<MeshWireFrame>>[
      frameFuture,
      disconnectSignal.future.then<MeshWireFrame>(
        (_) => throw const SocketException('TLS mesh connection closed.'),
      ),
    ]).timeout(requestTimeout);
  }

  void _sendFrame(SecureSocket socket, MeshWireFrame frame) {
    socket.add(MeshFrameCodec.encode(frame));
  }

  Future<void> _teardownSocket() async {
    await _socketSub?.cancel();
    _socketSub = null;
    final disconnectSignal = _socketDisconnectSignal;
    _socketDisconnectSignal = null;
    if (disconnectSignal != null && !disconnectSignal.isCompleted) {
      disconnectSignal.complete();
    }
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      await sock.close().catchError((Object _) {});
    }
  }

  void _setState(MeshClientConnectionState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }
}
