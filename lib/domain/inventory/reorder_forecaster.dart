// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Urgency classification derived from velocity-based days-of-cover (`Phase 161`).
enum ReorderUrgency {
  critical('Critical'),
  reorderSoon('Reorder Soon'),
  healthy('Healthy'),
  stagnant('No Sales');

  const ReorderUrgency(this.label);

  final String label;
}

/// Budget allocation outcome for an individual SKU recommendation (`Phase 161`).
enum ReorderBudgetStatus {
  notNeeded('Healthy'),
  includedFull('Included'),
  includedPartial('Partial Fit'),
  deferredByBudget('Budget Deferred');

  const ReorderBudgetStatus(this.label);

  final String label;
}

/// Configurable weighted moving-average & replenishment horizon rules (`Phase 161`).
class ReorderForecastPolicy {
  const ReorderForecastPolicy({
    this.lookbackDays = 28,
    this.leadTimeDays = 2,
    this.safetyBufferDays = 3,
    this.targetCoverDays = 7,
    this.bucketWeights = defaultBucketWeights,
    this.excludeStockoutDays = true,
    this.respectLowStockFloor = true,
    this.allowPartialPackUnderBudget = true,
  })  : assert(lookbackDays >= 4 && lookbackDays <= 365),
        assert(leadTimeDays >= 0 && leadTimeDays <= 60),
        assert(safetyBufferDays >= 0 && safetyBufferDays <= 60),
        assert(targetCoverDays >= 1 && targetCoverDays <= 180);

  /// Recency-heavy weights from most-recent time slice to oldest slice.
  static const List<int> defaultBucketWeights = <int>[4, 3, 2, 1];

  /// Standard selectable lookback window presets in days.
  static const List<int> lookbackPresets = <int>[14, 28, 56];

  /// Standard selectable target cover horizon presets in days.
  static const List<int> targetCoverPresets = <int>[7, 14, 30];

  final int lookbackDays;
  final int leadTimeDays;
  final int safetyBufferDays;
  final int targetCoverDays;

  /// Non-negative integer weights ordered from newest slice (`index 0`) to oldest.
  final List<int> bucketWeights;

  /// Excludes historical days with zero sales caused by zero available stock.
  final bool excludeStockoutDays;

  /// Ensures target stock is never lower than `product.lowStockQty`.
  final bool respectLowStockFloor;

  /// Allows reducing suggested qty down to smaller whole `packSizeQty` increments
  /// when a budget ceiling cannot afford the full SKU order.
  final bool allowPartialPackUnderBudget;

  int get totalHorizonDays => leadTimeDays + targetCoverDays;

  int get reorderThresholdDays => leadTimeDays + safetyBufferDays;

  ReorderForecastPolicy copyWith({
    int? lookbackDays,
    int? leadTimeDays,
    int? safetyBufferDays,
    int? targetCoverDays,
    List<int>? bucketWeights,
    bool? excludeStockoutDays,
    bool? respectLowStockFloor,
    bool? allowPartialPackUnderBudget,
  }) {
    return ReorderForecastPolicy(
      lookbackDays: lookbackDays ?? this.lookbackDays,
      leadTimeDays: leadTimeDays ?? this.leadTimeDays,
      safetyBufferDays: safetyBufferDays ?? this.safetyBufferDays,
      targetCoverDays: targetCoverDays ?? this.targetCoverDays,
      bucketWeights: bucketWeights ?? this.bucketWeights,
      excludeStockoutDays: excludeStockoutDays ?? this.excludeStockoutDays,
      respectLowStockFloor: respectLowStockFloor ?? this.respectLowStockFloor,
      allowPartialPackUnderBudget:
          allowPartialPackUnderBudget ?? this.allowPartialPackUnderBudget,
    );
  }
}

/// Single calendar day demand & end-of-day stock observation for a SKU (`Phase 161`).
class SkuDailyDemandPoint {
  const SkuDailyDemandPoint({
    required this.date,
    required this.soldQty,
    required this.endOfDayStockQty,
    this.isStockoutDay,
  }) : assert(soldQty >= 0);

  /// Business date in `YYYY-MM-DD`.
  final String date;

  /// Net units sold on [date] in base units (`pieces`, `g`, `ml`).
  final int soldQty;

  /// Reconstructed or recorded stock at the close of [date] in base units.
  final int endOfDayStockQty;

