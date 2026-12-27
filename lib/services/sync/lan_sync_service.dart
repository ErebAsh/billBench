// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart';

/// Peer counter endpoint discovered over local Wi-Fi mDNS (`nsd` `_billbench._tcp`, `Phase 87`).
class LanPeerEndpoint {
  const LanPeerEndpoint({
    required this.nodeId,
    required this.host,
    required this.port,
    this.serviceType = mDnsServiceType,
  });

  static const String mDnsServiceType = '_billbench._tcp';

  final String nodeId;
  final String host;
  final int port;
  final String serviceType;

  Uri get wsUri => Uri(scheme: 'ws', host: host, port: port, path: '/ws');

  Uri get healthUri =>
      Uri(scheme: 'http', host: host, port: port, path: '/health');
}

/// Abstract local-network mDNS discovery seam (`nsd` in Android builds,
/// deterministic in-memory registry in unit/integration tests, `Phase 87`).
abstract interface class LanDiscoveryDriver {
  Future<void> advertise(LanPeerEndpoint self);
  Future<List<LanPeerEndpoint>> discoverPeers();
  Future<void> stop();
}

/// Shared in-memory mDNS discovery registry simulating Wi-Fi peer discovery cleanly offline.
class InMemoryLanDiscoveryDriver implements LanDiscoveryDriver {
  final Map<String, LanPeerEndpoint> _registered = <String, LanPeerEndpoint>{};

  @override
  Future<void> advertise(LanPeerEndpoint self) async {
    _registered[self.nodeId] = self;
  }

  @override
  Future<List<LanPeerEndpoint>> discoverPeers() async =>
      List<LanPeerEndpoint>.unmodifiable(_registered.values);

  @override
  Future<void> stop() async {}
}

/// Wire delta envelope serialized across local counter WebSocket connections (`Phase 87`).
class LanSyncDelta {
  const LanSyncDelta({
    required this.idempotencyKey,
    required this.entityType,
    required this.entityId,
    required this.deltaType,
    required this.payload,
    required this.originNodeId,
    required this.createdAt,
  });

  factory LanSyncDelta.fromOutboxRow(SyncOutboxRow row) {
    return LanSyncDelta(
      idempotencyKey: row.idempotencyKey,
      entityType: row.entityType,
      entityId: row.entityId,
      deltaType: row.deltaType,
      payload: Map<String, Object?>.from(
        jsonDecode(row.payloadJson) as Map<dynamic, dynamic>,
      ),
      originNodeId: row.originNodeId,
      createdAt: row.createdAt,
    );
  }

  factory LanSyncDelta.fromJson(Map<String, dynamic> json) {
    return LanSyncDelta(
      idempotencyKey: json['idempotencyKey'] as String,
      entityType: json['entityType'] as String,
      entityId: json['entityId'] as int,
      deltaType: json['deltaType'] as String,
      payload: Map<String, Object?>.from(
        json['payload'] as Map<dynamic, dynamic>,
      ),
      originNodeId: json['originNodeId'] as String,
      createdAt: json['createdAt'] as String,
    );
  }

  final String idempotencyKey;
  final String entityType;
  final int entityId;
  final String deltaType;
  final Map<String, Object?> payload;
  final String originNodeId;
  final String createdAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'idempotencyKey': idempotencyKey,
        'entityType': entityType,
        'entityId': entityId,
        'deltaType': deltaType,
        'payload': payload,
        'originNodeId': originNodeId,
        'createdAt': createdAt,
      };
}

/// Summary returned after syncing pending `sync_outbox` deltas with LAN peers.
class LanSyncRunSummary {
  const LanSyncRunSummary({
    required this.peersAttempted,
    required this.deltasSent,
    required this.deltasAcked,
    required this.failedPeerIds,
  });

  final int peersAttempted;
  final int deltasSent;
  final int deltasAcked;
  final List<String> failedPeerIds;
}

/// SQLite repository managing the `sync_outbox` queue with `UUIDv7` keys (`Phase 87`).
class SyncOutboxRepository {
  SyncOutboxRepository({
    required this.db,
    UuidV7Generator? uuidGenerator,
    this.clock = const SystemClock(),
  }) : _uuidGenerator = uuidGenerator ??
            UuidV7Generator(
              nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
            );

  final AppDatabase db;
  final UuidV7Generator _uuidGenerator;
  final AppClock clock;

