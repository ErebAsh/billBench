// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/stock_audit_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_audit_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/domain/inventory/fefo_allocator.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _PropertyRng {
  _PropertyRng(this.seed) : _random = math.Random(seed);

  final int seed;
  final math.Random _random;

  int nextInt(int max) => _random.nextInt(max);

  int range(int minInclusive, int maxInclusive) {
    if (maxInclusive <= minInclusive) return minInclusive;
    return minInclusive + _random.nextInt(maxInclusive - minInclusive + 1);
  }

  bool chance(int numerator, [int denominator = 100]) =>
      _random.nextInt(denominator) < numerator;

  T pick<T>(List<T> items) => items[_random.nextInt(items.length)];
}

class _ModelBatch {
  _ModelBatch({
    required this.batchId,
    required this.productId,
    required this.batchNo,
    required this.mrpPaise,
    required this.costPaise,
    required this.qtyInitial,
    required this.qtyRemaining,
    required this.createdAt,
    this.expiryDate,
    this.isOpeningDeficit = false,
  });

  final int batchId;
  final int productId;
  final String batchNo;
  final int mrpPaise;
  final int costPaise;
  final int qtyInitial;
  int qtyRemaining;
  final String? expiryDate;
  final String createdAt;
  final bool isOpeningDeficit;

  FefoBatchCandidate toCandidate() => FefoBatchCandidate(
        batchId: batchId,
        productId: productId,
        batchNo: batchNo,
        mrpPaise: mrpPaise,
        costPaise: costPaise,
        qtyRemaining: qtyRemaining,
        expiryDate: expiryDate,
        createdAt: createdAt,
        isOpeningDeficit: isOpeningDeficit,
      );
}

class _ModelBillItem {
  _ModelBillItem({
    required this.billItemId,
    required this.productId,
    required this.originalQty,
  });

  final int billItemId;
  final int productId;
  final int originalQty;
  int returnedQty = 0;

  int get remainingQty => originalQty - returnedQty;
}

class _ModelBill {
  _ModelBill({
    required this.billId,
    required this.items,
  });

  final int billId;
  final List<_ModelBillItem> items;
  bool isCancelled = false;

  bool get hasAnyRemaining =>
      !isCancelled && items.any((_ModelBillItem i) => i.remainingQty > 0);
}

/// Pure-Dart stateful reference simulator validating FEFO priority, explicit
/// batch override, cancel/return reversals, deficits, write-offs, and cycle counts.
class _DomainInventoryStateMachine {
  _DomainInventoryStateMachine(this.rng) {
    for (var pid = 1; pid <= 4; pid++) {
      stockByProduct[pid] = 0;
    }
  }

  final _PropertyRng rng;
  final Map<int, int> stockByProduct = <int, int>{};
  final List<_ModelBatch> batches = <_ModelBatch>[];
  final List<FefoBatchLedgerRecord> ledger = <FefoBatchLedgerRecord>[];
  final List<_ModelBill> bills = <_ModelBill>[];

  int _nextBatchId = 1;
  int _nextLedgerId = 1;
  int _nextBillId = 1;
  int _nextBillItemId = 1;
  int _tsSeq = 1;

  String _nextTs() {
    final day = ((_tsSeq % 28) + 1).toString().padLeft(2, '0');
    final sec = (_tsSeq % 60).toString().padLeft(2, '0');
    final min = ((_tsSeq ~/ 60) % 60).toString().padLeft(2, '0');
    _tsSeq++;
    return '2026-12-${day}T10:$min:${sec}Z';
  }

  String? _randomExpiry() {
    if (rng.chance(25)) return null;
    final monthOffset = rng.range(0, 4);
    final year = monthOffset == 0 ? 2026 : 2027;
    final month = monthOffset == 0 ? 12 : monthOffset;
    final day = rng.range(1, 28).toString().padLeft(2, '0');
    return '$year-${month.toString().padLeft(2, '0')}-$day';
  }

