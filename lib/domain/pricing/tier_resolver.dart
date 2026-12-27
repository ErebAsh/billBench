// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Pure integer-paise representation of a quantity-break or wholesale price
/// slab rule (`Phase 115`).
class PriceSlabRule {
  const PriceSlabRule({
    this.id,
    required this.priceListId,
    required this.productId,
    required this.minQty,
    required this.unitPricePaise,
    this.tierType = PriceTierType.retail,
    this.priority = 0,
    this.validFrom,
    this.validTo,
    this.active = true,
    this.priceListName,
  });

  final int? id;
  final int priceListId;
  final int productId;

  /// Inclusive minimum quantity in base integer units (`piece`, `g`, or `ml`).
  final int minQty;

  /// Unit rate in integer paise (`per piece`, `per kg`, or `per litre`).
  final int unitPricePaise;
  final PriceTierType tierType;

  /// Explicit tie-breaker when two active slabs share identical [minQty].
  final int priority;
  final DateTime? validFrom;
  final DateTime? validTo;
  final bool active;
  final String? priceListName;

  /// Returns `true` when this rule is active and [at] falls within `[validFrom, validTo]`.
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

  PriceSlabRule copyWith({
    int? id,
    int? priceListId,
    int? productId,
    int? minQty,
    int? unitPricePaise,
    PriceTierType? tierType,
    int? priority,
    DateTime? validFrom,
    DateTime? validTo,
    bool? active,
    String? priceListName,
  }) {
    return PriceSlabRule(
      id: id ?? this.id,
      priceListId: priceListId ?? this.priceListId,
      productId: productId ?? this.productId,
      minQty: minQty ?? this.minQty,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      tierType: tierType ?? this.tierType,
      priority: priority ?? this.priority,
      validFrom: validFrom ?? this.validFrom,
      validTo: validTo ?? this.validTo,
      active: active ?? this.active,
      priceListName: priceListName ?? this.priceListName,
    );
  }
}

/// Hint describing the nearest higher-quantity slab available for upsell.
class NextSlabHint {
  const NextSlabHint({
    required this.rule,
    required this.additionalQtyNeeded,
    required this.targetMinQty,
    required this.targetUnitPricePaise,
    required this.projectedUnitSavingsPaise,
  });

  final PriceSlabRule rule;
  final int additionalQtyNeeded;
  final int targetMinQty;
  final int targetUnitPricePaise;
  final int projectedUnitSavingsPaise;

  String formatPrompt(ProductUnit unit) {
    final neededText = QuantityFormatter.format(additionalQtyNeeded, unit);
    final rateText = PaiseFormatter.format(targetUnitPricePaise);
    return 'Add $neededText more for $rateText${unit.rateSuffix}';
  }
}

/// Input payload for resolving tiered pricing of a single cart or label item.
class TierResolutionInput {
  const TierResolutionInput({
    required this.productId,
    required this.unit,
    required this.baseRetailPricePaise,
    required this.qty,
    this.priceListId,
    this.isLockedSnapshot = false,
    this.lockedTotalPaise,
    this.fallbackUnitPricePaise,
  });

  final int productId;
  final ProductUnit unit;
  final int baseRetailPricePaise;
  final int qty;

  /// Selected active price list ID (`null` targets default/any matching retail
  /// slabs or falls back to [baseRetailPricePaise]).
  final int? priceListId;

  /// `true` for scanned `SL` weighed packs and `₹`-budget orders that must keep
  /// exact pre-computed snapshot totals.
  final bool isLockedSnapshot;
  final int? lockedTotalPaise;
  final int? fallbackUnitPricePaise;
}

/// Deterministic integer-paise result returned by [TierResolver].
class ResolvedTierPrice {
  const ResolvedTierPrice({
    required this.productId,
    required this.qty,
    required this.unit,
    required this.effectiveUnitPricePaise,
    required this.baseRetailUnitPricePaise,
    required this.lineTotalPaise,
    required this.baseRetailLineTotalPaise,
    required this.savingsPaise,
    required this.isLockedSnapshot,
    this.appliedRule,
    this.nextSlabHint,
  });

  final int productId;
  final int qty;
  final ProductUnit unit;
  final int effectiveUnitPricePaise;
  final int baseRetailUnitPricePaise;
  final int lineTotalPaise;
  final int baseRetailLineTotalPaise;

