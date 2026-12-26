// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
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
    tempDir = await Directory.systemTemp.createTemp('billbench_parked_ui_');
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
        appClockProvider.overrideWithValue(
          FixedClock(DateTime.utc(2026, 12, 10, 11, 0)),
        ),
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

  test(
    'T17: Hold A -> block SL1 during B -> checkout B -> resume A restores SL1, budget lock, discount, and customer',
    () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 10000,
        ),
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          barcode: '8901396001001',
          stockQty: 20,
        ),
      );
      final batch = await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 500,
        pricePaise: 2200,
        copyCount: 1,
      );
      final sl1 = batch.single;

      final cartNotifier = container.read(cartProvider.notifier);
      final parkedNotifier = container.read(parkedCartsProvider.notifier);

      // Empty cart cannot be held.
      await expectLater(
        parkedNotifier.holdCurrentCart(),
        throwsA(isA<ValidationFailure>()),
      );

      // Customer A: scan SL1 (₹22.00 snapshot), add ₹20 budget Sugar (455g), ₹5 discount, select customer.
      final slOutcome = await cartNotifier.handleScannedBarcode(sl1.code);
      expect(slOutcome, isA<CartScanAdded>());
      cartNotifier.addManualProduct(sugar, qty: 455, lockedBudgetPaise: 2000);
      cartNotifier.setDiscountPaise(500);
      cartNotifier.selectCustomer(7, customerName: 'Ramesh Verma');

      // Hold Customer A's cart.
      final heldA = await parkedNotifier.holdCurrentCart();
      expect(container.read(cartProvider).isEmpty, isTrue);
      expect(container.read(parkedCartsProvider).heldCount, 1);
      expect(
        container.read(parkedCartsProvider).activeParkedLabelIds,
        {sl1.id},
      );

      // Customer B: scanning held SL1 is blocked while A is parked (T4 / T17).
      final blockedDuringB = await cartNotifier.handleScannedBarcode(sl1.code);
      expect(blockedDuringB, isA<CartScanRejected>());
      expect(
        (blockedDuringB as CartScanRejected).failure,
        isA<DuplicateLabelFailure>(),
      );

      // Customer B adds packed soap and completes checkout (clearCart).
      final bSoap = await cartNotifier.handleScannedBarcode('8901396001001');
      expect(bSoap, isA<CartScanAdded>());
      expect(container.read(cartProvider).totalPaise, 3500);
      cartNotifier.clearCart();
      expect(container.read(cartProvider).isEmpty, isTrue);

      // Resume Customer A's parked cart: SL1, ₹20 budget lock, ₹5 discount, and customer return intact.
      await parkedNotifier.resumeParkedCart(heldA.id);
      final restored = container.read(cartProvider);
      expect(restored.lines.length, 2);
      expect(restored.activeLabelIds, {sl1.id});
      expect(restored.lines[0].labelId, sl1.id);
      expect(restored.lines[0].lockedLineTotalPaise, 2200);
      expect(restored.lines[1].isBudgetLocked, isTrue);
      expect(restored.lines[1].qty, 455);
      expect(restored.lines[1].lockedLineTotalPaise, 2000);
      expect(restored.subtotalPaise, 4200);
      expect(restored.discountPaise, 500);
      expect(restored.totalPaise, 3700);
      expect(restored.selectedCustomerId, 7);
      expect(restored.selectedCustomerName, 'Ramesh Verma');
      expect(container.read(parkedCartsProvider).heldCount, 0);
    },
  );

  test(
    'resumeParkedCart auto-parks non-empty active cart and discardParkedCart deletes held entry',
    () async {
      final biscuits = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G',
          unit: ProductUnit.piece,
          pricePaise: 1000,
        ),
      );
      final cartNotifier = container.read(cartProvider.notifier);
      final parkedNotifier = container.read(parkedCartsProvider.notifier);

      // Hold Cart 1 with 2 Parle-G.
      cartNotifier.addManualProduct(biscuits, qty: 2);
      final held1 = await parkedNotifier.holdCurrentCart();

      // Start Active Cart 2 with 5 Parle-G, then resume Cart 1 without manually holding Cart 2.
      cartNotifier.addManualProduct(biscuits, qty: 5);
      await parkedNotifier.resumeParkedCart(held1.id);

      // Cart 1 (qty 2) is active; Cart 2 (qty 5) was auto-parked safely.
      expect(container.read(cartProvider).totalPaise, 2000);
      final heldAfterSwap = container.read(parkedCartsProvider).carts;
      expect(heldAfterSwap.length, 1);
      expect(heldAfterSwap.single.items.single.qty, 5);

      // Discard auto-parked Cart 2 cleanly.
      await parkedNotifier.discardParkedCart(heldAfterSwap.single.id);
      expect(container.read(parkedCartsProvider).heldCount, 0);
    },
  );
}
