// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 10, 0);

  const retailListId = 1;
  const wholesaleListId = 2;
  const hotelListId = 3;

  final sugarRules = <PriceSlabRule>[
    // Retail slabs: base 4400 paise/kg, >= 5 kg @ 4200 paise/kg
    const PriceSlabRule(
      id: 1,
      priceListId: retailListId,
      productId: 10,
      minQty: 5000,
      unitPricePaise: 4200,
      priceListName: 'Retail',
    ),
    // Wholesale slabs: >= 1 kg @ 4100, >= 5 kg @ 4000, >= 25 kg @ 3850
    const PriceSlabRule(
      id: 2,
      priceListId: wholesaleListId,
      productId: 10,
      minQty: 1000,
      unitPricePaise: 4100,
      tierType: PriceTierType.wholesale,
      priceListName: 'Wholesale',
    ),
    const PriceSlabRule(
      id: 3,
      priceListId: wholesaleListId,
      productId: 10,
      minQty: 5000,
      unitPricePaise: 4000,
      tierType: PriceTierType.wholesale,
      priceListName: 'Wholesale',
    ),
    const PriceSlabRule(
      id: 4,
      priceListId: wholesaleListId,
      productId: 10,
      minQty: 25000,
      unitPricePaise: 3850,
      tierType: PriceTierType.wholesale,
      priceListName: 'Wholesale',
    ),
    // Custom Hotel Bulk list: flat 3925 for >= 10 kg
    const PriceSlabRule(
      id: 5,
      priceListId: hotelListId,
      productId: 10,
      minQty: 10000,
      unitPricePaise: 3925,
      tierType: PriceTierType.custom,
      priceListName: 'Hotel Bulk',
    ),
  ];

  group('PriceTierType enum parsing', () {
    test('parses retail, wholesale, custom case-insensitively with retail fallback', () {
      expect(PriceTierType.fromDbValue('retail'), PriceTierType.retail);
      expect(PriceTierType.fromDbValue(' WHOLESALE '), PriceTierType.wholesale);
      expect(PriceTierType.fromDbValue('custom'), PriceTierType.custom);
      expect(PriceTierType.fromDbValue('unknown'), PriceTierType.retail);
    });
  });

  group('TierResolver exact slab boundary transitions', () {
    test('kg unit falls back below slab minQty and switches cleanly at exact 5000 g & 25000 g boundaries', () {
      // 4999 g on Wholesale matches >= 1000 g slab (4100/kg), NOT 5000 g slab
      final belowFiveKg = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 4999,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(belowFiveKg.effectiveUnitPricePaise, 4100);
      expect(belowFiveKg.appliedRule?.id, 2);
      // (4100 * 4999 + 500) ~/ 1000 = 20496400 ~/ 1000 = 20496
      expect(belowFiveKg.lineTotalPaise, 20496);
      expect(belowFiveKg.hasTierDiscount, isTrue);

      // Exact 5000 g switches to 4000 paise/kg -> 20000 paise
      final exactFiveKg = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 5000,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(exactFiveKg.effectiveUnitPricePaise, 4000);
      expect(exactFiveKg.appliedRule?.id, 3);
      expect(exactFiveKg.lineTotalPaise, 20000);
      expect(exactFiveKg.baseRetailLineTotalPaise, 22000);
      expect(exactFiveKg.savingsPaise, 2000);

      // 24999 g remains at 5 kg slab (4000)
      final justUnderBulk = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 24999,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(justUnderBulk.effectiveUnitPricePaise, 4000);

      // Exact 25000 g enters 3850 paise/kg -> 96250 paise
      final exactBulk = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 25000,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(exactBulk.effectiveUnitPricePaise, 3850);
      expect(exactBulk.lineTotalPaise, 96250);
      expect(exactBulk.nextSlabHint, isNull);
    });

    test('retail below 5 kg and wholesale below 1 kg fall back strictly to baseRetailPricePaise', () {
      final retail500g = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 500,
          priceListId: retailListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(retail500g.effectiveUnitPricePaise, 4400);
      expect(retail500g.appliedRule, isNull);
      expect(retail500g.lineTotalPaise, 2200);
      expect(retail500g.savingsPaise, 0);

      final wholesale750g = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 750,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(wholesale750g.effectiveUnitPricePaise, 4400);
      expect(wholesale750g.lineTotalPaise, 3300);
      expect(wholesale750g.nextSlabHint?.additionalQtyNeeded, 250);

      // Default counter mode (priceListId: null) ignores wholesale/custom rules
      final default2Kg = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 2000,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(default2Kg.effectiveUnitPricePaise, 4400);
      expect(default2Kg.appliedRule, isNull);
    });

    test('piece and litre slabs preserve exact integer half-up arithmetic', () {
      final rules = <PriceSlabRule>[
        const PriceSlabRule(
          priceListId: wholesaleListId,
          productId: 20,
          minQty: 12,
          unitPricePaise: 925, // ₹9.25/pc on dozen
        ),
        const PriceSlabRule(
          priceListId: wholesaleListId,
          productId: 30,
          minQty: 5000, // >= 5 L
          unitPricePaise: 14733, // ₹147.33/L
        ),
      ];

      // 11 pieces = base ₹10.00 -> 11000 paise
      final elevenPieces = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 20,
          unit: ProductUnit.piece,
          baseRetailPricePaise: 1000,
          qty: 11,
          priceListId: wholesaleListId,
        ),
        rules: rules,
        at: now,
      );
      expect(elevenPieces.effectiveUnitPricePaise, 1000);
      expect(elevenPieces.lineTotalPaise, 11000);

      // 12 pieces = dozen slab -> 11100 paise
      final twelvePieces = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 20,
          unit: ProductUnit.piece,
          baseRetailPricePaise: 1000,
          qty: 12,
          priceListId: wholesaleListId,
        ),
        rules: rules,
        at: now,
      );
      expect(twelvePieces.effectiveUnitPricePaise, 925);
      expect(twelvePieces.lineTotalPaise, 11100);

      // 5250 ml @ 14733 paise/L -> (14733 * 5250 + 500) ~/ 1000 = 77348250 + 500 = 77348750 ~/ 1000 = 77348
      final oilBulk = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 30,
          unit: ProductUnit.litre,
          baseRetailPricePaise: 16000,
          qty: 5250,
          priceListId: wholesaleListId,
        ),
        rules: rules,
        at: now,
      );
      expect(oilBulk.effectiveUnitPricePaise, 14733);
      expect(oilBulk.lineTotalPaise, 77348);
    });
  });

  group('TierResolver validity windows, priorities & locked snapshots', () {
    test('respects inclusive validFrom / validTo boundaries and excludes inactive rules', () {
      final start = DateTime.utc(2026, 12, 27, 0, 0);
      final end = DateTime.utc(2026, 12, 28, 0, 0);
      final rules = <PriceSlabRule>[
        PriceSlabRule(
          id: 1,
          priceListId: retailListId,
          productId: 99,
          minQty: 1,
          unitPricePaise: 3500,
          validFrom: start,
          validTo: end,
        ),
        const PriceSlabRule(
          id: 2,
          priceListId: retailListId,
          productId: 99,
          minQty: 1,
          unitPricePaise: 3000,
          active: false,
        ),
      ];

      expect(
        TierResolver.resolve(
          input: const TierResolutionInput(
            productId: 99,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4000,
            qty: 1000,
            priceListId: retailListId,
          ),
          rules: rules,
          at: start.subtract(const Duration(seconds: 1)),
        ).effectiveUnitPricePaise,
        4000,
      );

      expect(
        TierResolver.resolve(
          input: const TierResolutionInput(
            productId: 99,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4000,
            qty: 1000,
            priceListId: retailListId,
          ),
          rules: rules,
          at: start,
        ).effectiveUnitPricePaise,
        3500,
      );

      expect(
        TierResolver.resolve(
          input: const TierResolutionInput(
            productId: 99,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4000,
            qty: 1000,
            priceListId: retailListId,
          ),
          rules: rules,
          at: end,
        ).effectiveUnitPricePaise,
        3500,
      );

      expect(
        TierResolver.resolve(
          input: const TierResolutionInput(
            productId: 99,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4000,
            qty: 1000,
            priceListId: retailListId,
          ),
          rules: rules,
          at: end.add(const Duration(milliseconds: 1)),
        ).effectiveUnitPricePaise,
        4000,
      );
    });

    test('breaks equal-minQty ties by higher priority then lower unitPricePaise', () {
      final rules = <PriceSlabRule>[
        const PriceSlabRule(
          id: 1,
          priceListId: wholesaleListId,
          productId: 5,
          minQty: 5,
          unitPricePaise: 900,
          priority: 1,
        ),
        const PriceSlabRule(
          id: 2,
          priceListId: wholesaleListId,
          productId: 5,
          minQty: 5,
          unitPricePaise: 850,
          priority: 1,
        ),
        const PriceSlabRule(
          id: 3,
          priceListId: wholesaleListId,
          productId: 5,
          minQty: 5,
          unitPricePaise: 880,
          priority: 5,
        ),
      ];

      final resolved = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 5,
          unit: ProductUnit.piece,
          baseRetailPricePaise: 1000,
          qty: 5,
          priceListId: wholesaleListId,
        ),
        rules: rules,
        at: now,
      );
      expect(resolved.appliedRule?.id, 3);
      expect(resolved.effectiveUnitPricePaise, 880);
    });

    test('SL weighed packs and rupee-budget locked snapshots bypass tier repricing', () {
      final slPack = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 5000,
          priceListId: wholesaleListId,
          isLockedSnapshot: true,
          lockedTotalPaise: 22000,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(slPack.isLockedSnapshot, isTrue);
      expect(slPack.lineTotalPaise, 22000);
      expect(slPack.appliedRule, isNull);
      expect(slPack.hasTierDiscount, isFalse);

      final budgetOrder = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 5000,
          priceListId: wholesaleListId,
          isLockedSnapshot: true,
          lockedTotalPaise: 2000,
        ),
        rules: sugarRules,
        at: now,
      );
      expect(budgetOrder.lineTotalPaise, 2000);
    });
  });

  group('TierResolver cart aggregation, upsell hints & validation guards', () {
    test('resolveCart pools editable quantities for the same product while keeping locked SL separate', () {
      final resolution = TierResolver.resolveCart(
        items: const <CartTierItemInput>[
          CartTierItemInput(
            lineId: 'l1',
            productId: 10,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4400,
            qty: 2500,
          ),
          CartTierItemInput(
            lineId: 'l2',
            productId: 10,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4400,
            qty: 2500,
          ),
          CartTierItemInput(
            lineId: 'l_sl',
            productId: 10,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4400,
            qty: 1000,
            isLockedSnapshot: true,
            lockedTotalPaise: 4400,
          ),
        ],
        rulesByProductId: <int, List<PriceSlabRule>>{10: sugarRules},
        at: now,
        activePriceListId: wholesaleListId,
      );

      // Pooled editable = 5000 g -> unlocks 4000 paise/kg rate on l1 & l2
      expect(resolution.linesById['l1']!.effectiveUnitPricePaise, 4000);
      expect(resolution.linesById['l1']!.lineTotalPaise, 10000);
      expect(resolution.linesById['l2']!.lineTotalPaise, 10000);
      // Locked SL retains 4400 paise exact label price
      expect(resolution.linesById['l_sl']!.lineTotalPaise, 4400);
      expect(resolution.subtotalPaise, 24400);
      expect(resolution.baseRetailSubtotalPaise, 26400);
      expect(resolution.totalSavingsPaise, 2000);
    });

    test('resolveCart with aggregateProductQuantities=false prices split lines independently', () {
      final resolution = TierResolver.resolveCart(
        items: const <CartTierItemInput>[
          CartTierItemInput(
            lineId: 'l1',
            productId: 10,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4400,
            qty: 2500,
          ),
          CartTierItemInput(
            lineId: 'l2',
            productId: 10,
            unit: ProductUnit.kg,
            baseRetailPricePaise: 4400,
            qty: 2500,
          ),
        ],
        rulesByProductId: <int, List<PriceSlabRule>>{10: sugarRules},
        at: now,
        activePriceListId: retailListId,
        aggregateProductQuantities: false,
      );

      expect(resolution.linesById['l1']!.effectiveUnitPricePaise, 4400);
      expect(resolution.subtotalPaise, 22000);
      expect(resolution.totalSavingsPaise, 0);
    });

    test('NextSlabHint formats upsell prompt accurately', () {
      final resolved = TierResolver.resolve(
        input: const TierResolutionInput(
          productId: 10,
          unit: ProductUnit.kg,
          baseRetailPricePaise: 4400,
          qty: 4500,
          priceListId: wholesaleListId,
        ),
        rules: sugarRules,
        at: now,
      );

      expect(resolved.nextSlabHint, isNotNull);
      expect(resolved.nextSlabHint!.additionalQtyNeeded, 500);
      expect(resolved.nextSlabHint!.targetUnitPricePaise, 4000);
      expect(
        resolved.nextSlabHint!.formatPrompt(ProductUnit.kg),
        'Add 500 g more for ₹40.00/kg',
      );
    });

    test('validateRules rejects invalid inputs and detectInvertedRates flags rate inversions', () {
      expect(
        () => TierResolver.validateRules(const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 1,
            productId: 1,
            minQty: 0,
            unitPricePaise: 1000,
          ),
        ]),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => TierResolver.validateRules(const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 1,
            productId: 1,
            minQty: 5,
            unitPricePaise: -1,
          ),
        ]),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => TierResolver.validateRules(<PriceSlabRule>[
          PriceSlabRule(
            priceListId: 1,
            productId: 1,
            minQty: 5,
            unitPricePaise: 1000,
            validFrom: DateTime.utc(2026, 12, 30),
            validTo: DateTime.utc(2026, 12, 20),
          ),
        ]),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => TierResolver.validateRules(const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 1,
            productId: 1,
            minQty: 5,
            unitPricePaise: 1000,
          ),
          PriceSlabRule(
            priceListId: 1,
            productId: 1,
            minQty: 5,
            unitPricePaise: 900,
          ),
        ]),
        throwsA(isA<ValidationFailure>()),
      );

      final inverted = TierResolver.detectInvertedRates(const <PriceSlabRule>[
        PriceSlabRule(
          priceListId: 2,
          productId: 1,
          minQty: 5,
          unitPricePaise: 4000,
        ),
        PriceSlabRule(
          priceListId: 2,
          productId: 1,
          minQty: 10,
          unitPricePaise: 4200,
        ),
      ]);
      expect(inverted, hasLength(1));
      expect(inverted.single.minQty, 10);
    });
  });
}
