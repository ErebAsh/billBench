// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';

/// Pure integer-paise store loyalty & wallet configuration (`Phase 165`).
class LoyaltyPolicy {
  const LoyaltyPolicy({
    required this.enabled,
    required this.earnSpendStepPaise,
    required this.earnPointsPerStep,
    required this.minBillPaiseForEarn,
    required this.pointValuePaise,
    required this.maxRedeemBps,
    required this.minRedeemPoints,
    this.expiryDays,
    this.allowEarnOnKhata = false,
  });

  factory LoyaltyPolicy.defaults({bool enabled = false}) => LoyaltyPolicy(
        enabled: enabled,
        earnSpendStepPaise: 10000, // ₹100.00
        earnPointsPerStep: 1,
        minBillPaiseForEarn: 10000, // ₹100.00
        pointValuePaise: 100, // 1 point = ₹1.00
        maxRedeemBps: 5000, // 50% cap
        minRedeemPoints: 1,
        expiryDays: null,
        allowEarnOnKhata: false,
      );

  final bool enabled;
  final int earnSpendStepPaise;
  final int earnPointsPerStep;
  final int minBillPaiseForEarn;
  final int pointValuePaise;
  final int maxRedeemBps;
  final int minRedeemPoints;
  final int? expiryDays;
  final bool allowEarnOnKhata;

  void validate() {
    if (earnSpendStepPaise <= 0) {
      throw const ValidationFailure(
        'Loyalty earn spend step must be greater than zero paise.',
      );
    }
    if (earnPointsPerStep < 0) {
      throw const ValidationFailure(
        'Loyalty points per step cannot be negative.',
      );
    }
    if (minBillPaiseForEarn < 0) {
      throw const ValidationFailure(
        'Minimum bill amount for earning points cannot be negative.',
      );
    }
    if (pointValuePaise <= 0) {
      throw const ValidationFailure(
        'Point value must be at least 1 paisa per point.',
      );
    }
    if (maxRedeemBps < 0 || maxRedeemBps > 10000) {
      throw const ValidationFailure(
        'Max redeem percentage must be between 0% and 100%.',
      );
    }
    if (minRedeemPoints < 1) {
      throw const ValidationFailure(
        'Minimum redeemable points must be at least 1.',
      );
    }
    if (expiryDays != null && expiryDays! <= 0) {
      throw const ValidationFailure(
        'Expiry window must be greater than zero days when enabled.',
      );
    }
  }

  LoyaltyPolicy copyWith({
    bool? enabled,
    int? earnSpendStepPaise,
    int? earnPointsPerStep,
    int? minBillPaiseForEarn,
    int? pointValuePaise,
    int? maxRedeemBps,
    int? minRedeemPoints,
    Object? expiryDays = _sentinel,
    bool? allowEarnOnKhata,
  }) {
    return LoyaltyPolicy(
      enabled: enabled ?? this.enabled,
      earnSpendStepPaise: earnSpendStepPaise ?? this.earnSpendStepPaise,
      earnPointsPerStep: earnPointsPerStep ?? this.earnPointsPerStep,
      minBillPaiseForEarn: minBillPaiseForEarn ?? this.minBillPaiseForEarn,
      pointValuePaise: pointValuePaise ?? this.pointValuePaise,
      maxRedeemBps: maxRedeemBps ?? this.maxRedeemBps,
      minRedeemPoints: minRedeemPoints ?? this.minRedeemPoints,
      expiryDays:
          expiryDays == _sentinel ? this.expiryDays : expiryDays as int?,
      allowEarnOnKhata: allowEarnOnKhata ?? this.allowEarnOnKhata,
    );
  }
}

const Object _sentinel = Object();

/// Calculated integer points to award on a finalized bill.
class LoyaltyEarnQuote {
  const LoyaltyEarnQuote({
    required this.eligibleSpendPaise,
    required this.earnedPoints,
    required this.pointValuePaise,
    this.expiresAtIso,
  });

  final int eligibleSpendPaise;
  final int earnedPoints;
  final int pointValuePaise;
  final String? expiresAtIso;

