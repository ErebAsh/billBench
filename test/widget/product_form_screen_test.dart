// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/products/product_form_screen.dart';
import 'package:billbench/features/products/widgets/alias_editor_sheet.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/media/local_image_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Valid 1x1 transparent PNG bytes so widget tests never block FakeAsync on Skia codec threads.
final Uint8List _valid1x1PngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_form_test_');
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
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<GlobalKey<NavigatorState>> pumpFormHost(
    WidgetTester tester, {
    ProductFormArgs? args,
    ProductBarcodeScanner? scannerOverride,
    ProductImagePicker? imagePickerOverride,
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
            FixedClock(DateTime(2026, 12, 8, 9, 0)),
          ),
          shopConfiguredProvider.overrideWithValue(true),
          localImageServiceProvider.overrideWithValue(
            LocalImageService(
              directoryProvider: () async => tempDir,
              encoder: (Uint8List bytes, {required int maxDimension}) async =>
                  bytes,
            ),
          ),
          if (scannerOverride != null)
            productBarcodeScannerProvider.overrideWithValue(scannerOverride),
          if (imagePickerOverride != null)
            productImagePickerProvider.overrideWithValue(imagePickerOverride),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(AppRouter.goToProductForm(navKey.currentContext!, args: args));
    await tester.pumpAndSettle();
    return navKey;
  }

  testWidgets(
    'Create Product validates inputs, scans barcode, saves photo thumbnail, stages aliases, and persists DB state',
    (WidgetTester tester) async {
      await pumpFormHost(
        tester,
        scannerOverride: (_) async => '8901058001122',
        imagePickerOverride: (_) async => _valid1x1PngBytes,
      );

      // Verify >= 48 dp touch targets on primary form actions.
      for (final keyId in <String>[
        'product_photo_btn',
        'product_unit_kg',
        'product_unit_litre',
        'product_unit_piece',
        'product_scan_barcode_btn',
        'product_manage_aliases_btn',
        'product_form_save_btn',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Empty save triggers validation.
      await tester.tap(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Product name is required.'), findsOneWidget);
      expect(
        find.text('Enter a valid non-negative rupee amount.'),
        findsOneWidget,
      );

      // Attach photo thumbnail (real dart:io write completes on OS I/O thread).
      await tester.tap(find.byKey(const ValueKey<String>('product_photo_btn')));
      await tester.pump();
      for (var i = 0;
          i < 40 && find.text('Change Photo').evaluate().isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Change Photo'), findsOneWidget);

      // Fill product fields (`kg` unit, ₹44.50/kg, 25.5 kg opening, 5 kg low limit).
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_name_field')),
        'Sugar',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_local_name_field')),
        'चीनी',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_price_field')),
        '44.50',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_stock_field')),
        '25.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_low_stock_field')),
        '5',
      );

      // Scan barcode inline.
      final scanBarcodeBtn = find.byKey(
        const ValueKey<String>('product_scan_barcode_btn'),
      );
      await tester.ensureVisible(scanBarcodeBtn);
      await tester.tap(scanBarcodeBtn);
      await tester.pumpAndSettle();
      expect(find.text('8901058001122'), findsOneWidget);

      // Stage a voice alias before initial save.
      final manageAliasesFinder = find.byKey(
        const ValueKey<String>('product_manage_aliases_btn'),
      );
      await tester.ensureVisible(manageAliasesFinder);
      await tester.tap(manageAliasesFinder);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('alias_input_field')),
        'cheeni',
      );
      await tester.tap(find.byKey(const ValueKey<String>('alias_add_btn')));
      await tester.pumpAndSettle();
      expect(find.text('cheeni (hi)'), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey<String>('alias_sheet_close_btn')),
      );
      await tester.pumpAndSettle();

      // Save product and verify DB persistence.
      await tester.tap(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
      );
      await tester.pumpAndSettle();

      final saved = await productRepo.findByBarcode('8901058001122');
      expect(saved, isNotNull);
      expect(saved!.name, 'Sugar');
      expect(saved.localName, 'चीनी');
      expect(saved.unit, 'kg');
      expect(saved.pricePaise, 4450);
      expect(saved.stockQty, 25500);
      expect(saved.lowStockQty, 5000);
      expect(saved.imagePath, isNotNull);
      expect(File(saved.imagePath!).existsSync(), isTrue);

      final aliases = await productRepo.listAliasesForProduct(saved.id);
      expect(aliases.single.alias, 'cheeni');
      expect(aliases.single.language, 'hi');

      final movements = await db.select(db.stockMovements).get();
      expect(movements.single.qtyChange, 25500);
      expect(movements.single.reason, 'opening');
    },
  );

  testWidgets(
    'Duplicate barcode surfaces DuplicateBarcodeFailure banner and opens conflicting item',
    (WidgetTester tester) async {
      final existing = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          barcode: '8901719125416',
          stockQty: 12,
        ),
      );

      await pumpFormHost(tester);

      await tester.enterText(
        find.byKey(const ValueKey<String>('product_name_field')),
        'Monaco',
      );
      await tester.tap(find.byKey(const ValueKey<String>('product_unit_piece')));
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_price_field')),
        '10',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_barcode_field')),
        '8901719125416',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('product_duplicate_barcode_banner')),
        findsOneWidget,
      );
      expect(
        find.textContaining('already assigned to "Parle-G"'),
        findsOneWidget,
      );

      // Tap "Open Existing Item" -> navigates to Edit Product for Parle-G.
      final openExistingBtn = find.byKey(
        const ValueKey<String>('product_open_existing_btn'),
      );
      await tester.ensureVisible(openExistingBtn);
      await tester.tap(openExistingBtn);
      await tester.pumpAndSettle();

      expect(find.text('Edit Product'), findsOneWidget);
      expect(find.text('Parle-G'), findsOneWidget);
      expect(find.text('10.00'), findsOneWidget);
      expect(existing.id, greaterThan(0));
    },
  );

  testWidgets(
    'Edit mode supports persisted alias CRUD and preserves historical snapshots on price change',
    (WidgetTester tester) async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 11000,
          stockQty: 10000,
          lowStockQty: 2000,
        ),
      );

      // Create historical bill & label snapshots (`T11`).
      final billId = await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-1001',
              createdAt: '2026-12-08T08:00:00',
              subtotalPaise: 11000,
              totalPaise: 11000,
            ),
          );
      await db.into(db.billItems).insert(
            BillItemsCompanion.insert(
              billId: billId,
              productId: rice.id,
              nameSnapshot: 'Basmati Rice',
              qty: 1000,
              unitPricePaise: 11000,
              lineTotalPaise: 11000,
            ),
          );

      await pumpFormHost(
        tester,
        args: ProductFormArgs(productId: rice.id),
      );

      expect(find.text('Edit Product'), findsOneWidget);
      expect(find.text('Basmati Rice'), findsOneWidget);
      expect(find.text('110.00'), findsOneWidget);

      // Add and delete persisted alias via AliasEditorSheet.
      final manageFinder = find.byKey(
        const ValueKey<String>('product_manage_aliases_btn'),
      );
      await tester.ensureVisible(manageFinder);
      await tester.tap(manageFinder);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('alias_input_field')),
        'chawal',
      );
      await tester.tap(find.byKey(const ValueKey<String>('alias_add_btn')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AliasEditorSheet),
          matching: find.text('chawal (hi)'),
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('alias_input_field')),
        'rice',
      );
      await tester.tap(find.byKey(const ValueKey<String>('alias_lang_en')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('alias_add_btn')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AliasEditorSheet),
          matching: find.text('rice (en)'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('alias_delete_rice')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AliasEditorSheet),
          matching: find.text('rice (en)'),
        ),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('alias_sheet_close_btn')),
      );
      await tester.pumpAndSettle();

      // Update price to ₹125.00/kg and save.
      await tester.enterText(
        find.byKey(const ValueKey<String>('product_price_field')),
        '125',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('product_form_save_btn')),
      );
      await tester.pumpAndSettle();

      final updated = await productRepo.getById(rice.id);
      expect(updated!.pricePaise, 12500);

      final aliases = await productRepo.listAliasesForProduct(rice.id);
      expect(aliases.map((ProductAliasRow a) => a.alias), <String>['chawal']);

      final billItem = await db.select(db.billItems).getSingle();
      expect(billItem.unitPricePaise, 11000);
    },
  );
}
