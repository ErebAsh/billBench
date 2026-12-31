// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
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
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late BillRepository billRepo;
  late StockRepository stockRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 28, 10, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Gupta Kirana Mart',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    stockRepo = StockRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'Phase 161: ReorderPlannerScreen excludes stockout days, groups by supplier, enforces budget ceiling, and shares PO text',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Seed suppliers.
      final dairySupplier = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(
          name: 'Mother Dairy Depot',
          phone: '9988776655',
        ),
      );
      final grocerySupplier = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(
          name: 'Mahajan Grains',
          phone: '9123456789',
        ),
      );

      // 1. Milk Pack: sells 4/day when stocked, runs out cleanly to 0 stock for last 3 days.
      final milk = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Full Cream Milk',
          unit: ProductUnit.piece,
          pricePaise: 3300,
          costPaise: 2800,
          stockQty: 0,
          lowStockQty: 6,
        ),
      );
      clock.current = DateTime(2026, 12, 18, 9, 0);
      await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: milk.id,
          supplierId: dairySupplier.id,
          qty: 20,
          costPaise: 2800,
        ),
      );
      // Sell 4 pc/day from Dec 20..Dec 24 (exhausting all 20 pc).
      for (var d = 20; d <= 24; d++) {
        clock.current = DateTime(2026, 12, d, 11, 0);
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: milk.id,
                nameSnapshot: milk.name,
                unit: ProductUnit.piece,
                unitPricePaise: milk.pricePaise,
                qty: 4,
              ),
            ],
            discountPaise: 0,
            cashPaise: 4 * milk.pricePaise,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );
      }

      // 2. Basmati Rice: heavy cost item from second supplier so budget cap defers it.
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 12000,
          costPaise: 10000,
          stockQty: 0,
          lowStockQty: 5000,
        ),
      );
      clock.current = DateTime(2026, 12, 15, 9, 0);
      await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: rice.id,
          supplierId: grocerySupplier.id,
          qty: 30000,
          costPaise: 10000,
        ),
      );
      for (var d = 20; d <= 27; d++) {
        clock.current = DateTime(2026, 12, d, 17, 0);
        final qtySold = d == 27 ? 9000 : 3000;
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.kg,
                unitPricePaise: rice.pricePaise,
                qty: qtySold,
              ),
            ],
            discountPaise: 0,
            cashPaise: (qtySold * rice.pricePaise) ~/ 1000,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );
      }

      // 3. Whole Cardamom: stagnant item with plenty of stock.
      await stockRepo.adjustStock(
        productId: (await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Green Cardamom',
            unit: ProductUnit.kg,
            pricePaise: 180000,
            costPaise: 140000,
            stockQty: 0,
            lowStockQty: 500,
          ),
        ))
            .id,
        qtyDelta: 2000,
        reason: StockAdjustmentReason.opening,
      );

      clock.current = DateTime(2026, 12, 28, 10, 0);
      final sharedPayloads = <String>[];
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            pinVerifierProvider.overrideWithValue(
              (String pin) => shopRepo.verifyPin(pin),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            lowStockShareProvider.overrideWithValue(
              (String text) async => sharedPayloads.add(text),
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate via Reports quick action & unlock PIN gate.
      unawaited(AppRouter.goToReorderPlanner(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
      expect(find.text('Required to open: Smart Reorder Planner'), findsOneWidget);
      for (final d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Smart Reorder Planner'), findsOneWidget);
      expect(find.text('Mahajan Grains'), findsOneWidget);
      expect(find.text('Basmati Rice'), findsOneWidget);
      expect(find.textContaining('stockout skipped'), findsWidgets);

      final dairyShareFinder = find.byKey(
        ValueKey<String>('reorder_share_supplier_${dairySupplier.id}'),
      );
      await tester.scrollUntilVisible(
        dairyShareFinder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mother Dairy Depot'), findsOneWidget);
      expect(find.text('Full Cream Milk'), findsOneWidget);

      // Apply ₹2,000 budget ceiling preset and verify cap breakdown is shown cleanly.
      final budget2kBtn = find.byKey(
        const ValueKey<String>('reorder_budget_preset_2000'),
      );
      await tester.ensureVisible(budget2kBtn);
      await tester.tap(budget2kBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('reorder_budget_breakdown_text')),
        findsOneWidget,
      );
      expect(find.textContaining('Cap ₹2,000.00'), findsOneWidget);

      // Share supplier group order via OS share seam (Mother Dairy fits ₹2,000 cap).
      await tester.scrollUntilVisible(
        dairyShareFinder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(dairyShareFinder);
      await tester.pumpAndSettle();

      expect(sharedPayloads, hasLength(1));
      expect(sharedPayloads.single, contains('Gupta Kirana Mart — Restock Order'));
      expect(sharedPayloads.single, contains('Mother Dairy Depot'));
      expect(sharedPayloads.single, contains('Full Cream Milk'));

      // Toggle to All SKUs tab and verify stagnant Cardamom appears too.
      final allSkusTab = find.byKey(const ValueKey<String>('reorder_view_allSkus'));
      await tester.ensureVisible(allSkusTab);
      await tester.tap(allSkusTab);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Green Cardamom'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Green Cardamom'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
