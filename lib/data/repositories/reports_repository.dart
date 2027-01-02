// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:billbench/domain/inventory/reorder_forecaster.dart';
import 'package:billbench/domain/reports/consolidated_branch_metrics.dart';
import 'package:billbench/domain/reports/margin_calculator.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/domain/reports/staff_metrics.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for sales reports and tender breakdowns (`F16`).
final reportsRepositoryProvider = Provider<ReportsRepository>((Ref ref) {
  return ReportsRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive sales report stream keyed by [ReportDateRange].
final salesReportProvider =
    StreamProvider.autoDispose.family<SalesReportSummary, ReportDateRange>(
  (Ref ref, ReportDateRange range) =>
      ref.watch(reportsRepositoryProvider).watchSummary(range),
);

/// Reactive per-staff performance & shift variance stream keyed by [ReportDateRange].
final staffPerformanceProvider =
    StreamProvider.autoDispose.family<StaffPerformanceSummary, ReportDateRange>(
  (Ref ref, ReportDateRange range) =>
      ref.watch(reportsRepositoryProvider).watchStaffPerformance(range),
);

/// Reactive double-entry Cash, Bank/UPI, Receivables & Payables reconciliation book.
final cashBankBookProvider =
    StreamProvider.autoDispose.family<LedgerBookSummary, ReportDateRange>(
  (Ref ref, ReportDateRange range) =>
      ref.watch(reportsRepositoryProvider).watchCashBankBook(range),
);

/// Query key pairing date range & grouping granularity for [pnlReportProvider].
class PnlReportQuery {
  const PnlReportQuery({
    required this.range,
    this.granularity = PnlPeriodGranularity.daily,
  });

  final PnlDateRange range;
  final PnlPeriodGranularity granularity;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PnlReportQuery &&
          range == other.range &&
          granularity == other.granularity;

  @override
  int get hashCode => Object.hash(range, granularity);
}

/// Reactive Daily/Weekly/Monthly P&L + Cashflow report stream (`Phase 132`).
final pnlReportProvider =
    StreamProvider.autoDispose.family<PnlSummary, PnlReportQuery>(
  (Ref ref, PnlReportQuery query) =>
      ref.watch(reportsRepositoryProvider).watchPnlSummary(query),
);

/// Query key pairing forecast policy & optional budget ceiling for [reorderPlanProvider].
class ReorderPlanQuery {
  const ReorderPlanQuery({
    this.lookbackDays = 28,
    this.leadTimeDays = 2,
    this.safetyBufferDays = 3,
    this.targetCoverDays = 7,
    this.excludeStockoutDays = true,
    this.respectLowStockFloor = true,
    this.allowPartialPackUnderBudget = true,
    this.budgetCeilingPaise,
  });

  final int lookbackDays;
  final int leadTimeDays;
  final int safetyBufferDays;
  final int targetCoverDays;
  final bool excludeStockoutDays;
  final bool respectLowStockFloor;
  final bool allowPartialPackUnderBudget;
  final int? budgetCeilingPaise;

  ReorderForecastPolicy toPolicy() => ReorderForecastPolicy(
        lookbackDays: lookbackDays,
        leadTimeDays: leadTimeDays,
        safetyBufferDays: safetyBufferDays,
        targetCoverDays: targetCoverDays,
        excludeStockoutDays: excludeStockoutDays,
        respectLowStockFloor: respectLowStockFloor,
        allowPartialPackUnderBudget: allowPartialPackUnderBudget,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReorderPlanQuery &&
          lookbackDays == other.lookbackDays &&
          leadTimeDays == other.leadTimeDays &&
          safetyBufferDays == other.safetyBufferDays &&
          targetCoverDays == other.targetCoverDays &&
          excludeStockoutDays == other.excludeStockoutDays &&
          respectLowStockFloor == other.respectLowStockFloor &&
          allowPartialPackUnderBudget == other.allowPartialPackUnderBudget &&
          budgetCeilingPaise == other.budgetCeilingPaise;

  @override
  int get hashCode => Object.hash(
        lookbackDays,
        leadTimeDays,
        safetyBufferDays,
        targetCoverDays,
        excludeStockoutDays,
        respectLowStockFloor,
        allowPartialPackUnderBudget,
        budgetCeilingPaise,
      );
}

/// Reactive WMA demand & smart reorder plan stream (`Phase 161`).
final reorderPlanProvider =
    StreamProvider.autoDispose.family<ReorderPlanSummary, ReorderPlanQuery>(
  (Ref ref, ReorderPlanQuery query) =>
      ref.watch(reportsRepositoryProvider).watchReorderPlan(query),
);

/// Query key pairing calendar window, sort order, and inactive-branch
/// visibility for [multiBranchDashboardProvider] (`Phase 175`).
class MultiBranchReportQuery {
  const MultiBranchReportQuery({
    required this.range,
    this.sortBy = BranchComparisonSortBy.salesDesc,
    this.includeInactiveBranches = false,
  });

  final ReportDateRange range;
  final BranchComparisonSortBy sortBy;
  final bool includeInactiveBranches;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MultiBranchReportQuery &&
          range == other.range &&
          sortBy == other.sortBy &&
          includeInactiveBranches == other.includeInactiveBranches;

  @override
  int get hashCode => Object.hash(range, sortBy, includeInactiveBranches);
}

/// Reactive consolidated owner multi-branch dashboard stream (`Phase 175`).
final multiBranchDashboardProvider = StreamProvider.autoDispose
    .family<ConsolidatedBranchSummary, MultiBranchReportQuery>(
  (Ref ref, MultiBranchReportQuery query) =>
      ref.watch(reportsRepositoryProvider).watchConsolidatedBranchMetrics(query),
);

/// Built-in calendar filter presets for [ReportsScreen] (`F16`).
enum ReportPreset {
  today,
  yesterday,
  last7Days,
  custom,
}

/// Inclusive local-calendar date range used for report SQL filters.
class ReportDateRange {
  ReportDateRange({
    required DateTime startDate,
    required DateTime endDateInclusive,
  })  : startDate = DateTime(startDate.year, startDate.month, startDate.day),
        endDateInclusive = DateTime(
          endDateInclusive.year,
          endDateInclusive.month,
          endDateInclusive.day,
        );

  /// Resolves a calendar preset relative to [now].
  factory ReportDateRange.forPreset(ReportPreset preset, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (preset) {
      ReportPreset.today || ReportPreset.custom => ReportDateRange(
          startDate: today,
          endDateInclusive: today,
        ),
      ReportPreset.yesterday => () {
          final y = DateTime(today.year, today.month, today.day - 1);
          return ReportDateRange(startDate: y, endDateInclusive: y);
        }(),
      ReportPreset.last7Days => ReportDateRange(
          startDate: DateTime(today.year, today.month, today.day - 6),
          endDateInclusive: today,
        ),
    };
  }

  final DateTime startDate;
  final DateTime endDateInclusive;

  /// Lower bound (`YYYY-MM-DD`, inclusive) matching ISO-8601 prefix ordering.
  String get startPrefix => AppDates.formatBusinessDate(startDate);

  /// Exclusive upper bound (`YYYY-MM-DD`) covering all times on [endDateInclusive].
  String get endExclusivePrefix => AppDates.formatBusinessDate(
        DateTime(
          endDateInclusive.year,
          endDateInclusive.month,
          endDateInclusive.day + 1,
        ),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportDateRange &&
          startDate == other.startDate &&
          endDateInclusive == other.endDateInclusive;

  @override
  int get hashCode => Object.hash(startDate, endDateInclusive);
}

/// Top sold catalog item aggregated over finalized bills in the report period.
class TopSoldItem {
  const TopSoldItem({
    required this.productId,
    required this.name,
    required this.unit,
    required this.totalQty,
    required this.totalPaise,
    this.imagePath,
  });

  final int productId;
  final String name;
  final ProductUnit unit;
  final int totalQty;
  final int totalPaise;
  final String? imagePath;
}

/// Bill row shown in [ReportsScreen] for drilling into [BillDetailScreen].
class ReportBillEntry {
  const ReportBillEntry({
    required this.id,
    required this.billNo,
    required this.createdAt,
    required this.totalPaise,
    required this.status,
    this.customerName,
  });

  final int id;
  final String billNo;
  final String createdAt;
  final int totalPaise;
  final String status;
  final String? customerName;

  bool get isCancelled => status == 'cancelled';
}

/// Complete aggregated report snapshot for a [ReportDateRange] (`F16`).
class SalesReportSummary {
  const SalesReportSummary({
    required this.range,
    this.finalSalesPaise = 0,
    this.finalBillCount = 0,
    this.cancelledBillCount = 0,
    this.cancelledTotalPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
    this.khataRepaymentsCashPaise = 0,
    this.khataRepaymentsUpiPaise = 0,
    this.topItems = const <TopSoldItem>[],
    this.bills = const <ReportBillEntry>[],
    this.marginSummary = const MarginSummary(),
  });

  final ReportDateRange range;
  final int finalSalesPaise;
  final int finalBillCount;
  final int cancelledBillCount;
  final int cancelledTotalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final int khataRepaymentsCashPaise;
  final int khataRepaymentsUpiPaise;
  final List<TopSoldItem> topItems;
  final List<ReportBillEntry> bills;
  final MarginSummary marginSummary;

  int get totalKhataRepaymentsPaise =>
      khataRepaymentsCashPaise + khataRepaymentsUpiPaise;
}

/// Queries SQLite sales totals, tender splits, top items, and bill lists via Drift (`F16`).
class ReportsRepository {
  ReportsRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  /// Resolves a [ReportPreset] against the injected [clock].
  ReportDateRange resolvePreset(ReportPreset preset) =>
      ReportDateRange.forPreset(preset, clock.now());

  /// Watches aggregated sales metrics reactively whenever bills, items,
  /// payments, or khata entries change.
  Stream<SalesReportSummary> watchSummary(ReportDateRange range) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.billItems,
            db.payments,
            db.khataEntries,
            db.products,
            db.customers,
          },
        )
        .watch()
        .asyncMap((_) => fetchSummary(range));
  }

  /// Fetches a consistent snapshot of sales totals, tender split, and top items.
  Future<SalesReportSummary> fetchSummary(ReportDateRange range) async {
    final start = range.startPrefix;
    final end = range.endExclusivePrefix;
    final dateVars = <Variable<Object>>[
      Variable.withString(start),
      Variable.withString(end),
    ];

    final totalsRow = await db
        .customSelect(
          'SELECT '
          "COALESCE(SUM(CASE WHEN status = 'final' THEN total_paise ELSE 0 END), 0) AS final_sales, "
          "COALESCE(SUM(CASE WHEN status = 'final' THEN 1 ELSE 0 END), 0) AS final_count, "
          "COALESCE(SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END), 0) AS cancelled_count, "
          "COALESCE(SUM(CASE WHEN status = 'cancelled' THEN total_paise ELSE 0 END), 0) AS cancelled_total "
          'FROM bills '
          'WHERE created_at >= ? AND created_at < ?;',
          variables: dateVars,
        )
        .getSingle();

    final tenderPaymentRow = await db
        .customSelect(
          'SELECT '
          "COALESCE(SUM(CASE WHEN p.method = 'cash' THEN p.amount_paise ELSE 0 END), 0) AS cash_paise, "
          "COALESCE(SUM(CASE WHEN p.method = 'upi' THEN p.amount_paise ELSE 0 END), 0) AS upi_paise "
          'FROM payments p '
          'INNER JOIN bills b ON b.id = p.bill_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: dateVars,
        )
        .getSingle();

    final khataCreditRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(k.amount_paise), 0) AS khata_paise '
          'FROM khata_entries k '
          'INNER JOIN bills b ON b.id = k.bill_id '
          "WHERE b.status = 'final' AND k.amount_paise > 0 "
          'AND b.created_at >= ? AND b.created_at < ?;',
          variables: dateVars,
        )
        .getSingle();

    final repaymentRow = await db
        .customSelect(
          'SELECT '
          "COALESCE(SUM(CASE WHEN p.method = 'cash' THEN p.amount_paise ELSE 0 END), 0) AS repay_cash, "
          "COALESCE(SUM(CASE WHEN p.method = 'upi' THEN p.amount_paise ELSE 0 END), 0) AS repay_upi "
          'FROM payments p '
          'INNER JOIN khata_entries k ON k.payment_id = p.id '
          'WHERE p.bill_id IS NULL AND p.paid_at >= ? AND p.paid_at < ?;',
          variables: dateVars,
        )
        .getSingle();

    final topItemRows = await db
        .customSelect(
          'SELECT bi.product_id AS product_id, '
          'MAX(bi.name_snapshot) AS item_name, '
          "COALESCE(p.unit, 'piece') AS unit, "
          'p.image_path AS image_path, '
          'COALESCE(SUM(bi.qty), 0) AS total_qty, '
          'COALESCE(SUM(bi.line_total_paise), 0) AS total_paise '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          'LEFT JOIN products p ON p.id = bi.product_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ? "
          'GROUP BY bi.product_id '
          'ORDER BY total_paise DESC, total_qty DESC, bi.product_id ASC '
          'LIMIT 10;',
          variables: dateVars,
        )
        .get();

    final billRows = await db
        .customSelect(
          'SELECT b.id AS id, '
          'b.bill_no AS bill_no, '
          'b.created_at AS created_at, '
          'b.total_paise AS total_paise, '
          'b.status AS status, '
          'c.name AS customer_name '
          'FROM bills b '
          'LEFT JOIN customers c ON c.id = b.customer_id '
          'WHERE b.created_at >= ? AND b.created_at < ? '
          'ORDER BY b.created_at DESC, b.id DESC '
          'LIMIT 50;',
          variables: dateVars,
        )
        .get();

    final marginLineRows = await db
        .customSelect(
          'SELECT bi.product_id AS product_id, '
          'bi.name_snapshot AS item_name, '
          "COALESCE(p.unit, 'piece') AS unit, "
          'bi.qty AS qty, '
          'bi.line_total_paise AS line_total_paise, '
          'p.cost_paise AS cost_paise '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          'LEFT JOIN products p ON p.id = bi.product_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: dateVars,
        )
        .get();

    final marginInputs = marginLineRows.map((QueryRow row) {
      return SoldLineCostInput(
        productId: row.read<int>('product_id'),
        productName: row.read<String>('item_name'),
        unit: ProductUnit.fromDbValue(row.read<String>('unit')),
        qty: row.read<int>('qty'),
        revenuePaise: row.read<int>('line_total_paise'),
        unitCostPaise: row.readNullable<int>('cost_paise'),
      );
    }).toList(growable: false);

    final topItems = topItemRows.map((QueryRow row) {
      return TopSoldItem(
        productId: row.read<int>('product_id'),
        name: row.read<String>('item_name'),
        unit: ProductUnit.fromDbValue(row.read<String>('unit')),
        totalQty: row.read<int>('total_qty'),
        totalPaise: row.read<int>('total_paise'),
        imagePath: row.readNullable<String>('image_path'),
      );
    }).toList(growable: false);

    final bills = billRows.map((QueryRow row) {
      return ReportBillEntry(
        id: row.read<int>('id'),
        billNo: row.read<String>('bill_no'),
        createdAt: row.read<String>('created_at'),
        totalPaise: row.read<int>('total_paise'),
        status: row.read<String>('status'),
        customerName: row.readNullable<String>('customer_name'),
      );
    }).toList(growable: false);

    return SalesReportSummary(
      range: range,
      finalSalesPaise: totalsRow.read<int>('final_sales'),
      finalBillCount: totalsRow.read<int>('final_count'),
      cancelledBillCount: totalsRow.read<int>('cancelled_count'),
      cancelledTotalPaise: totalsRow.read<int>('cancelled_total'),
      cashPaise: tenderPaymentRow.read<int>('cash_paise'),
      upiPaise: tenderPaymentRow.read<int>('upi_paise'),
      khataPaise: khataCreditRow.read<int>('khata_paise'),
      khataRepaymentsCashPaise: repaymentRow.read<int>('repay_cash'),
      khataRepaymentsUpiPaise: repaymentRow.read<int>('repay_upi'),
      topItems: topItems,
      bills: bills,
      marginSummary: MarginCalculator.compute(marginInputs),
    );
  }

  /// Loads finalized bill line items in [range] for optional HSN GST reporting.
  Future<List<GstOutwardLineInput>> fetchOutwardGstLines(
    ReportDateRange range,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT bi.product_id AS product_id, bi.line_total_paise AS line_total_paise '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: <Variable<Object>>[
            Variable.withString(range.startPrefix),
            Variable.withString(range.endExclusivePrefix),
          ],
        )
        .get();
    return rows
        .map(
          (QueryRow r) => GstOutwardLineInput(
            productId: r.read<int>('product_id'),
            amountPaise: r.read<int>('line_total_paise'),
          ),
        )
        .toList(growable: false);
  }

  /// Watches per-cashier sales, basket size, bills/hr, and cash-drawer variance
  /// reactively across bills, payments, khata, staff profiles, and shifts (`Phase 127`).
  Stream<StaffPerformanceSummary> watchStaffPerformance(
    ReportDateRange range, {
    StaffMetricsSortBy sortBy = StaffMetricsSortBy.salesDesc,
  }) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.payments,
            db.khataEntries,
            db.staffProfiles,
            db.cashShifts,
          },
        )
        .watch()
        .asyncMap((_) => fetchStaffPerformance(range, sortBy: sortBy));
  }

  /// Queries SQLite for staff profiles, date-filtered bills with tender splits,
  /// and overlapping cash-drawer shifts, aggregating purely in integer paise (`Phase 127`).
  Future<StaffPerformanceSummary> fetchStaffPerformance(
    ReportDateRange range, {
    StaffMetricsSortBy sortBy = StaffMetricsSortBy.salesDesc,
  }) async {
    final start = range.startPrefix;
    final end = range.endExclusivePrefix;

    final staffRows = await (db.select(db.staffProfiles)
          ..orderBy(<OrderingTerm Function($StaffProfilesTable)>[
            ($StaffProfilesTable t) => OrderingTerm.desc(t.active),
            ($StaffProfilesTable t) => OrderingTerm.asc(t.name),
          ]))
        .get();

    final staffInputs = staffRows
        .map(
          (StaffProfileRow s) => StaffMemberInput(
            id: s.id,
            name: s.name,
            role: StaffRole.fromDbValue(s.role),
            active: s.active,
          ),
        )
        .toList(growable: false);

    final billRows = await db
        .customSelect(
          'SELECT b.id AS id, '
          'b.staff_id AS staff_id, '
          'b.created_at AS created_at, '
          'b.status AS status, '
          'b.total_paise AS total_paise, '
          'b.discount_paise AS discount_paise, '
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'cash'), 0) AS cash_paise, "
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'upi'), 0) AS upi_paise, "
          'COALESCE((SELECT SUM(k.amount_paise) FROM khata_entries k '
          'WHERE k.bill_id = b.id AND k.amount_paise > 0), 0) AS khata_paise '
          'FROM bills b '
          'WHERE b.created_at >= ? AND b.created_at < ? '
          'ORDER BY b.created_at DESC, b.id DESC;',
          variables: <Variable<Object>>[
            Variable.withString(start),
            Variable.withString(end),
          ],
        )
        .get();

    final billInputs = billRows
        .map(
          (QueryRow r) => StaffBillMetricInput(
            billId: r.read<int>('id'),
            staffId: r.readNullable<int>('staff_id'),
            createdAtIso: r.read<String>('created_at'),
            status: r.read<String>('status'),
            totalPaise: r.read<int>('total_paise'),
            discountPaise: r.read<int>('discount_paise'),
            cashPaise: r.read<int>('cash_paise'),
            upiPaise: r.read<int>('upi_paise'),
            khataPaise: r.read<int>('khata_paise'),
          ),
        )
        .toList(growable: false);

    final shiftRows = await db
        .customSelect(
          'SELECT s.id AS id, '
          's.shift_no AS shift_no, '
          's.staff_id AS staff_id, '
          's.staff_name_snapshot AS staff_name_snapshot, '
          's.status AS status, '
          's.opened_at AS opened_at, '
          's.closed_at AS closed_at, '
          's.opening_cash_paise AS opening_cash_paise, '
          's.cash_out_paise AS cash_out_paise, '
          's.expected_cash_paise AS expected_cash_paise, '
          's.counted_cash_paise AS counted_cash_paise, '
          's.variance_paise AS variance_paise, '
          's.handover_to_name_snapshot AS handover_to_name_snapshot '
          'FROM cash_shifts s '
          'WHERE s.opened_at < ? AND (s.closed_at IS NULL OR s.closed_at >= ?) '
          'ORDER BY s.opened_at DESC, s.id DESC;',
          variables: <Variable<Object>>[
            Variable.withString(end),
            Variable.withString(start),
          ],
        )
        .get();

    final shiftInputs = shiftRows
        .map(
          (QueryRow r) => StaffShiftMetricInput(
            shiftId: r.read<int>('id'),
            shiftNo: r.read<String>('shift_no'),
            staffId: r.readNullable<int>('staff_id'),
            staffNameSnapshot: r.read<String>('staff_name_snapshot'),
            status: ShiftStatus.fromDbValue(r.read<String>('status')),
            openedAtIso: r.read<String>('opened_at'),
            closedAtIso: r.readNullable<String>('closed_at'),
            openingCashPaise: r.read<int>('opening_cash_paise'),
            cashOutPaise: r.read<int>('cash_out_paise'),
            expectedCashPaise: r.readNullable<int>('expected_cash_paise'),
            countedCashPaise: r.readNullable<int>('counted_cash_paise'),
            variancePaise: r.readNullable<int>('variance_paise'),
            handoverToNameSnapshot:
                r.readNullable<String>('handover_to_name_snapshot'),
          ),
        )
        .toList(growable: false);

    return StaffMetricsCalculator.compute(
      staff: staffInputs,
      bills: billInputs,
      shifts: shiftInputs,
      referenceNow: clock.now(),
      sortBy: sortBy,
    );
  }

  /// Watches balanced double-entry postings for Cash, Bank/UPI, Khata, and
  /// Payables reactively over [range] (`Phase 131`).
  Stream<LedgerBookSummary> watchCashBankBook(ReportDateRange range) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.payments,
            db.khataEntries,
            db.salesReturns,
            db.shopExpenses,
            db.vendorLedgerEntries,
            db.dayClosings,
            db.suppliers,
            db.customers,
            db.loyaltyEntries,
            db.storeCreditEntries,
            db.containerDepositEntries,
          },
        )
        .watch()
        .asyncMap((_) => fetchCashBankBook(range));
  }

  /// Builds balanced integer-paise double-entry journal postings and trial
  /// balance across bills, repayments, returns, expenses, and vendor ledger
  /// within [range] (`Phase 131`).
  Future<LedgerBookSummary> fetchCashBankBook(ReportDateRange range) async {
    final start = range.startPrefix;
    final end = range.endExclusivePrefix;
    final tsVars = <Variable<Object>>[
      Variable.withString(start),
      Variable.withString(end),
    ];

    final loyaltyTableRows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('loyalty_entries', 'store_credit_entries');",
        )
        .get();
    final hasLoyaltyTables = loyaltyTableRows.length == 2;
    final loyaltySelectSql = hasLoyaltyTables
        ? 'COALESCE((SELECT SUM(-le.paise_equivalent) FROM loyalty_entries le '
            "WHERE le.bill_id = b.id AND le.entry_type = 'redeem'), 0) AS loyalty_redeemed_paise, "
            'COALESCE((SELECT SUM(-sc.signed_paise) FROM store_credit_entries sc '
            "WHERE sc.bill_id = b.id AND sc.entry_type = 'redeem'), 0) AS store_credit_redeemed_paise, "
        : '0 AS loyalty_redeemed_paise, 0 AS store_credit_redeemed_paise, ';

    final depositTableRows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name = 'container_deposit_entries';",
        )
        .get();
    final hasDepositTable = depositTableRows.isNotEmpty;
    final depositSelectSql = hasDepositTable
        ? 'COALESCE((SELECT SUM(d.signed_liability_paise) FROM container_deposit_entries d '
            "WHERE d.bill_id = b.id AND d.event_type = 'issue'), 0) AS deposit_paise, "
        : '0 AS deposit_paise, ';

    final saleRows = await db
        .customSelect(
          'SELECT b.id AS id, b.bill_no AS bill_no, b.created_at AS created_at, '
          'b.total_paise AS total_paise, '
          '$loyaltySelectSql'
          '$depositSelectSql'
          'c.name AS customer_name, '
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'cash'), 0) AS cash_paise, "
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'upi'), 0) AS upi_paise, "
          'COALESCE((SELECT SUM(k.amount_paise) FROM khata_entries k '
          'WHERE k.bill_id = b.id AND k.amount_paise > 0), 0) AS khata_paise '
          'FROM bills b '
          'LEFT JOIN customers c ON c.id = b.customer_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ? "
          'ORDER BY b.created_at DESC, b.id DESC;',
          variables: tsVars,
        )
        .get();

    final sales = saleRows
        .map(
          (QueryRow r) => LedgerSaleInput(
            billId: r.read<int>('id'),
            billNo: r.read<String>('bill_no'),
            createdAtIso: r.read<String>('created_at'),
            totalPaise: r.read<int>('total_paise'),
            cashPaise: r.read<int>('cash_paise'),
            upiPaise: r.read<int>('upi_paise'),
            khataPaise: r.read<int>('khata_paise'),
            loyaltyPaise: r.read<int>('loyalty_redeemed_paise'),
            storeCreditPaise: r.read<int>('store_credit_redeemed_paise'),
            depositPaise: r.read<int>('deposit_paise'),
            customerName: r.readNullable<String>('customer_name'),
          ),
        )
        .toList(growable: false);

    final repayRows = await db
        .customSelect(
          'SELECT p.id AS id, p.paid_at AS paid_at, p.method AS method, '
          'p.amount_paise AS amount_paise, c.name AS customer_name '
          'FROM payments p '
          'INNER JOIN khata_entries k ON k.payment_id = p.id '
          'LEFT JOIN customers c ON c.id = p.customer_id '
          'WHERE p.bill_id IS NULL AND p.paid_at >= ? AND p.paid_at < ? '
          'ORDER BY p.paid_at DESC, p.id DESC;',
          variables: tsVars,
        )
        .get();

    final repays = repayRows
        .map(
          (QueryRow r) => LedgerKhataRepaymentInput(
            paymentId: r.read<int>('id'),
            paidAtIso: r.read<String>('paid_at'),
            method: r.read<String>('method'),
            amountPaise: r.read<int>('amount_paise'),
            customerName: r.readNullable<String>('customer_name'),
          ),
        )
        .toList(growable: false);

    final storeCreditAdvances = <LedgerStoreCreditAdvanceInput>[];
    if (hasLoyaltyTables) {
      final scAdvanceRows = await db
          .customSelect(
            'SELECT p.id AS id, p.paid_at AS paid_at, p.method AS method, '
            'p.amount_paise AS amount_paise, c.name AS customer_name '
            'FROM store_credit_entries sc '
            'INNER JOIN payments p ON p.id = sc.payment_id '
            'LEFT JOIN customers c ON c.id = sc.customer_id '
            "WHERE sc.entry_type = 'issue_advance' "
            'AND p.paid_at >= ? AND p.paid_at < ? '
            'ORDER BY p.paid_at DESC, p.id DESC;',
            variables: tsVars,
          )
          .get();
      for (final r in scAdvanceRows) {
        storeCreditAdvances.add(
          LedgerStoreCreditAdvanceInput(
            paymentId: r.read<int>('id'),
            paidAtIso: r.read<String>('paid_at'),
            method: r.read<String>('method'),
            amountPaise: r.read<int>('amount_paise'),
            customerName: r.readNullable<String>('customer_name'),
          ),
        );
      }
    }

    final depositEvents = <LedgerDepositEventInput>[];
    if (hasDepositTable) {
      final depRows = await db
          .customSelect(
            'SELECT d.id, d.created_at, d.event_type, d.signed_liability_paise, '
            'd.settlement_method, d.container_label, c.name AS customer_name '
            'FROM container_deposit_entries d '
            'LEFT JOIN customers c ON c.id = d.customer_id '
            'WHERE d.bill_id IS NULL '
            "AND d.event_type != 'exchange' "
            'AND d.created_at >= ? AND d.created_at < ? '
            'ORDER BY d.created_at DESC, d.id DESC;',
            variables: tsVars,
          )
          .get();
      for (final r in depRows) {
        final signedPaise = r.read<int>('signed_liability_paise');
        final absPaise = signedPaise.abs();
        if (absPaise <= 0) continue;
        final id = r.read<int>('id');
        depositEvents.add(
          LedgerDepositEventInput(
            voucherNo: 'DEP-$id',
            entryTimestamp: r.read<String>('created_at'),
            eventType: ContainerDepositEventType.fromDbValue(
              r.read<String>('event_type'),
            ),
            amountPaise: absPaise,
            settlementMethod: DepositSettlementMethod.fromDbValue(
              r.readNullable<String>('settlement_method'),
            ),
            containerLabel: r.readNullable<String>('container_label'),
            customerName: r.readNullable<String>('customer_name'),
          ),
        );
      }
    }

    final returnRows = await db
        .customSelect(
          'SELECT id, credit_note_no, created_at, refund_method, '
          'cash_refund_paise, upi_refund_paise, khata_credit_paise, total_refund_paise '
          'FROM sales_returns '
          'WHERE created_at >= ? AND created_at < ? '
          'ORDER BY created_at DESC, id DESC;',
          variables: tsVars,
        )
        .get();

    final salesReturns = returnRows
        .map(
          (QueryRow r) => LedgerSalesReturnInput(
            returnId: r.read<int>('id'),
            creditNoteNo: r.read<String>('credit_note_no'),
            createdAtIso: r.read<String>('created_at'),
            refundMethod: ReturnRefundMethod.fromDbValue(
              r.read<String>('refund_method'),
            ),
            cashRefundPaise: r.read<int>('cash_refund_paise'),
            upiRefundPaise: r.read<int>('upi_refund_paise'),
            khataCreditPaise: r.read<int>('khata_credit_paise'),
            totalRefundPaise: r.read<int>('total_refund_paise'),
          ),
        )
        .toList(growable: false);

    final expenseRows = await db
        .customSelect(
          'SELECT id, expense_no, business_date, category, payment_mode, amount_paise, paid_to '
          'FROM shop_expenses '
          "WHERE status = 'posted' AND business_date >= ? AND business_date < ? "
          'ORDER BY business_date DESC, id DESC;',
          variables: tsVars,
        )
        .get();

    final expenses = expenseRows
        .map(
          (QueryRow r) => LedgerExpenseInput(
            expenseId: r.read<int>('id'),
            expenseNo: r.read<String>('expense_no'),
            entryTimestamp: '${r.read<String>('business_date')}T23:59:00',
            category: ExpenseCategory.fromDbValue(r.read<String>('category')),
            paymentMode: ExpensePaymentMode.fromDbValue(
              r.read<String>('payment_mode'),
            ),
            amountPaise: r.read<int>('amount_paise'),
            paidTo: r.readNullable<String>('paid_to'),
          ),
        )
        .toList(growable: false);

    final vendorRows = await db
        .customSelect(
          'SELECT v.id AS id, v.voucher_no AS voucher_no, s.name AS supplier_name, '
          'v.entry_type AS entry_type, v.signed_amount_paise AS signed_amount_paise, '
          'v.payment_method AS payment_method, v.invoice_ref AS invoice_ref, '
          'v.entry_date AS entry_date '
          'FROM vendor_ledger_entries v '
          'INNER JOIN suppliers s ON s.id = v.supplier_id '
          'WHERE v.entry_date >= ? AND v.entry_date < ? '
          'ORDER BY v.entry_date DESC, v.id DESC;',
          variables: tsVars,
        )
        .get();

    final vendorEntries = vendorRows
        .map((QueryRow r) {
          final rawPay = r.readNullable<String>('payment_method');
          return LedgerVendorEntryInput(
            entryId: r.read<int>('id'),
            voucherNo: r.read<String>('voucher_no'),
            supplierName: r.read<String>('supplier_name'),
            entryType: VendorLedgerEntryType.fromDbValue(
              r.read<String>('entry_type'),
            ),
            signedAmountPaise: r.read<int>('signed_amount_paise'),
            paymentMethod: rawPay == null
                ? null
                : VendorPaymentMethod.fromDbValue(rawPay),
            invoiceRef: r.readNullable<String>('invoice_ref'),
            entryDateIso: '${r.read<String>('entry_date')}T23:59:00',
          );
        })
        .toList(growable: false);

    final latestClosing = await (db.select(db.dayClosings)
          ..where(
            ($DayClosingsTable t) =>
                t.businessDate.isBiggerOrEqualValue(start) &
                t.businessDate.isSmallerThanValue(end),
          )
          ..orderBy(<OrderingTerm Function($DayClosingsTable)>[
            ($DayClosingsTable t) => OrderingTerm.desc(t.businessDate),
          ])
          ..limit(1))
        .getSingleOrNull();

    return LedgerEngine.buildBook(
      sales: sales,
      khataRepayments: repays,
      storeCreditAdvances: storeCreditAdvances,
      depositEvents: depositEvents,
      salesReturns: salesReturns,
      expenses: expenses,
      vendorEntries: vendorEntries,
      latestClosingCountedCashPaise: latestClosing?.countedCashPaise,
      latestClosingDate: latestClosing?.businessDate,
    );
  }

  /// Watches integer-paise P&L & Cashflow reactively over [query] (`Phase 132`).
  Stream<PnlSummary> watchPnlSummary(PnlReportQuery query) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.billItems,
            db.products,
            db.payments,
            db.khataEntries,
            db.salesReturns,
            db.salesReturnItems,
            db.shopExpenses,
            db.vendorLedgerEntries,
            db.stockWriteoffs,
          },
        )
        .watch()
        .asyncMap((_) => fetchPnlSummary(query));
  }

  /// Fetches SQLite sales, discounts, returns, line COGS, returned COGS,
  /// operating expenses, vendor payments, and write-offs strictly in paise (`Phase 132`).
  Future<PnlSummary> fetchPnlSummary(PnlReportQuery query) async {
    final start = query.range.startPrefix;
    final end = query.range.endExclusivePrefix;
    final tsVars = <Variable<Object>>[
      Variable.withString(start),
      Variable.withString(end),
    ];

    final saleRows = await db
        .customSelect(
          'SELECT b.id AS id, b.created_at AS created_at, '
          'b.subtotal_paise AS subtotal_paise, b.discount_paise AS discount_paise, '
          'b.misc_charges_paise AS misc_charges_paise, b.round_off_paise AS round_off_paise, '
          'b.total_paise AS total_paise, '
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'cash'), 0) AS cash_paise, "
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'upi'), 0) AS upi_paise, "
          'COALESCE((SELECT SUM(k.amount_paise) FROM khata_entries k '
          'WHERE k.bill_id = b.id AND k.amount_paise > 0), 0) AS khata_paise '
          'FROM bills b '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: tsVars,
        )
        .get();

    final sales = saleRows
        .map(
          (QueryRow r) => PnlSaleBillInput(
            billId: r.read<int>('id'),
            createdAtIso: r.read<String>('created_at'),
            subtotalPaise: r.read<int>('subtotal_paise'),
            discountPaise: r.read<int>('discount_paise'),
            miscChargesPaise: r.read<int>('misc_charges_paise'),
            roundOffPaise: r.read<int>('round_off_paise'),
            totalPaise: r.read<int>('total_paise'),
            cashPaise: r.read<int>('cash_paise'),
            upiPaise: r.read<int>('upi_paise'),
            khataPaise: r.read<int>('khata_paise'),
          ),
        )
        .toList(growable: false);

    final soldLineRows = await db
        .customSelect(
          'SELECT b.created_at AS created_at, bi.product_id AS product_id, '
          "COALESCE(p.unit, 'piece') AS unit, bi.qty AS qty, "
          'bi.line_total_paise AS line_total_paise, p.cost_paise AS cost_paise '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          'LEFT JOIN products p ON p.id = bi.product_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: tsVars,
        )
        .get();

    final soldLines = soldLineRows
        .map(
          (QueryRow r) => PnlSoldLineCostInput(
            createdAtIso: r.read<String>('created_at'),
            productId: r.read<int>('product_id'),
            unit: ProductUnit.fromDbValue(r.read<String>('unit')),
            qty: r.read<int>('qty'),
            lineTotalPaise: r.read<int>('line_total_paise'),
            unitCostPaise: r.readNullable<int>('cost_paise'),
          ),
        )
        .toList(growable: false);

    final returnRows = await db
        .customSelect(
          'SELECT created_at, total_refund_paise, cash_refund_paise, '
          'upi_refund_paise, khata_credit_paise '
          'FROM sales_returns '
          'WHERE created_at >= ? AND created_at < ?;',
          variables: tsVars,
        )
        .get();

    final salesReturns = returnRows
        .map(
          (QueryRow r) => PnlSalesReturnInput(
            createdAtIso: r.read<String>('created_at'),
            totalRefundPaise: r.read<int>('total_refund_paise'),
            cashRefundPaise: r.read<int>('cash_refund_paise'),
            upiRefundPaise: r.read<int>('upi_refund_paise'),
            khataCreditPaise: r.read<int>('khata_credit_paise'),
          ),
        )
        .toList(growable: false);

    final returnLineRows = await db
        .customSelect(
          'SELECT sr.created_at AS created_at, sri.qty_returned AS qty_returned, '
          "COALESCE(p.unit, 'piece') AS unit, p.cost_paise AS cost_paise "
          'FROM sales_return_items sri '
          'INNER JOIN sales_returns sr ON sr.id = sri.sales_return_id '
          'LEFT JOIN products p ON p.id = sri.product_id '
          'WHERE sr.created_at >= ? AND sr.created_at < ?;',
          variables: tsVars,
        )
        .get();

    final returnedLines = returnLineRows
        .map(
          (QueryRow r) => PnlReturnedLineCostInput(
            createdAtIso: r.read<String>('created_at'),
            unit: ProductUnit.fromDbValue(r.read<String>('unit')),
            qtyReturned: r.read<int>('qty_returned'),
            unitCostPaise: r.readNullable<int>('cost_paise'),
          ),
        )
        .toList(growable: false);

    final repayRows = await db
        .customSelect(
          'SELECT p.paid_at, p.method, p.amount_paise '
          'FROM payments p '
          'INNER JOIN khata_entries k ON k.payment_id = p.id '
          'WHERE p.bill_id IS NULL AND p.paid_at >= ? AND p.paid_at < ?;',
          variables: tsVars,
        )
        .get();

    final khataRepayments = repayRows
        .map(
          (QueryRow r) => PnlKhataRepaymentInput(
            paidAtIso: r.read<String>('paid_at'),
            method: r.read<String>('method'),
            amountPaise: r.read<int>('amount_paise'),
          ),
        )
        .toList(growable: false);

    final expenseRows = await db
        .customSelect(
          'SELECT business_date, category, payment_mode, amount_paise '
          'FROM shop_expenses '
          "WHERE status = 'posted' AND business_date >= ? AND business_date < ?;",
          variables: tsVars,
        )
        .get();

    final expenses = expenseRows
        .map(
          (QueryRow r) => PnlExpenseInput(
            businessDate: r.read<String>('business_date'),
            category: ExpenseCategory.fromDbValue(r.read<String>('category')),
            paymentMode: ExpensePaymentMode.fromDbValue(
              r.read<String>('payment_mode'),
            ),
            amountPaise: r.read<int>('amount_paise'),
          ),
        )
        .toList(growable: false);

    final vendorPayRows = await db
        .customSelect(
          'SELECT entry_date, payment_method, ABS(signed_amount_paise) AS pay_paise '
          'FROM vendor_ledger_entries '
          "WHERE entry_type = 'payment' AND entry_date >= ? AND entry_date < ?;",
          variables: tsVars,
        )
        .get();

    final vendorPayments = vendorPayRows
        .map(
          (QueryRow r) => PnlVendorPaymentInput(
            entryDate: r.read<String>('entry_date'),
            paymentMethod: VendorPaymentMethod.fromDbValue(
              r.readNullable<String>('payment_method') ?? 'cash',
            ),
            amountPaise: r.read<int>('pay_paise'),
          ),
        )
        .toList(growable: false);

    final writeoffRows = await db
        .customSelect(
          'SELECT created_at, net_loss_paise '
          'FROM stock_writeoffs '
          'WHERE created_at >= ? AND created_at < ?;',
          variables: tsVars,
        )
        .get();

    final writeoffs = writeoffRows
        .map(
          (QueryRow r) => PnlWriteoffInput(
            createdAtIso: r.read<String>('created_at'),
            netLossPaise: r.read<int>('net_loss_paise'),
          ),
        )
        .toList(growable: false);

    return PnlCalculator.compute(
      granularity: query.granularity,
      sales: sales,
      soldLines: soldLines,
      salesReturns: salesReturns,
      returnedLines: returnedLines,
      khataRepayments: khataRepayments,
      expenses: expenses,
      vendorPayments: vendorPayments,
      writeoffs: writeoffs,
    );
  }

  /// Watches smart WMA reorder recommendations reactively across inventory,
  /// sales, returns, and supplier purchases (`Phase 161`).
  Stream<ReorderPlanSummary> watchReorderPlan(ReorderPlanQuery query) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.products,
            db.bills,
            db.billItems,
            db.salesReturns,
            db.salesReturnItems,
            db.stockMovements,
            db.purchaseEntries,
            db.suppliers,
          },
        )
        .watch()
        .asyncMap((_) => fetchReorderPlan(query));
  }

  /// Fetches and computes a deterministic replenishment plan for [query].
  Future<ReorderPlanSummary> fetchReorderPlan(ReorderPlanQuery query) async {
    final inputs = await fetchReorderInputs(lookbackDays: query.lookbackDays);
    return ReorderForecaster.buildPlan(
      inputs: inputs,
      policy: query.toPolicy(),
      budgetCeilingPaise: query.budgetCeilingPaise,
    );
  }

  /// Builds daily net sales and reconstructed stockout series per active SKU.
  Future<List<SkuForecastInput>> fetchReorderInputs({
    int lookbackDays = 28,
  }) async {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDate = DateTime(
      today.year,
      today.month,
      today.day - (lookbackDays - 1),
    );
    final endExclusiveDate = DateTime(today.year, today.month, today.day + 1);
    final startPrefix = AppDates.formatBusinessDate(startDate);
    final endExclusivePrefix = AppDates.formatBusinessDate(endExclusiveDate);

    final productRows = await db
        .customSelect(
          'SELECT id, name, local_name, unit, price_paise, cost_paise, '
          'stock_qty, low_stock_qty '
          'FROM products WHERE active = 1 '
          'ORDER BY LOWER(name) ASC, id ASC;',
        )
        .get();
    if (productRows.isEmpty) {
      return const <SkuForecastInput>[];
    }

    // Resolve each product's primary supplier (most recent non-null supplier purchase)
    // and latest known purchase cost as fallback when cost_paise is null.
    final purchaseSupplierRows = await db
        .customSelect(
          'SELECT pe.product_id, pe.supplier_id, pe.cost_paise, '
          's.name AS supplier_name, s.phone AS supplier_phone '
          'FROM purchase_entries pe '
          'LEFT JOIN suppliers s ON s.id = pe.supplier_id '
          'ORDER BY pe.created_at DESC, pe.id DESC;',
        )
        .get();

    final primarySupplierByProduct = <int,
        ({int? supplierId, String? name, String? phone})>{};
    final latestCostByProduct = <int, int>{};
    for (final row in purchaseSupplierRows) {
      final pid = row.read<int>('product_id');
      latestCostByProduct.putIfAbsent(pid, () => row.read<int>('cost_paise'));
      final sid = row.readNullable<int>('supplier_id');
      if (sid != null) {
        primarySupplierByProduct.putIfAbsent(
          pid,
          () => (
            supplierId: sid,
            name: row.readNullable<String>('supplier_name'),
            phone: row.readNullable<String>('supplier_phone'),
          ),
        );
      }
    }

    final windowVars = <Variable<Object>>[
      Variable.withString(startPrefix),
      Variable.withString(endExclusivePrefix),
    ];

    final grossSoldRows = await db
        .customSelect(
          'SELECT bi.product_id, substr(b.created_at, 1, 10) AS bdate, '
          'COALESCE(SUM(bi.qty), 0) AS qty_sold '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ? "
          'GROUP BY bi.product_id, bdate;',
          variables: windowVars,
        )
        .get();

    final returnedRows = await db
        .customSelect(
          'SELECT sri.product_id, substr(sr.created_at, 1, 10) AS bdate, '
          'COALESCE(SUM(sri.qty_returned), 0) AS qty_ret '
          'FROM sales_return_items sri '
          'INNER JOIN sales_returns sr ON sr.id = sri.sales_return_id '
          'WHERE sr.created_at >= ? AND sr.created_at < ? '
          'GROUP BY sri.product_id, bdate;',
          variables: windowVars,
        )
        .get();

    final netSoldByProductDate = <int, Map<String, int>>{};
    for (final row in grossSoldRows) {
      final pid = row.read<int>('product_id');
      final bdate = row.read<String>('bdate');
      final qty = row.read<int>('qty_sold');
      netSoldByProductDate.putIfAbsent(pid, () => <String, int>{})[bdate] = qty;
    }
    for (final row in returnedRows) {
      final pid = row.read<int>('product_id');
      final bdate = row.read<String>('bdate');
      final ret = row.read<int>('qty_ret');
      final map = netSoldByProductDate.putIfAbsent(pid, () => <String, int>{});
      map[bdate] = math.max(0, (map[bdate] ?? 0) - ret);
    }

    // Read daily stock movement deltas from startDate onwards to reconstruct
    // accurate historical end-of-day stock for stockout detection.
    final movementRows = await db
        .customSelect(
          'SELECT product_id, substr(created_at, 1, 10) AS bdate, '
          'COALESCE(SUM(qty_change), 0) AS net_delta '
          'FROM stock_movements '
          'WHERE created_at >= ? '
          'GROUP BY product_id, bdate;',
          variables: <Variable<Object>>[Variable.withString(startPrefix)],
        )
        .get();

    final deltaByProductDate = <int, Map<String, int>>{};
    final postWindowDeltaByProduct = <int, int>{};
    for (final row in movementRows) {
      final pid = row.read<int>('product_id');
      final bdate = row.read<String>('bdate');
      final delta = row.read<int>('net_delta');
      if (bdate.compareTo(endExclusivePrefix) >= 0) {
        postWindowDeltaByProduct[pid] =
            (postWindowDeltaByProduct[pid] ?? 0) + delta;
      } else {
        deltaByProductDate.putIfAbsent(pid, () => <String, int>{})[bdate] = delta;
      }
    }

    final calendarDates = List<String>.generate(
      lookbackDays,
      (int idx) => AppDates.formatBusinessDate(
        DateTime(startDate.year, startDate.month, startDate.day + idx),
      ),
      growable: false,
    );

    final inputs = <SkuForecastInput>[];
    for (final p in productRows) {
      final pid = p.read<int>('id');
      final unit = ProductUnit.fromDbValue(p.read<String>('unit'));
      final currentStock = p.read<int>('stock_qty');
      final soldMap = netSoldByProductDate[pid] ?? const <String, int>{};
      final deltaMap = deltaByProductDate[pid] ?? const <String, int>{};

      // Anchor end-of-day stock on `today` excluding any movements dated after `today`.
      var runningEodStock = currentStock - (postWindowDeltaByProduct[pid] ?? 0);
      final reversedPoints = <SkuDailyDemandPoint>[];
      for (var i = calendarDates.length - 1; i >= 0; i--) {
        final d = calendarDates[i];
        final soldQty = soldMap[d] ?? 0;
        final dayDelta = deltaMap[d] ?? 0;
        final eodStock = runningEodStock;
        reversedPoints.add(
          SkuDailyDemandPoint(
            date: d,
            soldQty: soldQty,
            endOfDayStockQty: eodStock,
          ),
        );
        runningEodStock -= dayDelta;
      }

      final supplier = primarySupplierByProduct[pid];
      final unitCost = p.readNullable<int>('cost_paise') ??
          latestCostByProduct[pid] ??
          0;
      inputs.add(
        SkuForecastInput(
          productId: pid,
          name: p.read<String>('name'),
          localName: p.readNullable<String>('local_name'),
          unit: unit,
          currentStockQty: currentStock,
          lowStockQty: p.read<int>('low_stock_qty'),
          unitCostPaise: unitCost,
          sellingPricePaise: p.read<int>('price_paise'),
          supplierId: supplier?.supplierId,
          supplierName: supplier?.name,
          supplierPhone: supplier?.phone,
          dailyHistory: reversedPoints.reversed.toList(growable: false),
        ),
      );
    }
    return inputs;
  }

  /// Watches consolidated multi-branch sales, gross margin, cash variance,
  /// and low-stock metrics reactively across all synced branches (`Phase 175`).
  Stream<ConsolidatedBranchSummary> watchConsolidatedBranchMetrics(
    MultiBranchReportQuery query,
  ) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.branches,
            db.branchNodeBindings,
            db.branchStockBalances,
            db.bills,
            db.billItems,
            db.payments,
            db.khataEntries,
            db.salesReturns,
            db.cashShifts,
            db.dayClosings,
            db.products,
            db.stockTransferVouchers,
            db.stockTransferLines,
          },
        )
        .watch()
        .asyncMap((_) => fetchConsolidatedBranchMetrics(query));
  }

  /// Fetches an atomic snapshot of consolidated owner multi-branch KPIs and
  /// side-by-side branch comparison rows (`Phase 175`).
  Future<ConsolidatedBranchSummary> fetchConsolidatedBranchMetrics(
    MultiBranchReportQuery query,
  ) async {
    final start = query.range.startPrefix;
    final end = query.range.endExclusivePrefix;
    final tsVars = <Variable<Object>>[
      Variable.withString(start),
      Variable.withString(end),
    ];

    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('branches','branch_node_bindings','branch_stock_balances',"
          "'stock_transfer_vouchers','stock_transfer_lines','cash_shifts',"
          "'day_closings','sales_returns');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow r) => r.read<String>('name')).toSet();

    final hasBranches = tableNames.contains('branches');
    final hasBranchBindings = tableNames.contains('branch_node_bindings');
    final hasBranchStock = tableNames.contains('branch_stock_balances');
    final hasTransfers = tableNames.contains('stock_transfer_vouchers') &&
        tableNames.contains('stock_transfer_lines');
    final hasCashShifts = tableNames.contains('cash_shifts');
    final hasDayClosings = tableNames.contains('day_closings');
    final hasSalesReturns = tableNames.contains('sales_returns');

    Future<bool> hasBranchIdColumn(String tableName) async {
      final cols = await db.customSelect('PRAGMA table_info($tableName);').get();
      return cols.any((QueryRow r) => r.read<String>('name') == 'branch_id');
    }

    final billsHaveBranchId = await hasBranchIdColumn('bills');
    final billBranchExpr = billsHaveBranchId ? 'b.branch_id' : '1';

    final nodeStatsByBranch =
        <int, ({int count, String? lastUpdatedAt})>{};
    if (hasBranchBindings) {
      final nodeRows = await db
          .customSelect(
            'SELECT branch_id, COUNT(*) AS node_count, MAX(updated_at) AS last_sync '
            'FROM branch_node_bindings '
            'GROUP BY branch_id;',
          )
          .get();
      for (final row in nodeRows) {
        nodeStatsByBranch[row.read<int>('branch_id')] = (
          count: row.read<int>('node_count'),
          lastUpdatedAt: row.readNullable<String>('last_sync'),
        );
      }
    }

    final branches = <BranchDescriptorInput>[];
    if (hasBranches) {
      final branchRows = await db
          .customSelect(
            'SELECT id, branch_code, name, role, status, is_primary, '
            'allow_local_price_override, updated_at '
            'FROM branches '
            'ORDER BY is_primary DESC, id ASC;',
          )
          .get();
      for (final row in branchRows) {
        final bid = row.read<int>('id');
        final nodeStats = nodeStatsByBranch[bid];
        branches.add(
          BranchDescriptorInput(
            branchId: bid,
            branchCode: row.read<String>('branch_code'),
            name: row.read<String>('name'),
            role: BranchRole.fromDbValue(row.read<String>('role')),
            status: BranchStatus.fromDbValue(row.read<String>('status')),
            isPrimary: row.read<int>('is_primary') == 1,
            allowLocalPriceOverride:
                row.read<int>('allow_local_price_override') == 1,
            boundNodeCount: nodeStats?.count ?? 0,
            lastSyncedAtIso:
                nodeStats?.lastUpdatedAt ?? row.read<String>('updated_at'),
          ),
        );
      }
    }
    if (branches.isEmpty) {
      final shopRow = await db
          .customSelect('SELECT name FROM shop WHERE id = 1;')
          .getSingleOrNull();
      branches.add(
        BranchDescriptorInput(
          branchId: 1,
          branchCode: 'MAIN',
          name: shopRow?.readNullable<String>('name') ?? 'Main Store',
          role: BranchRole.headOffice,
          status: BranchStatus.active,
          isPrimary: true,
        ),
      );
    }

    final billRows = await db
        .customSelect(
          'SELECT b.id AS id, '
          '$billBranchExpr AS branch_id, '
          'b.created_at AS created_at, '
          'b.status AS status, '
          'b.total_paise AS total_paise, '
          'b.discount_paise AS discount_paise, '
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'cash'), 0) AS cash_paise, "
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'upi'), 0) AS upi_paise, "
          'COALESCE((SELECT SUM(k.amount_paise) FROM khata_entries k '
          'WHERE k.bill_id = b.id AND k.amount_paise > 0), 0) AS khata_paise '
          'FROM bills b '
          'WHERE b.created_at >= ? AND b.created_at < ?;',
          variables: tsVars,
        )
        .get();

    final bills = billRows
        .map(
          (QueryRow r) => BranchBillMetricInput(
            billId: r.read<int>('id'),
            branchId: r.read<int>('branch_id'),
            createdAtIso: r.read<String>('created_at'),
            status: r.read<String>('status'),
            totalPaise: r.read<int>('total_paise'),
            discountPaise: r.read<int>('discount_paise'),
            cashPaise: r.read<int>('cash_paise'),
            upiPaise: r.read<int>('upi_paise'),
            khataPaise: r.read<int>('khata_paise'),
          ),
        )
        .toList(growable: false);

    final soldLineRows = await db
        .customSelect(
          'SELECT $billBranchExpr AS branch_id, '
          'bi.product_id AS product_id, '
          'bi.name_snapshot AS item_name, '
          "COALESCE(p.unit, 'piece') AS unit, "
          'bi.qty AS qty, '
          'bi.line_total_paise AS line_total_paise, '
          'p.cost_paise AS cost_paise '
          'FROM bill_items bi '
          'INNER JOIN bills b ON b.id = bi.bill_id '
          'LEFT JOIN products p ON p.id = bi.product_id '
          "WHERE b.status = 'final' AND b.created_at >= ? AND b.created_at < ?;",
          variables: tsVars,
        )
        .get();

    final soldLines = soldLineRows
        .map(
          (QueryRow r) => BranchSoldLineCostInput(
            branchId: r.read<int>('branch_id'),
            productId: r.read<int>('product_id'),
            productName: r.read<String>('item_name'),
            unit: ProductUnit.fromDbValue(r.read<String>('unit')),
            qty: r.read<int>('qty'),
            revenuePaise: r.read<int>('line_total_paise'),
            unitCostPaise: r.readNullable<int>('cost_paise'),
          ),
        )
        .toList(growable: false);

    final salesReturns = <BranchSalesReturnInput>[];
    if (hasSalesReturns) {
      final returnsHaveBranchId = await hasBranchIdColumn('sales_returns');
      final retBranchExpr = returnsHaveBranchId ? 'branch_id' : '1';
      final retRows = await db
          .customSelect(
            'SELECT $retBranchExpr AS branch_id, total_refund_paise '
            'FROM sales_returns '
            'WHERE created_at >= ? AND created_at < ?;',
            variables: tsVars,
          )
          .get();
      for (final r in retRows) {
        salesReturns.add(
          BranchSalesReturnInput(
            branchId: r.read<int>('branch_id'),
            totalRefundPaise: r.read<int>('total_refund_paise'),
          ),
        );
      }
    }

    final shiftVariances = <BranchShiftVarianceInput>[];
    if (hasCashShifts) {
      final shiftsHaveBranchId = await hasBranchIdColumn('cash_shifts');
      final shiftBranchExpr = shiftsHaveBranchId ? 'branch_id' : '1';
      final shiftRows = await db
          .customSelect(
            'SELECT $shiftBranchExpr AS branch_id, '
            'COALESCE(expected_cash_paise, 0) AS expected_cash_paise, '
            'COALESCE(counted_cash_paise, 0) AS counted_cash_paise, '
            'COALESCE(variance_paise, 0) AS variance_paise '
            'FROM cash_shifts '
            "WHERE status IN ('closed','handed_over') "
            'AND expected_cash_paise IS NOT NULL '
            'AND counted_cash_paise IS NOT NULL '
            'AND COALESCE(closed_at, opened_at) >= ? '
            'AND COALESCE(closed_at, opened_at) < ?;',
            variables: tsVars,
          )
          .get();
      for (final r in shiftRows) {
        shiftVariances.add(
          BranchShiftVarianceInput(
            branchId: r.read<int>('branch_id'),
            expectedCashPaise: r.read<int>('expected_cash_paise'),
            countedCashPaise: r.read<int>('counted_cash_paise'),
            variancePaise: r.read<int>('variance_paise'),
          ),
        );
      }
    }

    final dayClosings = <BranchDayClosingVarianceInput>[];
    if (hasDayClosings) {
      final closingsHaveBranchId = await hasBranchIdColumn('day_closings');
      final closingBranchExpr = closingsHaveBranchId ? 'branch_id' : '1';
      final closingRows = await db
          .customSelect(
            'SELECT $closingBranchExpr AS branch_id, '
            'business_date, expected_cash_paise, counted_cash_paise '
            'FROM day_closings '
            'WHERE business_date >= ? AND business_date < ?;',
            variables: tsVars,
          )
          .get();
      for (final r in closingRows) {
        dayClosings.add(
          BranchDayClosingVarianceInput(
            branchId: r.read<int>('branch_id'),
            businessDate: r.read<String>('business_date'),
            expectedCashPaise: r.read<int>('expected_cash_paise'),
            countedCashPaise: r.read<int>('counted_cash_paise'),
          ),
        );
      }
    }

    final stockLevels = <BranchStockLevelInput>[];
    if (hasBranchStock) {
      final bsbRows = await db
          .customSelect(
            'SELECT bsb.branch_id AS branch_id, '
            'bsb.product_id AS product_id, '
            'bsb.stock_qty AS stock_qty, '
            'CASE WHEN bsb.low_stock_qty > 0 THEN bsb.low_stock_qty '
            'ELSE p.low_stock_qty END AS effective_low_qty '
            'FROM branch_stock_balances bsb '
            'INNER JOIN products p ON p.id = bsb.product_id '
            'WHERE p.active = 1;',
          )
          .get();
      final branchOneSeededProducts = <int>{};
      for (final r in bsbRows) {
        final bid = r.read<int>('branch_id');
        final pid = r.read<int>('product_id');
        if (bid == 1) {
          branchOneSeededProducts.add(pid);
        }
        stockLevels.add(
          BranchStockLevelInput(
            branchId: bid,
            productId: pid,
            stockQty: r.read<int>('stock_qty'),
            lowStockQty: r.read<int>('effective_low_qty'),
          ),
        );
      }

      // Include any primary-branch products created after initial v21 seeding
      // that have not yet written an explicit row to `branch_stock_balances`.
      final hasPrimaryBranch =
          branches.any((BranchDescriptorInput b) => b.branchId == 1);
      if (hasPrimaryBranch) {
        final prodRows = await db
            .customSelect(
              'SELECT id, stock_qty, low_stock_qty FROM products WHERE active = 1;',
            )
            .get();
        for (final r in prodRows) {
          final pid = r.read<int>('id');
          if (branchOneSeededProducts.contains(pid)) continue;
          stockLevels.add(
            BranchStockLevelInput(
              branchId: 1,
              productId: pid,
              stockQty: r.read<int>('stock_qty'),
              lowStockQty: r.read<int>('low_stock_qty'),
            ),
          );
        }
      }
    } else {
      final prodRows = await db
          .customSelect(
            'SELECT id, stock_qty, low_stock_qty FROM products WHERE active = 1;',
          )
          .get();
      for (final r in prodRows) {
        stockLevels.add(
          BranchStockLevelInput(
            branchId: 1,
            productId: r.read<int>('id'),
            stockQty: r.read<int>('stock_qty'),
            lowStockQty: r.read<int>('low_stock_qty'),
          ),
        );
      }
    }

    final inTransitByBranch = <int, int>{};
    if (hasTransfers) {
      final transitRows = await db
          .customSelect(
            'SELECT v.dest_branch_id AS dest_branch_id, '
            'COALESCE(SUM(l.dispatched_qty - l.received_qty - l.returned_qty), 0) AS qty '
            'FROM stock_transfer_lines l '
            'INNER JOIN stock_transfer_vouchers v ON v.id = l.voucher_id '
            "WHERE v.status IN ('dispatched','partially_received') "
            'GROUP BY v.dest_branch_id;',
          )
          .get();
      for (final r in transitRows) {
        final qty = r.read<int>('qty');
        if (qty > 0) {
          inTransitByBranch[r.read<int>('dest_branch_id')] = qty;
        }
      }
    }

    return ConsolidatedBranchMetricsCalculator.compute(
      branches: branches,
      bills: bills,
      soldLines: soldLines,
      salesReturns: salesReturns,
      shiftVariances: shiftVariances,
      dayClosings: dayClosings,
      stockLevels: stockLevels,
      inTransitIncomingByBranch: inTransitByBranch,
      includeInactiveBranches: query.includeInactiveBranches,
      sortBy: query.sortBy,
    );
  }
}
