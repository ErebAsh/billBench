// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/line_calculator.dart' as calc;

/// Pure domain component participating in a [PromoSchemeDefinition] (`Phase 116`).
class PromoComponentRule {
  const PromoComponentRule({
    required this.productId,
    required this.role,
    required this.requiredQty,
  });

  final int productId;
  final PromoComponentRole role;

  /// Base-unit requirement per single scheme application (`piece`, `g`, or `ml`).
  final int requiredQty;
}

/// Pure domain descriptor for BOGO, Combo Pack, Festival %, or Festival Flat
/// schemes evaluated deterministically in integer paise (`Phase 116`).
class PromoSchemeDefinition {
  const PromoSchemeDefinition({
    required this.id,
    required this.code,
    required this.name,
    required this.schemeType,
    this.discountBps = 0,
    this.flatDiscountPaise = 0,
    this.bundlePricePaise = 0,
    this.minBillPaise = 0,
    this.priority = 0,
    this.isStackable = false,
    this.maxApplicationsPerBill,
    this.validFrom,
    this.validTo,
    this.active = true,
    this.components = const <PromoComponentRule>[],
  });

  final int id;
  final String code;
  final String name;
  final PromoSchemeType schemeType;
  final int discountBps;
  final int flatDiscountPaise;
  final int bundlePricePaise;
  final int minBillPaise;
  final int priority;
  final bool isStackable;
  final int? maxApplicationsPerBill;
  final DateTime? validFrom;
  final DateTime? validTo;
  final bool active;
  final List<PromoComponentRule> components;

  /// Returns `true` when [active] is set and [at] falls inside `[validFrom, validTo]`.
  bool isEffectiveAt(DateTime at) {
    if (!active) return false;
    final utcAt = at.toUtc();
    if (validFrom != null && utcAt.isBefore(validFrom!.toUtc())) {
      return false;
    }
    if (validTo != null && utcAt.isAfter(validTo!.toUtc())) {
      return false;
    }
    return true;
  }
}

/// Minimal immutable cart line input evaluated by [SchemeEngine].
class SchemeCartItem {
  const SchemeCartItem({
    required this.lineId,
    required this.productId,
    required this.nameSnapshot,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    this.isLockedSnapshot = false,
    this.lockedTotalPaise,
  });

  final String lineId;
  final int productId;
  final String nameSnapshot;
  final ProductUnit unit;
  final int unitPricePaise;
  final int qty;
  final bool isLockedSnapshot;
  final int? lockedTotalPaise;

  int get lineTotalPaise {
    if (isLockedSnapshot && lockedTotalPaise != null) {
      return lockedTotalPaise!;
    }
    return lineTotalPaiseCalc;
  }

  int get lineTotalPaiseCalc => calc.lineTotalPaise(unitPricePaise, qty, unit);

  static int lineTotalPaiseForUnit(int unitPrice, int q, ProductUnit u) =>
      calc.lineTotalPaise(unitPrice, q, u);
}

/// Single scheme application breakdown recorded by [SchemeEngine.evaluate].
class AppliedSchemeApplication {
  const AppliedSchemeApplication({
    required this.schemeId,
    required this.code,
    required this.name,
    required this.schemeType,
    required this.applicationsCount,
    required this.discountPaise,
    required this.consumedQtyByProduct,
  });

  final int schemeId;
  final String code;
  final String name;
  final PromoSchemeType schemeType;
  final int applicationsCount;
  final int discountPaise;
  final Map<int, int> consumedQtyByProduct;
}

/// Full deterministic evaluation summary returned by [SchemeEngine.evaluate].
class SchemeEvaluationResult {
  const SchemeEvaluationResult({
    required this.rawSubtotalPaise,
    required this.eligibleSubtotalPaise,
    required this.totalDiscountPaise,
    required this.postSchemeTotalPaise,
    required this.appliedSchemes,
    required this.skippedSchemeIds,
  });

  final int rawSubtotalPaise;
  final int eligibleSubtotalPaise;
  final int totalDiscountPaise;
  final int postSchemeTotalPaise;
  final List<AppliedSchemeApplication> appliedSchemes;
  final List<int> skippedSchemeIds;

  bool get hasSavings => totalDiscountPaise > 0;
}

class _MutableProductPool {
  _MutableProductPool({
    required this.productId,
    required this.unit,
    required this.unitPricePaise,
    required this.remainingQty,
  });

  final int productId;
  final ProductUnit unit;
  final int unitPricePaise;
  int remainingQty;
}

