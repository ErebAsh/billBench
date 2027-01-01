// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/domain/reports/margin_calculator.dart';

/// Sort order options for [MultiBranchDashboardScreen] comparison rows (`Phase 175`).
enum BranchComparisonSortBy {
  salesDesc('Highest Sales'),
  marginDesc('Highest Margin'),
  varianceAbsDesc('Cash Variance'),
  lowStockDesc('Low Stock'),
  branchCodeAsc('Branch Code');

  const BranchComparisonSortBy(this.label);

  final String label;
}

/// Source used to derive a branch's cash-drawer variance (`Phase 175`).
enum BranchCashVarianceSource {
  cashShifts('Shift Closings'),
  dayClosings('Day Closings'),
  none('Not Reconciled');

  const BranchCashVarianceSource(this.label);

  final String label;
}

/// Branch registry descriptor fed into [ConsolidatedBranchMetricsCalculator] (`Phase 175`).
class BranchDescriptorInput {
  const BranchDescriptorInput({
    required this.branchId,
    required this.branchCode,
    required this.name,
    required this.role,
    required this.status,
    this.isPrimary = false,
    this.allowLocalPriceOverride = false,
    this.boundNodeCount = 0,
    this.lastSyncedAtIso,
  });

  final int branchId;
  final String branchCode;
  final String name;
  final BranchRole role;
  final BranchStatus status;
  final bool isPrimary;
  final bool allowLocalPriceOverride;
  final int boundNodeCount;
  final String? lastSyncedAtIso;

  bool get isActive => status == BranchStatus.active;
}

/// Bill summary input scoped by [branchId] for multi-branch aggregation (`Phase 175`).
class BranchBillMetricInput {
  const BranchBillMetricInput({
    required this.billId,
    required this.branchId,
    required this.createdAtIso,
    required this.status,
    required this.totalPaise,
    this.discountPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
  });

  final int billId;
  final int branchId;
  final String createdAtIso;
  final String status;
  final int totalPaise;
  final int discountPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  bool get isFinal => status == 'final';
  bool get isCancelled => status == 'cancelled';
}

/// Sold line cost observation scoped by [branchId] (`Phase 175`).
class BranchSoldLineCostInput {
  const BranchSoldLineCostInput({
    required this.branchId,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.qty,
    required this.revenuePaise,
    this.unitCostPaise,
  });

  final int branchId;
  final int productId;
  final String productName;
  final ProductUnit unit;
  final int qty;
  final int revenuePaise;
  final int? unitCostPaise;

  SoldLineCostInput toSoldLineCostInput() => SoldLineCostInput(
        productId: productId,
        productName: productName,
        unit: unit,
        qty: qty,
        revenuePaise: revenuePaise,
        unitCostPaise: unitCostPaise,
      );
}

/// Sales return credit-note observation scoped by [branchId] (`Phase 175`).
class BranchSalesReturnInput {
  const BranchSalesReturnInput({
    required this.branchId,
    required this.totalRefundPaise,
  });

  final int branchId;
  final int totalRefundPaise;
}

/// Closed/handed-over shift cash variance observation scoped by [branchId] (`Phase 175`).
class BranchShiftVarianceInput {
  const BranchShiftVarianceInput({
    required this.branchId,
    required this.expectedCashPaise,
    required this.countedCashPaise,
    required this.variancePaise,
  });

  final int branchId;
  final int expectedCashPaise;
  final int countedCashPaise;
  final int variancePaise;
}

/// Daily cash drawer closing observation scoped by [branchId] (`Phase 175`).
class BranchDayClosingVarianceInput {
  const BranchDayClosingVarianceInput({
    required this.branchId,
    required this.businessDate,
    required this.expectedCashPaise,
    required this.countedCashPaise,
  });

  final int branchId;
  final String businessDate;
  final int expectedCashPaise;
  final int countedCashPaise;

  int get variancePaise => countedCashPaise - expectedCashPaise;
}

