// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Bucket granularity for [PnlCalculator] timeline breakdowns (`Phase 132`).
enum PnlPeriodGranularity {
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly');

  const PnlPeriodGranularity(this.label);

  final String label;
}

/// Built-in P&L & Cashflow calendar presets (`Phase 132`).
enum PnlDatePreset {
  today('Today'),
  last7Days('7D'),
  thisMonth('Month'),
  last30Days('30D'),
  custom('Custom');

  const PnlDatePreset(this.label);

  final String label;
}

/// Inclusive local-date window `(startDate .. endDateInclusive)` for P&L queries.
class PnlDateRange {
  PnlDateRange({
    required DateTime startDate,
    required DateTime endDateInclusive,
  })  : startDate = DateTime(startDate.year, startDate.month, startDate.day),
        endDateInclusive = DateTime(
          endDateInclusive.year,
          endDateInclusive.month,
          endDateInclusive.day,
        );

  factory PnlDateRange.forPreset(PnlDatePreset preset, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (preset) {
      PnlDatePreset.today || PnlDatePreset.custom => PnlDateRange(
          startDate: today,
          endDateInclusive: today,
        ),
      PnlDatePreset.last7Days => PnlDateRange(
          startDate: DateTime(today.year, today.month, today.day - 6),
          endDateInclusive: today,
        ),
      PnlDatePreset.thisMonth => PnlDateRange(
          startDate: DateTime(today.year, today.month, 1),
          endDateInclusive: today,
        ),
      PnlDatePreset.last30Days => PnlDateRange(
          startDate: DateTime(today.year, today.month, today.day - 29),
          endDateInclusive: today,
        ),
    };
  }

  final DateTime startDate;
  final DateTime endDateInclusive;

  String get startPrefix => AppDates.formatBusinessDate(startDate);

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
      other is PnlDateRange &&
          startDate == other.startDate &&
          endDateInclusive == other.endDateInclusive;

  @override
  int get hashCode => Object.hash(startDate, endDateInclusive);
}

/// Pure finalized bill input to [PnlCalculator.compute] (`Phase 132`).
class PnlSaleBillInput {
  const PnlSaleBillInput({
    required this.billId,
    required this.createdAtIso,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    this.miscChargesPaise = 0,
    this.roundOffPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
  });

  final int billId;
  final String createdAtIso;
  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final int roundOffPaise;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
}

/// Costed/uncosted line observation from finalized `bill_items` (`Phase 132`).
class PnlSoldLineCostInput {
  const PnlSoldLineCostInput({
    required this.createdAtIso,
    required this.productId,
    required this.unit,
    required this.qty,
    required this.lineTotalPaise,
    this.unitCostPaise,
  });

  final String createdAtIso;
  final int productId;
  final ProductUnit unit;
  final int qty;
  final int lineTotalPaise;
  final int? unitCostPaise;
}

/// Sales return credit-note & refunded cash/COGS observation (`Phase 132`).
class PnlSalesReturnInput {
  const PnlSalesReturnInput({
    required this.createdAtIso,
    required this.totalRefundPaise,
    this.cashRefundPaise = 0,
    this.upiRefundPaise = 0,
    this.khataCreditPaise = 0,
    this.returnedCostPaise = 0,
  });

  final String createdAtIso;
  final int totalRefundPaise;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataCreditPaise;

  /// Cost value of goods restored to inventory on this return (reduces COGS).
  final int returnedCostPaise;
}

/// Item-level returned stock row helper before aggregating per return.
class PnlReturnedLineCostInput {
  const PnlReturnedLineCostInput({
    required this.createdAtIso,
    required this.unit,
    required this.qtyReturned,
    this.unitCostPaise,
  });

  final String createdAtIso;
  final ProductUnit unit;
  final int qtyReturned;
  final int? unitCostPaise;
}

/// Khata repayment cash/UPI inflow observation (`Phase 132`).
class PnlKhataRepaymentInput {
  const PnlKhataRepaymentInput({
    required this.paidAtIso,
    required this.method,
    required this.amountPaise,
  });

  final String paidAtIso;
  final String method;
  final int amountPaise;
}

/// Posted operating expense outflow (`Phase 132`).
class PnlExpenseInput {
  const PnlExpenseInput({
    required this.businessDate,
    required this.category,
    required this.paymentMode,
    required this.amountPaise,
  });

  final String businessDate;
  final ExpenseCategory category;
  final ExpensePaymentMode paymentMode;
  final int amountPaise;
}

