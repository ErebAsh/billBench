// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/services/sync/lan_sync_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 87 LAN Multi-Counter Outbox Sync', () {
    late AppDatabase dbA;
    late AppDatabase dbB;
    late InMemoryLanDiscoveryDriver discovery;
    late SyncOutboxRepository outboxA;
    late SyncOutboxRepository outboxB;
    late LanSyncService serviceA;
    late LanSyncService serviceB;
    late List<LanSyncDelta> appliedOnB;

    setUp(() async {
      dbA = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      dbB = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 6, 30));
      discovery = InMemoryLanDiscoveryDriver();
      outboxA = SyncOutboxRepository(db: dbA, clock: clock);
      outboxB = SyncOutboxRepository(db: dbB, clock: clock);
      appliedOnB = <LanSyncDelta>[];

      serviceA = LanSyncService(
        nodeId: 'counter-A',
        outboxRepository: outboxA,
        discoveryDriver: discovery,
        clock: clock,
      );
      serviceB = LanSyncService(
        nodeId: 'counter-B',
        outboxRepository: outboxB,
        discoveryDriver: discovery,
        onDeltaApply: (LanSyncDelta delta) async {
          appliedOnB.add(delta);
        },
        clock: clock,
      );
    });

    tearDown(() async {
      await serviceA.stopServer();
      await serviceB.stopServer();
      await dbA.close();
      await dbB.close();
    });

    test(
      'discovers peer over local LAN WebSocket, delivers UUIDv7 outbox deltas once, and ignores duplicate replays',
      () async {
        final endpointB = await serviceB.startServer();
        expect(endpointB.serviceType, LanPeerEndpoint.mDnsServiceType);

        // Local HTTP health endpoint responds cleanly offline.
        final client = HttpClient();
        final req = await client.getUrl(endpointB.healthUri);
        final resp = await req.close();
        expect(resp.statusCode, HttpStatus.ok);
        final healthBody = jsonDecode(await resp.transform(utf8.decoder).join())
            as Map<String, dynamic>;
        expect(healthBody['nodeId'], 'counter-B');
        client.close();

        // Enqueue stock & bill deltas on Counter-A with UUIDv7 idempotency keys.
        final d1 = await outboxA.enqueueDelta(
          entityType: 'stock',
          entityId: 10,
          deltaType: 'stock.adjusted',
          payload: const <String, Object?>{'productId': 10, 'qtyDelta': -500},
          originNodeId: 'counter-A',
        );
        final d2 = await outboxA.enqueueDelta(
          entityType: 'bill',
          entityId: 101,
          deltaType: 'bill.finalized',
          payload: const <String, Object?>{'billId': 101, 'totalPaise': 4400},
          originNodeId: 'counter-A',
        );
        expect(UuidV7Generator.isValid(d1.idempotencyKey), isTrue);
        expect(UuidV7Generator.isValid(d2.idempotencyKey), isTrue);
        expect(await outboxA.countByStatus('pending'), 2);

        // Discover Counter-B and sync over real local WebSocket!
        final summary = await serviceA.syncAllDiscoveredPeers();
        expect(summary.peersAttempted, 1);
        expect(summary.deltasSent, 2);
        expect(summary.deltasAcked, 2);
        expect(summary.failedPeerIds, isEmpty);

        expect(appliedOnB, hasLength(2));
        expect(await outboxA.countByStatus('pending'), 0);
        expect(await outboxA.countByStatus('acked'), 2);

        // Replaying the exact same UUIDv7 deltas over WebSocket must be idempotent!
        final replayAck = await serviceA.pushDeltasToPeer(
          endpointB,
          deltas: <LanSyncDelta>[
            LanSyncDelta.fromOutboxRow(d1),
            LanSyncDelta.fromOutboxRow(d2),
          ],
        );
        expect(replayAck, equals(<String>[d1.idempotencyKey, d2.idempotencyKey]));
        expect(appliedOnB, hasLength(2));
      },
    );

    test(
      'preserves pending outbox rows and increments retryCount when peer is unreachable',
      () async {
        await outboxA.enqueueDelta(
          entityType: 'stock',
          entityId: 12,
          deltaType: 'stock.adjusted',
          payload: const <String, Object?>{'productId': 12, 'qtyDelta': 1000},
          originNodeId: 'counter-A',
        );
        await discovery.advertise(
          const LanPeerEndpoint(
            nodeId: 'counter-offline',
            host: '127.0.0.1',
            port: 59999,
          ),
        );

        final summary = await serviceA.syncAllDiscoveredPeers(
          timeout: const Duration(milliseconds: 300),
        );
        expect(summary.failedPeerIds, equals(<String>['counter-offline']));
        expect(summary.deltasAcked, 0);

        final pending = await outboxA.listPending();
        expect(pending, hasLength(1));
        expect(pending.single.retryCount, 1);
      },
    );
  });
}
