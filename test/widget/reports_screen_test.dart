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
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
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
  late BillRepository billRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 10, 15, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
    );
    productRepo = ProductRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'F16: AppRouter.goToReports enforces PIN gate and renders Sales Reports presets, tenders, and top items',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar (चीनी)',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 50000,
        ),
      );

      // Record yesterday ₹88.00 cash bill.
      clock.current = DateTime(2026, 12, 9, 19, 0);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 2000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 8800,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      // Record today ₹44.00 UPI bill.
      clock.current = DateTime(2026, 12, 10, 11, 30);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 1000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 4400,
          khataPaise: 0,
        ),
      );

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
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(AppRouter.goToReports(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
      expect(find.text('Required to open: Reports'), findsOneWidget);

      for (final d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Sales Reports'), findsOneWidget);
      expect(find.text('Net Finalized Sales'), findsOneWidget);
      expect(find.text('₹44.00'), findsWidgets);
      expect(find.text('1 Final Bills • 0 Cancelled'), findsOneWidget);
      expect(find.text('Sugar (चीनी)'), findsOneWidget);
      expect(find.text('1 kg'), findsOneWidget);

      // Switch to Yesterday preset -> shows ₹88.00 & 2 kg.
      await tester.tap(
        find.byKey(const ValueKey<String>('report_preset_yesterday')),
      );
      await tester.pumpAndSettle();

      expect(find.text('₹88.00'), findsWidgets);
      expect(find.text('2 kg'), findsOneWidget);

      // Switch to 7 Days -> aggregates both ₹132.00 (2 Final Bills).
      await tester.tap(
        find.byKey(const ValueKey<String>('report_preset_last7Days')),
      );
      await tester.pumpAndSettle();

      expect(find.text('₹132.00'), findsWidgets);
      expect(find.text('2 Final Bills • 0 Cancelled'), findsOneWidget);
    },
  );
}
