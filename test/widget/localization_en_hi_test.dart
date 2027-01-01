// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('F18: app_hi.arb contains every key declared in app_en.arb', () {
    final enMap = jsonDecode(
      File('lib/l10n/app_en.arb').readAsStringSync(),
    ) as Map<String, Object?>;
    final hiMap = jsonDecode(
      File('lib/l10n/app_hi.arb').readAsStringSync(),
    ) as Map<String, Object?>;

    final enKeys = enMap.keys
        .where((String k) => !k.startsWith('@'))
        .toList(growable: false);
    expect(enKeys, isNotEmpty);

    for (final key in enKeys) {
      expect(
        hiMap.containsKey(key),
        isTrue,
        reason: 'Missing Hindi translation key "$key" in lib/l10n/app_hi.arb',
      );
      final val = hiMap[key];
      expect(val, isA<String>());
      expect((val as String).trim(), isNotEmpty);
    }
  });

  group('Runtime English <-> Hindi localization (F18)', () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 14, 15, 0));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      );
      await shopRepo.saveInitialSetup(
        name: 'Sharma Kirana',
        language: 'en',
        pin: '1234',
        upiId: 'sharma.kirana@upi',
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'F18: HomeScreen, PinGateView, ReportsScreen, and SettingsScreen render cleanly in Hindi and switch live',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              pinVerifierProvider.overrideWithValue(
                (String pin) => shopRepo.verifyPin(pin),
              ),
              shopConfiguredProvider.overrideWithValue(true),
              dashboardSummaryProvider.overrideWithValue(
                const AsyncData<DashboardSummary>(DashboardSummary()),
              ),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        // Starts in English
        expect(find.text('Today Sale'), findsOneWidget);
        expect(find.text('Start a New Bill'), findsOneWidget);

        // Open Settings and tap हिन्दी -> live switches locale immediately + persists DB
        await tester.tap(
          find.byKey(const ValueKey<String>('home_settings_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_cat_shop_security')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('हिन्दी'));
        await tester.pumpAndSettle();

        expect(find.text('दुकान और सुरक्षा'), findsWidgets);
        expect((await shopRepo.getShop())?.language, 'hi');

        // Navigate back to Settings hub -> Hindi title, then back to Home
        ScaffoldMessenger.of(navKey.currentContext!).clearSnackBars();
        Navigator.of(navKey.currentContext!).pop();
        await tester.pumpAndSettle();
        expect(find.text('सेटिंग्स'), findsOneWidget);
        Navigator.of(navKey.currentContext!).pop();
        await tester.pumpAndSettle();

        expect(find.text('आज की बिक्री'), findsOneWidget);
        expect(find.text('कुल बकाया'), findsOneWidget);
        expect(find.text('कम स्टॉक'), findsOneWidget);
        expect(find.text('नया बिल शुरू करें'), findsOneWidget);
        expect(find.text('उत्पाद'), findsOneWidget);

        // Open Reports -> PinGateView renders in Hindi, then unlocks to Hindi ReportsScreen
        unawaited(AppRouter.goToReports(navKey.currentContext!));
        await tester.pumpAndSettle();

        expect(find.text('दुकानदार पिन दर्ज करें'), findsOneWidget);
        expect(find.text('अनलॉक करें'), findsOneWidget);

        for (final d in <String>['1', '2', '3', '4']) {
          await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
        }
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
        await tester.pumpAndSettle();

        expect(find.text('बिक्री रिपोर्ट्स'), findsOneWidget);
        expect(find.text('कुल पक्की बिक्री'), findsOneWidget);
        expect(find.text('दैनिक क्लोजिंग'), findsOneWidget);
        expect(find.text('नकद'), findsOneWidget);
      },
    );
  });
}
