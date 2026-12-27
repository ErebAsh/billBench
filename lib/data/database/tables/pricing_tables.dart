// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:drift/drift.dart';

/// Semantic classification of a persisted store price list (`Phase 115`).
enum PriceTierType {
  retail('retail', 'Retail'),
  wholesale('wholesale', 'Wholesale'),
  custom('custom', 'Custom');

  const PriceTierType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static PriceTierType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PriceTierType.retail;
  }
}

/// Store-level price list definitions (`Retail`, `Wholesale`, or custom bulk
/// tiers) persisted in SQLite (`Phase 115`).
@DataClassName('PriceListRow')
@TableIndex(name: 'idx_price_lists_active', columns: {#active, #tierType})
class PriceLists extends Table {
  @override
  String get tableName => 'price_lists';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get code => text().unique()();
  TextColumn get name => text()();
  TextColumn get tierType => text().named('tier_type')();
  BoolColumn get isDefault =>
      boolean().named('is_default').withDefault(const Constant<bool>(false))();
  BoolColumn get active =>
      boolean().withDefault(const Constant<bool>(true))();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (tier_type IN ('retail','wholesale','custom'))",
      ];
}

/// Quantity-break slab pricing rules scoped to a [PriceLists] entry and
/// [Products] item in whole base units (`piece`, `g`, or `ml`) and integer paise.
@DataClassName('PriceTierRuleRow')
@TableIndex(
  name: 'idx_price_tier_rules_lookup',
  columns: {#productId, #priceListId, #minQty},
)
class PriceTierRules extends Table {
  @override
  String get tableName => 'price_tier_rules';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get priceListId =>
      integer().named('price_list_id').references(PriceLists, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();

  /// Inclusive minimum quantity in base units (`piece`, `g`, or `ml`).
  IntColumn get minQty => integer().named('min_qty')();

  /// Effective rate per base unit (`piece`, `kg`, or `litre`) in integer paise.
  IntColumn get unitPricePaise => integer().named('unit_price_paise')();

  IntColumn get priority =>
      integer().withDefault(const Constant<int>(0))();
  TextColumn get validFrom => text().named('valid_from').nullable()();
  TextColumn get validTo => text().named('valid_to').nullable()();
  BoolColumn get active =>
      boolean().withDefault(const Constant<bool>(true))();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{priceListId, productId, minQty},
      ];

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (min_qty >= 1)',
        'CHECK (unit_price_paise >= 0)',
      ];
}

/// Links a customer account to their default wholesale or custom price list.
@DataClassName('CustomerPriceListRow')
@TableIndex(name: 'idx_customer_price_lists_list', columns: {#priceListId})
class CustomerPriceLists extends Table {
  @override
  String get tableName => 'customer_price_lists';

  IntColumn get customerId =>
      integer().named('customer_id').references(Customers, #id)();
  IntColumn get priceListId =>
      integer().named('price_list_id').references(PriceLists, #id)();
  TextColumn get assignedAt => text().named('assigned_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{customerId};
}