  int get paiseEquivalent => earnedPoints * pointValuePaise;
}

/// Validated loyalty point redemption breakdown for checkout.
class LoyaltyRedeemQuote {
  const LoyaltyRedeemQuote({
    required this.pointsRedeemed,
    required this.redeemedPaise,
    required this.pointValuePaise,
    required this.maxRedeemablePoints,
  });

  final int pointsRedeemed;
  final int redeemedPaise;
  final int pointValuePaise;
  final int maxRedeemablePoints;
}

/// Historical earn lot fed into deterministic FIFO expiry planning.
class LoyaltyEarnLot {
  const LoyaltyEarnLot({
    required this.entryId,
    required this.points,
    required this.pointValuePaiseSnapshot,
    this.expiresAtIso,
  });

  final int entryId;
  final int points;
  final int pointValuePaiseSnapshot;
  final String? expiresAtIso;
}

/// Single deterministic expiry posting planned by [LoyaltyCalculator.planFifoExpiry].
class LoyaltyExpiryAction {
  const LoyaltyExpiryAction({
    required this.sourceEarnEntryId,
    required this.pointsToExpire,
    required this.pointValuePaiseSnapshot,
    required this.expiresAtIso,
  });

  final int sourceEarnEntryId;
  final int pointsToExpire;
  final int pointValuePaiseSnapshot;
  final String expiresAtIso;

  int get paiseEquivalent => -pointsToExpire * pointValuePaiseSnapshot;
}

/// Result of FIFO lot consumption across all earn/debit loyalty entries.
class LoyaltyFifoPlan {
  const LoyaltyFifoPlan({
    required this.expiredActions,
    required this.totalPointsToExpire,
    required this.expiringSoonPoints,
  });

  final List<LoyaltyExpiryAction> expiredActions;
  final int totalPointsToExpire;
  final int expiringSoonPoints;
}

/// Pure integer-paise loyalty & store-credit math engine (`Phase 165`).
abstract final class LoyaltyCalculator {
  /// Computes integer loyalty points earned on a bill using pure `~/` math.
  ///
  /// Only Cash + UPI (and optionally Khata when [LoyaltyPolicy.allowEarnOnKhata]
  /// is enabled) count toward eligible spend; redeemed points and store credit
  /// never earn circular points on themselves.
  static LoyaltyEarnQuote computeEarnQuote({
    required LoyaltyPolicy policy,
    required int cashPaise,
    required int upiPaise,
    required int khataPaise,
    required DateTime billTimestamp,
    bool hasCustomer = true,
  }) {
    policy.validate();
    if (!policy.enabled || !hasCustomer || policy.earnPointsPerStep == 0) {
      return LoyaltyEarnQuote(
        eligibleSpendPaise: 0,
        earnedPoints: 0,
        pointValuePaise: policy.pointValuePaise,
      );
    }

    if (cashPaise < 0 || upiPaise < 0 || khataPaise < 0) {
      throw const ValidationFailure('Tender amounts cannot be negative.');
    }

    final eligibleSpend =
        cashPaise + upiPaise + (policy.allowEarnOnKhata ? khataPaise : 0);
    if (eligibleSpend < policy.minBillPaiseForEarn) {
      return LoyaltyEarnQuote(
        eligibleSpendPaise: eligibleSpend,
        earnedPoints: 0,
        pointValuePaise: policy.pointValuePaise,
      );
    }

    final steps = eligibleSpend ~/ policy.earnSpendStepPaise;
    final earnedPoints = steps * policy.earnPointsPerStep;
    final String? expiresAtIso;
    if (earnedPoints > 0 && policy.expiryDays != null) {
      expiresAtIso = billTimestamp
          .toUtc()
          .add(Duration(days: policy.expiryDays!))
          .toIso8601String();
    } else {
      expiresAtIso = null;
    }

    return LoyaltyEarnQuote(
      eligibleSpendPaise: eligibleSpend,
      earnedPoints: earnedPoints,
      pointValuePaise: policy.pointValuePaise,
      expiresAtIso: expiresAtIso,
    );
  }