/// Active SKU stock balance row scoped by [branchId] (`Phase 175`).
class BranchStockLevelInput {
  const BranchStockLevelInput({
    required this.branchId,
    required this.productId,
    required this.stockQty,
    required this.lowStockQty,
  });

  final int branchId;
  final int productId;
  final int stockQty;
  final int lowStockQty;

  bool get isLowStock => stockQty <= lowStockQty;
  bool get isOutOfStock => stockQty <= 0;
}

/// Consolidated per-branch comparison row produced by
/// [ConsolidatedBranchMetricsCalculator] (`Phase 175`).
class BranchComparisonRow {
  const BranchComparisonRow({
    required this.branchId,
    required this.branchCode,
    required this.name,
    required this.role,
    required this.status,
    this.isPrimary = false,
    this.allowLocalPriceOverride = false,
    this.boundNodeCount = 0,
    this.lastSyncedAtIso,
    this.finalBillCount = 0,
    this.cancelledBillCount = 0,
    this.finalSalesPaise = 0,
    this.cancelledSalesPaise = 0,
    this.discountPaise = 0,
    this.returnsPaise = 0,
    this.netSalesPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
    this.salesShareBps = 0,
    this.marginSummary = const MarginSummary(),
    this.cashVariancePaise = 0,
    this.expectedCashPaise = 0,
    this.countedCashPaise = 0,
    this.reconciledCount = 0,
    this.cashVarianceSource = BranchCashVarianceSource.none,
    this.trackedSkuCount = 0,
    this.lowStockCount = 0,
    this.outOfStockCount = 0,
    this.inTransitIncomingQty = 0,
  });

  final int branchId;
  final String branchCode;
  final String name;
  final BranchRole role;
  final BranchStatus status;
  final bool isPrimary;
  final bool allowLocalPriceOverride;
  final int boundNodeCount;
  final String? lastSyncedAtIso;

  final int finalBillCount;
  final int cancelledBillCount;
  final int finalSalesPaise;
  final int cancelledSalesPaise;
  final int discountPaise;
  final int returnsPaise;
  final int netSalesPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  /// Share of consolidated `totalFinalSalesPaise` in basis points (`10000` == `100.00%`).
  final int salesShareBps;
  final MarginSummary marginSummary;

  /// Signed cash variance (`counted - expected`); `> 0` over, `< 0` short.
  final int cashVariancePaise;
  final int expectedCashPaise;
  final int countedCashPaise;
  final int reconciledCount;
  final BranchCashVarianceSource cashVarianceSource;

  final int trackedSkuCount;
  final int lowStockCount;
  final int outOfStockCount;
  final int inTransitIncomingQty;

  bool get isActive => status == BranchStatus.active;
  bool get hasCashVarianceAlert => cashVariancePaise != 0;
  bool get hasLowStockAlert => lowStockCount > 0;
  bool get hasAnyAlert => hasCashVarianceAlert || hasLowStockAlert;

  int get estimatedGrossMarginPaise => marginSummary.estimatedGrossMarginPaise;
  int get marginBps => marginSummary.marginBps;

  /// Formats [salesShareBps] concisely (`42.5%`).
  String formatSalesSharePercent() {
    final tenths = (salesShareBps + 5) ~/ 10;
    return '${tenths ~/ 10}.${tenths % 10}%';
  }

  /// Formats [cashVariancePaise] as signed rupee string or `Matched`.
  String formatCashVariance() {
    if (cashVarianceSource == BranchCashVarianceSource.none) {
      return 'Pending';
    }
    if (cashVariancePaise == 0) {
      return 'Matched (₹0)';
    }
    final sign = cashVariancePaise > 0 ? '+' : '-';
    return '$sign${PaiseFormatter.format(cashVariancePaise.abs())}';
  }
}

