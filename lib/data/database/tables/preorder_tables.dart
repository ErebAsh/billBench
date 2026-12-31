// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Packing lifecycle status of a neighborhood morning pre-order (`Phase 167`).
enum PreorderStatus {
  intake('intake', 'Intake'),
  packing('packing', 'Packing'),
  ready('ready', 'Ready'),
  converted('converted', 'Converted'),
  cancelled('cancelled', 'Cancelled');

  const PreorderStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  bool get isActiveQueue =>
      this == PreorderStatus.intake ||
      this == PreorderStatus.packing ||
      this == PreorderStatus.ready;

  static PreorderStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PreorderStatus.intake;
  }
}

/// Resolution state of a single parsed grocery line in [PreorderLines] (`Phase 167`).
enum PreorderLineStatus {
  matched('matched', 'Matched'),
  ambiguous('ambiguous', 'Choose Item'),
  unresolved('unresolved', 'Needs Mapping');

  const PreorderLineStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static PreorderLineStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return PreorderLineStatus.unresolved;
  }
}

/// Neighborhood morning pre-order header (`Phase 167`).
///
/// Pre-orders never deduct inventory until converted into a finalized [Bills]
/// checkout transaction (`convertedBillId != null`).
@DataClassName('PreorderRow')
@TableIndex(
  name: 'idx_preorders_status_created',
  columns: {#status, #createdAt},
)
class Preorders extends Table {
  @override
  String get tableName => 'preorders';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get orderNo => text().named('order_no').unique()();
  IntColumn get customerId =>
      integer().named('customer_id').nullable().references(Customers, #id)();
  TextColumn get customerName => text().named('customer_name')();
  TextColumn get customerPhone => text().named('customer_phone').nullable()();
  TextColumn get deliveryNote => text().named('delivery_note').nullable()();
  TextColumn get rawListText => text().named('raw_list_text')();
  TextColumn get status =>
      text().withDefault(const Constant<String>('intake'))();
  IntColumn get convertedBillId =>
      integer().named('converted_bill_id').nullable().references(Bills, #id)();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();
  TextColumn get convertedAt => text().named('converted_at').nullable()();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (status IN ('intake','packing','ready','converted','cancelled'))",
      ];
}

/// Individual grocery item packing line inside a [Preorders] card (`Phase 167`).
@DataClassName('PreorderLineRow')
@TableIndex(
  name: 'idx_preorder_lines_order',
  columns: {#preorderId, #lineOrder, #id},
)
class PreorderLines extends Table {
  @override
  String get tableName => 'preorder_lines';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get preorderId =>
      integer().named('preorder_id').references(Preorders, #id)();
  IntColumn get lineOrder => integer().named('line_order')();
  TextColumn get rawText => text().named('raw_text')();
  IntColumn get productId =>
      integer().named('product_id').nullable().references(Products, #id)();
  TextColumn get nameSnapshot => text().named('name_snapshot')();
  TextColumn get unitSnapshot => text().named('unit_snapshot').nullable()();
  IntColumn get qty => integer().withDefault(const Constant<int>(0))();
  IntColumn get unitPricePaise =>
      integer().named('unit_price_paise').withDefault(const Constant<int>(0))();
  IntColumn get lockedBudgetPaise =>
      integer().named('locked_budget_paise').nullable()();
  BoolColumn get isPacked =>
      boolean().named('is_packed').withDefault(const Constant<bool>(false))();
  TextColumn get packedAt => text().named('packed_at').nullable()();
  TextColumn get status =>
      text().withDefault(const Constant<String>('unresolved'))();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (unit_snapshot IS NULL OR unit_snapshot IN ('piece','kg','litre'))",
        'CHECK (qty >= 0)',
        'CHECK (unit_price_paise >= 0)',
        'CHECK (locked_budget_paise IS NULL OR locked_budget_paise >= 0)',
        "CHECK (status IN ('matched','ambiguous','unresolved'))",
      ];
}
