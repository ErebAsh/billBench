// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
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
import 'package:billbench/domain/digital_bill/fragment_codec.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 17, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana Store',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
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

  Future<SavedBillSummary> seedBillWithItemCount(int count) async {
    final lines = <CartLine>[];
    for (var i = 1; i <= count; i++) {
      final product = await productRepo.upsertProduct(
        ProductUpsertInput(
          name: 'Product $i',
          unit: ProductUnit.piece,
          pricePaise: 1000,
        ),
      );
      lines.add(
        CartLine(
          productId: product.id,
          nameSnapshot: product.name,
          unit: ProductUnit.piece,
          unitPricePaise: 1000,
          qty: 1,
        ),
      );
    }

    return billRepo.saveBill(
      CheckoutDraft(
        lines: lines,
        discountPaise: 0,
        cashPaise: count * 1000,
        upiPaise: 0,
        khataPaise: 0,
      ),
    );
  }

  testWidgets(
    'B1 & B6: ScanBillQrSheet renders #-fragment QR for 5 items and falls back to Share PDF/Text for 30 items',
    (WidgetTester tester) async {
      final fiveItemBill = await seedBillWithItemCount(5);
      final thirtyItemBill = await seedBillWithItemCount(30);

      String? sharedText;
      Uint8List? sharedPdf;

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. 5-item bill -> renders Digital Bill QR code (`B1`).
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            shopConfiguredProvider.overrideWithValue(true),
            billTextShareProvider.overrideWithValue(
              (String text, {String? subject}) async {
                sharedText = text;
              },
            ),
            billPdfShareProvider.overrideWithValue(
              (Uint8List bytes, String fileName) async {
                sharedPdf = bytes;
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: BillDetailScreen(billId: fiveItemBill.bill.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scanQrBtn = find.byKey(const ValueKey<String>('bill_scan_qr_btn'));
      await tester.dragUntilVisible(
        scanQrBtn,
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(scanQrBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      await tester.tap(scanQrBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('scan_bill_qr_sheet')),
        findsOneWidget,
      );
      final qrWidget = tester.widget<BarcodeWidget>(
        find.byKey(const ValueKey<String>('bill_digital_qr_barcode')),
      );
      final decoded = FragmentCodec.decode(utf8.decode(qrWidget.data));
      expect(decoded.billNo, 'BB-1001');
      expect(decoded.items.length, 5);
      expect(decoded.totalPaise, 5000);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // 2. 30-item bill -> automatically switches to file-share fallback (`B6`).
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            shopConfiguredProvider.overrideWithValue(true),
            billTextShareProvider.overrideWithValue(
              (String text, {String? subject}) async {
                sharedText = text;
              },
            ),
            billPdfShareProvider.overrideWithValue(
              (Uint8List bytes, String fileName) async {
                sharedPdf = bytes;
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: BillDetailScreen(billId: thirtyItemBill.bill.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        scanQrBtn,
        find.byType(ListView),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      await tester.tap(scanQrBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('bill_qr_too_long_notice')),
        findsOneWidget,
      );
      expect(find.textContaining('Bill too long for QR (30 items).'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('bill_digital_qr_barcode')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('bill_qr_fallback_pdf_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedPdf, isNotNull);

      await tester.tap(
        find.byKey(const ValueKey<String>('bill_qr_fallback_text_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedText, contains('Bill #BB-1002'));
    },
  );
}
