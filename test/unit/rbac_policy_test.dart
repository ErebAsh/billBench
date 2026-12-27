// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/main.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/checkout_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/features/products/product_form_screen.dart';
import 'package:billbench/features/settings/staff_management_screen.dart';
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
  late StaffRepository staffRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 11, 0));
    fastHasher = PinHasher(iterations: 100);
    staffRepo = StaffRepository(db: db, pinHasher: fastHasher, clock: clock);
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('RbacPolicy pure domain permission & discount cap matrix', () {
    test('enforces Owner, Manager, Cashier presets and inactive lockout across all actions', () {
      final owner = StaffActor.roleDefaults(role: StaffRole.owner, name: 'Ravi');
      final manager =
          StaffActor.roleDefaults(role: StaffRole.manager, name: 'Meera');
      final cashier =
          StaffActor.roleDefaults(role: StaffRole.cashier, name: 'Suresh');

      for (final action in StaffAction.values) {
        expect(RbacPolicy.canPerform(owner, action).allowed, isTrue);
      }

      // Manager has void, khata, cost, prices, reports — NOT manageStaff.
      expect(RbacPolicy.canPerform(manager, StaffAction.voidBill).allowed, isTrue);
      expect(RbacPolicy.canPerform(manager, StaffAction.viewKhata).allowed, isTrue);
      expect(RbacPolicy.canPerform(manager, StaffAction.viewCost).allowed, isTrue);
      expect(RbacPolicy.canPerform(manager, StaffAction.editPrices).allowed, isTrue);
      expect(
        RbacPolicy.canPerform(manager, StaffAction.exportReports).allowed,
        isTrue,
      );
      expect(
        RbacPolicy.canPerform(manager, StaffAction.manageStaff).allowed,
        isFalse,
      );

      // Cashier has applyDiscount (up to 5%), blocked on void, khata, cost, prices, reports, manageStaff.
      expect(
        RbacPolicy.canPerform(cashier, StaffAction.applyDiscount).allowed,
        isTrue,
      );
      for (final restricted in <StaffAction>[
        StaffAction.voidBill,
        StaffAction.viewKhata,
        StaffAction.viewCost,
        StaffAction.editPrices,
        StaffAction.manageStaff,
        StaffAction.exportReports,
      ]) {
        final decision = RbacPolicy.canPerform(cashier, restricted);
        expect(decision.allowed, isFalse, reason: 'Cashier should not ${restricted.name}');
      }

      // Inactive account locks down even an Owner profile.
      final inactiveOwner = owner.copyWith(active: false);
      for (final action in StaffAction.values) {
        expect(RbacPolicy.canPerform(inactiveOwner, action).allowed, isFalse);
      }
      expect(
        () => RbacPolicy.assertAuthorized(inactiveOwner, StaffAction.viewKhata),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('enforces exact integer-paise discount caps without floating-point rounding drift', () {
      final cashier5Pct = StaffActor.roleDefaults(role: StaffRole.cashier);
      final manager25Pct = StaffActor.roleDefaults(role: StaffRole.manager);

      // ₹100.00 subtotal @ 5% cap = exact ₹5.00 (500 paise) allowed; 501 denied with override flag.
      expect(
        RbacPolicy.evaluateDiscount(
          actor: cashier5Pct,
          subtotalPaise: 10000,
          discountPaise: 500,
        ).allowed,
        isTrue,
      );
      final over5 = RbacPolicy.evaluateDiscount(
        actor: cashier5Pct,
        subtotalPaise: 10000,
        discountPaise: 501,
      );
      expect(over5.allowed, isFalse);
      expect(over5.requiresManagerOverride, isTrue);

      // Odd rupee boundary: ₹33.33 (3333 paise) * 5% = 166.65 paise -> 166 allowed, 167 denied.
      expect(
        RbacPolicy.evaluateDiscount(
          actor: cashier5Pct,
          subtotalPaise: 3333,
          discountPaise: 166,
        ).allowed,
        isTrue,
      );
      expect(
        RbacPolicy.evaluateDiscount(
          actor: cashier5Pct,
          subtotalPaise: 3333,
          discountPaise: 167,
        ).allowed,
        isFalse,
      );

      // Manager allows 25% (833 paise on 3333 -> 833 * 10000 <= 3333 * 2500), rejects 834.
      expect(
        RbacPolicy.evaluateDiscount(
          actor: manager25Pct,
          subtotalPaise: 3333,
          discountPaise: 833,
        ).allowed,
        isTrue,
      );
      expect(
        RbacPolicy.evaluateDiscount(
          actor: manager25Pct,
          subtotalPaise: 3333,
          discountPaise: 834,
        ).allowed,
        isFalse,
      );
    });

    test('blocks privilege escalation and last active Owner removal', () {
      final manager = StaffActor.roleDefaults(role: StaffRole.manager);
      expect(
        () => RbacPolicy.assertCanAssignRole(
          actor: manager,
          targetRole: StaffRole.owner,
        ),
        throwsA(isA<AuthFailure>()),
      );

      expect(
        () => RbacPolicy.assertCanDeactivateOrDemote(
          currentRole: StaffRole.owner,
          currentlyActive: true,
          nextRole: StaffRole.cashier,
          nextActive: true,
          activeOwnerCount: 1,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Succeeds cleanly when >= 2 active Owners exist.
      RbacPolicy.assertCanDeactivateOrDemote(
        currentRole: StaffRole.owner,
        currentlyActive: true,
        nextRole: StaffRole.cashier,
        nextActive: true,
        activeOwnerCount: 2,
      );
    });
  });

  group('StaffRepository SQLite v12 & PBKDF2 PIN auth', () {
    test('persists salted PIN hashes, prevents non-owner creation, and authenticates active staff', () async {
      final ownerRow = await staffRepo.ensureDefaultOwnerIfEmpty(
        name: 'Shop Owner',
        pin: '1234',
      );
      expect(ownerRow.pinHash, startsWith('pbkdf2-sha256\$'));
      expect(ownerRow.pinHash, isNot(contains('1234')));

      final ownerActor = StaffRepository.toActor(ownerRow);
      final cashierRow = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Suresh Cashier',
          role: StaffRole.cashier,
          pin: '5678',
        ),
        actingActor: ownerActor,
      );

      // Verify PIN authentication & inactive lockout.
      final authed = await staffRepo.verifyStaffPin(
        staffId: cashierRow.id,
        pin: '5678',
      );
      expect(authed, isNotNull);
      expect(authed!.role, StaffRole.cashier);
      expect(authed.maxDiscountBps, 500);

      expect(
        await staffRepo.verifyStaffPin(staffId: cashierRow.id, pin: '0000'),
        isNull,
      );

      // Non-Owner actor cannot create or edit profiles.
      await expectLater(
        staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Rogue Owner',
            role: StaffRole.owner,
            pin: '9999',
          ),
          actingActor: authed,
        ),
        throwsA(isA<AuthFailure>()),
      );

      // Last active Owner cannot be deactivated.
      await expectLater(
        staffRepo.upsertStaff(
          StaffUpsertInput(
            id: ownerRow.id,
            name: ownerRow.name,
            role: StaffRole.owner,
            active: false,
          ),
          actingActor: ownerActor,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Deactivating Cashier prevents login.
      await staffRepo.upsertStaff(
        StaffUpsertInput(
          id: cashierRow.id,
          name: cashierRow.name,
          role: StaffRole.cashier,
          active: false,
        ),
        actingActor: ownerActor,
      );
      expect(
        await staffRepo.verifyStaffPin(staffId: cashierRow.id, pin: '5678'),
        isNull,
      );
    });
  });

  group('RBAC UI enforcement across StaffManagement, Checkout, ProductForm, BillDetail & Router', () {
    testWidgets(
      'StaffManagementScreen creates Cashier, switches active staff by PIN, and locks non-Owner editing',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await staffRepo.ensureDefaultOwnerIfEmpty(
          name: 'Ravi Owner',
          pin: '1234',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinHasherProvider.overrideWithValue(fastHasher),
              staffRepositoryProvider.overrideWithValue(staffRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const StaffManagementScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(find.byKey(const ValueKey<String>('staff_add_btn')), findsOneWidget);

        // Owner creates Cashier with 10% custom discount cap.
        await tester.tap(find.byKey(const ValueKey<String>('staff_add_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('staff_editor_name_field')),
          'Kiran Cashier',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('staff_editor_discount_field')),
          '10',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('staff_editor_pin_field')),
          '2468',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('staff_editor_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Kiran Cashier'), findsOneWidget);
        expect(find.textContaining('Max discount: 10%'), findsOneWidget);

        // Switch active counter user to Kiran Cashier via PIN.
        await tester.tap(find.byKey(const ValueKey<String>('staff_switch_btn')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('staff_switch_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kiran Cashier (Cashier)').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('staff_switch_pin_field')),
          '2468',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('staff_switch_confirm_btn')),
        );
        await tester.pumpAndSettle();

        // Cashier session is now active -> management banner shown, Add CTA hidden.
        expect(
          find.byKey(const ValueKey<String>('staff_manage_restricted_banner')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey<String>('staff_add_btn')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Cashier role enforces 5% Checkout discount cap, hides ProductForm cost, blocks BillDetail void & Khata route',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar Pack',
            unit: ProductUnit.kg,
            pricePaise: 10000,
            costPaise: 8200,
            stockQty: 10000,
          ),
        );

        final billSummary = await billRepo.saveBill(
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
            cashPaise: 10000,
            upiPaise: 0,
            khataPaise: 0,
            customerId: null,
          ),
        );

        final cashierActor = StaffActor.roleDefaults(
          id: 99,
          name: 'Suresh',
          role: StaffRole.cashier,
        );

        // 1. CheckoutScreen rejects 10% discount (₹10 on ₹100) for Cashier (5% cap).
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              effectiveStaffActorProvider.overrideWithValue(cashierActor),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: _CartSeedHost(
                product: sugar,
                child: const CheckoutScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('checkout_discount_input')),
          '10.00',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('discount cap is 5%'), findsWidgets);

        // Within 5% cap (₹5.00) clears the error.
        await tester.enterText(
          find.byKey(const ValueKey<String>('checkout_discount_input')),
          '5.00',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('discount cap is 5%'), findsNothing);

        // 2. ProductFormScreen hides wholesale cost & locks price edit for Cashier.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              effectiveStaffActorProvider.overrideWithValue(cashierActor),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProductFormScreen(productId: sugar.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('product_cost_field')), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('product_cost_hidden_notice')),
          findsOneWidget,
        );
        expect(find.textContaining('Locked (Cashier)'), findsOneWidget);

        // 3. BillDetailScreen blocks Cashier void attempt with RBAC dialog.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinHasherProvider.overrideWithValue(fastHasher),
              billRepositoryProvider.overrideWithValue(billRepo),
              effectiveStaffActorProvider.overrideWithValue(cashierActor),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: BillDetailScreen(billId: billSummary.bill.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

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
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_cancel_btn')),
        );
        await tester.pumpAndSettle();

        // 4. AppRouter blocks Khata navigation for Cashier and shows access-restricted screen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(cashierActor),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToKhataList(navKey.currentContext!));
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

class _CartSeedHost extends ConsumerStatefulWidget {
  const _CartSeedHost({
    required this.product,
    required this.child,
  });

  final ProductRow product;
  final Widget child;

  @override
  ConsumerState<_CartSeedHost> createState() => _CartSeedHostState();
}

class _CartSeedHostState extends ConsumerState<_CartSeedHost> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(cartProvider.notifier).addManualProduct(
            widget.product,
            qty: 1000,
          );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