  void step(int trialIdx) {
    final opRoll = rng.nextInt(100);
    if (opRoll < 32 || batches.isEmpty) {
      _opPurchase();
    } else if (opRoll < 64) {
      _opFefoSale(trialIdx);
    } else if (opRoll < 74) {
      _opPartialReturn(trialIdx);
    } else if (opRoll < 82) {
      _opCancelBill(trialIdx);
    } else if (opRoll < 91) {
      _opWriteoff();
    } else {
      _opCycleCountAdjust();
    }
    _assertInvariants(trialIdx);
  }

  void _opPurchase() {
    final pid = rng.range(1, 4);
    final qty = _qtyForProduct(pid, maxVal: pid == 1 ? 30 : 8000);
    final mrp = rng.range(2000, 15000);
    final cost = rng.range(1000, mrp);
    final expiry = _randomExpiry();
    final ts = _nextTs();

    stockByProduct[pid] = stockByProduct[pid]! + qty;
    var remToAdd = qty;

    // Absorb any opening deficit lot first (matching BatchRepository.syncStockDeltaInTx).
    final deficitIdx = batches.indexWhere(
      (_ModelBatch b) =>
          b.productId == pid && b.isOpeningDeficit && b.qtyRemaining < 0,
    );
    if (deficitIdx >= 0) {
      final defBatch = batches[deficitIdx];
      final recover = math.min(remToAdd, -defBatch.qtyRemaining);
      defBatch.qtyRemaining += recover;
      remToAdd -= recover;
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: defBatch.batchId,
          productId: pid,
          allocationType: 'purchase',
          qtyDelta: recover,
          unitCostPaiseSnapshot: defBatch.costPaise,
          mrpPaiseSnapshot: defBatch.mrpPaise,
        ),
      );
    }

    if (remToAdd > 0) {
      final batchId = _nextBatchId++;
      batches.add(
        _ModelBatch(
          batchId: batchId,
          productId: pid,
          batchNo: 'LOT-$batchId',
          mrpPaise: mrp,
          costPaise: cost,
          qtyInitial: remToAdd,
          qtyRemaining: remToAdd,
          expiryDate: expiry,
          createdAt: ts,
        ),
      );
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: batchId,
          productId: pid,
          allocationType: 'purchase',
          qtyDelta: remToAdd,
          unitCostPaiseSnapshot: cost,
          mrpPaiseSnapshot: mrp,
        ),
      );
    }
  }

  void _opFefoSale(int trialIdx) {
    final billId = _nextBillId++;
    final lineCount = rng.range(1, 3);
    final billItems = <_ModelBillItem>[];

    // Build shared mutable candidate pool across lines of the same checkout.
    final pool =
        batches.map((_ModelBatch b) => b.toCandidate()).toList(growable: false);

    for (var i = 0; i < lineCount; i++) {
      final pid = rng.range(1, 4);
      final billItemId = _nextBillItemId++;
      final positiveStockForPid = pool
          .where(
            (FefoBatchCandidate c) =>
                c.productId == pid && !c.isOpeningDeficit && c.qtyRemaining > 0,
          )
          .toList(growable: false);

      // 20% chance to test explicit batch override if positive stock exists.
      int? overrideId;
      if (positiveStockForPid.isNotEmpty && rng.chance(20)) {
        overrideId = rng.pick(positiveStockForPid).batchId;
      }

      // Allow occasional oversell deficit (10% chance) when buying more than pool.
      final maxPositive = positiveStockForPid.fold<int>(
        0,
        (int sum, FefoBatchCandidate c) => sum + c.qtyRemaining,
      );
      final int qty;
      if (maxPositive > 0 && rng.chance(85)) {
        qty = rng.range(1, maxPositive);
      } else {
        qty = _qtyForProduct(pid, maxVal: pid == 1 ? 8 : 1500);
      }

      final preSnapshot = List<FefoBatchCandidate>.of(pool);
      final plan = FefoAllocator.planAllocation(
        productId: pid,
        requestedQty: qty,
        candidates: pool,
        overrideBatchId: overrideId,
        allowNegativeDeficit: true,
      );

      // Verify FEFO ordering whenever no override was used: any unexhausted
      // eligible candidate remaining after the plan must NOT sort strictly before
      // any later FEFO slice chosen by the plan!
      if (!plan.usedOverride && plan.slices.length >= 2) {
        for (var s = 1; s < plan.slices.length; s++) {
          final prev = preSnapshot.firstWhere(
            (FefoBatchCandidate c) => c.batchId == plan.slices[s - 1].batchId,
          );
          final curr = preSnapshot.firstWhere(
            (FefoBatchCandidate c) => c.batchId == plan.slices[s].batchId,
          );
          expect(
            FefoAllocator.compareCandidates(prev, curr),
            lessThan(0),
            reason:
                'Seed ${rng.seed} trial $trialIdx violated strict FEFO slice order',
          );
        }
      }

      // Apply plan slices to authoritative model batches & ledger.
      for (final slice in plan.slices) {
        final b = batches.firstWhere(
          (_ModelBatch lot) => lot.batchId == slice.batchId,
        );
        b.qtyRemaining -= slice.qtyAllocated;
        ledger.add(
          FefoBatchLedgerRecord(
            id: _nextLedgerId++,
            batchId: slice.batchId,
            productId: pid,
            allocationType: 'sale',
            qtyDelta: -slice.qtyAllocated,
            unitCostPaiseSnapshot: slice.unitCostPaise,
            mrpPaiseSnapshot: slice.mrpPaise,
            billId: billId,
            billItemId: billItemId,
          ),
        );
      }

      if (plan.unallocatedDeficitQty > 0) {
        _recordDeficit(
          pid: pid,
          qtyDeducted: plan.unallocatedDeficitQty,
          allocationType: 'sale',
          billId: billId,
          billItemId: billItemId,
        );
      }

      stockByProduct[pid] = stockByProduct[pid]! - qty;
      billItems.add(
        _ModelBillItem(
          billItemId: billItemId,
          productId: pid,
          originalQty: qty,
        ),
      );
    }

    bills.add(_ModelBill(billId: billId, items: billItems));
  }

  void _opPartialReturn(int trialIdx) {
    final activeBills =
        bills.where((_ModelBill b) => b.hasAnyRemaining).toList(growable: false);
    if (activeBills.isEmpty) {
      _opPurchase();
      return;
    }
    final bill = rng.pick(activeBills);
    final returnableItems = bill.items
        .where((_ModelBillItem i) => i.remainingQty > 0)
        .toList(growable: false);
    final item = rng.pick(returnableItems);
    final qtyRet = rng.range(1, item.remainingQty);

    final itemLedger = ledger
        .where((FefoBatchLedgerRecord r) => r.billItemId == item.billItemId)
        .toList(growable: false);
    final reversals = FefoAllocator.planReturnReversal(
      billItemId: item.billItemId,
      qtyReturned: qtyRet,
      itemAllocations: itemLedger,
    );

    final plannedTotal = reversals.fold<int>(
      0,
      (int sum, FefoReversalSlice r) => sum + r.qtyToRestore,
    );
    expect(
      plannedTotal,
      qtyRet,
      reason: 'Seed ${rng.seed} trial $trialIdx partial return conservation',
    );

    for (final rev in reversals) {
      final b = batches.firstWhere(
        (_ModelBatch lot) => lot.batchId == rev.batchId,
      );
      b.qtyRemaining += rev.qtyToRestore;
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: rev.batchId,
          productId: rev.productId,
          allocationType: 'return_restore',
          qtyDelta: rev.qtyToRestore,
          unitCostPaiseSnapshot: rev.unitCostPaiseSnapshot,
          mrpPaiseSnapshot: rev.mrpPaiseSnapshot,
          billId: bill.billId,
          billItemId: item.billItemId,
        ),
      );
    }

    item.returnedQty += qtyRet;
    stockByProduct[item.productId] = stockByProduct[item.productId]! + qtyRet;
  }

  void _opCancelBill(int trialIdx) {
    final activeBills =
        bills.where((_ModelBill b) => b.hasAnyRemaining).toList(growable: false);
    if (activeBills.isEmpty) {
      _opPurchase();
      return;
    }
    final bill = rng.pick(activeBills);
    final billLedger = ledger
        .where((FefoBatchLedgerRecord r) => r.billId == bill.billId)
        .toList(growable: false);

    final reversals = FefoAllocator.planCancelReversal(
      billAllocations: billLedger,
    );

    final expectedRestore = bill.items.fold<int>(
      0,
      (int sum, _ModelBillItem i) => sum + i.remainingQty,
    );
    final plannedRestore = reversals.fold<int>(
      0,
      (int sum, FefoReversalSlice r) => sum + r.qtyToRestore,
    );
    expect(
      plannedRestore,
      expectedRestore,
      reason: 'Seed ${rng.seed} trial $trialIdx cancel restore total mismatch',
    );

    for (final rev in reversals) {
      final b = batches.firstWhere(
        (_ModelBatch lot) => lot.batchId == rev.batchId,
      );
      b.qtyRemaining += rev.qtyToRestore;
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: rev.batchId,
          productId: rev.productId,
          allocationType: 'cancel_restore',
          qtyDelta: rev.qtyToRestore,
          unitCostPaiseSnapshot: rev.unitCostPaiseSnapshot,
          mrpPaiseSnapshot: rev.mrpPaiseSnapshot,
          billId: bill.billId,
          billItemId: rev.billItemId,
        ),
      );
    }

    for (final item in bill.items) {
      stockByProduct[item.productId] =
          stockByProduct[item.productId]! + item.remainingQty;
      item.returnedQty = item.originalQty;
    }
    bill.isCancelled = true;
  }

  void _opWriteoff() {
    final pid = rng.range(1, 4);
    final current = stockByProduct[pid]!;
    if (current <= 0) {
      _opPurchase();
      return;
    }
    final woQty = rng.range(1, math.max(1, current ~/ 2));
    _applyDeltaSync(pid: pid, qtyDelta: -woQty, allocationType: 'writeoff');
  }

  void _opCycleCountAdjust() {
    final pid = rng.range(1, 4);
    final current = stockByProduct[pid]!;
    final delta = rng.chance(50)
        ? rng.range(1, pid == 1 ? 10 : 2000)
        : -rng.range(1, math.max(1, math.min(current.abs() + 2, pid == 1 ? 8 : 1500)));
    _applyDeltaSync(pid: pid, qtyDelta: delta, allocationType: 'cycle_adjust');
  }

  void _applyDeltaSync({
    required int pid,
    required int qtyDelta,
    required String allocationType,
  }) {
    if (qtyDelta == 0) return;
    stockByProduct[pid] = stockByProduct[pid]! + qtyDelta;

    if (qtyDelta > 0) {
      var remToAdd = qtyDelta;
      final defIdx = batches.indexWhere(
        (_ModelBatch b) =>
            b.productId == pid && b.isOpeningDeficit && b.qtyRemaining < 0,
      );
      if (defIdx >= 0) {
        final defLot = batches[defIdx];
        final recover = math.min(remToAdd, -defLot.qtyRemaining);
        defLot.qtyRemaining += recover;
        remToAdd -= recover;
        ledger.add(
          FefoBatchLedgerRecord(
            id: _nextLedgerId++,
            batchId: defLot.batchId,
            productId: pid,
            allocationType: allocationType,
            qtyDelta: recover,
            unitCostPaiseSnapshot: defLot.costPaise,
            mrpPaiseSnapshot: defLot.mrpPaise,
          ),
        );
      }
      if (remToAdd > 0) {
        final batchId = _nextBatchId++;
        batches.add(
          _ModelBatch(
            batchId: batchId,
            productId: pid,
            batchNo: 'ADJ-$batchId',
            mrpPaise: 5000,
            costPaise: 4000,
            qtyInitial: remToAdd,
            qtyRemaining: remToAdd,
            createdAt: _nextTs(),
          ),
        );
        ledger.add(
          FefoBatchLedgerRecord(
            id: _nextLedgerId++,
            batchId: batchId,
            productId: pid,
            allocationType: allocationType,
            qtyDelta: remToAdd,
            unitCostPaiseSnapshot: 4000,
            mrpPaiseSnapshot: 5000,
          ),
        );
      }
      return;
    }

    var remToDeduct = -qtyDelta;
    final activeLots = batches
        .where(
          (_ModelBatch b) =>
              b.productId == pid && !b.isOpeningDeficit && b.qtyRemaining > 0,
        )
        .toList(growable: false)
      ..sort(
        (_ModelBatch a, _ModelBatch b) =>
            FefoAllocator.compareCandidates(a.toCandidate(), b.toCandidate()),
      );

    for (final lot in activeLots) {
      if (remToDeduct <= 0) break;
      final take = math.min(remToDeduct, lot.qtyRemaining);
      if (take <= 0) continue;
      lot.qtyRemaining -= take;
      remToDeduct -= take;
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: lot.batchId,
          productId: pid,
          allocationType: allocationType,
          qtyDelta: -take,
          unitCostPaiseSnapshot: lot.costPaise,
          mrpPaiseSnapshot: lot.mrpPaise,
        ),
      );
    }

    if (remToDeduct > 0) {
      _recordDeficit(
        pid: pid,
        qtyDeducted: remToDeduct,
        allocationType: allocationType,
      );
    }
  }

  void _recordDeficit({
    required int pid,
    required int qtyDeducted,
    required String allocationType,
    int? billId,
    int? billItemId,
  }) {
    final defIdx = batches.indexWhere(
      (_ModelBatch b) => b.productId == pid && b.isOpeningDeficit,
    );
    if (defIdx >= 0) {
      final defLot = batches[defIdx];
      defLot.qtyRemaining -= qtyDeducted;
      ledger.add(
        FefoBatchLedgerRecord(
          id: _nextLedgerId++,
          batchId: defLot.batchId,
          productId: pid,
          allocationType: allocationType,
          qtyDelta: -qtyDeducted,
          unitCostPaiseSnapshot: defLot.costPaise,
          mrpPaiseSnapshot: defLot.mrpPaise,
          billId: billId,
          billItemId: billItemId,
        ),
      );
      return;
    }

    final batchId = _nextBatchId++;
    batches.add(
      _ModelBatch(
        batchId: batchId,
        productId: pid,
        batchNo: ProductBatches.openingDeficitBatchNo,
        mrpPaise: 5000,
        costPaise: 4000,
        qtyInitial: -qtyDeducted,
        qtyRemaining: -qtyDeducted,
        createdAt: _nextTs(),
        isOpeningDeficit: true,
      ),
    );
    ledger.add(
      FefoBatchLedgerRecord(
        id: _nextLedgerId++,
        batchId: batchId,
        productId: pid,
        allocationType: allocationType,
        qtyDelta: -qtyDeducted,
        unitCostPaiseSnapshot: 4000,
        mrpPaiseSnapshot: 5000,
        billId: billId,
        billItemId: billItemId,
      ),
    );
  }

  int _qtyForProduct(int pid, {required int maxVal}) {
    return pid == 1 ? rng.range(1, maxVal) : rng.range(50, maxVal);
  }

  void _assertInvariants(int trialIdx) {
    for (final pid in stockByProduct.keys) {
      final prodBatches =
          batches.where((_ModelBatch b) => b.productId == pid);
      final batchSum = prodBatches.fold<int>(
        0,
        (int sum, _ModelBatch b) => sum + b.qtyRemaining,
      );
      expect(
        batchSum,
        stockByProduct[pid],
        reason:
            'Seed ${rng.seed} trial $trialIdx product #$pid stock/batch divergence',
      );
    }

    final ledgerByBatch = <int, int>{};
    for (final row in ledger) {
      ledgerByBatch[row.batchId] =
          (ledgerByBatch[row.batchId] ?? 0) + row.qtyDelta;
    }
    for (final b in batches) {
      if (!b.isOpeningDeficit) {
        expect(
          b.qtyRemaining,
          greaterThanOrEqualTo(0),
          reason:
              'Seed ${rng.seed} trial $trialIdx non-deficit batch #${b.batchId} went negative',
        );
      }
      expect(
        ledgerByBatch[b.batchId] ?? 0,
        b.qtyRemaining,
        reason:
            'Seed ${rng.seed} trial $trialIdx batch #${b.batchId} allocation ledger mismatch',
      );
    }
  }
}

