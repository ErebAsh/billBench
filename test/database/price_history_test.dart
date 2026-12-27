// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/repositories/price_history_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:billbench/features/products/price_history_sheet.dart';
import 'package:billbench/features/products/product_form_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/import_export/catalog_csv_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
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
  late PriceHistoryRepository historyRepo;
  late CatalogCsvService csvService;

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
    historyRepo = PriceHistoryRepository(db: db, clock: clock);
    csvService = CatalogCsvService(db: db, productRepository: productRepo);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('MarginGuard pure domain math', () {
    test('evaluates healthy, zero-margin, below-cost, zero-sell, and unknown cost strictly in integer math', () {
      final unknown = MarginGuard.evaluate(sellingPaise: 5000, costPaise: null);
      expect(unknown.status, MarginStatus.unknownCost);
      expect(unknown.hasCostData, isFalse);
      expect(unknown.isBelowCost, isFalse);

      final healthy = MarginGuard.evaluate(sellingPaise: 5000, costPaise: 4000);
      expect(healthy.status, MarginStatus.healthy);
      expect(healthy.profitPerUnitPaise, 1000);
      expect(healthy.marginBps, 2000);
      expect(healthy.markupBps, 2500);
      expect(healthy.formatMarginPercent(), '+20.0%');
      expect(healthy.formatBannerMessage(), contains('+₹10.00'));

      final breakEven = MarginGuard.evaluate(sellingPaise: 4000, costPaise: 4000);
      expect(breakEven.status, MarginStatus.zeroMargin);
      expect(breakEven.isZeroMargin, isTrue);
      expect(breakEven.profitPerUnitPaise, 0);
      expect(breakEven.marginBps, 0);

      final below = MarginGuard.evaluate(sellingPaise: 3600, costPaise: 4000);
      expect(below.status, MarginStatus.belowCost);
      expect(below.isBelowCost, isTrue);
      expect(below.lossPerUnitPaise, 400);
      expect(below.marginBps, -1111);
      expect(below.formatMarginPercent(), '-11.1%');
      expect(below.formatBannerMessage(), contains('Below-cost alert'));

      final freeWithCost =
          MarginGuard.evaluate(sellingPaise: 0, costPaise: 2500);
      expect(freeWithCost.status, MarginStatus.belowCost);
      expect(freeWithCost.marginBps, -10000);
    });

    test('computes signed integer delta labels cleanly', () {
      final up = MarginGuard.computeDelta(oldPaise: 4000, newPaise: 4400);
      expect(up.isIncrease, isTrue);
      expect(up.deltaPaise, 400);
      expect(up.deltaBps, 1000);
      expect(up.formatDeltaLabel(), '+₹4.00 (+10.0%)');

      final down = MarginGuard.computeDelta(oldPaise: 4000, newPaise: 3600);
      expect(down.isDecrease, isTrue);
      expect(down.formatDeltaLabel(), '-₹4.00 (-10.0%)');

      final same = MarginGuard.computeDelta(oldPaise: 4000, newPaise: 4000);
      expect(same.isUnchanged, isTrue);
      expect(same.formatDeltaLabel(), 'No change');
    });
  });

  group('PriceHistory SQLite audit trail', () {
    test('logs price/cost edits across catalog, stock-in, and CSV while skipping non-price edits', () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          costPaise: 3800,
          barcode: '8901058001122',
          stockQty: 10000,
        ),
      );

      // Non-price update (rename + stock adjust) should NOT create duplicate audit row.
      clock.current = clock.current.add(const Duration(minutes: 5));
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: sugar.id,
          name: 'White Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          costPaise: 3800,
          barcode: '8901058001122',
          stockQty: 12000,
        ),
      );

      // Stock-in with higher wholesale cost -> records purchase_cost change.
      clock.current = clock.current.add(const Duration(minutes: 5));
      await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: sugar.id,
          qty: 5000,
          costPaise: 4100,
        ),
      );

      // Selling price lowered below ₹41.00 cost -> logs below-cost edit.
      clock.current = clock.current.add(const Duration(minutes: 5));
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: sugar.id,
          name: 'White Sugar',
          unit: ProductUnit.kg,
          pricePaise: 3900,
          costPaise: 4100,
          barcode: '8901058001122',
          stockQty: 17000,
          priceChangeReason: 'Festival loss-leader promo',
        ),
      );

      // CSV import adjusting price back up to ₹46.00 -> logs csv_import.
      clock.current = clock.current.add(const Duration(minutes: 5));
      final csvResult = await csvService.importCatalog(
        'name,local_name,unit,price_rupees,cost_rupees,barcode,stock_qty,low_stock_qty,active\n'
        'White Sugar,,kg,46.00,41.00,8901058001122,17,0,1\n',
      );
      expect(csvResult.isSuccess, isTrue);

      final history = await historyRepo.listForProduct(sugar.id);
      expect(history, hasLength(4));

      // Newest first order.
      expect(history[0].source, PriceChangeSource.csvImport);
      expect(history[0].row.oldPricePaise, 3900);
      expect(history[0].row.newPricePaise, 4600);
      expect(history[0].isBelowCost, isFalse);

      expect(history[1].source, PriceChangeSource.catalogEdit);
      expect(history[1].row.oldPricePaise, 4400);
      expect(history[1].row.newPricePaise, 3900);
      expect(history[1].row.reason, 'Festival loss-leader promo');
      expect(history[1].isBelowCost, isTrue);

      expect(history[2].source, PriceChangeSource.purchaseCost);
      expect(history[2].row.oldCostPaise, 3800);
      expect(history[2].row.newCostPaise, 4100);
      expect(history[2].didCostPriceChange, isTrue);

      expect(history[3].source, PriceChangeSource.catalogCreate);
      expect(history[3].row.oldPricePaise, isNull);
      expect(history[3].row.newPricePaise, 4400);

      final belowCostRows = await historyRepo.listBelowCostEdits();
      expect(belowCostRows, hasLength(1));
      expect(belowCostRows.single.row.newPricePaise, 3900);
    });

    test('rolls back price_history insert cleanly when product transaction fails', () async {
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          barcode: '8901719125416',
        ),
      );
      final milk = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Milk',
          unit: ProductUnit.litre,
          pricePaise: 5400,
          barcode: '8909999000111',
        ),
      );

      final initialHistory = await historyRepo.listForProduct(milk.id);
      expect(initialHistory, hasLength(1));

      await expectLater(
        productRepo.upsertProduct(
          ProductUpsertInput(
            id: milk.id,
            name: 'Milk',
            unit: ProductUnit.litre,
            pricePaise: 6000,
            barcode: '8901719125416', // collides with Parle-G
          ),
        ),
        throwsA(isA<DuplicateBarcodeFailure>()),
      );

      final afterFailure = await historyRepo.listForProduct(milk.id);
      expect(afterFailure, hasLength(1));
      expect((await productRepo.getById(milk.id))!.pricePaise, 5400);
    });
  });

  group('ProductFormScreen margin guard & PriceHistorySheet UI', () {
    testWidgets(
      'warns below cost, gates save on confirmation dialog, logs audit entry, and renders PriceHistorySheet within 360x800 bounds',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final rice = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Basmati Rice',
            unit: ProductUnit.kg,
            pricePaise: 11000,
            costPaise: 9000,
            stockQty: 15000,
          ),
        );
        clock.current = clock.current.add(const Duration(minutes: 10));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              productRepositoryProvider.overrideWithValue(productRepo),
              priceHistoryRepositoryProvider.overrideWithValue(historyRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProductFormScreen(productId: rice.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        // Positive margin banner initially shown.
        expect(
          find.byKey(const ValueKey<String>('product_margin_guard_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Margin: +₹20.00'), findsOneWidget);

        // Lower selling price below cost ₹90.00 -> live below-cost warning appears.
        await tester.enterText(
          find.byKey(const ValueKey<String>('product_price_field')),
          '82.00',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Below-cost alert'), findsOneWidget);

        // Tap Save -> confirmation dialog appears; cancel leaves DB unchanged.
        await tester.tap(
          find.byKey(const ValueKey<String>('product_form_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('below_cost_confirm_dialog')),
          findsOneWidget,
        );
        expectMinimumTouchTargets(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('below_cost_cancel_btn')),
        );
        await tester.pumpAndSettle();
        expect((await productRepo.getById(rice.id))!.pricePaise, 11000);

        // Open Price History sheet from edit form before saving lower price.
        final historyBtnFinder = find.byKey(
          const ValueKey<String>('product_form_price_history_btn'),
        );
        await tester.ensureVisible(historyBtnFinder);
        await tester.tap(historyBtnFinder);
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(find.textContaining('Opening Sell: ₹110.00'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('price_history_close_btn')),
        );
        await tester.pumpAndSettle();

        // Tap Save again -> confirm below-cost save with reason -> persists edit & history row.
        await tester.tap(
          find.byKey(const ValueKey<String>('product_form_save_btn')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('below_cost_reason_field')),
          'Near expiry clearance',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('below_cost_confirm_save_btn')),
        );
        await tester.pumpAndSettle();

        final updated = await productRepo.getById(rice.id);
        expect(updated!.pricePaise, 8200);

        final entries = await historyRepo.listForProduct(rice.id);
        expect(entries, hasLength(2));
        expect(entries.first.row.oldPricePaise, 11000);
        expect(entries.first.row.newPricePaise, 8200);
        expect(entries.first.row.reason, 'Near expiry clearance');
        expect(entries.first.isBelowCost, isTrue);

        // Verify PriceHistorySheet displays both BELOW COST badge and filter chips cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              priceHistoryRepositoryProvider.overrideWithValue(historyRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PriceHistorySheet(
                  productId: rice.id,
                  productName: updated.name,
                  unit: ProductUnit.kg,
                  currentPricePaise: updated.pricePaise,
                  currentCostPaise: updated.costPaise,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expectMinimumTouchTargets(tester);
        expect(find.text('BELOW COST'), findsOneWidget);
        expect(find.textContaining('Near expiry clearance'), findsOneWidget);

        // Switch to Cost Price filter -> only opening row with cost appears.
        await tester.tap(
          find.byKey(const ValueKey<String>('price_history_filter_costOnly')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Cost set: ₹90.00'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
