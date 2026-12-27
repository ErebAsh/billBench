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

/// Supported promotional scheme mechanics (`Phase 116`).
enum PromoSchemeType {
  bogo('bogo', 'BOGO / Buy-Get'),
  combo('combo', 'Combo Pack'),
  festivalPercent('festival_percent', 'Festival % Off'),
  festivalFlat('festival_flat', 'Festival Flat Off');

  const PromoSchemeType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static PromoSchemeType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PromoSchemeType.bogo;
  }
}

/// Component role inside a [PromoSchemeComponents] definition (`Phase 116`).
enum PromoComponentRole {
  trigger('trigger'),
  reward('reward'),
  comboItem('combo_item');

  const PromoComponentRole(this.dbValue);

  final String dbValue;

  static PromoComponentRole fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PromoComponentRole.trigger;
  }
}

/// Store-level promotional scheme definitions (`BOGO`, `Combo Pack`, `Festival %`,
/// `Festival Flat ₹`) persisted in SQLite (`Phase 116`).
@DataClassName('PromoSchemeRow')
@TableIndex(name: 'idx_promo_schemes_active', columns: {#active, #priority})
class PromoSchemes extends Table {
  @override
  String get tableName => 'promo_schemes';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get code => text().unique()();
  TextColumn get name => text()();
  TextColumn get schemeType => text().named('scheme_type')();

  /// Discount percentage in integer basis points (`0..10000`; `1000` = `10.00%`).
  IntColumn get discountBps =>
      integer().named('discount_bps').withDefault(const Constant<int>(0))();

  /// Flat bill/festival discount in whole paise.
  IntColumn get flatDiscountPaise => integer()
      .named('flat_discount_paise')
      .withDefault(const Constant<int>(0))();

  /// Fixed total bundle price in whole paise for `combo` packs.
  IntColumn get bundlePricePaise => integer()
      .named('bundle_price_paise')
      .withDefault(const Constant<int>(0))();

  /// Minimum bill/eligible subtotal in whole paise for bill-level schemes.
  IntColumn get minBillPaise =>
      integer().named('min_bill_paise').withDefault(const Constant<int>(0))();

  IntColumn get priority =>
      integer().withDefault(const Constant<int>(0))();
  BoolColumn get isStackable =>
      boolean().named('is_stackable').withDefault(const Constant<bool>(false))();
  IntColumn get maxApplicationsPerBill =>
      integer().named('max_applications_per_bill').nullable()();
  TextColumn get validFrom => text().named('valid_from').nullable()();
  TextColumn get validTo => text().named('valid_to').nullable()();
  BoolColumn get active =>
      boolean().withDefault(const Constant<bool>(true))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (scheme_type IN ('bogo','combo','festival_percent','festival_flat'))",
        'CHECK (discount_bps >= 0 AND discount_bps <= 10000)',
        'CHECK (flat_discount_paise >= 0)',
        'CHECK (bundle_price_paise >= 0)',
        'CHECK (min_bill_paise >= 0)',
        'CHECK (max_applications_per_bill IS NULL OR max_applications_per_bill >= 1)',
      ];
}

/// Product requirements and rewards linked to a [PromoSchemes] rule (`Phase 116`).
@DataClassName('PromoSchemeComponentRow')
@TableIndex(name: 'idx_promo_components_scheme', columns: {#schemeId, #productId})
class PromoSchemeComponents extends Table {
  @override
  String get tableName => 'promo_scheme_components';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get schemeId =>
      integer().named('scheme_id').references(PromoSchemes, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get role => text()();
  IntColumn get requiredQty => integer().named('required_qty')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (role IN ('trigger','reward','combo_item'))",
        'CHECK (required_qty >= 1)',
      ];
}
