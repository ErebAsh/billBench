// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/import_export/catalog_csv_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late CatalogCsvService csvService;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime(2026, 12, 27, 12, 0));
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(name: 'CSV Shop', language: 'en', pin: '1234');
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    csvService = CatalogCsvService(db: db, productRepository: productRepo);
  });

  tearDown(() async {
    await db.close();
  });

  test('exports and re-imports UTF-8 CSV losslessly including Hindi, quoted commas, and integer paise', () async {
    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal, Premium',
        localName: 'अरहर दाल',
        unit: ProductUnit.kg,
        pricePaise: 15550,
        costPaise: 13025,
        barcode: '8901112223334',
        stockQty: 2500,
        lowStockQty: 500,
      ),
    );
    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Bath Soap',
        unit: ProductUnit.piece,
        pricePaise: 3500,
        stockQty: 12,
      ),
    );

    final exported = await csvService.exportCatalog();
    expect(exported, contains('"Toor Dal, Premium",अरहर दाल,kg,155.50,130.25,8901112223334,2.5,0.5,1'));

    // Wipe products via a fresh DB and import the exact exported CSV back.
    final importDb = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(importDb.close);
    final importProductRepo = ProductRepository(db: importDb);
    final importCsv = CatalogCsvService(
      db: importDb,
      productRepository: importProductRepo,
    );

    final result = await importCsv.importCatalog('\uFEFF$exported');
    expect(result.isSuccess, isTrue);
    expect(result.importedCount, 2);

    final dal = await importProductRepo.findByBarcode('8901112223334');
    expect(dal, isNotNull);
    expect(dal!.name, 'Toor Dal, Premium');
    expect(dal.localName, 'अरहर दाल');
    expect(dal.pricePaise, 15550);
    expect(dal.costPaise, 13025);
    expect(dal.stockQty, 2500);
    expect(dal.lowStockQty, 500);
  });

  test('rejects malformed CSV rows with exact 1-based line numbers without mutating SQLite', () async {
    const badCsv = 'name,local_name,unit,price_rupees,cost_rupees,barcode,stock_qty,low_stock_qty,active\n'
        'Sugar,चीनी,kg,45.00,40.00,8900001,10,2,1\n'
        'Bad Unit Item,,dozen,50.00,,8900002,1,0,1\n'
        'Bad Price Item,,piece,-12.50,,8900003,1,0,1\n'
        'Dup Barcode Item,,piece,20.00,,8900001,2,0,1\n'
        'Missing Cols,,piece,10.00\n';

    final res = await csvService.importCatalog(badCsv);
    expect(res.isSuccess, isFalse);
    expect(res.importedCount, 0);
    expect(
      res.errors.map((CsvRowError e) => e.lineNumber),
      <int>[3, 4, 5, 6],
    );
    expect(res.errors[0].message, contains('Invalid unit'));
    expect(res.errors[1].message, contains('Invalid selling price'));
    expect(res.errors[2].message, contains('Duplicate barcode'));
    expect(res.errors[3].message, contains('Expected 9 columns'));

    // Zero partial rows persisted cleanly.
    expect(await productRepo.searchProducts(''), isEmpty);
  });

  testWidgets('SuppliersScreen renders supplier spend summaries, purchase history, and CSV error lines', (
    WidgetTester tester,
  ) async {
    final supplier = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(
        name: 'Gupta Traders',
        phone: '9876501234',
      ),
    );
    final tea = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Assam Tea 250g',
        unit: ProductUnit.piece,
        pricePaise: 12000,
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: tea.id,
        supplierId: supplier.id,
        qty: 4,
        costPaise: 9500,
      ),
    );

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          shopConfiguredProvider.overrideWithValue(true),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    navKey.currentState!.pushNamed(AppRoutes.suppliers);
    await tester.pumpAndSettle();

    expect(find.text('Gupta Traders'), findsOneWidget);
    expect(find.text('₹380.00'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey<String>('suppliers_card_${supplier.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Assam Tea 250g'), findsOneWidget);

    // Close bottom sheet and test CSV modal validation line reporting.
    Navigator.of(navKey.currentContext!).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('suppliers_csv_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('csv_text_input')),
      'name,local_name,unit,price_rupees,cost_rupees,barcode,stock_qty,low_stock_qty,active\nBroken,,bag,10,,,,,\n',
    );
    await tester.tap(find.byKey(const ValueKey<String>('csv_import_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('csv_errors_banner')), findsOneWidget);
    expect(find.textContaining('Line 2:'), findsOneWidget);
  });
}
