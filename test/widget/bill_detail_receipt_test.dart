// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePrinterService implements LabelPrinterService {
  _FakePrinterService({required this.result});

  PrintExecutionResult result;
  ReceiptPrintPayload? lastReceipt;

  @override
  Future<PrintExecutionResult> printLabels(List<A4LabelPdfItem> labels) async =>
      result;

  @override
  Future<PrintExecutionResult> printReceipt(ReceiptPrintPayload receipt) async {
    lastReceipt = receipt;
    return result;
  }
}

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 15, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      phone: '9876543210',
    );
    productRepo = ProductRepository(db: db);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'F15 & F6: BillDetailScreen shares text/PDF receipts and prints via thermal or PDF fallback',
    (WidgetTester tester) async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 9000,
        ),
      );
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: rice.id,
              nameSnapshot: rice.name,
              unit: ProductUnit.kg,
              unitPricePaise: 9000,
              qty: 1000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 9000,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      String? sharedText;
      Uint8List? sharedPdf;
      String? sharedPdfName;
      final fakePrinter = _FakePrinterService(
        result: const PrintExecutionResult(
          channel: PrintOutputChannel.thermal,
        ),
      );

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            shopConfiguredProvider.overrideWithValue(true),
            labelPrinterServiceProvider.overrideWithValue(fakePrinter),
            billTextShareProvider.overrideWithValue(
              (String text, {String? subject}) async {
                sharedText = text;
              },
            ),
            billPdfShareProvider.overrideWithValue(
              (Uint8List bytes, String fileName) async {
                sharedPdf = bytes;
                sharedPdfName = fileName;
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: BillDetailScreen(billId: saved.bill.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final shareBtn = find.byKey(const ValueKey<String>('bill_share_btn'));
      final printBtn = find.byKey(const ValueKey<String>('bill_print_btn'));
      expect(shareBtn, findsOneWidget);
      expect(printBtn, findsOneWidget);
      expect(
        tester.getSize(shareBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      expect(
        tester.getSize(printBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      // 1. Share as formatted text (`F15`).
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('bill_share_options_sheet')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('bill_share_text_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedText, contains('Bill #BB-1001'));
      expect(sharedText, contains('Basmati Rice (1 kg)  ₹90.00'));

      // 2. Share as PDF (`F15`).
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('bill_share_pdf_btn')));
      await tester.pumpAndSettle();
      expect(sharedPdf, isNotNull);
      expect(sharedPdf!.length, greaterThan(500));
      expect(sharedPdfName, 'bill_BB-1001.pdf');

      // 3. Print thermal success + PDF fallback feedback (`F6`).
      await tester.tap(printBtn);
      await tester.pumpAndSettle();
      expect(fakePrinter.lastReceipt?.billNo, 'BB-1001');
      expect(
        find.text('Printed Bill #BB-1001 to thermal printer.'),
        findsOneWidget,
      );

      fakePrinter.result = const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer not paired; opened PDF receipt instead.',
      );
      await tester.tap(printBtn);
      await tester.pumpAndSettle();
      expect(
        find.text('Bluetooth printer not paired; opened PDF receipt instead.'),
        findsOneWidget,
      );
    },
  );
}
