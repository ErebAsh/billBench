// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 165: LoyaltyCalculator Pure Integer-Paise Engine', () {
    final now = DateTime.utc(2026, 12, 15, 10, 0);

    test('computes floor-step earned points and expiry ISO without floats', () {
      const policy = LoyaltyPolicy(
        enabled: true,
        earnSpendStepPaise: 10000, // ₹100
        earnPointsPerStep: 2,
        minBillPaiseForEarn: 15000, // ₹150
        pointValuePaise: 50, // ₹0.50/pt
        maxRedeemBps: 5000,
        minRedeemPoints: 5,
        expiryDays: 30,
        allowEarnOnKhata: false,
      );

      // Below minBillPaiseForEarn (₹149.99) -> 0 pts
      final belowMin = LoyaltyCalculator.computeEarnQuote(
        policy: policy,
        cashPaise: 14999,
        upiPaise: 0,
        khataPaise: 5000, // excluded because allowEarnOnKhata=false
        billTimestamp: now,
      );
      expect(belowMin.earnedPoints, 0);
      expect(belowMin.expiresAtIso, isNull);

      // ₹299.00 cash+upi -> 2 steps * 2 = 4 pts
      final earned = LoyaltyCalculator.computeEarnQuote(
        policy: policy,
        cashPaise: 19900,
        upiPaise: 10000,
        khataPaise: 5000,
        billTimestamp: now,
      );
      expect(earned.eligibleSpendPaise, 29900);
      expect(earned.earnedPoints, 4);
      expect(earned.paiseEquivalent, 200);
      expect(
        earned.expiresAtIso,
        now.add(const Duration(days: 30)).toIso8601String(),
      );

      // When allowEarnOnKhata=true, Khata portion counts -> ₹349 -> 3 steps * 2 = 6 pts
      final withKhata = LoyaltyCalculator.computeEarnQuote(
        policy: policy.copyWith(allowEarnOnKhata: true),
        cashPaise: 19900,
        upiPaise: 10000,
        khataPaise: 5000,
        billTimestamp: now,
      );
      expect(withKhata.earnedPoints, 6);
    });

    test('enforces redemption bounds, min points, and maxRedeemBps cap', () {
      const policy = LoyaltyPolicy(
        enabled: true,
        earnSpendStepPaise: 10000,
        earnPointsPerStep: 1,
        minBillPaiseForEarn: 10000,
        pointValuePaise: 100, // ₹1/pt
        maxRedeemBps: 5000, // 50%
        minRedeemPoints: 5,
      );

      // Bill ₹200 (20000p) -> 50% cap = ₹100 -> max 100 pts; available 40 -> max 40 pts
      expect(
        LoyaltyCalculator.maxRedeemablePoints(
          policy: policy,
          availablePoints: 40,
          billTotalPaise: 20000,
        ),
        40,
      );

      // Bill ₹150 (15000p) -> 50% cap = ₹75 -> max 75 pts even if 200 available
      expect(
        LoyaltyCalculator.maxRedeemablePoints(
          policy: policy,
          availablePoints: 200,
          billTotalPaise: 15000,
        ),
        75,
      );

      expect(
        () => LoyaltyCalculator.validateAndQuoteRedemption(
          policy: policy,
          pointsToRedeem: 4,
          availablePoints: 50,
          billTotalPaise: 20000,
          hasCustomer: true,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => LoyaltyCalculator.validateAndQuoteRedemption(
          policy: policy,
          pointsToRedeem: 76,
          availablePoints: 200,
          billTotalPaise: 15000,
          hasCustomer: true,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final valid = LoyaltyCalculator.validateAndQuoteRedemption(
        policy: policy,
        pointsToRedeem: 50,
        availablePoints: 200,
        billTotalPaise: 15000,
        hasCustomer: true,
      );
      expect(valid.redeemedPaise, 5000);
    });

    test('FIFO expiry consumes redeemed points from oldest lots first', () {
      final plan = LoyaltyCalculator.planFifoExpiry(
        earnLots: <LoyaltyEarnLot>[
          const LoyaltyEarnLot(
            entryId: 1,
            points: 10,
            pointValuePaiseSnapshot: 100,
            expiresAtIso: '2026-12-01T10:00:00.000Z', // expired
          ),
          const LoyaltyEarnLot(
            entryId: 2,
            points: 15,
            pointValuePaiseSnapshot: 100,
            expiresAtIso: '2026-12-10T10:00:00.000Z', // expired
          ),
          const LoyaltyEarnLot(
            entryId: 3,
            points: 20,
            pointValuePaiseSnapshot: 100,
            expiresAtIso: '2026-12-20T10:00:00.000Z', // expiring within 7d
          ),
        ],
        totalRestoresAndPositiveAdjustments: 0,
        totalNonExpiryDebits: 14, // consumed all 10 of lot 1 + 4 of lot 2
        alreadyExpiredByEarnId: const <int, int>{},
        asOf: DateTime.utc(2026, 12, 15, 10, 0),
      );

      expect(plan.expiredActions, hasLength(1));
      expect(plan.expiredActions.single.sourceEarnEntryId, 2);
      expect(plan.expiredActions.single.pointsToExpire, 11);
      expect(plan.totalPointsToExpire, 11);
      expect(plan.expiringSoonPoints, 20);
    });

    test('computes proportional return clawbacks and validates 5-way split tender', () {
      expect(
        LoyaltyCalculator.computeReturnClawback(
          originalEarnedPoints: 10,
          alreadyReversedPoints: 2,
          returnedPaise: 5000,
          billTotalPaise: 10000,
        ),
        5,
      );
      expect(
        LoyaltyCalculator.computeReturnClawback(
          originalEarnedPoints: 10,
          alreadyReversedPoints: 6,
          returnedPaise: 10000,
          billTotalPaise: 10000,
        ),
        4,
      );

      final split = validateSplitTender(
        totalPaise: 10000,
        cashPaise: 3000,
        upiPaise: 2000,
        khataPaise: 1000,
        loyaltyPaise: 2500,
        storeCreditPaise: 1500,
        customerId: 7,
      );
      expect(split.loyaltyPaise, 2500);
      expect(split.storeCreditPaise, 1500);

      expect(
        () => validateSplitTender(
          totalPaise: 10000,
          cashPaise: 5000,
          upiPaise: 0,
          khataPaise: 0,
          loyaltyPaise: 5000,
          customerId: null,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
