// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late ProductRepository productRepo;
  late LabelRepository labelRepo;
  late ParkedCartStore parkedStore;
  late ProviderContainer container;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_cart_');
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    productRepo = ProductRepository(db: db);
    labelRepo = LabelRepository(db: db);
    parkedStore = ParkedCartStore(directoryProvider: () async => tempDir);

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        parkedCartStoreProvider.overrideWithValue(parkedStore),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('T3 & F13: repeat packed/SP scans merge quantity and surface non-blocking low-stock warning',
      () async {
    final oil = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Mustard Oil 1L',
        unit: ProductUnit.piece,
        pricePaise: 14500,
        barcode: '8901058001122',
        stockQty: 1,
      ),
    );
    final dal = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal',
        unit: ProductUnit.kg,
        pricePaise: 16000,
        stockQty: 5000,
      ),
    );

    final notifier = container.read(cartProvider.notifier);

    final firstOil = await notifier.handleScannedBarcode('8901058001122');
    expect(firstOil, isA<CartScanAdded>());
    expect((firstOil as CartScanAdded).incrementedExisting, isFalse);
    expect(container.read(cartProvider).hasNegativeStockWarning, isFalse);

    final secondOil = await notifier.handleScannedBarcode(' 8901058001122 ');
    expect(secondOil, isA<CartScanAdded>());
    expect((secondOil as CartScanAdded).incrementedExisting, isTrue);

    final spFirst = await notifier.handleScannedBarcode('SP${dal.id}');
    final spSecond = await notifier.handleScannedBarcode('sp${dal.id}');
    expect(spFirst, isA<CartScanAdded>());
    expect((spSecond as CartScanAdded).incrementedExisting, isTrue);

    final cart = container.read(cartProvider);
    expect(cart.lines.length, 2);
    expect(cart.lines[0].qty, 2);
    expect(cart.lines[0].lineTotalPaise, 29000);
    expect(cart.lines[1].qty, 2000);
    expect(cart.lines[1].lineTotalPaise, 32000);
    expect(cart.subtotalPaise, 61000);
    expect(cart.totalPaise, 61000);

    // Stock was 1 piece of Mustard Oil, cart holds 2 -> non-blocking F13 warning.
    expect(cart.isNegativeStockForProduct(oil.id), isTrue);
    expect(cart.isNegativeStockForProduct(dal.id), isFalse);
    expect(cart.hasNegativeStockWarning, isTrue);
  });

  test('T4 & T11: SL guard blocks duplicate active scan, sold_bill_id, and parked cart locks',
      () async {
    final sugar = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 4400,
        stockQty: 10000,
      ),
    );
    final batch = await labelRepo.createBatchLabels(
      productId: sugar.id,
      qty: 500,
      pricePaise: 2200,
      copyCount: 3,
    );
    final labelActive = batch[0];
    final labelSold = batch[1];
    final labelParked = batch[2];

    // Edit Sugar price to ₹50/kg; printed SL snapshot must remain ₹22.00 (T11).
    await productRepo.upsertProduct(
      ProductUpsertInput(
        id: sugar.id,
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 5000,
        stockQty: 10000,
      ),
    );

    // Mark labelSold as sold on Bill #1.
    final billId = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'BB-0001',
            createdAt: '2026-12-10T10:00:00Z',
            subtotalPaise: 2200,
            totalPaise: 2200,
          ),
        );
    await (db.update(db.labels)
          ..where(($LabelsTable t) => t.id.equals(labelSold.id)))
        .write(LabelsCompanion(soldBillId: Value<int?>(billId)));

    // Put labelParked into a parked cart in ParkedCartStore.
    await parkedStore.saveParkedCart(
      ParkedCart(
        id: 'parked-1',
        createdAt: '2026-12-10T10:05:00Z',
        items: <ParkedCartItem>[
          ParkedCartItem(
            productId: sugar.id,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 500,
            labelId: labelParked.id,
            lockedLineTotalPaise: 2200,
          ),
        ],
      ),
    );

    final notifier = container.read(cartProvider.notifier);

    // 1. Valid active SL scan succeeds with snapshot ₹22.00.
    final first = await notifier.handleScannedBarcode(labelActive.code);
    expect(first, isA<CartScanAdded>());
    final addedLine = (first as CartScanAdded).line;
    expect(addedLine.labelId, labelActive.id);
    expect(addedLine.lineTotalPaise, 2200);
    expect(container.read(cartProvider).activeLabelIds, {labelActive.id});

    // 2. Duplicate scan in active cart is blocked (T4).
    final dupActive = await notifier.handleScannedBarcode(labelActive.code);
    expect(dupActive, isA<CartScanRejected>());
    expect((dupActive as CartScanRejected).failure, isA<DuplicateLabelFailure>());

    // 3. Previously sold SL is blocked with soldBillId (T4).
    final soldOutcome = await notifier.handleScannedBarcode(labelSold.code);
    expect(soldOutcome, isA<CartScanRejected>());
    final soldFailure =
        (soldOutcome as CartScanRejected).failure as DuplicateLabelFailure;
    expect(soldFailure.soldBillId, billId);

    // 4. SL held in a parked cart is blocked (T4).
    final parkedOutcome = await notifier.handleScannedBarcode(labelParked.code);
    expect(parkedOutcome, isA<CartScanRejected>());
    expect(
      (parkedOutcome as CartScanRejected).failure,
      isA<DuplicateLabelFailure>(),
    );

    expect(container.read(cartProvider).lines.length, 1);
  });

  test('T5 & T8: unknown barcode triggers quick-add outcome and discount/line bounds enforce invariants',
      () async {
    final biscuits = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Parle-G',
        unit: ProductUnit.piece,
        pricePaise: 1000,
      ),
    );
    final sugar = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 4400,
      ),
    );

    final notifier = container.read(cartProvider.notifier);

    // T5: unknown barcode emits CartScanUnknownBarcode cleanly.
    final unknown = await notifier.handleScannedBarcode('8909999999999');
    expect(unknown, isA<CartScanUnknownBarcode>());
    expect((unknown as CartScanUnknownBarcode).rawCode, '8909999999999');
    expect(container.read(cartProvider).isEmpty, isTrue);

    // T8: discount bounds fail on negative or > subtotal when cart is empty/populated.
    expect(
      () => notifier.setDiscountPaise(-100),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => notifier.setDiscountPaise(100),
      throwsA(isA<ValidationFailure>()),
    );

    final biscuitLine = notifier.addManualProduct(biscuits, qty: 2);
    final budgetSugar = notifier.addManualProduct(
      sugar,
      qty: 455,
      lockedBudgetPaise: 2000,
    );
    expect(container.read(cartProvider).subtotalPaise, 4000);

    // Budget-locked line qty cannot be edited directly.
    expect(
      () => notifier.updateLineQty(budgetSugar.lineId, 500),
      throwsA(isA<ValidationFailure>()),
    );

    expect(
      () => notifier.setDiscountPaise(4001),
      throwsA(isA<ValidationFailure>()),
    );

    // 100% discount (`discountPaise == subtotalPaise`) succeeds (total == ₹0.00).
    notifier.setDiscountPaise(4000);
    expect(container.read(cartProvider).totalPaise, 0);

    // Removing a line automatically clamps discount to new subtotal.
    notifier.removeLine(biscuitLine.lineId);
    final afterRemove = container.read(cartProvider);
    expect(afterRemove.subtotalPaise, 2000);
    expect(afterRemove.discountPaise, 2000);
    expect(afterRemove.totalPaise, 0);

    // Updating editable line qty to 0 removes it safely.
    final freshLine = notifier.addManualProduct(biscuits, qty: 3);
    notifier.updateLineQty(freshLine.lineId, 0);
    expect(container.read(cartProvider).lines.length, 1);
  });
}