/// Pure integer-paise Combo Pack, BOGO & Festival Scheme evaluator (`Phase 116`).
abstract final class SchemeEngine {
  static const int maxBasisPoints = 10000;

  /// Validates a [PromoSchemeDefinition] prior to persistence.
  static void validateScheme(PromoSchemeDefinition scheme) {
    if (scheme.code.trim().isEmpty) {
      throw const ValidationFailure('Scheme code cannot be empty.');
    }
    if (scheme.name.trim().isEmpty) {
      throw const ValidationFailure('Scheme name cannot be empty.');
    }
    if (scheme.discountBps < 0 || scheme.discountBps > maxBasisPoints) {
      throw const ValidationFailure(
        'Discount basis points must be between 0 and 10000.',
      );
    }
    if (scheme.flatDiscountPaise < 0 ||
        scheme.bundlePricePaise < 0 ||
        scheme.minBillPaise < 0) {
      throw const ValidationFailure('Scheme monetary values cannot be negative.');
    }
    if (scheme.maxApplicationsPerBill != null &&
        scheme.maxApplicationsPerBill! < 1) {
      throw const ValidationFailure(
        'Max applications per bill must be at least 1.',
      );
    }
    if (scheme.validFrom != null &&
        scheme.validTo != null &&
        scheme.validTo!.toUtc().isBefore(scheme.validFrom!.toUtc())) {
      throw const ValidationFailure(
        'Scheme validTo timestamp cannot precede validFrom.',
      );
    }

    for (final comp in scheme.components) {
      if (comp.productId <= 0) {
        throw const ValidationFailure('Component product ID must be positive.');
      }
      if (comp.requiredQty < 1) {
        throw const ValidationFailure(
          'Component required quantity must be at least 1.',
        );
      }
    }

    switch (scheme.schemeType) {
      case PromoSchemeType.bogo:
        final hasTrigger = scheme.components.any(
          (PromoComponentRule c) => c.role == PromoComponentRole.trigger,
        );
        final hasReward = scheme.components.any(
          (PromoComponentRule c) => c.role == PromoComponentRole.reward,
        );
        if (!hasTrigger || !hasReward) {
          throw const ValidationFailure(
            'BOGO scheme requires at least one trigger and one reward item.',
          );
        }
      case PromoSchemeType.combo:
        final comboItems = scheme.components.where(
          (PromoComponentRule c) => c.role == PromoComponentRole.comboItem,
        );
        if (comboItems.length < 2) {
          throw const ValidationFailure(
            'Combo pack scheme requires at least two combo items.',
          );
        }
      case PromoSchemeType.festivalPercent:
        if (scheme.discountBps <= 0) {
          throw const ValidationFailure(
            'Festival percent scheme requires discountBps > 0.',
          );
        }
      case PromoSchemeType.festivalFlat:
        if (scheme.flatDiscountPaise <= 0) {
          throw const ValidationFailure(
            'Festival flat scheme requires flatDiscountPaise > 0.',
          );
        }
    }
  }

