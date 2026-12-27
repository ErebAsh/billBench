// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:math';

import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:billbench/features/settings/sync_status_screen.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:billbench/services/sync/sync_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SteppableClock implements AppClock {
  _SteppableClock(this._now);

  DateTime _now;

  void advance(Duration delta) {
    _now = _now.add(delta);
  }

  @override
  DateTime now() => _now;

  @override
  String todayBusinessDate() => _now.toUtc().toIso8601String().substring(0, 10);

  @override
  String nowIsoTimestamp() => _now.toUtc().toIso8601String();
}

class _FakeExchangeClient implements SyncPeerExchangeClient {
  _FakeExchangeClient();

  HlcTimestamp? peerHighWaterOnExchange;
  final List<List<CrdtDomainEvent>> pushedBatches = <List<CrdtDomainEvent>>[];
  final List<CrdtDomainEvent> remoteEventsToDeliver = <CrdtDomainEvent>[];

  int cursorExchangeCalls = 0;
  int failNextPushes = 0;
  int backpressureNextPushes = 0;
  int suggestedBackpressureDelayMs = 0;
  int peerMaxAcceptBatchSize = 64;
  Object errorToThrow = const SocketException('Dropped LAN socket');

  @override
  Future<CursorExchangeResult> exchangeCursor({
    required PeerRecord peer,
    required SyncCursor localCursor,
  }) async {
    cursorExchangeCalls++;
    final remoteBatch = List<CrdtDomainEvent>.from(remoteEventsToDeliver);
    remoteEventsToDeliver.clear();
    return CursorExchangeResult(
      remoteCursor: SyncCursor(
        nodeId: peer.nodeId,
        highWaterHlc: peerHighWaterOnExchange,
        maxAcceptBatchSize: peerMaxAcceptBatchSize,
        backpressureActive: backpressureNextPushes > 0,
      ),
      remoteEvents: remoteBatch,
    );
  }

  @override
  Future<SyncBatchPushResult> pushDeltaBatch({
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
    CounterReplicaState? crdtDelta,
  }) async {
    if (failNextPushes > 0) {
      failNextPushes--;
      throw errorToThrow;
    }

    pushedBatches.add(List<CrdtDomainEvent>.from(events));
    final requestedBackpressure = backpressureNextPushes > 0;
    if (requestedBackpressure) {
      backpressureNextPushes--;
    }

    return SyncBatchPushResult(
      ackedEventIds: events.map((CrdtDomainEvent e) => e.eventId).toSet(),
      peerHighWaterHlc: events.isEmpty ? null : events.last.hlc,
      peerRequestedBackpressure: requestedBackpressure,
      suggestedRetryDelayMs:
          requestedBackpressure ? suggestedBackpressureDelayMs : 0,
    );
  }
}

CrdtDomainEvent _makeStockEvent({
  required UuidV7Generator uuidGen,
  required HybridLogicalClock clock,
  required int productId,
  required int qtyDelta,
}) {
  return CrdtDomainEvent(
    eventId: uuidGen.next(),
    entityType: 'stock',
    entityId: productId,
    eventType: 'stock.adjusted',
    hlc: clock.send(),
    payload: <String, Object?>{
      'productId': productId,
      'qtyDelta': qtyDelta,
      'reason': 'adjustment',
    },
  );
}

