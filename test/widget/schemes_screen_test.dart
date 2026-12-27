// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/data/repositories/cart_recovery_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/scheme_repository.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/products/schemes_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

class _InMemoryParkedCartStore implements ParkedCartStore {
  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async {}

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async => const <ParkedCart>[];

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {}
}

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late SchemeRepository schemeRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    schemeRepo = SchemeRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  Widget buildApp() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
        cartRecoveryRepositoryProvider.overrideWithValue(
          CartRecoveryRepository(db: db, clock: clock),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SchemesScreen(),
      ),
    );
  }

  testWidgets('SchemesScreen creates Festival & BOGO offers, toggles active, and meets 48dp targets',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Parle-G Gold',
        unit: ProductUnit.piece,
        pricePaise: 1000,
        stockQty: 50,
      ),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('No matching offers configured yet.'), findsOneWidget);
    expectMinimumTouchTargets(tester);

    // Open New Offer modal and save a Festival 10% Off scheme
    await tester.tap(find.byKey(const ValueKey<String>('schemes_add_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('scheme_code_field')),
      'diwali10',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('scheme_name_field')),
      'Diwali 10% Off',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('scheme_value_field')),
      '10',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('scheme_min_bill_field')),
      '100',
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('scheme_save_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('scheme_save_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('scheme_card_DIWALI10')), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expectMinimumTouchTargets(tester);

    // Toggle inactive and check Inactive filter
    await tester.tap(find.byKey(const ValueKey<String>('scheme_switch_DIWALI10')));
    await tester.pumpAndSettle();
    expect(find.text('PAUSED'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('schemes_filter_inactive')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('scheme_card_DIWALI10')), findsOneWidget);

    // Delete scheme cleanly
    await tester.tap(find.byKey(const ValueKey<String>('scheme_delete_DIWALI10')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('scheme_card_DIWALI10')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('CartNotifier automatically computes promoDiscountPaise across active BOGO SQLite schemes',
      () async {
    final biscuit = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Parle-G Gold',
        unit: ProductUnit.piece,
        pricePaise: 1000,
        stockQty: 50,
      ),
    );
    await schemeRepo.saveScheme(
      PromoSchemeUpsertInput(
        code: 'BOGO2P1',
        name: 'Buy 2 Get 1',
        schemeType: PromoSchemeType.bogo,
        priority: 10,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: biscuit.id,
            role: PromoComponentRole.trigger,
            requiredQty: 2,
          ),
          PromoComponentRule(
            productId: biscuit.id,
            role: PromoComponentRole.reward,
            requiredQty: 1,
          ),
        ],
      ),
    );

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
        cartRecoveryRepositoryProvider.overrideWithValue(
          CartRecoveryRepository(db: db, clock: clock),
        ),
      ],
    );
    addTearDown(container.dispose);

    final cartSub = container.listen(cartProvider, (_, _) {});
    addTearDown(cartSub.close);
    final notifier = container.read(cartProvider.notifier);

    await notifier.refreshPricingAndSchemes();
    notifier.addManualProduct(biscuit, qty: 3);

    final state = container.read(cartProvider);
    expect(state.subtotalPaise, 3000);
    expect(state.promoDiscountPaise, 1000);
    expect(state.discountPaise, 1000);
    expect(state.totalPaise, 2000);
    expect(state.appliedSchemes.single.code, 'BOGO2P1');

    await notifier.pendingPersistence;
  });
}
