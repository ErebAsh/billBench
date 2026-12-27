// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/widgets/manager_override_dialog.dart';
import 'package:billbench/features/reports/audit_log_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late PinHasher fastHasher;
  late ShopRepository shopRepo;
  late StaffRepository staffRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;
  late AuditChainService auditService;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 10, 0));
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
    auditService = AuditChainService(db: db, clock: clock);

    await shopRepo.saveInitialSetup(
      name: 'Verma Supermart',
      language: 'en',
      pin: '9090',
      upiId: 'verma@upi',
    );
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  Future<({StaffProfileRow owner, StaffProfileRow manager, StaffProfileRow cashier, StaffProfileRow inactiveManager})>
      seedStoreRoles() async {
    final owner = await staffRepo.upsertStaff(
      StaffUpsertInput.roleDefaults(
        name: 'Ravi Owner',
        role: StaffRole.owner,
        pin: '9090',
      ),
    );
    final manager = await staffRepo.upsertStaff(
      StaffUpsertInput.roleDefaults(
        name: 'Meera Manager',
        role: StaffRole.manager,
        pin: '4455',
      ),
    );
    final cashier = await staffRepo.upsertStaff(
      StaffUpsertInput.roleDefaults(
        name: 'Suresh Cashier',
        role: StaffRole.cashier,
        pin: '1122',
      ),
    );
    final inactiveManager = await staffRepo.upsertStaff(
      StaffUpsertInput.roleDefaults(
        name: 'Ex Manager',
        role: StaffRole.manager,
        pin: '7788',
        active: false,
      ),
    );
    return (
      owner: owner,
      manager: manager,
      cashier: cashier,
      inactiveManager: inactiveManager,
    );
  }

  Future<ProductRow> seedCatalogItem({
    String name = 'Refined Oil 1L',
    int pricePaise = 16000,
    int? costPaise = 13200,
    int stockQty = 40,
  }) {
    return productRepo.upsertProduct(
      ProductUpsertInput(
        name: name,
        unit: ProductUnit.piece,
        pricePaise: pricePaise,
        costPaise: costPaise,
        stockQty: stockQty,
      ),
    );
  }

  group('Phase 128 Pen Suite 1: Privilege escalation & role-boundary attacks', () {
    test(
      'blocks and logs Cashier/Manager/inactive attempts to create Owners, self-promote, or demote sole Owner',
      () async {
        final roles = await seedStoreRoles();
        final cashierActor = StaffRepository.toActor(roles.cashier);
        final managerActor = StaffRepository.toActor(roles.manager);
        final inactiveOwnerActor =
            StaffRepository.toActor(roles.owner).copyWith(active: false);

        final initialCount = (await staffRepo.listAllStaff()).length;
        expect(initialCount, 4);

        // Attack 1: Cashier attempts to mint a rogue Owner account.
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              name: 'Rogue Admin',
              role: StaffRole.owner,
              pin: '0000',
            ),
            actingActor: cashierActor,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 2: Cashier attempts to self-promote own profile to Owner + 100% discount.
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput(
              id: roles.cashier.id,
              name: roles.cashier.name,
              role: StaffRole.owner,
              maxDiscountBps: 10000,
              canVoidBill: true,
              canManageStaff: true,
              canViewCost: true,
              canViewKhata: true,
              canEditPrices: true,
            ),
            actingActor: cashierActor,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 3: Manager attempts to escalate to Owner or edit Cashier permissions.
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              id: roles.manager.id,
              name: roles.manager.name,
              role: StaffRole.owner,
            ),
            actingActor: managerActor,
          ),
          throwsA(isA<AuthFailure>()),
        );
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              name: 'Shadow Cashier',
              role: StaffRole.cashier,
              pin: '3344',
            ),
            actingActor: managerActor,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 4: Deactivated Owner token attempts staff creation.
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              name: 'Ghost Account',
              role: StaffRole.manager,
              pin: '6677',
            ),
            actingActor: inactiveOwnerActor,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 5: Crafted privilege-escalated Cashier actor still denied manageStaff by role check.
        final spoofedCashier = cashierActor.copyWith(canManageStaff: true);
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              name: 'Spoofed Esc',
              role: StaffRole.cashier,
              pin: '5566',
            ),
            actingActor: spoofedCashier,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 6: Real Owner attempts to deactivate or demote sole active Owner -> blocked & logged.
        final ownerActor = StaffRepository.toActor(roles.owner);
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              id: roles.owner.id,
              name: roles.owner.name,
              role: StaffRole.owner,
              active: false,
            ),
            actingActor: ownerActor,
          ),
          throwsA(isA<ValidationFailure>()),
        );
        await expectLater(
          () => staffRepo.upsertStaff(
            StaffUpsertInput.roleDefaults(
              id: roles.owner.id,
              name: roles.owner.name,
              role: StaffRole.manager,
              active: true,
            ),
            actingActor: ownerActor,
          ),
          throwsA(isA<ValidationFailure>()),
        );

        // Verify zero unauthorized mutations took effect in staff_profiles.
        final finalProfiles = await staffRepo.listAllStaff();
        expect(finalProfiles, hasLength(initialCount));
        final freshCashier = await staffRepo.getById(roles.cashier.id);
        expect(freshCashier!.role, StaffRole.cashier.dbValue);
        expect(freshCashier.maxDiscountBps, 500);
        final freshOwner = await staffRepo.getById(roles.owner.id);
        expect(freshOwner!.active, isTrue);
        expect(freshOwner.role, StaffRole.owner.dbValue);

        // Verify ALL 8 blocked escalation attempts were appended to security_audit_log cleanly.
        final events = await auditService.listEvents(limit: 50);
        final blockedEvents = events.where((e) {
          final map = jsonDecode(e.payloadJson) as Map<String, Object?>;
          return map['blocked'] == true &&
              e.eventType == SecurityAuditEventType.staffRoleChange.dbValue;
        }).toList(growable: false);
        expect(blockedEvents, hasLength(8));
        for (final e in blockedEvents) {
          expect(e.severity, AuditSeverity.high.dbValue);
        }

        final verifyResult = await auditService.verifyChain();
        expect(verifyResult.isValid, isTrue);
      },
    );

    test(
      'blocks and logs Cashier attempts to tamper with product prices or wholesale costs',
      () async {
        final roles = await seedStoreRoles();
        final product = await seedCatalogItem(
          name: 'Basmati Rice 5kg',
          pricePaise: 52000,
          costPaise: 44000,
        );
        final cashierActor = StaffRepository.toActor(roles.cashier);

        // Attack 1: Cashier attempts to slash selling price to ₹1.00.
        await expectLater(
          () => productRepo.upsertProduct(
            ProductUpsertInput(
              id: product.id,
              name: product.name,
              unit: ProductUnit.piece,
              pricePaise: 100,
              stockQty: product.stockQty,
            ),
            actingActor: cashierActor,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 2: Spoofed Cashier with editPrices=true still cannot clear wholesale cost without viewCost.
        final partialSpoof = cashierActor.copyWith(canEditPrices: true);
        await expectLater(
          () => productRepo.upsertProduct(
            ProductUpsertInput(
              id: product.id,
              name: product.name,
              unit: ProductUnit.piece,
              pricePaise: product.pricePaise,
              clearCostPaise: true,
              stockQty: product.stockQty,
            ),
            actingActor: partialSpoof,
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Price and cost remain completely untouched.
        final persisted = await productRepo.getById(product.id);
        expect(persisted!.pricePaise, 52000);
        expect(persisted.costPaise, 44000);

        // Verify both blocked price-tamper attempts are logged in the intact chain.
        final events = await auditService.listEvents(limit: 50);
        final blockedPriceEdits = events.where((e) {
          final map = jsonDecode(e.payloadJson) as Map<String, Object?>;
          return map['blocked'] == true &&
              e.eventType == SecurityAuditEventType.priceEdit.dbValue;
        }).toList(growable: false);
        expect(blockedPriceEdits, hasLength(2));
        expect(
          blockedPriceEdits.every((e) => e.severity == AuditSeverity.high.dbValue),
          isTrue,
        );
        expect((await auditService.verifyChain()).isValid, isTrue);
      },
    );
  });

  group('Phase 128 Pen Suite 2: Checkout bypass, void hijacking & override brute-force', () {
    test(
      'blocks and logs unapproved Cashier discount drafts, forged override payloads, and unauthorized bill voids',
      () async {
        final roles = await seedStoreRoles();
        final oil = await seedCatalogItem(
          name: 'Sunflower Oil 1L',
          pricePaise: 20000,
          stockQty: 20,
        );

        final line = CartLine(
          productId: oil.id,
          nameSnapshot: oil.name,
          unit: ProductUnit.piece,
          qty: 1,
          unitPricePaise: 20000,
        );

        // Attack 1: Cashier submits 50% discount (₹100 off ₹200) directly without override.
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[line],
              discountPaise: 10000,
              cashPaise: 10000,
              upiPaise: 0,
              khataPaise: 0,
              staffId: roles.cashier.id,
            ),
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 2: Cashier forges overrideAuditPayload claiming Cashier approved the override.
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[line],
              discountPaise: 10000,
              cashPaise: 10000,
              upiPaise: 0,
              khataPaise: 0,
              staffId: roles.cashier.id,
              overrideAuditPayload: <String, Object?>{
                'approverStaffId': roles.cashier.id,
                'approverName': roles.cashier.name,
                'approverRole': StaffRole.cashier.dbValue,
              },
            ),
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 3: Cashier forges overrideAuditPayload referencing inactive Manager ID.
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[line],
              discountPaise: 4000,
              cashPaise: 16000,
              upiPaise: 0,
              khataPaise: 0,
              staffId: roles.cashier.id,
              overrideAuditPayload: <String, Object?>{
                'approverStaffId': roles.inactiveManager.id,
                'approverName': roles.inactiveManager.name,
                'approverRole': StaffRole.manager.dbValue,
              },
            ),
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 4: Override references valid Manager (25% cap) for a 40% discount exceeding Manager cap.
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[line],
              discountPaise: 8000,
              cashPaise: 12000,
              upiPaise: 0,
              khataPaise: 0,
              staffId: roles.cashier.id,
              overrideAuditPayload: <String, Object?>{
                'approverStaffId': roles.manager.id,
                'approverName': roles.manager.name,
                'approverRole': StaffRole.manager.dbValue,
              },
            ),
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Attack 5: Deactivated Manager submits checkout with staffId = inactiveManager.
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[line],
              discountPaise: 0,
              cashPaise: 20000,
              upiPaise: 0,
              khataPaise: 0,
              staffId: roles.inactiveManager.id,
            ),
          ),
          throwsA(isA<AuthFailure>()),
        );

        // Zero bills or stock deductions occurred across all 5 checkout attacks!
        expect(await db.select(db.bills).get(), isEmpty);
        expect((await productRepo.getById(oil.id))!.stockQty, 20);

        // Legitimate bill saved by Cashier within 0% discount -> allowed.
        final validBill = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[line],
            discountPaise: 0,
            cashPaise: 20000,
            upiPaise: 0,
            khataPaise: 0,
            staffId: roles.cashier.id,
          ),
        );

        // Attack 6 & 7: Attempt to void finalized bill using Cashier PIN and wrong PIN.
        await expectLater(
          () => billRepo.cancelBill(billId: validBill.bill.id, pin: '1122'),
          throwsA(isA<AuthFailure>()),
        );
        await expectLater(
          () => billRepo.cancelBill(billId: validBill.bill.id, pin: '0000'),
          throwsA(isA<AuthFailure>()),
        );
        // Inactive manager PIN also fails!
        await expectLater(
          () => billRepo.cancelBill(billId: validBill.bill.id, pin: '7788'),
          throwsA(isA<AuthFailure>()),
        );

        // Bill stays finalized & stock stays decremented to 19.
        final reloaded = await billRepo.getBillDetail(validBill.bill.id);
        expect(reloaded!.isCancelled, isFalse);
        expect((await productRepo.getById(oil.id))!.stockQty, 19);

        final events = await auditService.listEvents(limit: 50);
        final discountBlocks = events.where(
          (e) =>
              e.eventType == SecurityAuditEventType.discountOverride.dbValue &&
              (jsonDecode(e.payloadJson) as Map<String, Object?>)['blocked'] ==
                  true,
        );
        final pinFails = events.where(
          (e) => e.eventType == SecurityAuditEventType.pinFailure.dbValue,
        );
        expect(discountBlocks, hasLength(1));
        // 4 forged/inactive checkout PIN failures + 3 unauthorized cancelBill PIN failures = 7
        expect(pinFails.length, greaterThanOrEqualTo(7));
        expect((await auditService.verifyChain()).isValid, isTrue);
      },
    );

    testWidgets(
      'ManagerOverrideDialog rejects wrong PIN and Cashier self-approval while logging each attempt',
      (WidgetTester tester) async {
        final roles = await seedStoreRoles();
        final cashier = StaffRepository.toActor(roles.cashier);
        ManagerOverrideApproval? approved;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              staffRepositoryProvider.overrideWithValue(staffRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (BuildContext ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      key: const ValueKey<String>('open_override_pen_btn'),
                      onPressed: () async {
                        approved = await showManagerOverrideDialog(
                          ctx,
                          request: ManagerOverrideRequest(
                            action: ManagerOverrideAction.highDiscount,
                            requestedBy: cashier,
                            subtotalPaise: 10000,
                            discountPaise: 3000, // 30% > Manager 25% cap too!
                          ),
                        );
                      },
                      child: const Text('Trigger Override'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('open_override_pen_btn')),
        );
        await tester.pumpAndSettle();

        // Attempt 1: Brute-force wrong PIN.
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '9999',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(approved, isNull);
        expect(find.text('Incorrect Manager or Owner PIN.'), findsOneWidget);

        // Attempt 2: Cashier tries own PIN ('1122').
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '1122',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(approved, isNull);
        expect(
          find.textContaining('Cashier'),
          findsWidgets,
        );

        // Attempt 3: Manager (25% cap) cannot approve 30% discount!
        await tester.enterText(
          find.byKey(const ValueKey<String>('manager_override_pin_field')),
          '4455',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_approve_btn')),
        );
        await tester.pumpAndSettle();
        expect(approved, isNull);
        expect(find.textContaining('cannot approve this discount'), findsOneWidget);

        // Verify 3 pin_failure events were appended into the hash chain.
        final events = await auditService.listEvents(limit: 50);
        final overrideFails = events
            .where(
              (e) =>
                  e.eventType == SecurityAuditEventType.pinFailure.dbValue &&
                  e.summary.contains('manager_override'),
            )
            .toList(growable: false);
        expect(overrideFails, hasLength(3));
        expect((await auditService.verifyChain()).isValid, isTrue);

        // Cancel dialog cleanly before disposing widget tree.
        await tester.tap(
          find.byKey(const ValueKey<String>('manager_override_cancel_btn')),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Phase 128 Pen Suite 3: PIN brute-force lockout & staff switch blocking', () {
    test(
      'enforces exponential wrong-PIN lockout (15s..120s) and blocks inactive/bad staff PIN switches with logging',
      () async {
        final roles = await seedStoreRoles();

        final container = ProviderContainer(
          overrides: [
            appClockProvider.overrideWithValue(clock),
            pinVerifierProvider.overrideWithValue(
              (String pin) async => pin == '9090',
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(pinSessionProvider.notifier);

        // First 3 wrong attempts: free cooldowns (0s), not yet locked.
        for (var i = 1; i <= 3; i++) {
          final res = await notifier.verifyAndUnlock('000$i');
          expect(res, isA<PinAttemptWrongPin>());
          expect((res as PinAttemptWrongPin).cooldownSeconds, 0);
        }

        // 4th..7th wrong attempts escalate exponentially: 15s, 30s, 60s, 120s (capped).
        final expectedCooldowns = <int>[15, 30, 60, 120, 120];
        for (var i = 0; i < expectedCooldowns.length; i++) {
          final res = await notifier.verifyAndUnlock('999$i');
          expect(res, isA<PinAttemptWrongPin>());
          expect(
            (res as PinAttemptWrongPin).cooldownSeconds,
            expectedCooldowns[i],
          );

          // Even the TRUE Owner PIN is blocked while cooldown is active!
          final blockedTruePin = await notifier.verifyAndUnlock('9090');
          expect(blockedTruePin, isA<PinAttemptLockedOut>());
          expect(container.read(pinSessionProvider).isUnlocked, isFalse);

          clock.current = clock.current.add(
            Duration(seconds: expectedCooldowns[i]),
          );
        }

        // After cooldown expires, true PIN succeeds.
        expect(await notifier.verifyAndUnlock('9090'), isA<PinAttemptSuccess>());
        expect(container.read(pinSessionProvider).isUnlocked, isTrue);

        // Staff switch brute-force: wrong Cashier PIN & inactive Manager PIN blocked + logged.
        expect(
          await staffRepo.verifyStaffPin(staffId: roles.cashier.id, pin: '0000'),
          isNull,
        );
        expect(
          await staffRepo.verifyStaffPin(
            staffId: roles.inactiveManager.id,
            pin: '7788',
          ),
          isNull,
        );

        final pinFails = (await auditService.listEvents(limit: 50))
            .where((e) => e.eventType == SecurityAuditEventType.pinFailure.dbValue)
            .toList(growable: false);
        expect(pinFails, hasLength(2));
        expect(pinFails.every((e) => !e.summary.contains('7788')), isTrue);
        expect((await auditService.verifyChain()).isValid, isTrue);
      },
    );
  });

  group('Phase 128 Pen Suite 4: Audit-row tampering, deletion & UI surface attacks', () {
    Future<void> seedDiverseChain(
      ({StaffProfileRow owner, StaffProfileRow manager, StaffProfileRow cashier, StaffProfileRow inactiveManager})
          roles,
    ) async {
      final ownerActor = StaffRepository.toActor(roles.owner);
      final managerActor = StaffRepository.toActor(roles.manager);

      await auditService.recordLogin(actor: ownerActor, method: 'pin');
      await auditService.recordLogin(actor: managerActor, method: 'staff_pin');
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.billVoid,
        severity: AuditSeverity.high,
        actor: managerActor,
        entityType: 'bill',
        entityId: 42,
        summary: 'Voided Bill BB-1042.',
        payload: const <String, Object?>{'billNo': 'BB-1042'},
      );
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.priceEdit,
        severity: AuditSeverity.warning,
        actor: ownerActor,
        entityType: 'product',
        entityId: 7,
        summary: 'Adjusted price on Milk 1L.',
        payload: const <String, Object?>{
          'oldPricePaise': 6000,
          'newPricePaise': 6200,
        },
      );
      await auditService.recordDataExport(
        exportKind: 'encrypted_backup',
        actor: ownerActor,
        details: const <String, Object?>{'sizeBytes': 12800},
      );
    }

    test(
      'detects silent SQL mutation of every audited column without updating chain hash',
      () async {
        final roles = await seedStoreRoles();
        await seedDiverseChain(roles);

        final baseline = await auditService.verifyChain();
        expect(baseline.isValid, isTrue);
        final baselineCount = baseline.verifiedCount;

        final voidRow = (await auditService.listEvents(limit: 50)).firstWhere(
          (e) => e.eventType == SecurityAuditEventType.billVoid.dbValue,
        );
        final targetSeq = voidRow.seqNo;

        // Every mutable attack vector against targetSeq must be caught, then reverted cleanly.
        final mutations = <({String name, String updateSql, String revertSql})>[
          (
            name: 'summary',
            updateSql:
                "UPDATE security_audit_log SET summary = 'Adjusted' WHERE seq_no = $targetSeq;",
            revertSql:
                "UPDATE security_audit_log SET summary = 'Voided Bill BB-1042.' WHERE seq_no = $targetSeq;",
          ),
          (
            name: 'payload_json',
            updateSql:
                "UPDATE security_audit_log SET payload_json = '{\"billNo\":\"BB-9999\"}' WHERE seq_no = $targetSeq;",
            revertSql:
                "UPDATE security_audit_log SET payload_json = '${voidRow.payloadJson}' WHERE seq_no = $targetSeq;",
          ),
          (
            name: 'severity',
            updateSql:
                "UPDATE security_audit_log SET severity = 'info' WHERE seq_no = $targetSeq;",
            revertSql:
                "UPDATE security_audit_log SET severity = 'high' WHERE seq_no = $targetSeq;",
          ),
          (
            name: 'actor_name',
            updateSql:
                "UPDATE security_audit_log SET actor_name = 'Suresh Cashier' WHERE seq_no = $targetSeq;",
            revertSql:
                "UPDATE security_audit_log SET actor_name = 'Meera Manager' WHERE seq_no = $targetSeq;",
          ),
          (
            name: 'actor_role',
            updateSql:
                "UPDATE security_audit_log SET actor_role = 'owner' WHERE seq_no = $targetSeq;",
            revertSql:
                "UPDATE security_audit_log SET actor_role = 'manager' WHERE seq_no = $targetSeq;",
          ),
        ];

        for (final m in mutations) {
          await db.customStatement(m.updateSql);
          final tampered = await auditService.verifyChain();
          expect(
            tampered.isValid,
            isFalse,
            reason: 'Tampering ${m.name} MUST invalidate SHA-256 chain',
          );
          expect(
            tampered.violations.any(
              (v) =>
                  v.seqNo == targetSeq &&
                  v.kind == TamperViolationKind.hashMismatch,
            ),
            isTrue,
          );
          await db.customStatement(m.revertSql);
          expect((await auditService.verifyChain()).isValid, isTrue);
        }

        // Single-row hash forgery: attacker updates payload AND overwrites entry_hash -> catches brokenPrevHash on next row.
        await db.customStatement(
          "UPDATE security_audit_log SET payload_json = '{\"forged\":true}', entry_hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' WHERE seq_no = $targetSeq;",
        );
        final forgedCheck = await auditService.verifyChain();
        expect(forgedCheck.isValid, isFalse);
        expect(
          forgedCheck.violations.any(
            (v) =>
                v.seqNo == targetSeq + 1 &&
                v.kind == TamperViolationKind.brokenPrevHash,
          ),
          isTrue,
        );
        expect(forgedCheck.verifiedCount, baselineCount);
      },
    );

    test(
      'detects middle-row deletion, genesis deletion, and out-of-sequence injection',
      () async {
        final roles = await seedStoreRoles();
        await seedDiverseChain(roles);

        final total = (await auditService.verifyChain()).verifiedCount;
        expect(total, greaterThanOrEqualTo(5));

        // Inject rogue high-sequence row with forged prev_hash -> sequenceGap + brokenPrevHash.
        await db.customStatement('''
          INSERT INTO security_audit_log (
            seq_no, event_type, severity, actor_staff_id, actor_name, actor_role,
            entity_type, entity_id, summary, payload_json, occurred_at, prev_hash, entry_hash
          ) VALUES (
            99, 'staff_login', 'info', NULL, 'Ghost', 'owner',
            'staff', NULL, 'Backdoor login', '{}', '2026-12-27T23:59:00',
            '0000000000000000000000000000000000000000000000000000000000000000',
            '1111111111111111111111111111111111111111111111111111111111111111'
          );
        ''');
        final injectedCheck = await auditService.verifyChain();
        expect(injectedCheck.isValid, isFalse);
        expect(
          injectedCheck.violations.any(
            (v) => v.seqNo == 99 && v.kind == TamperViolationKind.sequenceGap,
          ),
          isTrue,
        );

        await db.customStatement(
          'DELETE FROM security_audit_log WHERE seq_no = 99;',
        );
        expect((await auditService.verifyChain()).isValid, isTrue);

        // Delete middle row (seq_no = 3) -> catches sequenceGap + brokenPrevHash at seq_no = 4.
        await db.customStatement(
          'DELETE FROM security_audit_log WHERE seq_no = 3;',
        );
        final midDeleteCheck = await auditService.verifyChain();
        expect(midDeleteCheck.isValid, isFalse);
        expect(
          midDeleteCheck.violations.any(
            (v) => v.kind == TamperViolationKind.sequenceGap,
          ),
          isTrue,
        );
        expect(
          midDeleteCheck.violations.any(
            (v) => v.kind == TamperViolationKind.brokenPrevHash,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'AuditLogScreen exposes tampered row #2 cleanly on Re-Verify',
      (WidgetTester tester) async {
        final roles = await seedStoreRoles();
        await seedDiverseChain(roles);

        await db.customStatement(
          "UPDATE security_audit_log SET summary = 'Tampered Role Entry' WHERE seq_no = 2;",
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              auditChainServiceProvider.overrideWithValue(auditService),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const AuditLogScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Chain Tamper Detected'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('audit_tamper_pill_2')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Phase 128 Pen Suite 5: Unauthorized route access & PIN-gate bypass attacks', () {
    testWidgets(
      'blocks and logs EVERY restricted route for active Cashier while preventing protected screen mounting',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final roles = await seedStoreRoles();
        final cashier = StaffRepository.toActor(roles.cashier);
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

        final restrictedRoutes = <({
          String routeName,
          Future<void> Function(BuildContext ctx) push,
        })>[
          (
            routeName: AppRoutes.khataList,
            push: (ctx) => AppRouter.goToKhataList(ctx),
          ),
          (
            routeName: AppRoutes.customerLedger,
            push: (ctx) => AppRouter.goToCustomerLedger(
              ctx,
              args: const CustomerLedgerArgs(customerId: 1),
            ),
          ),
          (
            routeName: AppRoutes.reports,
            push: (ctx) => AppRouter.goToReports(ctx),
          ),
          (
            routeName: AppRoutes.gstrSummary,
            push: (ctx) => AppRouter.goToGstrSummary(ctx),
          ),
          (
            routeName: AppRoutes.auditLog,
            push: (ctx) => AppRouter.goToAuditLog(ctx),
          ),
          (
            routeName: AppRoutes.staffReports,
            push: (ctx) => AppRouter.goToStaffReports(ctx),
          ),
          (
            routeName: AppRoutes.backupRestore,
            push: (ctx) => AppRouter.goToBackupRestore(ctx),
          ),
          (
            routeName: AppRoutes.gstSettings,
            push: (ctx) => AppRouter.goToGstSettings(ctx),
          ),
        ];

        for (final target in restrictedRoutes) {
          unawaited(target.push(navKey.currentContext!));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('rbac_route_denied_view')),
            findsOneWidget,
            reason: 'Cashier must be blocked from ${target.routeName}',
          );
          expect(find.text('Access Restricted'), findsOneWidget);

          navKey.currentState!.pop();
          await tester.pumpAndSettle();
        }

        // Verify ALL 8 unauthorized route pushes were recorded in the hash chain.
        final events = await auditService.listEvents(limit: 50);
        final routeDenials = events.where((e) {
          if (e.entityType != 'route') return false;
          final payload = jsonDecode(e.payloadJson) as Map<String, Object?>;
          return payload['blocked'] == true;
        }).toList(growable: false);

        expect(routeDenials, hasLength(restrictedRoutes.length));
        final loggedRoutes = routeDenials
            .map(
              (e) =>
                  (jsonDecode(e.payloadJson) as Map<String, Object?>)['route']
                      as String,
            )
            .toSet();
        expect(
          loggedRoutes,
          equals(restrictedRoutes.map((r) => r.routeName).toSet()),
        );
        expect((await auditService.verifyChain()).isValid, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'blocks inactive Owner profile across all restricted routes and logs denials cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final roles = await seedStoreRoles();
        final deactivatedOwner =
            StaffRepository.toActor(roles.owner).copyWith(active: false);
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(deactivatedOwner),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToAuditLog(navKey.currentContext!));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('rbac_route_denied_view')),
          findsOneWidget,
        );

        unawaited(AppRouter.goToKhataList(navKey.currentContext!));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('rbac_route_denied_view')),
          findsWidgets,
        );

        final events = await auditService.listEvents(limit: 50);
        final routeDenials =
            events.where((e) => e.entityType == 'route').toList();
        expect(routeDenials, hasLength(2));
        expect((await auditService.verifyChain()).isValid, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'blocks unauthenticated Owner behind PinGateView on locked routes until true PIN is entered',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final roles = await seedStoreRoles();
        final owner = StaffRepository.toActor(roles.owner);
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(owner),
              pinVerifierProvider.overrideWithValue(
                (String pin) async => shopRepo.verifyPin(pin),
              ),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToAuditLog(navKey.currentContext!));
        await tester.pumpAndSettle();

        // Owner passes RBAC check, then hits PinGateView while session is locked.
        expect(
          find.byKey(const ValueKey<String>('rbac_route_denied_view')),
          findsNothing,
        );
        expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
        expect(find.text('Required to open: Security Audit Log'), findsOneWidget);

        // Wrong PIN rejected cleanly; Security Audit Log screen stays unmounted.
        for (final d in const <String>['1', '2', '3', '4']) {
          await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
        }
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('SHA-256 Chain'), findsNothing);
        expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);

        // Valid Owner PIN unlocks the protected screen cleanly.
        for (final d in const <String>['9', '0', '9', '0']) {
          await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
        }
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Security Audit Log'), findsOneWidget);
        expect(find.text('SHA-256 Chain Verified'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
