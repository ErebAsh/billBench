// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late StockRepository stockRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana Store',
      language: 'en',
      pin: '1234',
    );
    final clock = FixedClock(DateTime(2026, 12, 8, 11, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<GlobalKey<NavigatorState>> pumpLowStockHost(
    WidgetTester tester, {
    List<String>? sharedPayloads,
    bool openViaProducts = false,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 12, 8, 11, 0)),
          ),
          shopConfiguredProvider.overrideWithValue(true),
          if (sharedPayloads != null)
            lowStockShareProvider.overrideWithValue(
              (String text) async => sharedPayloads.add(text),
            ),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    if (openViaProducts) {
      unawaited(AppRouter.goToProducts(navKey.currentContext!));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('products_low_stock_alerts_btn')),
      );
      await tester.pumpAndSettle();
    } else {
      unawaited(AppRouter.goToLowStock(navKey.currentContext!));
      await tester.pumpAndSettle();
    }

    return navKey;
  }

  testWidgets('Empty low-stock list shows stocked state', (WidgetTester tester) async {
    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 4400,
        stockQty: 20000,
        lowStockQty: 5000,
      ),
    );

    await pumpLowStockHost(tester);

    expect(find.text('Low Stock Alerts'), findsOneWidget);
    expect(find.text('All items are stocked'), findsOneWidget);
  });

  testWidgets(
    'LowStockScreen supports Share List, preset restock, custom restock, and ProductsScreen navigation',
    (WidgetTester tester) async {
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
      // Inactive low-stock item should not appear.
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Old Item',
          unit: ProductUnit.piece,
          pricePaise: 500,
          stockQty: 0,
          lowStockQty: 5,
          active: false,
        ),
      );

      final sharedPayloads = <String>[];
      await pumpLowStockHost(
        tester,
        sharedPayloads: sharedPayloads,
        openViaProducts: true,
      );

      expect(find.text('Low Stock Alerts (2)'), findsOneWidget);
      expect(find.text('Toor Dal (तूर दाल)'), findsOneWidget);
      expect(find.text('Stock: 2 kg (Limit: 5 kg)'), findsOneWidget);
      expect(find.text('Parle-G'), findsOneWidget);
      expect(find.text('Stock: 3 pc (Limit: 10 pc)'), findsOneWidget);
      expect(find.text('Old Item'), findsNothing);

      // Verify >= 48 dp touch targets.
      for (final keyId in <String>[
        'low_stock_share_btn',
        'low_stock_restock_btn_${dal.id}',
        'low_stock_restock_btn_${biscuit.id}',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Share low-stock list (`F14`).
      await tester.tap(find.byKey(const ValueKey<String>('low_stock_share_btn')));
      await tester.pumpAndSettle();

      expect(sharedPayloads.length, 1);
      expect(sharedPayloads.single, contains('Sharma Kirana Store'));
      expect(sharedPayloads.single, contains('Toor Dal (तूर दाल): 2 kg (Limit: 5 kg)'));
      expect(sharedPayloads.single, contains('Parle-G: 3 pc (Limit: 10 pc)'));

      // Preset restock +5 kg on Toor Dal (`F13`).
      await tester.tap(
        find.byKey(ValueKey<String>('low_stock_restock_btn_${dal.id}')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('restock_preset_5000')),
      );
      await tester.pumpAndSettle();

      expect((await productRepo.getById(dal.id))!.stockQty, 7000);
      expect(await stockRepo.getStockLedgerSum(dal.id), 7000);
      expect(find.text('Toor Dal (तूर दाल)'), findsNothing);
      expect(find.text('Low Stock Alerts (1)'), findsOneWidget);

      // Custom restock on Parle-G with validation check first.
      await tester.tap(
        find.byKey(ValueKey<String>('low_stock_restock_btn_${biscuit.id}')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('restock_confirm_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enter a quantity greater than 0.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('restock_custom_qty_field')),
        '15',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('restock_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect((await productRepo.getById(biscuit.id))!.stockQty, 18);
      expect(await stockRepo.getStockLedgerSum(biscuit.id), 18);
      expect(find.text('All items are stocked'), findsOneWidget);
    },
  );
}