/// Settled vendor payable outflow (`Phase 132`).
class PnlVendorPaymentInput {
  const PnlVendorPaymentInput({
    required this.entryDate,
    required this.paymentMethod,
    required this.amountPaise,
  });

  final String entryDate;
  final VendorPaymentMethod paymentMethod;
  final int amountPaise;
}

/// Inventory spoilage / wastage / supplier-return net loss (`Phase 132`).
class PnlWriteoffInput {
  const PnlWriteoffInput({
    required this.createdAtIso,
    required this.netLossPaise,
  });

  final String createdAtIso;
  final int netLossPaise;
}

/// Integer-paise operating cashflow summary separated by Cash Drawer vs Bank/UPI.
class PnlCashflowSummary {
  const PnlCashflowSummary({
    this.cashSalesInflowPaise = 0,
    this.upiSalesInflowPaise = 0,
    this.khataRepaymentsCashPaise = 0,
    this.khataRepaymentsUpiPaise = 0,
    this.cashRefundsOutflowPaise = 0,
    this.upiRefundsOutflowPaise = 0,
    this.cashExpensesOutflowPaise = 0,
    this.bankExpensesOutflowPaise = 0,
    this.vendorCashPaymentsPaise = 0,
    this.vendorBankUpiPaymentsPaise = 0,
  });

  final int cashSalesInflowPaise;
  final int upiSalesInflowPaise;
  final int khataRepaymentsCashPaise;
  final int khataRepaymentsUpiPaise;

  final int cashRefundsOutflowPaise;
  final int upiRefundsOutflowPaise;
  final int cashExpensesOutflowPaise;
  final int bankExpensesOutflowPaise;
  final int vendorCashPaymentsPaise;
  final int vendorBankUpiPaymentsPaise;

  int get totalCashDrawerInflowsPaise =>
      cashSalesInflowPaise + khataRepaymentsCashPaise;

  int get totalBankUpiInflowsPaise =>
      upiSalesInflowPaise + khataRepaymentsUpiPaise;

  int get totalInflowsPaise =>
      totalCashDrawerInflowsPaise + totalBankUpiInflowsPaise;

  int get totalCashDrawerOutflowsPaise =>
      cashRefundsOutflowPaise +
      cashExpensesOutflowPaise +
      vendorCashPaymentsPaise;

  int get totalBankUpiOutflowsPaise =>
      upiRefundsOutflowPaise +
      bankExpensesOutflowPaise +
      vendorBankUpiPaymentsPaise;

  int get totalOutflowsPaise =>
      totalCashDrawerOutflowsPaise + totalBankUpiOutflowsPaise;

  int get netCashDrawerFlowPaise =>
      totalCashDrawerInflowsPaise - totalCashDrawerOutflowsPaise;

  int get netBankUpiFlowPaise =>
      totalBankUpiInflowsPaise - totalBankUpiOutflowsPaise;

  int get netCashflowPaise => totalInflowsPaise - totalOutflowsPaise;
}

/// Complete integer-paise Income Statement for a reporting window or period bucket.
class PnlStatement {
  const PnlStatement({
    this.billCount = 0,
    this.grossSubtotalPaise = 0,
    this.discountsPaise = 0,
    this.miscChargesPaise = 0,
    this.roundOffPaise = 0,
    this.netBilledSalesPaise = 0,
    this.salesReturnsPaise = 0,
    this.netRevenuePaise = 0,
    this.grossCogsPaise = 0,
    this.returnedCogsPaise = 0,
    this.netCogsPaise = 0,
    this.grossProfitPaise = 0,
    this.grossMarginBps = 0,
    this.operatingExpensesPaise = 0,
    this.writeoffLossPaise = 0,
    this.netProfitPaise = 0,
    this.netMarginBps = 0,
    this.costedRevenuePaise = 0,
    this.uncostedRevenuePaise = 0,
    this.expensesByCategory = const <ExpenseCategory, int>{},
    this.cashflow = const PnlCashflowSummary(),
  });

  final int billCount;
  final int grossSubtotalPaise;
  final int discountsPaise;
  final int miscChargesPaise;
  final int roundOffPaise;

  /// `grossSubtotalPaise - discountsPaise + miscChargesPaise + roundOffPaise`.
  final int netBilledSalesPaise;
  final int salesReturnsPaise;

  /// `netBilledSalesPaise - salesReturnsPaise`.
  final int netRevenuePaise;

