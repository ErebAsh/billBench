// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Single finalized bill-line observation enriched with optional product cost (`Phase 73`).
class SoldLineCostInput {
  const SoldLineCostInput({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.qty,
    required this.revenuePaise,
    this.unitCostPaise,
  });

  final int productId;
  final String productName;
  final ProductUnit unit;
  final int qty;
  final int revenuePaise;
  final int? unitCostPaise;
}

/// Product-level cost vs selling aggregation within a reporting window.
class MarginProductBreakdown {
  const MarginProductBreakdown({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.totalQty,
    required this.revenuePaise,
    this.costPaise,
    this.marginPaise,
  });

  final int productId;
  final String productName;
  final ProductUnit unit;
  final int totalQty;
  final int revenuePaise;
  final int? costPaise;
  final int? marginPaise;

  bool get hasCostData => costPaise != null && marginPaise != null;
}

/// Aggregated integer-paise gross margin report across finalized bill lines.
class MarginSummary {
  const MarginSummary({
    this.totalRevenuePaise = 0,
    this.coveredRevenuePaise = 0,
    this.coveredCostPaise = 0,
    this.estimatedGrossMarginPaise = 0,
    this.marginBps = 0,
    this.itemsWithCostCount = 0,
    this.itemsMissingCostCount = 0,
    this.items = const <MarginProductBreakdown>[],
  });

  final int totalRevenuePaise;
  final int coveredRevenuePaise;
  final int coveredCostPaise;
  final int estimatedGrossMarginPaise;

  /// Margin percentage in basis points (`2500` == `25.00%`) derived from integer math.
  final int marginBps;
  final int itemsWithCostCount;
  final int itemsMissingCostCount;
  final List<MarginProductBreakdown> items;

  int get uncoveredRevenuePaise => totalRevenuePaise - coveredRevenuePaise;

  /// Formats [marginBps] as concise signed percentage text (`+22.5%` / `-4.0%`).
  String formatMarginPercent() {
    final absTenths = (marginBps.abs() + 5) ~/ 10;
    final whole = absTenths ~/ 10;
    final tenth = absTenths % 10;
    final sign = marginBps < 0 ? '-' : '';
    return '$sign$whole.$tenth%';
  }
}

/// Pure integer-paise gross margin calculator handling partial-cost catalogs (`Phase 73`).
abstract final class MarginCalculator {
  /// Aggregates [lines] by product, computing exact integer-paise cost via
  /// [lineTotalPaise] for costed items and flagging products missing `cost_paise`.
  static MarginSummary compute(List<SoldLineCostInput> lines) {
    if (lines.isEmpty) {
      return const MarginSummary();
    }

    final grouped = <int, _Accumulator>{};
    for (final line in lines) {
      final acc = grouped.putIfAbsent(
        line.productId,
        () => _Accumulator(
          productId: line.productId,
          productName: line.productName,
          unit: line.unit,
        ),
      );
      acc.totalQty += line.qty;
      acc.revenuePaise += line.revenuePaise;
      if (line.unitCostPaise != null) {
        acc.costPaise =
            (acc.costPaise ?? 0) + lineTotalPaise(line.unitCostPaise!, line.qty, line.unit);
        acc.hasAnyCostLine = true;
        acc.allLinesCosted = acc.allLinesCosted && true;
      } else {
        acc.allLinesCosted = false;
      }
    }

    var totalRevenue = 0;
    var coveredRevenue = 0;
    var coveredCost = 0;
    var withCost = 0;
    var missingCost = 0;
    final breakdowns = <MarginProductBreakdown>[];

    for (final acc in grouped.values) {
      totalRevenue += acc.revenuePaise;
      final isCosted = acc.hasAnyCostLine && acc.allLinesCosted;
      if (isCosted && acc.costPaise != null) {
        coveredRevenue += acc.revenuePaise;
        coveredCost += acc.costPaise!;
        withCost++;
        breakdowns.add(
          MarginProductBreakdown(
            productId: acc.productId,
            productName: acc.productName,
            unit: acc.unit,
            totalQty: acc.totalQty,
            revenuePaise: acc.revenuePaise,
            costPaise: acc.costPaise,
            marginPaise: acc.revenuePaise - acc.costPaise!,
          ),
        );
      } else {
        missingCost++;
        breakdowns.add(
          MarginProductBreakdown(
            productId: acc.productId,
            productName: acc.productName,
            unit: acc.unit,
            totalQty: acc.totalQty,
            revenuePaise: acc.revenuePaise,
          ),
        );
      }
    }

    breakdowns.sort((MarginProductBreakdown a, MarginProductBreakdown b) {
      final aMargin = a.marginPaise ?? -1;
      final bMargin = b.marginPaise ?? -1;
      final cmp = bMargin.compareTo(aMargin);
      if (cmp != 0) return cmp;
      return b.revenuePaise.compareTo(a.revenuePaise);
    });

    final estimatedMargin = coveredRevenue - coveredCost;
    final marginBps = coveredRevenue == 0
        ? 0
        : (estimatedMargin * 10000) ~/ coveredRevenue;

    return MarginSummary(
      totalRevenuePaise: totalRevenue,
      coveredRevenuePaise: coveredRevenue,
      coveredCostPaise: coveredCost,
      estimatedGrossMarginPaise: estimatedMargin,
      marginBps: marginBps,
      itemsWithCostCount: withCost,
      itemsMissingCostCount: missingCost,
      items: List<MarginProductBreakdown>.unmodifiable(breakdowns),
    );
  }
}

class _Accumulator {
  _Accumulator({
    required this.productId,
    required this.productName,
    required this.unit,
  });

  final int productId;
  final String productName;
  final ProductUnit unit;
  int totalQty = 0;
  int revenuePaise = 0;
  int? costPaise;
  bool hasAnyCostLine = false;
  bool allLinesCosted = true;
}