  /// Optional explicit stockout flag; if `null`, derived when `soldQty == 0 && endOfDayStockQty <= 0`.
  final bool? isStockoutDay;

  /// Returns `true` when zero sales likely resulted from zero stock on hand.
  bool get effectiveStockoutDay =>
      isStockoutDay ?? (soldQty == 0 && endOfDayStockQty <= 0);
}

/// Input bundle describing one catalog product & its historical daily demand (`Phase 161`).
class SkuForecastInput {
  const SkuForecastInput({
    required this.productId,
    required this.name,
    required this.unit,
    required this.currentStockQty,
    required this.lowStockQty,
    required this.unitCostPaise,
    required this.sellingPricePaise,
    required this.dailyHistory,
    this.localName,
    this.packSizeQty = 1,
    this.supplierId,
    this.supplierName,
    this.supplierPhone,
  })  : assert(unitCostPaise >= 0),
        assert(sellingPricePaise >= 0),
        assert(packSizeQty >= 1);

  final int productId;
  final String name;
  final String? localName;
  final ProductUnit unit;
  final int currentStockQty;
  final int lowStockQty;
  final int unitCostPaise;
  final int sellingPricePaise;
  final int packSizeQty;
  final int? supplierId;
  final String? supplierName;
  final String? supplierPhone;
  final List<SkuDailyDemandPoint> dailyHistory;
}

/// Replenishment forecast and budget allocation output for a single SKU (`Phase 161`).
class SkuReorderRecommendation {
  const SkuReorderRecommendation({
    required this.input,
    required this.velocityMilliPerDay,
    required this.totalSoldInWindow,
    required this.eligibleDays,
    required this.excludedStockoutDays,
    required this.daysOfCoverTenths,
    required this.targetStockQty,
    required this.suggestedOrderQty,
    required this.estimatedCostPaise,
    required this.dailySalesValuePaise,
    required this.urgency,
    required this.allocatedQty,
    required this.allocatedCostPaise,
    required this.budgetStatus,
  });

  final SkuForecastInput input;

  /// Weighted daily sales velocity scaled by `1000` (`1500` = `1.5` base units/day).
  final int velocityMilliPerDay;

  /// Sum of net sold quantities across all observed days in the lookback window.
  final int totalSoldInWindow;

  /// Number of non-stockout days included in the weighted average.
  final int eligibleDays;

  /// Number of anomalous zero-stock zero-sale days excluded from velocity.
  final int excludedStockoutDays;

  /// Estimated stock cover in tenths of a day (`45` = `4.5 days`), or `null` when
  /// velocity is zero while positive stock remains.
  final int? daysOfCoverTenths;

  /// Recommended target stock holding covering horizon + safety floor.
  final int targetStockQty;

  /// Suggested order quantity rounded up cleanly to [SkuForecastInput.packSizeQty].
  final int suggestedOrderQty;

  /// Total integer-paise cost of [suggestedOrderQty] at [SkuForecastInput.unitCostPaise].
  final int estimatedCostPaise;

  /// Estimated daily retail turnover in integer paise used for priority tie-breaking.
  final int dailySalesValuePaise;

  final ReorderUrgency urgency;

  /// Order quantity approved under the active budget ceiling.
  final int allocatedQty;

  /// Integer-paise cost of [allocatedQty].
  final int allocatedCostPaise;

  final ReorderBudgetStatus budgetStatus;

  bool get needsReorder => suggestedOrderQty > 0;

  int get deferredQty => math.max(0, suggestedOrderQty - allocatedQty);

  int get deferredCostPaise => math.max(0, estimatedCostPaise - allocatedCostPaise);

  SkuReorderRecommendation copyWithAllocation({
    required int allocatedQty,
    required int allocatedCostPaise,
    required ReorderBudgetStatus budgetStatus,
  }) {
    return SkuReorderRecommendation(
      input: input,
      velocityMilliPerDay: velocityMilliPerDay,
      totalSoldInWindow: totalSoldInWindow,
      eligibleDays: eligibleDays,
      excludedStockoutDays: excludedStockoutDays,
      daysOfCoverTenths: daysOfCoverTenths,
      targetStockQty: targetStockQty,
      suggestedOrderQty: suggestedOrderQty,
      estimatedCostPaise: estimatedCostPaise,
      dailySalesValuePaise: dailySalesValuePaise,
      urgency: urgency,
      allocatedQty: allocatedQty,
      allocatedCostPaise: allocatedCostPaise,
      budgetStatus: budgetStatus,
    );
  }
}

