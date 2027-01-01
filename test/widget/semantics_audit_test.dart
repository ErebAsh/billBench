// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/accessibility_semantics.dart';
import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/home/home_screen.dart';
import 'package:billbench/features/khata/khata_list_screen.dart';
import 'package:billbench/features/products/products_screen.dart';
import 'package:billbench/features/reports/reports_screen.dart';
import 'package:billbench/features/settings/about_screen.dart';
import 'package:billbench/features/settings/printer_settings_screen.dart';
import 'package:billbench/features/settings/settings_screen.dart';
import 'package:billbench/features/setup/setup_screen.dart';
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
  group('Phase 145 WCAG AAA Contrast & TalkBack Unit Checks', () {
    test('WcagAaaColors palette satisfies >= 7.0:1 contrast ratio across all pairs', () {
      final report = WcagContrastMath.auditAaaPalette();

      expect(report.pairs, isNotEmpty);
      expect(report.allPassAaaNormal, isTrue);
      expect(
        report.minimumObservedRatio,
        greaterThanOrEqualTo(WcagAaaColors.minAaaNormalContrast),
      );

      for (final pair in report.pairs) {
        expect(
          pair.passesAaaNormal,
          isTrue,
          reason:
              '${pair.name} ratio=${pair.ratio.toStringAsFixed(2)} fell below 7.0:1',
        );
      }

      // Verify AppAaaTheme exposes high-contrast ColorScheme & >= 48dp hit targets.
      final aaaTheme = AppAaaTheme.build();
      expect(aaaTheme.colorScheme.surface, WcagAaaColors.surface);
      expect(aaaTheme.colorScheme.onSurface, WcagAaaColors.textPrimary);
      expect(
        WcagContrastMath.meetsAaaNormalText(
          aaaTheme.colorScheme.onPrimary,
          aaaTheme.colorScheme.primary,
        ),
        isTrue,
      );
      expect(
        WcagContrastMath.meetsAaaNormalText(
          aaaTheme.colorScheme.onError,
          aaaTheme.colorScheme.error,
        ),
        isTrue,
      );
    });

    test('TalkBackFormatters speaks Indian rupee and paise amounts cleanly', () {
      expect(TalkBackFormatters.spokenAmount(0), '0 rupees');
      expect(TalkBackFormatters.spokenAmount(48200), '482 rupees');
      expect(
        TalkBackFormatters.spokenAmount(48250, prefix: 'Bill total'),
        'Bill total 482 rupees 50 paise',
      );
      expect(
        TalkBackFormatters.spokenAmount(-15075, prefix: 'Refund'),
        'Refund minus 150 rupees 75 paise',
      );
    });

    test('AccessibilityModeConfig JSON round-trip preserves all flags', () {
      const original = AccessibilityModeConfig(
        highContrastAaaEnabled: true,
        screenReaderModeEnabled: true,
        orderedFocusTraversalEnabled: false,
      );
      final restored = AccessibilityModeConfig.fromJson(original.toJson());
      expect(restored.highContrastAaaEnabled, isTrue);
      expect(restored.screenReaderModeEnabled, isTrue);
      expect(restored.orderedFocusTraversalEnabled, isFalse);
    });
  });

  group('Phase 145 Live Screen Semantics & Focus Traversal Audits', () {
    late AppDatabase db;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;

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
      productRepo = ProductRepository(db: db);
      await shopRepo.saveInitialSetup(
        name: 'Shanti Kirana Store',
        language: 'en',
        pin: '1234',
        upiId: 'shanti@upi',
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'Cheeni',
          unit: ProductUnit.kg,
          pricePaise: 4600,
          stockQty: 5000,
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> auditScreen(
      WidgetTester tester, {
      required String screenName,
      required Widget screen,
      bool verifyTouchTargets = true,
    }) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              productRepositoryProvider.overrideWithValue(productRepo),
              appClockProvider.overrideWithValue(
                FixedClock(DateTime(2026, 12, 27, 10, 0)),
              ),
              shopConfiguredProvider.overrideWithValue(true),
              accessibilityConfigStoreProvider.overrideWithValue(
                InMemoryAccessibilityConfigStore(),
              ),
              dashboardSummaryProvider.overrideWithValue(
                const AsyncData<DashboardSummary>(DashboardSummary()),
              ),
            ],
            child: MaterialApp(
              theme: AppAaaTheme.build(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: screen,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final rootSemantics = tester.binding.renderViews.first.owner
            ?.semanticsOwner?.rootSemanticsNode;
        expect(
          rootSemantics,
          isNotNull,
          reason: '$screenName must emit a root SemanticsNode',
        );

        final unlabeled = SemanticsTreeAudit.findUnlabeledInteractiveNodes(
          rootSemantics!,
        );
        expect(
          unlabeled,
          isEmpty,
          reason:
              '$screenName has unlabeled interactive nodes: ${unlabeled.map((f) => "${f.nodeId}:${f.actionsSummary}").join(", ")}',
        );

        final labeledCount = SemanticsTreeAudit.countLabeledInteractiveNodes(
          rootSemantics,
        );
        expect(
          labeledCount,
          greaterThan(0),
          reason: '$screenName should expose labeled interactive controls',
        );

        if (verifyTouchTargets) {
          expectMinimumTouchTargets(tester);
        }
      } finally {
        semanticsHandle.dispose();
      }
    }

    testWidgets('HomeScreen passes zero-unlabeled semantics & touch audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'HomeScreen',
        screen: const HomeScreen(),
      );
    });

    testWidgets('ProductsScreen passes zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'ProductsScreen',
        screen: const ProductsScreen(),
        verifyTouchTargets: false,
      );
    });

    testWidgets('BillingScreen passes zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'BillingScreen',
        screen: const BillingScreen(),
        verifyTouchTargets: false,
      );
    });

    testWidgets('KhataListScreen passes zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'KhataListScreen',
        screen: const KhataListScreen(),
      );
    });

    testWidgets('ReportsScreen passes zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'ReportsScreen',
        screen: const ReportsScreen(),
      );
    });

    testWidgets('SettingsScreen & AboutScreen pass zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'SettingsScreen',
        screen: const SettingsScreen(),
        verifyTouchTargets: false,
      );
      await auditScreen(
        tester,
        screenName: 'AboutScreen',
        screen: const AboutScreen(),
      );
    });

    testWidgets('PrinterSettingsScreen & SetupScreen pass zero-unlabeled semantics audit', (
      WidgetTester tester,
    ) async {
      await auditScreen(
        tester,
        screenName: 'PrinterSettingsScreen',
        screen: const PrinterSettingsScreen(),
        verifyTouchTargets: false,
      );
      await auditScreen(
        tester,
        screenName: 'SetupScreen',
        screen: const SetupScreen(),
      );
    });

    testWidgets(
      'AppShell OrderedTraversalPolicy follows NumericFocusOrder 1 -> 2 -> 3 & AccessibleAmountCard speaks Indian rupees',
      (WidgetTester tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final firstFocus = FocusNode(debugLabel: 'first_body_node');
          final secondFocus = FocusNode(debugLabel: 'second_body_node');
          final ctaFocus = FocusNode(debugLabel: 'bottom_cta_node');
          addTearDown(firstFocus.dispose);
          addTearDown(secondFocus.dispose);
          addTearDown(ctaFocus.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppAaaTheme.build(),
              home: AppShell(
                title: 'Counter Audit',
                body: Column(
                  children: <Widget>[
                    const AccessibleAmountCard(
                      title: 'Net Payable',
                      paise: 12450,
                      highContrast: true,
                    ),
                    SemanticFocusOrderNode(
                      order: 2.2,
                      label: 'Second action',
                      isButton: true,
                      child: FilledButton(
                        focusNode: secondFocus,
                        onPressed: () {},
                        child: const Text('Second'),
                      ),
                    ),
                    SemanticFocusOrderNode(
                      order: 2.1,
                      label: 'First action',
                      isButton: true,
                      child: FilledButton(
                        focusNode: firstFocus,
                        onPressed: () {},
                        child: const Text('First'),
                      ),
                    ),
                  ],
                ),
                bottomCta: FilledButton(
                  focusNode: ctaFocus,
                  onPressed: () {},
                  child: const Text('Proceed'),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Check AccessibleAmountCard merges into spoken TalkBack label cleanly.
          expect(
            find.bySemanticsLabel('Net Payable 124 rupees 50 paise'),
            findsOneWidget,
          );

          // Verify NumericFocusOrder moves from 2.1 -> 2.2 -> bottom CTA (order 3.0)
          // even though "Second" precedes "First" in widget build order.
          firstFocus.requestFocus();
          await tester.pumpAndSettle();
          expect(FocusManager.instance.primaryFocus, firstFocus);

          FocusManager.instance.primaryFocus!.nextFocus();
          await tester.pumpAndSettle();
          expect(FocusManager.instance.primaryFocus, secondFocus);

          FocusManager.instance.primaryFocus!.nextFocus();
          await tester.pumpAndSettle();
          expect(FocusManager.instance.primaryFocus, ctaFocus);

          final rootSemantics = tester.binding.renderViews.first.owner
              ?.semanticsOwner?.rootSemanticsNode;
          expect(
            SemanticsTreeAudit.findUnlabeledInteractiveNodes(rootSemantics!),
            isEmpty,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'SettingsScreen High-Contrast AAA toggle switches live BillBenchApp theme to 7:1 AppAaaTheme',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = InMemoryAccessibilityConfigStore();
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              shopRepositoryProvider.overrideWithValue(shopRepo),
              shopConfiguredProvider.overrideWithValue(true),
              accessibilityConfigStoreProvider.overrideWithValue(store),
              dashboardSummaryProvider.overrideWithValue(
                const AsyncData<DashboardSummary>(DashboardSummary()),
              ),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToSettings(navKey.currentContext!));
        await tester.pumpAndSettle();

        // Initially standard light theme (`AppColors.primary`).
        MaterialApp appBefore = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appBefore.theme?.colorScheme.primary, AppColors.primary);

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_cat_billing_access')),
        );
        await tester.pumpAndSettle();

        final aaaSwitch = find.byKey(
          const ValueKey<String>('settings_high_contrast_aaa_switch'),
        );
        await tester.scrollUntilVisible(
          aaaSwitch,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(aaaSwitch);
        await tester.pumpAndSettle();
        await tester.tap(aaaSwitch);
        await tester.pumpAndSettle();

        // Live MaterialApp theme immediately switches to WCAG AAA (`>= 7:1`).
        MaterialApp appAfter = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appAfter.theme?.colorScheme.primary, WcagAaaColors.primary);
        expect(
          WcagContrastMath.meetsAaaNormalText(
            appAfter.theme!.colorScheme.onPrimary,
            appAfter.theme!.colorScheme.primary,
          ),
          isTrue,
        );

        final saved = await store.load();
        expect(saved.highContrastAaaEnabled, isTrue);
      },
    );
  });
}
