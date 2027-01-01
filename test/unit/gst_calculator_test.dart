// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryGstConfigStore extends GstConfigStore {
  GstConfig _stored = const GstConfig();

  @override
  Future<GstConfig> load() async => _stored;

  @override
  Future<void> save(GstConfig config) async {
    _stored = config;
  }
}

void main() {
  test('disabled GST mode passes amounts through untouched with zero tax', () {
    final res = GstCalculator.computeLine(
      amountPaise: 11800,
      slab: GstSlab.eighteen,
      supplyType: GstSupplyType.intraState,
      taxInclusive: true,
      gstEnabled: false,
      hsn: '1905',
    );
    expect(res.taxablePaise, 11800);
    expect(res.cgstPaise, 0);
    expect(res.sgstPaise, 0);
    expect(res.igstPaise, 0);
    expect(res.totalTaxPaise, 0);
    expect(res.grandTotalPaise, 11800);

    final rows = GstCalculator.aggregateByHsn(
      const <GstOutwardLineInput>[
        GstOutwardLineInput(productId: 1, amountPaise: 11800),
      ],
      const GstConfig(),
    );
    expect(rows, isEmpty);
  });

  test('computes exact integer-paise CGST/SGST and IGST splits without rounding drift', () {
    // Tax-inclusive ₹118.00 at 18% -> taxable ₹100.00 (10000p), CGST ₹9.00 (900p), SGST ₹9.00 (900p)
    final inclusive18 = GstCalculator.computeLine(
      amountPaise: 11800,
      slab: GstSlab.eighteen,
      supplyType: GstSupplyType.intraState,
      taxInclusive: true,
      gstEnabled: true,
      hsn: '2106',
    );
    expect(inclusive18.taxablePaise, 10000);
    expect(inclusive18.cgstPaise, 900);
    expect(inclusive18.sgstPaise, 900);
    expect(inclusive18.grandTotalPaise, 11800);

    // Tax-exclusive odd-paisa split: ₹10.00 (1000p) at 5% = 50p -> 25+25; ₹3.00 (300p) at 5% = 15p -> 7+8 = 15p exact!
    final oddExclusive = GstCalculator.computeLine(
      amountPaise: 300,
      slab: GstSlab.five,
      supplyType: GstSupplyType.intraState,
      taxInclusive: false,
      gstEnabled: true,
      hsn: '1006',
    );
    expect(oddExclusive.taxablePaise, 300);
    expect(oddExclusive.cgstPaise, 7);
    expect(oddExclusive.sgstPaise, 8);
    expect(oddExclusive.totalTaxPaise, 15);
    expect(oddExclusive.grandTotalPaise, 315);

    // Inter-state 28% exclusive on ₹100.00 -> IGST ₹28.00
    final inter28 = GstCalculator.computeLine(
      amountPaise: 10000,
      slab: GstSlab.twentyEight,
      supplyType: GstSupplyType.interState,
      taxInclusive: false,
      gstEnabled: true,
      hsn: '2202',
    );
    expect(inter28.cgstPaise, 0);
    expect(inter28.sgstPaise, 0);
    expect(inter28.igstPaise, 2800);
    expect(inter28.grandTotalPaise, 12800);
  });

  test('validates GSTIN, persists config JSON, and exports HSN outward CSV', () async {
    expect(
      GstCalculator.normalizeOptionalGstin(' 27abcde1234f1z5 '),
      '27ABCDE1234F1Z5',
    );
    expect(
      () => GstCalculator.normalizeOptionalGstin('INVALID_GST'),
      throwsA(isA<ValidationFailure>()),
    );

    final tempDir = await Directory.systemTemp.createTemp('billbench_gst_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    final store = GstConfigStore(directoryProvider: () async => tempDir);
    const config = GstConfig(
      enabled: true,
      gstin: '27ABCDE1234F1Z5',
      supplyType: GstSupplyType.intraState,
      taxInclusive: true,
      productRules: <int, ProductTaxRule>{
        1: ProductTaxRule(hsn: '1905', slab: GstSlab.eighteen),
        2: ProductTaxRule(hsn: '1006', slab: GstSlab.zero),
      },
    );
    await store.save(config);
    final loaded = await store.load();
    expect(loaded.enabled, isTrue);
    expect(loaded.gstin, '27ABCDE1234F1Z5');
    expect(loaded.productRules[1]?.slab, GstSlab.eighteen);

    final summaryRows = GstCalculator.aggregateByHsn(
      const <GstOutwardLineInput>[
        GstOutwardLineInput(productId: 1, amountPaise: 11800),
        GstOutwardLineInput(productId: 2, amountPaise: 5000),
      ],
      loaded,
    );
    expect(summaryRows, hasLength(2));

    final csv = GstCalculator.exportHsnCsv(summaryRows);
    expect(csv, contains('1006,0,50.00,0.00,0.00,0.00,50.00'));
    expect(csv, contains('1905,18,100.00,9.00,9.00,0.00,118.00'));
  });

  testWidgets('GstSettingsScreen configures slab and GstrSummaryScreen renders outward HSN breakdown', (
    WidgetTester tester,
  ) async {
    Future<void> settle() => tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 3),
        );

    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final clock = FixedClock(DateTime(2026, 12, 27, 13, 0));

    await tester.runAsync(() async {
      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      ).saveInitialSetup(name: 'B2B Kirana', language: 'en', pin: '1234');

      final product = await ProductRepository(db: db, clock: clock).upsertProduct(
        const ProductUpsertInput(
          name: 'Packaged Biscuits',
          unit: ProductUnit.piece,
          pricePaise: 11800,
          stockQty: 10,
        ),
      );
      await BillRepository(db: db, clock: clock).saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: product.id,
              nameSnapshot: product.name,
              unit: ProductUnit.piece,
              unitPricePaise: 11800,
              qty: 1,
            ),
          ],
          discountPaise: 0,
          cashPaise: 11800,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
    });

    final seededProducts =
        await ProductRepository(db: db, clock: clock).searchProducts('');
    final product = seededProducts.single;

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
          shopConfiguredProvider.overrideWithValue(true),
          pinVerifierProvider.overrideWithValue((_) async => true),
          gstConfigStoreProvider.overrideWithValue(_InMemoryGstConfigStore()),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await settle();

    // Opening PIN-locked GSTR Summary prompts PIN, then displays disabled notice.
    navKey.currentState!.pushNamed(AppRoutes.gstrSummary);
    await settle();
    for (final d in <String>['1', '2', '3', '4']) {
      await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
    await settle();
    expect(find.byKey(const ValueKey<String>('gstr_disabled_view')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('gstr_open_settings_btn')));
    await settle();

    await tester.tap(find.byKey(const ValueKey<String>('gst_settings_enabled_switch')));
    await settle();

    final tileFinder = find.byKey(ValueKey<String>('gst_product_tile_${product.id}'));
    await tester.scrollUntilVisible(
      tileFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tileFinder);
    await tester.tap(tileFinder);
    await settle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('gst_rule_hsn_input')),
      '1905',
    );
    await tester.tap(find.byKey(const ValueKey<String>('gst_slab_18')));
    await settle();
    await tester.tap(find.byKey(const ValueKey<String>('gst_rule_apply_btn')));
    await settle();

    await tester.tap(find.byKey(const ValueKey<String>('gst_settings_save_btn')));
    await settle();

    navKey.currentState!.pop();
    await settle();

    expect(find.byKey(const ValueKey<String>('gstr_hsn_row_1905_18')), findsOneWidget);
    expect(find.textContaining('CGST: ₹9.00'), findsOneWidget);
  });
}