/// Actionable SKU reorder recommendations grouped under one primary supplier (`Phase 161`).
class SupplierReorderGroup {
  const SupplierReorderGroup({
    required this.supplierId,
    required this.supplierName,
    required this.items,
    required this.includedCount,
    required this.deferredCount,
    required this.totalSuggestedCostPaise,
    required this.totalAllocatedCostPaise,
    required this.totalDeferredCostPaise,
    this.supplierPhone,
  });

  static const String unassignedSupplierLabel = 'Unassigned Supplier';

  final int? supplierId;
  final String supplierName;
  final String? supplierPhone;
  final List<SkuReorderRecommendation> items;
  final int includedCount;
  final int deferredCount;
  final int totalSuggestedCostPaise;
  final int totalAllocatedCostPaise;
  final int totalDeferredCostPaise;

  bool get isUnassigned => supplierId == null;
}

/// Complete prioritized & supplier-grouped replenishment plan (`Phase 161`).
class ReorderPlanSummary {
  const ReorderPlanSummary({
    required this.policy,
    required this.budgetCeilingPaise,
    required this.allRecommendations,
    required this.actionableRecommendations,
    required this.supplierGroups,
    required this.totalSkusEvaluated,
    required this.actionableSkuCount,
    required this.criticalSkuCount,
    required this.reorderSoonSkuCount,
    required this.healthySkuCount,
    required this.stagnantSkuCount,
    required this.totalExcludedStockoutDays,
    required this.totalSuggestedCostPaise,
    required this.totalAllocatedCostPaise,
    required this.totalDeferredCostPaise,
    required this.remainingBudgetPaise,
  });

  final ReorderForecastPolicy policy;
  final int? budgetCeilingPaise;
  final List<SkuReorderRecommendation> allRecommendations;
  final List<SkuReorderRecommendation> actionableRecommendations;
  final List<SupplierReorderGroup> supplierGroups;
  final int totalSkusEvaluated;
  final int actionableSkuCount;
  final int criticalSkuCount;
  final int reorderSoonSkuCount;
  final int healthySkuCount;
  final int stagnantSkuCount;
  final int totalExcludedStockoutDays;
  final int totalSuggestedCostPaise;
  final int totalAllocatedCostPaise;
  final int totalDeferredCostPaise;
  final int? remainingBudgetPaise;

  bool get hasBudgetCeiling => budgetCeilingPaise != null;
}

/// Pure integer-arithmetic Weighted Moving-Average (WMA) demand forecaster
/// and budget-aware supplier reorder planner (`Phase 161`).
abstract final class ReorderForecaster {
  /// Scale multiplier (`1000`) converting integer base units/day to milli-units/day.
  static const int velocityScale = 1000;

