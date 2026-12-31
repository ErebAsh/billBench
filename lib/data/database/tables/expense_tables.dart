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
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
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

/// Entity types carried forward across fiscal year boundaries (`Phase 134`).
enum FyOpeningEntityType {
  customerKhata('customer_khata', 'Customer Khata'),
  vendorPayable('vendor_payable', 'Vendor Payable'),
  cashInHand('cash_in_hand', 'Cash in Hand'),
  bankUpi('bank_upi', 'Bank / UPI');

  const FyOpeningEntityType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static FyOpeningEntityType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return FyOpeningEntityType.customerKhata;
  }
}

/// Archived closed Financial Year P&L + Balance Sheet snapshot (`Phase 134`).
@DataClassName('FiscalYearClosingRow')
@TableIndex(
  name: 'idx_fy_closings_dates',
  columns: {#startDate, #endDate},
)
class FiscalYearClosings extends Table {
  @override
  String get tableName => 'fiscal_year_closings';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get fyLabel => text().named('fy_label').unique()();
  TextColumn get startDate => text().named('start_date')();
  TextColumn get endDate => text().named('end_date')();
  TextColumn get nextFyLabel => text().named('next_fy_label')();
  TextColumn get nextStartDate => text().named('next_start_date')();

  IntColumn get netRevenuePaise => integer().named('net_revenue_paise')();
  IntColumn get netCogsPaise => integer().named('net_cogs_paise')();
  IntColumn get grossProfitPaise => integer().named('gross_profit_paise')();
  IntColumn get operatingExpensesPaise =>
      integer().named('operating_expenses_paise')();
  IntColumn get writeoffLossPaise => integer().named('writeoff_loss_paise')();
  IntColumn get netProfitPaise => integer().named('net_profit_paise')();

  IntColumn get closingCashPaise => integer().named('closing_cash_paise')();
  IntColumn get closingBankUpiPaise =>
      integer().named('closing_bank_upi_paise')();
  IntColumn get closingKhataPaise => integer().named('closing_khata_paise')();
  IntColumn get closingPayablesPaise =>
      integer().named('closing_payables_paise')();

  IntColumn get customerCount => integer().named('customer_count')();
  IntColumn get vendorCount => integer().named('vendor_count')();

  /// Canonical SHA-256 integrity seal over archived FY metrics and balances.
  TextColumn get snapshotSha256 => text().named('snapshot_sha256')();
  TextColumn get closedAt => text().named('closed_at')();
  IntColumn get staffId => integer().named('staff_id').nullable()();
  TextColumn get staffNameSnapshot =>
      text().named('staff_name_snapshot').nullable()();
  TextColumn get notes => text().nullable()();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (LENGTH(snapshot_sha256) = 64)',
      ];
}

/// Carried-forward opening balances anchored to a closed FY snapshot (`Phase 134`).
@DataClassName('FiscalYearOpeningBalanceRow')
@TableIndex(
  name: 'idx_fy_openings_closing',
  columns: {#closingId, #entityType},
)
@TableIndex(
  name: 'idx_fy_openings_date_entity',
  columns: {#carriedForwardDate, #entityType, #entityId},
)
class FiscalYearOpeningBalances extends Table {
  @override
  String get tableName => 'fiscal_year_opening_balances';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get closingId => integer()
      .named('closing_id')
      .references(FiscalYearClosings, #id)();
  TextColumn get entityType => text().named('entity_type')();
  IntColumn get entityId => integer().named('entity_id').withDefault(const Constant<int>(0))();
  TextColumn get entityNameSnapshot => text().named('entity_name_snapshot')();
  IntColumn get openingBalancePaise =>
      integer().named('opening_balance_paise')();
  TextColumn get carriedForwardDate => text().named('carried_forward_date')();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{closingId, entityType, entityId},
      ];

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (entity_type IN ('customer_khata','vendor_payable','cash_in_hand','bank_upi'))",
      ];
}
