// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana Store',
      language: 'en',
      pin: '1234',
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'HomeScreen updates KPI strip live on Drift stream emissions and routes cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixedNow = DateTime(2026, 12, 6, 11, 30);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(FixedClock(fixedNow)),
            shopConfiguredProvider.overrideWithValue(true),
            lastBackupAtProvider.overrideWithValue(
              fixedNow.subtract(const Duration(days: 3)),
            ),
          ],
          child: const BillBenchApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Displays configured shop title, initial zero KPIs, and no backup banner (<= 7 days).
      expect(find.text('Sharma Kirana Store'), findsOneWidget);
      expect(find.text('₹0.00'), findsNWidgets(2));
      expect(find.text('0 bills'), findsOneWidget);
      expect(find.text('0 custs'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('home_backup_banner')),
        findsNothing,
      );

      // Verify all primary action tiles & app bar actions meet >= 48 dp target size.
      for (final keyId in <String>[
        'home_new_bill_btn',
        'home_labels_btn',
        'home_khata_btn',
        'home_products_btn',
        'home_reports_btn',
        'home_settings_btn',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Mutate SQLite directly while HomeScreen is mounted to verify live stream updates.
      await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-1042',
              createdAt: '2026-12-06T11:31:00',
              subtotalPaise: 24500,
              totalPaise: 24500,
            ),
          );
      final custId = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Ramesh'),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: custId,
              amountPaise: 15000,
              createdAt: '2026-12-06T11:31:00',
            ),
          );
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Toor Dal',
              unit: 'kg',
              pricePaise: 14500,
              stockQty: const Value<int>(2),
              lowStockQty: const Value<int>(5),
            ),
          );

      await tester.pumpAndSettle();

      expect(find.text('₹245.00'), findsOneWidget);
      expect(find.text('1 bill'), findsOneWidget);
      expect(find.text('₹150.00'), findsOneWidget);
      expect(find.text('1 cust'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      // Verify New Bill button navigates directly without PIN.
      await tester.tap(find.byKey(const ValueKey<String>('home_new_bill_btn')));
      await tester.pumpAndSettle();
      expect(find.text('New Bill'), findsOneWidget);
      expect(find.text('Bill cart is empty'), findsOneWidget);

      // Navigate back and verify Khata triggers PIN gate.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('home_khata_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
      expect(find.text('Required to open: Khata'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'shows non-intrusive weekly backup overdue banner only when overdue > 7 days',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixedNow = DateTime(2026, 12, 6, 11, 30);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(FixedClock(fixedNow)),
            shopConfiguredProvider.overrideWithValue(true),
            lastBackupAtProvider.overrideWithValue(
              fixedNow.subtract(const Duration(days: 9)),
            ),
          ],
          child: const BillBenchApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('home_backup_banner')),
        findsOneWidget,
      );
      expect(find.text('Backup overdue (9 days)'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('home_backup_now_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Required to open: Backup Restore'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );
}