  /// Evaluates a single product's velocity, days-of-cover, and order qty.
  static SkuReorderRecommendation evaluateSku({
    required SkuForecastInput input,
    ReorderForecastPolicy policy = const ReorderForecastPolicy(),
  }) {
    _validatePolicy(policy);

    final sortedHistory = List<SkuDailyDemandPoint>.of(input.dailyHistory)
      ..sort(
        (SkuDailyDemandPoint a, SkuDailyDemandPoint b) =>
            a.date.compareTo(b.date),
      );

    // Slice to most recent [policy.lookbackDays] observations when longer.
    final window = sortedHistory.length > policy.lookbackDays
        ? sortedHistory.sublist(sortedHistory.length - policy.lookbackDays)
        : sortedHistory;

    var totalSold = 0;
    var eligibleDays = 0;
    var excludedStockouts = 0;
    var weightedSold = 0;
    var weightedEligibleDays = 0;

    final n = window.length;
    final bucketCount = policy.bucketWeights.length;

    if (n > 0) {
      // Index 0 in window is oldest, n - 1 is newest.
      // Bucket 0 weight applies to the newest slice, bucketCount - 1 to oldest.
      for (var i = 0; i < n; i++) {
        final point = window[i];
        totalSold += point.soldQty;

        if (policy.excludeStockoutDays && point.effectiveStockoutDay) {
          excludedStockouts++;
          continue;
        }

        final recencyAgeIndex = n - 1 - i; // 0 = most recent day.
        final bucketIdx = (recencyAgeIndex * bucketCount) ~/ n;
        final weight = policy.bucketWeights[bucketIdx.clamp(0, bucketCount - 1)];

        eligibleDays++;
        if (weight > 0) {
          weightedSold += point.soldQty * weight;
          weightedEligibleDays += weight;
        }
      }
    }

    final velocityMilli = weightedEligibleDays > 0
        ? (weightedSold * velocityScale + (weightedEligibleDays ~/ 2)) ~/
            weightedEligibleDays
        : 0;

    final int? daysOfCoverTenths;
    if (input.currentStockQty <= 0) {
      daysOfCoverTenths = 0;
    } else if (velocityMilli <= 0) {
      daysOfCoverTenths = null;
    } else {
      daysOfCoverTenths = (input.currentStockQty * 10000) ~/ velocityMilli;
    }

    final velocityTargetStock = velocityMilli > 0
        ? (velocityMilli * policy.totalHorizonDays + velocityScale - 1) ~/
            velocityScale
        : 0;
    final floorTarget = policy.respectLowStockFloor ? input.lowStockQty : 0;
    final targetStockQty = math.max(velocityTargetStock, floorTarget);

    final effectiveStock = math.max(0, input.currentStockQty);
    final rawDeficit = math.max(0, targetStockQty - effectiveStock);

    final triggerOrder = rawDeficit > 0 &&
        (daysOfCoverTenths == null ||
            daysOfCoverTenths <= policy.reorderThresholdDays * 10 ||
            (policy.respectLowStockFloor &&
                input.currentStockQty <= input.lowStockQty));

    final suggestedQty = triggerOrder
        ? _roundUpToPack(rawDeficit, input.packSizeQty)
        : 0;
    final estimatedCostPaise = suggestedQty > 0
        ? lineTotalPaise(input.unitCostPaise, suggestedQty, input.unit)
        : 0;

    final dailySalesValuePaise =
        _dailySalesValuePaise(velocityMilli, input.sellingPricePaise, input.unit);

    final urgency = _classifyUrgency(
      currentStockQty: input.currentStockQty,
      lowStockQty: input.lowStockQty,
      velocityMilliPerDay: velocityMilli,
      daysOfCoverTenths: daysOfCoverTenths,
      suggestedOrderQty: suggestedQty,
      policy: policy,
    );

    return SkuReorderRecommendation(
      input: input,
      velocityMilliPerDay: velocityMilli,
      totalSoldInWindow: totalSold,
      eligibleDays: eligibleDays,
      excludedStockoutDays: excludedStockouts,
      daysOfCoverTenths: daysOfCoverTenths,
      targetStockQty: targetStockQty,
      suggestedOrderQty: suggestedQty,
      estimatedCostPaise: estimatedCostPaise,
      dailySalesValuePaise: dailySalesValuePaise,
      urgency: urgency,
      allocatedQty: suggestedQty,
      allocatedCostPaise: estimatedCostPaise,
      budgetStatus: suggestedQty > 0
          ? ReorderBudgetStatus.includedFull
          : ReorderBudgetStatus.notNeeded,
    );
  }

