// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Configuration for optional mobile-number loyalty points (`Phase 81`).
///
/// All monetary thresholds and redemption values are strictly integer paise.
class LoyaltyConfig {
  const LoyaltyConfig({
    this.paisePerPoint = defaultPaisePerPoint,
    this.pointValuePaise = defaultPointValuePaise,
  })  : assert(paisePerPoint > 0),
        assert(pointValuePaise > 0);

  /// Earn 1 point per ₹100.00 (`10000` paise) of finalized bill total.
  static const int defaultPaisePerPoint = 10000;

  /// Redeem 1 point for ₹1.00 (`100` paise) discount on a bill.
  static const int defaultPointValuePaise = 100;

  final int paisePerPoint;
  final int pointValuePaise;
}

/// Snapshot of a customer's mobile-number loyalty points in integer units.
class LoyaltyBalanceSummary {
  const LoyaltyBalanceSummary({
    required this.normalizedPhone,
    required this.finalizedBillCount,
    required this.finalizedSpendPaise,
    required this.earnedPoints,
    required this.redeemedPoints,
    required this.pointValuePaise,
  });

  final String? normalizedPhone;
  final int finalizedBillCount;
  final int finalizedSpendPaise;
  final int earnedPoints;
  final int redeemedPoints;
  final int pointValuePaise;

  int get availablePoints {
    final diff = earnedPoints - redeemedPoints;
    return diff > 0 ? diff : 0;
  }

  int get redeemablePaise => availablePoints * pointValuePaise;
}

/// Result of applying a loyalty point redemption to a pre-redemption bill total.
class LoyaltyRedemptionQuote {
  const LoyaltyRedemptionQuote({
    required this.pointsRedeemed,
    required this.discountPaise,
    required this.payableTotalPaise,
    required this.remainingPoints,
  });

  final int pointsRedeemed;
  final int discountPaise;
  final int payableTotalPaise;
  final int remainingPoints;
}

/// Pure integer-paise loyalty calculation helpers (`Phase 81`).
abstract final class LoyaltyCalculator {
  /// Normalizes an optional mobile string into 10 digits or returns `null`
  /// when blank/unusable for loyalty lookup.
  static String? normalizeMobile(String? rawPhone) {
    if (rawPhone == null) return null;
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;
    if (digits.length == 10) return digits;
    if (digits.length == 11 && digits.startsWith('0')) {
      return digits.substring(1);
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      return digits.substring(2);
    }
    return digits.length >= 10 ? digits.substring(digits.length - 10) : null;
  }

  /// Calculates integer loyalty points earned on a single finalized bill total.
  static int earnPoints({
    required int finalizedBillTotalPaise,
    LoyaltyConfig config = const LoyaltyConfig(),
  }) {
    if (config.paisePerPoint <= 0) {
      throw const ValidationFailure('paisePerPoint must be positive.');
    }
    if (finalizedBillTotalPaise <= 0) return 0;
    return finalizedBillTotalPaise ~/ config.paisePerPoint;
  }

  /// Sums points earned across multiple finalized bill totals.
  static int earnPointsFromBillTotals(
    Iterable<int> finalizedBillTotalsPaise, {
    LoyaltyConfig config = const LoyaltyConfig(),
  }) {
    var totalPoints = 0;
    for (final totalPaise in finalizedBillTotalsPaise) {
      totalPoints += earnPoints(
        finalizedBillTotalPaise: totalPaise,
        config: config,
      );
    }
    return totalPoints;
  }

  /// Computes the maximum points redeemable against [billTotalBeforeRedemptionPaise]
  /// so the resulting integer-paise discount never exceeds the bill payable.
  static int maxRedeemablePoints({
    required int availablePoints,
    required int billTotalBeforeRedemptionPaise,
    LoyaltyConfig config = const LoyaltyConfig(),
  }) {
    if (availablePoints <= 0 || billTotalBeforeRedemptionPaise <= 0) return 0;
    final maxByBill = billTotalBeforeRedemptionPaise ~/ config.pointValuePaise;
    return availablePoints < maxByBill ? availablePoints : maxByBill;
  }

  /// Applies integer-paise redemption to [billTotalBeforeRedemptionPaise]
  /// so `payableTotalPaise = billTotalBeforeRedemptionPaise - discountPaise`
  /// preserves `cash + upi + khata = payableTotalPaise`.
  static LoyaltyRedemptionQuote calculateRedemption({
    required int availablePoints,
    required int requestedPoints,
    required int billTotalBeforeRedemptionPaise,
    LoyaltyConfig config = const LoyaltyConfig(),
  }) {
    if (availablePoints < 0) {
      throw const ValidationFailure('Available loyalty points cannot be negative.');
    }
    if (requestedPoints < 0) {
      throw const ValidationFailure('Requested loyalty points cannot be negative.');
    }
    if (billTotalBeforeRedemptionPaise < 0) {
      throw const ValidationFailure('Bill total cannot be negative.');
    }
    if (requestedPoints > availablePoints) {
      throw ValidationFailure(
        'Requested $requestedPoints points exceed available $availablePoints points.',
      );
    }

    final maxPoints = maxRedeemablePoints(
      availablePoints: availablePoints,
      billTotalBeforeRedemptionPaise: billTotalBeforeRedemptionPaise,
      config: config,
    );
    final redeemed = requestedPoints <= maxPoints ? requestedPoints : maxPoints;
    final discountPaise = redeemed * config.pointValuePaise;
    final payableTotalPaise = billTotalBeforeRedemptionPaise - discountPaise;

    return LoyaltyRedemptionQuote(
      pointsRedeemed: redeemed,
      discountPaise: discountPaise,
      payableTotalPaise: payableTotalPaise,
      remainingPoints: availablePoints - redeemed,
    );
  }
}
