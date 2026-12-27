// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:drift/drift.dart';

/// Wholesaler/supplier contacts for local stock-in & restock history (`Phase 69`).
@DataClassName('SupplierRow')
class Suppliers extends Table {
  @override
  String get tableName => 'suppliers';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get notes => text().nullable()();
}

/// Append-only stock-in purchase records tracking cost price and optional expiry (`Phase 69`).
@DataClassName('PurchaseEntryRow')
@TableIndex(name: 'idx_purchase_entries_product', columns: {#productId})
@TableIndex(name: 'idx_purchase_entries_supplier', columns: {#supplierId})
@TableIndex(name: 'idx_purchase_entries_expiry', columns: {#expiryDate})
class PurchaseEntries extends Table {
  @override
  String get tableName => 'purchase_entries';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get supplierId =>
      integer().named('supplier_id').nullable().references(Suppliers, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get qty => integer()();
  IntColumn get costPaise => integer().named('cost_paise')();
  TextColumn get expiryDate => text().named('expiry_date').nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (qty > 0)',
        'CHECK (cost_paise >= 0)',
      ];
}

/// Reason classification for supplier purchase returns and wastage write-offs (`Phase 119`).
enum WriteoffReasonCode {
  supplierReturn('supplier_return', 'Supplier Return', true),
  damaged('damaged', 'Damaged', false),
  expired('expired', 'Expired', false),
  shrinkage('shrinkage', 'Shrinkage', false),
  theftLoss('theft_loss', 'Missing / Loss', false);

  const WriteoffReasonCode(
    this.dbValue,
    this.displayLabel,
    this.isSupplierReturn,
  );

  final String dbValue;
  final String displayLabel;
  final bool isSupplierReturn;

  static WriteoffReasonCode fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return WriteoffReasonCode.damaged;
  }
}

/// Supplier returns and damaged/expired inventory write-off records with P&L
/// impact tracking (`Phase 119`).
@DataClassName('StockWriteoffRow')
@TableIndex(
  name: 'idx_stock_writeoffs_product',
  columns: {#productId, #createdAt},
)
@TableIndex(
  name: 'idx_stock_writeoffs_reason',
  columns: {#reasonCode},
)
class StockWriteoffs extends Table {
  @override
  String get tableName => 'stock_writeoffs';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get writeoffNo => text().named('writeoff_no').unique()();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get supplierId =>
      integer().named('supplier_id').nullable().references(Suppliers, #id)();
  IntColumn get purchaseEntryId => integer()
      .named('purchase_entry_id')
      .nullable()
      .references(PurchaseEntries, #id)();
  TextColumn get reasonCode => text().named('reason_code')();
  IntColumn get qty => integer()();
  IntColumn get unitCostPaise => integer().named('unit_cost_paise')();
  IntColumn get costImpactPaise => integer().named('cost_impact_paise')();
  IntColumn get recoveredPaise =>
      integer().named('recovered_paise').withDefault(const Constant<int>(0))();
  IntColumn get netLossPaise => integer().named('net_loss_paise')();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (reason_code IN ('supplier_return','damaged','expired','shrinkage','theft_loss'))",
        'CHECK (qty > 0)',
        'CHECK (unit_cost_paise >= 0)',
        'CHECK (cost_impact_paise >= 0)',
        'CHECK (recovered_paise >= 0)',
        'CHECK (net_loss_paise >= 0)',
      ];
}