/// Complete cross-branch owner consolidation snapshot (`Phase 175`).
class ConsolidatedBranchSummary {
  const ConsolidatedBranchSummary({
    this.branches = const <BranchComparisonRow>[],
    this.totalBranchCount = 0,
    this.activeBranchCount = 0,
    this.totalFinalBillCount = 0,
    this.totalCancelledBillCount = 0,
    this.totalFinalSalesPaise = 0,
    this.totalCancelledSalesPaise = 0,
    this.totalDiscountPaise = 0,
    this.totalReturnsPaise = 0,
    this.totalNetSalesPaise = 0,
    this.totalCashPaise = 0,
    this.totalUpiPaise = 0,
    this.totalKhataPaise = 0,
    this.consolidatedMarginSummary = const MarginSummary(),
    this.totalCashVariancePaise = 0,
    this.totalExpectedCashPaise = 0,
    this.totalCountedCashPaise = 0,
    this.reconciledBranchCount = 0,
    this.branchesWithVarianceCount = 0,
    this.totalTrackedSkuCount = 0,
    this.totalLowStockCount = 0,
    this.totalOutOfStockCount = 0,
    this.totalInTransitIncomingQty = 0,
    this.topSalesBranchId,
    this.topMarginBranchId,
    this.largestAbsVarianceBranchId,
    this.highestLowStockBranchId,
  });

  final List<BranchComparisonRow> branches;
  final int totalBranchCount;
  final int activeBranchCount;

  final int totalFinalBillCount;
  final int totalCancelledBillCount;
  final int totalFinalSalesPaise;
  final int totalCancelledSalesPaise;
  final int totalDiscountPaise;
  final int totalReturnsPaise;
  final int totalNetSalesPaise;
  final int totalCashPaise;
  final int totalUpiPaise;
  final int totalKhataPaise;

  final MarginSummary consolidatedMarginSummary;

  final int totalCashVariancePaise;
  final int totalExpectedCashPaise;
  final int totalCountedCashPaise;
  final int reconciledBranchCount;
  final int branchesWithVarianceCount;

  final int totalTrackedSkuCount;
  final int totalLowStockCount;
  final int totalOutOfStockCount;
  final int totalInTransitIncomingQty;

  final int? topSalesBranchId;
  final int? topMarginBranchId;
  final int? largestAbsVarianceBranchId;
  final int? highestLowStockBranchId;

  int get totalEstimatedGrossMarginPaise =>
      consolidatedMarginSummary.estimatedGrossMarginPaise;

  /// Verifies strict integer cross-branch summation parity across every KPI.
  bool verifySummationParity() {
    var sumFinalBills = 0;
    var sumCancelledBills = 0;
    var sumFinalSales = 0;
    var sumCancelledSales = 0;
    var sumDiscount = 0;
    var sumReturns = 0;
    var sumNetSales = 0;
    var sumCash = 0;
    var sumUpi = 0;
    var sumKhata = 0;
    var sumMargin = 0;
    var sumCoveredRev = 0;
    var sumCoveredCost = 0;
    var sumVariance = 0;
    var sumExpectedCash = 0;
    var sumCountedCash = 0;
    var sumLowStock = 0;
    var sumOutOfStock = 0;
    var sumInTransit = 0;

    for (final b in branches) {
      sumFinalBills += b.finalBillCount;
      sumCancelledBills += b.cancelledBillCount;
      sumFinalSales += b.finalSalesPaise;
      sumCancelledSales += b.cancelledSalesPaise;
      sumDiscount += b.discountPaise;
      sumReturns += b.returnsPaise;
      sumNetSales += b.netSalesPaise;
      sumCash += b.cashPaise;
      sumUpi += b.upiPaise;
      sumKhata += b.khataPaise;
      sumMargin += b.marginSummary.estimatedGrossMarginPaise;
      sumCoveredRev += b.marginSummary.coveredRevenuePaise;
      sumCoveredCost += b.marginSummary.coveredCostPaise;
      sumVariance += b.cashVariancePaise;
      sumExpectedCash += b.expectedCashPaise;
      sumCountedCash += b.countedCashPaise;
      sumLowStock += b.lowStockCount;
      sumOutOfStock += b.outOfStockCount;
      sumInTransit += b.inTransitIncomingQty;
    }

    return sumFinalBills == totalFinalBillCount &&
        sumCancelledBills == totalCancelledBillCount &&
        sumFinalSales == totalFinalSalesPaise &&
        sumCancelledSales == totalCancelledSalesPaise &&
        sumDiscount == totalDiscountPaise &&
        sumReturns == totalReturnsPaise &&
        sumNetSales == totalNetSalesPaise &&
        sumCash == totalCashPaise &&
        sumUpi == totalUpiPaise &&
        sumKhata == totalKhataPaise &&
        sumMargin == consolidatedMarginSummary.estimatedGrossMarginPaise &&
        sumCoveredRev == consolidatedMarginSummary.coveredRevenuePaise &&
        sumCoveredCost == consolidatedMarginSummary.coveredCostPaise &&
        sumVariance == totalCashVariancePaise &&
        sumExpectedCash == totalExpectedCashPaise &&
        sumCountedCash == totalCountedCashPaise &&
        sumLowStock == totalLowStockCount &&
        sumOutOfStock == totalOutOfStockCount &&
        sumInTransit == totalInTransitIncomingQty;
  }

