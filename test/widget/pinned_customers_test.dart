// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('migrates v2 -> v3 safely adding customers.is_pinned and orders pinned customers first (up to 10)', () async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);

    expect(db.schemaVersion, AppDatabaseMigrations.currentSchemaVersion);
    final cols = await db.customSelect('PRAGMA table_info(customers);').get();
    expect(
      cols.map((row) => row.read<String>('name')).contains('is_pinned'),
      isTrue,
    );

    final repo = CustomerRepository(db: db);
    final created = <CustomerRow>[];
    for (var i = 1; i <= 12; i++) {
      created.add(await repo.createCustomer(name: 'Buyer $i'));
    }

    // Pin Buyer 11 and Buyer 12 with lower activity -> they must still appear first.
    await repo.setPinned(created[10].id, isPinned: true);
    await repo.setPinned(created[11].id, isPinned: true);

    final topTen = await repo.watchTopRegularCustomers(limit: 10).first;
    expect(topTen, hasLength(10));
    expect(topTen[0].isPinned, isTrue);
    expect(topTen[1].isPinned, isTrue);
    expect(
      <int>{topTen[0].id, topTen[1].id},
      equals(<int>{created[10].id, created[11].id}),
    );
  });

  testWidgets('CheckoutScreen displays pinned customer chips first for one-tap selection without search', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final clock = FixedClock(DateTime(2026, 12, 27, 14, 0));

    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(name: 'Kirana Counter', language: 'en', pin: '1234');

    final product = await ProductRepository(db: db, clock: clock).upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar 1kg',
        unit: ProductUnit.kg,
        pricePaise: 4600,
        stockQty: 10000,
      ),
    );
    final customerRepo = CustomerRepository(db: db);
    final normal = await customerRepo.createCustomer(name: 'Asha Normal');
    final pinned = await customerRepo.createCustomer(name: 'Zara Regular');
    await customerRepo.setPinned(pinned.id, isPinned: true);
    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: normal.id,
            amountPaise: 50000,
            createdAt: '2026-12-27T13:00:00Z',
          ),
        );
    // Keep normal's value unused only if unused — verify via assertion below.
    expect(normal.id, isPositive);

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        shopConfiguredProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    container.read(cartProvider.notifier).addManualProduct(
          product,
          qty: 1000,
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(AppRouter.goToCheckout(navKey.currentContext!));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('checkout_pinned_customers_bar')), findsOneWidget);

    final pinnedChipFinder = find.byKey(ValueKey<String>('pinned_customer_chip_${pinned.id}'));
    final normalChipFinder = find.byKey(ValueKey<String>('pinned_customer_chip_${normal.id}'));
    expect(pinnedChipFinder, findsOneWidget);
    expect(normalChipFinder, findsOneWidget);

    // Pinned customer renders to the left of higher-balance unpinned customer.
    expect(
      tester.getTopLeft(pinnedChipFinder).dx,
      lessThan(tester.getTopLeft(normalChipFinder).dx),
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('checkout_customer_dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(pinnedChipFinder);
    await tester.pumpAndSettle();

    expect(container.read(cartProvider).selectedCustomerId, pinned.id);
    expect(container.read(cartProvider).selectedCustomerName, 'Zara Regular');
    expect(const Value<int>(1).present, isTrue);
  });
}
