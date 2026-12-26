// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/reports/margin_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('computes zero-float integer-paise gross margin across piece, scaled kg, and partial-cost carts', () {
    final summary = MarginCalculator.compute(const <SoldLineCostInput>[
      // 3 pieces @ ₹20 sell = 6000p; cost ₹15 = 4500p -> +1500p
      SoldLineCostInput(
        productId: 1,
        productName: 'Soap Bar',
        unit: ProductUnit.piece,
        qty: 3,
        revenuePaise: 6000,
        unitCostPaise: 1500,
      ),
      // 455g sugar @ ₹40/kg cost => (4000 * 455 + 500) ~/ 1000 = 1820p cost; revenue = 2000p -> +180p
      SoldLineCostInput(
        productId: 2,
        productName: 'Sugar',
        unit: ProductUnit.kg,
        qty: 455,
        revenuePaise: 2000,
        unitCostPaise: 4000,
      ),
      // Item without cost price must not enter coveredRevenue or coveredCost.
      SoldLineCostInput(
        productId: 3,
        productName: 'Loose Spices',
        unit: ProductUnit.piece,
        qty: 2,
        revenuePaise: 5000,
      ),
    ]);

    expect(summary.totalRevenuePaise, 13000);
    expect(summary.coveredRevenuePaise, 8000);
    expect(summary.uncoveredRevenuePaise, 5000);
    expect(summary.coveredCostPaise, 6320);
    expect(summary.estimatedGrossMarginPaise, 1680);
    expect(summary.marginBps, 2100);
    expect(summary.formatMarginPercent(), '21.0%');
    expect(summary.itemsWithCostCount, 2);
    expect(summary.itemsMissingCostCount, 1);

    final missing = summary.items.singleWhere((MarginProductBreakdown b) => b.productId == 3);
    expect(missing.hasCostData, isFalse);
    expect(missing.marginPaise, isNull);
  });

  test('handles negative margin cleanly when sold below cost', () {
    final summary = MarginCalculator.compute(const <SoldLineCostInput>[
      SoldLineCostInput(
        productId: 10,
        productName: 'Clearance Biscuits',
        unit: ProductUnit.piece,
        qty: 2,
        revenuePaise: 1800,
        unitCostPaise: 1000,
      ),
    ]);

    expect(summary.estimatedGrossMarginPaise, -200);
    expect(summary.marginBps, -1111);
    expect(summary.formatMarginPercent(), '-11.1%');
  });

  test('ReportsRepository populates marginSummary excluding cancelled bills', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final clock = FixedClock(DateTime(2026, 12, 27, 11, 0));
    addTearDown(db.close);

    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(name: 'Margin Shop', language: 'en', pin: '1234');

    final productRepo = ProductRepository(db: db, clock: clock);
    final billRepo = BillRepository(db: db, clock: clock);
    final reportsRepo = ReportsRepository(db: db, clock: clock);

    final dal = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal 1kg',
        unit: ProductUnit.kg,
        pricePaise: 15000,
        costPaise: 12000,
        stockQty: 10000,
      ),
    );
    final masala = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Garam Masala',
        unit: ProductUnit.piece,
        pricePaise: 5000,
        stockQty: 10,
      ),
    );

    await billRepo.saveBill(
      CheckoutDraft(
        lines: <CartLine>[
          CartLine(
            productId: dal.id,
            nameSnapshot: dal.name,
            unit: ProductUnit.kg,
            unitPricePaise: 15000,
            qty: 1000,
          ),
          CartLine(
            productId: masala.id,
            nameSnapshot: masala.name,
            unit: ProductUnit.piece,
            unitPricePaise: 5000,
            qty: 1,
          ),
        ],
        discountPaise: 0,
        cashPaise: 20000,
        upiPaise: 0,
        khataPaise: 0,
      ),
    );

    final report = await reportsRepo.fetchSummary(
      ReportDateRange.forPreset(ReportPreset.today, clock.now()),
    );

    expect(report.marginSummary.totalRevenuePaise, 20000);
    expect(report.marginSummary.coveredRevenuePaise, 15000);
    expect(report.marginSummary.coveredCostPaise, 12000);
    expect(report.marginSummary.estimatedGrossMarginPaise, 3000);
    expect(report.marginSummary.itemsWithCostCount, 1);
    expect(report.marginSummary.itemsMissingCostCount, 1);
  });
}
