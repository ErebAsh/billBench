// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/features/billing/checkout_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/khata/customer_ledger_screen.dart';
import 'package:billbench/features/khata/khata_aging_screen.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'KhataAgingScreen shows exact aging bucket totals and opens Hindi/English recovery reminder',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 31, 12, 0));

      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      ).saveInitialSetup(
        name: 'Shakti Kirana',
        language: 'hi',
        upiId: 'shakti@upi',
        pin: '1234',
      );

      final customerRepo = CustomerRepository(db: db);
      final c1 = await customerRepo.createCustomer(
        name: 'Mohan Overdue',
        phone: '9876543210',
        creditLimitPaise: 50000,
      );
      final c2 = await customerRepo.createCustomer(
        name: 'Sita Recent',
        creditLimitPaise: 50000,
      );

      // Mohan: ₹200 at 70 days old + ₹100 at 20 days old
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: c1.id,
              amountPaise: 20000,
              createdAt: '2026-10-22T10:00:00Z',
            ),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: c1.id,
              amountPaise: 10000,
              createdAt: '2026-12-11T10:00:00Z',
            ),
          );
      // Sita: ₹150 at 2 days old
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: c2.id,
              amountPaise: 15000,
              createdAt: '2026-12-29T10:00:00Z',
            ),
          );

      String? sharedReminder;
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            khataSlipShareProvider.overrideWithValue(
              (String text, {String? subject}) async {
                sharedReminder = text;
              },
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: KhataAgingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('aging_total_receivables_text')),
        findsOneWidget,
      );
      expect(find.text('₹450.00'), findsOneWidget);
      expect(find.text('₹150.00'), findsWidgets); // 0–7d
      expect(find.text('₹100.00'), findsWidgets); // 8–30d
      expect(find.text('₹200.00'), findsWidgets); // 61+d

      final reminderBtn = find.byKey(
        ValueKey<String>('aging_reminder_btn_${c1.id}'),
      );
      await tester.ensureVisible(reminderBtn);
      await tester.pumpAndSettle();
      await tester.tap(reminderBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('reminder_overdue_badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('reminder_preview_text')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('reminder_send_share_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedReminder, isNotNull);
      expect(sharedReminder, contains('70 दिनों'));
    },
  );

  testWidgets(
    'CheckoutScreen enforces Manager PIN override on Cashier/hard-limit Khata extension and logs SHA-256 audit entry',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 31, 12, 0));
      final hasher = PinHasher(iterations: 100);

      await ShopRepository(db: db, pinHasher: hasher).saveInitialSetup(
        name: 'Audit Mart',
        language: 'en',
        pin: '1111',
      );

      final staffRepo = StaffRepository(
        db: db,
        pinHasher: hasher,
        clock: clock,
      );
      final managerRow = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Priya Manager',
          role: StaffRole.manager,
          pin: '9999',
        ),
      );
      final cashierRow = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Raju Cashier',
          role: StaffRole.cashier,
          pin: '2222',
        ),
      );
      final cashierActor = StaffRepository.toActor(cashierRow);

      final product = await ProductRepository(db: db, clock: clock).upsertProduct(
        const ProductUpsertInput(
          name: 'Ghee 1L',
          unit: ProductUnit.piece,
          pricePaise: 50000, // ₹500
          stockQty: 5,
        ),
      );
      final customer = await CustomerRepository(db: db).createCustomer(
        name: 'Deepak Credit',
        creditLimitPaise: 30000, // ₹300 limit
      );

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(clock),
          shopConfiguredProvider.overrideWithValue(true),
          pinHasherProvider.overrideWithValue(hasher),
        ],
      );
      addTearDown(container.dispose);

      container.read(activeStaffProvider.notifier).signIn(cashierActor);
      container.read(cartProvider.notifier).addManualProduct(product, qty: 1);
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

      await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_khata')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.pumpAndSettle();

      // Must open ManagerOverrideDialog (not soft AlertDialog).
      expect(
        find.byKey(const ValueKey<String>('manager_override_dialog')),
        findsOneWidget,
      );

      // Cashier PIN (2222) is rejected.
      await tester.enterText(
        find.byKey(const ValueKey<String>('manager_override_pin_field')),
        '2222',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('manager_override_approve_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('manager_override_error_text')),
        findsOneWidget,
      );
      expect(await db.select(db.bills).get(), isEmpty);

      // Manager PIN (9999) approves & saves bill.
      await tester.enterText(
        find.byKey(const ValueKey<String>('manager_override_pin_field')),
        '9999',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('manager_override_reason_field')),
        'Regular festival buyer',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('manager_override_approve_btn')),
      );
      await tester.pumpAndSettle();

      final bills = await db.select(db.bills).get();
      expect(bills, hasLength(1));
      expect(bills.single.totalPaise, 50000);

      final auditService = AuditChainService(db: db, clock: clock);
      final chain = await auditService.verifyChain();
      expect(chain.isValid, isTrue);
      final events = await db.select(db.securityAuditLog).get();
      expect(
        events.any(
          (SecurityAuditLogRow row) =>
              row.entityType == 'khata' &&
              row.payloadJson.contains('khata_limit_override') &&
              row.payloadJson.contains(managerRow.name),
        ),
        isTrue,
      );
    },
  );
}