  /// Evaluates [schemes] deterministically across [items] at timestamp [at].
  ///
  /// Locked snapshots (`SL` weighed labels and `₹`-budget orders) keep their
  /// committed totals when [excludeLockedSnapshots] is `true` (default).
  static SchemeEvaluationResult evaluate({
    required List<SchemeCartItem> items,
    required List<PromoSchemeDefinition> schemes,
    required DateTime at,
    bool excludeLockedSnapshots = true,
  }) {
    var rawSubtotal = 0;
    var eligibleSubtotal = 0;
    final pools = <int, _MutableProductPool>{};

    for (final item in items) {
      final total = item.lineTotalPaise;
      rawSubtotal += total;
      if (excludeLockedSnapshots && item.isLockedSnapshot) {
        continue;
      }
      eligibleSubtotal += total;
      final existing = pools[item.productId];
      if (existing == null) {
        pools[item.productId] = _MutableProductPool(
          productId: item.productId,
          unit: item.unit,
          unitPricePaise: item.unitPricePaise,
          remainingQty: item.qty,
        );
      } else {
        existing.remainingQty += item.qty;
      }
    }

    if (items.isEmpty || eligibleSubtotal <= 0 || schemes.isEmpty) {
      return SchemeEvaluationResult(
        rawSubtotalPaise: rawSubtotal,
        eligibleSubtotalPaise: eligibleSubtotal,
        totalDiscountPaise: 0,
        postSchemeTotalPaise: rawSubtotal,
        appliedSchemes: const <AppliedSchemeApplication>[],
        skippedSchemeIds: const <int>[],
      );
    }

    final activeInWindow = schemes
        .where((PromoSchemeDefinition s) => s.isEffectiveAt(at))
        .toList(growable: false)
      ..sort(_comparePriorityThenId);

    var totalDiscount = 0;
    var remainingEligibleSubtotal = eligibleSubtotal;
    var billExclusiveBlocked = false;
    final applied = <AppliedSchemeApplication>[];
    final skipped = <int>[];

    for (final scheme in activeInWindow) {
      if (remainingEligibleSubtotal <= 0) {
        skipped.add(scheme.id);
        continue;
      }

      AppliedSchemeApplication? result;
      switch (scheme.schemeType) {
        case PromoSchemeType.bogo:
          result = _applyBogo(scheme, pools);
        case PromoSchemeType.combo:
          result = _applyCombo(scheme, pools);
        case PromoSchemeType.festivalPercent:
        case PromoSchemeType.festivalFlat:
          if (billExclusiveBlocked && !scheme.isStackable) {
            skipped.add(scheme.id);
            continue;
          }
          final targetIds = <int>{
            for (final c in scheme.components) c.productId,
          };
          result = _applyFestivalScheme(
            scheme,
            pools: pools,
            targetProductIds: targetIds,
            remainingEligibleSubtotal: remainingEligibleSubtotal,
          );
          if (result != null && !scheme.isStackable) {
            billExclusiveBlocked = true;
          }
      }

      if (result == null || result.discountPaise <= 0) {
        skipped.add(scheme.id);
        continue;
      }

      final clampedDiscount =
          math.min(result.discountPaise, remainingEligibleSubtotal);
      if (clampedDiscount <= 0) {
        skipped.add(scheme.id);
        continue;
      }

      // Consume unconsumed pool units when non-stackable so no unit gets double-counted.
      if (!scheme.isStackable && result.consumedQtyByProduct.isNotEmpty) {
        for (final entry in result.consumedQtyByProduct.entries) {
          final pool = pools[entry.key];
          if (pool != null) {
            pool.remainingQty = math.max(0, pool.remainingQty - entry.value);
          }
        }
      }

      applied.add(
        clampedDiscount == result.discountPaise
            ? result
            : AppliedSchemeApplication(
                schemeId: result.schemeId,
                code: result.code,
                name: result.name,
                schemeType: result.schemeType,
                applicationsCount: result.applicationsCount,
                discountPaise: clampedDiscount,
                consumedQtyByProduct: result.consumedQtyByProduct,
              ),
      );
      totalDiscount += clampedDiscount;
      remainingEligibleSubtotal -= clampedDiscount;
    }

    return SchemeEvaluationResult(
      rawSubtotalPaise: rawSubtotal,
      eligibleSubtotalPaise: eligibleSubtotal,
      totalDiscountPaise: totalDiscount,
      postSchemeTotalPaise: rawSubtotal - totalDiscount,
      appliedSchemes: List<AppliedSchemeApplication>.unmodifiable(applied),
      skippedSchemeIds: List<int>.unmodifiable(skipped),
    );
  }

  static int _comparePriorityThenId(
    PromoSchemeDefinition a,
    PromoSchemeDefinition b,
  ) {
    final prioCmp = b.priority.compareTo(a.priority);
    if (prioCmp != 0) return prioCmp;
    return a.id.compareTo(b.id);
  }

  static AppliedSchemeApplication? _applyBogo(
    PromoSchemeDefinition scheme,
    Map<int, _MutableProductPool> pools,
  ) {
    final triggers = scheme.components
        .where((PromoComponentRule c) => c.role == PromoComponentRole.trigger)
        .toList(growable: false);
    final rewards = scheme.components
        .where((PromoComponentRule c) => c.role == PromoComponentRole.reward)
        .toList(growable: false);
    if (triggers.isEmpty || rewards.isEmpty) return null;

    // Aggregate required quantities per product across trigger + reward roles
    // (handles same-SKU BOGO cleanly, e.g. Buy 2 + Get 1 = 3 units required).
    final perAppQty = <int, int>{};
    for (final t in triggers) {
      perAppQty[t.productId] = (perAppQty[t.productId] ?? 0) + t.requiredQty;
    }
    for (final r in rewards) {
      perAppQty[r.productId] = (perAppQty[r.productId] ?? 0) + r.requiredQty;
    }

    var maxApps = 1 << 30;
    for (final entry in perAppQty.entries) {
      final pool = pools[entry.key];
      if (pool == null || pool.remainingQty < entry.value) return null;
      final possible = pool.remainingQty ~/ entry.value;
      if (possible < maxApps) maxApps = possible;
    }
    if (scheme.maxApplicationsPerBill != null) {
      maxApps = math.min(maxApps, scheme.maxApplicationsPerBill!);
    }
    if (maxApps <= 0) return null;

    var rewardDiscount = 0;
    for (final reward in rewards) {
      final pool = pools[reward.productId];
      if (pool == null) return null;
      final totalFreeQty = reward.requiredQty * maxApps;
      rewardDiscount +=
          calc.lineTotalPaise(pool.unitPricePaise, totalFreeQty, pool.unit);
    }
    if (rewardDiscount <= 0) return null;

    final consumed = <int, int>{
      for (final entry in perAppQty.entries) entry.key: entry.value * maxApps,
    };

    return AppliedSchemeApplication(
      schemeId: scheme.id,
      code: scheme.code,
      name: scheme.name,
      schemeType: scheme.schemeType,
      applicationsCount: maxApps,
      discountPaise: rewardDiscount,
      consumedQtyByProduct: Map<int, int>.unmodifiable(consumed),
    );
  }

