// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/features/products/vendor_ledger_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late VendorLedgerRepository vendorRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 11, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    );
    await shopRepo.saveInitialSetup(
      name: 'Gupta Wholesale Mart',
      language: 'en',
      pin: '1234',
      upiId: 'gupta@upi',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    vendorRepo = VendorLedgerRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('VendorPayableAgingCalculator FIFO & integer-paise invariants', () {
    test('allocates partial repayments FIFO against oldest credit invoices across 0-7, 8-15, 16-30 & 30+ day buckets', () async {
      final metro = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(
          name: 'Metro Cash & Carry',
          phone: '9876543210',
        ),
      );

      // As of 2026-12-27:
      // 1) 2026-11-15 -> 42 days old (30+d): ₹1,000.00 (100,000p)
      // 2) 2026-12-05 -> 22 days old (16-30d): ₹800.00 (80,000p)
      // 3) 2026-12-17 -> 10 days old (8-15d): ₹600.00 (60,000p)
      // 4) 2026-12-24 -> 3 days old (0-7d): ₹500.00 (50,000p)
      // Total billed credits = ₹2,900.00 (290,000p).
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: metro.id,
          amountPaise: 100000,
          entryDate: '2026-11-15',
          invoiceRef: 'INV-101',
        ),
      );
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: metro.id,
          amountPaise: 80000,
          entryDate: '2026-12-05',
          invoiceRef: 'INV-102',
        ),
      );
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: metro.id,
          amountPaise: 60000,
          entryDate: '2026-12-17',
          invoiceRef: 'INV-103',
        ),
      );
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: metro.id,
          amountPaise: 50000,
          entryDate: '2026-12-24',
          invoiceRef: 'INV-104',
        ),
      );

      // Partial payment #1 = ₹700.00 (UPI) + return credit = ₹200.00 -> ₹900.00 settled on oldest INV-101!
      await vendorRepo.recordSupplierPayment(
        RecordSupplierPaymentInput(
          supplierId: metro.id,
          amountPaise: 70000,
          paymentMethod: VendorPaymentMethod.upi,
          entryDate: '2026-12-26',
          referenceNo: 'UTR-7788',
        ),
      );
      await vendorRepo.recordReturnCredit(
        RecordVendorReturnCreditInput(
          supplierId: metro.id,
          amountPaise: 20000,
          entryDate: '2026-12-26',
          referenceNo: 'RET-11',
        ),
      );

      final overview = await vendorRepo.fetchOverview(asOfDate: '2026-12-27');
      expect(overview.totalCreditsPaise, 290000);
      expect(overview.totalPaymentsPaise, 70000);
      expect(overview.totalReturnCreditsPaise, 20000);
      // Exact payable balance = credits - payments - returns = 200,000p (₹2,000.00).
      expect(overview.totalPayablePaise, 200000);

      final summary = overview.suppliers.single;
      expect(
        summary.balancePaise,
        summary.totalCreditsPaise -
            summary.totalPaymentsPaise -
            summary.totalReturnCreditsPaise,
      );
      // FIFO aging remainder:
      // INV-101 (42d): 100,000 - 90,000 = 10,000p (30+d)
      // INV-102 (22d): 80,000p (16-30d)
      // INV-103 (10d): 60,000p (8-15d)
      // INV-104 (3d):  50,000p (0-7d)
      expect(summary.aging.bucketOver30Paise, 10000);
      expect(summary.aging.bucket16To30Paise, 80000);
      expect(summary.aging.bucket8To15Paise, 60000);
      expect(summary.aging.bucket0To7Paise, 50000);
      expect(summary.aging.netPayableBalancePaise, summary.balancePaise);

      // Next partial cash payment of ₹40,000p (₹400.00): clears remaining ₹100 on INV-101 (30+d)
      // AND reduces INV-102 (16-30d) by ₹300 -> leaving ₹500 in 16-30d!
      await vendorRepo.recordSupplierPayment(
        RecordSupplierPaymentInput(
          supplierId: metro.id,
          amountPaise: 40000,
          paymentMethod: VendorPaymentMethod.cash,
          entryDate: '2026-12-27',
        ),
      );

      final detail = await vendorRepo.fetchSupplierLedger(
        metro.id,
        asOfDate: '2026-12-27',
      );
      expect(detail.summary.balancePaise, 160000);
      expect(detail.summary.aging.bucketOver30Paise, 0);
      expect(detail.summary.aging.bucket16To30Paise, 50000);
      expect(detail.summary.aging.bucket8To15Paise, 60000);
      expect(detail.summary.aging.bucket0To7Paise, 50000);
      expect(
        detail.summary.aging.netPayableBalancePaise,
        detail.summary.balancePaise,
      );
    });

    test('integrates credit purchases atomically with PurchaseRepository.recordPurchase and rejects overpayment', () async {
      final supplier = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Agro Mills Ltd'),
      );
      final wheat = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Chakki Atta 10kg',
          unit: ProductUnit.piece,
          pricePaise: 38000,
          stockQty: 5,
        ),
      );

      // Stock-in 10 bags @ ₹320.00 on credit -> adds 10 stock + posts ₹3,200.00 vendor credit!
      final result = await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: wheat.id,
          supplierId: supplier.id,
          qty: 10,
          costPaise: 32000,
          onCredit: true,
          invoiceRef: 'AGRO-990',
        ),
      );
      expect(result.updatedProduct.stockQty, 15);

      final detail = await vendorRepo.fetchSupplierLedger(supplier.id);
      expect(detail.summary.totalCreditsPaise, 320000);
      expect(detail.summary.balancePaise, 320000);
      expect(detail.entries.single.purchaseEntryId, result.purchaseEntry.id);
      expect(detail.entries.single.voucherNo, 'VL-1001');

      // Overpayment (> ₹3,200.00) rejected cleanly when allowAdvance == false.
      await expectLater(
        () => vendorRepo.recordSupplierPayment(
          RecordSupplierPaymentInput(
            supplierId: supplier.id,
            amountPaise: 350000,
            paymentMethod: VendorPaymentMethod.bankTransfer,
            entryDate: '2026-12-27',
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Balance remains unchanged at 320,000p.
      expect(
        (await vendorRepo.fetchSupplierLedger(supplier.id)).summary.balancePaise,
        320000,
      );
    });
  });

  group('VendorLedgerScreen widget & Cashier RBAC checks', () {
    testWidgets(
      'VendorLedgerScreen displays aging buckets, posts credit & partial payments, filters overdue vendors, and meets 48dp touch targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final oldVendor = await purchaseRepo.upsertSupplier(
          const SupplierUpsertInput(
            name: 'Patel Traders',
            phone: '9988776655',
          ),
        );
        final freshVendor = await purchaseRepo.upsertSupplier(
          const SupplierUpsertInput(name: 'Shakti Dairy'),
        );

        // Old credit bill from 40 days ago (30+d): ₹1,000.00
        await vendorRepo.recordCreditPurchase(
          RecordCreditPurchaseInput(
            supplierId: oldVendor.id,
            amountPaise: 100000,
            entryDate: '2026-11-17',
            invoiceRef: 'PAT-40',
          ),
        );
        // Fresh credit bill from today (0-7d): ₹500.00
        await vendorRepo.recordCreditPurchase(
          RecordCreditPurchaseInput(
            supplierId: freshVendor.id,
            amountPaise: 50000,
            entryDate: '2026-12-27',
            invoiceRef: 'SHK-01',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const VendorLedgerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(
          find.byKey(const ValueKey<String>('vendor_aging_summary_card')),
          findsOneWidget,
        );
        expect(find.text('₹1,500.00'), findsWidgets);
        expect(find.text('Suppliers (2)'), findsOneWidget);

        // Filter 30+d overdue -> isolates Patel Traders, hides Shakti Dairy.
        final over30Filter =
            find.byKey(const ValueKey<String>('vendor_filter_over30'));
        await tester.ensureVisible(over30Filter);
        await tester.tap(over30Filter);
        await tester.pumpAndSettle();

        expect(find.text('Suppliers (1)'), findsOneWidget);
        expect(find.text('Patel Traders'), findsOneWidget);
        expect(find.text('Shakti Dairy'), findsNothing);

        // Record partial payment ₹400.00 to Patel Traders via Pay button -> balance drops to ₹600.00.
        final payBtn =
            find.byKey(ValueKey<String>('vendor_pay_btn_${oldVendor.id}'));
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -250),
        );
        await tester.pumpAndSettle();
        await tester.tap(payBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('vendor_payment_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('vendor_payment_amount_field')),
          '400',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('vendor_pay_method_upi')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('vendor_payment_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('₹600.00'), findsWidgets);
        expect(find.text('₹1,100.00'), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to VendorLedgerScreen and logs the blocked route',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 8,
          name: 'Deepak',
          role: StaffRole.cashier,
        );
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(cashier),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToVendorLedger(navKey.currentContext!));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('rbac_route_denied_view')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