  /// `baseRetailLineTotalPaise - lineTotalPaise` (can be negative if a custom
  /// price list intentionally carries a surcharge).
  final int savingsPaise;
  final bool isLockedSnapshot;
  final PriceSlabRule? appliedRule;
  final NextSlabHint? nextSlabHint;

  bool get hasTierDiscount =>
      !isLockedSnapshot && effectiveUnitPricePaise < baseRetailUnitPricePaise;
}

/// Batch line descriptor for cart-wide aggregated tier resolution.
class CartTierItemInput {
  const CartTierItemInput({
    required this.lineId,
    required this.productId,
    required this.unit,
    required this.baseRetailPricePaise,
    required this.qty,
    this.isLockedSnapshot = false,
    this.lockedTotalPaise,
  });

  final String lineId;
  final int productId;
  final ProductUnit unit;
  final int baseRetailPricePaise;
  final int qty;
  final bool isLockedSnapshot;
  final int? lockedTotalPaise;
}

/// Aggregate cart resolution summary returned by [TierResolver.resolveCart].
class CartTierResolution {
  const CartTierResolution({
    required this.linesById,
    required this.subtotalPaise,
    required this.baseRetailSubtotalPaise,
    required this.totalSavingsPaise,
  });

  final Map<String, ResolvedTierPrice> linesById;
  final int subtotalPaise;
  final int baseRetailSubtotalPaise;
  final int totalSavingsPaise;
}

/// Pure integer-paise tiered wholesale/retail & quantity-break slab pricing
/// engine (`Phase 115`).
abstract final class TierResolver {
  /// Validates a set of [PriceSlabRule] definitions before persistence.
  ///
  /// Rejects negative rates, `minQty < 1`, invalid IDs, inverted validity
  /// windows, and duplicate `(priceListId, productId, minQty)` keys.
  static void validateRules(Iterable<PriceSlabRule> rules) {
    final seenKeys = <(int, int, int)>{};
    for (final rule in rules) {
      if (rule.priceListId <= 0) {
        throw const ValidationFailure('Price list ID must be positive.');
      }
      if (rule.productId <= 0) {
        throw const ValidationFailure('Product ID must be positive.');
      }
      if (rule.minQty < 1) {
        throw const ValidationFailure(
          'Minimum slab quantity must be at least 1 base unit.',
        );
      }
      if (rule.unitPricePaise < 0) {
        throw const ValidationFailure(
          'Tier unit price cannot be negative.',
        );
      }
      if (rule.validFrom != null &&
          rule.validTo != null &&
          rule.validTo!.toUtc().isBefore(rule.validFrom!.toUtc())) {
        throw const ValidationFailure(
          'Tier validity end timestamp cannot precede start timestamp.',
        );
      }
      final key = (rule.priceListId, rule.productId, rule.minQty);
      if (!seenKeys.add(key)) {
        throw ValidationFailure(
          'Duplicate quantity slab for minQty=${rule.minQty} on priceList=${rule.priceListId}.',
        );
      }
    }
  }

  /// Returns higher-quantity rules whose `unitPricePaise` exceeds a lower
  /// quantity slab's rate so merchants can catch accidental pricing inversions.
  static List<PriceSlabRule> detectInvertedRates(List<PriceSlabRule> rules) {
    if (rules.length < 2) return const <PriceSlabRule>[];
    final sorted = List<PriceSlabRule>.from(rules)
      ..sort((PriceSlabRule a, PriceSlabRule b) => a.minQty.compareTo(b.minQty));
    final inverted = <PriceSlabRule>[];
    var lowestSeen = sorted.first.unitPricePaise;
    for (var i = 1; i < sorted.length; i++) {
      final current = sorted[i];
      if (!current.active) continue;
      if (current.unitPricePaise > lowestSeen) {
        inverted.add(current);
      } else {
        lowestSeen = current.unitPricePaise;
      }
    }
    return List<PriceSlabRule>.unmodifiable(inverted);
  }

