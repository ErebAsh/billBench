// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/settings/counter_mode_store.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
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
    'ADR-012: SettingsScreen updates shop profile, PIN, language, toggles, and navigates to AboutScreen privacy & AGPL notices',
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
            shopRepositoryProvider.overrideWithValue(shopRepo),
            shopConfiguredProvider.overrideWithValue(true),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            lastBackupAtProvider.overrideWithValue(DateTime(2026, 12, 10)),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(AppRouter.goToSettings(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Shop & Security'), findsOneWidget);

      // 1. Open Shop & Security -> Edit Shop Profile & UPI ID
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_cat_shop_security')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_edit_shop_tile')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('edit_shop_name_input')),
        'Sharma Super Mart',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('edit_shop_upi_input')),
        'sharma.super@upi',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('edit_shop_save_btn')),
      );
      await tester.pumpAndSettle();

      var updatedShop = await shopRepo.getShop();
      expect(updatedShop?.name, 'Sharma Super Mart');
      expect(updatedShop?.upiId, 'sharma.super@upi');

      // 2. Switch language toggle to Hindi ('hi') and back to English ('en')
      await tester.tap(find.text('हिन्दी'));
      await tester.pumpAndSettle();

      updatedShop = await shopRepo.getShop();
      expect(updatedShop?.language, 'hi');
      expect(find.text('दुकान और सुरक्षा'), findsWidgets);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      updatedShop = await shopRepo.getShop();
      expect(updatedShop?.language, 'en');
      expect(find.text('Shop & Security'), findsWidgets);

      // 3. Change PIN cleanly (rejects wrong current PIN first, then succeeds)
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_change_pin_tile')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('change_pin_current_input')),
        '9999',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('change_pin_new_input')),
        '4321',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('change_pin_confirm_input')),
        '4321',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('change_pin_save_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Current PIN is incorrect.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('change_pin_current_input')),
        '1234',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('change_pin_save_btn')),
      );
      await tester.pumpAndSettle();

      expect(await shopRepo.verifyPin('4321'), isTrue);

      // 4. Go back to hub, open Billing & Accessibility -> Toggle Icon Mode & TTS
      ScaffoldMessenger.of(navKey.currentContext!).clearSnackBars();
      Navigator.of(navKey.currentContext!).pop();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_cat_billing_access')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_icon_mode_switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_tts_switch')),
      );
      await tester.pumpAndSettle();

      final settingsCtx = navKey.currentContext!;
      final container = ProviderScope.containerOf(settingsCtx);
      expect(container.read(iconModeEnabledProvider), isTrue);
      expect(container.read(ttsSettingsProvider).enabled, isTrue);

      // 5. Return to hub -> Verify last backup timestamp & navigate to AboutScreen
      ScaffoldMessenger.of(navKey.currentContext!).clearSnackBars();
      Navigator.of(navKey.currentContext!).pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('settings_about_tile')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings_about_tile')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Last backup: 10 Dec 2026'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_about_tile')),
      );
      await tester.pumpAndSettle();

      expect(find.text('About BillBench'), findsOneWidget);
      expect(find.text('BillBench v1.0.0'), findsOneWidget);
      expect(find.text('GNU AGPL-3.0-or-later'), findsOneWidget);
      expect(find.text('https://github.com/ErebAsh/BillBench'), findsOneWidget);
      expect(find.text('Privacy & DPDP Notice'), findsOneWidget);
      expect(
        find.textContaining('Zero voice audio recordings saved to disk'),
        findsOneWidget,
      );
      expect(
        find.text(SpeechRecognizerService.defaultOnlineFallbackNotice),
        findsOneWidget,
      );
    },
  );
}