  /// Formats net consolidated cash variance cleanly (`Matched (₹0)`, `+₹50.00`, `-₹20.00`).
  String formatTotalCashVariance() {
    if (reconciledBranchCount == 0) return 'Pending';
    if (totalCashVariancePaise == 0) return 'Matched (₹0)';
    final sign = totalCashVariancePaise > 0 ? '+' : '-';
    return '$sign${PaiseFormatter.format(totalCashVariancePaise.abs())}';
  }
}

/// Pure integer-paise aggregator consolidating synced branch sales, gross
/// margins, cash variances, and low-stock counts (`Phase 175`).
abstract final class ConsolidatedBranchMetricsCalculator {
  static ConsolidatedBranchSummary compute({
    required List<BranchDescriptorInput> branches,
    required List<BranchBillMetricInput> bills,
    required List<BranchSoldLineCostInput> soldLines,
    List<BranchSalesReturnInput> salesReturns =
        const <BranchSalesReturnInput>[],
    List<BranchShiftVarianceInput> shiftVariances =
        const <BranchShiftVarianceInput>[],
    List<BranchDayClosingVarianceInput> dayClosings =
        const <BranchDayClosingVarianceInput>[],
    List<BranchStockLevelInput> stockLevels =
        const <BranchStockLevelInput>[],
    Map<int, int> inTransitIncomingByBranch = const <int, int>{},
    bool includeInactiveBranches = false,
    BranchComparisonSortBy sortBy = BranchComparisonSortBy.salesDesc,
  }) {
    final branchById = <int, BranchDescriptorInput>{};
    for (final b in branches) {
      branchById[b.branchId] = b;
    }

    // Ensure any branch ID seen in transactional rows is still represented
    // deterministically even if branch metadata was omitted in a test fixture.
    void registerFallbackBranch(int branchId) {
      branchById.putIfAbsent(
        branchId,
        () => BranchDescriptorInput(
          branchId: branchId,
          branchCode: branchId == 1 ? 'MAIN' : 'BR$branchId',
          name: branchId == 1 ? 'Main Store' : 'Branch #$branchId',
          role: branchId == 1 ? BranchRole.headOffice : BranchRole.outlet,
          status: BranchStatus.active,
          isPrimary: branchId == 1,
        ),
      );
    }

    for (final bill in bills) {
      registerFallbackBranch(bill.branchId);
    }
    for (final line in soldLines) {
      registerFallbackBranch(line.branchId);
    }
    for (final ret in salesReturns) {
      registerFallbackBranch(ret.branchId);
    }
    for (final shift in shiftVariances) {
      registerFallbackBranch(shift.branchId);
    }
    for (final closing in dayClosings) {
      registerFallbackBranch(closing.branchId);
    }
    for (final stock in stockLevels) {
      registerFallbackBranch(stock.branchId);
    }
    for (final branchId in inTransitIncomingByBranch.keys) {
      registerFallbackBranch(branchId);
    }

    final totalBranchCount = branchById.length;
    final activeBranchCount =
        branchById.values.where((BranchDescriptorInput b) => b.isActive).length;

    final includedBranches = branchById.values
        .where(
          (BranchDescriptorInput b) => includeInactiveBranches || b.isActive,
        )
        .toList(growable: false);

    if (includedBranches.isEmpty) {
      return ConsolidatedBranchSummary(
        totalBranchCount: totalBranchCount,
        activeBranchCount: activeBranchCount,
      );
    }

    final includedIds = includedBranches.map((e) => e.branchId).toSet();
    final accumulators = <int, _BranchAccumulator>{
      for (final b in includedBranches) b.branchId: _BranchAccumulator(b),
    };

    for (final bill in bills) {
      final acc = accumulators[bill.branchId];
      if (acc == null) continue;
      if (bill.isFinal) {
        acc.finalBillCount++;
        acc.finalSalesPaise += bill.totalPaise;
        acc.discountPaise += bill.discountPaise;
        acc.cashPaise += bill.cashPaise;
        acc.upiPaise += bill.upiPaise;
        acc.khataPaise += bill.khataPaise;
      } else if (bill.isCancelled) {
        acc.cancelledBillCount++;
        acc.cancelledSalesPaise += bill.totalPaise;
      }
    }

    final allIncludedSoldLines = <SoldLineCostInput>[];
    for (final line in soldLines) {
      final acc = accumulators[line.branchId];
      if (acc == null) continue;
      final converted = line.toSoldLineCostInput();
      acc.soldLines.add(converted);
      allIncludedSoldLines.add(converted);
    }

    for (final ret in salesReturns) {
      final acc = accumulators[ret.branchId];
      if (acc == null) continue;
      acc.returnsPaise += ret.totalRefundPaise;
    }

    for (final shift in shiftVariances) {
      final acc = accumulators[shift.branchId];
      if (acc == null) continue;
      acc.shiftExpectedCashPaise += shift.expectedCashPaise;
      acc.shiftCountedCashPaise += shift.countedCashPaise;
      acc.shiftVariancePaise += shift.variancePaise;
      acc.shiftCount++;
    }

    for (final closing in dayClosings) {
      final acc = accumulators[closing.branchId];
      if (acc == null) continue;
      acc.closingExpectedCashPaise += closing.expectedCashPaise;
      acc.closingCountedCashPaise += closing.countedCashPaise;
      acc.closingVariancePaise += closing.variancePaise;
      acc.closingCount++;
    }

    for (final stock in stockLevels) {
      final acc = accumulators[stock.branchId];
      if (acc == null) continue;
      acc.trackedSkuCount++;
      if (stock.isLowStock) {
        acc.lowStockCount++;
      }
      if (stock.isOutOfStock) {
        acc.outOfStockCount++;
      }
    }

    for (final entry in inTransitIncomingByBranch.entries) {
      if (!includedIds.contains(entry.key)) continue;
      final acc = accumulators[entry.key];
      if (acc == null) continue;
      acc.inTransitIncomingQty += entry.value;
    }

    var totalFinalSales = 0;
    for (final acc in accumulators.values) {
      totalFinalSales += acc.finalSalesPaise;
    }

    final rows = <BranchComparisonRow>[];
    var totalFinalBills = 0;
    var totalCancelledBills = 0;
    var totalCancelledSales = 0;
    var totalDiscount = 0;
    var totalReturns = 0;
    var totalNetSales = 0;
    var totalCash = 0;
    var totalUpi = 0;
    var totalKhata = 0;
    var totalCashVariance = 0;
    var totalExpectedCash = 0;
    var totalCountedCash = 0;
    var reconciledBranches = 0;
    var varianceAlertBranches = 0;
    var totalTrackedSkus = 0;
    var totalLowStock = 0;
    var totalOutOfStock = 0;
    var totalInTransit = 0;

    int? topSalesBranchId;
    var topSalesValue = -1;
    int? topMarginBranchId;
    var topMarginValue = -1 << 60;
    var hasAnyMarginCandidate = false;
    int? largestAbsVarianceBranchId;
    var largestAbsVariance = 0;
    int? highestLowStockBranchId;
    var highestLowStock = 0;

    for (final acc in accumulators.values) {
      final margin = MarginCalculator.compute(acc.soldLines);
      final netSales = acc.finalSalesPaise - acc.returnsPaise;
      final shareBps = totalFinalSales <= 0
          ? 0
          : (acc.finalSalesPaise * 10000 + (totalFinalSales ~/ 2)) ~/
              totalFinalSales;

      final BranchCashVarianceSource varianceSource;
      final int expectedCash;
      final int countedCash;
      final int variance;
      final int reconciledCount;

      if (acc.shiftCount > 0) {
        varianceSource = BranchCashVarianceSource.cashShifts;
        expectedCash = acc.shiftExpectedCashPaise;
        countedCash = acc.shiftCountedCashPaise;
        variance = acc.shiftVariancePaise;
        reconciledCount = acc.shiftCount;
      } else if (acc.closingCount > 0) {
        varianceSource = BranchCashVarianceSource.dayClosings;
        expectedCash = acc.closingExpectedCashPaise;
        countedCash = acc.closingCountedCashPaise;
        variance = acc.closingVariancePaise;
        reconciledCount = acc.closingCount;
      } else {
        varianceSource = BranchCashVarianceSource.none;
        expectedCash = 0;
        countedCash = 0;
        variance = 0;
        reconciledCount = 0;
      }

      final row = BranchComparisonRow(
        branchId: acc.descriptor.branchId,
        branchCode: acc.descriptor.branchCode,
        name: acc.descriptor.name,
        role: acc.descriptor.role,
        status: acc.descriptor.status,
        isPrimary: acc.descriptor.isPrimary,
        allowLocalPriceOverride: acc.descriptor.allowLocalPriceOverride,
        boundNodeCount: acc.descriptor.boundNodeCount,
        lastSyncedAtIso: acc.descriptor.lastSyncedAtIso,
        finalBillCount: acc.finalBillCount,
        cancelledBillCount: acc.cancelledBillCount,
        finalSalesPaise: acc.finalSalesPaise,
        cancelledSalesPaise: acc.cancelledSalesPaise,
        discountPaise: acc.discountPaise,
        returnsPaise: acc.returnsPaise,
        netSalesPaise: netSales,
        cashPaise: acc.cashPaise,
        upiPaise: acc.upiPaise,
        khataPaise: acc.khataPaise,
        salesShareBps: shareBps,
        marginSummary: margin,
        cashVariancePaise: variance,
        expectedCashPaise: expectedCash,
        countedCashPaise: countedCash,
        reconciledCount: reconciledCount,
        cashVarianceSource: varianceSource,
        trackedSkuCount: acc.trackedSkuCount,
        lowStockCount: acc.lowStockCount,
        outOfStockCount: acc.outOfStockCount,
        inTransitIncomingQty: acc.inTransitIncomingQty,
      );
      rows.add(row);

      totalFinalBills += row.finalBillCount;
      totalCancelledBills += row.cancelledBillCount;
      totalCancelledSales += row.cancelledSalesPaise;
      totalDiscount += row.discountPaise;
      totalReturns += row.returnsPaise;
      totalNetSales += row.netSalesPaise;
      totalCash += row.cashPaise;
      totalUpi += row.upiPaise;
      totalKhata += row.khataPaise;
      totalCashVariance += row.cashVariancePaise;
      totalExpectedCash += row.expectedCashPaise;
      totalCountedCash += row.countedCashPaise;
      if (row.cashVarianceSource != BranchCashVarianceSource.none) {
        reconciledBranches++;
      }
      if (row.cashVariancePaise != 0) {
        varianceAlertBranches++;
      }
      totalTrackedSkus += row.trackedSkuCount;
      totalLowStock += row.lowStockCount;
      totalOutOfStock += row.outOfStockCount;
      totalInTransit += row.inTransitIncomingQty;

      if (row.finalSalesPaise > 0 && row.finalSalesPaise > topSalesValue) {
        topSalesValue = row.finalSalesPaise;
        topSalesBranchId = row.branchId;
      }
      if (row.marginSummary.itemsWithCostCount > 0 &&
          row.estimatedGrossMarginPaise > topMarginValue) {
        topMarginValue = row.estimatedGrossMarginPaise;
        topMarginBranchId = row.branchId;
        hasAnyMarginCandidate = true;
      }
      final absVar = row.cashVariancePaise.abs();
      if (absVar > largestAbsVariance) {
        largestAbsVariance = absVar;
        largestAbsVarianceBranchId = row.branchId;
      }
      if (row.lowStockCount > highestLowStock) {
        highestLowStock = row.lowStockCount;
        highestLowStockBranchId = row.branchId;
      }
    }

    rows.sort((BranchComparisonRow a, BranchComparisonRow b) {
      final primary = switch (sortBy) {
        BranchComparisonSortBy.salesDesc =>
          b.finalSalesPaise.compareTo(a.finalSalesPaise),
        BranchComparisonSortBy.marginDesc =>
          b.estimatedGrossMarginPaise.compareTo(a.estimatedGrossMarginPaise),
        BranchComparisonSortBy.varianceAbsDesc =>
          b.cashVariancePaise.abs().compareTo(a.cashVariancePaise.abs()),
        BranchComparisonSortBy.lowStockDesc =>
          b.lowStockCount.compareTo(a.lowStockCount),
        BranchComparisonSortBy.branchCodeAsc =>
          a.branchCode.compareTo(b.branchCode),
      };
      if (primary != 0) return primary;
      final secondary = b.finalSalesPaise.compareTo(a.finalSalesPaise);
      if (secondary != 0) return secondary;
      return a.branchId.compareTo(b.branchId);
    });

    final consolidatedMargin = _computeConsolidatedMargin(
      branchRows: rows,
      allSoldLines: allIncludedSoldLines,
    );

    return ConsolidatedBranchSummary(
      branches: List<BranchComparisonRow>.unmodifiable(rows),
      totalBranchCount: totalBranchCount,
      activeBranchCount: activeBranchCount,
      totalFinalBillCount: totalFinalBills,
      totalCancelledBillCount: totalCancelledBills,
      totalFinalSalesPaise: totalFinalSales,
      totalCancelledSalesPaise: totalCancelledSales,
      totalDiscountPaise: totalDiscount,
      totalReturnsPaise: totalReturns,
      totalNetSalesPaise: totalNetSales,
      totalCashPaise: totalCash,
      totalUpiPaise: totalUpi,
      totalKhataPaise: totalKhata,
      consolidatedMarginSummary: consolidatedMargin,
      totalCashVariancePaise: totalCashVariance,
      totalExpectedCashPaise: totalExpectedCash,
      totalCountedCashPaise: totalCountedCash,
      reconciledBranchCount: reconciledBranches,
      branchesWithVarianceCount: varianceAlertBranches,
      totalTrackedSkuCount: totalTrackedSkus,
      totalLowStockCount: totalLowStock,
      totalOutOfStockCount: totalOutOfStock,
      totalInTransitIncomingQty: totalInTransit,
      topSalesBranchId: topSalesBranchId,
      topMarginBranchId: hasAnyMarginCandidate ? topMarginBranchId : null,
      largestAbsVarianceBranchId: largestAbsVarianceBranchId,
      highestLowStockBranchId: highestLowStockBranchId,
    );
  }