void main() {
  group('Phase 104 SyncEngine & Backpressure', () {
    test('SyncBackpressurePolicy enforces AIMD batch scaling and bounded jittered exponential backoff', () {
      final policy = SyncBackpressurePolicy(
        minBatchSize: 4,
        initialBatchSize: 16,
        maxBatchSize: 64,
        additiveStep: 8,
        baseBackoff: const Duration(milliseconds: 500),
        maxBackoff: const Duration(seconds: 10),
        jitterRatio: 0.25,
        random: Random(11),
      );

      // Additive increase capped at peer max or global max
      expect(policy.nextBatchSizeOnSuccess(16, peerMaxBatchSize: 64), 24);
      expect(policy.nextBatchSizeOnSuccess(60, peerMaxBatchSize: 64), 64);
      expect(policy.nextBatchSizeOnSuccess(16, peerMaxBatchSize: 20), 20);

      // Multiplicative decrease floored at minBatchSize
      expect(policy.nextBatchSizeOnBackpressure(32), 16);
      expect(policy.nextBatchSizeOnBackpressure(6), 4);

      // Exponential backoff + bounded jitter verification
      final d1 = policy.computeBackoffDelay(failureCount: 1);
      final d2 = policy.computeBackoffDelay(failureCount: 2);
      final d3 = policy.computeBackoffDelay(failureCount: 3);
      final d6 = policy.computeBackoffDelay(failureCount: 6);
      expect(d1.inMilliseconds, inInclusiveRange(500, 625));
      expect(d2.inMilliseconds, inInclusiveRange(1000, 1250));
      expect(d3.inMilliseconds, inInclusiveRange(2000, 2500));
      expect(d6.inMilliseconds, inInclusiveRange(10000, 12500));
    });

    test('incremental cursor exchange skips already-acked events and compacts outbox', () async {
      final clock = _SteppableClock(DateTime.utc(2026, 12, 27, 11, 0, 0));
      final bus = InMemoryMdnsBus();
      final registry = PeerRegistry(
        localNodeId: 'counter-1',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );
      await registry.start();
      registry.markPaired(
        nodeId: 'counter-2',
        displayName: 'Counter Two',
        host: '192.168.1.22',
        port: 9443,
        certFingerprintSha256: 'a' * 64,
      );

      final fakeTransport = _FakeExchangeClient();
      final engine = SyncEngine(
        localNodeId: 'counter-1',
        peerRegistry: registry,
        exchangeClient: fakeTransport,
        backpressurePolicy: SyncBackpressurePolicy(
          minBatchSize: 2,
          initialBatchSize: 4,
          maxBatchSize: 16,
          random: Random(1),
        ),
        clock: clock,
      )..start();

      final uuidGen = UuidV7Generator(
        random: Random(7),
        nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      );
      final hlc = HybridLogicalClock(
        nodeId: 'counter-1',
        wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      );

      final e1 = _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 1, qtyDelta: 10);
      final e2 = _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 1, qtyDelta: -2);
      final e3 = _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 2, qtyDelta: 5);

      // Peer advertises cursor already past e1 -> only e2 & e3 should be pushed!
      fakeTransport.peerHighWaterOnExchange = e1.hlc;
      engine.enqueueLocalEvent(e1);
      engine.enqueueLocalEvent(e2);
      engine.enqueueLocalEvent(e3);
      expect(engine.pendingOutboxCount(), 3);

      await engine.syncAllEligible();
      expect(fakeTransport.pushedBatches.length, 1);
      expect(
        fakeTransport.pushedBatches.single.map((CrdtDomainEvent e) => e.eventId),
        equals(<String>[e2.eventId, e3.eventId]),
      );
      expect(engine.pendingOutboxCount(), 0);
      expect(engine.outbox, isEmpty);

      // Enqueue 1 more event + simulate remote incoming event on next cursor exchange
      final peerHlc = HybridLogicalClock(
        nodeId: 'counter-2',
        wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      );
      final remoteEv = _makeStockEvent(
        uuidGen: uuidGen,
        clock: peerHlc,
        productId: 2,
        qtyDelta: -1,
      );
      fakeTransport.remoteEventsToDeliver.add(remoteEv);
      final e4 = _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 1, qtyDelta: -1);
      engine.enqueueLocalEvent(e4);

      await engine.syncAllEligible();
      expect(fakeTransport.pushedBatches.length, 2);
      expect(
        fakeTransport.pushedBatches[1].map((CrdtDomainEvent e) => e.eventId),
        equals(<String>[e4.eventId]),
      );
      // 10 - 2 - 1 = 7 for product 1; 5 - 1 = 4 for product 2
      expect(engine.replicaState.stockOf(1), 7);
      expect(engine.replicaState.stockOf(2), 4);
      expect(engine.snapshot.totalEventsAppliedFromPeers, 1);

      await engine.dispose();
      await registry.dispose();
      await bus.dispose();
    });

    test('throttles batches on peer backpressure and recovers with exponential backoff after dropped sockets', () async {
      final clock = _SteppableClock(DateTime.utc(2026, 12, 27, 11, 15, 0));
      final bus = InMemoryMdnsBus();
      final registry = PeerRegistry(
        localNodeId: 'counter-1',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );
      await registry.start();
      registry.markPaired(
        nodeId: 'counter-2',
        displayName: 'Back Counter',
        host: '192.168.1.33',
        port: 9443,
        certFingerprintSha256: 'b' * 64,
      );

      final fakeTransport = _FakeExchangeClient()..peerMaxAcceptBatchSize = 20;
      final engine = SyncEngine(
        localNodeId: 'counter-1',
        peerRegistry: registry,
        exchangeClient: fakeTransport,
        backpressurePolicy: SyncBackpressurePolicy(
          minBatchSize: 4,
          initialBatchSize: 16,
          maxBatchSize: 32,
          additiveStep: 4,
          baseBackoff: const Duration(seconds: 2),
          maxBackoff: const Duration(seconds: 16),
          jitterRatio: 0.0,
          random: Random(3),
        ),
        clock: clock,
      )..start();

      final uuidGen = UuidV7Generator(
        random: Random(9),
        nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      );
      final hlc = HybridLogicalClock(
        nodeId: 'counter-1',
        wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      );

      // Enqueue 30 events
      for (var i = 0; i < 30; i++) {
        clock.advance(const Duration(milliseconds: 5));
        engine.enqueueLocalEvent(
          _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 1, qtyDelta: 1),
        );
      }

      // First push drops socket! Engine must enter throttledBackoff and halve batch 16 -> 8
      fakeTransport.failNextPushes = 1;
      await engine.syncAllEligible();
      expect(engine.state, SyncEngineState.throttledBackoff);
      expect(engine.snapshot.activeBatchSize, 8);
      expect(engine.snapshot.backoffCounterCount, 1);
      expect(engine.snapshot.totalRetriesScheduled, 1);
      expect(engine.pendingOutboxCount(), 30);

      // Calling syncAllEligible before 2s backoff expires must skip the peer
      clock.advance(const Duration(seconds: 1));
      await engine.syncAllEligible();
      expect(fakeTransport.cursorExchangeCalls, 1);

      // Advance past 2s backoff -> peer requests backpressure on 1st 8-event batch (halves 8 -> 4)
      clock.advance(const Duration(seconds: 2));
      fakeTransport.backpressureNextPushes = 1;
      fakeTransport.suggestedBackpressureDelayMs = 1500;
      await engine.syncAllEligible();
      expect(fakeTransport.pushedBatches.first.length, 8);
      expect(engine.snapshot.activeBatchSize, 4);
      expect(engine.snapshot.backpressureActive, isTrue);
      expect(engine.pendingOutboxCount(), 22);

      // Advance past suggested 1500ms cooldown -> remaining 22 events drain cleanly with AIMD growth
      clock.advance(const Duration(seconds: 2));
      await engine.syncAllEligible();
      expect(engine.pendingOutboxCount(), 0);
      expect(engine.outbox, isEmpty);
      expect(engine.state, SyncEngineState.idle);
      expect(engine.snapshot.backoffCounterCount, 0);
      expect(engine.snapshot.lastSuccessfulSyncMs, isNotNull);

      await engine.dispose();
      await registry.dispose();
      await bus.dispose();
    });

    testWidgets('SyncStatusScreen renders connected counters, backpressure state, outbox count, and triggers Sync Now', (WidgetTester tester) async {
      final clock = _SteppableClock(DateTime.utc(2026, 12, 27, 11, 25, 0));
      final bus = InMemoryMdnsBus();
      final registry = PeerRegistry(
        localNodeId: 'counter-1',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );
      await registry.start();
      registry.markPaired(
        nodeId: 'counter-2',
        displayName: 'Dairy Counter',
        host: '192.168.1.40',
        port: 9443,
        certFingerprintSha256: 'c' * 64,
      );

      final fakeTransport = _FakeExchangeClient();
      final engine = SyncEngine(
        localNodeId: 'counter-1',
        peerRegistry: registry,
        exchangeClient: fakeTransport,
        clock: clock,
      )..start();

      final uuidGen = UuidV7Generator(random: Random(5));
      final hlc = HybridLogicalClock(nodeId: 'counter-1');
      engine.enqueueLocalEvent(
        _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 3, qtyDelta: 12),
      );
      engine.enqueueLocalEvent(
        _makeStockEvent(uuidGen: uuidGen, clock: hlc, productId: 3, qtyDelta: -2),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncStatusControllerProvider.overrideWithValue(
              LiveSyncStatusController(engine),
            ),
          ],
          child: const MaterialApp(
            home: SyncStatusScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Counter Node: counter-1'), findsOneWidget);
      expect(find.text('Dairy Counter'), findsOneWidget);
      expect(find.textContaining('Last sync: Never'), findsAtLeastNWidgets(1));
      expect(find.text('2'), findsOneWidget); // Pending Outbox: 2

      // Verify counter-friendly >= 48dp touch targets
      final syncNowSize = tester.getSize(find.byKey(const ValueKey<String>('sync_now_button')));
      final pauseSize = tester.getSize(find.byKey(const ValueKey<String>('sync_pause_button')));
      expect(syncNowSize.height, greaterThanOrEqualTo(48));
      expect(pauseSize.height, greaterThanOrEqualTo(48));

      // Tap Sync Now -> drains outbox and updates last-sync timestamp & outbox to 0
      await tester.tap(find.byKey(const ValueKey<String>('sync_now_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('sync_status_banner')), findsOneWidget);
      expect(engine.pendingOutboxCount(), 0);
      expect(find.textContaining('Last sync: Never'), findsNothing);
      expect(find.textContaining('2026-12-27'), findsAtLeastNWidgets(1));

      // Pause & Resume toggle test
      await tester.tap(find.byKey(const ValueKey<String>('sync_pause_button')));
      await tester.pumpAndSettle();
      expect(find.text('PAUSED'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('sync_pause_button')));
      await tester.pumpAndSettle();
      expect(find.text('READY'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await engine.dispose();
        await registry.dispose();
        await bus.dispose();
      });
    });
  });
}