  /// Computes maximum points redeemable on [billTotalPaise] given [availablePoints]
  /// and [LoyaltyPolicy.maxRedeemBps].
  static int maxRedeemablePoints({
    required LoyaltyPolicy policy,
    required int availablePoints,
    required int billTotalPaise,
  }) {
    policy.validate();
    if (availablePoints <= 0 || billTotalPaise <= 0 || policy.maxRedeemBps == 0) {
      return 0;
    }
    final maxCapPaise = (billTotalPaise * policy.maxRedeemBps) ~/ 10000;
    final maxByCap = maxCapPaise ~/ policy.pointValuePaise;
    final maxByBill = billTotalPaise ~/ policy.pointValuePaise;
    final bounded = math.min(availablePoints, math.min(maxByCap, maxByBill));
    if (bounded < policy.minRedeemPoints) return 0;
    return bounded;
  }

  /// Validates [pointsToRedeem] against policy bounds and returns exact paise value.
  static LoyaltyRedeemQuote validateAndQuoteRedemption({
    required LoyaltyPolicy policy,
    required int pointsToRedeem,
    required int availablePoints,
    required int billTotalPaise,
    required bool hasCustomer,
  }) {
    policy.validate();
    if (pointsToRedeem < 0) {
      throw const ValidationFailure('Loyalty points to redeem cannot be negative.');
    }
    final maxAllowed = maxRedeemablePoints(
      policy: policy,
      availablePoints: availablePoints,
      billTotalPaise: billTotalPaise,
    );
    if (pointsToRedeem == 0) {
      return LoyaltyRedeemQuote(
        pointsRedeemed: 0,
        redeemedPaise: 0,
        pointValuePaise: policy.pointValuePaise,
        maxRedeemablePoints: maxAllowed,
      );
    }
    if (!hasCustomer) {
      throw const ValidationFailure(
        'Select a customer before redeeming loyalty points.',
      );
    }
    if (!policy.enabled) {
      throw const ValidationFailure(
        'Loyalty program is disabled in Settings.',
      );
    }
    if (pointsToRedeem < policy.minRedeemPoints) {
      throw ValidationFailure(
        'Minimum ${policy.minRedeemPoints} loyalty point(s) required per redemption.',
      );
    }
    if (pointsToRedeem > availablePoints) {
      throw ValidationFailure(
        'Requested $pointsToRedeem pts exceeds available balance ($availablePoints pts).',
      );
    }
    final redeemedPaise = pointsToRedeem * policy.pointValuePaise;
    if (redeemedPaise > billTotalPaise) {
      throw const ValidationFailure(
        'Loyalty redemption value cannot exceed the bill total.',
      );
    }
    final maxCapPaise = (billTotalPaise * policy.maxRedeemBps) ~/ 10000;
    if (redeemedPaise > maxCapPaise) {
      throw ValidationFailure(
        'Loyalty redemption exceeds max ${policy.maxRedeemBps ~/ 100}% bill cap '
        '(max $maxAllowed pts).',
      );
    }

    return LoyaltyRedeemQuote(
      pointsRedeemed: pointsToRedeem,
      redeemedPaise: redeemedPaise,
      pointValuePaise: policy.pointValuePaise,
      maxRedeemablePoints: maxAllowed,
    );
  }

  /// Validates store-credit wallet redemption against customer balance and bill remainder.
  static int validateStoreCreditRedemption({
    required int requestedPaise,
    required int availableStoreCreditPaise,
    required int remainingBillPaise,
    required bool hasCustomer,
  }) {
    if (requestedPaise < 0) {
      throw const ValidationFailure(
        'Store credit redemption cannot be negative.',
      );
    }
    if (requestedPaise == 0) return 0;
    if (!hasCustomer) {
      throw const ValidationFailure(
        'Select a customer before redeeming store credit.',
      );
    }
    if (requestedPaise > availableStoreCreditPaise) {
      throw const ValidationFailure(
        'Store credit requested exceeds customer wallet balance.',
      );
    }
    if (requestedPaise > remainingBillPaise) {
      throw const ValidationFailure(
        'Store credit applied cannot exceed remaining bill payable.',
      );
    }
    return requestedPaise;
  }