  /// Enqueues an outbound stock or bill delta with a fresh monotonic `UUIDv7` key.
  Future<SyncOutboxRow> enqueueDelta({
    required String entityType,
    required int entityId,
    required String deltaType,
    required Map<String, Object?> payload,
    required String originNodeId,
    String? explicitIdempotencyKey,
  }) async {
    final cleanEntity = entityType.trim();
    final cleanDelta = deltaType.trim();
    final cleanNode = originNodeId.trim();
    if (cleanEntity.isEmpty || cleanDelta.isEmpty || cleanNode.isEmpty) {
      throw const ValidationFailure(
        'Outbox entityType, deltaType, and originNodeId are required.',
      );
    }

    final key = (explicitIdempotencyKey ?? _uuidGenerator.next()).toLowerCase();
    if (!UuidV7Generator.isValid(key)) {
      throw ValidationFailure('Outbox key must be valid UUIDv7: "$key".');
    }

    final existing = await (db.select(db.syncOutbox)
          ..where(($SyncOutboxTable t) => t.idempotencyKey.equals(key)))
        .getSingleOrNull();
    if (existing != null) {
      return existing;
    }

    final rowId = await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            idempotencyKey: key,
            entityType: cleanEntity,
            entityId: entityId,
            deltaType: cleanDelta,
            payloadJson: jsonEncode(payload),
            originNodeId: cleanNode,
            createdAt: clock.nowIsoTimestamp(),
          ),
        );

    return (db.select(db.syncOutbox)
          ..where(($SyncOutboxTable t) => t.id.equals(rowId)))
        .getSingle();
  }

  /// Lists outbound `pending` deltas ordered FIFO by insertion sequence.
  Future<List<SyncOutboxRow>> listPending({int limit = 100}) {
    return (db.select(db.syncOutbox)
          ..where(($SyncOutboxTable t) => t.status.equals('pending'))
          ..orderBy(<OrderingTerm Function($SyncOutboxTable)>[
            ($SyncOutboxTable t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit))
        .get();
  }

  Future<void> markAcked(Iterable<String> idempotencyKeys) async {
    final keys = idempotencyKeys
        .map((String k) => k.trim().toLowerCase())
        .where((String k) => k.isNotEmpty)
        .toList(growable: false);
    if (keys.isEmpty) return;

    final nowIso = clock.nowIsoTimestamp();
    await (db.update(db.syncOutbox)
          ..where(($SyncOutboxTable t) => t.idempotencyKey.isIn(keys)))
        .write(
      SyncOutboxCompanion(
        status: const Value<String>('acked'),
        syncedAt: Value<String?>(nowIso),
      ),
    );
  }

  Future<void> incrementRetries(Iterable<String> idempotencyKeys) async {
    final keys = idempotencyKeys
        .map((String k) => k.trim().toLowerCase())
        .where((String k) => k.isNotEmpty)
        .toList(growable: false);
    if (keys.isEmpty) return;

    await db.transaction<void>(() async {
      final rows = await (db.select(db.syncOutbox)
            ..where(($SyncOutboxTable t) => t.idempotencyKey.isIn(keys)))
          .get();
      for (final row in rows) {
        await (db.update(db.syncOutbox)
              ..where(($SyncOutboxTable t) => t.id.equals(row.id)))
            .write(
          SyncOutboxCompanion(
            retryCount: Value<int>(row.retryCount + 1),
          ),
        );
      }
    });
  }

  Future<int> countByStatus(String status) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS c FROM sync_outbox WHERE status = ?;',
          variables: <Variable<Object>>[Variable.withString(status)],
          readsFrom: <TableInfo<Table, Object?>>{db.syncOutbox},
        )
        .getSingle();
    return row.read<int>('c');
  }
}

/// Zero-cloud LAN HTTP/WebSocket multi-counter outbox sync service (`Phase 87`).
class LanSyncService {
  LanSyncService({
    required this.nodeId,
    required this.outboxRepository,
    required this.discoveryDriver,
    this.onDeltaApply,
    this.clock = const SystemClock(),
  });

  final String nodeId;
  final SyncOutboxRepository outboxRepository;
  final LanDiscoveryDriver discoveryDriver;
  final Future<void> Function(LanSyncDelta delta)? onDeltaApply;
  final AppClock clock;

  final Set<String> _appliedRemoteKeys = <String>{};
  HttpServer? _server;
  LanPeerEndpoint? _boundEndpoint;

  LanPeerEndpoint? get boundEndpoint => _boundEndpoint;
  Set<String> get appliedRemoteKeys => Set<String>.unmodifiable(_appliedRemoteKeys);

  /// Starts local Wi-Fi HTTP + WebSocket listener and advertises `_billbench._tcp`.
  Future<LanPeerEndpoint> startServer({
    InternetAddress? bindAddress,
    int port = 0,
  }) async {
    if (_server != null && _boundEndpoint != null) {
      return _boundEndpoint!;
    }

    final host = bindAddress ?? InternetAddress.loopbackIPv4;
    final server = await HttpServer.bind(host, port);
    _server = server;

    server.listen((HttpRequest request) {
      unawaited(_handleHttpRequest(request));
    });

    final endpoint = LanPeerEndpoint(
      nodeId: nodeId,
      host: server.address.address,
      port: server.port,
    );
    _boundEndpoint = endpoint;
    await discoveryDriver.advertise(endpoint);
    return endpoint;
  }