  static MarginSummary _computeConsolidatedMargin({
    required List<BranchComparisonRow> branchRows,
    required List<SoldLineCostInput> allSoldLines,
  }) {
    final base = MarginCalculator.compute(allSoldLines);

    // Guarantee exact summation parity across branch margin summaries even if
    // a synthetic test fixture supplies cost on a product in one branch only.
    var sumCoveredRevenue = 0;
    var sumCoveredCost = 0;
    var sumMargin = 0;
    var sumWithCost = 0;
    var sumMissingCost = 0;
    for (final row in branchRows) {
      sumCoveredRevenue += row.marginSummary.coveredRevenuePaise;
      sumCoveredCost += row.marginSummary.coveredCostPaise;
      sumMargin += row.marginSummary.estimatedGrossMarginPaise;
      sumWithCost += row.marginSummary.itemsWithCostCount;
      sumMissingCost += row.marginSummary.itemsMissingCostCount;
    }

    if (sumCoveredRevenue == base.coveredRevenuePaise &&
        sumCoveredCost == base.coveredCostPaise &&
        sumMargin == base.estimatedGrossMarginPaise) {
      return base;
    }

    final marginBps = sumCoveredRevenue == 0
        ? 0
        : (sumMargin * 10000) ~/ sumCoveredRevenue;

    return MarginSummary(
      totalRevenuePaise: base.totalRevenuePaise,
      coveredRevenuePaise: sumCoveredRevenue,
      coveredCostPaise: sumCoveredCost,
      estimatedGrossMarginPaise: sumMargin,
      marginBps: marginBps,
      itemsWithCostCount: sumWithCost,
      itemsMissingCostCount: sumMissingCost,
      items: base.items,
    );
  }

