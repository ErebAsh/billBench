// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/domain/reports/consolidated_branch_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 175 ConsolidatedBranchMetricsCalculator', () {
    final branches = <BranchDescriptorInput>[
      const BranchDescriptorInput(
        branchId: 1,
        branchCode: 'MAIN',
        name: 'Sharma Kirana Hub',
        role: BranchRole.headOffice,
        status: BranchStatus.active,
        isPrimary: true,
        boundNodeCount: 2,
        lastSyncedAtIso: '2026-12-10T18:00:00Z',
      ),
      const BranchDescriptorInput(
        branchId: 2,
        branchCode: 'NORTH',
        name: 'North Market Outlet',
        role: BranchRole.outlet,
        status: BranchStatus.active,
        boundNodeCount: 1,
        lastSyncedAtIso: '2026-12-10T17:45:00Z',
      ),
      const BranchDescriptorInput(
        branchId: 3,
        branchCode: 'SOUTH',
        name: 'South Gate Depot',
        role: BranchRole.outlet,
        status: BranchStatus.active,
        boundNodeCount: 1,
        lastSyncedAtIso: '2026-12-10T17:30:00Z',
      ),
      const BranchDescriptorInput(
        branchId: 4,
        branchCode: 'OLD',
        name: 'Legacy Kiosk',
        role: BranchRole.outlet,
        status: BranchStatus.inactive,
      ),
    ];

    test('computes exact cross-branch paise summation across sales, margin, variance, and low stock', () {
      final bills = <BranchBillMetricInput>[
        // Branch 1: 2 final bills (₹150.00 + ₹88.00 = ₹238.00), 1 cancelled (₹50.00)
        const BranchBillMetricInput(
          billId: 1,
          branchId: 1,
          createdAtIso: '2026-12-10T09:00:00',
          status: 'final',
          totalPaise: 15000,
          cashPaise: 10000,
          upiPaise: 5000,
        ),
        const BranchBillMetricInput(
          billId: 2,
          branchId: 1,
          createdAtIso: '2026-12-10T11:00:00',
          status: 'final',
          totalPaise: 8800,
          upiPaise: 4400,
          khataPaise: 4400,
        ),
        const BranchBillMetricInput(
          billId: 3,
          branchId: 1,
          createdAtIso: '2026-12-10T12:00:00',
          status: 'cancelled',
          totalPaise: 5000,
        ),
        // Branch 2: 1 final bill (₹120.00)
        const BranchBillMetricInput(
          billId: 4,
          branchId: 2,
          createdAtIso: '2026-12-10T13:00:00',
          status: 'final',
          totalPaise: 12000,
          cashPaise: 12000,
        ),
        // Branch 4 (inactive): ₹500.00 excluded by default
        const BranchBillMetricInput(
          billId: 5,
          branchId: 4,
          createdAtIso: '2026-12-10T14:00:00',
          status: 'final',
          totalPaise: 50000,
          cashPaise: 50000,
        ),
      ];

      final soldLines = <BranchSoldLineCostInput>[
        // Branch 1: Attah 2 kg @ ₹75 selling (₹150 rev), ₹60 cost (₹120 cost) -> ₹30 margin
        const BranchSoldLineCostInput(
          branchId: 1,
          productId: 10,
          productName: 'Atta',
          unit: ProductUnit.kg,
          qty: 2000,
          revenuePaise: 15000,
          unitCostPaise: 6000,
        ),
        // Branch 1: Sugar 2 kg @ ₹44 selling (₹88 rev), uncosted
        const BranchSoldLineCostInput(
          branchId: 1,
          productId: 11,
          productName: 'Sugar',
          unit: ProductUnit.kg,
          qty: 2000,
          revenuePaise: 8800,
        ),
        // Branch 2: Rice 3 piece @ ₹40 selling (₹120 rev), ₹31 cost (₹93 cost) -> ₹27 margin
        const BranchSoldLineCostInput(
          branchId: 2,
          productId: 12,
          productName: 'Rice Pack',
          unit: ProductUnit.piece,
          qty: 3,
          revenuePaise: 12000,
          unitCostPaise: 3100,
        ),
      ];

      final returns = <BranchSalesReturnInput>[
        const BranchSalesReturnInput(branchId: 1, totalRefundPaise: 1800),
      ];

      // Branch 1 has closed shift (+₹25.00 over) AND day_closing (-₹99.00) -> shift wins
      // Branch 2 has only day_closing (-₹15.00 short) -> day_closing used
      // Branch 3 has neither -> Pending (0)
      final shiftVariances = <BranchShiftVarianceInput>[
        const BranchShiftVarianceInput(
          branchId: 1,
          expectedCashPaise: 10000,
          countedCashPaise: 12500,
          variancePaise: 2500,
        ),
      ];
      final dayClosings = <BranchDayClosingVarianceInput>[
        const BranchDayClosingVarianceInput(
          branchId: 1,
          businessDate: '2026-12-10',
          expectedCashPaise: 10000,
          countedCashPaise: 100,
        ),
        const BranchDayClosingVarianceInput(
          branchId: 2,
          businessDate: '2026-12-10',
          expectedCashPaise: 12000,
          countedCashPaise: 10500,
        ),
      ];

      final stockLevels = <BranchStockLevelInput>[
        const BranchStockLevelInput(
          branchId: 1,
          productId: 10,
          stockQty: 20000,
          lowStockQty: 5000,
        ),
        const BranchStockLevelInput(
          branchId: 1,
          productId: 11,
          stockQty: 1000,
          lowStockQty: 2000,
        ),
        const BranchStockLevelInput(
          branchId: 2,
          productId: 10,
          stockQty: 0,
          lowStockQty: 5000,
        ),
        const BranchStockLevelInput(
          branchId: 2,
          productId: 12,
          stockQty: 2,
          lowStockQty: 5,
        ),
        const BranchStockLevelInput(
          branchId: 3,
          productId: 10,
          stockQty: 3000,
          lowStockQty: 3000,
        ),
      ];

      final summary = ConsolidatedBranchMetricsCalculator.compute(
        branches: branches,
        bills: bills,
        soldLines: soldLines,
        salesReturns: returns,
        shiftVariances: shiftVariances,
        dayClosings: dayClosings,
        stockLevels: stockLevels,
        inTransitIncomingByBranch: const <int, int>{2: 4, 3: 6},
      );

      expect(summary.verifySummationParity(), isTrue);
      expect(summary.totalBranchCount, 4);
      expect(summary.activeBranchCount, 3);
      expect(summary.branches.length, 3);

      // Consolidated totals across active branches 1 + 2 + 3
      expect(summary.totalFinalBillCount, 3);
      expect(summary.totalCancelledBillCount, 1);
      expect(summary.totalFinalSalesPaise, 35800); // 23800 + 12000 + 0
      expect(summary.totalReturnsPaise, 1800);
      expect(summary.totalNetSalesPaise, 34000);
      expect(summary.totalCashPaise, 22000);
      expect(summary.totalUpiPaise, 9400);
      expect(summary.totalKhataPaise, 4400);

      // Gross margin: Branch 1 (3000) + Branch 2 (2700) = 5700 paise
      expect(summary.totalEstimatedGrossMarginPaise, 5700);
      expect(summary.consolidatedMarginSummary.coveredRevenuePaise, 27000);
      expect(summary.consolidatedMarginSummary.coveredCostPaise, 21300);
      expect(summary.consolidatedMarginSummary.itemsMissingCostCount, 1);

      // Cash variance: Branch 1 (+2500 shift) + Branch 2 (-1500 closing) = +1000
      expect(summary.totalCashVariancePaise, 1000);
      expect(summary.reconciledBranchCount, 2);
      expect(summary.branchesWithVarianceCount, 2);
      expect(summary.formatTotalCashVariance(), '+₹10.00');

      // Low stock: Branch 1 (1) + Branch 2 (2) + Branch 3 (1) = 4
      expect(summary.totalLowStockCount, 4);
      expect(summary.totalOutOfStockCount, 1);
      expect(summary.totalInTransitIncomingQty, 10);

      // Outlier pointers
      expect(summary.topSalesBranchId, 1);
      expect(summary.topMarginBranchId, 1);
      expect(summary.largestAbsVarianceBranchId, 1);
      expect(summary.highestLowStockBranchId, 2);

      // Per-branch checks
      final b1 = summary.branches.firstWhere((e) => e.branchId == 1);
      final b2 = summary.branches.firstWhere((e) => e.branchId == 2);
      final b3 = summary.branches.firstWhere((e) => e.branchId == 3);
      expect(b1.cashVarianceSource, BranchCashVarianceSource.cashShifts);
      expect(b1.formatCashVariance(), '+₹25.00');
      expect(b2.cashVarianceSource, BranchCashVarianceSource.dayClosings);
      expect(b2.formatCashVariance(), '-₹15.00');
      expect(b3.cashVarianceSource, BranchCashVarianceSource.none);
      expect(b3.formatCashVariance(), 'Pending');
    });

    test('supports all sort orders, inactive toggle, and PII-free share formatting', () {
      final bills = <BranchBillMetricInput>[
        const BranchBillMetricInput(
          billId: 1,
          branchId: 1,
          createdAtIso: '2026-12-10T10:00:00',
          status: 'final',
          totalPaise: 10000,
          cashPaise: 10000,
        ),
        const BranchBillMetricInput(
          billId: 2,
          branchId: 2,
          createdAtIso: '2026-12-10T10:00:00',
          status: 'final',
          totalPaise: 25000,
          cashPaise: 25000,
        ),
        const BranchBillMetricInput(
          billId: 3,
          branchId: 4,
          createdAtIso: '2026-12-10T10:00:00',
          status: 'final',
          totalPaise: 5000,
          cashPaise: 5000,
        ),
      ];
      final stockLevels = <BranchStockLevelInput>[
        const BranchStockLevelInput(
          branchId: 1,
          productId: 1,
          stockQty: 1,
          lowStockQty: 5,
        ),
        const BranchStockLevelInput(
          branchId: 1,
          productId: 2,
          stockQty: 1,
          lowStockQty: 5,
        ),
        const BranchStockLevelInput(
          branchId: 3,
          productId: 1,
          stockQty: 1,
          lowStockQty: 5,
        ),
      ];
      final shifts = <BranchShiftVarianceInput>[
        const BranchShiftVarianceInput(
          branchId: 3,
          expectedCashPaise: 5000,
          countedCashPaise: 3000,
          variancePaise: -2000,
        ),
        const BranchShiftVarianceInput(
          branchId: 1,
          expectedCashPaise: 5000,
          countedCashPaise: 5500,
          variancePaise: 500,
        ),
      ];

      final byLowStock = ConsolidatedBranchMetricsCalculator.compute(
        branches: branches,
        bills: bills,
        soldLines: const <BranchSoldLineCostInput>[],
        shiftVariances: shifts,
        stockLevels: stockLevels,
        includeInactiveBranches: true,
        sortBy: BranchComparisonSortBy.lowStockDesc,
      );
      expect(byLowStock.verifySummationParity(), isTrue);
      expect(byLowStock.branches.length, 4);
      expect(byLowStock.branches.first.branchId, 1);
      expect(byLowStock.totalFinalSalesPaise, 40000);

      final byVariance = ConsolidatedBranchMetricsCalculator.compute(
        branches: branches,
        bills: bills,
        soldLines: const <BranchSoldLineCostInput>[],
        shiftVariances: shifts,
        stockLevels: stockLevels,
        sortBy: BranchComparisonSortBy.varianceAbsDesc,
      );
      expect(byVariance.branches.first.branchId, 3);

      final byCode = ConsolidatedBranchMetricsCalculator.compute(
        branches: branches,
        bills: bills,
        soldLines: const <BranchSoldLineCostInput>[],
        sortBy: BranchComparisonSortBy.branchCodeAsc,
      );
      expect(
        byCode.branches.map((e) => e.branchCode).toList(),
        <String>['MAIN', 'NORTH', 'SOUTH'],
      );

      final text = ConsolidatedBranchMetricsCalculator.formatShareSummary(
        byVariance,
        rangeLabel: '10 Dec 2026',
        shopName: 'Sharma Kirana',
      );
      expect(text, contains('Sharma Kirana — Multi-Branch Summary'));
      expect(text, contains('Total Sales: ₹350.00'));
      expect(text, contains('SOUTH (South Gate Depot)'));
      expect(text, contains('Var -₹20.00'));
    });
  });
}