  /// Evaluates all SKUs, prioritizes urgency, applies optional [budgetCeilingPaise],
  /// and groups actionable orders by primary supplier.
  static ReorderPlanSummary buildPlan({
    required List<SkuForecastInput> inputs,
    ReorderForecastPolicy policy = const ReorderForecastPolicy(),
    int? budgetCeilingPaise,
  }) {
    _validatePolicy(policy);
    if (budgetCeilingPaise != null && budgetCeilingPaise < 0) {
      throw const ValidationFailure('Budget ceiling cannot be negative.');
    }

    final evaluated = inputs
        .map((SkuForecastInput input) => evaluateSku(input: input, policy: policy))
        .toList(growable: false);

    final actionable = evaluated
        .where((SkuReorderRecommendation r) => r.needsReorder)
        .toList(growable: false)
      ..sort(_comparePriority);

    final nonActionable = evaluated
        .where((SkuReorderRecommendation r) => !r.needsReorder)
        .toList(growable: false)
      ..sort(
        (SkuReorderRecommendation a, SkuReorderRecommendation b) =>
            a.input.name.toLowerCase().compareTo(b.input.name.toLowerCase()),
      );

    var remainingBudget = budgetCeilingPaise;
    final allocatedActionable = <SkuReorderRecommendation>[];

    for (final item in actionable) {
      if (remainingBudget == null) {
        allocatedActionable.add(item);
        continue;
      }

      if (item.estimatedCostPaise <= remainingBudget) {
        remainingBudget -= item.estimatedCostPaise;
        allocatedActionable.add(item);
        continue;
      }

      if (policy.allowPartialPackUnderBudget &&
          item.input.packSizeQty > 0 &&
          remainingBudget > 0) {
        final partial = _fitPartialOrderWithinBudget(
          item: item,
          remainingBudgetPaise: remainingBudget,
        );
        if (partial != null) {
          remainingBudget -= partial.allocatedCostPaise;
          allocatedActionable.add(partial);
          continue;
        }
      }

      allocatedActionable.add(
        item.copyWithAllocation(
          allocatedQty: 0,
          allocatedCostPaise: 0,
          budgetStatus: ReorderBudgetStatus.deferredByBudget,
        ),
      );
    }

    // Group actionable items by primary supplier.
    final groupedMap = <int?, List<SkuReorderRecommendation>>{};
    for (final item in allocatedActionable) {
      groupedMap
          .putIfAbsent(item.input.supplierId, () => <SkuReorderRecommendation>[])
          .add(item);
    }

    final supplierGroups = <SupplierReorderGroup>[];
    for (final entry in groupedMap.entries) {
      final groupItems = entry.value;
      final first = groupItems.first.input;
      final rawName = first.supplierName?.trim();
      final supplierName = (entry.key == null || rawName == null || rawName.isEmpty)
          ? SupplierReorderGroup.unassignedSupplierLabel
          : rawName;

      var includedCount = 0;
      var deferredCount = 0;
      var totalSuggested = 0;
      var totalAllocated = 0;
      var totalDeferred = 0;

      for (final r in groupItems) {
        if (r.allocatedQty > 0) {
          includedCount++;
        } else {
          deferredCount++;
        }
        totalSuggested += r.estimatedCostPaise;
        totalAllocated += r.allocatedCostPaise;
        totalDeferred += r.deferredCostPaise;
      }

      supplierGroups.add(
        SupplierReorderGroup(
          supplierId: entry.key,
          supplierName: supplierName,
          supplierPhone: first.supplierPhone,
          items: List<SkuReorderRecommendation>.unmodifiable(groupItems),
          includedCount: includedCount,
          deferredCount: deferredCount,
          totalSuggestedCostPaise: totalSuggested,
          totalAllocatedCostPaise: totalAllocated,
          totalDeferredCostPaise: totalDeferred,
        ),
      );
    }

    supplierGroups.sort((SupplierReorderGroup a, SupplierReorderGroup b) {
      // Keep Unassigned Supplier at the end so actionable vendor POs appear first.
      if (a.isUnassigned != b.isUnassigned) {
        return a.isUnassigned ? 1 : -1;
      }
      final allocCmp =
          b.totalAllocatedCostPaise.compareTo(a.totalAllocatedCostPaise);
      if (allocCmp != 0) return allocCmp;
      final suggCmp =
          b.totalSuggestedCostPaise.compareTo(a.totalSuggestedCostPaise);
      if (suggCmp != 0) return suggCmp;
      return a.supplierName.toLowerCase().compareTo(b.supplierName.toLowerCase());
    });

    var criticalCount = 0;
    var reorderSoonCount = 0;
    var healthyCount = 0;
    var stagnantCount = 0;
    var totalExcludedStockouts = 0;

    for (final rec in evaluated) {
      totalExcludedStockouts += rec.excludedStockoutDays;
      switch (rec.urgency) {
        case ReorderUrgency.critical:
          criticalCount++;
        case ReorderUrgency.reorderSoon:
          reorderSoonCount++;
        case ReorderUrgency.healthy:
          healthyCount++;
        case ReorderUrgency.stagnant:
          stagnantCount++;
      }
    }

    var totalSuggestedPaise = 0;
    var totalAllocatedPaise = 0;
    var totalDeferredPaise = 0;
    for (final rec in allocatedActionable) {
      totalSuggestedPaise += rec.estimatedCostPaise;
      totalAllocatedPaise += rec.allocatedCostPaise;
      totalDeferredPaise += rec.deferredCostPaise;
    }

    final combinedAll = <SkuReorderRecommendation>[
      ...allocatedActionable,
      ...nonActionable,
    ];

    return ReorderPlanSummary(
      policy: policy,
      budgetCeilingPaise: budgetCeilingPaise,
      allRecommendations: List<SkuReorderRecommendation>.unmodifiable(combinedAll),
      actionableRecommendations:
          List<SkuReorderRecommendation>.unmodifiable(allocatedActionable),
      supplierGroups: List<SupplierReorderGroup>.unmodifiable(supplierGroups),
      totalSkusEvaluated: evaluated.length,
      actionableSkuCount: allocatedActionable.length,
      criticalSkuCount: criticalCount,
      reorderSoonSkuCount: reorderSoonCount,
      healthySkuCount: healthyCount,
      stagnantSkuCount: stagnantCount,
      totalExcludedStockoutDays: totalExcludedStockouts,
      totalSuggestedCostPaise: totalSuggestedPaise,
      totalAllocatedCostPaise: totalAllocatedPaise,
      totalDeferredCostPaise: totalDeferredPaise,
      remainingBudgetPaise: remainingBudget,
    );
  }

