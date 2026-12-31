// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:drift/drift.dart';

/// Audit category for signed quantity movements in [BatchAllocations] (`Phase 158`).
enum BatchAllocationType {
  opening('opening', 'Opening Backfill'),
  purchase('purchase', 'Purchase Stock-In'),
  sale('sale', 'Sale Deduction'),
  cancelRestore('cancel_restore', 'Bill Cancel Restore'),
  returnRestore('return_restore', 'Sales Return Restore'),
  writeoff('writeoff', 'Write-Off / Shrinkage'),
  cycleAdjust('cycle_adjust', 'Cycle Count Adjustment');

  const BatchAllocationType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static BatchAllocationType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return BatchAllocationType.cycleAdjust;
  }
}

/// Lot-level MRP, cost, remaining base-unit quantity, and expiry tracking (`schema v19`, `Phase 158`).
///
/// Conservation invariant enforced across migrations and transactions:
/// `COALESCE(SUM(product_batches.qty_remaining), 0) == products.stock_qty`.
@DataClassName('ProductBatchRow')
@TableIndex(
  name: 'idx_product_batches_fefo',
  columns: {#productId, #expiryDate, #id},
)
@TableIndex(
  name: 'idx_product_batches_batch_no',
  columns: {#productId, #batchNo},
)
@TableIndex(
  name: 'idx_product_batches_purchase',
  columns: {#purchaseEntryId},
)
class ProductBatches extends Table {
  @override
  String get tableName => 'product_batches';

  static const String openingUnbatchedBatchNo = 'OPENING-UNBATCHED';
  static const String openingDeficitBatchNo = 'OPENING-DEFICIT';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant<int>(1))();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get batchNo => text().named('batch_no')();
  IntColumn get mrpPaise => integer().named('mrp_paise')();
  IntColumn get costPaise => integer().named('cost_paise')();
  IntColumn get qtyInitial => integer().named('qty_initial')();
  IntColumn get qtyRemaining => integer().named('qty_remaining')();
  TextColumn get expiryDate => text().named('expiry_date').nullable()();
  IntColumn get purchaseEntryId => integer()
      .named('purchase_entry_id')
      .nullable()
      .references(PurchaseEntries, #id)();
  BoolColumn get isOpeningBackfill => boolean()
      .named('is_opening_backfill')
      .withDefault(const Constant<bool>(false))();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (mrp_paise >= 0)',
        'CHECK (cost_paise >= 0)',
        "CHECK (qty_remaining >= 0 OR batch_no = 'OPENING-DEFICIT')",
      ];
}

/// Append-only lot allocation & restoration ledger for FEFO billing, returns,
/// write-offs, and cycle counts (`schema v19`, `Phase 158`).
@DataClassName('BatchAllocationRow')
@TableIndex(
  name: 'idx_batch_allocations_batch',
  columns: {#batchId, #createdAt},
)
@TableIndex(
  name: 'idx_batch_allocations_bill',
  columns: {#billId, #billItemId},
)
@TableIndex(
  name: 'idx_batch_allocations_product',
  columns: {#productId, #createdAt},
)
class BatchAllocations extends Table {
  @override
  String get tableName => 'batch_allocations';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get batchId =>
      integer().named('batch_id').references(ProductBatches, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get allocationType => text().named('allocation_type')();
  IntColumn get qtyDelta => integer().named('qty_delta')();
  IntColumn get unitCostPaiseSnapshot =>
      integer().named('unit_cost_paise_snapshot')();
  IntColumn get mrpPaiseSnapshot => integer().named('mrp_paise_snapshot')();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  IntColumn get billItemId =>
      integer().named('bill_item_id').nullable().references(BillItems, #id)();
  IntColumn get salesReturnId => integer()
      .named('sales_return_id')
      .nullable()
      .references(SalesReturns, #id)();
  IntColumn get writeoffId => integer()
      .named('writeoff_id')
      .nullable()
      .references(StockWriteoffs, #id)();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (allocation_type IN ('opening','purchase','sale','cancel_restore','return_restore','writeoff','cycle_adjust'))",
        'CHECK (qty_delta != 0)',
        'CHECK (unit_cost_paise_snapshot >= 0)',
        'CHECK (mrp_paise_snapshot >= 0)',
      ];
}
