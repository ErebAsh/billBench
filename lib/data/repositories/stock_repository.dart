// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic inventory adjustments and audit logs.
final stockRepositoryProvider = Provider<StockRepository>((Ref ref) {
  return StockRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Manual inventory movement reasons permitted by `StockRepository` (`F13`).
enum StockAdjustmentReason {
  opening('opening'),
  purchase('purchase'),
  adjustment('adjustment');

  const StockAdjustmentReason(this.dbValue);

  final String dbValue;
}

/// Repository maintaining `products.stock_qty` in lockstep with `stock_movements`.
class StockRepository {
  StockRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  /// Atomically applies [qtyDelta] to `products.stock_qty` and inserts a
  /// matching `stock_movements` audit entry inside one SQLite transaction (`F13`).
  Future<ProductRow> adjustStock({
    required int productId,
    required int qtyDelta,
    required StockAdjustmentReason reason,
  }) async {
    if (qtyDelta == 0) {
      throw const ValidationFailure('Stock quantity change cannot be zero.');
    }
    if (reason == StockAdjustmentReason.purchase && qtyDelta < 0) {
      throw const ValidationFailure(
        'Purchase restock quantity must be greater than zero.',
      );
    }

    return db.transaction<ProductRow>(() async {
      final existing = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .getSingleOrNull();
      if (existing == null) {
        throw StorageFailure('Product #$productId was not found.');
      }

      final nextStock = existing.stockQty + qtyDelta;
      await (db.update(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .write(ProductsCompanion(stockQty: Value<int>(nextStock)));

      final adjustmentTs = clock.nowIsoTimestamp();
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: productId,
              qtyChange: qtyDelta,
              reason: reason.dbValue,
              createdAt: adjustmentTs,
            ),
          );

      await BatchRepository(db: db, clock: clock).syncStockDeltaInTx(
        productId: productId,
        qtyDelta: qtyDelta,
        mrpPaise: existing.pricePaise,
        costPaise: existing.costPaise ?? 0,
        allocationType: switch (reason) {
          StockAdjustmentReason.opening => BatchAllocationType.opening,
          StockAdjustmentReason.purchase => BatchAllocationType.purchase,
          StockAdjustmentReason.adjustment => BatchAllocationType.cycleAdjust,
        },
        note: 'Stock adjustment (${reason.dbValue})',
        createdAt: adjustmentTs,
      );

      await _eventLog.appendEvent(
        entityType: 'stock',
        entityId: productId,
        eventType: 'stock.adjusted',
        payload: <String, Object?>{
          'productId': productId,
          'qtyDelta': qtyDelta,
          'nextStock': nextStock,
          'reason': reason.dbValue,
        },
      );

      return (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .getSingle();
    });
  }

  /// Watches chronological (newest-first) stock movements for [productId].
  Stream<List<StockMovementRow>> watchMovementsForProduct(int productId) {
    final query = db.select(db.stockMovements)
      ..where(($StockMovementsTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($StockMovementsTable)>[
        ($StockMovementsTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch();
  }

  /// Computes `COALESCE(SUM(qty_change), 0)` from `stock_movements` for [productId].
  Future<int> getStockLedgerSum(int productId) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(qty_change), 0) AS ledger_sum '
          'FROM stock_movements WHERE product_id = ?;',
          variables: <Variable<Object>>[Variable.withInt(productId)],
          readsFrom: <TableInfo<Table, Object?>>{db.stockMovements},
        )
        .getSingle();
    return row.read<int>('ledger_sum');
  }

  /// Formats active low-stock items into a shareable plain-text list (`F14`).
  static String formatLowStockShareText(
    List<ProductRow> items, {
    String? shopName,
  }) {
    if (items.isEmpty) {
      return 'No low-stock items.';
    }

    final buffer = StringBuffer();
    final trimmedShop = shopName?.trim();
    if (trimmedShop != null && trimmedShop.isNotEmpty) {
      buffer.writeln('$trimmedShop — Low Stock List (${items.length})');
    } else {
      buffer.writeln('Low Stock List (${items.length})');
    }

    for (final item in items) {
      final unit = ProductUnit.fromDbValue(item.unit);
      final local = item.localName?.trim();
      final title = (local == null || local.isEmpty)
          ? item.name
          : '${item.name} ($local)';
      final currentStr = QuantityFormatter.format(item.stockQty, unit);
      final limitStr = QuantityFormatter.format(item.lowStockQty, unit);
      buffer.writeln('• $title: $currentStr (Limit: $limitStr)');
    }

    return buffer.toString().trimRight();
  }
}
