// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/domain/pricing/round_off_calculator.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic property-based generator backing all Phase 121 randomized
/// financial invariant suites. Every assertion failure embeds `(seed, trial)`
/// context so counterexamples reproduce deterministically across runs.
class _PropertyRng {
  _PropertyRng(this.seed) : _random = math.Random(seed);

  final int seed;
  final math.Random _random;

  int nextInt(int max) => _random.nextInt(max);

  int range(int minInclusive, int maxInclusive) {
    if (maxInclusive <= minInclusive) return minInclusive;
    return minInclusive + _random.nextInt(maxInclusive - minInclusive + 1);
  }

  bool chance(int numerator, [int denominator = 100]) =>
      _random.nextInt(denominator) < numerator;

  T pick<T>(List<T> items) => items[_random.nextInt(items.length)];

  ProductUnit nextUnit() => pick<ProductUnit>(ProductUnit.values);

  /// Weighted generator mixing exact boundary/prime prices with wide shop values.
  int nextPricePaise({int maxPaise = 250000}) {
    final bucket = nextInt(20);
    if (bucket == 0) return 0;
    if (bucket == 1) return 1;
    if (bucket == 2) return 49;
    if (bucket == 3) return 50;
    if (bucket == 4) return 99;
    if (bucket == 5) return 100;
    if (bucket == 6) return pick<int>(const <int>[333, 777, 1319, 4450, 9999]);
    return range(10, maxPaise);
  }

  /// Weighted quantity generator appropriate for [unit] (`piece`, `g`, `ml`).
  int nextQtyForUnit(ProductUnit unit, {int minQty = 1}) {
    if (unit == ProductUnit.piece) {
      final upper = math.max(minQty, 60);
      if (chance(10)) return minQty;
      if (chance(15)) return range(minQty, math.min(minQty + 4, upper));
      return range(minQty, upper);
    }
    final bucket = nextInt(12);
    if (bucket == 0) return math.max(minQty, 1);
    if (bucket == 1) return math.max(minQty, 250);
    if (bucket == 2) return math.max(minQty, 333);
    if (bucket == 3) return math.max(minQty, 500);
    if (bucket == 4) return math.max(minQty, 750);
    if (bucket == 5) return math.max(minQty, 1000);
    if (bucket == 6) return math.max(minQty, 5000);
    return range(math.max(minQty, 10), 40000);
  }

  /// Splits [total] into [parts] non-negative integers summing strictly to [total].
  List<int> partitionNonNegative(int total, int parts) {
    assert(total >= 0 && parts >= 1);
    if (parts == 1) return <int>[total];
    final cuts = List<int>.generate(parts - 1, (_) => nextInt(total + 1))
      ..sort();
    final out = <int>[];
    var prev = 0;
    for (final cut in cuts) {
      out.add(cut - prev);
      prev = cut;
    }
    out.add(total - prev);
    return out;
  }

  /// Splits positive [total] into strictly positive integers (`<= maxSteps`) whose
  /// sum equals [total].
  List<int> partitionPositive(int total, {int maxSteps = 5}) {
    assert(total >= 1);
    final steps = math.min(total, range(1, maxSteps));
    if (steps == 1) return <int>[total];
    final result = <int>[];
    var remaining = total;
    for (var i = 0; i < steps - 1; i++) {
      final leftAfter = steps - i - 1;
      final maxTake = remaining - leftAfter;
      final take = range(1, maxTake);
      result.add(take);
      remaining -= take;
    }
    result.add(remaining);
    return result;
  }
}

class _CatalogSku {
  const _CatalogSku({
    required this.productId,
    required this.name,
    required this.unit,
    required this.retailPricePaise,
    required this.costPaise,
    required this.hsn,
    required this.gstSlab,
  });

  final int productId;
  final String name;
  final ProductUnit unit;
  final int retailPricePaise;
  final int? costPaise;
  final String hsn;
  final GstSlab gstSlab;
}

List<_CatalogSku> _generateCatalog(
  _PropertyRng rng, {
  int minCount = 2,
  int maxCount = 6,
  int minRetailPaise = 200,
}) {
  final count = rng.range(minCount, maxCount);
  final skus = <_CatalogSku>[];
  for (var i = 0; i < count; i++) {
    final unit = rng.nextUnit();
    final retail = math.max(minRetailPaise, rng.nextPricePaise(maxPaise: 50000));
    final cost = rng.chance(80)
        ? rng.range(100, (retail * 12) ~/ 10)
        : null;
    skus.add(
      _CatalogSku(
        productId: i + 1,
        name: 'SKU-${i + 1}',
        unit: unit,
        retailPricePaise: retail,
        costPaise: cost,
        hsn: '${1001 + (i % 4)}',
        gstSlab: rng.pick<GstSlab>(GstSlab.values),
      ),
    );
  }
  return skus;
}

