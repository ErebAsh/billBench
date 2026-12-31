// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Refund settlement mode recorded on a [SalesReturns] credit note (`Phase 117`).
enum ReturnRefundMethod {
  cash('cash', 'Cash Refund'),
  upi('upi', 'UPI Refund'),
  khata('khata', 'Khata Credit'),
  split('split', 'Split Refund');

  const ReturnRefundMethod(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static ReturnRefundMethod fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ReturnRefundMethod.cash;
  }
}

/// Numbered Credit Notes and atomic sales return headers linked to an original
/// finalized [Bills] record (`Phase 117`).
@DataClassName('SalesReturnRow')
@TableIndex(
  name: 'idx_sales_returns_bill',
  columns: {#originalBillId, #createdAt},
)
class SalesReturns extends Table {
  @override
  String get tableName => 'sales_returns';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant<int>(1))();
  TextColumn get creditNoteNo => text().named('credit_note_no').unique()();
  IntColumn get originalBillId =>
      integer().named('original_bill_id').references(Bills, #id)();
  IntColumn get customerId =>
      integer().named('customer_id').nullable().references(Customers, #id)();
  TextColumn get refundMethod => text().named('refund_method')();
  IntColumn get cashRefundPaise =>
      integer().named('cash_refund_paise').withDefault(const Constant<int>(0))();
  IntColumn get upiRefundPaise =>
      integer().named('upi_refund_paise').withDefault(const Constant<int>(0))();
  IntColumn get khataCreditPaise => integer()
      .named('khata_credit_paise')
      .withDefault(const Constant<int>(0))();
  IntColumn get totalRefundPaise => integer().named('total_refund_paise')();
  TextColumn get reason => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (refund_method IN ('cash','upi','khata','split'))",
        'CHECK (cash_refund_paise >= 0)',
        'CHECK (upi_refund_paise >= 0)',
        'CHECK (khata_credit_paise >= 0)',
        'CHECK (total_refund_paise > 0)',
      ];
}

/// Item-level returned quantities and exact paise refunds linked to [BillItems].
@DataClassName('SalesReturnItemRow')
@TableIndex(
  name: 'idx_sales_return_items_bill_item',
  columns: {#billItemId},
)
class SalesReturnItems extends Table {
  @override
  String get tableName => 'sales_return_items';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get salesReturnId =>
      integer().named('sales_return_id').references(SalesReturns, #id)();
  IntColumn get billItemId =>
      integer().named('bill_item_id').references(BillItems, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get nameSnapshot => text().named('name_snapshot')();
  IntColumn get qtyReturned => integer().named('qty_returned')();
  IntColumn get unitPricePaise => integer().named('unit_price_paise')();
  IntColumn get refundPaise => integer().named('refund_paise')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (qty_returned > 0)',
        'CHECK (unit_price_paise >= 0)',
        'CHECK (refund_paise >= 0)',
      ];
}
