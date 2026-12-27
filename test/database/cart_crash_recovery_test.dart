// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/cart_recovery_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/cart_notifier.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_crash_rec_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Phase 84: restores active cart lines, customer, discount, and SQLite parked_carts SL label locks after simulated OS kill',
    () async {
      final dbFile = File(p.join(tempDir.path, 'crash_recovery.sqlite'));
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 6, 0));

      final int sugarId;
      final int customerId;
      final String activeLabelCode;
      final String parkedLabelCode;

      // Session 1: Build active cart + park another cart in SQLite, then simulate OS kill.
      final db1 = AppDatabase(NativeDatabase(dbFile));
      try {
        final productRepo = ProductRepository(db: db1);
        final customerRepo = CustomerRepository(db: db1);
        final labelRepo = LabelRepository(db: db1);
        final parkedStore1 = SqliteParkedCartStore(db: db1, clock: clock);

        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            unit: ProductUnit.kg,
            pricePaise: 4400,
          ),
        );
        sugarId = sugar.id;

        final ramesh = await customerRepo.createCustomer(
          name: 'Ramesh Verma',
          phone: '9876543210',
        );
        customerId = ramesh.id;

        final activeLabels = await labelRepo.createBatchLabels(
          productId: sugar.id,
          qty: 750,
          pricePaise: 3300,
          copyCount: 1,
        );
        final activeLabel = activeLabels.single;
        activeLabelCode = activeLabel.code;

        final parkedLabels = await labelRepo.createBatchLabels(
          productId: sugar.id,
          qty: 500,
          pricePaise: 2200,
          copyCount: 1,
        );
        final parkedLabel = parkedLabels.single;
        parkedLabelCode = parkedLabel.code;

        final container1 = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db1),
            appClockProvider.overrideWithValue(clock),
            parkedCartStoreProvider.overrideWithValue(parkedStore1),
          ],
        );

        final notifier1 = container1.read(cartProvider.notifier);
        final slOutcome = await notifier1.handleScannedBarcode(activeLabelCode);
        expect(slOutcome, isA<CartScanAdded>());

        notifier1.addManualProduct(sugar, qty: 2000);
        notifier1.setDiscountPaise(200);
        notifier1.selectCustomer(ramesh.id, customerName: ramesh.name);

        // Hold a second cart with parkedLabelCode inside SQLite `parked_carts`.
        final held = ParkedCart(
          id: 'held-1',
          createdAt: clock.nowIsoTimestamp(),
          customerId: ramesh.id,
          customerNameSnapshot: ramesh.name,
          items: <ParkedCartItem>[
            ParkedCartItem(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 500,
              labelId: parkedLabel.id,
              isBudgetLocked: true,
              lockedLineTotalPaise: parkedLabel.pricePaise,
            ),
          ],
        );
        await parkedStore1.saveParkedCart(held);

        await notifier1.pendingPersistence;
        container1.dispose();
      } finally {
        await db1.close();
      }

      // Session 2: Fresh AppDatabase + fresh ProviderContainer on same SQLite file!
      final db2 = AppDatabase(NativeDatabase(dbFile));
      try {
        final parkedStore2 = SqliteParkedCartStore(db: db2, clock: clock);
        final container2 = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db2),
            appClockProvider.overrideWithValue(clock),
            parkedCartStoreProvider.overrideWithValue(parkedStore2),
          ],
        );
        addTearDown(container2.dispose);

        final notifier2 = container2.read(cartProvider.notifier);
        final didRestore = await notifier2.restoreActiveCart(force: true);
        expect(didRestore, isTrue);

        final restored = container2.read(cartProvider);
        expect(restored.lines, hasLength(2));
        expect(restored.lines[0].isWeighedLabel, isTrue);
        expect(restored.lines[0].qty, 750);
        expect(restored.lines[0].lineTotalPaise, 3300);
        expect(restored.lines[1].productId, sugarId);
        expect(restored.lines[1].qty, 2000);
        expect(restored.discountPaise, 200);
        expect(restored.selectedCustomerId, customerId);
        expect(restored.selectedCustomerName, 'Ramesh Verma');
        // Total = 3300 + 8800 - 200 = 11900 paise.
        expect(restored.totalPaise, 11900);

        // SL label in restored active cart must stay duplicate-locked!
        final rescanActive =
            await notifier2.handleScannedBarcode(activeLabelCode);
        expect(
          rescanActive,
          isA<CartScanRejected>().having(
            (CartScanRejected r) => r.failure,
            'failure',
            isA<DuplicateLabelFailure>(),
          ),
        );

        // SL label in SQLite `parked_carts` must stay duplicate-locked too!
        final rescanParked =
            await notifier2.handleScannedBarcode(parkedLabelCode);
        expect(
          rescanParked,
          isA<CartScanRejected>().having(
            (CartScanRejected r) => r.failure,
            'failure',
            isA<DuplicateLabelFailure>(),
          ),
        );

        // Verify ParkedCartsNotifier sees the SQLite-persisted held cart cleanly.
        await container2.read(parkedCartsProvider.notifier).refresh();
        expect(container2.read(parkedCartsProvider).heldCount, 1);

        // Clear active cart removes SQLite recovery rows cleanly.
        notifier2.clearCart();
        await notifier2.pendingPersistence;
        final afterClear =
            await container2.read(cartRecoveryRepositoryProvider).loadActiveCart();
        expect(afterClear, isNull);
      } finally {
        await db2.close();
      }
    },
  );
}