Map<int, List<PriceSlabRule>> _generateTierRules(
  _PropertyRng rng,
  List<_CatalogSku> catalog,
  DateTime now,
) {
  final out = <int, List<PriceSlabRule>>{};
  var nextRuleId = 1;

  for (final sku in catalog) {
    final rules = <PriceSlabRule>[];
    for (final listId in const <int>[1, 2, 3]) {
      final tierType = switch (listId) {
        1 => PriceTierType.retail,
        2 => PriceTierType.wholesale,
        _ => PriceTierType.custom,
      };
      final slabCount = rng.range(0, 3);
      final usedMinQtys = <int>{};
      var currentRate = sku.retailPricePaise;

      for (var s = 0; s < slabCount; s++) {
        final minQty = sku.unit == ProductUnit.piece
            ? rng.range(1 + s * 3, 4 + s * 6)
            : rng.range(500 + s * 2000, 1500 + s * 5000);
        if (!usedMinQtys.add(minQty)) continue;

        final maxDiscounted = math.max(1, currentRate);
        final rate = rng.chance(85)
            ? rng.range(math.max(1, maxDiscounted ~/ 2), maxDiscounted)
            : rng.range(1, sku.retailPricePaise + 500);
        currentRate = math.min(currentRate, rate);

        final active = rng.chance(85);
        DateTime? validFrom;
        DateTime? validTo;
        if (rng.chance(25)) {
          // 15% valid active window, 10% expired/future window
          if (rng.chance(60)) {
            validFrom = now.subtract(const Duration(days: 2));
            validTo = now.add(const Duration(days: 2));
          } else if (rng.chance(50)) {
            validFrom = now.subtract(const Duration(days: 10));
            validTo = now.subtract(const Duration(days: 1));
          } else {
            validFrom = now.add(const Duration(days: 1));
            validTo = now.add(const Duration(days: 10));
          }
        }

        rules.add(
          PriceSlabRule(
            id: nextRuleId++,
            priceListId: listId,
            productId: sku.productId,
            minQty: minQty,
            unitPricePaise: rate,
            tierType: tierType,
            priority: rng.range(0, 5),
            validFrom: validFrom,
            validTo: validTo,
            active: active,
            priceListName: tierType.displayLabel,
          ),
        );
      }
    }
    out[sku.productId] = rules;
  }
  return out;
}

List<PromoSchemeDefinition> _generateSchemes(
  _PropertyRng rng,
  List<_CatalogSku> catalog,
  DateTime now,
) {
  final schemes = <PromoSchemeDefinition>[];
  final schemeCount = rng.range(1, 4);

  for (var i = 0; i < schemeCount; i++) {
    final id = i + 1;
    final type = rng.pick<PromoSchemeType>(PromoSchemeType.values);
    final priority = rng.range(0, 20);
    final isStackable = rng.chance(40);
    final active = rng.chance(90);
    final maxApps = rng.chance(50) ? rng.range(1, 4) : null;

    DateTime? validFrom;
    DateTime? validTo;
    if (rng.chance(25)) {
      if (rng.chance(70)) {
        validFrom = now.subtract(const Duration(hours: 12));
        validTo = now.add(const Duration(hours: 12));
      } else {
        validFrom = now.add(const Duration(days: 2));
        validTo = now.add(const Duration(days: 5));
      }
    }

    switch (type) {
      case PromoSchemeType.bogo:
        final trigSku = rng.pick(catalog);
        final rewSku = rng.chance(50) ? trigSku : rng.pick(catalog);
        final trigQty = trigSku.unit == ProductUnit.piece
            ? rng.range(1, 4)
            : rng.range(500, 2000);
        final rewQty = rewSku.unit == ProductUnit.piece
            ? rng.range(1, 2)
            : rng.range(250, 1000);
        schemes.add(
          PromoSchemeDefinition(
            id: id,
            code: 'BOGO$id',
            name: 'BOGO Scheme $id',
            schemeType: PromoSchemeType.bogo,
            priority: priority,
            isStackable: isStackable,
            maxApplicationsPerBill: maxApps,
            validFrom: validFrom,
            validTo: validTo,
            active: active,
            components: <PromoComponentRule>[
              PromoComponentRule(
                productId: trigSku.productId,
                role: PromoComponentRole.trigger,
                requiredQty: trigQty,
              ),
              PromoComponentRule(
                productId: rewSku.productId,
                role: PromoComponentRole.reward,
                requiredQty: rewQty,
              ),
            ],
          ),
        );
      case PromoSchemeType.combo:
        final first = catalog.first;
        final second = catalog.last;
        if (first.productId == second.productId) {
          continue;
        }
        final q1 = first.unit == ProductUnit.piece
            ? rng.range(1, 3)
            : rng.range(500, 1500);
        final q2 = second.unit == ProductUnit.piece
            ? rng.range(1, 3)
            : rng.range(500, 1500);
        final normal = lineTotalPaise(first.retailPricePaise, q1, first.unit) +
            lineTotalPaise(second.retailPricePaise, q2, second.unit);
        final bundlePrice = rng.range(0, math.max(1, normal));
        schemes.add(
          PromoSchemeDefinition(
            id: id,
            code: 'COMBO$id',
            name: 'Combo Scheme $id',
            schemeType: PromoSchemeType.combo,
            bundlePricePaise: bundlePrice,
            priority: priority,
            isStackable: isStackable,
            maxApplicationsPerBill: maxApps,
            validFrom: validFrom,
            validTo: validTo,
            active: active,
            components: <PromoComponentRule>[
              PromoComponentRule(
                productId: first.productId,
                role: PromoComponentRole.comboItem,
                requiredQty: q1,
              ),
              PromoComponentRule(
                productId: second.productId,
                role: PromoComponentRole.comboItem,
                requiredQty: q2,
              ),
            ],
          ),
        );
      case PromoSchemeType.festivalPercent:
        final bps = rng.range(100, 5000);
        final minBill = rng.chance(40) ? rng.range(1000, 20000) : 0;
        final scoped = rng.chance(45);
        final target = scoped
            ? <PromoComponentRule>[
                PromoComponentRule(
                  productId: rng.pick(catalog).productId,
                  role: PromoComponentRole.comboItem,
                  requiredQty: 1,
                ),
              ]
            : const <PromoComponentRule>[];
        schemes.add(
          PromoSchemeDefinition(
            id: id,
            code: 'FESTPCT$id',
            name: 'Festival % $id',
            schemeType: PromoSchemeType.festivalPercent,
            discountBps: bps,
            minBillPaise: minBill,
            priority: priority,
            isStackable: isStackable,
            validFrom: validFrom,
            validTo: validTo,
            active: active,
            components: target,
          ),
        );
      case PromoSchemeType.festivalFlat:
        final flat = rng.range(100, 8000);
        final minBill = rng.chance(40) ? rng.range(1000, 20000) : 0;
        schemes.add(
          PromoSchemeDefinition(
            id: id,
            code: 'FESTFLAT$id',
            name: 'Festival Flat $id',
            schemeType: PromoSchemeType.festivalFlat,
            flatDiscountPaise: flat,
            minBillPaise: minBill,
            priority: priority,
            isStackable: isStackable,
            validFrom: validFrom,
            validTo: validTo,
            active: active,
          ),
        );
    }
  }
  return schemes;
}

