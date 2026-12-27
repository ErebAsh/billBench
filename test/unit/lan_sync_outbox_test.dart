// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/sync_outbox_table.dart';
import 'package:billbench/services/sync/lan_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryPeerTransport implements LanPeerTransport {
  _InMemoryPeerTransport({required this.onReceive});

  bool shouldFail = false;
  final Future<Set<String>> Function(List<SyncOutboxEvent> events) onReceive;

  @override
  Future<Set<String>> sendBatch(List<SyncOutboxEvent> events) async {
    if (shouldFail) {
      throw StateError('LAN peer unreachable');
    }
    return onReceive(events);
  }
}

void main() {
  group('LanSyncService (Phase 87)', () {
    test('flushes pending deltas, handles peer failure, and deduplicates retries',
        () async {
      final appliedOnCounterB = <String>[];
      late LanSyncService counterB;

      final transportAtoB = _InMemoryPeerTransport(
        onReceive: (events) => counterB.receiveRemoteBatch(
          events,
          onApply: (e) async => appliedOnCounterB.add(e.eventId),
        ),
      );
      final counterA = LanSyncService(transport: transportAtoB);
      counterB = LanSyncService(
        transport: _InMemoryPeerTransport(onReceive: (_) async => <String>{}),
      );

      const ev1 = SyncOutboxEvent(
        eventId: '01940600-0000-7000-8000-000000000001',
        eventType: 'bill_saved',
        payloadJson: '{"billNo":"B001","totalPaise":5000}',
        createdAtIso: '2026-12-27T06:30:00Z',
      );
      const ev2 = SyncOutboxEvent(
        eventId: '01940600-0000-7000-8000-000000000002',
        eventType: 'stock_delta',
        payloadJson: '{"productId":1,"delta":-500}',
        createdAtIso: '2026-12-27T06:30:05Z',
      );

      counterA
        ..enqueueDelta(ev1)
        ..enqueueDelta(ev2)
        ..enqueueDelta(ev1); // Duplicate enqueue ignored
      expect(counterA.outbox, hasLength(2));

      // Transport failure leaves events pending
      transportAtoB.shouldFail = true;
      await expectLater(() => counterA.flushPending(), throwsStateError);
      expect(
        counterA.outbox.every((e) => e.status == SyncOutboxStatus.pending),
        isTrue,
      );

      // Recovery flushes and marks acked
      transportAtoB.shouldFail = false;
      final ackedCount = await counterA.flushPending();
      expect(ackedCount, 2);
      expect(
        counterA.outbox.every((e) => e.status == SyncOutboxStatus.acked),
        isTrue,
      );
      expect(appliedOnCounterB, [ev1.eventId, ev2.eventId]);

      // Re-delivery of same events on Counter B is idempotent (no duplicate apply)
      final reAcked = await counterB.receiveRemoteBatch(
        [ev1, ev2],
        onApply: (e) async => appliedOnCounterB.add(e.eventId),
      );
      expect(reAcked, {ev1.eventId, ev2.eventId});
      expect(appliedOnCounterB, [ev1.eventId, ev2.eventId]);
    });
  });
}