  /// Plans deterministic FIFO expiration across positive [earnLots] given total
  /// positive non-earn credits (e.g. `cancel_restore`, positive `adjust`) and
  /// total non-expiry + prior-expiry debits.
  ///
  /// Consumes oldest earn lots first against [totalNonExpiryDebits] and
  /// [alreadyExpiredByEarnId], ensuring already-redeemed or clawed-back points
  /// are never expired twice.
  static LoyaltyFifoPlan planFifoExpiry({
    required List<LoyaltyEarnLot> earnLots,
    required int totalRestoresAndPositiveAdjustments,
    required int totalNonExpiryDebits,
    required Map<int, int> alreadyExpiredByEarnId,
    required DateTime asOf,
    int expiringSoonWindowDays = 7,
  }) {
    if (totalRestoresAndPositiveAdjustments < 0 || totalNonExpiryDebits < 0) {
      throw const ValidationFailure('Debit/credit totals cannot be negative.');
    }

    // Restores return previously redeemed points back into the pool before
    // FIFO consumption of earn lots.
    var unallocatedDebits = math.max(
      0,
      totalNonExpiryDebits - totalRestoresAndPositiveAdjustments,
    );
    final asOfUtc = asOf.toUtc();
    final soonCutoffUtc = asOfUtc.add(Duration(days: expiringSoonWindowDays));

    final expiredActions = <LoyaltyExpiryAction>[];
    var totalToExpire = 0;
    var expiringSoon = 0;

    for (final lot in earnLots) {
      if (lot.points <= 0) continue;
      final priorExpired = alreadyExpiredByEarnId[lot.entryId] ?? 0;
      var remainingInLot = math.max(0, lot.points - priorExpired);
      if (remainingInLot == 0) continue;

      if (unallocatedDebits > 0) {
        final consumed = math.min(remainingInLot, unallocatedDebits);
        remainingInLot -= consumed;
        unallocatedDebits -= consumed;
      }
      if (remainingInLot <= 0) continue;

      final expRaw = lot.expiresAtIso?.trim();
      if (expRaw == null || expRaw.isEmpty) continue;
      final expDt = DateTime.tryParse(expRaw)?.toUtc();
      if (expDt == null) continue;

      if (!expDt.isAfter(asOfUtc)) {
        expiredActions.add(
          LoyaltyExpiryAction(
            sourceEarnEntryId: lot.entryId,
            pointsToExpire: remainingInLot,
            pointValuePaiseSnapshot: lot.pointValuePaiseSnapshot,
            expiresAtIso: expRaw,
          ),
        );
        totalToExpire += remainingInLot;
      } else if (!expDt.isAfter(soonCutoffUtc)) {
        expiringSoon += remainingInLot;
      }
    }

    return LoyaltyFifoPlan(
      expiredActions: List<LoyaltyExpiryAction>.unmodifiable(expiredActions),
      totalPointsToExpire: totalToExpire,
      expiringSoonPoints: expiringSoon,
    );
  }

  /// Computes integer points to claw back on a partial or full sales return.
  static int computeReturnClawback({
    required int originalEarnedPoints,
    required int alreadyReversedPoints,
    required int returnedPaise,
    required int billTotalPaise,
  }) {
    if (originalEarnedPoints <= 0 || returnedPaise <= 0 || billTotalPaise <= 0) {
      return 0;
    }
    final remainingEarned =
        math.max(0, originalEarnedPoints - alreadyReversedPoints);
    if (remainingEarned == 0) return 0;
    if (returnedPaise >= billTotalPaise) return remainingEarned;

    final proportional =
        (originalEarnedPoints * returnedPaise) ~/ billTotalPaise;
    return math.min(remainingEarned, proportional);
  }
}
