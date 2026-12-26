// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late StockRepository stockRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 9, 0));
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Fresh Mart',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<GlobalKey<NavigatorState>> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(clock),
          shopConfiguredProvider.overrideWithValue(true),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();
    return navKey;
  }

  testWidgets('hides expiry banner when catalog has no expiring batches and shows Home/Products banners when alerts exist', (
    WidgetTester tester,
  ) async {
    final navKey = await pumpApp(tester);
    expect(find.byKey(const ValueKey<String>('home_expiry_banner')), findsNothing);

    final milk = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toned Milk 1L',
        unit: ProductUnit.litre,
        pricePaise: 6200,
        stockQty: 0,
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: milk.id,
        qty: 5000,
        costPaise: 5400,
        expiryDate: '2026-12-30',
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('home_expiry_banner')), findsOneWidget);

    unawaited(AppRouter.goToProducts(navKey.currentContext!));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('products_expiry_banner')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('products_expiry_review_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Expiry Alerts'), findsOneWidget);
    expect(find.text('Toned Milk 1L'), findsOneWidget);
  });

  testWidgets('orders FEFO batches oldest-first and performs clamped one-tap stock write-off', (
    WidgetTester tester,
  ) async {
    final paneer = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Fresh Paneer',
        unit: ProductUnit.piece,
        pricePaise: 9000,
        stockQty: 0,
      ),
    );
    final curd = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Cup Curd',
        unit: ProductUnit.piece,
        pricePaise: 3000,
        stockQty: 0,
      ),
    );

    // Record out-of-order expiries and partial stock sales so clamping is exercised.
    final soonBatch = await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: curd.id,
        qty: 6,
        costPaise: 2400,
        expiryDate: '2027-01-03',
      ),
    );
    final expiredBatch = await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: paneer.id,
        qty: 5,
        costPaise: 7500,
        expiryDate: '2026-12-24',
      ),
    );
    // Simulate 2 units already sold from paneer so current stock = 3 (< batch qty 5).
    await stockRepo.adjustStock(
      productId: paneer.id,
      qtyDelta: -2,
      reason: StockAdjustmentReason.adjustment,
    );

    final navKey = await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey<String>('home_expiry_review_btn')));
    await tester.pumpAndSettle();

    // Assert FEFO visual order: expiredBatch Y < soonBatch Y.
    final expiredY = tester
        .getTopLeft(
          find.byKey(ValueKey<String>('expiry_alert_card_${expiredBatch.purchaseEntry.id}')),
        )
        .dy;
    final soonY = tester
        .getTopLeft(
          find.byKey(ValueKey<String>('expiry_alert_card_${soonBatch.purchaseEntry.id}')),
        )
        .dy;
    expect(expiredY, lessThan(soonY));

    // One-tap write-off of expiredBatch should clamp to remaining stock (3) -> 0.
    await tester.tap(
      find.byKey(ValueKey<String>('expiry_write_off_btn_${expiredBatch.purchaseEntry.id}')),
    );
    await tester.pumpAndSettle();

    final paneerAfter = await productRepo.getById(paneer.id);
    expect(paneerAfter!.stockQty, 0);
    expect(await stockRepo.getStockLedgerSum(paneer.id), 0);

    final movements = await (db.select(db.stockMovements)
          ..where(($StockMovementsTable t) => t.productId.equals(paneer.id))
          ..orderBy(<OrderingTerm Function($StockMovementsTable)>[
            ($StockMovementsTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    expect(movements.first.reason, StockAdjustmentReason.adjustment.dbValue);
    expect(movements.first.qtyChange, -3);

    // Expired card disappears; curd remains visible.
    expect(
      find.byKey(ValueKey<String>('expiry_alert_card_${expiredBatch.purchaseEntry.id}')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey<String>('expiry_alert_card_${soonBatch.purchaseEntry.id}')),
      findsOneWidget,
    );

    // Write off second batch too -> empty state renders cleanly.
    await tester.tap(
      find.byKey(ValueKey<String>('expiry_write_off_btn_${soonBatch.purchaseEntry.id}')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('expiry_alerts_empty_view')), findsOneWidget);
    expect(navKey.currentState, isNotNull);
  });
}
