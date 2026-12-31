// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:billbench/features/billing/checkout_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/khata/customer_ledger_screen.dart';
import 'package:billbench/features/settings/loyalty_settings_screen.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'LoyaltySettingsScreen saves integer-paise loyalty configuration',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 10, 0));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LoyaltySettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('loyalty_enabled_switch')));
      await tester.pump();

      await tester.enterText(
        find.byKey(const ValueKey<String>('loyalty_points_per_step_input')),
        '5',
      );
      final expiryField = find.byKey(
        const ValueKey<String>('loyalty_expiry_days_input'),
      );
      await tester.scrollUntilVisible(
        expiryField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(expiryField, '45');

      await tester.tap(
        find.byKey(const ValueKey<String>('loyalty_settings_save_btn')),
      );
      await tester.pumpAndSettle();

      final saved = await LoyaltyRepository(db: db, clock: clock).getConfig();
      expect(saved.enabled, isTrue);
      expect(saved.earnPointsPerStep, 5);
      expect(saved.expiryDays, 45);
    },
  );

  testWidgets(
    'CustomerLedgerScreen displays loyalty points & store credit wallet and CheckoutScreen redeems both',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 10, 0));

      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      ).saveInitialSetup(name: 'Kirana Wallet', language: 'en', pin: '1234');

      final customer = await CustomerRepository(db: db).createCustomer(
        name: 'Anita',
        phone: '9876543210',
      );
      final product = await ProductRepository(db: db, clock: clock).upsertProduct(
        const ProductUpsertInput(
          name: 'Cooking Oil 1L',
          unit: ProductUnit.piece,
          pricePaise: 20000, // ₹200
          stockQty: 10,
        ),
      );

      final loyaltyRepo = LoyaltyRepository(db: db, clock: clock);
      await loyaltyRepo.saveConfig(LoyaltyPolicy.defaults(enabled: true));
      await loyaltyRepo.adjustLoyaltyPoints(
        customerId: customer.id,
        signedPoints: 25,
      );
      await loyaltyRepo.issueStoreCreditAdvance(
        customerId: customer.id,
        amountPaise: 4000, // ₹40
        method: 'cash',
      );

      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Verify CustomerLedgerScreen wallet card.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CustomerLedgerScreen(customerId: customer.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('ledger_loyalty_wallet_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ledger_loyalty_points_text')),
        findsOneWidget,
      );
      expect(find.text('25 pts'), findsOneWidget);
      expect(find.text('₹40.00'), findsOneWidget);

      // 2. Verify CheckoutScreen redeems 25 pts (₹25) + ₹40 store credit + ₹135 cash = ₹200.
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
            qty: 1,
          );
      container.read(cartProvider.notifier).selectCustomer(
            customer.id,
            customerName: customer.name,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const CheckoutScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('checkout_loyalty_card')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_loyalty_pts_input')),
        '25',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_store_credit_input')),
        '40.00',
      );
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.pumpAndSettle();

      final walletAfter = await loyaltyRepo.getCustomerWallet(customer.id);
      expect(walletAfter, isNotNull);
      // Earned 1 pt on ₹135 cash spend (step ₹100) after redeeming 25 pts -> 1 pt left.
      expect(walletAfter!.pointsBalance, 1);
      expect(walletAfter.storeCreditPaise, 0);
    },
  );
}