  /// Formats an offline plain-text multi-branch summary suitable for OS share
  /// sheets (contains zero customer PII).
  static String formatShareSummary(
    ConsolidatedBranchSummary summary, {
    required String rangeLabel,
    String? shopName,
  }) {
    final buffer = StringBuffer();
    final header = (shopName != null && shopName.trim().isNotEmpty)
        ? '${shopName.trim()} — Multi-Branch Summary'
        : 'BillBench — Multi-Branch Summary';
    buffer.writeln(header);
    buffer.writeln('Period: $rangeLabel');
    buffer.writeln(
      'Total Sales: ${PaiseFormatter.format(summary.totalFinalSalesPaise)} '
      '(${summary.totalFinalBillCount} bills)',
    );
    buffer.writeln(
      'Gross Margin: ${PaiseFormatter.format(summary.totalEstimatedGrossMarginPaise)} '
      '(${summary.consolidatedMarginSummary.formatMarginPercent()})',
    );
    buffer.writeln('Cash Variance: ${summary.formatTotalCashVariance()}');
    buffer.writeln(
      'Low-Stock Alerts: ${summary.totalLowStockCount} '
      '(In-Transit: ${summary.totalInTransitIncomingQty})',
    );
    buffer.writeln('--- Branches (${summary.branches.length}) ---');
    for (final b in summary.branches) {
      buffer.writeln(
        '${b.branchCode} (${b.name}): '
        'Sales ${PaiseFormatter.format(b.finalSalesPaise)}, '
        'Margin ${PaiseFormatter.format(b.estimatedGrossMarginPaise)} (${b.marginSummary.formatMarginPercent()}), '
        'Var ${b.formatCashVariance()}, '
        'Low ${b.lowStockCount}',
      );
    }
    return buffer.toString().trimRight();
  }
}

class _BranchAccumulator {
  _BranchAccumulator(this.descriptor);

  final BranchDescriptorInput descriptor;
  int finalBillCount = 0;
  int cancelledBillCount = 0;
  int finalSalesPaise = 0;
  int cancelledSalesPaise = 0;
  int discountPaise = 0;
  int returnsPaise = 0;
  int cashPaise = 0;
  int upiPaise = 0;
  int khataPaise = 0;
  final List<SoldLineCostInput> soldLines = <SoldLineCostInput>[];

  int shiftExpectedCashPaise = 0;
  int shiftCountedCashPaise = 0;
  int shiftVariancePaise = 0;
  int shiftCount = 0;

  int closingExpectedCashPaise = 0;
  int closingCountedCashPaise = 0;
  int closingVariancePaise = 0;
  int closingCount = 0;

  int trackedSkuCount = 0;
  int lowStockCount = 0;
  int outOfStockCount = 0;
  int inTransitIncomingQty = 0;
}
