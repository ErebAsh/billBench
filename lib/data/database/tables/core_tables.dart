// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Singleton shop configuration table (`id = 1` enforced via CHECK constraint).
@DataClassName('ShopRow')
class Shops extends Table {
  @override
  String get tableName => 'shop';

  IntColumn get id => integer()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get upiId => text().named('upi_id').nullable()();
  TextColumn get language => text().withDefault(const Constant('en'))();
  TextColumn get pinHash => text().named('pin_hash').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => const <String>['CHECK (id = 1)'];
}

/// Product catalog with integer-paise prices and base-unit stock quantities.
@DataClassName('ProductRow')
@TableIndex(name: 'idx_products_active_name', columns: {#active, #name})
class Products extends Table {
  @override
  String get tableName => 'products';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get localName => text().named('local_name').nullable()();
  TextColumn get unit => text()();
  IntColumn get pricePaise => integer().named('price_paise')();
  IntColumn get costPaise => integer().named('cost_paise').nullable()();
  TextColumn get barcode => text().nullable().unique()();
  IntColumn get stockQty =>
      integer().named('stock_qty').withDefault(const Constant(0))();
  IntColumn get lowStockQty =>
      integer().named('low_stock_qty').withDefault(const Constant(0))();
  TextColumn get imagePath => text().named('image_path').nullable()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (unit IN ('piece','kg','litre'))",
        'CHECK (price_paise >= 0)',
        'CHECK (cost_paise IS NULL OR cost_paise >= 0)',
      ];
}

/// Learned spoken nicknames mapped to catalog products (`U1`).
@DataClassName('ProductAliasRow')
class ProductAliases extends Table {
  @override
  String get tableName => 'product_aliases';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get alias => text()();
  TextColumn get language => text()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {productId, alias},
      ];
}

/// Individual weighed/measured pack labels (`SL<id>`) with snapshot pricing.
@DataClassName('LabelRow')
class Labels extends Table {
  @override
  String get tableName => 'labels';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get code => text().unique()();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get qty => integer()();
  IntColumn get pricePaise => integer().named('price_paise')();
  TextColumn get createdAt => text().named('created_at')();

  IntColumn get soldBillId =>
      integer().named('sold_bill_id').nullable().references(Bills, #id)();

  @override
  List<String> get customConstraints => const <String>['CHECK (qty > 0)'];
}

/// Shop credit (`khata`) customer accounts.
@DataClassName('CustomerRow')
class Customers extends Table {
  @override
  String get tableName => 'customers';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  IntColumn get creditLimitPaise =>
      integer().named('credit_limit_paise').nullable()();
  BoolColumn get isPinned =>
      boolean().named('is_pinned').withDefault(const Constant(false))();
}
