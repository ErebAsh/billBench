// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/reports/margin_calculator.dart';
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
  });

  final int productId;
  final String name;
  final ProductUnit unit;
  final int totalQty;
  final int totalPaise;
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
          "COALESCE(SUM(CASE WHEN method = 'cash' THEN amount_paise ELSE 0 END), 0) AS repay_cash, "
          "COALESCE(SUM(CASE WHEN method = 'upi' THEN amount_paise ELSE 0 END), 0) AS repay_upi "
          'FROM payments '
          'WHERE bill_id IS NULL AND paid_at >= ? AND paid_at < ?;',
          variables: dateVars,
        )
        .getSingle();

    final topItemRows = await db
        .customSelect(
          'SELECT bi.product_id AS product_id, '
          'MAX(bi.name_snapshot) AS item_name, '
          "COALESCE(p.unit, 'piece') AS unit, "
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
}