  /// Formats integer-scaled [velocityMilliPerDay] cleanly without floating point.
  static String formatVelocity(int velocityMilliPerDay, ProductUnit unit) {
    if (velocityMilliPerDay <= 0) {
      return switch (unit) {
        ProductUnit.piece => '0 pc/day',
        ProductUnit.kg => '0 g/day',
        ProductUnit.litre => '0 ml/day',
      };
    }

    switch (unit) {
      case ProductUnit.piece:
        final tenths = (velocityMilliPerDay + 50) ~/ 100;
        if (tenths == 0) return '<0.1 pc/day';
        final whole = tenths ~/ 10;
        final frac = tenths % 10;
        return frac == 0 ? '$whole pc/day' : '$whole.$frac pc/day';
      case ProductUnit.kg:
        final baseGrams = (velocityMilliPerDay + 500) ~/ 1000;
        if (baseGrams == 0) return '<1 g/day';
        return '${QuantityFormatter.format(baseGrams, ProductUnit.kg)}/day';
      case ProductUnit.litre:
        final baseMl = (velocityMilliPerDay + 500) ~/ 1000;
        if (baseMl == 0) return '<1 ml/day';
        return '${QuantityFormatter.format(baseMl, ProductUnit.litre)}/day';
    }
  }

  /// Formats integer tenths-of-day cover cleanly (`45` -> `'4.5 d'`, `null` -> `'No sales'`).
  static String formatDaysOfCover(int? daysOfCoverTenths) {
    if (daysOfCoverTenths == null) return 'No sales';
    if (daysOfCoverTenths <= 0) return '0 d (Out)';
    if (daysOfCoverTenths >= 9990) return '999+ d';
    final whole = daysOfCoverTenths ~/ 10;
    final frac = daysOfCoverTenths % 10;
    return frac == 0 ? '$whole d' : '$whole.$frac d';
  }

  /// Formats a supplier's actionable restock plan for WhatsApp / clipboard sharing.
  static String formatSupplierShareText(
    SupplierReorderGroup group, {
    String? shopName,
  }) {
    final activeItems = group.items
        .where((SkuReorderRecommendation r) => r.allocatedQty > 0)
        .toList(growable: false);
    final itemsToFormat = activeItems.isNotEmpty ? activeItems : group.items;

    final buf = StringBuffer();
    if (shopName != null && shopName.trim().isNotEmpty) {
      buf.writeln('${shopName.trim()} — Restock Order');
    } else {
      buf.writeln('Restock Order');
    }
    buf.writeln('Supplier: ${group.supplierName}');
    if (group.supplierPhone != null && group.supplierPhone!.trim().isNotEmpty) {
      buf.writeln('Phone: ${group.supplierPhone!.trim()}');
    }
    buf.writeln('--------------------------------');
    for (var i = 0; i < itemsToFormat.length; i++) {
      final rec = itemsToFormat[i];
      final orderQty = rec.allocatedQty > 0 ? rec.allocatedQty : rec.suggestedOrderQty;
      final lineCost = rec.allocatedQty > 0
          ? rec.allocatedCostPaise
          : rec.estimatedCostPaise;
      final qtyStr = QuantityFormatter.format(orderQty, rec.input.unit);
      final costStr = lineCost > 0
          ? ' (${PaiseFormatter.format(lineCost)})'
          : '';
      buf.writeln('${i + 1}. ${rec.input.name} — $qtyStr$costStr');
    }
    final totalPaise = activeItems.isNotEmpty
        ? group.totalAllocatedCostPaise
        : group.totalSuggestedCostPaise;
    if (totalPaise > 0) {
      buf.writeln('--------------------------------');
      buf.writeln('Est. Total: ${PaiseFormatter.format(totalPaise)}');
    }
    return buf.toString().trimRight();
  }

