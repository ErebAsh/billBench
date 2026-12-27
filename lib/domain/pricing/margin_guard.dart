// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/money/paise_formatter.dart';

/// Qualitative margin health classification for a product rate vs cost (`Phase 120`).
enum MarginStatus {
  healthy,
  zeroMargin,
  belowCost,
  unknownCost,
}

/// Strictly integer-paise & integer-bps margin protection evaluation (`Phase 120`).
class MarginEvaluation {
  const MarginEvaluation({
    required this.sellingPaise,
    required this.costPaise,
    required this.status,
    this.profitPerUnitPaise,
    this.marginBps,
    this.markupBps,
  });

  final int sellingPaise;
  final int? costPaise;
  final MarginStatus status;
  final int? profitPerUnitPaise;

  /// Profit relative to selling price in basis points (`2500` == `25.00%`).
  final int? marginBps;

  /// Profit relative to cost price in basis points (`2500` == `25.00%`).
  final int? markupBps;

  bool get isBelowCost => status == MarginStatus.belowCost;
  bool get isZeroMargin => status == MarginStatus.zeroMargin;
  bool get hasCostData => costPaise != null;

  int get lossPerUnitPaise {
    final profit = profitPerUnitPaise;
    if (profit == null || profit >= 0) return 0;
    return -profit;
  }

  /// Formats [marginBps] as signed tenths percentage (`+18.2%` / `-5.0%`), or `null` if unknown.
  String? formatMarginPercent() {
    final bps = marginBps;
    if (bps == null) return null;
    return MarginGuard.formatBpsPercent(bps, showPlus: true);
  }

  /// Returns a concise counter-readable summary for banners and audit rows.
  String formatBannerMessage() {
    final cost = costPaise;
    if (cost == null) {
      return 'Cost price not set — margin check unavailable.';
    }
    final profit = profitPerUnitPaise ?? 0;
    final costText = PaiseFormatter.format(cost);
    final sellText = PaiseFormatter.format(sellingPaise);
    if (status == MarginStatus.belowCost) {
      final lossText = PaiseFormatter.format(-profit);
      final pct = marginBps == null
          ? ''
          : ' (${MarginGuard.formatBpsPercent(marginBps!, showPlus: false)})';
      return 'Below-cost alert: Selling $sellText is $lossText below cost $costText$pct.';
    }
    if (status == MarginStatus.zeroMargin) {
      return 'Zero margin: Selling $sellText equals cost $costText (₹0.00 profit).';
    }
    final gainText = PaiseFormatter.format(profit);
    final pct = marginBps == null
        ? ''
        : ' (${MarginGuard.formatBpsPercent(marginBps!, showPlus: true)})';
    return 'Margin: +$gainText over cost $costText$pct';
  }
}

/// Signed integer delta summary between two price/cost values (`Phase 120`).
class PriceDeltaSummary {
  const PriceDeltaSummary({
    required this.oldPaise,
    required this.newPaise,
    required this.deltaPaise,
    this.deltaBps,
  });

  final int? oldPaise;
  final int newPaise;
  final int deltaPaise;
  final int? deltaBps;

  bool get isIncrease => deltaPaise > 0;
  bool get isDecrease => deltaPaise < 0;
  bool get isUnchanged => deltaPaise == 0;

  String formatDeltaLabel() {
    if (oldPaise == null) {
      return 'Set to ${PaiseFormatter.format(newPaise)}';
    }
    final absText = PaiseFormatter.format(deltaPaise.abs());
    final sign = deltaPaise > 0 ? '+' : (deltaPaise < 0 ? '-' : '');
    final pctText = deltaBps == null
        ? ''
        : ' (${MarginGuard.formatBpsPercent(deltaBps!, showPlus: true)})';
    if (deltaPaise == 0) {
      return 'No change';
    }
    return '$sign$absText$pctText';
  }
}

/// Pure integer-paise margin guard & price-change calculator (`Phase 120`).
abstract final class MarginGuard {
  /// Evaluates [sellingPaise] against optional [costPaise] in integer math.
  static MarginEvaluation evaluate({
    required int sellingPaise,
    int? costPaise,
  }) {
    if (costPaise == null) {
      return MarginEvaluation(
        sellingPaise: sellingPaise,
        costPaise: null,
        status: MarginStatus.unknownCost,
      );
    }

    final profit = sellingPaise - costPaise;
    final MarginStatus status;
    if (profit < 0) {
      status = MarginStatus.belowCost;
    } else if (profit == 0) {
      status = MarginStatus.zeroMargin;
    } else {
      status = MarginStatus.healthy;
    }

    final int? marginBps;
    if (sellingPaise > 0) {
      marginBps = _roundedRatioBps(profit, sellingPaise);
    } else if (profit < 0) {
      marginBps = -10000;
    } else {
      marginBps = 0;
    }

    final int? markupBps =
        costPaise > 0 ? _roundedRatioBps(profit, costPaise) : null;

    return MarginEvaluation(
      sellingPaise: sellingPaise,
      costPaise: costPaise,
      status: status,
      profitPerUnitPaise: profit,
      marginBps: marginBps,
      markupBps: markupBps,
    );
  }

  /// Computes signed price difference and relative basis-points change.
  static PriceDeltaSummary computeDelta({
    required int? oldPaise,
    required int newPaise,
  }) {
    if (oldPaise == null) {
      return PriceDeltaSummary(
        oldPaise: null,
        newPaise: newPaise,
        deltaPaise: 0,
      );
    }
    final delta = newPaise - oldPaise;
    final int? deltaBps =
        oldPaise > 0 ? _roundedRatioBps(delta, oldPaise) : null;
    return PriceDeltaSummary(
      oldPaise: oldPaise,
      newPaise: newPaise,
      deltaPaise: delta,
      deltaBps: deltaBps,
    );
  }

  /// Formats integer basis points (`2500` == `25.0%`) with tenths rounding.
  static String formatBpsPercent(int bps, {bool showPlus = false}) {
    final absTenths = (bps.abs() + 5) ~/ 10;
    final whole = absTenths ~/ 10;
    final tenth = absTenths % 10;
    final sign = bps < 0 ? '-' : (showPlus && bps > 0 ? '+' : '');
    return '$sign$whole.$tenth%';
  }

  static int _roundedRatioBps(int numerator, int denominator) {
    final scaled = numerator.abs() * 10000 + (denominator ~/ 2);
    final magnitude = scaled ~/ denominator;
    return numerator < 0 ? -magnitude : magnitude;
  }
}