Future<void> _assertSqliteConservation(
  AppDatabase db, {
  required int seed,
  required int step,
}) async {
  // 1. products.stock_qty == SUM(stock_movements.qty_change)
  final moveDiffs = await db
      .customSelect(
        'SELECT p.id, p.stock_qty, COALESCE(SUM(sm.qty_change), 0) AS msum '
        'FROM products p '
        'LEFT JOIN stock_movements sm ON sm.product_id = p.id '
        'GROUP BY p.id, p.stock_qty '
        'HAVING p.stock_qty != COALESCE(SUM(sm.qty_change), 0);',
      )
      .get();
  expect(
    moveDiffs,
    isEmpty,
    reason: 'Seed $seed step $step stock_movements divergence',
  );

  // 2. products.stock_qty == SUM(product_batches.qty_remaining)
  final batchDiffs = await db
      .customSelect(
        'SELECT p.id, p.stock_qty, COALESCE(SUM(pb.qty_remaining), 0) AS bsum '
        'FROM products p '
        'LEFT JOIN product_batches pb ON pb.product_id = p.id '
        'GROUP BY p.id, p.stock_qty '
        'HAVING p.stock_qty != COALESCE(SUM(pb.qty_remaining), 0);',
      )
      .get();
  expect(
    batchDiffs,
    isEmpty,
    reason: 'Seed $seed step $step batch/stock divergence',
  );

  // 3. Per-batch: product_batches.qty_remaining == SUM(batch_allocations.qty_delta)
  final allocDiffs = await db
      .customSelect(
        'SELECT pb.id, pb.qty_remaining, COALESCE(SUM(ba.qty_delta), 0) AS asum '
        'FROM product_batches pb '
        'LEFT JOIN batch_allocations ba ON ba.batch_id = pb.id '
        'GROUP BY pb.id, pb.qty_remaining '
        'HAVING pb.qty_remaining != COALESCE(SUM(ba.qty_delta), 0);',
      )
      .get();
  expect(
    allocDiffs,
    isEmpty,
    reason: 'Seed $seed step $step batch_allocations ledger divergence',
  );

  // 4. Non-deficit batches are never negative.
  final negativeBatches = await db
      .customSelect(
        'SELECT id, batch_no, qty_remaining FROM product_batches '
        "WHERE qty_remaining < 0 AND batch_no != '${ProductBatches.openingDeficitBatchNo}';",
      )
      .get();
  expect(
    negativeBatches,
    isEmpty,
    reason: 'Seed $seed step $step unexpected negative regular batch',
  );
}

