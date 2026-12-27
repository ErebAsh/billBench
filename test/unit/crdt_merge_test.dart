// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/domain/sync/crdt_counter.dart';
import 'package:billbench/domain/sync/crdt_lww_map.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:flutter_test/flutter_test.dart';

HlcTimestamp _hlc(int physicalMs, int logical, String nodeId) =>
    HlcTimestamp(physicalMs: physicalMs, logicalCounter: logical, nodeId: nodeId);

void main() {
  group('Phase 102 GCounter & PNCounter CRDTs', () {
    test('GCounter joins element-wise maxima and extracts minimal deltas', () {
      var a = GCounter()
          .increment('counter-1', 500)
          .increment('counter-2', 200);
      var b = GCounter()
          .increment('counter-1', 350)
          .increment('counter-2', 450)
          .increment('counter-3', 100);

      final merged = a.merge(b);
      expect(merged.countForNode('counter-1'), 500);
      expect(merged.countForNode('counter-2'), 450);
      expect(merged.countForNode('counter-3'), 100);
      expect(merged.value, 1050);

      // Symmetry & partial ordering
      expect(b.merge(a), equals(merged));
      expect(a.compareOrder(b), CrdtPartialOrder.concurrent);
      expect(a.compareOrder(merged), CrdtPartialOrder.lessThan);
      expect(merged.compareOrder(a), CrdtPartialOrder.greaterThan);
      expect(merged.compareOrder(merged), CrdtPartialOrder.equal);

      // Delta from baseline converges identically
      final deltaForA = merged.deltaSince(a);
      expect(deltaForA.countForNode('counter-1'), 0);
      expect(deltaForA.countForNode('counter-2'), 450);
      expect(deltaForA.countForNode('counter-3'), 100);
      expect(a.merge(deltaForA), equals(merged));

      // JSON roundtrip
      expect(GCounter.fromJson(merged.toJson()), equals(merged));

      // Validation checks
      expect(
        () => GCounter().increment('counter-1', -1),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => GCounter().increment('bad:node', 1),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('StockCrdtLedger prevents lost updates across concurrent sales and restocks', () {
      var c1 = StockCrdtLedger()
          .applyOpeningStock(nodeId: 'counter-1', productId: 10, qty: 10000);
      var c2 = StockCrdtLedger().merge(c1);
      var c3 = StockCrdtLedger().merge(c1);

      // Offline partition:
      // Counter 1 sells 3 kg (3000 g) and 1.5 kg (1500 g) of Rice
      c1 = c1
          .applySaleDeduction(nodeId: 'counter-1', productId: 10, qty: 3000)
          .applySaleDeduction(nodeId: 'counter-1', productId: 10, qty: 1500);
      // Counter 2 sells 2 kg (2000 g) of Rice concurrently
      c2 = c2.applySaleDeduction(nodeId: 'counter-2', productId: 10, qty: 2000);
      // Counter 3 records a 5 kg (5000 g) supplier restock and cancels a 500 g line
      c3 = c3
          .applyRestock(nodeId: 'counter-3', productId: 10, qty: 5000)
          .applySaleCancellationRestore(nodeId: 'counter-3', productId: 10, qty: 500);

      final converged = c1.merge(c2).merge(c3);
      // 10000 - 4500 - 2000 + 5000 + 500 = 9000 g
      expect(converged.stockOf(10), 9000);
      expect(c3.merge(c2).merge(c1), equals(converged));
      expect(converged.merge(c1), equals(converged));
      expect(StockCrdtLedger.fromJson(converged.toJson()), equals(converged));
    });

    test('KhataCrdtLedger converges integer-paise credits, repayments, and reversals', () {
      var c1 = KhataCrdtLedger()
          .recordCreditPaise(nodeId: 'counter-1', customerId: 7, amountPaise: 50000);
      var c2 = KhataCrdtLedger()
          .recordCreditPaise(nodeId: 'counter-2', customerId: 7, amountPaise: 25000)
          .recordRepaymentPaise(nodeId: 'counter-2', customerId: 7, amountPaise: 80000);

      final converged = c1.merge(c2);
      // 500.00 + 250.00 - 800.00 = -50.00 (-5000 paise customer advance)
      expect(converged.balancePaiseOf(7), -5000);
      expect(c2.merge(c1), equals(converged));
      expect(KhataCrdtLedger.fromJson(converged.toJson()), equals(converged));

      expect(
        () => KhataCrdtLedger()
            .recordRepaymentPaise(nodeId: 'counter-1', customerId: 7, amountPaise: 0),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 102 LwwRegister, LwwElementSet & LwwMap', () {
    test('LwwElementSet handles add, remove, re-add, bias, and compaction', () {
      var a = LwwElementSet<String>()
          .add('chawal', _hlc(1000, 0, 'c1'))
          .add('aata', _hlc(1000, 1, 'c1'));
      var b = LwwElementSet<String>()
          .remove('chawal', _hlc(1001, 0, 'c2'))
          .add('dal', _hlc(1001, 1, 'c2'));

      final merged1 = a.merge(b);
      expect(merged1.elements, equals(<String>{'aata', 'dal'}));
      expect(b.merge(a), equals(merged1));
      expect(merged1.hashCode, equals(b.merge(a).hashCode));

      // Re-add at higher HLC resurrects removed alias
      final resurrected = merged1.add('chawal', _hlc(1002, 0, 'c1'));
      expect(resurrected.elements, equals(<String>{'aata', 'dal', 'chawal'}));

      // Safe tombstone compaction purges stale remove for another item
      final stale = resurrected
          .add('temp', _hlc(500, 0, 'c1'))
          .remove('temp', _hlc(600, 0, 'c1'));
      final compacted = stale.compactTombstones(_hlc(900, 0, 'c1'));
      expect(compacted.contains('temp'), isFalse);
      expect(compacted.addTimestamps.containsKey('temp'), isFalse);
      expect(compacted.removeTimestamps.containsKey('temp'), isFalse);

      expect(
        LwwElementSet.fromJson<String>(
          merged1.toJson((String s) => s),
          (String k) => k,
        ),
        equals(merged1),
      );
    });

    test('ProductCatalogCrdtRecord & CustomerMetadataCrdtRecord preserve disjoint field edits', () {
      final baseProduct = ProductCatalogCrdtRecord(productId: 42).copyWithUpdates(
        timestamp: _hlc(1000, 0, 'c1'),
        name: 'Toor Dal',
        unit: 'kg',
        pricePaise: 16000,
      );

      // Counter 1 edits pricePaise & lowStockQty; Counter 2 edits localName & adds alias.
      final p1 = baseProduct.copyWithUpdates(
        timestamp: _hlc(2000, 0, 'c1'),
        pricePaise: 16800,
        lowStockQty: 5000,
      );
      final p2 = baseProduct
          .copyWithUpdates(
            timestamp: _hlc(1950, 0, 'c2'),
            localName: 'अरहर दाल',
          )
          .addAlias('arhar', _hlc(1960, 0, 'c2'));

      final mergedProduct = p1.merge(p2);
      expect(mergedProduct.name, 'Toor Dal');
      expect(mergedProduct.pricePaise, 16800);
      expect(mergedProduct.lowStockQty, 5000);
      expect(mergedProduct.localName, 'अरहर दाल');
      expect(mergedProduct.activeAliases, contains('arhar'));
      expect(p2.merge(p1), equals(mergedProduct));
      expect(
        ProductCatalogCrdtRecord.fromJson(mergedProduct.toJson()),
        equals(mergedProduct),
      );

      final c1 = CustomerMetadataCrdtRecord(customerId: 9).copyWithUpdates(
        timestamp: _hlc(3000, 0, 'c1'),
        name: 'Ramesh Kirana',
        creditLimitPaise: 500000,
        isPinned: true,
      );
      final c2 = CustomerMetadataCrdtRecord(customerId: 9).copyWithUpdates(
        timestamp: _hlc(3100, 0, 'c2'),
        phone: '9876543210',
        creditLimitPaise: 750000,
      );
      final mergedCust = c1.merge(c2);
      expect(mergedCust.name, 'Ramesh Kirana');
      expect(mergedCust.phone, '9876543210');
      expect(mergedCust.creditLimitPaise, 750000);
      expect(mergedCust.isPinned, isTrue);
      expect(
        CustomerMetadataCrdtRecord.fromJson(mergedCust.toJson()),
        equals(mergedCust),
      );
    });
  });

  group('Phase 102 CrdtMergeEngine algebraic laws & property-based convergence', () {
    const engine = CrdtMergeEngine();

    test('event folding is idempotent and interoperates with Phase 101 event payloads', () {
      var nowMs = 1798360000000;
      final uuidGen = UuidV7Generator(random: Random(99), nowMs: () => nowMs);
      final clock = HybridLogicalClock(
        nodeId: 'counter-1',
        wallClockMs: () => nowMs,
      );

      final ev1 = CrdtDomainEvent(
        eventId: uuidGen.next(),
        entityType: 'stock',
        entityId: 5,
        eventType: 'stock.adjusted',
        hlc: clock.send(),
        payload: const <String, Object?>{
          'productId': 5,
          'qtyDelta': 50,
          'reason': 'opening',
        },
      );
      final ev2 = CrdtDomainEvent(
        eventId: uuidGen.next(),
        entityType: 'bill',
        entityId: 101,
        eventType: 'bill.finalized',
        hlc: clock.send(),
        payload: const <String, Object?>{
          'billId': 101,
          'customerId': 3,
          'khataPaise': 24500,
          'items': <Map<String, Object?>>[
            <String, Object?>{'productId': 5, 'qty': 4},
          ],
        },
      );
      final ev3 = CrdtDomainEvent(
        eventId: uuidGen.next(),
        entityType: 'khata',
        entityId: 88,
        eventType: 'khata.repayment_recorded',
        hlc: clock.send(),
        payload: const <String, Object?>{
          'entryId': 88,
          'customerId': 3,
          'amountPaise': 10000,
        },
      );

      var state = CounterReplicaState.empty();
      state = engine.foldEvent(state, ev1);
      state = engine.foldEvent(state, ev2);
      state = engine.foldEvent(state, ev3);
      // Duplicate replay must remain strict no-op
      final replayed = engine.foldEvent(engine.foldEvent(state, ev2), ev1);
      expect(replayed, equals(state));
      expect(state.stockOf(5), 46);
      expect(state.balancePaiseOf(3), 14500);
      expect(CounterReplicaState.fromJson(state.toJson()), equals(state));
    });

    test('mergeWithReport surfaces concurrent price & creditLimit edits accurately', () {
      final a = CounterReplicaState(
        highWaterHlc: _hlc(5000, 1, 'counter-1'),
        products: <int, ProductCatalogCrdtRecord>{
          1: ProductCatalogCrdtRecord(productId: 1).copyWithUpdates(
            timestamp: _hlc(5000, 1, 'counter-1'),
            name: 'Sugar',
            pricePaise: 4600,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          2: CustomerMetadataCrdtRecord(customerId: 2).copyWithUpdates(
            timestamp: _hlc(5000, 2, 'counter-1'),
            creditLimitPaise: 200000,
          ),
        },
      );
      final b = CounterReplicaState(
        highWaterHlc: _hlc(5200, 0, 'counter-2'),
        products: <int, ProductCatalogCrdtRecord>{
          1: ProductCatalogCrdtRecord(productId: 1).copyWithUpdates(
            timestamp: _hlc(5200, 0, 'counter-2'),
            name: 'Sugar',
            pricePaise: 4800,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          2: CustomerMetadataCrdtRecord(customerId: 2).copyWithUpdates(
            timestamp: _hlc(5200, 1, 'counter-2'),
            creditLimitPaise: 300000,
          ),
        },
      );

      final report = engine.mergeWithReport(a, b, concurrencyWindowMs: 5000);
      expect(report.mergedState.products[1]!.pricePaise, 4800);
      expect(report.mergedState.customers[2]!.creditLimitPaise, 300000);
      expect(report.concurrentFieldEdits.length, 2);
      expect(
        report.concurrentFieldEdits.map((CrdtConcurrentFieldEdit e) => e.fieldName),
        containsAll(<String>['creditLimitPaise', 'pricePaise']),
      );
    });

    test('property-based: 100 random multi-counter scenarios satisfy commutativity, associativity, idempotency, and order invariance', () {
      for (var seed = 1; seed <= 100; seed++) {
        final rng = Random(seed);
        const nodeIds = <String>['counter-1', 'counter-2', 'counter-3', 'counter-4'];
        final replicas = List<CounterReplicaState>.generate(
          4,
          (int idx) => _generateRandomReplicaState(
            rng: rng,
            nodeId: nodeIds[idx],
            seedOffset: seed * 1000 + idx * 100,
          ),
        );

        final a = replicas[0];
        final b = replicas[1];
        final c = replicas[2];
        final d = replicas[3];

        // 1. Idempotency: A ⊔ A == A
        expect(engine.merge(a, a), equals(a), reason: 'seed=$seed idempotency');

        // 2. Commutativity: A ⊔ B == B ⊔ A
        final ab = engine.merge(a, b);
        final ba = engine.merge(b, a);
        expect(ab, equals(ba), reason: 'seed=$seed commutativity');
        expect(ab.hashCode, equals(ba.hashCode));

        // 3. Associativity: (A ⊔ B) ⊔ C == A ⊔ (B ⊔ C)
        final leftAssoc = engine.merge(ab, c);
        final rightAssoc = engine.merge(a, engine.merge(b, c));
        expect(leftAssoc, equals(rightAssoc), reason: 'seed=$seed associativity');

        // 4. Randomized permutations across all 4 offline counters
        final orders = <List<CounterReplicaState>>[];
        for (var p = 0; p < 12; p++) {
          final copy = List<CounterReplicaState>.from(replicas)..shuffle(rng);
          orders.add(copy);
        }
        final check = engine.verifyConvergenceAcrossOrders(orders);
        expect(check.converged, isTrue, reason: 'seed=$seed orderings');

        // Also test tree-style pairwise merge vs sequential fold
        final treeMerge = engine.merge(engine.merge(d, b), engine.merge(c, a));
        expect(treeMerge, equals(check.canonicalState), reason: 'seed=$seed tree');

        // 5. Delta equivalence: merge(baseline, extractDelta(canonical, baseline)) == canonical
        final deltaFromA = engine.extractDelta(check.canonicalState, a);
        expect(engine.merge(a, deltaFromA), equals(check.canonicalState),
            reason: 'seed=$seed delta');
      }
    });
  });
}

CounterReplicaState _generateRandomReplicaState({
  required Random rng,
  required String nodeId,
  required int seedOffset,
}) {
  var wallMs = 1798370000000 + rng.nextInt(5000);
  final clock = HybridLogicalClock(nodeId: nodeId, wallClockMs: () => wallMs);
  final uuidGen = UuidV7Generator(random: rng, nowMs: () => wallMs);

  var stock = StockCrdtLedger();
  var khata = KhataCrdtLedger();
  final products = <int, ProductCatalogCrdtRecord>{};
  final customers = <int, CustomerMetadataCrdtRecord>{};
  final appliedEvents = <String>{};
  HlcTimestamp? highWater;

  final opCount = 8 + rng.nextInt(8);
  for (var i = 0; i < opCount; i++) {
    wallMs += rng.nextInt(150);
    final ts = clock.send();
    highWater = ts;
    appliedEvents.add(uuidGen.next());

    switch (rng.nextInt(5)) {
      case 0:
        final productId = 1 + rng.nextInt(5);
        final delta = rng.nextBool() ? (1 + rng.nextInt(20)) : -(1 + rng.nextInt(10));
        stock = stock.applyAdjustment(
          nodeId: nodeId,
          productId: productId,
          qtyDelta: delta,
        );
      case 1:
        final customerId = 1 + rng.nextInt(4);
        final paise = (1 + rng.nextInt(50)) * 100;
        khata = rng.nextBool()
            ? khata.recordCreditPaise(
                nodeId: nodeId,
                customerId: customerId,
                amountPaise: paise,
              )
            : khata.recordRepaymentPaise(
                nodeId: nodeId,
                customerId: customerId,
                amountPaise: paise,
              );
      case 2:
        final productId = 1 + rng.nextInt(5);
        final base = products[productId] ??
            ProductCatalogCrdtRecord(productId: productId);
        products[productId] = base.copyWithUpdates(
          timestamp: ts,
          pricePaise: (20 + rng.nextInt(200)) * 100,
          localName: rng.nextBool() ? 'आइटम-$seedOffset-$i' : null,
          active: rng.nextInt(10) > 1,
        );
      case 3:
        final productId = 1 + rng.nextInt(5);
        final base = products[productId] ??
            ProductCatalogCrdtRecord(productId: productId);
        final alias = 'alias-${rng.nextInt(4)}';
        products[productId] = rng.nextBool()
            ? base.addAlias(alias, ts)
            : base.removeAlias(alias, ts);
      case 4:
        final customerId = 1 + rng.nextInt(4);
        final base = customers[customerId] ??
            CustomerMetadataCrdtRecord(customerId: customerId);
        customers[customerId] = base.copyWithUpdates(
          timestamp: ts,
          creditLimitPaise: (100 + rng.nextInt(500)) * 100,
          isPinned: rng.nextBool(),
        );
    }
  }

  return CounterReplicaState(
    highWaterHlc: highWater,
    stockLedger: stock,
    khataLedger: khata,
    products: products,
    customers: customers,
    appliedEventIds: appliedEvents,
  );
}
