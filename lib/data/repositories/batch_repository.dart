// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/domain/inventory/fefo_allocator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for lot/MRP batch management (`Phase 158`).
final batchRepositoryProvider = Provider<BatchRepository>((Ref ref) {
  return BatchRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive list of batches for a single product in deterministic FEFO order.
final productBatchesProvider =
    StreamProvider.autoDispose.family<List<ProductBatchRow>, int>(
  (Ref ref, int productId) =>
      ref.watch(batchRepositoryProvider).watchBatchesForProduct(productId),
);

/// Reactive list of batches expiring within `[withinDays]` days from today.
final expiringBatchesProvider =
    StreamProvider.autoDispose.family<List<ExpiringBatchDetail>, int>(
  (Ref ref, int withinDays) =>
      ref.watch(batchRepositoryProvider).watchExpiringBatches(
            withinDays: withinDays,
          ),
);

/// Input payload for creating a tracked lot in `product_batches` (`Phase 158`).
class BatchCreateInput {
  const BatchCreateInput({
    required this.productId,
    required this.batchNo,
    required this.mrpPaise,
    required this.costPaise,
    required this.qty,
    this.expiryDate,
    this.purchaseEntryId,
    this.isOpeningBackfill = false,
    this.syncProductStock = true,
    this.allocationType = BatchAllocationType.opening,
    this.note,
  });

  final int productId;
  final String batchNo;
  final int mrpPaise;
  final int costPaise;
  final int qty;

  /// Optional ISO-8601 calendar date (`YYYY-MM-DD`).
  final String? expiryDate;
  final int? purchaseEntryId;
  final bool isOpeningBackfill;

  /// When `true`, increments `products.stock_qty` and appends `stock_movements`.
  final bool syncProductStock;
  final BatchAllocationType allocationType;
  final String? note;
}

/// Input payload for recording a signed adjustment or allocation against an existing batch.
class BatchAllocationInput {
  const BatchAllocationInput({
    required this.batchId,
    required this.qtyDelta,
    required this.allocationType,
    this.billId,
    this.billItemId,
    this.salesReturnId,
    this.writeoffId,
    this.note,
    this.syncProductStock = true,
  });

  final int batchId;
  final int qtyDelta;
  final BatchAllocationType allocationType;
  final int? billId;
  final int? billItemId;
  final int? salesReturnId;
  final int? writeoffId;
  final String? note;
  final bool syncProductStock;
}

/// Conservation check snapshot comparing `products.stock_qty` against `SUM(batch.qty_remaining)`.
class ProductBatchConservation {
  const ProductBatchConservation({
    required this.productId,
    required this.productName,
    required this.productStockQty,
    required this.batchRemainingSum,
    required this.batchCount,
  });

  final int productId;
  final String productName;
  final int productStockQty;
  final int batchRemainingSum;
  final int batchCount;

  int get varianceQty => batchRemainingSum - productStockQty;
  bool get isConserved => varianceQty == 0;
}

/// Whole-catalog conservation audit output (`Phase 158`).
class InventoryBatchConservationReport {
  const InventoryBatchConservationReport({
    required this.checkedProducts,
    required this.mismatches,
  });

  final int checkedProducts;
  final List<ProductBatchConservation> mismatches;

  bool get isConserved => mismatches.isEmpty;
}

/// Joined batch view paired with product identity and integer days until expiry.
class ExpiringBatchDetail {
  const ExpiringBatchDetail({
    required this.batch,
    required this.productName,
    required this.productUnit,
    required this.daysRemaining,
    this.localName,
    this.sellingPricePaise = 0,
    this.barcode,
  });

  final ProductBatchRow batch;
  final String productName;
  final String productUnit;
  final int daysRemaining;
  final String? localName;
  final int sellingPricePaise;
  final String? barcode;
}

/// Result returned after creating a batch and its opening allocation audit row.
class BatchCreateResult {
  const BatchCreateResult({
    required this.batch,
    required this.allocation,
  });

  final ProductBatchRow batch;
  final BatchAllocationRow allocation;
}

/// Atomic SQLite repository managing `product_batches` and `batch_allocations` (`schema v19`, `Phase 158`).
class BatchRepository {
  BatchRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  static String _normalizeBatchNo(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Batch/lot number cannot be empty.');
    }
    return trimmed;
  }

  /// Creates a new [ProductBatchRow] and initial [BatchAllocationRow] atomically.
  Future<BatchCreateResult> createBatch(BatchCreateInput input) {
    return db.transaction<BatchCreateResult>(
      () => createBatchInTx(input),
    );
  }

  /// Transaction-scoped batch creation helper reusable by other repositories.
  Future<BatchCreateResult> createBatchInTx(
    BatchCreateInput input, {
    String? timestampOverride,
  }) async {
    final cleanBatchNo = _normalizeBatchNo(input.batchNo);
    if (input.qty <= 0) {
      throw const ValidationFailure('Batch quantity must be greater than zero.');
    }
    if (input.mrpPaise < 0) {
      throw const ValidationFailure('Batch MRP cannot be negative.');
    }
    if (input.costPaise < 0) {
      throw const ValidationFailure('Batch cost cannot be negative.');
    }
    final normalizedExpiry = PurchaseRepository.normalizeExpiryDate(
      input.expiryDate,
    );

    final product = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(input.productId)))
        .getSingleOrNull();
    if (product == null) {
      throw StorageFailure('Product #${input.productId} was not found.');
    }

    final createdAt = timestampOverride ?? clock.nowIsoTimestamp();

    final batchId = await db.into(db.productBatches).insert(
          ProductBatchesCompanion.insert(
            productId: input.productId,
            batchNo: cleanBatchNo,
            mrpPaise: input.mrpPaise,
            costPaise: input.costPaise,
            qtyInitial: input.qty,
            qtyRemaining: input.qty,
            expiryDate: Value<String?>(normalizedExpiry),
            purchaseEntryId: Value<int?>(input.purchaseEntryId),
            isOpeningBackfill: Value<bool>(input.isOpeningBackfill),
            createdAt: createdAt,
          ),
        );

    final allocId = await db.into(db.batchAllocations).insert(
          BatchAllocationsCompanion.insert(
            batchId: batchId,
            productId: input.productId,
            allocationType: input.allocationType.dbValue,
            qtyDelta: input.qty,
            unitCostPaiseSnapshot: input.costPaise,
            mrpPaiseSnapshot: input.mrpPaise,
            note: Value<String?>(input.note),
            createdAt: createdAt,
          ),
        );

    if (input.syncProductStock) {
      await (db.update(db.products)
            ..where(($ProductsTable t) => t.id.equals(input.productId)))
          .write(
        ProductsCompanion(
          stockQty: Value<int>(product.stockQty + input.qty),
        ),
      );
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: input.productId,
              qtyChange: input.qty,
              reason: input.allocationType == BatchAllocationType.purchase
                  ? StockAdjustmentReason.purchase.dbValue
                  : StockAdjustmentReason.opening.dbValue,
              createdAt: createdAt,
            ),
          );
    }

    final batchRow = await (db.select(db.productBatches)
          ..where(($ProductBatchesTable t) => t.id.equals(batchId)))
        .getSingle();
    final allocRow = await (db.select(db.batchAllocations)
          ..where(($BatchAllocationsTable t) => t.id.equals(allocId)))
        .getSingle();

    return BatchCreateResult(batch: batchRow, allocation: allocRow);
  }

  /// Atomically applies a signed [BatchAllocationInput.qtyDelta] to a batch and
  /// appends an audit entry to `batch_allocations`.
  Future<BatchAllocationRow> recordBatchAllocation(
    BatchAllocationInput input,
  ) {
    return db.transaction<BatchAllocationRow>(
      () => recordBatchAllocationInTx(input),
    );
  }

  /// Transaction-scoped signed allocation helper.
  Future<BatchAllocationRow> recordBatchAllocationInTx(
    BatchAllocationInput input, {
    String? timestampOverride,
  }) async {
    if (input.qtyDelta == 0) {
      throw const ValidationFailure('Allocation quantity delta cannot be zero.');
    }

    final batch = await (db.select(db.productBatches)
          ..where(($ProductBatchesTable t) => t.id.equals(input.batchId)))
        .getSingleOrNull();
    if (batch == null) {
      throw StorageFailure('Batch #${input.batchId} was not found.');
    }

    final nextQty = batch.qtyRemaining + input.qtyDelta;
    if (nextQty < 0 &&
        batch.batchNo != ProductBatches.openingDeficitBatchNo) {
      throw ValidationFailure(
        'Insufficient quantity in batch "${batch.batchNo}" '
        '(available ${batch.qtyRemaining}, delta ${input.qtyDelta}).',
      );
    }

    final createdAt = timestampOverride ?? clock.nowIsoTimestamp();

    await (db.update(db.productBatches)
          ..where(($ProductBatchesTable t) => t.id.equals(batch.id)))
        .write(
      ProductBatchesCompanion(qtyRemaining: Value<int>(nextQty)),
    );

    final allocId = await db.into(db.batchAllocations).insert(
          BatchAllocationsCompanion.insert(
            batchId: batch.id,
            productId: batch.productId,
            allocationType: input.allocationType.dbValue,
            qtyDelta: input.qtyDelta,
            unitCostPaiseSnapshot: batch.costPaise,
            mrpPaiseSnapshot: batch.mrpPaise,
            billId: Value<int?>(input.billId),
            billItemId: Value<int?>(input.billItemId),
            salesReturnId: Value<int?>(input.salesReturnId),
            writeoffId: Value<int?>(input.writeoffId),
            note: Value<String?>(input.note),
            createdAt: createdAt,
          ),
        );

    if (input.syncProductStock) {
      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(batch.productId)))
          .getSingle();
      await (db.update(db.products)
            ..where(($ProductsTable t) => t.id.equals(batch.productId)))
          .write(
        ProductsCompanion(
          stockQty: Value<int>(product.stockQty + input.qtyDelta),
        ),
      );
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: batch.productId,
              qtyChange: input.qtyDelta,
              reason: _stockReasonForAllocation(input.allocationType),
              billId: Value<int?>(input.billId),
              createdAt: createdAt,
            ),
          );
    }

    return (db.select(db.batchAllocations)
          ..where(($BatchAllocationsTable t) => t.id.equals(allocId)))
        .getSingle();
  }

  /// Returns `true` when `schema v19` batch tables exist in this SQLite file.
  /// Allows repositories to remain backwards-compatible during pre-v19 migration hops.
  Future<bool> hasBatchTablesInTx() async {
    final rows = await db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'product_batches' LIMIT 1;",
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Synchronizes `product_batches` inside an existing purchase transaction
  /// without touching `products.stock_qty` (which the caller updates).
  Future<BatchCreateResult?> syncPurchaseBatchInTx({
    required int productId,
    required int purchaseEntryId,
    required int qty,
    required int costPaise,
    required int mrpPaise,
    String? batchNo,
    String? expiryDate,
    String? createdAt,
  }) async {
    if (!await hasBatchTablesInTx()) return null;
    final effectiveBatchNo =
        (batchNo == null || batchNo.trim().isEmpty)
            ? 'LOT-PE-$purchaseEntryId'
            : batchNo.trim();
    return createBatchInTx(
      BatchCreateInput(
        productId: productId,
        batchNo: effectiveBatchNo,
        mrpPaise: mrpPaise,
        costPaise: costPaise,
        qty: qty,
        expiryDate: expiryDate,
        purchaseEntryId: purchaseEntryId,
        syncProductStock: false,
        allocationType: BatchAllocationType.purchase,
        note: 'Purchase #$purchaseEntryId',
      ),
      timestampOverride: createdAt,
    );
  }

  /// Synchronizes `product_batches` inside an existing stock-adjustment or
  /// catalog-create/update transaction so `SUM(qty_remaining) == stock_qty`
  /// holds identically across all stock-in and adjustment flows.
  Future<void> syncStockDeltaInTx({
    required int productId,
    required int qtyDelta,
    required int mrpPaise,
    required int costPaise,
    required BatchAllocationType allocationType,
    String? batchNo,
    String? expiryDate,
    int? writeoffId,
    String? note,
    String? createdAt,
  }) async {
    if (qtyDelta == 0) return;
    if (!await hasBatchTablesInTx()) return;
    final ts = createdAt ?? clock.nowIsoTimestamp();

    if (qtyDelta > 0) {
      // Absorb any prior negative deficit batch first before adding fresh stock.
      var remainingToAdd = qtyDelta;
      final deficitBatch = await (db.select(db.productBatches)
            ..where(
              ($ProductBatchesTable t) =>
                  t.productId.equals(productId) &
                  t.batchNo.equals(ProductBatches.openingDeficitBatchNo) &
                  t.qtyRemaining.isSmallerThanValue(0),
            )
            ..limit(1))
          .getSingleOrNull();
      if (deficitBatch != null) {
        final recover = math.min(remainingToAdd, -deficitBatch.qtyRemaining);
        await recordBatchAllocationInTx(
          BatchAllocationInput(
            batchId: deficitBatch.id,
            qtyDelta: recover,
            allocationType: allocationType,
            writeoffId: writeoffId,
            note: note ?? 'Deficit recovery',
            syncProductStock: false,
          ),
          timestampOverride: ts,
        );
        remainingToAdd -= recover;
      }

      if (remainingToAdd > 0) {
        final effectiveBatchNo = (batchNo != null && batchNo.trim().isNotEmpty)
            ? batchNo.trim()
            : (allocationType == BatchAllocationType.opening
                ? ProductBatches.openingUnbatchedBatchNo
                : 'ADJ-${ts.replaceAll(RegExp(r'[^0-9]'), '').substring(0, math.min(14, ts.replaceAll(RegExp(r'[^0-9]'), '').length))}');
        await createBatchInTx(
          BatchCreateInput(
            productId: productId,
            batchNo: effectiveBatchNo,
            mrpPaise: mrpPaise,
            costPaise: costPaise,
            qty: remainingToAdd,
            expiryDate: expiryDate,
            syncProductStock: false,
            allocationType: allocationType,
            note: note,
          ),
          timestampOverride: ts,
        );
      }
      return;
    }

    // Negative adjustment: deduct deterministically across active lots in FEFO order.
    var remainingToDeduct = -qtyDelta;
    final activeLots = await listBatchesForProduct(productId, onlyActive: true);
    for (final lot in activeLots) {
      if (remainingToDeduct <= 0) break;
      final take = math.min(remainingToDeduct, lot.qtyRemaining);
      if (take <= 0) continue;
      await recordBatchAllocationInTx(
        BatchAllocationInput(
          batchId: lot.id,
          qtyDelta: -take,
          allocationType: allocationType,
          writeoffId: writeoffId,
          note: note,
          syncProductStock: false,
        ),
        timestampOverride: ts,
      );
      remainingToDeduct -= take;
    }

    if (remainingToDeduct > 0) {
      await _recordDeficitAllocationInTx(
        productId: productId,
        qtyDeducted: remainingToDeduct,
        mrpPaise: mrpPaise,
        costPaise: costPaise,
        allocationType: allocationType,
        writeoffId: writeoffId,
        note: note ?? 'Oversold deficit adjustment',
        createdAt: ts,
      );
    }
  }

  Future<void> _recordDeficitAllocationInTx({
    required int productId,
    required int qtyDeducted,
    required int mrpPaise,
    required int costPaise,
    required BatchAllocationType allocationType,
    int? billId,
    int? billItemId,
    int? writeoffId,
    String? note,
    required String createdAt,
  }) async {
    final existingDeficit = await (db.select(db.productBatches)
          ..where(
            ($ProductBatchesTable t) =>
                t.productId.equals(productId) &
                t.batchNo.equals(ProductBatches.openingDeficitBatchNo),
          )
          ..limit(1))
        .getSingleOrNull();
    if (existingDeficit != null) {
      await recordBatchAllocationInTx(
        BatchAllocationInput(
          batchId: existingDeficit.id,
          qtyDelta: -qtyDeducted,
          allocationType: allocationType,
          billId: billId,
          billItemId: billItemId,
          writeoffId: writeoffId,
          note: note,
          syncProductStock: false,
        ),
        timestampOverride: createdAt,
      );
      return;
    }

    final batchId = await db.into(db.productBatches).insert(
          ProductBatchesCompanion.insert(
            productId: productId,
            batchNo: ProductBatches.openingDeficitBatchNo,
            mrpPaise: mrpPaise,
            costPaise: costPaise,
            qtyInitial: -qtyDeducted,
            qtyRemaining: -qtyDeducted,
            isOpeningBackfill: const Value<bool>(false),
            createdAt: createdAt,
          ),
        );
    await db.into(db.batchAllocations).insert(
          BatchAllocationsCompanion.insert(
            batchId: batchId,
            productId: productId,
            allocationType: allocationType.dbValue,
            qtyDelta: -qtyDeducted,
            unitCostPaiseSnapshot: costPaise,
            mrpPaiseSnapshot: mrpPaise,
            billId: Value<int?>(billId),
            billItemId: Value<int?>(billItemId),
            writeoffId: Value<int?>(writeoffId),
            note: Value<String?>(note),
            createdAt: createdAt,
          ),
        );
  }

  /// Loads active positive lots for [productId] as pure [FefoBatchCandidate]s (`Phase 159`).
  Future<List<FefoBatchCandidate>> loadFefoCandidatesInTx(int productId) async {
    if (!await hasBatchTablesInTx()) return <FefoBatchCandidate>[];
    final lots = await listBatchesForProduct(productId, onlyActive: true);
    return lots
        .map(
          (ProductBatchRow b) => FefoBatchCandidate(
            batchId: b.id,
            productId: b.productId,
            batchNo: b.batchNo,
            mrpPaise: b.mrpPaise,
            costPaise: b.costPaise,
            qtyRemaining: b.qtyRemaining,
            expiryDate: b.expiryDate,
            createdAt: b.createdAt,
            isOpeningDeficit:
                b.batchNo == ProductBatches.openingDeficitBatchNo,
          ),
        )
        .toList(growable: true);
  }

  /// Persists a planned FEFO sale allocation (plus any oversell deficit) inside
  /// `BillRepository.saveBill` without modifying `products.stock_qty` (`Phase 159`).
  Future<void> applyFefoSalePlanInTx({
    required FefoAllocationPlan plan,
    required int billId,
    required int billItemId,
    required int fallbackMrpPaise,
    required int fallbackCostPaise,
    String? createdAt,
  }) async {
    if (!await hasBatchTablesInTx()) return;
    final ts = createdAt ?? clock.nowIsoTimestamp();
    for (final slice in plan.slices) {
      await recordBatchAllocationInTx(
        BatchAllocationInput(
          batchId: slice.batchId,
          qtyDelta: -slice.qtyAllocated,
          allocationType: BatchAllocationType.sale,
          billId: billId,
          billItemId: billItemId,
          note: slice.isOverride
              ? 'Checkout override lot ${slice.batchNo}'
              : 'FEFO lot ${slice.batchNo}',
          syncProductStock: false,
        ),
        timestampOverride: ts,
      );
    }

    if (plan.unallocatedDeficitQty > 0) {
      await _recordDeficitAllocationInTx(
        productId: plan.productId,
        qtyDeducted: plan.unallocatedDeficitQty,
        mrpPaise: fallbackMrpPaise,
        costPaise: fallbackCostPaise,
        allocationType: BatchAllocationType.sale,
        billId: billId,
        billItemId: billItemId,
        note: 'Checkout oversold deficit',
        createdAt: ts,
      );
    }
  }

  /// Reverses exact `batch_allocations` for a cancelled bill, falling back to
  /// `syncStockDeltaInTx` for legacy pre-v19 bills without sale allocation rows (`Phase 159`).
  Future<void> reverseBillAllocationsInTx({
    required int billId,
    required List<BillItemRow> billItems,
    String? createdAt,
  }) async {
    if (!await hasBatchTablesInTx()) return;
    final ts = createdAt ?? clock.nowIsoTimestamp();
    final rows = await (db.select(db.batchAllocations)
          ..where(($BatchAllocationsTable t) => t.billId.equals(billId))
          ..orderBy(<OrderingTerm Function($BatchAllocationsTable)>[
            ($BatchAllocationsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final ledger = rows
        .map(
          (BatchAllocationRow r) => FefoBatchLedgerRecord(
            id: r.id,
            batchId: r.batchId,
            productId: r.productId,
            allocationType: r.allocationType,
            qtyDelta: r.qtyDelta,
            unitCostPaiseSnapshot: r.unitCostPaiseSnapshot,
            mrpPaiseSnapshot: r.mrpPaiseSnapshot,
            billId: r.billId,
            billItemId: r.billItemId,
          ),
        )
        .toList(growable: false);

    final reversals = FefoAllocator.planCancelReversal(billAllocations: ledger);
    final handledItemIds = <int>{};
    for (final rev in reversals) {
      if (rev.billItemId != null) {
        handledItemIds.add(rev.billItemId!);
      }
      await recordBatchAllocationInTx(
        BatchAllocationInput(
          batchId: rev.batchId,
          qtyDelta: rev.qtyToRestore,
          allocationType: BatchAllocationType.cancelRestore,
          billId: billId,
          billItemId: rev.billItemId,
          note: 'Bill #$billId cancel restore',
          syncProductStock: false,
        ),
        timestampOverride: ts,
      );
    }

    // Legacy pre-v19 bill fallback: items that have zero `'sale'` rows in `batch_allocations`.
    final saleItemIds = ledger
        .where((r) => r.allocationType == 'sale' && r.billItemId != null)
        .map((r) => r.billItemId!)
        .toSet();
    for (final item in billItems) {
      if (saleItemIds.contains(item.id) || handledItemIds.contains(item.id)) {
        continue;
      }
      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(item.productId)))
          .getSingleOrNull();
      await syncStockDeltaInTx(
        productId: item.productId,
        qtyDelta: item.qty,
        mrpPaise: product?.pricePaise ?? item.unitPricePaise,
        costPaise: product?.costPaise ?? 0,
        allocationType: BatchAllocationType.cancelRestore,
        note: 'Legacy pre-v19 bill #$billId cancel restore',
        createdAt: ts,
      );
    }
  }

  /// Reverses exact `batch_allocations` for a returned [billItemId], falling back
  /// to `syncStockDeltaInTx` for legacy pre-v19 bills (`Phase 159`).
  Future<void> reverseReturnLineAllocationsInTx({
    required int billId,
    required int billItemId,
    required int productId,
    required int qtyReturned,
    required int salesReturnId,
    required int fallbackMrpPaise,
    required int fallbackCostPaise,
    String? createdAt,
  }) async {
    if (!await hasBatchTablesInTx()) return;
    final ts = createdAt ?? clock.nowIsoTimestamp();
    final rows = await (db.select(db.batchAllocations)
          ..where(
            ($BatchAllocationsTable t) => t.billItemId.equals(billItemId),
          )
          ..orderBy(<OrderingTerm Function($BatchAllocationsTable)>[
            ($BatchAllocationsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final ledger = rows
        .map(
          (BatchAllocationRow r) => FefoBatchLedgerRecord(
            id: r.id,
            batchId: r.batchId,
            productId: r.productId,
            allocationType: r.allocationType,
            qtyDelta: r.qtyDelta,
            unitCostPaiseSnapshot: r.unitCostPaiseSnapshot,
            mrpPaiseSnapshot: r.mrpPaiseSnapshot,
            billId: r.billId,
            billItemId: r.billItemId,
          ),
        )
        .toList(growable: false);

    final hasTrackedSales =
        ledger.any((r) => r.allocationType == 'sale' && r.qtyDelta < 0);

    if (!hasTrackedSales) {
      await syncStockDeltaInTx(
        productId: productId,
        qtyDelta: qtyReturned,
        mrpPaise: fallbackMrpPaise,
        costPaise: fallbackCostPaise,
        allocationType: BatchAllocationType.returnRestore,
        note: 'Legacy pre-v19 sales return #$salesReturnId restore',
        createdAt: ts,
      );
      return;
    }

    final reversals = FefoAllocator.planReturnReversal(
      billItemId: billItemId,
      qtyReturned: qtyReturned,
      itemAllocations: ledger,
    );
    for (final rev in reversals) {
      await recordBatchAllocationInTx(
        BatchAllocationInput(
          batchId: rev.batchId,
          qtyDelta: rev.qtyToRestore,
          allocationType: BatchAllocationType.returnRestore,
          billId: billId,
          billItemId: billItemId,
          salesReturnId: salesReturnId,
          note: 'Sales return #$salesReturnId restore',
          syncProductStock: false,
        ),
        timestampOverride: ts,
      );
    }
  }

  static String _stockReasonForAllocation(BatchAllocationType type) {
    return switch (type) {
      BatchAllocationType.opening => 'opening',
      BatchAllocationType.purchase => 'purchase',
      BatchAllocationType.sale => 'sale',
      BatchAllocationType.cancelRestore => 'cancel',
      BatchAllocationType.returnRestore => 'adjustment',
      BatchAllocationType.writeoff => 'adjustment',
      BatchAllocationType.cycleAdjust => 'adjustment',
    };
  }

  /// Lists batches for [productId] ordered deterministically for FEFO allocation
  /// (earliest non-null `expiry_date` first, unexpiring batches last, tie-broken by `id`).
  Future<List<ProductBatchRow>> listBatchesForProduct(
    int productId, {
    bool onlyActive = false,
  }) async {
    final rows = await _buildProductBatchesQuery(
      productId,
      onlyActive: onlyActive,
    ).get();
    return rows.map(_mapBatchRow).toList(growable: false);
  }

  /// Watches batches for [productId] in deterministic FEFO order.
  Stream<List<ProductBatchRow>> watchBatchesForProduct(
    int productId, {
    bool onlyActive = false,
  }) {
    return _buildProductBatchesQuery(
      productId,
      onlyActive: onlyActive,
    ).watch().map((List<QueryRow> rows) => rows.map(_mapBatchRow).toList());
  }

  Selectable<QueryRow> _buildProductBatchesQuery(
    int productId, {
    required bool onlyActive,
  }) {
    final activeClause = onlyActive ? ' AND qty_remaining > 0' : '';
    return db.customSelect(
      'SELECT id, branch_id, product_id, batch_no, mrp_paise, cost_paise, '
      'qty_initial, qty_remaining, expiry_date, purchase_entry_id, '
      'is_opening_backfill, created_at '
      'FROM product_batches '
      'WHERE product_id = ?$activeClause '
      'ORDER BY CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END ASC, '
      'expiry_date ASC, id ASC;',
      variables: <Variable<Object>>[Variable.withInt(productId)],
      readsFrom: <TableInfo<Table, Object?>>{db.productBatches},
    );
  }

  ProductBatchRow _mapBatchRow(QueryRow row) {
    return ProductBatchRow(
      id: row.read<int>('id'),
      branchId: row.readNullable<int>('branch_id') ?? 1,
      productId: row.read<int>('product_id'),
      batchNo: row.read<String>('batch_no'),
      mrpPaise: row.read<int>('mrp_paise'),
      costPaise: row.read<int>('cost_paise'),
      qtyInitial: row.read<int>('qty_initial'),
      qtyRemaining: row.read<int>('qty_remaining'),
      expiryDate: row.readNullable<String>('expiry_date'),
      purchaseEntryId: row.readNullable<int>('purchase_entry_id'),
      isOpeningBackfill: row.read<bool>('is_opening_backfill'),
      createdAt: row.read<String>('created_at'),
    );
  }

  /// Lists active batches expiring on or before `asOfDate + withinDays`.
  Future<List<ExpiringBatchDetail>> listExpiringBatches({
    String? asOfDate,
    int withinDays = 30,
  }) async {
    final rows = await _buildExpiringQuery(
      asOfDate: asOfDate,
      withinDays: withinDays,
    ).get();
    final refDate = _parseIsoDate(
      asOfDate ?? AppDates.formatBusinessDate(clock.now()),
    );
    return rows
        .map((QueryRow row) => _mapExpiringRow(row, refDate))
        .toList(growable: false);
  }

  /// Watches active batches expiring within [withinDays] days from today.
  Stream<List<ExpiringBatchDetail>> watchExpiringBatches({
    String? asOfDate,
    int withinDays = 30,
  }) {
    final refDate = _parseIsoDate(
      asOfDate ?? AppDates.formatBusinessDate(clock.now()),
    );
    return _buildExpiringQuery(
      asOfDate: asOfDate,
      withinDays: withinDays,
    ).watch().map(
          (List<QueryRow> rows) => rows
              .map((QueryRow row) => _mapExpiringRow(row, refDate))
              .toList(),
        );
  }

  Selectable<QueryRow> _buildExpiringQuery({
    String? asOfDate,
    required int withinDays,
  }) {
    if (withinDays < 0) {
      throw const ValidationFailure('Expiry window days cannot be negative.');
    }
    final refDate = _parseIsoDate(
      asOfDate ?? AppDates.formatBusinessDate(clock.now()),
    );
    final cutoffDate = AppDates.formatBusinessDate(
      refDate.add(Duration(days: withinDays)),
    );
    return db.customSelect(
      'SELECT pb.id, pb.product_id, pb.batch_no, pb.mrp_paise, pb.cost_paise, '
      'pb.qty_initial, pb.qty_remaining, pb.expiry_date, pb.purchase_entry_id, '
      'pb.is_opening_backfill, pb.created_at, '
      'p.name AS product_name, p.local_name AS product_local_name, '
      'p.unit AS product_unit, p.price_paise AS product_price_paise, '
      'p.barcode AS product_barcode '
      'FROM product_batches pb '
      'INNER JOIN products p ON p.id = pb.product_id '
      'WHERE pb.qty_remaining > 0 '
      'AND pb.expiry_date IS NOT NULL '
      'AND pb.expiry_date <= ? '
      'ORDER BY pb.expiry_date ASC, pb.id ASC;',
      variables: <Variable<Object>>[Variable.withString(cutoffDate)],
      readsFrom: <TableInfo<Table, Object?>>{db.productBatches, db.products},
    );
  }

  ExpiringBatchDetail _mapExpiringRow(QueryRow row, DateTime refDate) {
    final batch = _mapBatchRow(row);
    final expDate = _parseIsoDate(batch.expiryDate!);
    final daysRemaining = expDate.difference(refDate).inDays;
    return ExpiringBatchDetail(
      batch: batch,
      productName: row.read<String>('product_name'),
      productUnit: row.read<String>('product_unit'),
      daysRemaining: daysRemaining,
      localName: row.readNullable<String>('product_local_name'),
      sellingPricePaise: row.read<int>('product_price_paise'),
      barcode: row.readNullable<String>('product_barcode'),
    );
  }

  static DateTime _parseIsoDate(String iso) {
    final parts = iso.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  /// Lists allocation audit entries for [batchId] in chronological order.
  Future<List<BatchAllocationRow>> listAllocationsForBatch(int batchId) {
    final query = db.select(db.batchAllocations)
      ..where(($BatchAllocationsTable t) => t.batchId.equals(batchId))
      ..orderBy(<OrderingTerm Function($BatchAllocationsTable)>[
        ($BatchAllocationsTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.get();
  }

  /// Lists all allocation audit entries for [productId] in chronological order.
  Future<List<BatchAllocationRow>> listAllocationsForProduct(int productId) {
    final query = db.select(db.batchAllocations)
      ..where(($BatchAllocationsTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($BatchAllocationsTable)>[
        ($BatchAllocationsTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.get();
  }

  /// Verifies `SUM(product_batches.qty_remaining) == products.stock_qty` for one SKU.
  Future<ProductBatchConservation> verifyProductConservation(
    int productId,
  ) async {
    final row = await db
        .customSelect(
          'SELECT p.id, p.name, p.stock_qty, '
          'CAST(COALESCE(SUM(pb.qty_remaining), 0) AS INTEGER) AS batch_sum, '
          'CAST(COUNT(pb.id) AS INTEGER) AS batch_count '
          'FROM products p '
          'LEFT JOIN product_batches pb ON pb.product_id = p.id '
          'WHERE p.id = ? '
          'GROUP BY p.id, p.name, p.stock_qty;',
          variables: <Variable<Object>>[Variable.withInt(productId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw StorageFailure('Product #$productId was not found.');
    }
    return ProductBatchConservation(
      productId: row.read<int>('id'),
      productName: row.read<String>('name'),
      productStockQty: row.read<int>('stock_qty'),
      batchRemainingSum: row.read<int>('batch_sum'),
      batchCount: row.read<int>('batch_count'),
    );
  }

  /// Verifies `SUM(product_batches.qty_remaining) == products.stock_qty` across
  /// every product in the catalog.
  Future<InventoryBatchConservationReport> verifyAllInventoryConservation() async {
    final rows = await db
        .customSelect(
          'SELECT p.id, p.name, p.stock_qty, '
          'CAST(COALESCE(SUM(pb.qty_remaining), 0) AS INTEGER) AS batch_sum, '
          'CAST(COUNT(pb.id) AS INTEGER) AS batch_count '
          'FROM products p '
          'LEFT JOIN product_batches pb ON pb.product_id = p.id '
          'GROUP BY p.id, p.name, p.stock_qty '
          'ORDER BY p.id ASC;',
        )
        .get();

    final mismatches = <ProductBatchConservation>[];
    for (final row in rows) {
      final check = ProductBatchConservation(
        productId: row.read<int>('id'),
        productName: row.read<String>('name'),
        productStockQty: row.read<int>('stock_qty'),
        batchRemainingSum: row.read<int>('batch_sum'),
        batchCount: row.read<int>('batch_count'),
      );
      if (!check.isConserved) {
        mismatches.add(check);
      }
    }

    return InventoryBatchConservationReport(
      checkedProducts: rows.length,
      mismatches: List<ProductBatchConservation>.unmodifiable(mismatches),
    );
  }
}
