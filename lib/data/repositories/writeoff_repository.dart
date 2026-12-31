// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for purchase returns and damaged/expired stock write-offs (`Phase 119`).
final writeoffRepositoryProvider = Provider<WriteoffRepository>((Ref ref) {
  return WriteoffRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive feed of recent purchase returns & stock write-offs joined with names.
final recentWriteoffsProvider = StreamProvider<List<StockWriteoffDetail>>(
  (Ref ref) => ref.watch(writeoffRepositoryProvider).watchRecentWriteoffs(),
);

/// Reactive P&L loss summary across all recorded write-offs and supplier returns.
final writeoffPnlSummaryProvider = StreamProvider<WriteoffPnlSummary>(
  (Ref ref) => ref.watch(writeoffRepositoryProvider).watchPnlSummary(),
);

/// Input payload for recording a supplier return or inventory write-off (`Phase 119`).
class StockWriteoffInput {
  const StockWriteoffInput({
    required this.productId,
    required this.reasonCode,
    required this.qty,
    required this.unitCostPaise,
    this.supplierId,
    this.purchaseEntryId,
    this.recoveredPaise = 0,
    this.notes,
    this.allowNegativeStock = false,
  });

  final int productId;
  final WriteoffReasonCode reasonCode;
  final int qty;
  final int unitCostPaise;
  final int? supplierId;
  final int? purchaseEntryId;
  final int recoveredPaise;
  final String? notes;
  final bool allowNegativeStock;
}

/// Atomic persistence output pairing the saved write-off, product, and movement rows.
class StockWriteoffRecordResult {
  const StockWriteoffRecordResult({
    required this.writeoff,
    required this.updatedProduct,
    required this.stockMovement,
    this.supplier,
  });

  final StockWriteoffRow writeoff;
  final ProductRow updatedProduct;
  final StockMovementRow stockMovement;
  final SupplierRow? supplier;
}

/// Hydrated write-off row paired with product & optional supplier metadata.
class StockWriteoffDetail {
  const StockWriteoffDetail({
    required this.entry,
    required this.productName,
    required this.productUnit,
    this.supplierName,
  });

  final StockWriteoffRow entry;
  final String productName;
  final ProductUnit productUnit;
  final String? supplierName;

  WriteoffReasonCode get reason =>
      WriteoffReasonCode.fromDbValue(entry.reasonCode);
}

/// Aggregated integer-paise P&L impact grouped by reason code.
class WriteoffPnlSummary {
  const WriteoffPnlSummary({
    required this.totalCount,
    required this.totalCostImpactPaise,
    required this.totalRecoveredPaise,
    required this.totalNetLossPaise,
    required this.netLossByReason,
  });

  final int totalCount;
  final int totalCostImpactPaise;
  final int totalRecoveredPaise;
  final int totalNetLossPaise;
  final Map<WriteoffReasonCode, int> netLossByReason;
}

/// Pure integer-paise cost-impact & P&L calculator for stock write-offs (`Phase 119`).
abstract final class WriteoffPnlCalculator {
  /// Computes exact integer-paise cost impact, validated supplier recovery,
  /// and net P&L loss (`costImpactPaise - recoveredPaise`).
  static ({int costImpactPaise, int recoveredPaise, int netLossPaise})
      computeImpact({
    required int unitCostPaise,
    required int qty,
    required ProductUnit unit,
    required WriteoffReasonCode reasonCode,
    int recoveredPaise = 0,
  }) {
    if (qty <= 0) {
      throw const ValidationFailure(
        'Write-off quantity must be greater than zero.',
      );
    }
    if (unitCostPaise < 0) {
      throw const ValidationFailure('Unit cost cannot be negative.');
    }
    if (recoveredPaise < 0) {
      throw const ValidationFailure('Recovered amount cannot be negative.');
    }
    if (!reasonCode.isSupplierReturn && recoveredPaise > 0) {
      throw const ValidationFailure(
        'Supplier recovery is only allowed for Supplier Return entries.',
      );
    }

    final costImpact = lineTotalPaise(unitCostPaise, qty, unit);
    if (recoveredPaise > costImpact) {
      throw ValidationFailure(
        'Recovered amount ($recoveredPaise) cannot exceed cost impact ($costImpact).',
      );
    }

    return (
      costImpactPaise: costImpact,
      recoveredPaise: recoveredPaise,
      netLossPaise: costImpact - recoveredPaise,
    );
  }

  /// Summarizes P&L cost impact, supplier recoveries, and net write-off losses.
  static WriteoffPnlSummary summarize(Iterable<StockWriteoffRow> rows) {
    var count = 0;
    var costTotal = 0;
    var recoveredTotal = 0;
    var lossTotal = 0;
    final byReason = <WriteoffReasonCode, int>{};

    for (final row in rows) {
      count += 1;
      costTotal += row.costImpactPaise;
      recoveredTotal += row.recoveredPaise;
      lossTotal += row.netLossPaise;
      final reason = WriteoffReasonCode.fromDbValue(row.reasonCode);
      byReason[reason] = (byReason[reason] ?? 0) + row.netLossPaise;
    }

    return WriteoffPnlSummary(
      totalCount: count,
      totalCostImpactPaise: costTotal,
      totalRecoveredPaise: recoveredTotal,
      totalNetLossPaise: lossTotal,
      netLossByReason: Map<WriteoffReasonCode, int>.unmodifiable(byReason),
    );
  }
}

/// Atomic SQLite repository maintaining `stock_writeoffs`, `products.stock_qty`,
/// `stock_movements`, and `event_log` in strict lockstep (`Phase 119`).
class WriteoffRepository {
  WriteoffRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  static String formatWriteoffNo(
    int id, {
    required WriteoffReasonCode reasonCode,
  }) =>
      '${reasonCode.isSupplierReturn ? 'PR' : 'WO'}-${1000 + id}';

  /// Atomically writes a [StockWriteoffInput] record, decrements
  /// `products.stock_qty`, inserts a negative `stock_movements` entry
  /// (`reason: 'adjustment'`), and appends `event_log` inside one transaction.
  Future<StockWriteoffRecordResult> recordWriteoff(
    StockWriteoffInput input, {
    @visibleForTesting Future<void> Function(int writeoffId)? onBeforeCommit,
  }) async {
    final cleanNotes = input.notes?.trim();
    final createdAt = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;

    return db.transaction<StockWriteoffRecordResult>(() async {
      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(input.productId)))
          .getSingleOrNull();
      if (product == null) {
        throw StorageFailure('Product #${input.productId} was not found.');
      }

      if (!input.allowNegativeStock && input.qty > product.stockQty) {
        throw ValidationFailure(
          'Cannot write off ${input.qty} of ${product.name}: '
          'only ${product.stockQty} in stock.',
        );
      }

      SupplierRow? supplier;
      if (input.supplierId != null) {
        supplier = await (db.select(db.suppliers)
              ..where(($SuppliersTable t) => t.id.equals(input.supplierId!)))
            .getSingleOrNull();
        if (supplier == null) {
          throw StorageFailure('Supplier #${input.supplierId} was not found.');
        }
      }

      if (input.purchaseEntryId != null) {
        final purchase = await (db.select(db.purchaseEntries)
              ..where(
                ($PurchaseEntriesTable t) => t.id.equals(input.purchaseEntryId!),
              ))
            .getSingleOrNull();
        if (purchase == null) {
          throw StorageFailure(
            'Purchase entry #${input.purchaseEntryId} was not found.',
          );
        }
        if (purchase.productId != product.id) {
          throw const ValidationFailure(
            'Linked purchase entry belongs to a different product.',
          );
        }
        final priorLinked = await (db.select(db.stockWriteoffs)
              ..where(
                ($StockWriteoffsTable t) =>
                    t.purchaseEntryId.equals(purchase.id),
              ))
            .get();
        final priorQty = priorLinked.fold<int>(
          0,
          (int sum, StockWriteoffRow r) => sum + r.qty,
        );
        if (priorQty + input.qty > purchase.qty) {
          throw ValidationFailure(
            'Return qty (${priorQty + input.qty}) exceeds purchased batch qty (${purchase.qty}).',
          );
        }
      }

      final unit = ProductUnit.fromDbValue(product.unit);
      final impact = WriteoffPnlCalculator.computeImpact(
        unitCostPaise: input.unitCostPaise,
        qty: input.qty,
        unit: unit,
        reasonCode: input.reasonCode,
        recoveredPaise: input.recoveredPaise,
      );

      final tempNo = '__wo_pending_$nonce';
      final writeoffId = await db.into(db.stockWriteoffs).insert(
            StockWriteoffsCompanion.insert(
              writeoffNo: tempNo,
              productId: product.id,
              supplierId: Value<int?>(input.supplierId),
              purchaseEntryId: Value<int?>(input.purchaseEntryId),
              reasonCode: input.reasonCode.dbValue,
              qty: input.qty,
              unitCostPaise: input.unitCostPaise,
              costImpactPaise: impact.costImpactPaise,
              recoveredPaise: Value<int>(impact.recoveredPaise),
              netLossPaise: impact.netLossPaise,
              notes: Value<String?>(
                (cleanNotes == null || cleanNotes.isEmpty) ? null : cleanNotes,
              ),
              createdAt: createdAt,
            ),
          );

      final writeoffNo = formatWriteoffNo(
        writeoffId,
        reasonCode: input.reasonCode,
      );
      await (db.update(db.stockWriteoffs)
            ..where(($StockWriteoffsTable t) => t.id.equals(writeoffId)))
          .write(StockWriteoffsCompanion(writeoffNo: Value<String>(writeoffNo)));

      final nextStock = product.stockQty - input.qty;
      await (db.update(db.products)
            ..where(($ProductsTable t) => t.id.equals(product.id)))
          .write(ProductsCompanion(stockQty: Value<int>(nextStock)));

      final movementId = await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: product.id,
              qtyChange: -input.qty,
              reason: 'adjustment',
              createdAt: createdAt,
            ),
          );

      final batchRepo = BatchRepository(db: db, clock: clock);
      if (await batchRepo.hasBatchTablesInTx()) {
        var remainingToDeduct = input.qty;
        if (input.purchaseEntryId != null) {
          final linkedBatch = await (db.select(db.productBatches)
                ..where(
                  ($ProductBatchesTable t) =>
                      t.productId.equals(product.id) &
                      t.purchaseEntryId.equals(input.purchaseEntryId!) &
                      t.qtyRemaining.isBiggerThanValue(0),
                )
                ..orderBy(<OrderingTerm Function($ProductBatchesTable)>[
                  ($ProductBatchesTable t) => OrderingTerm.asc(t.id),
                ])
                ..limit(1))
              .getSingleOrNull();
          if (linkedBatch != null && remainingToDeduct > 0) {
            final take = math.min(remainingToDeduct, linkedBatch.qtyRemaining);
            if (take > 0) {
              await batchRepo.recordBatchAllocationInTx(
                BatchAllocationInput(
                  batchId: linkedBatch.id,
                  qtyDelta: -take,
                  allocationType: BatchAllocationType.writeoff,
                  writeoffId: writeoffId,
                  note: 'Write-off $writeoffNo (${input.reasonCode.dbValue})',
                  syncProductStock: false,
                ),
                timestampOverride: createdAt,
              );
              remainingToDeduct -= take;
            }
          }
        }
        if (remainingToDeduct > 0) {
          await batchRepo.syncStockDeltaInTx(
            productId: product.id,
            qtyDelta: -remainingToDeduct,
            mrpPaise: product.pricePaise,
            costPaise: input.unitCostPaise,
            allocationType: BatchAllocationType.writeoff,
            writeoffId: writeoffId,
            note: 'Write-off $writeoffNo (${input.reasonCode.dbValue})',
            createdAt: createdAt,
          );
        }
      }

      await _eventLog.appendEvent(
        entityType: 'stock_writeoff',
        entityId: writeoffId,
        eventType: 'stock.written_off',
        payload: <String, Object?>{
          'writeoffId': writeoffId,
          'writeoffNo': writeoffNo,
          'productId': product.id,
          if (input.supplierId != null) 'supplierId': input.supplierId,
          'reasonCode': input.reasonCode.dbValue,
          'qty': input.qty,
          'costImpactPaise': impact.costImpactPaise,
          'recoveredPaise': impact.recoveredPaise,
          'netLossPaise': impact.netLossPaise,
        },
      );

      if (onBeforeCommit != null) {
        await onBeforeCommit(writeoffId);
      }

      final writeoffRow = await (db.select(db.stockWriteoffs)
            ..where(($StockWriteoffsTable t) => t.id.equals(writeoffId)))
          .getSingle();
      final updatedProduct = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(product.id)))
          .getSingle();
      final movementRow = await (db.select(db.stockMovements)
            ..where(($StockMovementsTable t) => t.id.equals(movementId)))
          .getSingle();

      return StockWriteoffRecordResult(
        writeoff: writeoffRow,
        updatedProduct: updatedProduct,
        stockMovement: movementRow,
        supplier: supplier,
      );
    });
  }

  Future<List<StockWriteoffDetail>> listRecentWriteoffs({int limit = 50}) async {
    final rows = await (db.select(db.stockWriteoffs)
          ..orderBy(<OrderingTerm Function($StockWriteoffsTable)>[
            ($StockWriteoffsTable t) => OrderingTerm.desc(t.id),
          ])
          ..limit(limit))
        .get();
    if (rows.isEmpty) return const <StockWriteoffDetail>[];

    final products = await db.select(db.products).get();
    final productsById = <int, ProductRow>{
      for (final p in products) p.id: p,
    };
    final suppliers = await db.select(db.suppliers).get();
    final suppliersById = <int, SupplierRow>{
      for (final s in suppliers) s.id: s,
    };

    return <StockWriteoffDetail>[
      for (final r in rows)
        () {
          final prod = productsById[r.productId];
          final sup = r.supplierId == null ? null : suppliersById[r.supplierId!];
          return StockWriteoffDetail(
            entry: r,
            productName: prod?.name ?? 'Product #${r.productId}',
            productUnit: prod == null
                ? ProductUnit.piece
                : ProductUnit.fromDbValue(prod.unit),
            supplierName: sup?.name,
          );
        }(),
    ];
  }

  Stream<List<StockWriteoffDetail>> watchRecentWriteoffs({int limit = 50}) {
    return (db.select(db.stockWriteoffs)).watch().asyncMap(
          (_) => listRecentWriteoffs(limit: limit),
        );
  }

  Future<WriteoffPnlSummary> loadPnlSummary() async {
    final rows = await db.select(db.stockWriteoffs).get();
    return WriteoffPnlCalculator.summarize(rows);
  }

  Stream<WriteoffPnlSummary> watchPnlSummary() {
    return (db.select(db.stockWriteoffs)).watch().asyncMap(
          (_) => loadPnlSummary(),
        );
  }
}
