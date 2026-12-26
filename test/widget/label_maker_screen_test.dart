// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;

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
    productRepo = ProductRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpLabelMaker(
    WidgetTester tester, {
    List<Uint8List>? printedPdfs,
    List<Uint8List>? sharedPdfs,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 12, 8, 13, 0)),
          ),
          shopConfiguredProvider.overrideWithValue(true),
          a4LabelPdfServiceProvider.overrideWithValue(
            A4LabelPdfService(
              fontThemeLoader: () async => pw.ThemeData.base(),
            ),
          ),
          if (printedPdfs != null)
            a4PdfPrintProvider.overrideWithValue(
              (Uint8List bytes, String _) async => printedPdfs.add(bytes),
            ),
          if (sharedPdfs != null)
            a4PdfShareProvider.overrideWithValue(
              (Uint8List bytes, String _) async => sharedPdfs.add(bytes),
            ),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(AppRouter.goToLabelMaker(navKey.currentContext!));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Empty catalog shows Add Product CTA on LabelMakerScreen',
    (WidgetTester tester) async {
      final printedPdfs = <Uint8List>[];
      final sharedPdfs = <Uint8List>[];
      await pumpLabelMaker(
        tester,
        printedPdfs: printedPdfs,
        sharedPdfs: sharedPdfs,
      );

      expect(find.text('Add a product before printing labels'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('label_empty_add_product_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add Product'), findsOneWidget);
    },
  );

  testWidgets(
    'LabelMakerScreen supports Weight (T1), ₹ Budget (T15), Static Pack (SP), and batch SL persistence',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );

      final printedPdfs = <Uint8List>[];
      final sharedPdfs = <Uint8List>[];
      await pumpLabelMaker(
        tester,
        printedPdfs: printedPdfs,
        sharedPdfs: sharedPdfs,
      );

      // Verify >= 48 dp touch targets on core controls.
      for (final keyId in <String>[
        'label_mode_weight',
        'label_mode_budget',
        'label_mode_sp',
        'label_copies_dec_btn',
        'label_copies_inc_btn',
        'label_generate_btn',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // 1. Weight mode (`T1`): select 750 g + increment copies to 3 -> ₹33.00 preview -> persists 3 SL rows.
      await tester.tap(
        find.byKey(const ValueKey<String>('label_qty_preset_0.75')),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹33.00'), findsOneWidget);
      expect(find.text('750 g'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('label_copies_inc_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('label_copies_inc_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('label_generate_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('label_generated_batch_banner')),
        findsOneWidget,
      );
      expect(find.text('Created 3 unique labels'), findsOneWidget);

      var allLabels = await db.select(db.labels).get();
      expect(allLabels.length, 3);
      expect(allLabels.every((LabelRow l) => l.qty == 750 && l.pricePaise == 3300), isTrue);

      // Export A4 3x8 PDF via Print & Share buttons.
      final printBtn = find.byKey(const ValueKey<String>('label_print_a4_btn'));
      final shareBtn = find.byKey(const ValueKey<String>('label_share_pdf_btn'));
      expect(
        tester.getSize(printBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      expect(
        tester.getSize(shareBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      await tester.ensureVisible(printBtn);
      await tester.tap(printBtn);
      await tester.pumpAndSettle();
      expect(printedPdfs.length, 1);
      expect(ascii.decode(printedPdfs.single.sublist(0, 5)), '%PDF-');

      await tester.ensureVisible(shareBtn);
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(sharedPdfs.length, 1);
      expect(ascii.decode(sharedPdfs.single.sublist(0, 5)), '%PDF-');

      // Thermal Print falls back automatically to A4 PDF when unpaired (`F5`, `F6`).
      final thermalBtn =
          find.byKey(const ValueKey<String>('label_thermal_print_btn'));
      expect(
        tester.getSize(thermalBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      await tester.ensureVisible(thermalBtn);
      await tester.tap(thermalBtn);
      await tester.pumpAndSettle();
      expect(printedPdfs.length, 2);

      // 2. Rupee-budget mode (`T15`): ₹20 at ₹44/kg -> 455 g @ ₹20.00 -> persists 1 SL row.
      final budgetModeBtn =
          find.byKey(const ValueKey<String>('label_mode_budget'));
      await tester.ensureVisible(budgetModeBtn);
      await tester.tap(budgetModeBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('label_copies_dec_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('label_copies_dec_btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('label_budget_preset_20')),
      );
      await tester.pumpAndSettle();

      expect(find.text('455 g'), findsOneWidget);
      expect(find.text('₹20.00'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('label_generate_btn')),
      );
      await tester.pumpAndSettle();

      allLabels = await db.select(db.labels).get();
      expect(allLabels.length, 4);
      final budgetLabel = allLabels.last;
      expect(budgetLabel.qty, 455);
      expect(budgetLabel.pricePaise, 2000);

      // 3. Static Pack (`SP`) mode renders SP<id> without inserting labels rows.
      final spModeBtn = find.byKey(const ValueKey<String>('label_mode_sp'));
      await tester.ensureVisible(spModeBtn);
      await tester.tap(spModeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Static Pack'), findsOneWidget);
      expect(find.text('Live Price'), findsOneWidget);
      expect(find.text('Generate SP${sugar.id} Preview'), findsOneWidget);
      expect(find.byType(BarcodeWidget), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('label_generate_btn')),
      );
      await tester.pumpAndSettle();

      allLabels = await db.select(db.labels).get();
      expect(allLabels.length, 4);
    },
  );
}