  /// Resolves the active [ResolvedTierPrice] for a single [input] using [rules]
  /// evaluated at timestamp [at].
  static ResolvedTierPrice resolve({
    required TierResolutionInput input,
    required List<PriceSlabRule> rules,
    required DateTime at,
    int? defaultRetailPriceListId,
  }) {
    if (input.baseRetailPricePaise < 0) {
      throw const ValidationFailure('Base retail price cannot be negative.');
    }
    if (input.qty < 0) {
      throw const ValidationFailure('Quantity cannot be negative.');
    }

    final baseTotal = lineTotalPaise(
      input.baseRetailPricePaise,
      input.qty,
      input.unit,
    );

    // Scanned SL weighed packs & ₹-budget lines preserve exact snapshot totals.
    if (input.isLockedSnapshot) {
      final lockedTotal = input.lockedTotalPaise ?? baseTotal;
      if (lockedTotal < 0) {
        throw const ValidationFailure('Locked line total cannot be negative.');
      }
      final fallbackRate =
          input.fallbackUnitPricePaise ?? input.baseRetailPricePaise;
      return ResolvedTierPrice(
        productId: input.productId,
        qty: input.qty,
        unit: input.unit,
        effectiveUnitPricePaise: fallbackRate,
        baseRetailUnitPricePaise: input.baseRetailPricePaise,
        lineTotalPaise: lockedTotal,
        baseRetailLineTotalPaise: baseTotal,
        savingsPaise: baseTotal - lockedTotal,
        isLockedSnapshot: true,
      );
    }

    final targetPriceListId = input.priceListId ?? defaultRetailPriceListId;
    final eligible = _filterEligibleRules(
      rules: rules,
      productId: input.productId,
      targetPriceListId: targetPriceListId,
      at: at,
    );

    PriceSlabRule? bestMatch;
    for (final rule in eligible) {
      if (input.qty >= rule.minQty) {
        if (bestMatch == null || _isHigherPrioritySlab(rule, bestMatch)) {
          bestMatch = rule;
        }
      }
    }

    final effectiveUnitPrice = bestMatch?.unitPricePaise ??
        input.fallbackUnitPricePaise ??
        input.baseRetailPricePaise;
    final effectiveTotal = lineTotalPaise(
      effectiveUnitPrice,
      input.qty,
      input.unit,
    );

    final hint = _computeNextSlabHint(
      eligibleRules: eligible,
      currentQty: input.qty,
      currentEffectiveRate: effectiveUnitPrice,
    );

    return ResolvedTierPrice(
      productId: input.productId,
      qty: input.qty,
      unit: input.unit,
      effectiveUnitPricePaise: effectiveUnitPrice,
      baseRetailUnitPricePaise: input.baseRetailPricePaise,
      lineTotalPaise: effectiveTotal,
      baseRetailLineTotalPaise: baseTotal,
      savingsPaise: baseTotal - effectiveTotal,
      isLockedSnapshot: false,
      appliedRule: bestMatch,
      nextSlabHint: hint,
    );
  }

