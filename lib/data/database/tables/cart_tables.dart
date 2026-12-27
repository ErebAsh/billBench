// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:drift/drift.dart';

/// Singleton header persisting active counter cart discount & customer across
/// process kills (`Phase 84`).
@DataClassName('ActiveCartHeaderRow')
class ActiveCartHeaders extends Table {
  @override
  String get tableName => 'active_cart_header';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get discountPaise =>
      integer().named('discount_paise').withDefault(const Constant<int>(0))();
  IntColumn get selectedCustomerId =>
      integer().named('selected_customer_id').nullable()();
  TextColumn get selectedCustomerName =>
      text().named('selected_customer_name').nullable()();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (discount_paise >= 0)',
      ];
}

/// Persisted active cart line items preserving weighed `SL` locks and ₹-budget
/// lock snapshots across unexpected OS restarts (`Phase 84`).
@DataClassName('ActiveCartLineRow')
@TableIndex(name: 'idx_active_cart_lines_order', columns: {#lineOrder})
class ActiveCartLines extends Table {
  @override
  String get tableName => 'active_cart_lines';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get lineOrder => integer().named('line_order')();
  TextColumn get lineId => text().named('line_id')();
  IntColumn get productId => integer().named('product_id')();
  TextColumn get nameSnapshot => text().named('name_snapshot')();
  TextColumn get unit => text()();
  IntColumn get unitPricePaise => integer().named('unit_price_paise')();
  IntColumn get qty => integer()();
  IntColumn get labelId => integer().named('label_id').nullable()();
  BoolColumn get isBudgetLocked =>
      boolean().named('is_budget_locked').withDefault(const Constant<bool>(false))();
  IntColumn get lockedLineTotalPaise =>
      integer().named('locked_line_total_paise').nullable()();
  IntColumn get availableStockQty =>
      integer().named('available_stock_qty').nullable()();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (product_id > 0)',
        'CHECK (unit_price_paise >= 0)',
        'CHECK (qty > 0)',
      ];
}

/// SQLite-backed held carts preserving `SL` label locks across restarts (`Phase 84`).
@DataClassName('ParkedCartDbRow')
@TableIndex(name: 'idx_parked_carts_created', columns: {#createdAt})
class ParkedCartRecords extends Table {
  @override
  String get tableName => 'parked_carts';

  TextColumn get parkedId => text().named('parked_id')();
  TextColumn get label => text()();
  TextColumn get createdAt => text().named('created_at')();
  IntColumn get discountPaise =>
      integer().named('discount_paise').withDefault(const Constant<int>(0))();
  IntColumn get customerId => integer().named('customer_id').nullable()();
  TextColumn get customerName => text().named('customer_name').nullable()();
  TextColumn get itemsJson => text().named('items_json')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{parkedId};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (discount_paise >= 0)',
      ];
}
