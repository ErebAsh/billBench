// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/inventory/expiry_markdown_planner.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:flutter_test/flutter_test.dart';

BatchClearanceCandidate _candidate({
  required int batchId,
  int productId = 1,
  String productName = 'Sugar',
  String? localName = 'चीनी',
  ProductUnit unit = ProductUnit.kg,
  String batchNo = 'LOT-1',
  int mrpPaise = 5000,
  int sellingPricePaise = 5000,
  int costPaise = 4000,
  int qtyRemaining = 2000,
  String expiryDate = '2026-12-26',
  String? barcode,
}) {
  return BatchClearanceCandidate(
    batchId: batchId,
    productId: productId,
    productName: productName,
    localName: localName,
    unit: unit,
    batchNo: batchNo,
    mrpPaise: mrpPaise,
    sellingPricePaise: sellingPricePaise,
    costPaise: costPaise,
    qtyRemaining: qtyRemaining,
    expiryDate: expiryDate,
    barcode: barcode,
  );
}

void main() {
  group('Phase 160 ExpiryMarkdownPlanner Integer Math & Margin Floor', () {
    test('computes half-up integer-paise markdowns and clamps strictly to margin floor', () {
      // ₹100.00 (10000p) MRP, ₹82.00 (8200p) cost, 25% discount -> raw ₹75.00,
      // clamped at 0% cost floor = ₹82.00 (8200p, 18% effective OFF).
      final clampedCost = ExpiryMarkdownPlanner.computeClearancePrice(
        originalPricePaise: 10000,
        costPaise: 8200,
        requestedDiscountPct: 25,
        minMarginBps: 0,
      );
      expect(clampedCost.clearanceUnitPricePaise, 8200);
      expect(clampedCost.discountPerUnitPaise, 1800);
      expect(clampedCost.effectiveDiscountPct, 18);
      expect(clampedCost.clampedByMarginFloor, isTrue);
      expect(clampedCost.marginEvaluation.status, MarginStatus.zeroMargin);

      // +10% min margin (1000 bps) over ₹81.00 (8100p) cost -> ceil(8100*10000/9000) = 9000p (₹90.00).
      final clampedMargin10 = ExpiryMarkdownPlanner.computeClearancePrice(
        originalPricePaise: 10000,
        costPaise: 8100,
        requestedDiscountPct: 25,
        minMarginBps: 1000,
      );
      expect(clampedMargin10.floorPricePaise, 9000);
      expect(clampedMargin10.clearanceUnitPricePaise, 9000);
      expect(clampedMargin10.clampedByMarginFloor, isTrue);
      expect(clampedMargin10.marginEvaluation.marginBps, greaterThanOrEqualTo(1000));

      // Allowing below-cost clearance lifts clamp and computes exact ₹75.00.
      final belowCostAllowed = ExpiryMarkdownPlanner.computeClearancePrice(
        originalPricePaise: 10000,
        costPaise: 8200,
        requestedDiscountPct: 25,
        minMarginBps: 1000,
        allowBelowCost: true,
      );
      expect(belowCostAllowed.clearanceUnitPricePaise, 7500);
      expect(belowCostAllowed.clampedByMarginFloor, isFalse);
      expect(belowCostAllowed.marginEvaluation.status, MarginStatus.belowCost);
    });

    test('never produces negative unit prices or float drift across 600+ price/cost/discount combinations', () {
      const prices = <int>[0, 1, 50, 99, 100, 333, 999, 2500, 4499, 12345, 99999];
      const costs = <int?>[null, 0, 1, 45, 200, 1800, 4400, 15000, 120000];
      const pcts = <int>[0, 5, 10, 15, 25, 50, 75, 95];
      const floors = <int>[0, 500, 1000, 2000];

      var checked = 0;
      for (final price in prices) {
        for (final cost in costs) {
          for (final pct in pcts) {
            for (final floor in floors) {
              final q = ExpiryMarkdownPlanner.computeClearancePrice(
                originalPricePaise: price,
                costPaise: cost,
                requestedDiscountPct: pct,
                minMarginBps: floor,
                allowBelowCost: false,
              );
              expect(q.clearanceUnitPricePaise, greaterThanOrEqualTo(0));
              expect(q.clearanceUnitPricePaise, lessThanOrEqualTo(price));
              expect(q.discountPerUnitPaise, price - q.clearanceUnitPricePaise);
              if (cost != null && cost > 0 && cost <= price && floor == 0) {
                expect(q.clearanceUnitPricePaise, greaterThanOrEqualTo(cost));
              }
              checked += 1;
            }
          }
        }
      }
      expect(checked, greaterThan(600));
    });

    test('rejects invalid percentages or negative prices cleanly', () {
      expect(
        () => ExpiryMarkdownPlanner.computeClearancePrice(
          originalPricePaise: -1,
          costPaise: 100,
          requestedDiscountPct: 10,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => ExpiryMarkdownPlanner.computeClearancePrice(
          originalPricePaise: 1000,
          costPaise: 500,
          requestedDiscountPct: 96,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 160 ExpiryMarkdownPlanner Queue & Shelf Labels', () {
    test('buckets batches across 7/15/30-day windows in FEFO order and blocks expired labels', () {
      final asOf = DateTime.utc(2026, 12, 20);
      final candidates = <BatchClearanceCandidate>[
        _candidate(batchId: 1, batchNo: 'EXP-OLD', expiryDate: '2026-12-18'), // -2d (expired)
        _candidate(batchId: 2, batchNo: 'CRIT-5D', expiryDate: '2026-12-25'), // +5d (<=7d -> 25%)
        _candidate(batchId: 3, batchNo: 'URG-12D', expiryDate: '2027-01-01'), // +12d (<=15d -> 15%)
        _candidate(batchId: 4, batchNo: 'WATCH-24D', expiryDate: '2027-01-13'), // +24d (<=30d -> 10%)
        _candidate(batchId: 5, batchNo: 'SAFE-45D', expiryDate: '2027-02-03'), // +45d (outside 30d)
      ];

      final queue30 = ExpiryMarkdownPlanner.buildQueue(
        candidates: candidates,
        asOf: asOf,
        policy: const ExpiryMarkdownPolicy(windowDays: 30),
      );
      expect(queue30.totalFlaggedCount, 4);
      expect(queue30.expiredCount, 1);
      expect(queue30.within7Count, 1);
      expect(queue30.within15Count, 1);
      expect(queue30.within30Count, 1);
      expect(queue30.actionableClearanceCount, 3);
      expect(
        queue30.proposals.map((p) => p.candidate.batchNo).toList(),
        <String>['EXP-OLD', 'CRIT-5D', 'URG-12D', 'WATCH-24D'],
      );
      expect(queue30.proposals[0].isExpiredBlocked, isTrue);
      expect(queue30.proposals[1].quote.requestedDiscountPct, 25);
      // 5000p - 25% = 3750p, but costPaise=4000 clamps it to 4000p!
      expect(queue30.proposals[1].quote.clearanceUnitPricePaise, 4000);
      expect(queue30.proposals[1].quote.clampedByMarginFloor, isTrue);

      expect(queue30.proposals[2].quote.requestedDiscountPct, 15);
      expect(queue30.proposals[2].quote.clearanceUnitPricePaise, 4250);
      expect(queue30.proposals[3].quote.requestedDiscountPct, 10);
      expect(queue30.proposals[3].quote.clearanceUnitPricePaise, 4500);

      // 7-day window includes only expired + <=7d lots.
      final queue7 = ExpiryMarkdownPlanner.buildQueue(
        candidates: candidates,
        asOf: asOf,
        policy: const ExpiryMarkdownPolicy(windowDays: 7),
      );
      expect(queue7.totalFlaggedCount, 2);

      // Shelf label builder rejects expired lots and encodes SP<code> + exact clearance paise for valid lots.
      expect(
        () => ExpiryMarkdownPlanner.buildClearanceShelfLabel(
          proposal: queue30.proposals[0],
          shopName: 'Sharma Kirana',
          packedAt: asOf,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final label = ExpiryMarkdownPlanner.buildClearanceShelfLabel(
        proposal: queue30.proposals[2],
        shopName: 'Sharma Kirana',
        packedAt: asOf,
      );
      expect(label.code, 'SP1');
      expect(label.unitPricePaise, 4250);
      expect(label.pricePaise, 4250);
      expect(label.productName, contains('15% OFF'));
    });
  });
}
