// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Funding source determining whether an expense drains the physical cash
/// drawer or is paid via Bank / UPI (`Phase 129`).
enum ExpensePaymentMode {
  cashDrawer('cash_drawer', 'Cash Drawer'),
  bankUpi('bank_upi', 'Bank / UPI');

  const ExpensePaymentMode(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static ExpensePaymentMode fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ExpensePaymentMode.cashDrawer;
  }
}

/// Standard retail shop expense categories (`Phase 129`).
enum ExpenseCategory {
  pettyCash('petty_cash', 'Petty Cash', ExpensePaymentMode.cashDrawer),
  transport('transport', 'Transport', ExpensePaymentMode.cashDrawer),
  electricity('electricity', 'Electricity', ExpensePaymentMode.bankUpi),
  rent('rent', 'Rent', ExpensePaymentMode.bankUpi),
  salary('salary', 'Salary', ExpensePaymentMode.bankUpi),
  maintenance('maintenance', 'Maintenance', ExpensePaymentMode.cashDrawer),
  other('other', 'Other', ExpensePaymentMode.cashDrawer);

  const ExpenseCategory(
    this.dbValue,
    this.displayLabel,
    this.defaultPaymentMode,
  );

  final String dbValue;
  final String displayLabel;
  final ExpensePaymentMode defaultPaymentMode;

  static ExpenseCategory fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ExpenseCategory.other;
  }
}

/// Lifecycle state of an immutable shop expense voucher (`Phase 129`).
enum ExpenseStatus {
  posted('posted', 'Posted'),
  voided('voided', 'Voided');

  const ExpenseStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static ExpenseStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ExpenseStatus.posted;
  }
}

/// Persisted shop operating expenses & petty-cash outflows linked to
/// `day_closings` (`Phase 129`).
@DataClassName('ShopExpenseRow')
@TableIndex(
  name: 'idx_shop_expenses_date_status',
  columns: {#businessDate, #status},
)
@TableIndex(
  name: 'idx_shop_expenses_closing',
  columns: {#dayClosingId},
)
class ShopExpenses extends Table {
  @override
  String get tableName => 'shop_expenses';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get expenseNo => text().named('expense_no').unique()();

  /// Local calendar date (`YYYY-MM-DD`) aligned with `day_closings.business_date`.
  TextColumn get businessDate => text().named('business_date')();
  TextColumn get category => text()();
  TextColumn get paymentMode => text().named('payment_mode')();
  IntColumn get amountPaise => integer().named('amount_paise')();
  TextColumn get paidTo => text().named('paid_to').nullable()();
  TextColumn get note => text().nullable()();

  /// Foreign-key reference to the reconciled `day_closings` row when closed.
  IntColumn get dayClosingId =>
      integer().named('day_closing_id').nullable().references(DayClosings, #id)();
  IntColumn get shiftId => integer().named('shift_id').nullable()();
  IntColumn get staffId => integer().named('staff_id').nullable()();
  TextColumn get staffNameSnapshot =>
      text().named('staff_name_snapshot').nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get voidedAt => text().named('voided_at').nullable()();
  TextColumn get voidReason => text().named('void_reason').nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (category IN ('rent','electricity','transport','petty_cash','salary','maintenance','other'))",
        "CHECK (payment_mode IN ('cash_drawer','bank_upi'))",
        "CHECK (status IN ('posted','voided'))",
        'CHECK (amount_paise > 0)',
      ];
}
