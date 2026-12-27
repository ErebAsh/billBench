// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/features/products/writeoff_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late WriteoffRepository writeoffRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    writeoffRepo = WriteoffRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('WriteoffPnlCalculator & WriteoffRepository stock sync', () {
    test('keeps products.stockQty and SUM(stock_movements.qtyChange) in sync across restock, damaged writeoff & supplier return', () async {
      final supplier = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Metro Traders'),
      );
      final milk = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Toned Milk',
          unit: ProductUnit.litre,
          pricePaise: 5400,
          costPaise: 4600,
          stockQty: 0,
        ),
      );
      final biscuit = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G Gold',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          costPaise: 850,
          stockQty: 0,
        ),
      );

      // Stock-in 10 L milk @ ₹46.00/L and 20 pcs biscuit @ ₹8.50/pc
      final milkPurchase = await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: milk.id,
          supplierId: supplier.id,
          qty: 10000,
          costPaise: 4600,
        ),
      );
      await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: biscuit.id,
          supplierId: supplier.id,
          qty: 20,
          costPaise: 850,
        ),
      );

      // Write off 1.5 L expired milk -> costImpact = (4600 * 1500 + 500) ~/ 1000 = 6900 paise loss
      final woMilk = await writeoffRepo.recordWriteoff(
        StockWriteoffInput(
          productId: milk.id,
          reasonCode: WriteoffReasonCode.expired,
          qty: 1500,
          unitCostPaise: 4600,
          notes: 'Sour batch',
        ),
      );
      expect(woMilk.writeoff.writeoffNo, 'WO-1001');
      expect(woMilk.writeoff.costImpactPaise, 6900);
      expect(woMilk.writeoff.recoveredPaise, 0);
      expect(woMilk.writeoff.netLossPaise, 6900);
      expect(woMilk.updatedProduct.stockQty, 8500);
      expect(woMilk.stockMovement.qtyChange, -1500);

      // Return 4 pcs biscuit to supplier -> costImpact = 3400, recovered = 3000 -> net loss = 400
      final prBiscuit = await writeoffRepo.recordWriteoff(
        StockWriteoffInput(
          productId: biscuit.id,
          supplierId: supplier.id,
          reasonCode: WriteoffReasonCode.supplierReturn,
          qty: 4,
          unitCostPaise: 850,
          recoveredPaise: 3000,
        ),
      );
      expect(prBiscuit.writeoff.writeoffNo, 'PR-1002');
      expect(prBiscuit.writeoff.costImpactPaise, 3400);
      expect(prBiscuit.writeoff.netLossPaise, 400);
      expect(prBiscuit.updatedProduct.stockQty, 16);

      // Return 2 L of milk linked to purchase batch with full ₹92.00 credit recovery
      final prMilk = await writeoffRepo.recordWriteoff(
        StockWriteoffInput(
          productId: milk.id,
          supplierId: supplier.id,
          purchaseEntryId: milkPurchase.purchaseEntry.id,
          reasonCode: WriteoffReasonCode.supplierReturn,
          qty: 2000,
          unitCostPaise: 4600,
          recoveredPaise: 9200,
        ),
      );
      expect(prMilk.writeoff.netLossPaise, 0);
      expect(prMilk.updatedProduct.stockQty, 6500);

      // Verify SUM(stock_movements.qtyChange) == products.stockQty for BOTH items!
      for (final prodId in <int>[milk.id, biscuit.id]) {
        final sumRow = await db.customSelect(
          'SELECT COALESCE(SUM(qty_change), 0) AS total FROM stock_movements WHERE product_id = ?;',
          variables: [Variable.withInt(prodId)],
        ).getSingle();
        final prod = await productRepo.getById(prodId);
        expect(sumRow.read<int>('total'), prod!.stockQty);
      }

      // Check P&L Summary
      final pnl = await writeoffRepo.loadPnlSummary();
      expect(pnl.totalCount, 3);
      expect(pnl.totalCostImpactPaise, 6900 + 3400 + 9200);
      expect(pnl.totalRecoveredPaise, 3000 + 9200);
      expect(pnl.totalNetLossPaise, 7300);
      expect(pnl.netLossByReason[WriteoffReasonCode.expired], 6900);
      expect(pnl.netLossByReason[WriteoffReasonCode.supplierReturn], 400);
    });

    test('enforces stock, recovery & batch bounds and rolls back atomically on error', () async {
      final supplier = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Wholesale Hub'),
      );
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          costPaise: 3800,
          stockQty: 0,
        ),
      );
      final batch = await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: sugar.id,
          supplierId: supplier.id,
          qty: 5000,
          costPaise: 3800,
        ),
      );

      // Cannot recover supplier credit on non-return write-off
      await expectLater(
        () => writeoffRepo.recordWriteoff(
          StockWriteoffInput(
            productId: sugar.id,
            reasonCode: WriteoffReasonCode.damaged,
            qty: 1000,
            unitCostPaise: 3800,
            recoveredPaise: 500,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Cannot write off more than available stock unless allowNegativeStock=true
      await expectLater(
        () => writeoffRepo.recordWriteoff(
          StockWriteoffInput(
            productId: sugar.id,
            reasonCode: WriteoffReasonCode.expired,
            qty: 6000,
            unitCostPaise: 3800,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Cannot return more than linked purchase batch qty
      await expectLater(
        () => writeoffRepo.recordWriteoff(
          StockWriteoffInput(
            productId: sugar.id,
            supplierId: supplier.id,
            purchaseEntryId: batch.purchaseEntry.id,
            reasonCode: WriteoffReasonCode.supplierReturn,
            qty: 5500,
            unitCostPaise: 3800,
            allowNegativeStock: true,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Rollback on onBeforeCommit preserves exact stockQty and zero writeoffs
      await expectLater(
        () => writeoffRepo.recordWriteoff(
          StockWriteoffInput(
            productId: sugar.id,
            reasonCode: WriteoffReasonCode.damaged,
            qty: 1000,
            unitCostPaise: 3800,
          ),
          onBeforeCommit: (_) async => throw StateError('Disk error'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(await db.select(db.stockWriteoffs).get(), isEmpty);
      expect((await productRepo.getById(sugar.id))!.stockQty, 5000);
    });
  });

  group('WriteoffScreen widget flow', () {
    testWidgets('records expired stock write-off via UI and meets 48dp touch targets',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final item = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Curd Cup',
          unit: ProductUnit.piece,
          pricePaise: 2500,
          costPaise: 2000,
          stockQty: 12,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            writeoffRepositoryProvider.overrideWithValue(writeoffRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: WriteoffScreen(initialProductId: item.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectMinimumTouchTargets(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('writeoff_reason_expired')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('writeoff_qty_field')),
        '3',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('writeoff_submit_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('writeoff_card_WO-1001')),
        findsOneWidget,
      );
      expect(find.text('Loss ₹60.00'), findsOneWidget);
      expect((await productRepo.getById(item.id))!.stockQty, 9);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