  final int grossCogsPaise;
  final int returnedCogsPaise;

  /// `grossCogsPaise - returnedCogsPaise`.
  final int netCogsPaise;

  /// `netRevenuePaise - netCogsPaise`.
  final int grossProfitPaise;
  final int grossMarginBps;

  final int operatingExpensesPaise;
  final int writeoffLossPaise;

  /// `grossProfitPaise - operatingExpensesPaise - writeoffLossPaise`.
  final int netProfitPaise;
  final int netMarginBps;

  final int costedRevenuePaise;
  final int uncostedRevenuePaise;
  final Map<ExpenseCategory, int> expensesByCategory;
  final PnlCashflowSummary cashflow;

  int get totalExpensesAndLossesPaise =>
      operatingExpensesPaise + writeoffLossPaise;

  String formatGrossMarginPercent() => formatBpsPercent(grossMarginBps);
  String formatNetMarginPercent() => formatBpsPercent(netMarginBps);

  static String formatBpsPercent(int bps) {
    final absTenths = (bps.abs() + 5) ~/ 10;
    final whole = absTenths ~/ 10;
    final tenth = absTenths % 10;
    final sign = bps < 0 ? '-' : '';
    return '$sign$whole.$tenth%';
  }
}

/// Time-bucketed P&L + Cashflow row (`daily`, `weekly`, or `monthly`) (`Phase 132`).
class PnlPeriodBucket {
  const PnlPeriodBucket({
    required this.periodKey,
    required this.label,
    required this.statement,
  });

  final String periodKey;
  final String label;
  final PnlStatement statement;
}

/// Complete aggregated P&L + Cashflow report with period breakdowns (`Phase 132`).
class PnlSummary {
  const PnlSummary({
    required this.granularity,
    required this.statement,
    this.periods = const <PnlPeriodBucket>[],
  });

  final PnlPeriodGranularity granularity;
  final PnlStatement statement;
  final List<PnlPeriodBucket> periods;
}

/// Pure deterministic integer-paise P&L & Cashflow engine (`Phase 132`).
abstract final class PnlCalculator {
  /// Computes overall [PnlStatement], operating cashflow, and sorted [granularity]
  /// period buckets from finalized sales, returns, line costs, expenses,
  /// vendor payments, and write-offs strictly without `double` arithmetic.
  static PnlSummary compute({
    required PnlPeriodGranularity granularity,
    List<PnlSaleBillInput> sales = const <PnlSaleBillInput>[],
    List<PnlSoldLineCostInput> soldLines = const <PnlSoldLineCostInput>[],
    List<PnlSalesReturnInput> salesReturns = const <PnlSalesReturnInput>[],
    List<PnlReturnedLineCostInput> returnedLines =
        const <PnlReturnedLineCostInput>[],
    List<PnlKhataRepaymentInput> khataRepayments =
        const <PnlKhataRepaymentInput>[],
    List<PnlExpenseInput> expenses = const <PnlExpenseInput>[],
    List<PnlVendorPaymentInput> vendorPayments =
        const <PnlVendorPaymentInput>[],
    List<PnlWriteoffInput> writeoffs = const <PnlWriteoffInput>[],
  }) {
    final totalAcc = _PnlAccumulator(periodKey: 'ALL', label: 'All');
    final buckets = <String, _PnlAccumulator>{};

    _PnlAccumulator bucketForDateIso(String rawIso) {
      final bucket = resolvePeriodBucket(rawIso, granularity);
      return buckets.putIfAbsent(
        bucket.key,
        () => _PnlAccumulator(periodKey: bucket.key, label: bucket.label),
      );
    }

    for (final s in sales) {
      final b = bucketForDateIso(s.createdAtIso);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        target.billCount++;
        target.grossSubtotalPaise += s.subtotalPaise;
        target.discountsPaise += s.discountPaise;
        target.miscChargesPaise += s.miscChargesPaise;
        target.roundOffPaise += s.roundOffPaise;
        target.netBilledSalesPaise += s.totalPaise;
        target.cashSalesInflowPaise += s.cashPaise;
        target.upiSalesInflowPaise += s.upiPaise;
      }
    }

