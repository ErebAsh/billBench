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