  static AppliedSchemeApplication? _applyCombo(
    PromoSchemeDefinition scheme,
    Map<int, _MutableProductPool> pools,
  ) {
    final items = scheme.components
        .where((PromoComponentRule c) => c.role == PromoComponentRole.comboItem)
        .toList(growable: false);
    if (items.length < 2) return null;

    final perComboQty = <int, int>{};
    for (final c in items) {
      perComboQty[c.productId] = (perComboQty[c.productId] ?? 0) + c.requiredQty;
    }

    var maxBundles = 1 << 30;
    var singleBundleNormalPaise = 0;
    for (final entry in perComboQty.entries) {
      final pool = pools[entry.key];
      if (pool == null || pool.remainingQty < entry.value) return null;
      final possible = pool.remainingQty ~/ entry.value;
      if (possible < maxBundles) maxBundles = possible;
      singleBundleNormalPaise +=
          calc.lineTotalPaise(pool.unitPricePaise, entry.value, pool.unit);
    }
    if (scheme.maxApplicationsPerBill != null) {
      maxBundles = math.min(maxBundles, scheme.maxApplicationsPerBill!);
    }
    if (maxBundles <= 0) return null;

    final savingsPerBundle = singleBundleNormalPaise - scheme.bundlePricePaise;
    if (savingsPerBundle <= 0) return null;

    final consumed = <int, int>{
      for (final entry in perComboQty.entries) entry.key: entry.value * maxBundles,
    };

    return AppliedSchemeApplication(
      schemeId: scheme.id,
      code: scheme.code,
      name: scheme.name,
      schemeType: scheme.schemeType,
      applicationsCount: maxBundles,
      discountPaise: savingsPerBundle * maxBundles,
      consumedQtyByProduct: Map<int, int>.unmodifiable(consumed),
    );
  }

  static AppliedSchemeApplication? _applyFestivalScheme(
    PromoSchemeDefinition scheme, {
    required Map<int, _MutableProductPool> pools,
    required Set<int> targetProductIds,
    required int remainingEligibleSubtotal,
  }) {
    var scopeSubtotal = 0;
    if (targetProductIds.isEmpty) {
      scopeSubtotal = remainingEligibleSubtotal;
    } else {
      for (final productId in targetProductIds) {
        final pool = pools[productId];
        if (pool == null || pool.remainingQty <= 0) continue;
        scopeSubtotal +=
            calc.lineTotalPaise(pool.unitPricePaise, pool.remainingQty, pool.unit);
      }
      scopeSubtotal = math.min(scopeSubtotal, remainingEligibleSubtotal);
    }

    if (scopeSubtotal <= 0 || scopeSubtotal < scheme.minBillPaise) {
      return null;
    }

    final rawDiscount = switch (scheme.schemeType) {
      PromoSchemeType.festivalPercent =>
        (scopeSubtotal * scheme.discountBps + (maxBasisPoints ~/ 2)) ~/
            maxBasisPoints,
      PromoSchemeType.festivalFlat =>
        math.min(scheme.flatDiscountPaise, scopeSubtotal),
      _ => 0,
    };

    if (rawDiscount <= 0) return null;

    return AppliedSchemeApplication(
      schemeId: scheme.id,
      code: scheme.code,
      name: scheme.name,
      schemeType: scheme.schemeType,
      applicationsCount: 1,
      discountPaise: rawDiscount,
      consumedQtyByProduct: const <int, int>{},
    );
  }
}
