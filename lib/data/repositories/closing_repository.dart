// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for daily cash drawer reconciliation (`U3`).
final closingRepositoryProvider = Provider<ClosingRepository>((Ref ref) {
  return ClosingRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive daily closing preview stream keyed by `YYYY-MM-DD` business date.
final dailyClosingPreviewProvider =
    StreamProvider.autoDispose.family<DailyClosingPreview, String>(
  (Ref ref, String businessDate) =>
      ref.watch(closingRepositoryProvider).watchPreview(businessDate),
);

/// Pure reconciliation summary for a single business date (`U3`).
class DailyClosingPreview {
  const DailyClosingPreview({
    required this.businessDate,
    required this.cashSalesReceivedPaise,
    required this.cashKhataRepaymentsPaise,
    this.pettyCashOutflowsPaise = 0,
    this.suggestedOpeningCashPaise = 0,
    this.existingClosing,
  });

  final String businessDate;
  final int cashSalesReceivedPaise;
  final int cashKhataRepaymentsPaise;

  /// Sum of posted `cash_drawer` expenses on [businessDate] (`Phase 129`).
  final int pettyCashOutflowsPaise;
  final int suggestedOpeningCashPaise;
  final DayClosingRow? existingClosing;

  int get totalCashReceivedPaise =>
      cashSalesReceivedPaise + cashKhataRepaymentsPaise;

  /// Computes `opening + cash_received - petty_cash_outflows - cash_out`
  /// strictly in whole integer paise.
  int computeExpectedCashPaise({
    required int openingCashPaise,
    required int cashOutPaise,
  }) {
    return openingCashPaise +
        totalCashReceivedPaise -
        pettyCashOutflowsPaise -
        cashOutPaise;
  }

  /// Computes `counted - expected` (`0` matched, `>0` over, `<0` short).
  int computeVariancePaise({
    required int openingCashPaise,
    required int cashOutPaise,
    required int countedCashPaise,
  }) {
    final expected = computeExpectedCashPaise(
      openingCashPaise: openingCashPaise,
      cashOutPaise: cashOutPaise,
    );
    return countedCashPaise - expected;
  }
}

/// Persists and queries end-of-day cash drawer reconciliations in `day_closings` (`U3`).
class ClosingRepository {
  ClosingRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static final RegExp _businessDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final AppDatabase db;
  final AppClock clock;

  /// Returns `YYYY-MM-DD` for today according to the injected [clock].
  String todayBusinessDate() => clock.todayBusinessDate();

  /// Watches [businessDate] closing inputs live as bills, payments, or closings update.
  Stream<DailyClosingPreview> watchPreview(String businessDate) {
    _validateBusinessDate(businessDate);
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.payments,
            db.dayClosings,
            db.shopExpenses,
          },
        )
        .watch()
        .asyncMap((_) => getPreview(businessDate));
  }

  /// Loads finalized cash sales, cash khata repayments, and any saved `day_closings` row.
  Future<DailyClosingPreview> getPreview(String businessDate) async {
    final bounds = _validateBusinessDate(businessDate);
    final dateVars = <Variable<Object>>[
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
          variables: dateVars,
        )
        .getSingle();

    final cashRepayRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS total_repay_cash '
          'FROM payments '
          "WHERE bill_id IS NULL AND method = 'cash' "
          'AND paid_at >= ? AND paid_at < ?;',
          variables: dateVars,
        )
        .getSingle();

    final pettyCashRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS total_petty '
          'FROM shop_expenses '
          "WHERE business_date = ? AND payment_mode = 'cash_drawer' "
          "AND status = 'posted';",
          variables: <Variable<Object>>[Variable.withString(businessDate)],
        )
        .getSingle();

    final existing = await (db.select(db.dayClosings)
          ..where(($DayClosingsTable t) => t.businessDate.equals(businessDate)))
        .getSingleOrNull();

    final priorClosing = await (db.select(db.dayClosings)
          ..where(
            ($DayClosingsTable t) =>
                t.businessDate.isSmallerThanValue(businessDate),
          )
          ..orderBy(<OrderingTerm Function($DayClosingsTable)>[
            ($DayClosingsTable t) => OrderingTerm.desc(t.businessDate),
          ])
          ..limit(1))
        .getSingleOrNull();

    return DailyClosingPreview(
      businessDate: businessDate,
      cashSalesReceivedPaise: cashSalesRow.read<int>('total_cash'),
      cashKhataRepaymentsPaise: cashRepayRow.read<int>('total_repay_cash'),
      pettyCashOutflowsPaise: pettyCashRow.read<int>('total_petty'),
      suggestedOpeningCashPaise: priorClosing?.countedCashPaise ?? 0,
      existingClosing: existing,
    );
  }

  /// Atomically computes `expectedCashPaise` and upserts the [businessDate] row in `day_closings`.
  Future<DayClosingRow> saveDailyClosing({
    required String businessDate,
    required int openingCashPaise,
    required int cashOutPaise,
    required int countedCashPaise,
    String? note,
  }) async {
    _validateBusinessDate(businessDate);
    if (openingCashPaise < 0) {
      throw const ValidationFailure('Opening cash cannot be negative.');
    }
    if (cashOutPaise < 0) {
      throw const ValidationFailure('Cash paid out cannot be negative.');
    }
    if (countedCashPaise < 0) {
      throw const ValidationFailure('Counted cash cannot be negative.');
    }

    final cleanNote = _normalizeNote(note);

    return db.transaction<DayClosingRow>(() async {
      final preview = await getPreview(businessDate);
      final expectedCashPaise = preview.computeExpectedCashPaise(
        openingCashPaise: openingCashPaise,
        cashOutPaise: cashOutPaise,
      );

      final companion = DayClosingsCompanion.insert(
        businessDate: businessDate,
        openingCashPaise: openingCashPaise,
        cashOutPaise: Value<int>(cashOutPaise),
        expectedCashPaise: expectedCashPaise,
        countedCashPaise: countedCashPaise,
        note: Value<String?>(cleanNote),
      );

      await db.into(db.dayClosings).insert(
            companion,
            onConflict: DoUpdate<$DayClosingsTable, DayClosingRow>(
              (_) => companion,
              target: <Column<Object>>[db.dayClosings.businessDate],
            ),
          );

      final savedClosing = await (db.select(db.dayClosings)
            ..where(
              ($DayClosingsTable t) => t.businessDate.equals(businessDate),
            ))
          .getSingle();

      // Link all operating & petty-cash expenses for this business date to this closing.
      await (db.update(db.shopExpenses)
            ..where(
              ($ShopExpensesTable t) => t.businessDate.equals(businessDate),
            ))
          .write(
        ShopExpensesCompanion(dayClosingId: Value<int?>(savedClosing.id)),
      );

      return savedClosing;
    });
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

  static String? _normalizeNote(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