void main() {
  group('Phase 164 Group 1: Pure Domain FEFO & Conservation Property Suite (3,600+ Steps)', () {
    const seeds = <int>[16401, 16402, 16403, 16404, 16405, 16406];
    const stepsPerSeed = 600; // 6 * 600 = 3,600 randomized sequences

    for (final seed in seeds) {
      test('seed $seed executes $stepsPerSeed randomized FEFO sequences with zero divergence', () {
        final machine = _DomainInventoryStateMachine(_PropertyRng(seed));
        for (var i = 0; i < stepsPerSeed; i++) {
          machine.step(i);
        }
        expect(machine.batches, isNotEmpty);
        expect(machine.ledger, isNotEmpty);
      });
    }
  });

  group('Phase 164 Group 2: End-to-End SQLite Repository Conservation Property Runs', () {
    const dbSeeds = <int>[16411, 16412, 16413];
    const dbStepsPerSeed = 120; // 3 * 120 = 360 full SQLite transactions

    for (final seed in dbSeeds) {
      test('SQLite seed $seed maintains 100% conservation across purchase, FEFO sale, cancel, return, writeoff & cycle count', () async {
        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        final rng = _PropertyRng(seed);
        final clock = FixedClock(DateTime(2026, 12, 1, 9, 0));
        final shopRepo = ShopRepository(
          db: db,
          pinHasher: PinHasher(iterations: 1000),
        );
        await shopRepo.saveInitialSetup(
          name: 'Property Kirana Store',
          language: 'en',
          pin: '1234',
        );

        final productRepo = ProductRepository(db: db, clock: clock);
        final purchaseRepo = PurchaseRepository(db: db, clock: clock);
        final billRepo = BillRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
        );
        final returnsRepo = ReturnsRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
          billRepository: billRepo,
        );
        final writeoffRepo = WriteoffRepository(db: db, clock: clock);
        final stockRepo = StockRepository(db: db, clock: clock);
        final auditRepo = StockAuditRepository(db: db, clock: clock);

        try {
          final supplier = await purchaseRepo.upsertSupplier(
            const SupplierUpsertInput(name: 'National Wholesale'),
          );

          final biscuit = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Parle-G',
              unit: ProductUnit.piece,
              pricePaise: 1000,
              costPaise: 800,
              stockQty: 0,
              lowStockQty: 5,
            ),
          );
          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Sugar Loose',
              unit: ProductUnit.kg,
              pricePaise: 4600,
              costPaise: 4000,
              stockQty: 0,
              lowStockQty: 1000,
            ),
          );
          final oil = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Mustard Oil',
              unit: ProductUnit.litre,
              pricePaise: 16000,
              costPaise: 14000,
              stockQty: 0,
              lowStockQty: 1000,
            ),
          );

          final products = <ProductRow>[biscuit, sugar, oil];
          final openBillIds = <int>[];

          for (var step = 0; step < dbStepsPerSeed; step++) {
            clock.current = clock.current.add(const Duration(minutes: 15));
            final op = rng.nextInt(100);

            if (op < 30) {
              // Purchase with optional expiry date.
              final p = rng.pick(products);
              final unit = ProductUnit.fromDbValue(p.unit);
              final qty = unit == ProductUnit.piece
                  ? rng.range(5, 25)
                  : rng.range(1000, 6000);
              final cost = rng.range(700, p.pricePaise);
              final exp = rng.chance(30)
                  ? null
                  : '2027-0${rng.range(1, 6)}-${rng.range(10, 28)}';
              await purchaseRepo.recordPurchase(
                PurchaseInput(
                  productId: p.id,
                  supplierId: supplier.id,
                  qty: qty,
                  costPaise: cost,
                  expiryDate: exp,
                  batchNo: 'LOT-$seed-$step',
                ),
              );
            } else if (op < 60) {
              // FEFO multi-line sale (occasionally with explicit batch override).
              final lines = <CartLine>[];
              var totalPaise = 0;
              final count = rng.range(1, 2);
              for (var l = 0; l < count; l++) {
                final p = rng.pick(products);
                final unit = ProductUnit.fromDbValue(p.unit);
                final live = (await productRepo.getById(p.id))!;
                final maxPick = live.stockQty > 0
                    ? live.stockQty
                    : (unit == ProductUnit.piece ? 4 : 500);
                final qty = unit == ProductUnit.piece
                    ? rng.range(1, math.min(6, math.max(1, maxPick)))
                    : rng.range(250, math.min(2000, math.max(250, maxPick)));

                int? overrideId;
                final activeBatches = await db
                    .customSelect(
                      'SELECT id FROM product_batches '
                      'WHERE product_id = ? AND qty_remaining > 0 '
                      'ORDER BY id ASC;',
                      variables: <Variable<Object>>[Variable.withInt(p.id)],
                    )
                    .get();
                if (activeBatches.isNotEmpty && rng.chance(25)) {
                  overrideId = activeBatches.last.read<int>('id');
                }

                final line = CartLine(
                  productId: p.id,
                  nameSnapshot: p.name,
                  unit: unit,
                  unitPricePaise: p.pricePaise,
                  qty: qty,
                  overrideBatchId: overrideId,
                );
                lines.add(line);
                totalPaise += lineTotalPaise(p.pricePaise, qty, unit);
              }
              final saved = await billRepo.saveBill(
                CheckoutDraft(
                  lines: lines,
                  discountPaise: 0,
                  cashPaise: totalPaise,
                  upiPaise: 0,
                  khataPaise: 0,
                ),
              );
              openBillIds.add(saved.bill.id);
            } else if (op < 72 && openBillIds.isNotEmpty) {
              // Partial or full sales return on a random returnable bill.
              final billId = rng.pick(openBillIds);
              final snap = await returnsRepo.loadReturnableSnapshot(billId);
              if (snap != null && snap.hasAnyRemaining) {
                final candidates = snap.returnableItems
                    .where((ReturnableBillItemState i) => i.remainingQty > 0)
                    .toList(growable: false);
                final target = rng.pick(candidates);
                final qtyRet = rng.range(1, target.remainingQty);
                final quote = ReturnsCalculator.computeQuote(
                  items: snap.returnableItems,
                  requests: <ReturnLineRequest>[
                    ReturnLineRequest(
                      billItemId: target.billItemId,
                      qtyReturned: qtyRet,
                    ),
                  ],
                  billSubtotalPaise: snap.billSummary.bill.subtotalPaise,
                  billTotalPaise: snap.billSummary.bill.totalPaise,
                );
                await returnsRepo.processReturn(
                  SalesReturnDraft(
                    originalBillId: billId,
                    items: <ReturnLineRequest>[
                      ReturnLineRequest(
                        billItemId: target.billItemId,
                        qtyReturned: qtyRet,
                      ),
                    ],
                    cashRefundPaise: quote.totalRefundPaise,
                    upiRefundPaise: 0,
                    khataCreditPaise: 0,
                    reason: 'Property return',
                  ),
                  pin: '1234',
                );
              }
            } else if (op < 82 && openBillIds.isNotEmpty) {
              // Bill cancellation (blocked cleanly when sales returns already exist).
              final billId = openBillIds.removeLast();
              final snap = await returnsRepo.loadReturnableSnapshot(billId);
              if (snap != null && !snap.billSummary.isCancelled) {
                if (snap.issuedCreditNotes.isNotEmpty) {
                  await expectLater(
                    () => billRepo.cancelBill(billId: billId, pin: '1234'),
                    throwsA(isA<ValidationFailure>()),
                  );
                } else {
                  await billRepo.cancelBill(billId: billId, pin: '1234');
                }
              }
            } else if (op < 91) {
              // Write-off (damaged/shrinkage or purchase-linked batch write-off).
              final p = rng.pick(products);
              final live = (await productRepo.getById(p.id))!;
              if (live.stockQty > 0) {
                final qty = rng.range(1, math.max(1, live.stockQty ~/ 3));
                final unit = ProductUnit.fromDbValue(p.unit);
                final cost = live.costPaise ?? 500;
                final impact = WriteoffPnlCalculator.computeImpact(
                  unitCostPaise: cost,
                  qty: qty,
                  unit: unit,
                  reasonCode: WriteoffReasonCode.damaged,
                );
                if (impact.costImpactPaise > 0) {
                  await writeoffRepo.recordWriteoff(
                    StockWriteoffInput(
                      productId: p.id,
                      reasonCode: WriteoffReasonCode.damaged,
                      qty: qty,
                      unitCostPaise: cost,
                      notes: 'Prop writeoff $step',
                    ),
                  );
                }
              }
            } else if (op < 96) {
              // Direct stock adjustment (+ or -).
              final p = rng.pick(products);
              final unit = ProductUnit.fromDbValue(p.unit);
              final delta = rng.chance(50)
                  ? (unit == ProductUnit.piece ? 3 : 500)
                  : -(unit == ProductUnit.piece ? 2 : 250);
              await stockRepo.adjustStock(
                productId: p.id,
                qtyDelta: delta,
                reason: StockAdjustmentReason.adjustment,
              );
            } else {
              // Blind cycle count & PIN reconciliation with mixed variances.
              final session = await auditRepo.createSession(
                const CreateCycleCountInput(
                  scope: StockAuditScope.allActive,
                  blindMode: true,
                ),
              );
              for (final detail in session.lines) {
                final pid = detail.line.productId;
                final live = (await productRepo.getById(pid))!;
                final unit = ProductUnit.fromDbValue(live.unit);
                final jitter = unit == ProductUnit.piece
                    ? rng.range(-2, 3)
                    : rng.range(-300, 400);
                final counted = math.max(0, live.stockQty + jitter);
                await auditRepo.setLineCount(
                  sessionId: session.session.id,
                  productId: pid,
                  countedQty: counted,
                );
              }
              await auditRepo.reconcileSession(sessionId: session.session.id);
            }

            await _assertSqliteConservation(db, seed: seed, step: step);
          }

          final fkViolations =
              await db.customSelect('PRAGMA foreign_key_check;').get();
          expect(fkViolations, isEmpty);
        } finally {
          await db.close();
        }
      });
    }
  });
}
