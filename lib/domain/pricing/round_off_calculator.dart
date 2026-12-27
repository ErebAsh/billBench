// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';

/// Supported integer-paise cash-drawer rounding modes (`Phase 118`).
enum RoundOffMode {
  none('No Round-Off'),
  nearestRupee('Nearest ₹1'),
  floorRupee('Floor ₹1'),
  ceilRupee('Ceil ₹1');

  const RoundOffMode(this.label);
  final String label;
}

/// Standard store carry-bag / packing charge preset (`Phase 118`).
class CarryBagPreset {
  const CarryBagPreset({
    required this.id,
    required this.label,
    required this.chargePaise,
  });

  final String id;
  final String label;
  final int chargePaise;
}

/// Calculated integer-paise bill summary enforcing:
/// `subtotalPaise - discountPaise + miscChargesPaise + roundOffPaise == totalPaise`.
class RoundOffQuote {
  const RoundOffQuote({
    required this.subtotalPaise,
    required this.discountPaise,
    required this.miscChargesPaise,
    required this.netBeforeRoundOffPaise,
    required this.roundOffPaise,
    required this.totalPaise,
    required this.mode,
    this.miscChargeLabel,
  });

  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final int netBeforeRoundOffPaise;
  final int roundOffPaise;
  final int totalPaise;
  final RoundOffMode mode;
  final String? miscChargeLabel;

  bool get isBalanced =>
      (subtotalPaise - discountPaise + miscChargesPaise + roundOffPaise) ==
      totalPaise;
}

/// Single bill record summarized into [RoundOffLedgerSummary].
class RoundOffLedgerEntry {
  const RoundOffLedgerEntry({
    required this.billId,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.miscChargesPaise,
    required this.roundOffPaise,
    required this.totalPaise,
    this.isCancelled = false,
  });

  final int billId;
  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final int roundOffPaise;
  final int totalPaise;
  final bool isCancelled;
}

/// Daily / period cash-drawer reconciliation summary for round-off & misc fees.
class RoundOffLedgerSummary {
  const RoundOffLedgerSummary({
    required this.finalizedBillCount,
    required this.roundedBillCount,
    required this.totalRoundOffPaise,
    required this.positiveRoundOffPaise,
    required this.negativeRoundOffPaise,
    required this.totalMiscChargesPaise,
  });

  final int finalizedBillCount;
  final int roundedBillCount;
  final int totalRoundOffPaise;
  final int positiveRoundOffPaise;
  final int negativeRoundOffPaise;
  final int totalMiscChargesPaise;
}

/// Pure integer-paise Nearest-₹ Round-Off & Carry-Bag calculator (`Phase 118`).
abstract final class RoundOffCalculator {
  static const List<CarryBagPreset> defaultCarryBagPresets = <CarryBagPreset>[
    CarryBagPreset(id: 'none', label: 'No Bag', chargePaise: 0),
    CarryBagPreset(id: 'bag_small', label: 'Small Bag ₹2', chargePaise: 200),
    CarryBagPreset(id: 'bag_large', label: 'Large Bag ₹5', chargePaise: 500),
    CarryBagPreset(id: 'box_pack', label: 'Box / Pack ₹10', chargePaise: 1000),
  ];