    for (final line in soldLines) {
      final b = bucketForDateIso(line.createdAtIso);
      final lineCost = line.unitCostPaise == null
          ? null
          : lineTotalPaise(line.unitCostPaise!, line.qty, line.unit);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        if (lineCost != null) {
          target.grossCogsPaise += lineCost;
          target.costedRevenuePaise += line.lineTotalPaise;
        } else {
          target.uncostedRevenuePaise += line.lineTotalPaise;
        }
      }
    }

    for (final ret in salesReturns) {
      final b = bucketForDateIso(ret.createdAtIso);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        target.salesReturnsPaise += ret.totalRefundPaise;
        target.cashRefundsOutflowPaise += ret.cashRefundPaise;
        target.upiRefundsOutflowPaise += ret.upiRefundPaise;
        target.returnedCogsPaise += ret.returnedCostPaise;
      }
    }

    for (final rl in returnedLines) {
      if (rl.unitCostPaise == null) continue;
      final b = bucketForDateIso(rl.createdAtIso);
      final cost = lineTotalPaise(rl.unitCostPaise!, rl.qtyReturned, rl.unit);
      totalAcc.returnedCogsPaise += cost;
      b.returnedCogsPaise += cost;
    }

    for (final repay in khataRepayments) {
      final b = bucketForDateIso(repay.paidAtIso);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        if (repay.method == 'upi') {
          target.khataRepaymentsUpiPaise += repay.amountPaise;
        } else {
          target.khataRepaymentsCashPaise += repay.amountPaise;
        }
      }
    }

    for (final exp in expenses) {
      final b = bucketForDateIso(exp.businessDate);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        target.operatingExpensesPaise += exp.amountPaise;
        target.expensesByCategory[exp.category] =
            (target.expensesByCategory[exp.category] ?? 0) + exp.amountPaise;
        if (exp.paymentMode == ExpensePaymentMode.cashDrawer) {
          target.cashExpensesOutflowPaise += exp.amountPaise;
        } else {
          target.bankExpensesOutflowPaise += exp.amountPaise;
        }
      }
    }

    for (final vp in vendorPayments) {
      final b = bucketForDateIso(vp.entryDate);
      for (final target in <_PnlAccumulator>[totalAcc, b]) {
        if (vp.paymentMethod == VendorPaymentMethod.cash) {
          target.vendorCashPaymentsPaise += vp.amountPaise;
        } else {
          target.vendorBankUpiPaymentsPaise += vp.amountPaise;
        }
      }
    }

    for (final wo in writeoffs) {
      final b = bucketForDateIso(wo.createdAtIso);
      totalAcc.writeoffLossPaise += wo.netLossPaise;
      b.writeoffLossPaise += wo.netLossPaise;
    }

    final sortedKeys = buckets.keys.toList()
      ..sort((String a, String b) => b.compareTo(a));
    final periodRows = sortedKeys
        .map(
          (String key) => PnlPeriodBucket(
            periodKey: key,
            label: buckets[key]!.label,
            statement: buckets[key]!.buildStatement(),
          ),
        )
        .toList(growable: false);

    return PnlSummary(
      granularity: granularity,
      statement: totalAcc.buildStatement(),
      periods: List<PnlPeriodBucket>.unmodifiable(periodRows),
    );
  }

  /// Resolves YYYY-MM-DD (or ISO timestamp prefix) into daily, Monday-week,
  /// or YYYY-MM monthly keys and labels deterministically.
  static ({String key, String label}) resolvePeriodBucket(
    String rawDateOrIso,
    PnlPeriodGranularity granularity,
  ) {
    final datePrefix = rawDateOrIso.length >= 10
        ? rawDateOrIso.substring(0, 10)
        : rawDateOrIso;
    final parts = datePrefix.split('-');
    final y = parts.length == 3 ? int.tryParse(parts[0]) : null;
    final m = parts.length == 3 ? int.tryParse(parts[1]) : null;
    final d = parts.length == 3 ? int.tryParse(parts[2]) : null;
    if (y == null || m == null || d == null) {
      return (key: rawDateOrIso, label: rawDateOrIso);
    }
    final dt = DateTime(y, m, d);

    switch (granularity) {
      case PnlPeriodGranularity.daily:
        return (
          key: AppDates.formatBusinessDate(dt),
          label: AppDates.formatDisplayDate(dt),
        );
      case PnlPeriodGranularity.weekly:
        final monday = DateTime(
          dt.year,
          dt.month,
          dt.day - (dt.weekday - DateTime.monday),
        );
        final sunday = DateTime(monday.year, monday.month, monday.day + 6);
        final mondayKey = AppDates.formatBusinessDate(monday);
        return (
          key: mondayKey,
          label:
              'Week ${AppDates.formatDisplayDate(monday)} – ${AppDates.formatDisplayDate(sunday)}',
        );
      case PnlPeriodGranularity.monthly:
        final key =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';
        return (
          key: key,
          label: '${_monthName(dt.month)} ${dt.year}',
        );
    }
  }

  /// Half-up signed integer basis points (`2500` == `25.00%`).
  static int computeMarginBps({
    required int profitPaise,
    required int revenuePaise,
  }) {
    if (revenuePaise <= 0 || profitPaise == 0) return 0;
    final half = revenuePaise ~/ 2;
    final numer = profitPaise >= 0
        ? profitPaise * 10000 + half
        : profitPaise * 10000 - half;
    return numer ~/ revenuePaise;
  }

  static String _monthName(int month) {
    const names = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return names[(month - 1).clamp(0, 11)];
  }
}

