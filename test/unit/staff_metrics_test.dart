// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/reports/staff_metrics.dart';
import 'package:billbench/features/reports/staff_reports_screen.dart';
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
  group('StaffMetricsCalculator pure integer-paise unit invariants', () {
    test('computes avg basket, bills-per-hour, clipped shifts, and signed cash variances per staff ID', () {
      const staff = <StaffMemberInput>[
        StaffMemberInput(id: 1, name: 'Asha Manager', role: StaffRole.manager),
        StaffMemberInput(id: 2, name: 'Rohan Cashier', role: StaffRole.cashier),
        StaffMemberInput(id: 3, name: 'Neha Idle', role: StaffRole.cashier),
      ];

      final shifts = <StaffShiftMetricInput>[
        // Overnight shift from Dec 26 22:00 to Dec 27 02:00 -> clipped to 2h (7200s) on Dec 27.
        const StaffShiftMetricInput(
          shiftId: 10,
          shiftNo: 'SH-1010',
          staffId: 1,
          staffNameSnapshot: 'Asha Manager',
          status: ShiftStatus.closed,
          openedAtIso: '2026-12-26T22:00:00',
          closedAtIso: '2026-12-27T02:00:00',
          openingCashPaise: 50000,
          expectedCashPaise: 60001,
          countedCashPaise: 62501,
          variancePaise: 2500, // +₹25.00 excess
        ),
        // Rohan's shift: 40 minutes (2400s), -₹50.00 shortage.
        const StaffShiftMetricInput(
          shiftId: 11,
          shiftNo: 'SH-1011',
          staffId: 2,
          staffNameSnapshot: 'Rohan Cashier',
          status: ShiftStatus.handedOver,
          openedAtIso: '2026-12-27T09:00:00',
          closedAtIso: '2026-12-27T09:40:00',
          openingCashPaise: 50000,
          expectedCashPaise: 90000,
          countedCashPaise: 85000,
          variancePaise: -5000,
          handoverToNameSnapshot: 'Asha Manager',
        ),
      ];

      final bills = <StaffBillMetricInput>[
        // Asha: 2 finalized bills on Dec 27 totaling 10001 paise -> avg basket half-up = 5001 paise.
        const StaffBillMetricInput(
          billId: 1,
          staffId: 1,
          createdAtIso: '2026-12-27T01:00:00',
          status: 'final',
          totalPaise: 6001,
          discountPaise: 200,
          cashPaise: 6001,
        ),
        const StaffBillMetricInput(
          billId: 2,
          staffId: 1,
          createdAtIso: '2026-12-27T01:45:00',
          status: 'final',
          totalPaise: 4000,
          upiPaise: 4000,
        ),
        // Dec 26 bill excluded by rangeStart.
        const StaffBillMetricInput(
          billId: 3,
          staffId: 1,
          createdAtIso: '2026-12-26T23:30:00',
          status: 'final',
          totalPaise: 99900,
          cashPaise: 99900,
        ),
        // Cancelled bill for Asha excluded from final sales & avg basket.
        const StaffBillMetricInput(
          billId: 4,
          staffId: 1,
          createdAtIso: '2026-12-27T01:50:00',
          status: 'cancelled',
          totalPaise: 15000,
        ),
        // Rohan: 3 bills in 40m = 4.50 bills/hr (`450`).
        // Notice bill #6 has staffId == null and falls back to Rohan's enclosing shift #11!
        const StaffBillMetricInput(
          billId: 5,
          staffId: 2,
          createdAtIso: '2026-12-27T09:05:00',
          status: 'final',
          totalPaise: 12000,
          cashPaise: 12000,
        ),
        const StaffBillMetricInput(
          billId: 6,
          staffId: null,
          createdAtIso: '2026-12-27T09:20:00',
          status: 'final',
          totalPaise: 15000,
          cashPaise: 15000,
        ),
        const StaffBillMetricInput(
          billId: 7,
          staffId: 2,
          createdAtIso: '2026-12-27T09:35:00',
          status: 'final',
          totalPaise: 18000,
          khataPaise: 18000,
        ),
      ];

      final summary = StaffMetricsCalculator.compute(
        staff: staff,
        bills: bills,
        shifts: shifts,
        rangeStart: DateTime(2026, 12, 27),
        rangeEndExclusive: DateTime(2026, 12, 28),
        referenceNow: DateTime(2026, 12, 27, 18),
      );

      expect(summary.totalFinalBills, 5);
      expect(summary.totalCancelledBills, 1);
      expect(summary.totalCancelledPaise, 15000);
      expect(summary.totalSalesPaise, 55001);
      expect(summary.totalDiscountsPaise, 200);
      // 55001 / 5 = 11000.2 -> 11000
      expect(summary.storeAvgBasketPaise, 11000);
      // 5 bills across (7200s + 2400s = 9600s) -> (5*360000 + 4800) ~/ 9600 = 188
      expect(summary.totalShiftSeconds, 9600);
      expect(summary.storeBillsPerHourX100, 188);
      expect(summary.netVariancePaise, -2500);
      expect(summary.totalShortagePaise, 5000);
      expect(summary.totalExcessPaise, 2500);
      expect(summary.unattributedBillCount, 0);

      final rohan = summary.staffMetrics.firstWhere((r) => r.staffId == 2);
      expect(rohan.finalBillCount, 3);
      expect(rohan.finalSalesPaise, 45000);
      expect(rohan.avgBasketPaise, 15000);
      expect(rohan.totalShiftSeconds, 2400);
      expect(rohan.billsPerHourX100, 450);
      expect(rohan.formatBillsPerHour(), '4.50 /hr');
      expect(rohan.netVariancePaise, -5000);
      expect(rohan.totalShortagePaise, 5000);
      expect(rohan.formatNetVariance(), '-₹50.00 Short');

      final asha = summary.staffMetrics.firstWhere((r) => r.staffId == 1);
      expect(asha.finalBillCount, 2);
      expect(asha.cancelledBillCount, 1);
      expect(asha.finalSalesPaise, 10001);
      expect(asha.avgBasketPaise, 5001);
      expect(asha.totalShiftSeconds, 7200);
      expect(asha.billsPerHourX100, 100);
      expect(asha.netVariancePaise, 2500);
      expect(asha.totalExcessPaise, 2500);
      expect(asha.formatNetVariance(), '+₹25.00 Over');

      final neha = summary.staffMetrics.firstWhere((r) => r.staffId == 3);
      expect(neha.finalBillCount, 0);
      expect(neha.avgBasketPaise, 0);
      expect(neha.billsPerHourX100, 0);
      expect(neha.formatBillsPerHour(), '—');
      expect(neha.formatNetVariance(), 'Pending Close');

      final byBph = StaffMetricsCalculator.sortStaffRows(
        summary.staffMetrics,
        sortBy: StaffMetricsSortBy.billsPerHourDesc,
      );
      expect(byBph.map((r) => r.staffId).toList(), <int>[2, 1, 3]);

      final byVariance = StaffMetricsCalculator.sortStaffRows(
        summary.staffMetrics,
        sortBy: StaffMetricsSortBy.varianceAbsDesc,
      );
      expect(byVariance.first.staffId, 2);
    });

    test('assigns unshifted null-staffId bills to synthetic owner bucket so totals reconcile strictly', () {
      final summary = StaffMetricsCalculator.compute(
        staff: const <StaffMemberInput>[],
        bills: const <StaffBillMetricInput>[
          StaffBillMetricInput(
            billId: 99,
            createdAtIso: '2026-12-27T11:00:00',
            status: 'final',
            totalPaise: 25000,
            cashPaise: 25000,
          ),
        ],
        shifts: const <StaffShiftMetricInput>[],
      );

      expect(summary.totalSalesPaise, 25000);
      expect(summary.unattributedBillCount, 1);
      expect(summary.unattributedSalesPaise, 25000);
      expect(summary.staffMetrics, hasLength(1));
      expect(summary.staffMetrics.single.staffId, 0);
      expect(summary.staffMetrics.single.isSyntheticOwner, isTrue);
      expect(summary.staffMetrics.single.finalSalesPaise, 25000);
    });
  });

  group('ReportsRepository SQLite integration & StaffReportsScreen widget', () {
    late AppDatabase db;
    late FixedClock clock;
    late StaffRepository staffRepo;
    late ShiftRepository shiftRepo;
    late ProductRepository productRepo;
    late BillRepository billRepo;
    late ReportsRepository reportsRepo;

    setUp(() {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 27, 9, 0));
      staffRepo = StaffRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
        clock: clock,
      );
      shiftRepo = ShiftRepository(db: db, clock: clock);
      productRepo = ProductRepository(db: db, clock: clock);
      billRepo = BillRepository(db: db, clock: clock);
      reportsRepo = ReportsRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    Future<(int rohanId, int ashaId)> seedDatabaseScenario() async {
      final rohan = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Rohan',
          role: StaffRole.cashier,
          pin: '1111',
        ),
      );
      final asha = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Asha',
          role: StaffRole.manager,
          pin: '2222',
        ),
      );

      final prod = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Atta 5kg',
          unit: ProductUnit.piece,
          pricePaise: 24000,
          stockQty: 50,
        ),
      );
      final prodId = prod.id;

      // Shift 1 (09:00..10:00, 1h): Rohan opens with ₹500, rings 2 bills = ₹480 cash,
      // closes with ₹950 counted -> -₹30.00 short (-3000 paise variance).
      final shift1 = await shiftRepo.openShift(
        OpenShiftInput(
          staffId: rohan.id,
          staffName: rohan.name,
          openingCashPaise: 50000,
        ),
      );

      clock.current = DateTime(2026, 12, 27, 9, 20);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: prodId,
              nameSnapshot: 'Atta 5kg',
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: 24000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 24000,
          upiPaise: 0,
          khataPaise: 0,
          staffId: rohan.id,
        ),
      );

      clock.current = DateTime(2026, 12, 27, 9, 45);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: prodId,
              nameSnapshot: 'Atta 5kg',
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: 24000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 24000,
          upiPaise: 0,
          khataPaise: 0,
          staffId: rohan.id,
        ),
      );

      clock.current = DateTime(2026, 12, 27, 10, 0);
      await shiftRepo.closeShift(
        CloseShiftInput(
          shiftId: shift1.id,
          countedCashPaise: 95000,
        ),
      );

      // Shift 2 (10:00..12:00, 2h): Asha opens with ₹500, rings 1 UPI bill ₹480,
      // closes exact ₹500 -> Matched (₹0.00 variance).
      final shift2 = await shiftRepo.openShift(
        OpenShiftInput(
          staffId: asha.id,
          staffName: asha.name,
          openingCashPaise: 50000,
        ),
      );

      clock.current = DateTime(2026, 12, 27, 11, 0);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: prodId,
              nameSnapshot: 'Atta 5kg',
              unit: ProductUnit.piece,
              qty: 2,
              unitPricePaise: 24000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 48000,
          khataPaise: 0,
          staffId: asha.id,
        ),
      );

      clock.current = DateTime(2026, 12, 27, 12, 0);
      await shiftRepo.closeShift(
        CloseShiftInput(
          shiftId: shift2.id,
          countedCashPaise: 50000,
        ),
      );

      return (rohan.id, asha.id);
    }

    test('persists bills.staff_id and aggregates per-cashier metrics in SQLite', () async {
      final (rohanId, ashaId) = await seedDatabaseScenario();
      final range = ReportDateRange.forPreset(ReportPreset.today, clock.now());

      final summary = await reportsRepo.fetchStaffPerformance(range);
      expect(summary.totalFinalBills, 3);
      expect(summary.totalSalesPaise, 96000);
      expect(summary.netVariancePaise, -3000);
      expect(summary.totalShortagePaise, 3000);

      final rohanRow =
          summary.staffMetrics.firstWhere((r) => r.staffId == rohanId);
      expect(rohanRow.finalBillCount, 2);
      expect(rohanRow.finalSalesPaise, 48000);
      expect(rohanRow.avgBasketPaise, 24000);
      expect(rohanRow.totalShiftSeconds, 3600);
      expect(rohanRow.billsPerHourX100, 200);
      expect(rohanRow.netVariancePaise, -3000);

      final ashaRow = summary.staffMetrics.firstWhere((r) => r.staffId == ashaId);
      expect(ashaRow.finalBillCount, 1);
      expect(ashaRow.finalSalesPaise, 48000);
      expect(ashaRow.avgBasketPaise, 48000);
      expect(ashaRow.totalShiftSeconds, 7200);
      expect(ashaRow.billsPerHourX100, 50);
      expect(ashaRow.netVariancePaise, 0);
      expect(ashaRow.matchedShiftCount, 1);
    });

    testWidgets(
      'StaffReportsScreen renders 360dp layout, sorts, filters variance alerts, and inspects detail',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final (rohanId, ashaId) = await seedDatabaseScenario();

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
              home: const StaffReportsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        expect(
          find.byKey(const ValueKey<String>('staff_reports_summary_card')),
          findsOneWidget,
        );
        expect(find.text('Cashier Metrics (2)'), findsOneWidget);
        expect(find.text('Shift Handover & Variance (2)'), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('staff_metric_card_$rohanId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('staff_metric_card_$ashaId')),
          findsOneWidget,
        );

        // Toggle Variance Alerts filter -> keeps Rohan (-₹30.00 Short), hides matched Asha.
        final varianceFilter =
            find.byKey(const ValueKey<String>('staff_filter_variance_only'));
        await tester.ensureVisible(varianceFilter);
        await tester.tap(varianceFilter);
        await tester.pumpAndSettle();
        expect(find.text('Cashier Metrics (1)'), findsOneWidget);
        expect(find.text('Shift Handover & Variance (1)'), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('staff_metric_card_$rohanId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('staff_metric_card_$ashaId')),
          findsNothing,
        );

        // Clear variance filter & inspect Rohan detail dialog.
        await tester.ensureVisible(varianceFilter);
        await tester.tap(varianceFilter);
        await tester.pumpAndSettle();

        final rohanCard =
            find.byKey(ValueKey<String>('staff_metric_card_$rohanId'));
        await tester.ensureVisible(rohanCard);
        await tester.tap(rohanCard);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('staff_detail_dialog')),
          findsOneWidget,
        );
        expect(find.text('2.00 /hr (1h)'), findsOneWidget);

        await tester.tap(find.text('Filter Shifts'));
        await tester.pumpAndSettle();
        expect(find.text('Shift Handover & Variance (1)'), findsOneWidget);
        final clearChip =
            find.byKey(const ValueKey<String>('staff_clear_shift_filter_chip'));
        await tester.ensureVisible(clearChip);
        expect(clearChip, findsOneWidget);

        await tester.tap(clearChip);
        await tester.pumpAndSettle();
        expect(find.text('Shift Handover & Variance (2)'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to StaffReportsScreen',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 9,
          name: 'Karan',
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

        unawaited(AppRouter.goToStaffReports(navKey.currentContext!));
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
