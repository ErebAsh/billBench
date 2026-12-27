// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/manager_override_dialog.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/l10n/l10n.dart';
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
  late PinHasher fastHasher;
  late ShopRepository shopRepo;
  late StaffRepository staffRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 11, 30));
    fastHasher = PinHasher(iterations: 100);
    shopRepo = ShopRepository(db: db, pinHasher: fastHasher);
    staffRepo = StaffRepository(db: db, pinHasher: fastHasher, clock: clock);
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      staffRepository: staffRepo,
    );

    await shopRepo.saveInitialSetup(
      name: 'Gupta General Store',
      language: 'en',
      pin: '1234',
    );
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('ManagerOverrideVerifier unit matrix', () {
    test('rejects Cashier & inactive profiles, honors Manager 25% cap, and escalates 40% to Owner', () {
      final owner = StaffActor.roleDefaults(id: 1, name: 'Ravi', role: StaffRole.owner);
      final manager =
          StaffActor.roleDefaults(id: 2, name: 'Meera', role: StaffRole.manager);
      final cashier =
          StaffActor.roleDefaults(id: 3, name: 'Suresh', role: StaffRole.cashier);

      final req20 = ManagerOverrideRequest(
        action: ManagerOverrideAction.highDiscount,
        requestedBy: cashier,
        subtotalPaise: 10000,
        discountPaise: 2000,
      );

      // Cashier PIN rejected for override.
      final cashierDecision = ManagerOverrideVerifier.verifyApprover(
        candidate: cashier,
        request: req20,
      );
      expect(cashierDecision.allowed, isFalse);
      expect(cashierDecision.denialReason, contains('Cashier'));

      // Inactive manager rejected.
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: manager.copyWith(active: false),
          request: req20,
        ).allowed,
        isFalse,
      );

      // Manager approves 20% (within 25% cap).
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: manager,
          request: req20,
        ).allowed,
        isTrue,
      );

      // 40% exceeds Manager 25% cap -> rejected for Manager, allowed for Owner.
      final req40 = ManagerOverrideRequest(
        action: ManagerOverrideAction.highDiscount,
        requestedBy: cashier,
        subtotalPaise: 10000,
        discountPaise: 4000,
      );
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: manager,
          request: req40,
        ).allowed,
        isFalse,
      );
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: owner,
          request: req40,
        ).allowed,
        isTrue,
      );

      // Void action rejects Cashier and accepts Manager & Owner.
      final voidReq = ManagerOverrideRequest(
        action: ManagerOverrideAction.voidBill,
        requestedBy: cashier,
        billNo: 'BB-1001',
      );
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: cashier,
          request: voidReq,
        ).allowed,
        isFalse,
      );
      expect(
        ManagerOverrideVerifier.verifyApprover(
          candidate: manager,
          request: voidReq,
        ).allowed,
        isTrue,
      );
    });
  });

  group('Phase 124 ManagerOverrideDialog Widget & DB E2E Flows', () {
    testWidgets(
      'CheckoutScreen high-discount override rejects Cashier PIN, approves Manager PIN, and re-prompts Owner above Manager cap',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ownerRow = await staffRepo.ensureDefaultOwnerIfEmpty(
          name: 'Ravi Owner',
          pin: '1234',
        );
        final ownerActor = StaffRepository.toActor(ownerRow);
        final managerRow = await staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Meera Manager',
            role: StaffRole.manager,
            pin: '4321',
          ),
          actingActor: ownerActor,
        );
        final cashierRow = await staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Suresh Cashier',
            role: StaffRole.cashier,
            pin: '5678',
          ),
          actingActor: ownerActor,
        );
        final cashierActor = StaffRepository.toActor(cashierRow);

        final oil = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Groundnut Oil',
            unit: ProductUnit.piece,
            pricePaise: 10000,
            stockQty: 20,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinHasherProvider.overrideWithValue(fastHasher),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              staffRepositoryProvider.overrideWithValue(staffRepo),
              billRepositoryProvider.overrideWithValue(billRepo),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(cashierActor),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              onGenerateRoute: AppRouter.onGenerateRoute,
              home: const BillingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );
        container.read(cartProvider.notifier).addManualProduct(oil, qty: 1);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
        await tester.pumpAndSettle();

        // Enter ₹20.00 discount on ₹100.00 subtotal (20% > Cashier 5% limit).
        await tester.enterText(
          find.byKey(const ValueKey<String>('checkout_discount_input')),
          '20.00',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('discount cap is 5%'), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('checkout_override_btn')),
          findsOneWidget,
        );

        // Open Manager Override Dialog and test Cashier PIN rejection first.
        await tester.tap(
          find.byKey(const ValueKey<String>('checkout_override_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('manager_override_dialog')),
          findsOneWidget,
        );
        expectMinimumTouchTargets(tester);

        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '5678',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('manager_override_error_text')),
          findsOneWidget,
        );
        expect(find.textContaining('Cashier'), findsWidgets);

        // Approve 20% discount with Manager PIN (4321).
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '4321',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_reason_field')),
          'Combo clearance',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('checkout_override_approved_badge')),
          findsOneWidget,
        );
        expect(find.text('Override approved by Meera Manager'), findsOneWidget);
        expect(find.text('Complete Bill • ₹80.00'), findsOneWidget);

        // Escalate discount to ₹40.00 (40% > Manager 25% cap) -> invalidates prior approval.
        await tester.enterText(
          find.byKey(const ValueKey<String>('checkout_discount_input')),
          '40.00',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('checkout_override_btn')),
          findsOneWidget,
        );

        // Tapping Complete Bill auto-opens override dialog. Manager PIN must fail @ 40%.
        await tester.tap(
          find.byKey(const ValueKey<String>('checkout_complete_btn')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '4321',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('25%'), findsWidgets);

        // Owner PIN (1234) approves 40% discount and completes checkout cleanly.
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '1234',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_reason_field')),
          'Owner VIP discount',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();

        final bills = await db.select(db.bills).get();
        expect(bills, hasLength(1));
        expect(bills.single.discountPaise, 4000);
        expect(bills.single.totalPaise, 6000);

        final events = await db.select(db.eventLog).get();
        final finalizeEvent =
            events.firstWhere((e) => e.eventType == 'bill.finalized');
        expect(finalizeEvent.payloadJson, contains('Owner VIP discount'));
        expect(finalizeEvent.payloadJson, contains('${ownerRow.id}'));
        expect(managerRow.id, greaterThan(0));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'BillDetailScreen & BillRepository void override rejects Cashier PIN and accepts Manager PIN',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ownerRow = await staffRepo.ensureDefaultOwnerIfEmpty(
          name: 'Ravi Owner',
          pin: '1234',
        );
        final ownerActor = StaffRepository.toActor(ownerRow);
        final managerRow = await staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Meera Manager',
            role: StaffRole.manager,
            pin: '4321',
          ),
          actingActor: ownerActor,
        );
        final cashierRow = await staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Suresh Cashier',
            role: StaffRole.cashier,
            pin: '5678',
          ),
          actingActor: ownerActor,
        );

        final dal = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Toor Dal',
            unit: ProductUnit.piece,
            pricePaise: 12000,
            stockQty: 10,
          ),
        );

        final savedBill = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: dal.id,
                nameSnapshot: dal.name,
                unit: ProductUnit.piece,
                unitPricePaise: 12000,
                qty: 2,
              ),
            ],
            discountPaise: 0,
            cashPaise: 24000,
            upiPaise: 0,
            khataPaise: 0,
            customerId: null,
          ),
        );

        // Repository boundary also enforces RBAC: Cashier PIN rejected directly.
        await expectLater(
          billRepo.cancelBill(billId: savedBill.bill.id, pin: '5678'),
          throwsA(isA<AuthFailure>()),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinHasherProvider.overrideWithValue(fastHasher),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              staffRepositoryProvider.overrideWithValue(staffRepo),
              billRepositoryProvider.overrideWithValue(billRepo),
              effectiveStaffActorProvider.overrideWithValue(
                StaffRepository.toActor(cashierRow),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: BillDetailScreen(billId: savedBill.bill.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        await tester.tap(find.byKey(const ValueKey<String>('bill_cancel_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('manager_override_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('bill_cancel_pin_dialog')),
          findsNothing,
        );

        // Cashier PIN rejected in void override modal.
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '5678',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Cashier'), findsWidgets);

        // Manager PIN (4321) succeeds and cancels bill cleanly.
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '4321',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_reason_field')),
          'Wrong item billed',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('bill_cancel_summary_dialog')),
          findsOneWidget,
        );
        final updatedBill = await billRepo.getBillDetail(savedBill.bill.id);
        expect(updatedBill!.isCancelled, isTrue);
        expect((await productRepo.getById(dal.id))!.stockQty, 10);

        final cancelEvents = (await db.select(db.eventLog).get())
            .where((e) => e.eventType == 'bill.cancelled')
            .toList();
        expect(cancelEvents, hasLength(1));
        expect(cancelEvents.single.payloadJson, contains('${managerRow.id}'));
        expect(cancelEvents.single.payloadJson, contains('Wrong item billed'));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
