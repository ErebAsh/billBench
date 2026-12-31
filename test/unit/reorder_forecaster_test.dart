// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/inventory/reorder_forecaster.dart';
import 'package:flutter_test/flutter_test.dart';

List<SkuDailyDemandPoint> _series({
  required List<int> sold,
  List<int>? eodStock,
  DateTime? startDate,
}) {
  final start = startDate ?? DateTime(2026, 12, 1);
  return List<SkuDailyDemandPoint>.generate(sold.length, (int idx) {
    final day = DateTime(start.year, start.month, start.day + idx);
    final yyyy = day.year.toString().padLeft(4, '0');
    final mm = day.month.toString().padLeft(2, '0');
    final dd = day.day.toString().padLeft(2, '0');
    return SkuDailyDemandPoint(
      date: '$yyyy-$mm-$dd',
      soldQty: sold[idx],
      endOfDayStockQty: eodStock != null ? eodStock[idx] : 20,
    );
  });
}

void main() {
  group('Phase 161 ReorderForecaster Integer Math & Velocity', () {
    test('computes steady integer velocity, days of cover, and pack-rounded qty', () {
      // 28 days * 3 pc/day steady sales -> velocity = 3000 milli-pc/day.
      // Current stock = 6 pc -> daysOfCover = 2.0 d (20 tenths) -> critical (<= 2d lead).
      // Horizon = lead(2) + cover(7) = 9 days -> target = 27 pc, deficit = 21 pc.
      // Pack size 6 -> rounds up to 24 pc at ₹40.00 = ₹960.00 (96000p).
      final rec = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 1,
          name: 'Biscuit Pack',
          unit: ProductUnit.piece,
          currentStockQty: 6,
          lowStockQty: 5,
          unitCostPaise: 4000,
          sellingPricePaise: 5000,
          packSizeQty: 6,
          supplierId: 10,
          supplierName: 'Metro Traders',
          dailyHistory: _series(sold: List<int>.filled(28, 3)),
        ),
      );

      expect(rec.velocityMilliPerDay, 3000);
      expect(rec.eligibleDays, 28);
      expect(rec.excludedStockoutDays, 0);
      expect(rec.daysOfCoverTenths, 20);
      expect(rec.urgency, ReorderUrgency.critical);
      expect(rec.targetStockQty, 27);
      expect(rec.suggestedOrderQty, 24);
      expect(rec.estimatedCostPaise, 96000);
      expect(ReorderForecaster.formatVelocity(rec.velocityMilliPerDay, ProductUnit.piece), '3 pc/day');
      expect(ReorderForecaster.formatDaysOfCover(rec.daysOfCoverTenths), '2 d');
    });

    test('WMA recency weights favor recent ramp-up over older seasonal burst', () {
      // 4 equal buckets of 7 days (total 28 days), weights [4, 3, 2, 1] newest->oldest.
      // Old burst: week 1 (oldest, w=1) sold 8/day; weeks 2..4 sold 2/day.
      final oldBurst = <int>[
        ...List<int>.filled(7, 8),
        ...List<int>.filled(21, 2),
      ];
      // Recent surge: weeks 1..3 sold 2/day; week 4 (newest, w=4) sold 8/day.
      final recentSurge = <int>[
        ...List<int>.filled(21, 2),
        ...List<int>.filled(7, 8),
      ];

      final oldRec = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 1,
          name: 'Seasonal Drink Old',
          unit: ProductUnit.piece,
          currentStockQty: 5,
          lowStockQty: 2,
          unitCostPaise: 1500,
          sellingPricePaise: 2000,
          dailyHistory: _series(sold: oldBurst),
        ),
      );

      final recentRec = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 2,
          name: 'Seasonal Drink Recent',
          unit: ProductUnit.piece,
          currentStockQty: 5,
          lowStockQty: 2,
          unitCostPaise: 1500,
          sellingPricePaise: 2000,
          dailyHistory: _series(sold: recentSurge),
        ),
      );

      // Same total sales across 28 days (56 + 42 = 98).
      expect(oldRec.totalSoldInWindow, 98);
      expect(recentRec.totalSoldInWindow, 98);
      // Old burst: ((8*1 + 2*(2+3+4)) * 7 * 1000) / (10 * 7) = 2600 milli-pc/day.
      expect(oldRec.velocityMilliPerDay, 2600);
      // Recent surge: ((8*4 + 2*(3+2+1)) * 7 * 1000) / (10 * 7) = 4400 milli-pc/day.
      expect(recentRec.velocityMilliPerDay, 4400);
      expect(recentRec.velocityMilliPerDay, greaterThan(oldRec.velocityMilliPerDay));
      expect(recentRec.suggestedOrderQty, greaterThan(oldRec.suggestedOrderQty));
    });

    test('excludes anomalous stockout days from WMA velocity calculation', () {
      // Days 0..13 stocked (sold 4/day), Days 14..27 out of stock (sold 0, eodStock 0).
      final sold = <int>[
        ...List<int>.filled(14, 4),
        ...List<int>.filled(14, 0),
      ];
      final stock = <int>[
        ...List<int>.filled(14, 10),
        ...List<int>.filled(14, 0),
      ];

      final excludedRec = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 3,
          name: 'Amul Butter 100g',
          unit: ProductUnit.piece,
          currentStockQty: 0,
          lowStockQty: 5,
          unitCostPaise: 5200,
          sellingPricePaise: 5800,
          dailyHistory: _series(sold: sold, eodStock: stock),
        ),
        policy: const ReorderForecastPolicy(excludeStockoutDays: true),
      );

      final unadjustedRec = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 3,
          name: 'Amul Butter 100g',
          unit: ProductUnit.piece,
          currentStockQty: 0,
          lowStockQty: 5,
          unitCostPaise: 5200,
          sellingPricePaise: 5800,
          dailyHistory: _series(sold: sold, eodStock: stock),
        ),
        policy: const ReorderForecastPolicy(excludeStockoutDays: false),
      );

      expect(excludedRec.excludedStockoutDays, 14);
      expect(excludedRec.eligibleDays, 14);
      expect(excludedRec.velocityMilliPerDay, 4000);
      expect(excludedRec.daysOfCoverTenths, 0);
      expect(excludedRec.urgency, ReorderUrgency.critical);
      //Horizon 9d * 4/day = 36 pc.
      expect(excludedRec.suggestedOrderQty, 36);

      // Without exclusion, recent zero-stock weeks heavily drag velocity down!
      expect(unadjustedRec.excludedStockoutDays, 0);
      expect(unadjustedRec.eligibleDays, 28);
      expect(unadjustedRec.velocityMilliPerDay, lessThan(2000));
    });

    test('handles zero-sales, empty history, and 100% stockout edge cases without divide-by-zero', () {
      // Stagnant item with existing stock above lowStockQty -> no reorder.
      final stagnant = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 4,
          name: 'Saffron Box',
          unit: ProductUnit.piece,
          currentStockQty: 12,
          lowStockQty: 3,
          unitCostPaise: 25000,
          sellingPricePaise: 32000,
          dailyHistory: _series(sold: List<int>.filled(28, 0)),
        ),
      );
      expect(stagnant.velocityMilliPerDay, 0);
      expect(stagnant.daysOfCoverTenths, isNull);
      expect(stagnant.urgency, ReorderUrgency.stagnant);
      expect(stagnant.suggestedOrderQty, 0);
      expect(ReorderForecaster.formatDaysOfCover(stagnant.daysOfCoverTenths), 'No sales');

      // Brand-new / 100% stockout SKU at 0 stock with lowStockQty = 10 -> triggers floor restock.
      final allStockedOut = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 5,
          name: 'New Oil Can',
          unit: ProductUnit.litre,
          currentStockQty: 0,
          lowStockQty: 10000,
          unitCostPaise: 14000,
          sellingPricePaise: 16500,
          dailyHistory: _series(
            sold: List<int>.filled(14, 0),
            eodStock: List<int>.filled(14, 0),
          ),
        ),
      );
      expect(allStockedOut.velocityMilliPerDay, 0);
      expect(allStockedOut.eligibleDays, 0);
      expect(allStockedOut.excludedStockoutDays, 14);
      expect(allStockedOut.urgency, ReorderUrgency.critical);
      expect(allStockedOut.suggestedOrderQty, 10000);
      expect(allStockedOut.estimatedCostPaise, 140000); // 10L * ₹140 = ₹1,400.00

      // Empty history with healthy stock -> no error, no reorder.
      final emptyHealthy = ReorderForecaster.evaluateSku(
        input: const SkuForecastInput(
          productId: 6,
          name: 'Salt Pack',
          unit: ProductUnit.piece,
          currentStockQty: 20,
          lowStockQty: 5,
          unitCostPaise: 2000,
          sellingPricePaise: 2500,
          dailyHistory: <SkuDailyDemandPoint>[],
        ),
      );
      expect(emptyHealthy.velocityMilliPerDay, 0);
      expect(emptyHealthy.suggestedOrderQty, 0);
    });

    test('computes exact sub-unit kg/litre forecast and integer-paise line costs', () {
      // Loose Sugar sold 1500g/day (1.5 kg/day), currently 3000g left (2.0 d cover).
      // Cost ₹40.00/kg (4000p/1000g). Horizon 9d = 13500g -> deficit 10500g.
      // With 1000g packSize -> rounds up to 11000g (11 kg) -> ₹440.00 (44000p).
      final sugar = ReorderForecaster.evaluateSku(
        input: SkuForecastInput(
          productId: 7,
          name: 'Sugar Loose',
          unit: ProductUnit.kg,
          currentStockQty: 3000,
          lowStockQty: 2000,
          unitCostPaise: 4000,
          sellingPricePaise: 4600,
          packSizeQty: 1000,
          dailyHistory: _series(sold: List<int>.filled(14, 1500)),
        ),
      );
      expect(sugar.velocityMilliPerDay, 1500000);
      expect(sugar.daysOfCoverTenths, 20);
      expect(sugar.suggestedOrderQty, 11000);
      expect(sugar.estimatedCostPaise, 44000);
      expect(
        ReorderForecaster.formatVelocity(sugar.velocityMilliPerDay, ProductUnit.kg),
        '1.5 kg/day',
      );
    });

    test('groups by primary supplier and enforces deterministic budget ceiling', () {
      final inputs = <SkuForecastInput>[
        // P1: Critical, ₹50 each, needs 10 -> ₹500.00 (50,000p), Supplier A.
        SkuForecastInput(
          productId: 101,
          name: 'Urgent Milk',
          unit: ProductUnit.piece,
          currentStockQty: 0,
          lowStockQty: 10,
          unitCostPaise: 5000,
          sellingPricePaise: 6000,
          supplierId: 1,
          supplierName: 'Dairy Hub',
          supplierPhone: '9876543210',
          dailyHistory: _series(sold: List<int>.filled(10, 2)),
        ),
        // P2: ReorderSoon, 3d cover, ₹100/pc, needs 15 -> ₹1,500.00 (150,000p), Supplier A.
        SkuForecastInput(
          productId: 102,
          name: 'Paneer 200g',
          unit: ProductUnit.piece,
          currentStockQty: 6,
          lowStockQty: 5,
          unitCostPaise: 10000,
          sellingPricePaise: 12000,
          packSizeQty: 5,
          supplierId: 1,
          supplierName: 'Dairy Hub',
          supplierPhone: '9876543210',
          dailyHistory: _series(sold: List<int>.filled(10, 2)),
        ),
        // P3: ReorderSoon, 4d cover, ₹200/pc, needs 5 -> ₹1,000.00 (100,000p), Unassigned supplier.
        SkuForecastInput(
          productId: 103,
          name: 'Specialty Sauce',
          unit: ProductUnit.piece,
          currentStockQty: 4,
          lowStockQty: 3,
          unitCostPaise: 20000,
          sellingPricePaise: 25000,
          dailyHistory: _series(sold: List<int>.filled(10, 1)),
        ),
      ];

      // Total uncapped suggested: P1 requires 18 (9d*2) = ₹900; P2 deficit 12 -> 15 packs = ₹1500;
      // P3 deficit 5 = ₹1000 -> Total = ₹3,400 (340,000p).
      final uncapped = ReorderForecaster.buildPlan(inputs: inputs);
      expect(uncapped.actionableSkuCount, 3);
      expect(uncapped.supplierGroups.length, 2);
      expect(uncapped.supplierGroups.first.supplierName, 'Dairy Hub');
      expect(uncapped.supplierGroups.last.isUnassigned, isTrue);
      expect(uncapped.totalSuggestedCostPaise, 340000);
      expect(uncapped.totalAllocatedCostPaise, 340000);

      // Apply ₹1,900 budget cap (190,000p):
      // P1 (Critical, ₹900) -> full included, remaining ₹1,000.
      // P2 (3d cover, ₹1,500 needed in 5-pack ₹500 lots) -> partial 10 packs = ₹1,000! Remaining ₹0.
      // P3 (4d cover) -> deferredByBudget!
      final capped = ReorderForecaster.buildPlan(
        inputs: inputs,
        budgetCeilingPaise: 190000,
      );
      expect(capped.totalAllocatedCostPaise, lessThanOrEqualTo(190000));
      expect(capped.totalAllocatedCostPaise, 190000);
      expect(capped.remainingBudgetPaise, 0);
      expect(
        capped.totalAllocatedCostPaise + capped.totalDeferredCostPaise,
        capped.totalSuggestedCostPaise,
      );

      final dairyGroup = capped.supplierGroups.first;
      expect(dairyGroup.includedCount, 2);
      expect(dairyGroup.deferredCount, 0);
      expect(dairyGroup.totalAllocatedCostPaise, 190000);

      final p2 = dairyGroup.items.firstWhere(
        (SkuReorderRecommendation r) => r.input.productId == 102,
      );
      expect(p2.allocatedQty, 10);
      expect(p2.budgetStatus, ReorderBudgetStatus.includedPartial);

      final unassignedGroup = capped.supplierGroups.last;
      expect(unassignedGroup.deferredCount, 1);
      expect(unassignedGroup.items.single.budgetStatus, ReorderBudgetStatus.deferredByBudget);

      final shareText = ReorderForecaster.formatSupplierShareText(
        dairyGroup,
        shopName: 'Sharma Kirana',
      );
      expect(shareText, contains('Sharma Kirana — Restock Order'));
      expect(shareText, contains('Supplier: Dairy Hub'));
      expect(shareText, contains('Urgent Milk'));
      expect(shareText, contains('₹1,900.00'));
    });

    test('rejects negative budget ceiling and empty/negative weights', () {
      expect(
        () => ReorderForecaster.buildPlan(
          inputs: const <SkuForecastInput>[],
          budgetCeilingPaise: -100,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => ReorderForecaster.evaluateSku(
          input: const SkuForecastInput(
            productId: 1,
            name: 'X',
            unit: ProductUnit.piece,
            currentStockQty: 0,
            lowStockQty: 0,
            unitCostPaise: 100,
            sellingPricePaise: 200,
            dailyHistory: <SkuDailyDemandPoint>[],
          ),
          policy: const ReorderForecastPolicy(bucketWeights: <int>[0, 0, 0, 0]),
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
