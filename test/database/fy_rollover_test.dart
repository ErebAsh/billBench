// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/accounting/fy_rollover_service.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/features/reports/pnl_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Table, TableInfo, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Table;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late PurchaseRepository purchaseRepo;
  late VendorLedgerRepository vendorRepo;
  late FyRolloverService rolloverService;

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
      name: 'Gupta Kirana Store',
      language: 'en',
      pin: '1234',
      upiId: 'gupta@upi',
    );
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    vendorRepo = VendorLedgerRepository(db: db, clock: clock);
    rolloverService = FyRolloverService(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  Future<({int custA, int custB, int suppA, int suppB})>
      seedFy2025Transactions() async {
    final custA = await db.into(db.customers).insert(
          CustomersCompanion.insert(
            name: 'Ramesh Verma',
            phone: const Value<String?>('9876500001'),
          ),
        );
    final custB = await db.into(db.customers).insert(
          CustomersCompanion.insert(
            name: 'Sita Devi',
            phone: const Value<String?>('9876500002'),
          ),
        );

    // FY 2025-26 Khata entries (2025-04-01 .. 2026-03-31):
    // Ramesh: +₹1,500.00 credit - ₹300.00 payment = ₹1,200.00 (120,000p)
    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: custA,
            amountPaise: 150000,
            createdAt: '2026-02-10T10:00:00Z',
            note: const Value<String?>('Monthly ration bill'),
          ),
        );
    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: custA,
            amountPaise: -30000,
            createdAt: '2026-03-20T18:00:00Z',
            note: const Value<String?>('Partial repayment'),
          ),
        );

    // Sita: +₹500.00 credit (50,000p)
    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: custB,
            amountPaise: 50000,
            createdAt: '2026-03-28T14:30:00Z',
            note: const Value<String?>('Festival supplies'),
          ),
        );

    // Seed Cash & UPI payments inside FY 2025-26 so cash/bank closing balances are non-zero.
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            customerId: Value<int?>(custA),
            method: 'cash',
            amountPaise: 30000,
            paidAt: '2026-03-20T18:00:00Z',
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            method: 'upi',
            amountPaise: 85000,
            paidAt: '2026-03-25T16:15:00Z',
          ),
        );

    // Seed FY 2025-26 Vendor ledger payables.
    final suppA = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(name: 'Metro Wholesale', phone: '9800011111'),
    );
    final suppB = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(name: 'Anand Dairy', phone: '9800022222'),
    );

    await vendorRepo.recordCreditPurchase(
      RecordCreditPurchaseInput(
        supplierId: suppA.id,
        amountPaise: 200000, // ₹2,000.00
        entryDate: '2026-01-15',
        invoiceRef: 'MW-2026-01',
      ),
    );
    await vendorRepo.recordSupplierPayment(
      RecordSupplierPaymentInput(
        supplierId: suppA.id,
        amountPaise: 50000, // ₹500.00 -> net due ₹1,500.00 (150,000p)
        paymentMethod: VendorPaymentMethod.upi,
        entryDate: '2026-03-10',
      ),
    );
    await vendorRepo.recordCreditPurchase(
      RecordCreditPurchaseInput(
        supplierId: suppB.id,
        amountPaise: 75000, // ₹750.00 (75,000p)
        entryDate: '2026-03-29',
        invoiceRef: 'AD-909',
      ),
    );

    return (custA: custA, custB: custB, suppA: suppA.id, suppB: suppB.id);
  }

  group('FyRolloverService closing, carry-forward & SHA-256 verification', () {
    test(
      'rolls over exact customer, vendor, cash & bank balances with zero double-counting',
      () async {
        final seeded = await seedFy2025Transactions();
        final fy2025 = FiscalYearPeriod.indianFy(2025);
        expect(fy2025.fyLabel, 'FY 2025-26');
        expect(fy2025.startPrefix, '2025-04-01');
        expect(fy2025.endPrefix, '2026-03-31');
        expect(fy2025.nextFyLabel, 'FY 2026-27');
        expect(fy2025.nextStartDate, '2026-04-01');

        final preview = await rolloverService.previewClosing(fy2025);
        expect(preview.alreadyClosed, isFalse);
        expect(preview.closingKhataPaise, 170000); // 120,000 + 50,000
        expect(preview.closingPayablesPaise, 225000); // 150,000 + 75,000
        expect(preview.customerBalances, hasLength(2));
        expect(preview.vendorBalances, hasLength(2));

        final staffId = await db.into(db.staffProfiles).insert(
              StaffProfilesCompanion.insert(
                name: 'Owner',
                role: StaffRole.owner.dbValue,
                pinHash: 'test-hash',
                maxDiscountBps: 10000,
                createdAt: clock.nowIsoTimestamp(),
                updatedAt: clock.nowIsoTimestamp(),
              ),
            );
        final owner = StaffActor.roleDefaults(
          id: staffId,
          name: 'Owner',
          role: StaffRole.owner,
        );
        final closeRes = await rolloverService.closeFiscalYear(
          fy2025,
          actor: owner,
          notes: 'CA verified close',
        );

        expect(closeRes.closing.fyLabel, 'FY 2025-26');
        expect(closeRes.closing.nextStartDate, '2026-04-01');
        expect(closeRes.closing.customerCount, 2);
        expect(closeRes.closing.vendorCount, 2);
        expect(closeRes.closing.snapshotSha256, hasLength(64));
        expect(closeRes.openingBalances, hasLength(6)); // cash, bank, 2 cust, 2 supp

        final openings = await rolloverService
            .fetchOpeningBalancesForStartDate('2026-04-01');
        expect(openings, hasLength(6));

        final custAOpening = openings.singleWhere(
          (o) =>
              o.entityType == FyOpeningEntityType.customerKhata.dbValue &&
              o.entityId == seeded.custA,
        );
        expect(custAOpening.openingBalancePaise, 120000);

        final suppAOpening = openings.singleWhere(
          (o) =>
              o.entityType == FyOpeningEntityType.vendorPayable.dbValue &&
              o.entityId == seeded.suppA,
        );
        expect(suppAOpening.openingBalancePaise, 150000);

        // Add FY 2026-27 activity: Ramesh buys ₹400 on credit & Metro receives ₹300 payment.
        await db.into(db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: seeded.custA,
                amountPaise: 40000,
                createdAt: '2026-04-05T11:00:00Z',
                note: const Value<String?>('New FY credit'),
              ),
            );
        await vendorRepo.recordSupplierPayment(
          RecordSupplierPaymentInput(
            supplierId: seeded.suppA,
            amountPaise: 30000,
            paymentMethod: VendorPaymentMethod.cash,
            entryDate: '2026-04-06',
          ),
        );

        final fy2026 = FiscalYearPeriod.indianFy(2026);
        final custStatement = await rolloverService.computeFyCustomerStatement(
          customerId: seeded.custA,
          period: fy2026,
        );
        expect(custStatement.hasArchivedOpening, isTrue);
        expect(custStatement.openingBalancePaise, 120000);
        expect(custStatement.periodMovementsPaise, 40000);
        expect(custStatement.closingBalancePaise, 160000);

        // Confirm lifetime SQL sum equals FY2026 closing balance (zero double-counting).
        final rameshRaw = await db
            .customSelect(
              'SELECT COALESCE(SUM(amount_paise), 0) AS due FROM khata_entries WHERE customer_id = ${seeded.custA};',
            )
            .getSingle();
        expect(rameshRaw.read<int>('due'), 160000);

        final vendorStatement = await rolloverService.computeFyVendorStatement(
          supplierId: seeded.suppA,
          period: fy2026,
        );
        expect(vendorStatement.hasArchivedOpening, isTrue);
        expect(vendorStatement.openingBalancePaise, 150000);
        expect(vendorStatement.periodMovementsPaise, -30000);
        expect(vendorStatement.closingBalancePaise, 120000);

        // Audit log must record the rollover event.
        final auditRows = await db.select(db.securityAuditLog).get();
        expect(
          auditRows.any((a) => a.eventType == 'data_export'),
          isTrue,
        );
      },
    );

    test(
      'detects snapshot tampering via SHA-256 and blocks duplicate or overlapping FY closes',
      () async {
        await seedFy2025Transactions();
        final fy2025 = FiscalYearPeriod.indianFy(2025);
        final res = await rolloverService.closeFiscalYear(fy2025);

        expect(
          await rolloverService.verifyArchivedSnapshotHash(res.closing.id),
          isTrue,
        );

        // Duplicate exact period must be rejected.
        await expectLater(
          () => rolloverService.closeFiscalYear(fy2025),
          throwsA(isA<ValidationFailure>()),
        );

        // Overlapping custom period must also be rejected.
        final overlapping = FiscalYearPeriod(
          fyLabel: 'Custom Q4',
          startDate: DateTime(2026, 1, 1),
          endDateInclusive: DateTime(2026, 4, 15),
        );
        await expectLater(
          () => rolloverService.closeFiscalYear(overlapping),
          throwsA(isA<ValidationFailure>()),
        );

        // Tamper 1 paise in persisted net_profit_paise -> seal must fail verification!
        await db.customUpdate(
          'UPDATE fiscal_year_closings SET net_profit_paise = net_profit_paise + 100 WHERE id = ${res.closing.id};',
          updates: <TableInfo<Table, Object?>>{db.fiscalYearClosings},
        );
        expect(
          await rolloverService.verifyArchivedSnapshotHash(res.closing.id),
          isFalse,
        );
      },
    );
  });

  group('FiscalYearClosingSheet widget workflow on 360x800 dp phone viewport',
      () {
    testWidgets(
      'opens from PnlScreen, previews balances, closes FY 2025-26, and verifies SHA-256 seal',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await seedFy2025Transactions();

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
              home: const PnlScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        final fyBtn = find.byKey(const ValueKey<String>('pnl_fy_close_btn'));
        expect(fyBtn, findsOneWidget);
        await tester.tap(fyBtn);
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(
          find.byKey(const ValueKey<String>('fy_preview_card')),
          findsOneWidget,
        );
        expect(find.text('₹1,700.00'), findsWidgets);
        expect(find.text('₹2,250.00'), findsWidgets);

        await tester.enterText(
          find.byKey(const ValueKey<String>('fy_closing_notes_field')),
          'Verified with CA',
        );
        await tester.pumpAndSettle();

        final closeSubmit =
            find.byKey(const ValueKey<String>('fy_close_submit_btn'));
        await tester.ensureVisible(closeSubmit);
        await tester.tap(closeSubmit);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('fy_closing_status')),
          findsOneWidget,
        );
        expect(find.textContaining('Closed FY 2025-26'), findsOneWidget);

        final closed = await rolloverService.listClosedFiscalYears();
        expect(closed, hasLength(1));

        final verifyBtn =
            find.byKey(ValueKey<String>('fy_verify_seal_${closed.single.id}'));
        await tester.ensureVisible(verifyBtn);
        await tester.tap(verifyBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('FY 2025-26 SHA-256 seal verified.'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
