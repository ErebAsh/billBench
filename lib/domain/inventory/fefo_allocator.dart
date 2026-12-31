// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Immutable lot projection consumed by pure-Dart [FefoAllocator] (`Phase 159`).
class FefoBatchCandidate {
  const FefoBatchCandidate({
    required this.batchId,
    required this.productId,
    required this.batchNo,
    required this.mrpPaise,
    required this.costPaise,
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
  final int qtyRemaining;
  final String? expiryDate;
  final String createdAt;
  final bool isOpeningDeficit;

  FefoBatchCandidate copyWith({int? qtyRemaining}) {
    return FefoBatchCandidate(
      batchId: batchId,
      productId: productId,
      batchNo: batchNo,
      mrpPaise: mrpPaise,
      costPaise: costPaise,
      qtyRemaining: qtyRemaining ?? this.qtyRemaining,
      expiryDate: expiryDate,
      createdAt: createdAt,
      isOpeningDeficit: isOpeningDeficit,
    );
  }
}

/// Single lot deduction slice produced by [FefoAllocator.planAllocation].
class FefoAllocationSlice {
  const FefoAllocationSlice({
    required this.batchId,
    required this.batchNo,
    required this.qtyAllocated,
    required this.unitCostPaise,
    required this.mrpPaise,
    this.expiryDate,
    this.isOverride = false,
  });

  final int batchId;
  final String batchNo;
  final int qtyAllocated;
  final int unitCostPaise;
  final int mrpPaise;
  final String? expiryDate;
  final bool isOverride;

  /// Computes exact integer-paise cost of goods sold for this slice.
  int costTotalPaise(ProductUnit unit) =>
      lineTotalPaise(unitCostPaise, qtyAllocated, unit);
}

/// Deterministic FEFO allocation plan for a single sold bill line (`Phase 159`).
class FefoAllocationPlan {
  const FefoAllocationPlan({
    required this.productId,
    required this.requestedQty,
    required this.slices,
    required this.unallocatedDeficitQty,
    required this.usedOverride,
  });

  final int productId;
  final int requestedQty;
  final List<FefoAllocationSlice> slices;

  /// Shortfall beyond active positive batches when counter oversells stock.
  final int unallocatedDeficitQty;
  final bool usedOverride;

  int get totalAllocatedFromBatches => slices.fold<int>(
        0,
        (int sum, FefoAllocationSlice s) => sum + s.qtyAllocated,
      );

  bool get isFullyCoveredByPositiveBatches => unallocatedDeficitQty == 0;

  /// Computes exact integer-paise cost sum across all allocated slices.
  int totalSliceCostPaise(ProductUnit unit) => slices.fold<int>(
        0,
        (int sum, FefoAllocationSlice s) => sum + s.costTotalPaise(unit),
      );
}

/// Historical `batch_allocations` record projected for deterministic cancel/return reversal.
class FefoBatchLedgerRecord {
  const FefoBatchLedgerRecord({
    required this.id,
    required this.batchId,
    required this.productId,
    required this.allocationType,
    required this.qtyDelta,
    required this.unitCostPaiseSnapshot,
    required this.mrpPaiseSnapshot,
    this.billId,
    this.billItemId,
  });

  final int id;
  final int batchId;
  final int productId;

  /// Matches `BatchAllocationType.dbValue` (`'sale'`, `'cancel_restore'`, `'return_restore'`).
  final String allocationType;
  final int qtyDelta;
  final int unitCostPaiseSnapshot;
  final int mrpPaiseSnapshot;
  final int? billId;
  final int? billItemId;
}

/// Planned positive restoration slice for a single batch on cancel or sales return.
class FefoReversalSlice {
  const FefoReversalSlice({
    required this.batchId,
    required this.productId,
    required this.qtyToRestore,
    required this.unitCostPaiseSnapshot,
    required this.mrpPaiseSnapshot,
    this.billItemId,
  });

  final int batchId;
  final int productId;
  final int qtyToRestore;
  final int unitCostPaiseSnapshot;
  final int mrpPaiseSnapshot;
  final int? billItemId;
}

/// Pure-Dart FEFO (First-Expired-First-Out) batch allocator & reversal planner (`Phase 159`).
abstract final class FefoAllocator {
  /// Deterministic FEFO + FIFO tie-break comparator:
  /// 1. Non-null `expiryDate` comes before `null` (unexpiring/opening) stock.
  /// 2. Earlier `expiryDate` (`YYYY-MM-DD`) comes first.
  /// 3. Earlier `createdAt` comes first (FIFO within identical expiry).
  /// 4. Smaller `batchId` breaks remaining ties deterministically.
  static int compareCandidates(FefoBatchCandidate a, FefoBatchCandidate b) {
    final aHasExp = a.expiryDate != null && a.expiryDate!.isNotEmpty;
    final bHasExp = b.expiryDate != null && b.expiryDate!.isNotEmpty;
    if (aHasExp != bHasExp) {
      return aHasExp ? -1 : 1;
    }
    if (aHasExp && bHasExp) {
      final byExp = a.expiryDate!.compareTo(b.expiryDate!);
      if (byExp != 0) return byExp;
    }
    final byCreated = a.createdAt.compareTo(b.createdAt);
    if (byCreated != 0) return byCreated;
    return a.batchId.compareTo(b.batchId);
  }

  /// Returns a new list sorted in deterministic FEFO order.
  static List<FefoBatchCandidate> sortFefo(
    Iterable<FefoBatchCandidate> candidates,
  ) {
    final list = candidates.toList(growable: false)..sort(compareCandidates);
    return List<FefoBatchCandidate>.unmodifiable(list);
  }

  /// Allocates [requestedQty] across active batches of [productId] in FEFO order,
  /// honoring an optional explicit [overrideBatchId] at checkout.
  ///
  /// When [mutablePool] is passed, allocated quantities are subtracted in-place so
  /// multiple lines for the same SKU inside one checkout allocate sequentially
  /// without double-spending any lot.
  static FefoAllocationPlan planAllocation({
    required int productId,
    required int requestedQty,
    required List<FefoBatchCandidate> candidates,
    int? overrideBatchId,
    bool strictOverrideOnly = false,
    bool allowNegativeDeficit = true,
  }) {
    if (requestedQty <= 0) {
      throw const ValidationFailure(
        'Requested allocation quantity must be greater than zero.',
      );
    }

    var remaining = requestedQty;
    final slices = <FefoAllocationSlice>[];
    var usedOverride = false;

    if (overrideBatchId != null) {
      final overrideIdx = candidates.indexWhere(
        (FefoBatchCandidate c) => c.batchId == overrideBatchId,
      );
      if (overrideIdx < 0) {
        throw ValidationFailure(
          'Selected override batch #$overrideBatchId was not found for product #$productId.',
        );
      }
      final overrideLot = candidates[overrideIdx];
      if (overrideLot.productId != productId) {
        throw ValidationFailure(
          'Override batch "${overrideLot.batchNo}" does not belong to product #$productId.',
        );
      }
      if (overrideLot.isOpeningDeficit || overrideLot.qtyRemaining <= 0) {
        throw ValidationFailure(
          'Override batch "${overrideLot.batchNo}" has no positive stock remaining.',
        );
      }
      if (strictOverrideOnly && overrideLot.qtyRemaining < requestedQty) {
        throw ValidationFailure(
          'Override batch "${overrideLot.batchNo}" only has '
          '${overrideLot.qtyRemaining} remaining (requested $requestedQty).',
        );
      }

      final take = math.min(remaining, overrideLot.qtyRemaining);
      slices.add(
        FefoAllocationSlice(
          batchId: overrideLot.batchId,
          batchNo: overrideLot.batchNo,
          qtyAllocated: take,
          unitCostPaise: overrideLot.costPaise,
          mrpPaise: overrideLot.mrpPaise,
          expiryDate: overrideLot.expiryDate,
          isOverride: true,
        ),
      );
      candidates[overrideIdx] = overrideLot.copyWith(
        qtyRemaining: overrideLot.qtyRemaining - take,
      );
      remaining -= take;
      usedOverride = true;
    }

    if (remaining > 0) {
      final eligibleIndices = <int>[
        for (var i = 0; i < candidates.length; i++)
          if (candidates[i].productId == productId &&
              !candidates[i].isOpeningDeficit &&
              candidates[i].qtyRemaining > 0)
            i,
      ];
      eligibleIndices.sort(
        (int ia, int ib) => compareCandidates(candidates[ia], candidates[ib]),
      );

      for (final idx in eligibleIndices) {
        if (remaining <= 0) break;
        final lot = candidates[idx];
        final take = math.min(remaining, lot.qtyRemaining);
        if (take <= 0) continue;

        slices.add(
          FefoAllocationSlice(
            batchId: lot.batchId,
            batchNo: lot.batchNo,
            qtyAllocated: take,
            unitCostPaise: lot.costPaise,
            mrpPaise: lot.mrpPaise,
            expiryDate: lot.expiryDate,
            isOverride: false,
          ),
        );
        candidates[idx] = lot.copyWith(
          qtyRemaining: lot.qtyRemaining - take,
        );
        remaining -= take;
      }
    }

    if (remaining > 0 && !allowNegativeDeficit) {
      throw ValidationFailure(
        'Insufficient positive batch stock for product #$productId '
        '(short by $remaining).',
      );
    }

    return FefoAllocationPlan(
      productId: productId,
      requestedQty: requestedQty,
      slices: List<FefoAllocationSlice>.unmodifiable(slices),
      unallocatedDeficitQty: remaining,
      usedOverride: usedOverride,
    );
  }

  /// Plans exact per-batch restorations when cancelling an entire bill,
  /// subtracting any quantities already restored by prior sales returns or cancels.
  static List<FefoReversalSlice> planCancelReversal({
    required List<FefoBatchLedgerRecord> billAllocations,
  }) {
    final saleRows = billAllocations
        .where(
          (FefoBatchLedgerRecord r) =>
              r.allocationType == 'sale' && r.qtyDelta < 0,
        )
        .toList(growable: false)
      ..sort((a, b) => a.id.compareTo(b.id));

    if (saleRows.isEmpty) {
      return const <FefoReversalSlice>[];
    }

    // Track net already-restored per (batchId, billItemId) key, plus unassigned bill-level restores.
    final restoredByKey = <String, int>{};
    for (final row in billAllocations) {
      if ((row.allocationType == 'return_restore' ||
              row.allocationType == 'cancel_restore') &&
          row.qtyDelta > 0) {
        final key = '${row.batchId}:${row.billItemId ?? -1}';
        restoredByKey[key] = (restoredByKey[key] ?? 0) + row.qtyDelta;
      }
    }

    final planned = <FefoReversalSlice>[];
    for (final sale in saleRows) {
      final key = '${sale.batchId}:${sale.billItemId ?? -1}';
      final deducted = -sale.qtyDelta;
      final already = restoredByKey[key] ?? 0;
      final consumeAlready = math.min(deducted, already);
      restoredByKey[key] = already - consumeAlready;

      final toRestore = deducted - consumeAlready;
      if (toRestore <= 0) continue;

      planned.add(
        FefoReversalSlice(
          batchId: sale.batchId,
          productId: sale.productId,
          qtyToRestore: toRestore,
          unitCostPaiseSnapshot: sale.unitCostPaiseSnapshot,
          mrpPaiseSnapshot: sale.mrpPaiseSnapshot,
          billItemId: sale.billItemId,
        ),
      );
    }

    return List<FefoReversalSlice>.unmodifiable(planned);
  }

  /// Plans deterministic per-batch restorations for a partial or full sales return
  /// of [qtyReturned] units on a single [billItemId].
  ///
  /// Restores in reverse allocation order (`sale` rows descending by `id`) so
  /// later-expiring / later-deducted batches are restocked before earlier FEFO lots.
  static List<FefoReversalSlice> planReturnReversal({
    required int billItemId,
    required int qtyReturned,
    required List<FefoBatchLedgerRecord> itemAllocations,
  }) {
    if (qtyReturned <= 0) {
      throw const ValidationFailure(
        'Returned quantity must be greater than zero.',
      );
    }

    final sales = itemAllocations
        .where(
          (FefoBatchLedgerRecord r) =>
              r.billItemId == billItemId &&
              r.allocationType == 'sale' &&
              r.qtyDelta < 0,
        )
        .toList(growable: false)
      ..sort((a, b) => a.id.compareTo(b.id));

    if (sales.isEmpty) {
      return const <FefoReversalSlice>[];
    }

    final alreadyRestoredByBatch = <int, int>{};
    for (final row in itemAllocations) {
      if (row.billItemId == billItemId &&
          (row.allocationType == 'return_restore' ||
              row.allocationType == 'cancel_restore') &&
          row.qtyDelta > 0) {
        alreadyRestoredByBatch[row.batchId] =
            (alreadyRestoredByBatch[row.batchId] ?? 0) + row.qtyDelta;
      }
    }

    // Compute remaining unreturned qty per sale slice in chronological order.
    final returnableSlices =
        <({FefoBatchLedgerRecord sale, int remainingReturnable})>[];
    var totalReturnable = 0;

    for (final sale in sales) {
      final deducted = -sale.qtyDelta;
      final already = alreadyRestoredByBatch[sale.batchId] ?? 0;
      final consume = math.min(deducted, already);
      alreadyRestoredByBatch[sale.batchId] = already - consume;
      final rem = deducted - consume;
      if (rem > 0) {
        returnableSlices.add((sale: sale, remainingReturnable: rem));
        totalReturnable += rem;
      }
    }

    if (qtyReturned > totalReturnable) {
      throw ValidationFailure(
        'Cannot restore $qtyReturned units for bill item #$billItemId '
        '(only $totalReturnable allocated units remain unreturned).',
      );
    }

    // Restore in reverse deduction order (LIFO relative to FEFO deduction).
    var remainingToRestore = qtyReturned;
    final planned = <FefoReversalSlice>[];
    for (var i = returnableSlices.length - 1; i >= 0; i--) {
      if (remainingToRestore <= 0) break;
      final entry = returnableSlices[i];
      final restoreNow = math.min(remainingToRestore, entry.remainingReturnable);
      if (restoreNow <= 0) continue;

      planned.add(
        FefoReversalSlice(
          batchId: entry.sale.batchId,
          productId: entry.sale.productId,
          qtyToRestore: restoreNow,
          unitCostPaiseSnapshot: entry.sale.unitCostPaiseSnapshot,
          mrpPaiseSnapshot: entry.sale.mrpPaiseSnapshot,
          billItemId: billItemId,
        ),
      );
      remainingToRestore -= restoreNow;
    }

    return List<FefoReversalSlice>.unmodifiable(planned);
  }
}
