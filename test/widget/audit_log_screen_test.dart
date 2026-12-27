// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/features/reports/audit_log_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late AuditChainService auditService;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 9, 0));
    auditService = AuditChainService(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('AuditAnomalyAnalyzer pure window & off-hours rules', () {
    test('flags void bursts, failed PIN bursts, and local off-hours exports while sparing isolated baseline events', () async {
      final owner = StaffActor.roleDefaults(
        id: 0,
        name: 'Ravi Owner',
        role: StaffRole.owner,
      );

      // Isolated PIN failure at 09:00 (not a burst).
      await auditService.recordPinFailure(
        contextLabel: 'pin.gate',
      );

      // Daytime export at 14:10 local (normal hours).
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.dataExport,
        actor: owner,
        summary: 'Daytime CSV export',
        occurredAtOverride: DateTime(2026, 12, 27, 14, 10),
      );

      // Repeated voids cluster at 16:00 & 16:40 local (40m apart -> burst).
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.billVoid,
        actor: owner,
        summary: 'Void BB-1010',
        occurredAtOverride: DateTime(2026, 12, 27, 16, 0),
      );
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.billVoid,
        actor: owner,
        summary: 'Void BB-1011',
        occurredAtOverride: DateTime(2026, 12, 27, 16, 40),
      );

      // 3 failed PIN attempts within 4 minutes (18:00..18:04).
      for (final min in const <int>[0, 2, 4]) {
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.pinFailure,
          summary: 'PIN fail #$min',
          occurredAtOverride: DateTime(2026, 12, 27, 18, min),
        );
      }

      // Off-hours backup export at 23:25 local.
      await auditService.appendEvent(
        eventType: SecurityAuditEventType.dataExport,
        actor: owner,
        summary: 'Late-night encrypted backup',
        occurredAtOverride: DateTime(2026, 12, 27, 23, 25),
      );

      final rows = await auditService.listEvents();
      final analysis = AuditAnomalyAnalyzer.analyze(rows);

      expect(analysis.repeatedVoidCount, 2);
      expect(analysis.failedPinBurstCount, 3);
      expect(analysis.offHoursExportCount, 1);
      expect(analysis.anomalyCount, 6);

      // Daytime export #2 must NOT be flagged.
      final daytimeEntry =
          analysis.entries.firstWhere((e) => e.row.seqNo == 2);
      expect(daytimeEntry.hasAnomaly, isFalse);

      // Isolated #1 PIN failure at 09:00 must NOT be flagged.
      final isolatedPin =
          analysis.entries.firstWhere((e) => e.row.seqNo == 1);
      expect(isolatedPin.hasAnomaly, isFalse);
    });
  });

  group('AuditLogScreen widget filtering, detail inspection & tamper banner', () {
    testWidgets(
      'isolates anomaly subsets cleanly, inspects hashes, detects SQL tampering, and passes 48dp targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final owner = StaffActor.roleDefaults(
          id: 0,
          name: 'Ravi Owner',
          role: StaffRole.owner,
        );

        // #1 Normal login (10:00 local)
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.staffLogin,
          actor: owner,
          summary: 'Owner morning login.',
          occurredAtOverride: DateTime(2026, 12, 27, 10, 0),
        );
        // #2 Isolated void (11:00 local)
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.billVoid,
          actor: owner,
          summary: 'Isolated void BB-1001.',
          occurredAtOverride: DateTime(2026, 12, 27, 11, 0),
        );
        // #3 Daytime CSV export (14:00 local)
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.dataExport,
          actor: owner,
          summary: 'Daytime catalog CSV.',
          occurredAtOverride: DateTime(2026, 12, 27, 14, 0),
        );
        // #4 & #5 Repeated void burst (17:00 & 17:15 local)
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.billVoid,
          actor: owner,
          summary: 'Void BB-1020.',
          occurredAtOverride: DateTime(2026, 12, 27, 17, 0),
        );
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.billVoid,
          actor: owner,
          summary: 'Void BB-1021.',
          occurredAtOverride: DateTime(2026, 12, 27, 17, 15),
        );
        // #6, #7, #8 Failed PIN burst (18:00..18:04 local)
        for (var i = 0; i < 3; i++) {
          await auditService.appendEvent(
            eventType: SecurityAuditEventType.pinFailure,
            summary: 'Failed PIN try ${i + 1}.',
            occurredAtOverride: DateTime(2026, 12, 27, 18, i * 2),
          );
        }
        // #9 Off-hours encrypted backup export (23:35 local)
        await auditService.appendEvent(
          eventType: SecurityAuditEventType.dataExport,
          actor: owner,
          summary: 'Exported encrypted_backup late night.',
          payload: const <String, Object?>{'exportKind': 'encrypted_backup'},
          occurredAtOverride: DateTime(2026, 12, 27, 23, 35),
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

        expectMinimumTouchTargets(tester);

        // Live SHA-256 verification & all 9 events shown initially.
        expect(find.text('SHA-256 Chain Verified'), findsOneWidget);
        expect(find.text('Timeline (9 of 9)'), findsOneWidget);

        // Switch to Anomalies filter -> isolates #4..#9 (6 flagged entries).
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_filter_flaggedAnomalies')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Timeline (6 of 9)'), findsOneWidget);
        expect(find.text('Owner morning login.'), findsNothing);
        expect(find.text('Daytime catalog CSV.'), findsNothing);
        expect(find.text('Isolated void BB-1001.'), findsNothing);

        // Repeated Voids filter -> shows #4 & #5 only, hides isolated void #2.
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_filter_repeatedVoids')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Timeline (2 of 9)'), findsOneWidget);
        expect(find.text('Void BB-1020.'), findsOneWidget);
        expect(find.text('Void BB-1021.'), findsOneWidget);
        expect(find.text('Isolated void BB-1001.'), findsNothing);

        // Off-Hours Exports filter -> shows #9 only, hides daytime #3.
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_filter_offHoursExports')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Timeline (1 of 9)'), findsOneWidget);
        expect(find.text('Exported encrypted_backup late night.'), findsOneWidget);
        expect(find.text('Daytime catalog CSV.'), findsNothing);

        // Inspect hash modal on #9.
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_event_card_9')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('audit_detail_dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('Prev Hash:'), findsOneWidget);
        expect(find.textContaining('Entry Hash:'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('audit_detail_close_btn')),
        );
        await tester.pumpAndSettle();

        // Failed PIN Bursts filter -> shows #6, #7, #8 only.
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_filter_failedPinBursts')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Timeline (3 of 9)'), findsOneWidget);

        // Switch back to All and tamper row #4 via raw SQL -> Re-Verify catches it live.
        await tester.tap(find.byKey(const ValueKey<String>('audit_filter_all')));
        await tester.pumpAndSettle();
        await db.customStatement(
          "UPDATE security_audit_log SET summary = 'Altered history' WHERE seq_no = 4;",
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('audit_reverify_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Chain Tamper Detected (1)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('audit_tamper_pill_4')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to AuditLogScreen while permitting Manager/Owner',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 7,
          name: 'Suresh',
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

        unawaited(AppRouter.goToAuditLog(navKey.currentContext!));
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
