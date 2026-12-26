// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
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
    productRepo = ProductRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<GlobalKey<NavigatorState>> pumpCatalogApp(WidgetTester tester) async {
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

    unawaited(AppRouter.goToProducts(navKey.currentContext!));
    await tester.pumpAndSettle();
    return navKey;
  }

  testWidgets(
    'Empty catalog shows onboarding CTA and routes to Add Product form',
    (WidgetTester tester) async {
      await pumpCatalogApp(tester);

      expect(find.text('No products added yet'), findsOneWidget);
      final ctaFinder = find.byKey(const ValueKey<String>('products_empty_add_btn'));
      expect(ctaFinder, findsOneWidget);

      final ctaSize = tester.getSize(ctaFinder);
      expect(ctaSize.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      expect(ctaSize.height, greaterThanOrEqualTo(AppTokens.primaryCtaHeight));

      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();

      expect(find.text('Add Product'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ProductsScreen supports multi-field search, filter tabs, active toggle, and edit routing',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 18500,
          lowStockQty: 5000,
          imagePath: '/nonexistent/sugar.jpg',
        ),
      );
      await productRepo.addAlias(
        productId: sugar.id,
        alias: 'cheeni',
        language: 'hi',
      );

      final biscuit = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G Gold',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          barcode: '8901719125416',
          stockQty: 3,
          lowStockQty: 10,
        ),
      );

      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Old Soap',
          unit: ProductUnit.piece,
          pricePaise: 2500,
          stockQty: 0,
          lowStockQty: 5,
          active: false,
        ),
      );

      await pumpCatalogApp(tester);

      // Verify initial All tab renders active products and exact tab counts.
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Low Stock (1)'), findsOneWidget);
      expect(find.text('Inactive (1)'), findsOneWidget);

      expect(find.text('Sugar (चीनी)'), findsOneWidget);
      expect(find.text('₹44.00/kg'), findsOneWidget);
      expect(find.text('Stock: 18.5 kg'), findsOneWidget);

      expect(find.text('Parle-G Gold'), findsOneWidget);
      expect(find.text('₹10.00/pc'), findsOneWidget);
      expect(find.text('Stock: 3 pc'), findsOneWidget);
      expect(find.text('LOW'), findsOneWidget);
      expect(find.text('EAN'), findsOneWidget);
      expect(find.text('Old Soap'), findsNothing);

      // Verify >= 48 dp touch targets across primary controls.
      for (final keyId in <String>[
        'products_add_btn',
        'products_filter_all',
        'products_filter_low_stock',
        'products_filter_inactive',
        'product_toggle_active_${sugar.id}',
        'product_toggle_active_${biscuit.id}',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Live search by alias (`cheeni`) filters to Sugar.
      await tester.enterText(
        find.byKey(const ValueKey<String>('products_search_field')),
        'cheeni',
      );
      await tester.pumpAndSettle();

      expect(find.text('Sugar (चीनी)'), findsOneWidget);
      expect(find.text('Parle-G Gold'), findsNothing);

      // Live search by barcode resolves Parle-G Gold.
      await tester.enterText(
        find.byKey(const ValueKey<String>('products_search_field')),
        '8901719125416',
      );
      await tester.pumpAndSettle();

      expect(find.text('Parle-G Gold'), findsOneWidget);
      expect(find.text('Sugar (चीनी)'), findsNothing);

      // Clear search via >= 48 dp clear icon.
      final clearBtn =
          find.byKey(const ValueKey<String>('products_search_clear_btn'));
      expect(
        tester.getSize(clearBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      expect(find.text('Sugar (चीनी)'), findsOneWidget);
      expect(find.text('Parle-G Gold'), findsOneWidget);

      // Filter by Low Stock tab.
      await tester.tap(
        find.byKey(const ValueKey<String>('products_filter_low_stock')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Parle-G Gold'), findsOneWidget);
      expect(find.text('Sugar (चीनी)'), findsNothing);

      // Switch back to All and soft-deactivate Sugar.
      await tester.tap(find.byKey(const ValueKey<String>('products_filter_all')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(ValueKey<String>('product_toggle_active_${sugar.id}')),
      );
      await tester.pumpAndSettle();

      expect(find.text('All (1)'), findsOneWidget);
      expect(find.text('Inactive (2)'), findsOneWidget);
      expect(find.text('Sugar (चीनी)'), findsNothing);

      // Switch to Inactive tab and reactivate Sugar.
      await tester.tap(
        find.byKey(const ValueKey<String>('products_filter_inactive')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sugar (चीनी)'), findsOneWidget);
      expect(find.text('Old Soap'), findsOneWidget);

      await tester.tap(
        find.byKey(ValueKey<String>('product_toggle_active_${sugar.id}')),
      );
      await tester.pumpAndSettle();

      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Inactive (1)'), findsOneWidget);

      // Tap Parle-G Gold tile in All tab to navigate to Edit Product form.
      await tester.tap(find.byKey(const ValueKey<String>('products_filter_all')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey<String>('product_tile_${biscuit.id}')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Product'), findsOneWidget);
      expect(find.text('Parle-G Gold'), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
        findsOneWidget,
      );
    },
  );
}
