// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 16, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    productRepo = ProductRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProviderContainer> openCheckoutWithCart(WidgetTester tester) async {
    final item = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Ghee 500ml',
        unit: ProductUnit.piece,
        pricePaise: 32000,
        stockQty: 5,
      ),
    );

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(
            FixedClock(DateTime.utc(2026, 12, 10, 16, 0)),
          ),
          shopConfiguredProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: const BillingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(BillingScreen)),
    );
    container.read(cartProvider.notifier).addManualProduct(item, qty: 1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'F11: missing shop UPI ID rejects UPI payment cleanly without partial save',
    (WidgetTester tester) async {
      await shopRepo.saveInitialSetup(
        name: 'Sharma Kirana',
        language: 'en',
        pin: '1234',
      );
      await openCheckoutWithCart(tester);

      await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_upi')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('checkout_error_banner')), findsOneWidget);
      expect(find.textContaining('Add your shop UPI ID'), findsOneWidget);
      expect(await db.select(db.bills).get(), isEmpty);
    },
  );

  testWidgets(
    'F11 & ADR-009: UpiQrDialog renders NPCI upi://pay QR, aborts save on Cancel, and persists on Payment Received',
    (WidgetTester tester) async {
      await shopRepo.saveInitialSetup(
        name: 'Sharma Kirana',
        language: 'en',
        pin: '1234',
        upiId: 'sharma.kirana@upi',
      );
      final container = await openCheckoutWithCart(tester);

      await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_upi')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Show UPI QR & Complete'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('upi_qr_dialog')), findsOneWidget);
      expect(find.text('Amount: ₹320.00'), findsOneWidget);

      final qrWidget = tester.widget<BarcodeWidget>(
        find.byKey(const ValueKey<String>('upi_qr_barcode')),
      );
      expect(
        utf8.decode(qrWidget.data),
        'upi://pay?pa=sharma.kirana%40upi&pn=Sharma%20Kirana&am=320.00&cu=INR&tn=Bill%20Payment',
      );

      final confirmBtn = find.byKey(const ValueKey<String>('upi_qr_confirm_btn'));
      expect(
        tester.getSize(confirmBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      // Cancel leaves DB empty & cart intact.
      await tester.tap(find.byKey(const ValueKey<String>('upi_qr_cancel_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('upi_qr_dialog')), findsNothing);
      expect(await db.select(db.bills).get(), isEmpty);
      expect(container.read(cartProvider).isEmpty, isFalse);

      // Re-open QR dialog and confirm receipt -> saves bill & navigates to Bill #BB-1001.
      await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
      await tester.pumpAndSettle();
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Bill #BB-1001'), findsOneWidget);
      expect(container.read(cartProvider).isEmpty, isTrue);

      final saved = await billRepo.getBillDetail(1);
      expect(saved?.upiPaise, 32000);
      expect(saved?.cashPaise, 0);
    },
  );
}