  /// Stops local WebSocket server and discovery advertisement.
  Future<void> stopServer() async {
    final server = _server;
    _server = null;
    _boundEndpoint = null;
    await discoveryDriver.stop();
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (request.uri.path == '/health') {
      final pending = await outboxRepository.countByStatus('pending');
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(<String, Object?>{
          'nodeId': nodeId,
          'pending': pending,
        }));
      await request.response.close();
      return;
    }

    if (request.uri.path == '/ws' &&
        WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((dynamic rawMessage) {
        unawaited(_handleWebSocketMessage(socket, rawMessage));
      });
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> _handleWebSocketMessage(
    WebSocket socket,
    dynamic rawMessage,
  ) async {
    if (rawMessage is! String) return;
    final decoded = jsonDecode(rawMessage) as Map<String, dynamic>;
    if (decoded['type'] != 'delta_batch') return;

    final rawDeltas = (decoded['deltas'] as List<dynamic>).cast<Map<String, dynamic>>();
    final ackedKeys = <String>[];

    for (final raw in rawDeltas) {
      final delta = LanSyncDelta.fromJson(raw);
      final normalizedKey = delta.idempotencyKey.trim().toLowerCase();
      if (!UuidV7Generator.isValid(normalizedKey)) {
        continue;
      }

      // Strictly idempotent application per UUIDv7 key.
      if (_appliedRemoteKeys.add(normalizedKey)) {
        if (onDeltaApply != null) {
          await onDeltaApply!(delta);
        }
      }
      ackedKeys.add(normalizedKey);
    }

    socket.add(
      jsonEncode(<String, Object?>{
        'type': 'ack',
        'receiverNodeId': nodeId,
        'ackedKeys': ackedKeys,
      }),
    );
  }

  /// Discovers peer counters via [discoveryDriver] and pushes all `pending`
  /// outbox deltas directly over WebSocket.
  Future<LanSyncRunSummary> syncAllDiscoveredPeers({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final peers = (await discoveryDriver.discoverPeers())
        .where((LanPeerEndpoint p) => p.nodeId != nodeId)
        .toList(growable: false);
    if (peers.isEmpty) {
      return const LanSyncRunSummary(
        peersAttempted: 0,
        deltasSent: 0,
        deltasAcked: 0,
        failedPeerIds: <String>[],
      );
    }

    var totalSent = 0;
    var totalAcked = 0;
    final failedPeers = <String>[];

    for (final peer in peers) {
      final pending = await outboxRepository.listPending();
      if (pending.isEmpty) break;
      final deltas = pending.map(LanSyncDelta.fromOutboxRow).toList(growable: false);

      totalSent += deltas.length;
      final acked = await pushDeltasToPeer(
        peer,
        deltas: deltas,
        timeout: timeout,
      );
      if (acked == null) {
        failedPeers.add(peer.nodeId);
        await outboxRepository.incrementRetries(
          deltas.map((LanSyncDelta d) => d.idempotencyKey),
        );
      } else {
        totalAcked += acked.length;
        await outboxRepository.markAcked(acked);
      }
    }

    return LanSyncRunSummary(
      peersAttempted: peers.length,
      deltasSent: totalSent,
      deltasAcked: totalAcked,
      failedPeerIds: failedPeers,
    );
  }

  /// Pushes explicit [deltas] over a local WebSocket connection to [peer] and
  /// returns ACKed `idempotencyKey`s, or `null` if [peer] was unreachable.
  Future<List<String>?> pushDeltasToPeer(
    LanPeerEndpoint peer, {
    required List<LanSyncDelta> deltas,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (deltas.isEmpty) return const <String>[];
    WebSocket? socket;
    try {
      socket = await WebSocket.connect(peer.wsUri.toString()).timeout(timeout);
      final completer = Completer<List<String>>();
      late final StreamSubscription<dynamic> sub;
      sub = socket.listen(
        (dynamic data) {
          if (data is! String || completer.isCompleted) return;
          final msg = jsonDecode(data) as Map<String, dynamic>;
          if (msg['type'] == 'ack') {
            final keys = (msg['ackedKeys'] as List<dynamic>).cast<String>();
            completer.complete(keys);
          }
        },
        onError: (Object err) {
          if (!completer.isCompleted) completer.completeError(err);
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.completeError(
              const StorageFailure('Peer closed sync socket before ACK.'),
            );
          }
        },
      );

      socket.add(
        jsonEncode(<String, Object?>{
          'type': 'delta_batch',
          'senderNodeId': nodeId,
          'deltas': deltas.map((LanSyncDelta d) => d.toJson()).toList(),
        }),
      );

      final acked = await completer.future.timeout(timeout);
      await sub.cancel();
      return acked;
    } on Object {
      return null;
    } finally {
      await socket?.close();
    }
  }
}