class _PnlAccumulator {
  _PnlAccumulator({required this.periodKey, required this.label});

  final String periodKey;
  final String label;

  int billCount = 0;
  int grossSubtotalPaise = 0;
  int discountsPaise = 0;
  int miscChargesPaise = 0;
  int roundOffPaise = 0;
  int netBilledSalesPaise = 0;
  int salesReturnsPaise = 0;

  int grossCogsPaise = 0;
  int returnedCogsPaise = 0;
  int operatingExpensesPaise = 0;
  int writeoffLossPaise = 0;
  int costedRevenuePaise = 0;
  int uncostedRevenuePaise = 0;
  final Map<ExpenseCategory, int> expensesByCategory = <ExpenseCategory, int>{};

  int cashSalesInflowPaise = 0;
  int upiSalesInflowPaise = 0;
  int khataRepaymentsCashPaise = 0;
  int khataRepaymentsUpiPaise = 0;
  int cashRefundsOutflowPaise = 0;
  int upiRefundsOutflowPaise = 0;
  int cashExpensesOutflowPaise = 0;
  int bankExpensesOutflowPaise = 0;
  int vendorCashPaymentsPaise = 0;
  int vendorBankUpiPaymentsPaise = 0;

  PnlStatement buildStatement() {
    final netRevenue = netBilledSalesPaise - salesReturnsPaise;
    final netCogs = grossCogsPaise - returnedCogsPaise;
    final grossProfit = netRevenue - netCogs;
    final netProfit = grossProfit - operatingExpensesPaise - writeoffLossPaise;

    return PnlStatement(
      billCount: billCount,
      grossSubtotalPaise: grossSubtotalPaise,
      discountsPaise: discountsPaise,
      miscChargesPaise: miscChargesPaise,
      roundOffPaise: roundOffPaise,
      netBilledSalesPaise: netBilledSalesPaise,
      salesReturnsPaise: salesReturnsPaise,
      netRevenuePaise: netRevenue,
      grossCogsPaise: grossCogsPaise,
      returnedCogsPaise: returnedCogsPaise,
      netCogsPaise: netCogs,
      grossProfitPaise: grossProfit,
      grossMarginBps: PnlCalculator.computeMarginBps(
        profitPaise: grossProfit,
        revenuePaise: netRevenue,
      ),
      operatingExpensesPaise: operatingExpensesPaise,
      writeoffLossPaise: writeoffLossPaise,
      netProfitPaise: netProfit,
      netMarginBps: PnlCalculator.computeMarginBps(
        profitPaise: netProfit,
        revenuePaise: netRevenue,
      ),
      costedRevenuePaise: costedRevenuePaise,
      uncostedRevenuePaise: uncostedRevenuePaise,
      expensesByCategory: Map<ExpenseCategory, int>.unmodifiable(
        expensesByCategory,
      ),
      cashflow: PnlCashflowSummary(
        cashSalesInflowPaise: cashSalesInflowPaise,
        upiSalesInflowPaise: upiSalesInflowPaise,
        khataRepaymentsCashPaise: khataRepaymentsCashPaise,
        khataRepaymentsUpiPaise: khataRepaymentsUpiPaise,
        cashRefundsOutflowPaise: cashRefundsOutflowPaise,
        upiRefundsOutflowPaise: upiRefundsOutflowPaise,
        cashExpensesOutflowPaise: cashExpensesOutflowPaise,
        bankExpensesOutflowPaise: bankExpensesOutflowPaise,
        vendorCashPaymentsPaise: vendorCashPaymentsPaise,
        vendorBankUpiPaymentsPaise: vendorBankUpiPaymentsPaise,
      ),
    );
  }
}