  /// Resolves every line in [items] across [rulesByProductId].
  ///
  /// When [aggregateProductQuantities] is `true` (default), multiple editable
  /// lines referencing the same `productId` pool their quantities to unlock
  /// bulk slabs (e.g., two `2.5 kg` entries reach the `>= 5 kg` tier).
  static CartTierResolution resolveCart({
    required List<CartTierItemInput> items,
    required Map<int, List<PriceSlabRule>> rulesByProductId,
    required DateTime at,
    int? activePriceListId,
    int? defaultRetailPriceListId,
    bool aggregateProductQuantities = true,
  }) {
    final pooledQtyByProduct = <int, int>{};
    if (aggregateProductQuantities) {
      for (final item in items) {
        if (!item.isLockedSnapshot) {
          pooledQtyByProduct[item.productId] =
              (pooledQtyByProduct[item.productId] ?? 0) + item.qty;
        }
      }
    }

    final resolved = <String, ResolvedTierPrice>{};
    var subtotal = 0;
    var baseSubtotal = 0;

    for (final item in items) {
      final productRules =
          rulesByProductId[item.productId] ?? const <PriceSlabRule>[];

      if (item.isLockedSnapshot) {
        final r = resolve(
          input: TierResolutionInput(
            productId: item.productId,
            unit: item.unit,
            baseRetailPricePaise: item.baseRetailPricePaise,
            qty: item.qty,
            priceListId: activePriceListId,
            isLockedSnapshot: true,
            lockedTotalPaise: item.lockedTotalPaise,
          ),
          rules: productRules,
          at: at,
          defaultRetailPriceListId: defaultRetailPriceListId,
        );
        resolved[item.lineId] = r;
        subtotal += r.lineTotalPaise;
        baseSubtotal += r.baseRetailLineTotalPaise;
        continue;
      }

      final evaluationQty = aggregateProductQuantities
          ? (pooledQtyByProduct[item.productId] ?? item.qty)
          : item.qty;

      // Determine slab using pooled quantity, then price this line's exact qty.
      final pooledTier = resolve(
        input: TierResolutionInput(
          productId: item.productId,
          unit: item.unit,
          baseRetailPricePaise: item.baseRetailPricePaise,
          qty: evaluationQty,
          priceListId: activePriceListId,
        ),
        rules: productRules,
        at: at,
        defaultRetailPriceListId: defaultRetailPriceListId,
      );

      final lineTotal = lineTotalPaise(
        pooledTier.effectiveUnitPricePaise,
        item.qty,
        item.unit,
      );
      final baseLineTotal = lineTotalPaise(
        item.baseRetailPricePaise,
        item.qty,
        item.unit,
      );

      final lineResolution = ResolvedTierPrice(
        productId: item.productId,
        qty: item.qty,
        unit: item.unit,
        effectiveUnitPricePaise: pooledTier.effectiveUnitPricePaise,
        baseRetailUnitPricePaise: item.baseRetailPricePaise,
        lineTotalPaise: lineTotal,
        baseRetailLineTotalPaise: baseLineTotal,
        savingsPaise: baseLineTotal - lineTotal,
        isLockedSnapshot: false,
        appliedRule: pooledTier.appliedRule,
        nextSlabHint: pooledTier.nextSlabHint,
      );

      resolved[item.lineId] = lineResolution;
      subtotal += lineTotal;
      baseSubtotal += baseLineTotal;
    }

    return CartTierResolution(
      linesById: Map<String, ResolvedTierPrice>.unmodifiable(resolved),
      subtotalPaise: subtotal,
      baseRetailSubtotalPaise: baseSubtotal,
      totalSavingsPaise: baseSubtotal - subtotal,
    );
  }

  static List<PriceSlabRule> _filterEligibleRules({
    required List<PriceSlabRule> rules,
    required int productId,
    required int? targetPriceListId,
    required DateTime at,
  }) {
    final matches = <PriceSlabRule>[];
    for (final rule in rules) {
      if (rule.productId != productId) continue;
      if (!rule.isEffectiveAt(at)) continue;
      if (targetPriceListId != null && rule.priceListId != targetPriceListId) {
        continue;
      }
      if (targetPriceListId == null && rule.tierType != PriceTierType.retail) {
        continue;
      }
      matches.add(rule);
    }
    return matches;
  }

  static bool _isHigherPrioritySlab(
    PriceSlabRule candidate,
    PriceSlabRule current,
  ) {
    if (candidate.minQty != current.minQty) {
      return candidate.minQty > current.minQty;
    }
    if (candidate.priority != current.priority) {
      return candidate.priority > current.priority;
    }
    return candidate.unitPricePaise < current.unitPricePaise;
  }

  static NextSlabHint? _computeNextSlabHint({
    required List<PriceSlabRule> eligibleRules,
    required int currentQty,
    required int currentEffectiveRate,
  }) {
    PriceSlabRule? nextCheapest;
    for (final rule in eligibleRules) {
      if (rule.minQty <= currentQty) continue;
      if (rule.unitPricePaise >= currentEffectiveRate) continue;
      if (nextCheapest == null ||
          rule.minQty < nextCheapest.minQty ||
          (rule.minQty == nextCheapest.minQty &&
              rule.unitPricePaise < nextCheapest.unitPricePaise)) {
        nextCheapest = rule;
      }
    }
    if (nextCheapest == null) return null;
    return NextSlabHint(
      rule: nextCheapest,
      additionalQtyNeeded: nextCheapest.minQty - currentQty,
      targetMinQty: nextCheapest.minQty,
      targetUnitPricePaise: nextCheapest.unitPricePaise,
      projectedUnitSavingsPaise:
          currentEffectiveRate - nextCheapest.unitPricePaise,
    );
  }
}