void main() {
  final evaluationTime = DateTime.utc(2026, 12, 27, 12, 0);

  group('Phase 121 Property Suite — Line & Budget Math (1,000 trials)', () {
    test('lineTotalPaise & computeBudgetLine preserve integer rounding bounds across 1,000 randomized cases', () {
      const seed = 12101;
      final rng = _PropertyRng(seed);

      for (var trial = 0; trial < 1000; trial++) {
        final unit = rng.nextUnit();
        final pricePaise = rng.nextPricePaise();
        final qty = unit == ProductUnit.piece
            ? rng.range(0, 150)
            : rng.range(0, 50000);
        final tag = 'seed=$seed trial=$trial unit=${unit.dbValue} p=$pricePaise q=$qty';

        final total = lineTotalPaise(pricePaise, qty, unit);
        expect(total, greaterThanOrEqualTo(0), reason: tag);

        if (pricePaise == 0 || qty == 0) {
          expect(total, equals(0), reason: tag);
        }

        if (unit == ProductUnit.piece) {
          expect(total, equals(pricePaise * qty), reason: tag);
        } else {
          // Exact integer half-up check: (p*q) - (total*1000) strictly in [-500, +499].
          final scaledError = (pricePaise * qty) - (total * 1000);
          expect(scaledError, inInclusiveRange(-500, 499), reason: tag);

          // Whole kg/litre multiples match direct rupee multiplication without drift.
          if (qty % 1000 == 0) {
            expect(total, equals(pricePaise * (qty ~/ 1000)), reason: tag);
          }

          // Budget-first line locks total == budgetPaise and picks nearest whole g/ml.
          if (pricePaise > 0) {
            final budgetPaise = rng.range(100, 100000);
            final budgetLine = computeBudgetLine(
              budgetPaise: budgetPaise,
              pricePaise: pricePaise,
              unit: unit,
            );
            expect(budgetLine.lineTotalPaise, equals(budgetPaise), reason: tag);
            expect(budgetLine.qty, greaterThanOrEqualTo(0), reason: tag);

            final qtyError =
                (budgetLine.qty * pricePaise) - (budgetPaise * 1000);
            final halfPriceUp = (pricePaise + 1) ~/ 2;
            expect(
              qtyError.abs(),
              lessThanOrEqualTo(halfPriceUp),
              reason: '$tag budget=$budgetPaise',
            );

            final recomputed = lineTotalPaise(pricePaise, budgetLine.qty, unit);
            final maxDrift = (halfPriceUp + 500) ~/ 1000 + 1;
            expect(
              (recomputed - budgetPaise).abs(),
              lessThanOrEqualTo(maxDrift),
              reason: '$tag budget=$budgetPaise',
            );
          }
        }

        // Monotonicity in quantity & price.
        final extraQtyTotal = lineTotalPaise(pricePaise, qty + 1, unit);
        final extraPriceTotal = lineTotalPaise(pricePaise + 1, qty, unit);
        expect(extraQtyTotal, greaterThanOrEqualTo(total), reason: tag);
        expect(extraPriceTotal, greaterThanOrEqualTo(total), reason: tag);
      }
    });
  });

  group('Phase 121 Property Suite — TierResolver Conservation (1,000 trials)', () {
    test('TierResolver.resolve & resolveCart conserve totals and lock snapshots across 1,000 randomized catalogs', () {
      const seed = 12102;
      final rng = _PropertyRng(seed);

      for (var trial = 0; trial < 1000; trial++) {
        final catalog = _generateCatalog(rng);
        final rulesByProduct = _generateTierRules(rng, catalog, evaluationTime);
        final activePriceListId = rng.pick<int?>(const <int?>[null, 1, 2, 3]);
        final aggregate = rng.chance(70);
        final lineCount = rng.range(1, 8);
        final tag = 'seed=$seed trial=$trial list=$activePriceListId agg=$aggregate';

        final items = <CartTierItemInput>[];
        for (var i = 0; i < lineCount; i++) {
          final sku = rng.pick(catalog);
          final qty = rng.nextQtyForUnit(sku.unit);
          final isLocked = rng.chance(25);
          final lockedTotal = isLocked
              ? rng.range(100, 150000)
              : null;

          items.add(
            CartTierItemInput(
              lineId: 'line_${trial}_$i',
              productId: sku.productId,
              unit: sku.unit,
              baseRetailPricePaise: sku.retailPricePaise,
              qty: qty,
              isLockedSnapshot: isLocked,
              lockedTotalPaise: lockedTotal,
            ),
          );
        }

        final cartResult = TierResolver.resolveCart(
          items: items,
          rulesByProductId: rulesByProduct,
          at: evaluationTime,
          activePriceListId: activePriceListId,
          defaultRetailPriceListId: 1,
          aggregateProductQuantities: aggregate,
        );

        expect(cartResult.linesById.length, equals(items.length), reason: tag);

        var summedSubtotal = 0;
        var summedBase = 0;

        for (final item in items) {
          final resolved = cartResult.linesById[item.lineId]!;
          summedSubtotal += resolved.lineTotalPaise;
          summedBase += resolved.baseRetailLineTotalPaise;

          expect(
            resolved.baseRetailLineTotalPaise - resolved.lineTotalPaise,
            equals(resolved.savingsPaise),
            reason: '$tag line=${item.lineId}',
          );

          if (item.isLockedSnapshot) {
            expect(resolved.isLockedSnapshot, isTrue, reason: tag);
            expect(
              resolved.lineTotalPaise,
              equals(item.lockedTotalPaise!),
              reason: '$tag locked line mutated',
            );
            expect(resolved.appliedRule, isNull, reason: tag);
          } else {
            expect(resolved.isLockedSnapshot, isFalse, reason: tag);
            expect(
              resolved.lineTotalPaise,
              equals(
                lineTotalPaise(
                  resolved.effectiveUnitPricePaise,
                  item.qty,
                  item.unit,
                ),
              ),
              reason: '$tag line rate mismatch',
            );

            final hint = resolved.nextSlabHint;
            if (hint != null) {
              expect(
                hint.additionalQtyNeeded,
                greaterThan(0),
                reason: '$tag hint must need positive extra qty',
              );
              expect(
                hint.targetUnitPricePaise,
                lessThan(resolved.effectiveUnitPricePaise),
                reason: '$tag hint must reduce unit rate',
              );
              expect(
                hint.projectedUnitSavingsPaise,
                equals(
                  resolved.effectiveUnitPricePaise - hint.targetUnitPricePaise,
                ),
                reason: tag,
              );
            }
          }
        }

        expect(cartResult.subtotalPaise, equals(summedSubtotal), reason: tag);
        expect(cartResult.baseRetailSubtotalPaise, equals(summedBase), reason: tag);
        expect(
          cartResult.subtotalPaise + cartResult.totalSavingsPaise,
          equals(cartResult.baseRetailSubtotalPaise),
          reason: '$tag paise leakage in tier savings conservation',
        );

        // Standalone single-line resolve agrees with un-aggregated single-item resolveCart.
        final first = items.first;
        final single = TierResolver.resolve(
          input: TierResolutionInput(
            productId: first.productId,
            unit: first.unit,
            baseRetailPricePaise: first.baseRetailPricePaise,
            qty: first.qty,
            priceListId: activePriceListId,
            isLockedSnapshot: first.isLockedSnapshot,
            lockedTotalPaise: first.lockedTotalPaise,
          ),
          rules: rulesByProduct[first.productId] ?? const <PriceSlabRule>[],
          at: evaluationTime,
          defaultRetailPriceListId: 1,
        );
        expect(single.savingsPaise, equals(single.baseRetailLineTotalPaise - single.lineTotalPaise));
      }
    });
  });

  group('Phase 121 Property Suite — SchemeEngine Bounds & Permutation (1,000 trials)', () {
    test('SchemeEngine.evaluate enforces bounded non-double-counted discounts and permutation invariance across 1,000 trials', () {
      const seed = 12103;
      final rng = _PropertyRng(seed);

      for (var trial = 0; trial < 1000; trial++) {
        final catalog = _generateCatalog(rng, minCount: 2, maxCount: 5);
        final schemes = _generateSchemes(rng, catalog, evaluationTime);
        final excludeLocked = rng.chance(85);
        final lineCount = rng.range(1, 7);
        final tag = 'seed=$seed trial=$trial excludeLocked=$excludeLocked';

        final items = <SchemeCartItem>[];
        var lockedSum = 0;
        var expectedRawSubtotal = 0;

        for (var i = 0; i < lineCount; i++) {
          final sku = rng.pick(catalog);
          final qty = rng.nextQtyForUnit(sku.unit);
          final isLocked = rng.chance(25);
          final computed = lineTotalPaise(sku.retailPricePaise, qty, sku.unit);
          final lockedTotal = isLocked ? rng.range(100, computed + 500) : null;
          final lineTotal = isLocked ? lockedTotal! : computed;

          expectedRawSubtotal += lineTotal;
          if (isLocked) lockedSum += lineTotal;

          items.add(
            SchemeCartItem(
              lineId: 'sc_${trial}_$i',
              productId: sku.productId,
              nameSnapshot: sku.name,
              unit: sku.unit,
              unitPricePaise: sku.retailPricePaise,
              qty: qty,
              isLockedSnapshot: isLocked,
              lockedTotalPaise: lockedTotal,
            ),
          );
        }

        final eval = SchemeEngine.evaluate(
          items: items,
          schemes: schemes,
          at: evaluationTime,
          excludeLockedSnapshots: excludeLocked,
        );

        expect(eval.rawSubtotalPaise, equals(expectedRawSubtotal), reason: tag);
        expect(
          eval.eligibleSubtotalPaise,
          lessThanOrEqualTo(eval.rawSubtotalPaise),
          reason: tag,
        );
        expect(
          eval.totalDiscountPaise,
          inInclusiveRange(0, eval.eligibleSubtotalPaise),
          reason: tag,
        );
        expect(
          eval.postSchemeTotalPaise,
          equals(eval.rawSubtotalPaise - eval.totalDiscountPaise),
          reason: tag,
        );
        expect(eval.postSchemeTotalPaise, greaterThanOrEqualTo(0), reason: tag);

        var appliedSum = 0;
        for (final app in eval.appliedSchemes) {
          expect(app.discountPaise, greaterThan(0), reason: tag);
          expect(app.applicationsCount, greaterThanOrEqualTo(1), reason: tag);
          appliedSum += app.discountPaise;
        }
        expect(appliedSum, equals(eval.totalDiscountPaise), reason: tag);

        if (excludeLocked) {
          expect(
            eval.eligibleSubtotalPaise,
            equals(expectedRawSubtotal - lockedSum),
            reason: tag,
          );
          expect(
            eval.postSchemeTotalPaise,
            greaterThanOrEqualTo(lockedSum),
            reason: '$tag locked snapshot eroded by promo discount',
          );
        }

        // Line permutation invariance for identical product pools.
        if (items.length > 1) {
          final shuffled = List<SchemeCartItem>.from(items)
            ..shuffle(math.Random(seed + trial));
          final permutedEval = SchemeEngine.evaluate(
            items: shuffled,
            schemes: schemes,
            at: evaluationTime,
            excludeLockedSnapshots: excludeLocked,
          );
          expect(
            permutedEval.rawSubtotalPaise,
            equals(eval.rawSubtotalPaise),
            reason: '$tag shuffled rawSubtotal mismatch',
          );
          expect(
            permutedEval.totalDiscountPaise,
            equals(eval.totalDiscountPaise),
            reason: '$tag shuffled discount mismatch',
          );
          expect(
            permutedEval.postSchemeTotalPaise,
            equals(eval.postSchemeTotalPaise),
            reason: '$tag shuffled net mismatch',
          );
        }
      }
    });
  });

  group('Phase 121 Property Suite — Full Checkout Pipeline, Round-Off & Split Tender (1,000 trials)', () {
    test('Tier + Scheme + Misc + RoundOff + SplitTender conserves every paisa and rejects invalid boundaries across 1,000 trials', () {
      const seed = 12104;
      final rng = _PropertyRng(seed);
      final ledgerEntries = <RoundOffLedgerEntry>[];
      var expectedActiveBills = 0;
      var expectedNetRoundOff = 0;
      var expectedMiscTotal = 0;

      for (var trial = 0; trial < 1000; trial++) {
        final catalog = _generateCatalog(rng, minCount: 2, maxCount: 5);
        final rulesByProduct = _generateTierRules(rng, catalog, evaluationTime);
        final schemes = _generateSchemes(rng, catalog, evaluationTime);
        final activePriceListId = rng.pick<int?>(const <int?>[null, 1, 2, 3]);
        final lineCount = rng.range(1, 6);
        final tag = 'seed=$seed trial=$trial';

        final tierItems = <CartTierItemInput>[];
        for (var i = 0; i < lineCount; i++) {
          final sku = rng.pick(catalog);
          final qty = rng.nextQtyForUnit(sku.unit);
          tierItems.add(
            CartTierItemInput(
              lineId: 'ck_${trial}_$i',
              productId: sku.productId,
              unit: sku.unit,
              baseRetailPricePaise: sku.retailPricePaise,
              qty: qty,
            ),
          );
        }

        final tierResult = TierResolver.resolveCart(
          items: tierItems,
          rulesByProductId: rulesByProduct,
          at: evaluationTime,
          activePriceListId: activePriceListId,
          defaultRetailPriceListId: 1,
        );

        final cartLines = <CartLine>[];
        final schemeLines = <SchemeCartItem>[];
        for (final ti in tierItems) {
          final resolved = tierResult.linesById[ti.lineId]!;
          cartLines.add(
            CartLine(
              productId: ti.productId,
              nameSnapshot: 'Item-${ti.productId}',
              unit: ti.unit,
              unitPricePaise: resolved.effectiveUnitPricePaise,
              qty: ti.qty,
            ),
          );
          schemeLines.add(
            SchemeCartItem(
              lineId: ti.lineId,
              productId: ti.productId,
              nameSnapshot: 'Item-${ti.productId}',
              unit: ti.unit,
              unitPricePaise: resolved.effectiveUnitPricePaise,
              qty: ti.qty,
            ),
          );
        }

        final schemeResult = SchemeEngine.evaluate(
          items: schemeLines,
          schemes: schemes,
          at: evaluationTime,
        );

        final subtotal = schemeResult.rawSubtotalPaise;
        final extraManual = rng.chance(30)
            ? rng.range(
                0,
                math.max(0, subtotal - schemeResult.totalDiscountPaise),
              )
            : 0;
        final totalDiscount = schemeResult.totalDiscountPaise + extraManual;
        final miscPreset =
            rng.pick(RoundOffCalculator.defaultCarryBagPresets);
        final miscPaise = rng.chance(25)
            ? rng.range(0, 2500)
            : miscPreset.chargePaise;
        final mode = rng.pick<RoundOffMode>(RoundOffMode.values);

        final quote = RoundOffCalculator.compute(
          subtotalPaise: subtotal,
          discountPaise: totalDiscount,
          miscChargesPaise: miscPaise,
          miscChargeLabel: miscPaise > 0 ? miscPreset.label : null,
          mode: mode,
        );

        expect(quote.isBalanced, isTrue, reason: tag);
        expect(quote.roundOffPaise, inInclusiveRange(-99, 99), reason: tag);
        expect(quote.totalPaise, greaterThanOrEqualTo(0), reason: tag);

        if (mode != RoundOffMode.none && quote.netBeforeRoundOffPaise > 0) {
          expect(quote.totalPaise % 100, equals(0), reason: tag);
        } else if (mode == RoundOffMode.none) {
          expect(quote.roundOffPaise, equals(0), reason: tag);
        }

        final billTotals = computeBillTotals(
          cartLines,
          totalDiscount,
          miscChargesPaise: miscPaise,
          roundOffPaise: quote.roundOffPaise,
        );
        expect(billTotals.subtotalPaise, equals(subtotal), reason: tag);
        expect(billTotals.totalPaise, equals(quote.totalPaise), reason: tag);
        expect(
          billTotals.subtotalPaise -
              billTotals.discountPaise +
              billTotals.miscChargesPaise +
              billTotals.roundOffPaise,
          equals(billTotals.totalPaise),
          reason: tag,
        );

        // Over-discount boundary (+1 paisa) rejected strictly.
        expect(
          () => computeBillTotals(
            cartLines,
            subtotal + 1,
            miscChargesPaise: miscPaise,
          ),
          throwsA(isA<ValidationFailure>()),
          reason: '$tag over-discount should throw',
        );

        // Split tender conservation across Cash / UPI / Khata.
        final parts = rng.partitionNonNegative(billTotals.totalPaise, 3);
        final customerId = parts[2] > 0 ? rng.range(1, 50) : null;
        final validatedSplit = validateSplitTender(
          totalPaise: billTotals.totalPaise,
          cashPaise: parts[0],
          upiPaise: parts[1],
          khataPaise: parts[2],
          customerId: customerId,
        );
        expect(
          validatedSplit.cashPaise +
              validatedSplit.upiPaise +
              validatedSplit.khataPaise,
          equals(billTotals.totalPaise),
          reason: tag,
        );

        // Off-by-1 tender rejected strictly.
        expect(
          () => validateSplitTender(
            totalPaise: billTotals.totalPaise,
            cashPaise: parts[0] + 1,
            upiPaise: parts[1],
            khataPaise: parts[2],
            customerId: customerId,
          ),
          throwsA(isA<ValidationFailure>()),
          reason: '$tag +1 tender mismatch should throw',
        );

        // Khata > 0 without customerId rejected strictly.
        if (parts[2] > 0) {
          expect(
            () => validateSplitTender(
              totalPaise: billTotals.totalPaise,
              cashPaise: parts[0],
              upiPaise: parts[1],
              khataPaise: parts[2],
              customerId: null,
            ),
            throwsA(isA<ValidationFailure>()),
            reason: '$tag unattached khata should throw',
          );
        }

        final isCancelled = rng.chance(12);
        ledgerEntries.add(
          RoundOffLedgerEntry(
            billId: trial + 1,
            subtotalPaise: billTotals.subtotalPaise,
            discountPaise: billTotals.discountPaise,
            miscChargesPaise: billTotals.miscChargesPaise,
            roundOffPaise: billTotals.roundOffPaise,
            totalPaise: billTotals.totalPaise,
            isCancelled: isCancelled,
          ),
        );
        if (!isCancelled) {
          expectedActiveBills += 1;
          expectedNetRoundOff += billTotals.roundOffPaise;
          expectedMiscTotal += billTotals.miscChargesPaise;
        }
      }

      final ledgerSummary = RoundOffCalculator.summarizeLedger(ledgerEntries);
      expect(ledgerSummary.finalizedBillCount, equals(expectedActiveBills));
      expect(ledgerSummary.totalRoundOffPaise, equals(expectedNetRoundOff));
      expect(
        ledgerSummary.positiveRoundOffPaise -
            ledgerSummary.negativeRoundOffPaise,
        equals(ledgerSummary.totalRoundOffPaise),
      );
      expect(ledgerSummary.totalMiscChargesPaise, equals(expectedMiscTotal));
    });
  });

  group('Phase 121 Property Suite — Multi-Step Partial Sales Returns (1,200 trials)', () {
    test('sequential partial returns on arbitrary discounted bills achieve exact 0-paise cumulative drift across 1,200 trials', () {
      const seed = 12105;
      final rng = _PropertyRng(seed);

      for (var trial = 0; trial < 1200; trial++) {
        final itemCount = rng.range(1, 6);
        final tag = 'seed=$seed trial=$trial items=$itemCount';

        final states = <ReturnableBillItemState>[];
        var subtotalPaise = 0;

        for (var i = 0; i < itemCount; i++) {
          final unit = rng.nextUnit();
          final unitPricePaise = rng.range(500, 35000);
          final originalQty = unit == ProductUnit.piece
              ? rng.range(1, 25)
              : rng.range(500, 20000);
          final lineTotal = lineTotalPaise(unitPricePaise, originalQty, unit);
          subtotalPaise += lineTotal;

          states.add(
            ReturnableBillItemState(
              billItemId: i + 1,
              productId: i + 100,
              nameSnapshot: 'ReturnItem-${i + 1}',
              originalQty: originalQty,
              unitPricePaise: unitPricePaise,
              originalLineTotalPaise: lineTotal,
            ),
          );
        }

        // Test 0-discount bills ~35% of trials, pro-rata discounted bills ~65% of trials
        // (including prime/odd discounts that force remainder distribution).
        final int billTotalPaise;
        if (rng.chance(35)) {
          billTotalPaise = subtotalPaise;
        } else {
          final minAllowed = math.max(itemCount, (subtotalPaise * 35) ~/ 100);
          billTotalPaise = rng.range(
            math.min(minAllowed, subtotalPaise),
            subtotalPaise,
          );
        }

        // Partition each line's originalQty into randomized sequential partial slices.
        final itemSlices = <int, List<int>>{
          for (final s in states)
            s.billItemId: rng.partitionPositive(s.originalQty, maxSteps: 4),
        };
        final sliceCursor = <int, int>{
          for (final s in states) s.billItemId: 0,
        };
        final currentStates = <int, ReturnableBillItemState>{
          for (final s in states) s.billItemId: s,
        };

        var cumulativeRefunded = 0;
        while (true) {
          final remainingItems = currentStates.values
              .where((ReturnableBillItemState s) => s.remainingQty > 0)
              .toList(growable: false);
          if (remainingItems.isEmpty) break;

          // Pick a random non-empty subset of remaining items for this return event.
          final requests = <ReturnLineRequest>[];
          for (final item in remainingItems) {
            final idx = sliceCursor[item.billItemId]!;
            final slices = itemSlices[item.billItemId]!;
            if (idx < slices.length && (requests.isEmpty || rng.chance(55))) {
              requests.add(
                ReturnLineRequest(
                  billItemId: item.billItemId,
                  qtyReturned: slices[idx],
                ),
              );
            }
          }
          if (requests.isEmpty) {
            final first = remainingItems.first;
            final idx = sliceCursor[first.billItemId]!;
            requests.add(
              ReturnLineRequest(
                billItemId: first.billItemId,
                qtyReturned: itemSlices[first.billItemId]![idx],
              ),
            );
          }

          final SalesReturnQuote quote;
          try {
            quote = ReturnsCalculator.computeQuote(
              items: currentStates.values.toList(growable: false),
              requests: requests,
              billSubtotalPaise: subtotalPaise,
              billTotalPaise: billTotalPaise,
            );
          } on ValidationFailure catch (_) {
            // If an extreme 1g slice on a heavily discounted line rounds to 0 paise,
            // coalesce remaining slices across all items into one closing return.
            final finalRequests = <ReturnLineRequest>[
              for (final item in remainingItems)
                ReturnLineRequest(
                  billItemId: item.billItemId,
                  qtyReturned: item.remainingQty,
                ),
            ];
            final closingQuote = ReturnsCalculator.computeQuote(
              items: currentStates.values.toList(growable: false),
              requests: finalRequests,
              billSubtotalPaise: subtotalPaise,
              billTotalPaise: billTotalPaise,
            );
            for (final line in closingQuote.lines) {
              expect(line.remainingQtyAfterReturn, equals(0), reason: tag);
              final prev = currentStates[line.billItemId]!;
              currentStates[line.billItemId] = ReturnableBillItemState(
                billItemId: prev.billItemId,
                productId: prev.productId,
                nameSnapshot: prev.nameSnapshot,
                originalQty: prev.originalQty,
                unitPricePaise: prev.unitPricePaise,
                originalLineTotalPaise: prev.originalLineTotalPaise,
                priorReturnedQty: prev.priorReturnedQty + line.qtyReturned,
                priorRefundPaise: prev.priorRefundPaise + line.refundPaise,
              );
            }
            cumulativeRefunded += closingQuote.totalRefundPaise;
            break;
          }

          var stepSum = 0;
          for (final line in quote.lines) {
            expect(line.refundPaise, greaterThanOrEqualTo(0), reason: tag);
            stepSum += line.refundPaise;
            final prev = currentStates[line.billItemId]!;
            expect(
              line.remainingQtyAfterReturn,
              equals(prev.remainingQty - line.qtyReturned),
              reason: tag,
            );
            sliceCursor[line.billItemId] = sliceCursor[line.billItemId]! + 1;
            currentStates[line.billItemId] = ReturnableBillItemState(
              billItemId: prev.billItemId,
              productId: prev.productId,
              nameSnapshot: prev.nameSnapshot,
              originalQty: prev.originalQty,
              unitPricePaise: prev.unitPricePaise,
              originalLineTotalPaise: prev.originalLineTotalPaise,
              priorReturnedQty: prev.priorReturnedQty + line.qtyReturned,
              priorRefundPaise: prev.priorRefundPaise + line.refundPaise,
            );
          }

          expect(stepSum, equals(quote.totalRefundPaise), reason: tag);
          expect(quote.totalRefundPaise, greaterThan(0), reason: tag);
          cumulativeRefunded += quote.totalRefundPaise;

          // Validate refund tender split conservation & error guards.
          final split = rng.partitionNonNegative(quote.totalRefundPaise, 3);
          final customerId = split[2] > 0 ? rng.range(1, 20) : null;
          ReturnsCalculator.validateRefundSplit(
            totalRefundPaise: quote.totalRefundPaise,
            cashRefundPaise: split[0],
            upiRefundPaise: split[1],
            khataCreditPaise: split[2],
            customerId: customerId,
          );
          expect(
            () => ReturnsCalculator.validateRefundSplit(
              totalRefundPaise: quote.totalRefundPaise,
              cashRefundPaise: split[0] + 1,
              upiRefundPaise: split[1],
              khataCreditPaise: split[2],
              customerId: customerId,
            ),
            throwsA(isA<ValidationFailure>()),
            reason: '$tag refund split +1 should throw',
          );
        }

        // Core zero-leakage theorem: returning all items equals exact billTotalPaise.
        final expectedTotalCeiling = math.min(billTotalPaise, subtotalPaise);
        expect(
          cumulativeRefunded,
          equals(expectedTotalCeiling),
          reason: '$tag cumulative return drift detected',
        );

        // Over-return after full return is strictly rejected.
        expect(
          () => ReturnsCalculator.computeQuote(
            items: currentStates.values.toList(growable: false),
            requests: <ReturnLineRequest>[
              ReturnLineRequest(
                billItemId: states.first.billItemId,
                qtyReturned: 1,
              ),
            ],
            billSubtotalPaise: subtotalPaise,
            billTotalPaise: billTotalPaise,
          ),
          throwsA(isA<ValidationFailure>()),
          reason: '$tag over-return after closure should throw',
        );
      }
    });
  });

  group('Phase 121 Property Suite — GST Tax & Margin Guard Invariants (600 trials)', () {
    test('GstCalculator & MarginGuard satisfy tax conservation and integer sign boundaries across 600 trials', () {
      const seed = 12106;
      final rng = _PropertyRng(seed);

      for (var trial = 0; trial < 600; trial++) {
        final catalog = _generateCatalog(rng, minCount: 2, maxCount: 6);
        final supplyType = rng.pick<GstSupplyType>(GstSupplyType.values);
        final taxInclusive = rng.chance(60);
        final gstEnabled = rng.chance(85);
        final tag = 'seed=$seed trial=$trial gst=$gstEnabled inclusive=$taxInclusive';

        final rulesMap = <int, ProductTaxRule>{
          for (final sku in catalog)
            sku.productId: ProductTaxRule(hsn: sku.hsn, slab: sku.gstSlab),
        };
        final config = GstConfig(
          enabled: gstEnabled,
          supplyType: supplyType,
          taxInclusive: taxInclusive,
          productRules: rulesMap,
        );

        final lineInputs = <GstOutwardLineInput>[];
        var expectedLineTaxable = 0;
        var expectedLineCgst = 0;
        var expectedLineSgst = 0;
        var expectedLineIgst = 0;

        for (final sku in catalog) {
          final qty = rng.nextQtyForUnit(sku.unit);
          final amount = lineTotalPaise(sku.retailPricePaise, qty, sku.unit);
          lineInputs.add(
            GstOutwardLineInput(
              productId: sku.productId,
              amountPaise: amount,
            ),
          );

          final breakdown = GstCalculator.computeLine(
            amountPaise: amount,
            slab: sku.gstSlab,
            supplyType: supplyType,
            taxInclusive: taxInclusive,
            gstEnabled: gstEnabled,
            hsn: sku.hsn,
          );

          expect(breakdown.taxablePaise, greaterThanOrEqualTo(0), reason: tag);
          expect(breakdown.cgstPaise, greaterThanOrEqualTo(0), reason: tag);
          expect(breakdown.sgstPaise, greaterThanOrEqualTo(0), reason: tag);
          expect(breakdown.igstPaise, greaterThanOrEqualTo(0), reason: tag);

          if (!gstEnabled || sku.gstSlab == GstSlab.zero || amount == 0) {
            expect(breakdown.totalTaxPaise, equals(0), reason: tag);
            expect(breakdown.taxablePaise, equals(amount), reason: tag);
          } else {
            if (taxInclusive) {
              expect(
                breakdown.grandTotalPaise,
                equals(amount),
                reason: '$tag taxInclusive sum must equal line amount',
              );
            } else {
              expect(breakdown.taxablePaise, equals(amount), reason: tag);
            }

            if (supplyType == GstSupplyType.intraState) {
              expect(breakdown.igstPaise, equals(0), reason: tag);
              expect(
                (breakdown.cgstPaise - breakdown.sgstPaise).abs(),
                lessThanOrEqualTo(1),
                reason: tag,
              );
            } else {
              expect(breakdown.cgstPaise, equals(0), reason: tag);
              expect(breakdown.sgstPaise, equals(0), reason: tag);
            }
          }

          expectedLineTaxable += breakdown.taxablePaise;
          expectedLineCgst += breakdown.cgstPaise;
          expectedLineSgst += breakdown.sgstPaise;
          expectedLineIgst += breakdown.igstPaise;

          // MarginGuard integer invariants for the SKU.
          final marginEval = MarginGuard.evaluate(
            sellingPaise: sku.retailPricePaise,
            costPaise: sku.costPaise,
          );
          if (sku.costPaise == null) {
            expect(marginEval.status, equals(MarginStatus.unknownCost));
            expect(marginEval.lossPerUnitPaise, equals(0));
          } else {
            expect(
              marginEval.profitPerUnitPaise,
              equals(sku.retailPricePaise - sku.costPaise!),
              reason: tag,
            );
            expect(
              marginEval.isBelowCost,
              equals(sku.retailPricePaise < sku.costPaise!),
              reason: tag,
            );
            expect(
              marginEval.isZeroMargin,
              equals(sku.retailPricePaise == sku.costPaise!),
              reason: tag,
            );
            expect(
              marginEval.lossPerUnitPaise,
              equals(
                sku.costPaise! > sku.retailPricePaise
                    ? sku.costPaise! - sku.retailPricePaise
                    : 0,
              ),
              reason: tag,
            );
          }
        }

        final hsnRows = GstCalculator.aggregateByHsn(lineInputs, config);
        if (!gstEnabled) {
          expect(hsnRows, isEmpty, reason: tag);
        } else {
          final hsnTaxable = hsnRows.fold<int>(0, (s, r) => s + r.taxablePaise);
          final hsnCgst = hsnRows.fold<int>(0, (s, r) => s + r.cgstPaise);
          final hsnSgst = hsnRows.fold<int>(0, (s, r) => s + r.sgstPaise);
          final hsnIgst = hsnRows.fold<int>(0, (s, r) => s + r.igstPaise);

          expect(hsnTaxable, equals(expectedLineTaxable), reason: tag);
          expect(hsnCgst, equals(expectedLineCgst), reason: tag);
          expect(hsnSgst, equals(expectedLineSgst), reason: tag);
          expect(hsnIgst, equals(expectedLineIgst), reason: tag);
        }
      }
    });
  });
}
