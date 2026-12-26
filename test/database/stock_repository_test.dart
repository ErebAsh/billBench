// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late StockRepository stockRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FixedClock(DateTime(2026, 12, 8, 10, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'adjustStock keeps products.stock_qty strictly equal to SUM(stock_movements.qty_change)',
    () async {
      final dal = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Toor Dal',
          localName: 'तूर दाल',
          unit: ProductUnit.kg,
          pricePaise: 14500,
          stockQty: 2000,
          lowStockQty: 5000,
        ),
      );

      final movementsEmissions = <List<StockMovementRow>>[];
      final sub = stockRepo
          .watchMovementsForProduct(dal.id)
          .listen(movementsEmissions.add);
      addTearDown(sub.cancel);

      // Restock +10 kg via purchase.
      final afterPurchase = await stockRepo.adjustStock(
        productId: dal.id,
        qtyDelta: 10000,
        reason: StockAdjustmentReason.purchase,
      );
      expect(afterPurchase.stockQty, 12000);

      // Spillage adjustment -500 g.
      final afterAdjust = await stockRepo.adjustStock(
        productId: dal.id,
        qtyDelta: -500,
        reason: StockAdjustmentReason.adjustment,
      );
      expect(afterAdjust.stockQty, 11500);

      await pumpEventQueue();

      final ledgerSum = await stockRepo.getStockLedgerSum(dal.id);
      expect(ledgerSum, afterAdjust.stockQty);
      expect(
        movementsEmissions.last.map((StockMovementRow m) => m.reason),
        <String>['adjustment', 'purchase', 'opening'],
      );
    },
  );

  test(
    'adjustStock rejects zero delta, negative purchase, and missing product without mutating DB',
    () async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          stockQty: 5,
        ),
      );

      await expectLater(
        stockRepo.adjustStock(
          productId: soap.id,
          qtyDelta: 0,
          reason: StockAdjustmentReason.adjustment,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        stockRepo.adjustStock(
          productId: soap.id,
          qtyDelta: -3,
          reason: StockAdjustmentReason.purchase,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        stockRepo.adjustStock(
          productId: 99999,
          qtyDelta: 5,
          reason: StockAdjustmentReason.purchase,
        ),
        throwsA(isA<StorageFailure>()),
      );

      expect((await productRepo.getById(soap.id))!.stockQty, 5);
      expect(await stockRepo.getStockLedgerSum(soap.id), 5);
    },
  );

  test('formatLowStockShareText produces concise shareable summary', () async {
    final dal = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal',
        localName: 'तूर दाल',
        unit: ProductUnit.kg,
        pricePaise: 14500,
        stockQty: 2000,
        lowStockQty: 5000,
      ),
    );
    final biscuit = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Parle-G',
        unit: ProductUnit.piece,
        pricePaise: 1000,
        stockQty: 3,
        lowStockQty: 10,
      ),
    );

    final text = StockRepository.formatLowStockShareText(
      <ProductRow>[dal, biscuit],
      shopName: 'Sharma Kirana',
    );

    expect(text, contains('Sharma Kirana — Low Stock List (2)'));
    expect(text, contains('• Toor Dal (तूर दाल): 2 kg (Limit: 5 kg)'));
    expect(text, contains('• Parle-G: 3 pc (Limit: 10 pc)'));
  });
}
