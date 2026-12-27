// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 10, 0);

  group('SchemeEngine BOGO & Combo evaluation', () {
    test('same-SKU BOGO Buy 2 Get 1 Free scales cleanly and respects maxApplicationsPerBill', () {
      const bogo = PromoSchemeDefinition(
        id: 1,
        code: 'BOGO2P1',
        name: 'Buy 2 Parle-G Get 1 Free',
        schemeType: PromoSchemeType.bogo,
        priority: 10,
        maxApplicationsPerBill: 2,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: 10,
            role: PromoComponentRole.trigger,
            requiredQty: 2,
          ),
          PromoComponentRule(
            productId: 10,
            role: PromoComponentRole.reward,
            requiredQty: 1,
          ),
        ],
      );

      // 2 units -> 0 free items
      final two = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'l1',
            productId: 10,
            nameSnapshot: 'Parle-G',
            unit: ProductUnit.piece,
            unitPricePaise: 1000,
            qty: 2,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[bogo],
        at: now,
      );
      expect(two.totalDiscountPaise, 0);
      expect(two.appliedSchemes, isEmpty);

      // 3 units -> 1 free (1000 paise)
      final three = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'l1',
            productId: 10,
            nameSnapshot: 'Parle-G',
            unit: ProductUnit.piece,
            unitPricePaise: 1000,
            qty: 3,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[bogo],
        at: now,
      );
      expect(three.rawSubtotalPaise, 3000);
      expect(three.totalDiscountPaise, 1000);
      expect(three.postSchemeTotalPaise, 2000);
      expect(three.appliedSchemes.single.applicationsCount, 1);

      // 9 units -> capped at maxApplicationsPerBill=2 -> 2 free items (2000 paise)
      final nine = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'l1',
            productId: 10,
            nameSnapshot: 'Parle-G',
            unit: ProductUnit.piece,
            unitPricePaise: 1000,
            qty: 9,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[bogo],
        at: now,
      );
      expect(nine.totalDiscountPaise, 2000);
      expect(nine.appliedSchemes.single.applicationsCount, 2);
      expect(nine.postSchemeTotalPaise, 7000);
    });

    test('cross-SKU BOGO grants fractional kg reward cleanly in exact integer paise', () {
      const riceSugarOffer = PromoSchemeDefinition(
        id: 2,
        code: 'RICE5KG',
        name: 'Buy 5 kg Rice Get 500 g Sugar Free',
        schemeType: PromoSchemeType.bogo,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: 1,
            role: PromoComponentRole.trigger,
            requiredQty: 5000,
          ),
          PromoComponentRule(
            productId: 2,
            role: PromoComponentRole.reward,
            requiredQty: 500,
          ),
        ],
      );

      final eval = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'rice',
            productId: 1,
            nameSnapshot: 'Basmati Rice',
            unit: ProductUnit.kg,
            unitPricePaise: 9000,
            qty: 5000, // ₹450.00
          ),
          SchemeCartItem(
            lineId: 'sugar',
            productId: 2,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4433, // ₹44.33/kg -> 500g = (4433*500+500)~/1000 = 2217 paise
            qty: 1000, // ₹44.33
          ),
        ],
        schemes: const <PromoSchemeDefinition>[riceSugarOffer],
        at: now,
      );

      expect(eval.rawSubtotalPaise, 45000 + 4433);
      expect(eval.totalDiscountPaise, 2217);
      expect(eval.postSchemeTotalPaise, 45000 + 4433 - 2217);
    });

    test('combo pack calculates exact bundle savings per complete set across mixed kg/litre/piece items', () {
      // 1 kg Rice (₹90) + 1 kg Dal (₹120) + 1 L Oil (₹150) = ₹360 normal -> bundle ₹315 = ₹45 savings
      const thaliCombo = PromoSchemeDefinition(
        id: 3,
        code: 'GROC_COMBO',
        name: 'Monthly Staple Combo',
        schemeType: PromoSchemeType.combo,
        bundlePricePaise: 31500,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: 1,
            role: PromoComponentRole.comboItem,
            requiredQty: 1000,
          ),
          PromoComponentRule(
            productId: 2,
            role: PromoComponentRole.comboItem,
            requiredQty: 1000,
          ),
          PromoComponentRule(
            productId: 3,
            role: PromoComponentRole.comboItem,
            requiredQty: 1000,
          ),
        ],
      );

      // 2 bundles complete, plus extra 1 kg Rice stays unbundled at normal ₹90
      final eval = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'r',
            productId: 1,
            nameSnapshot: 'Rice',
            unit: ProductUnit.kg,
            unitPricePaise: 9000,
            qty: 3000,
          ),
          SchemeCartItem(
            lineId: 'd',
            productId: 2,
            nameSnapshot: 'Toor Dal',
            unit: ProductUnit.kg,
            unitPricePaise: 12000,
            qty: 2000,
          ),
          SchemeCartItem(
            lineId: 'o',
            productId: 3,
            nameSnapshot: 'Cooking Oil',
            unit: ProductUnit.litre,
            unitPricePaise: 15000,
            qty: 2000,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[thaliCombo],
        at: now,
      );

      expect(eval.rawSubtotalPaise, 27000 + 24000 + 30000);
      expect(eval.appliedSchemes.single.applicationsCount, 2);
      expect(eval.totalDiscountPaise, 9000); // 2 * ₹45.00
      expect(eval.postSchemeTotalPaise, 81000 - 9000);
    });
  });

  group('SchemeEngine Festival % (basis points), Flat ₹ & Overlap Arbitration', () {
    test('festivalPercent uses exact half-up integer basis points without rounding drift', () {
      const offer = PromoSchemeDefinition(
        id: 10,
        code: 'FEST333',
        name: '3.33% Festival Off',
        schemeType: PromoSchemeType.festivalPercent,
        discountBps: 333,
        minBillPaise: 10000,
      );

      // Below minBill -> 0
      final below = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'a',
            productId: 1,
            nameSnapshot: 'Item A',
            unit: ProductUnit.piece,
            unitPricePaise: 9999,
            qty: 1,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[offer],
        at: now,
      );
      expect(below.totalDiscountPaise, 0);

      // 15055 paise * 333 bps = 5,013,315 + 5000 = 5,018,315 ~/ 10000 = 501 paise
      final eligible = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'a',
            productId: 1,
            nameSnapshot: 'Item A',
            unit: ProductUnit.piece,
            unitPricePaise: 15055,
            qty: 1,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[offer],
        at: now,
      );
      expect(eligible.totalDiscountPaise, 501);
      expect(eligible.postSchemeTotalPaise, 15055 - 501);
    });

    test('overlapping schemes follow priority DESC and prevent double-discounting non-stackable units', () {
      // High-priority Combo consumes 1x Sugar + 1x Biscuit for ₹14.00 savings (₹54 -> ₹40)
      const comboHigh = PromoSchemeDefinition(
        id: 1,
        code: 'TEA_TIME',
        name: 'Tea Time Combo',
        schemeType: PromoSchemeType.combo,
        bundlePricePaise: 4000,
        priority: 50,
        isStackable: false,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: 1,
            role: PromoComponentRole.comboItem,
            requiredQty: 1000,
          ),
          PromoComponentRule(
            productId: 2,
            role: PromoComponentRole.comboItem,
            requiredQty: 1,
          ),
        ],
      );

      // Lower-priority BOGO on Biscuit (Buy 1 Get 1): if cart has only 1 Biscuit,
      // Combo consumed it so BOGO must NOT apply.
      const bogoLow = PromoSchemeDefinition(
        id: 2,
        code: 'BISC_BOGO',
        name: 'Biscuit BOGO',
        schemeType: PromoSchemeType.bogo,
        priority: 10,
        isStackable: false,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: 2,
            role: PromoComponentRole.trigger,
            requiredQty: 1,
          ),
          PromoComponentRule(
            productId: 2,
            role: PromoComponentRole.reward,
            requiredQty: 1,
          ),
        ],
      );

      // Stackable bill-wide ₹5.00 Diwali flat offer on remaining subtotal >= ₹30.00
      const diwaliFlat = PromoSchemeDefinition(
        id: 3,
        code: 'DIWALI5',
        name: 'Diwali ₹5 Off',
        schemeType: PromoSchemeType.festivalFlat,
        flatDiscountPaise: 500,
        minBillPaise: 3000,
        priority: 5,
        isStackable: true,
      );

      final eval = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'sugar',
            productId: 1,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 1000,
          ),
          SchemeCartItem(
            lineId: 'biscuit',
            productId: 2,
            nameSnapshot: 'Biscuit',
            unit: ProductUnit.piece,
            unitPricePaise: 1000,
            qty: 2, // 1 consumed by Combo, only 1 remains -> BOGO needs 2 -> skipped!
          ),
        ],
        schemes: const <PromoSchemeDefinition>[bogoLow, diwaliFlat, comboHigh],
        at: now,
      );

      expect(eval.rawSubtotalPaise, 6400);
      expect(eval.appliedSchemes.map((a) => a.code), <String>['TEA_TIME', 'DIWALI5']);
      expect(eval.skippedSchemeIds, contains(bogoLow.id));
      // Combo saves 1400, Diwali stackable saves 500 -> 1900 total discount
      expect(eval.totalDiscountPaise, 1900);
      expect(eval.postSchemeTotalPaise, 4500);
    });

    test('exclusive bill-level schemes respect priority and block secondary non-stackable flat schemes', () {
      const vip20 = PromoSchemeDefinition(
        id: 1,
        code: 'VIP20',
        name: 'Festival 20% Off',
        schemeType: PromoSchemeType.festivalPercent,
        discountBps: 2000,
        priority: 20,
        isStackable: false,
      );
      const flat50 = PromoSchemeDefinition(
        id: 2,
        code: 'FLAT50',
        name: 'Flat ₹50 Off',
        schemeType: PromoSchemeType.festivalFlat,
        flatDiscountPaise: 5000,
        priority: 10,
        isStackable: false,
      );

      final eval = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'x',
            productId: 5,
            nameSnapshot: 'Rice Bag',
            unit: ProductUnit.piece,
            unitPricePaise: 50000,
            qty: 1,
          ),
        ],
        schemes: const <PromoSchemeDefinition>[flat50, vip20],
        at: now,
      );

      expect(eval.appliedSchemes, hasLength(1));
      expect(eval.appliedSchemes.single.code, 'VIP20');
      expect(eval.totalDiscountPaise, 10000);
      expect(eval.skippedSchemeIds, contains(flat50.id));
    });

    test('date-range validity boundaries and SL / budget snapshot immunity are strictly enforced', () {
      final start = DateTime.utc(2026, 12, 27, 0, 0);
      final end = DateTime.utc(2026, 12, 28, 0, 0);

      final datedScheme = PromoSchemeDefinition(
        id: 9,
        code: 'DAY_ONLY',
        name: '1-Day Flat ₹20 Off',
        schemeType: PromoSchemeType.festivalFlat,
        flatDiscountPaise: 2000,
        validFrom: start,
        validTo: end,
      );

      // Before start -> 0
      expect(
        SchemeEngine.evaluate(
          items: const <SchemeCartItem>[
            SchemeCartItem(
              lineId: 'l1',
              productId: 1,
              nameSnapshot: 'Tea',
              unit: ProductUnit.piece,
              unitPricePaise: 10000,
              qty: 1,
            ),
          ],
          schemes: <PromoSchemeDefinition>[datedScheme],
          at: start.subtract(const Duration(seconds: 1)),
        ).totalDiscountPaise,
        0,
      );

      // At exact start & end -> 2000
      expect(
        SchemeEngine.evaluate(
          items: const <SchemeCartItem>[
            SchemeCartItem(
              lineId: 'l1',
              productId: 1,
              nameSnapshot: 'Tea',
              unit: ProductUnit.piece,
              unitPricePaise: 10000,
              qty: 1,
            ),
          ],
          schemes: <PromoSchemeDefinition>[datedScheme],
          at: start,
        ).totalDiscountPaise,
        2000,
      );
      expect(
        SchemeEngine.evaluate(
          items: const <SchemeCartItem>[
            SchemeCartItem(
              lineId: 'l1',
              productId: 1,
              nameSnapshot: 'Tea',
              unit: ProductUnit.piece,
              unitPricePaise: 10000,
              qty: 1,
            ),
          ],
          schemes: <PromoSchemeDefinition>[datedScheme],
          at: end,
        ).totalDiscountPaise,
        2000,
      );

      // After end -> 0
      expect(
        SchemeEngine.evaluate(
          items: const <SchemeCartItem>[
            SchemeCartItem(
              lineId: 'l1',
              productId: 1,
              nameSnapshot: 'Tea',
              unit: ProductUnit.piece,
              unitPricePaise: 10000,
              qty: 1,
            ),
          ],
          schemes: <PromoSchemeDefinition>[datedScheme],
          at: end.add(const Duration(seconds: 1)),
        ).totalDiscountPaise,
        0,
      );

      // Locked SL weighed label is immune from festival promo pool
      final lockedOnly = SchemeEngine.evaluate(
        items: const <SchemeCartItem>[
          SchemeCartItem(
            lineId: 'sl_1',
            productId: 1,
            nameSnapshot: 'Weighed Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 1000,
            isLockedSnapshot: true,
            lockedTotalPaise: 4400,
          ),
        ],
        schemes: <PromoSchemeDefinition>[datedScheme],
        at: start,
      );
      expect(lockedOnly.eligibleSubtotalPaise, 0);
      expect(lockedOnly.totalDiscountPaise, 0);
      expect(lockedOnly.postSchemeTotalPaise, 4400);
    });

    test('validateScheme rejects malformed rules with ValidationFailure', () {
      expect(
        () => SchemeEngine.validateScheme(
          const PromoSchemeDefinition(
            id: 0,
            code: '',
            name: 'Valid Name',
            schemeType: PromoSchemeType.festivalFlat,
            flatDiscountPaise: 100,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => SchemeEngine.validateScheme(
          const PromoSchemeDefinition(
            id: 0,
            code: 'PCT_BAD',
            name: 'Bad Percent',
            schemeType: PromoSchemeType.festivalPercent,
            discountBps: 15000,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => SchemeEngine.validateScheme(
          const PromoSchemeDefinition(
            id: 0,
            code: 'BOGO_HALF',
            name: 'Missing Reward',
            schemeType: PromoSchemeType.bogo,
            components: <PromoComponentRule>[
              PromoComponentRule(
                productId: 1,
                role: PromoComponentRole.trigger,
                requiredQty: 2,
              ),
            ],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => SchemeEngine.validateScheme(
          const PromoSchemeDefinition(
            id: 0,
            code: 'COMBO_ONE',
            name: 'Single Item Combo',
            schemeType: PromoSchemeType.combo,
            bundlePricePaise: 1000,
            components: <PromoComponentRule>[
              PromoComponentRule(
                productId: 1,
                role: PromoComponentRole.comboItem,
                requiredQty: 1,
              ),
            ],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
