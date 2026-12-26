// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/features/products/product_form_screen.dart';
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
  late FixedClock clock;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 10, 0));
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Gupta General Store',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<GlobalKey<NavigatorState>> pumpStockInHost(
    WidgetTester tester, {
    StockInArgs? args,
    ProductBarcodeScanner? scannerOverride,
    bool startOnProducts = false,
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
          appClockProvider.overrideWithValue(clock),
          shopConfiguredProvider.overrideWithValue(true),
          if (scannerOverride != null)
            productBarcodeScannerProvider.overrideWithValue(scannerOverride),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    if (startOnProducts) {
      unawaited(AppRouter.goToProducts(navKey.currentContext!));
    } else {
      unawaited(AppRouter.goToStockIn(navKey.currentContext!, args: args));
    }
    await tester.pumpAndSettle();
    return navKey;
  }

  testWidgets('scans existing barcode, prefills product/cost, creates supplier, and updates stock & ledger', (
    WidgetTester tester,
  ) async {
    final dal = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal 1kg',
        unit: ProductUnit.kg,
        pricePaise: 15500,
        costPaise: 13200,
        barcode: '8901234567890',
        stockQty: 5000,
      ),
    );

    await pumpStockInHost(
      tester,
      scannerOverride: (_) async => '8901234567890',
    );

    expect(find.byKey(const ValueKey<String>('stock_in_empty_prompt')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('stock_in_scan_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('stock_in_selected_name')), findsOneWidget);
    expect(find.text('Toor Dal 1kg'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey<String>('stock_in_cost_input'))).controller?.text,
      '132.00',
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_qty_input')),
      '10',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_cost_input')),
      '135.50',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_expiry_input')),
      '2027-08-15',
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('stock_in_supplier_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('stock_in_supplier_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('supplier_picker_new_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('supplier_picker_name_input')),
      'Metro Wholesale',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('supplier_picker_phone_input')),
      '9876543210',
    );
    await tester.tap(find.byKey(const ValueKey<String>('supplier_picker_save_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Metro Wholesale'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('stock_in_save_btn')));
    await tester.pumpAndSettle();

    final updated = await productRepo.getById(dal.id);
    expect(updated!.stockQty, 15000);
    expect(updated.costPaise, 13550);
    expect(await stockRepo.getStockLedgerSum(dal.id), 15000);

    final purchases = await db.select(db.purchaseEntries).get();
    expect(purchases, hasLength(1));
    expect(purchases.single.qty, 10000);
    expect(purchases.single.costPaise, 13550);
    expect(purchases.single.expiryDate, '2027-08-15');
    expect(find.textContaining('Exp 2027-08-15'), findsOneWidget);
  });

  testWidgets('unknown barcode prompts ProductForm prefilled and selects created product on return', (
    WidgetTester tester,
  ) async {
    await pumpStockInHost(
      tester,
      scannerOverride: (_) async => '8909998887771',
    );

    await tester.tap(find.byKey(const ValueKey<String>('stock_in_scan_btn')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('stock_in_unknown_barcode_banner')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('stock_in_create_product_btn')),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextFormField>(find.byKey(const ValueKey<String>('product_barcode_field'))).controller?.text,
      '8909998887771',
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('product_name_field')),
      'Biscuit Family Pack',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('product_price_field')),
      '40',
    );
    await tester.tap(find.byKey(const ValueKey<String>('product_unit_piece')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('product_form_save_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('stock_in_selected_name')), findsOneWidget);
    expect(find.text('Biscuit Family Pack'), findsOneWidget);
  });

  testWidgets('supports search lookup, quick qty bump, validation error, and launch from ProductsScreen', (
    WidgetTester tester,
  ) async {
    final soap = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Bath Soap',
        unit: ProductUnit.piece,
        pricePaise: 3500,
        stockQty: 4,
      ),
    );

    await pumpStockInHost(tester, startOnProducts: true);

    await tester.tap(find.byKey(const ValueKey<String>('products_stock_in_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_search_input')),
      'Bath',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ValueKey<String>('stock_in_search_item_${soap.id}')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('+5 pc'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey<String>('stock_in_qty_input'))).controller?.text,
      '6',
    );

    // Reject invalid calendar date cleanly before saving.
    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_cost_input')),
      '28',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_expiry_input')),
      '2026-02-30',
    );
    await tester.tap(find.byKey(const ValueKey<String>('stock_in_save_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('stock_in_error_banner')), findsOneWidget);
    expect(await db.select(db.purchaseEntries).get(), isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey<String>('stock_in_expiry_input')),
      '',
    );
    await tester.tap(find.byKey(const ValueKey<String>('stock_in_save_btn')));
    await tester.pumpAndSettle();

    final updated = await productRepo.getById(soap.id);
    expect(updated!.stockQty, 10);
    expect(updated.costPaise, 2800);
  });
}
