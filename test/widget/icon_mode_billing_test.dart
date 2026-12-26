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
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SpyTtsDriver implements CounterTtsDriver {
  final List<String> spoken = <String>[];

  @override
  Future<void> setLanguage(String localeTag) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stop() async {}
}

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
    clock = FixedClock(DateTime(2026, 12, 14, 16, 0));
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
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'F19: IconModeBillingView supports picture grid filtering, visual weight & rupee coin selectors, guided TTS prompts, and multi-item checkout',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 50000,
        ),
      );
      final atta = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Atta',
          unit: ProductUnit.kg,
          pricePaise: 4000,
          stockQty: 50000,
        ),
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G Biscuit',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          stockQty: 100,
        ),
      );

      final spyTts = _SpyTtsDriver();
      final navKey = GlobalKey<NavigatorState>();
      late CounterTtsService ttsService;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            shopConfiguredProvider.overrideWithValue(true),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            counterTtsServiceProvider.overrideWith((Ref ref) {
              ttsService = CounterTtsService(
                driver: spyTts,
                isEnabled: () => ref.read(ttsSettingsProvider).enabled,
                resolveSpeechRate: () =>
                    ref.read(ttsSettingsProvider).speechRate,
                resolveLanguage: () => ref.read(appLocaleProvider).languageCode,
              );
              ref.onDispose(() => unawaited(ttsService.disposeService()));
              return ttsService;
            }),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate to BillingScreen in standard mode, then enable Icon Mode + Spoken Tally (TTS) via UI
      unawaited(AppRouter.goToBilling(navKey.currentContext!));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('billing_icon_mode_toggle_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('billing_tts_toggle_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('icon_mode_grid')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('icon_tile_${sugar.id}')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('icon_tile_${atta.id}')), findsOneWidget);

      // Filter by Salt & Sugar category -> shows Sugar only, then back to All
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('icon_cat_sugarSalt')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('icon_cat_sugarSalt')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey<String>('icon_tile_${sugar.id}')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('icon_tile_${atta.id}')), findsNothing);

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('icon_cat_all')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('icon_cat_all')));
      await tester.pumpAndSettle();

      // Step 1 & 2: Tap Sugar tile -> guided TTS prompt -> select visual 500 g
      await tester.tap(find.byKey(ValueKey<String>('icon_tile_${sugar.id}')));
      await tester.pumpAndSettle();

      expect(
        spyTts.spoken,
        contains('Sugar selected, choose weight or rupees'),
      );

      await tester.tap(find.byKey(const ValueKey<String>('icon_qty_500')));
      await tester.pumpAndSettle();

      expect(
        spyTts.spoken.last,
        'Sugar, 500 gram, 22 rupees, bill total 22 rupees',
      );

      // Tap Atta tile -> select ₹20 visual rupee note (500 g = ₹20.00)
      await tester.tap(find.byKey(ValueKey<String>('icon_tile_${atta.id}')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('icon_budget_2000')));
      await tester.pumpAndSettle();

      expect(find.textContaining('₹42.00'), findsWidgets);

      // Step 3: Proceed to Checkout & complete Cash bill
      await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('₹42.00'), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.pumpAndSettle();

      final latestBills = await billRepo.db.select(billRepo.db.bills).get();
      expect(latestBills.length, 1);
      expect(latestBills.first.totalPaise, 4200);
    },
  );
}