  static void _validatePolicy(ReorderForecastPolicy policy) {
    if (policy.bucketWeights.isEmpty) {
      throw const ValidationFailure('Bucket weights cannot be empty.');
    }
    var positiveSum = 0;
    for (final w in policy.bucketWeights) {
      if (w < 0) {
        throw const ValidationFailure('Bucket weights cannot be negative.');
      }
      positiveSum += w;
    }
    if (positiveSum <= 0) {
      throw const ValidationFailure(
        'At least one bucket weight must be positive.',
      );
    }
  }

  static int _roundUpToPack(int qty, int packSizeQty) {
    if (qty <= 0) return 0;
    final pack = packSizeQty < 1 ? 1 : packSizeQty;
    return ((qty + pack - 1) ~/ pack) * pack;
  }

  static int _dailySalesValuePaise(
    int velocityMilliPerDay,
    int sellingPricePaise,
    ProductUnit unit,
  ) {
    if (velocityMilliPerDay <= 0 || sellingPricePaise <= 0) return 0;
    if (unit == ProductUnit.piece) {
      return (sellingPricePaise * velocityMilliPerDay + 500) ~/ 1000;
    }
    // For kg/litre: velocityMilliPerDay / 1000 is grams/ml per day, price is per 1000g/ml.
    return (sellingPricePaise * velocityMilliPerDay + 500000) ~/ 1000000;
  }

  static ReorderUrgency _classifyUrgency({
    required int currentStockQty,
    required int lowStockQty,
    required int velocityMilliPerDay,
    required int? daysOfCoverTenths,
    required int suggestedOrderQty,
    required ReorderForecastPolicy policy,
  }) {
    if (currentStockQty <= 0) {
      return ReorderUrgency.critical;
    }
    if (daysOfCoverTenths != null) {
      if (daysOfCoverTenths <= policy.leadTimeDays * 10) {
        return ReorderUrgency.critical;
      }
      if (daysOfCoverTenths <= policy.reorderThresholdDays * 10) {
        return ReorderUrgency.reorderSoon;
      }
    }
    if (suggestedOrderQty > 0 &&
        policy.respectLowStockFloor &&
        currentStockQty <= lowStockQty) {
      return ReorderUrgency.reorderSoon;
    }
    if (velocityMilliPerDay == 0) {
      return ReorderUrgency.stagnant;
    }
    return ReorderUrgency.healthy;
  }

  static int _comparePriority(
    SkuReorderRecommendation a,
    SkuReorderRecommendation b,
  ) {
    final urgCmp = a.urgency.index.compareTo(b.urgency.index);
    if (urgCmp != 0) return urgCmp;

    final aCover = a.daysOfCoverTenths ?? 1 << 30;
    final bCover = b.daysOfCoverTenths ?? 1 << 30;
    final coverCmp = aCover.compareTo(bCover);
    if (coverCmp != 0) return coverCmp;

    final valCmp = b.dailySalesValuePaise.compareTo(a.dailySalesValuePaise);
    if (valCmp != 0) return valCmp;

    return a.input.productId.compareTo(b.input.productId);
  }

  static SkuReorderRecommendation? _fitPartialOrderWithinBudget({
    required SkuReorderRecommendation item,
    required int remainingBudgetPaise,
  }) {
    final pack = math.max(1, item.input.packSizeQty);
    final maxPacks = item.suggestedOrderQty ~/ pack;
    if (maxPacks <= 1 && item.input.unitCostPaise > 0) {
      return null;
    }

    // Search largest affordable pack multiple (binary search for large kg/ml quantities).
    var low = 1;
    var high = maxPacks;
    var bestQty = 0;
    var bestCost = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final candidateQty = mid * pack;
      final candidateCost = lineTotalPaise(
        item.input.unitCostPaise,
        candidateQty,
        item.input.unit,
      );
      if (candidateCost <= remainingBudgetPaise) {
        bestQty = candidateQty;
        bestCost = candidateCost;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    if (bestQty <= 0) return null;
    return item.copyWithAllocation(
      allocatedQty: bestQty,
      allocatedCostPaise: bestCost,
      budgetStatus: ReorderBudgetStatus.includedPartial,
    );
  }
}