  /// Computes exact integer-paise round-off & net payable total so
  /// `subtotalPaise - discountPaise + miscChargesPaise + roundOffPaise == totalPaise`.
  static RoundOffQuote compute({
    required int subtotalPaise,
    int discountPaise = 0,
    int miscChargesPaise = 0,
    String? miscChargeLabel,
    RoundOffMode mode = RoundOffMode.nearestRupee,
  }) {
    if (subtotalPaise < 0) {
      throw const ValidationFailure('Subtotal cannot be negative.');
    }
    if (discountPaise < 0) {
      throw const ValidationFailure('Discount cannot be negative.');
    }
    if (discountPaise > subtotalPaise) {
      throw const ValidationFailure('Discount cannot exceed subtotal.');
    }
    if (miscChargesPaise < 0) {
      throw const ValidationFailure(
        'Carry-bag / misc charge cannot be negative.',
      );
    }

    final netBeforeRoundOff = subtotalPaise - discountPaise + miscChargesPaise;
    final roundOff = computeRoundOffDelta(netBeforeRoundOff, mode: mode);
    final total = netBeforeRoundOff + roundOff;

    final cleanLabel = miscChargeLabel?.trim();
    return RoundOffQuote(
      subtotalPaise: subtotalPaise,
      discountPaise: discountPaise,
      miscChargesPaise: miscChargesPaise,
      netBeforeRoundOffPaise: netBeforeRoundOff,
      roundOffPaise: roundOff,
      totalPaise: total,
      mode: mode,
      miscChargeLabel:
          (cleanLabel == null || cleanLabel.isEmpty) ? null : cleanLabel,
    );
  }

  /// Returns exact signed delta in `[-99, +99]` paise needed to round
  /// [netBeforeRoundOffPaise] to a whole rupee according to [mode].
  static int computeRoundOffDelta(
    int netBeforeRoundOffPaise, {
    RoundOffMode mode = RoundOffMode.nearestRupee,
  }) {
    if (netBeforeRoundOffPaise < 0) {
      throw const ValidationFailure('Net bill amount cannot be negative.');
    }
    if (netBeforeRoundOffPaise == 0 || mode == RoundOffMode.none) {
      return 0;
    }

    final rem = netBeforeRoundOffPaise % 100;
    if (rem == 0) return 0;

    return switch (mode) {
      RoundOffMode.none => 0,
      RoundOffMode.nearestRupee => rem >= 50 ? 100 - rem : -rem,
      RoundOffMode.floorRupee => -rem,
      RoundOffMode.ceilRupee => 100 - rem,
    };
  }

  /// Formats a signed round-off delta (e.g., `+₹0.50`, `-₹0.49`, `₹0.00`).
  static String formatSignedPaise(int roundOffPaise) {
    if (roundOffPaise > 0) return '+${PaiseFormatter.format(roundOffPaise)}';
    if (roundOffPaise < 0) {
      return '-${PaiseFormatter.format(roundOffPaise.abs())}';
    }
    return PaiseFormatter.format(0);
  }

  /// Reconciles active (non-cancelled) bills into a coin-variance & misc summary.
  static RoundOffLedgerSummary summarizeLedger(
    Iterable<RoundOffLedgerEntry> entries,
  ) {
    var count = 0;
    var roundedCount = 0;
    var netRoundOff = 0;
    var pos = 0;
    var neg = 0;
    var miscTotal = 0;

    for (final entry in entries) {
      if (entry.isCancelled) continue;
      final expectedTotal = entry.subtotalPaise -
          entry.discountPaise +
          entry.miscChargesPaise +
          entry.roundOffPaise;
      if (expectedTotal != entry.totalPaise) {
        throw ValidationFailure(
          'Bill #${entry.billId} fails conservation invariant: '
          '$expectedTotal != ${entry.totalPaise}.',
        );
      }

      count += 1;
      miscTotal += entry.miscChargesPaise;
      netRoundOff += entry.roundOffPaise;
      if (entry.roundOffPaise != 0) {
        roundedCount += 1;
      }
      if (entry.roundOffPaise > 0) {
        pos += entry.roundOffPaise;
      } else if (entry.roundOffPaise < 0) {
        neg += entry.roundOffPaise.abs();
      }
    }

    return RoundOffLedgerSummary(
      finalizedBillCount: count,
      roundedBillCount: roundedCount,
      totalRoundOffPaise: netRoundOff,
      positiveRoundOffPaise: pos,
      negativeRoundOffPaise: neg,
      totalMiscChargesPaise: miscTotal,
    );
  }
}

