// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for shop operating expenses & petty-cash book (`Phase 129`).
final expenseRepositoryProvider = Provider<ExpenseRepository>((Ref ref) {
  return ExpenseRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive expense book summary keyed by [ReportDateRange].
final expenseSummaryProvider =
    StreamProvider.autoDispose.family<ExpenseBookSummary, ReportDateRange>(
  (Ref ref, ReportDateRange range) =>
      ref.watch(expenseRepositoryProvider).watchSummary(range),
);

/// Input payload for posting a shop expense or petty-cash voucher (`Phase 129`).
class RecordExpenseInput {
  const RecordExpenseInput({
    required this.businessDate,
    required this.category,
    ExpensePaymentMode? paymentMode,
    required this.amountPaise,
    this.paidTo,
    this.note,
    this.shiftId,
    this.staffId,
    this.staffNameSnapshot,
  }) : _explicitPaymentMode = paymentMode;

  final String businessDate;
  final ExpenseCategory category;
  final ExpensePaymentMode? _explicitPaymentMode;
  final int amountPaise;
  final String? paidTo;
  final String? note;
  final int? shiftId;
  final int? staffId;
  final String? staffNameSnapshot;

  ExpensePaymentMode get resolvedPaymentMode =>
      _explicitPaymentMode ?? category.defaultPaymentMode;
}

/// Aggregated integer-paise summary for [ExpensesScreen] (`Phase 129`).
class ExpenseBookSummary {
  const ExpenseBookSummary({
    required this.range,
    this.totalPostedPaise = 0,
    this.cashDrawerOutflowsPaise = 0,
    this.bankUpiOutflowsPaise = 0,
    this.postedCount = 0,
    this.voidedCount = 0,
    this.totalsByCategory = const <ExpenseCategory, int>{},
    this.entries = const <ShopExpenseRow>[],
  });

  final ReportDateRange range;
  final int totalPostedPaise;
  final int cashDrawerOutflowsPaise;
  final int bankUpiOutflowsPaise;
  final int postedCount;
  final int voidedCount;
  final Map<ExpenseCategory, int> totalsByCategory;
  final List<ShopExpenseRow> entries;

  /// Pure integer aggregator helper reused across SQLite fetches & unit checks.
  factory ExpenseBookSummary.fromRows({
    required ReportDateRange range,
    required List<ShopExpenseRow> rows,
  }) {
    var totalPosted = 0;
    var cashDrawer = 0;
    var bankUpi = 0;
    var posted = 0;
    var voided = 0;
    final byCategory = <ExpenseCategory, int>{};

    for (final row in rows) {
      final status = ExpenseStatus.fromDbValue(row.status);
      if (status == ExpenseStatus.voided) {
        voided++;
        continue;
      }
      posted++;
      totalPosted += row.amountPaise;
      final mode = ExpensePaymentMode.fromDbValue(row.paymentMode);
      if (mode == ExpensePaymentMode.cashDrawer) {
        cashDrawer += row.amountPaise;
      } else {
        bankUpi += row.amountPaise;
      }
      final cat = ExpenseCategory.fromDbValue(row.category);
      byCategory[cat] = (byCategory[cat] ?? 0) + row.amountPaise;
    }

    return ExpenseBookSummary(
      range: range,
      totalPostedPaise: totalPosted,
      cashDrawerOutflowsPaise: cashDrawer,
      bankUpiOutflowsPaise: bankUpi,
      postedCount: posted,
      voidedCount: voided,
      totalsByCategory: Map<ExpenseCategory, int>.unmodifiable(byCategory),
      entries: List<ShopExpenseRow>.unmodifiable(rows),
    );
  }
}

/// Manages immutable `shop_expenses` vouchers and `day_closings` expected cash
/// reconciliation in atomic SQLite transactions (`Phase 129`).
class ExpenseRepository {
  ExpenseRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static final RegExp _businessDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final AppDatabase db;
  final AppClock clock;

  static String formatExpenseNumber(int id) => 'EX-${1000 + id}';

  /// Watches [range] reactively as expenses or daily closings change.
  Stream<ExpenseBookSummary> watchSummary(ReportDateRange range) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.shopExpenses,
            db.dayClosings,
          },
        )
        .watch()
        .asyncMap((_) => fetchSummary(range));
  }

  /// Loads expense entries and integer-paise category totals for [range].
  Future<ExpenseBookSummary> fetchSummary(ReportDateRange range) async {
    final rows = await (db.select(db.shopExpenses)
          ..where(
            ($ShopExpensesTable t) =>
                t.businessDate.isBiggerOrEqualValue(range.startPrefix) &
                t.businessDate.isSmallerThanValue(range.endExclusivePrefix),
          )
          ..orderBy(<OrderingTerm Function($ShopExpensesTable)>[
            ($ShopExpensesTable t) => OrderingTerm.desc(t.businessDate),
            ($ShopExpensesTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    return ExpenseBookSummary.fromRows(range: range, rows: rows);
  }

  /// Atomically posts a shop expense voucher, links any `day_closings` row on
  /// [input.businessDate], and updates `day_closings.expected_cash_paise` when
  /// funded from `cash_drawer`.
  Future<ShopExpenseRow> recordExpense(RecordExpenseInput input) async {
    _validateBusinessDate(input.businessDate);
    if (input.amountPaise <= 0) {
      throw const ValidationFailure('Expense amount must be greater than zero.');
    }

    final cleanPaidTo = _normalizeOptional(input.paidTo);
    final cleanNote = _normalizeOptional(input.note);
    final cleanStaffName = _normalizeOptional(input.staffNameSnapshot);
    final nowIso = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;
    final paymentMode = input.resolvedPaymentMode;

    return db.transaction<ShopExpenseRow>(() async {
      final closing = await (db.select(db.dayClosings)
            ..where(
              ($DayClosingsTable t) =>
                  t.businessDate.equals(input.businessDate),
            ))
          .getSingleOrNull();

      final pendingNo = '__pending_exp_$nonce';
      final expenseId = await db.into(db.shopExpenses).insert(
            ShopExpensesCompanion.insert(
              expenseNo: pendingNo,
              businessDate: input.businessDate,
              category: input.category.dbValue,
              paymentMode: paymentMode.dbValue,
              amountPaise: input.amountPaise,
              paidTo: Value<String?>(cleanPaidTo),
              note: Value<String?>(cleanNote),
              dayClosingId: Value<int?>(closing?.id),
              shiftId: Value<int?>(input.shiftId),
              staffId: Value<int?>(input.staffId),
              staffNameSnapshot: Value<String?>(cleanStaffName),
              status: Value<String>(ExpenseStatus.posted.dbValue),
              createdAt: nowIso,
            ),
          );

      final expenseNo = formatExpenseNumber(expenseId);
      await (db.update(db.shopExpenses)
            ..where(($ShopExpensesTable t) => t.id.equals(expenseId)))
          .write(ShopExpensesCompanion(expenseNo: Value<String>(expenseNo)));

      if (closing != null && paymentMode == ExpensePaymentMode.cashDrawer) {
        await _recalculateClosingExpectedCashInTx(closing);
      }

      return (await (db.select(db.shopExpenses)
            ..where(($ShopExpensesTable t) => t.id.equals(expenseId)))
          .getSingle());
    });
  }

  /// Voids a posted expense immutably and recalculates linked `day_closings`
  /// expected drawer cash if applicable.
  Future<ShopExpenseRow> voidExpense({
    required int expenseId,
    required String reason,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const ValidationFailure('Please enter a reason to void an expense.');
    }
    final voidedAt = clock.nowIsoTimestamp();

    return db.transaction<ShopExpenseRow>(() async {
      final existing = await (db.select(db.shopExpenses)
            ..where(($ShopExpensesTable t) => t.id.equals(expenseId)))
          .getSingleOrNull();
      if (existing == null) {
        throw StorageFailure('Expense #$expenseId was not found.');
      }
      if (ExpenseStatus.fromDbValue(existing.status) == ExpenseStatus.voided) {
        throw ValidationFailure(
          'Expense ${existing.expenseNo} is already voided.',
        );
      }

      await (db.update(db.shopExpenses)
            ..where(($ShopExpensesTable t) => t.id.equals(expenseId)))
          .write(
        ShopExpensesCompanion(
          status: Value<String>(ExpenseStatus.voided.dbValue),
          voidedAt: Value<String?>(voidedAt),
          voidReason: Value<String?>(cleanReason),
        ),
      );

      if (ExpensePaymentMode.fromDbValue(existing.paymentMode) ==
          ExpensePaymentMode.cashDrawer) {
        final closing = await (db.select(db.dayClosings)
              ..where(
                ($DayClosingsTable t) =>
                    t.businessDate.equals(existing.businessDate),
              ))
            .getSingleOrNull();
        if (closing != null) {
          await _recalculateClosingExpectedCashInTx(closing);
        }
      }

      return (await (db.select(db.shopExpenses)
            ..where(($ShopExpensesTable t) => t.id.equals(expenseId)))
          .getSingle());
    });
  }

  /// Sums posted `cash_drawer` outflows for [businessDate] in whole paise.
  Future<int> sumCashDrawerOutflowsForDate(String businessDate) async {
    _validateBusinessDate(businessDate);
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS total_petty '
          'FROM shop_expenses '
          "WHERE business_date = ? AND payment_mode = 'cash_drawer' "
          "AND status = 'posted';",
          variables: <Variable<Object>>[Variable.withString(businessDate)],
        )
        .getSingle();
    return row.read<int>('total_petty');
  }

  Future<void> _recalculateClosingExpectedCashInTx(DayClosingRow closing) async {
    final bounds = _validateBusinessDate(closing.businessDate);
    final vars = <Variable<Object>>[
      Variable.withString(bounds.start),
      Variable.withString(bounds.endExclusive),
    ];

    final cashSalesRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(p.amount_paise), 0) AS total_cash '
          'FROM payments p '
          'INNER JOIN bills b ON b.id = p.bill_id '
          "WHERE b.status = 'final' AND p.method = 'cash' "
          'AND b.created_at >= ? AND b.created_at < ?;',
          variables: vars,
        )
        .getSingle();

    final cashRepayRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS total_repay_cash '
          'FROM payments '
          "WHERE bill_id IS NULL AND method = 'cash' "
          'AND paid_at >= ? AND paid_at < ?;',
          variables: vars,
        )
        .getSingle();

    final pettyCashPaise =
        await sumCashDrawerOutflowsForDate(closing.businessDate);
    final nextExpected = closing.openingCashPaise +
        cashSalesRow.read<int>('total_cash') +
        cashRepayRow.read<int>('total_repay_cash') -
        pettyCashPaise -
        closing.cashOutPaise;

    await (db.update(db.dayClosings)
          ..where(($DayClosingsTable t) => t.id.equals(closing.id)))
        .write(DayClosingsCompanion(expectedCashPaise: Value<int>(nextExpected)));
  }

  static ({String start, String endExclusive}) _validateBusinessDate(
    String businessDate,
  ) {
    if (!_businessDatePattern.hasMatch(businessDate)) {
      throw ValidationFailure(
        'Invalid business date "$businessDate". Expected YYYY-MM-DD.',
      );
    }
    final parts = businessDate.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw ValidationFailure('Invalid calendar date "$businessDate".');
    }
    final nextDate = DateTime(year, month, day + 1);
    return (
      start: businessDate,
      endExclusive: AppDates.formatBusinessDate(nextDate),
    );
  }

  static String? _normalizeOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
