// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:drift/drift.dart';

/// Origin that triggered a persisted `price_history` audit entry (`Phase 120`).
enum PriceChangeSource {
  catalogCreate('catalog_create', 'Opening Price'),
  catalogEdit('catalog_edit', 'Catalog Edit'),
  purchaseCost('purchase_cost', 'Stock-In Cost'),
  csvImport('csv_import', 'CSV Import'),
  bulkEdit('bulk_edit', 'Bulk Update');

  const PriceChangeSource(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static PriceChangeSource fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PriceChangeSource.catalogEdit;
  }
}

/// Immutable append-only audit trail recording every product selling-price and
/// cost-price update in integer paise (`Phase 120`).
@DataClassName('PriceHistoryRow')
@TableIndex(
  name: 'idx_price_history_product_time',
  columns: {#productId, #changedAt},
)
class PriceHistory extends Table {
  @override
  String get tableName => 'price_history';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get oldPricePaise =>
      integer().named('old_price_paise').nullable()();
  IntColumn get newPricePaise => integer().named('new_price_paise')();
  IntColumn get oldCostPaise =>
      integer().named('old_cost_paise').nullable()();
  IntColumn get newCostPaise =>
      integer().named('new_cost_paise').nullable()();
  TextColumn get changeSource => text().named('change_source')();
  TextColumn get reason => text().nullable()();
  TextColumn get changedAt => text().named('changed_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (old_price_paise IS NULL OR old_price_paise >= 0)',
        'CHECK (new_price_paise >= 0)',
        'CHECK (old_cost_paise IS NULL OR old_cost_paise >= 0)',
        'CHECK (new_cost_paise IS NULL OR new_cost_paise >= 0)',
        "CHECK (change_source IN ('catalog_create','catalog_edit','purchase_cost','csv_import','bulk_edit'))",
      ];
}
