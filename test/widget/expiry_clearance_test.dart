// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/products/expiry_clearance_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingLabelPrinter implements LabelPrinterService {
  _RecordingLabelPrinter({
    this.nextChannel = PrintOutputChannel.thermal,
    this.fallbackReason,
  });

  final PrintOutputChannel nextChannel;
  final String? fallbackReason;
  final List<List<A4LabelPdfItem>> printedBatches = <List<A4LabelPdfItem>>[];

  @override
  Future<PrintExecutionResult> printLabels(List<A4LabelPdfItem> labels) async {
    printedBatches.add(List<A4LabelPdfItem>.of(labels));
    return PrintExecutionResult(
      channel: nextChannel,
      fallbackReason: fallbackReason,
    );
  }

  @override
  Future<PrintExecutionResult> printReceipt(ReceiptPrintPayload receipt) async {
    return const PrintExecutionResult(channel: PrintOutputChannel.thermal);
  }
}

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;

  setUp(() async {
    clock = FixedClock(DateTime.utc(2026, 12, 20, 10, 0));
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    ).saveInitialSetup(
      name: 'Gupta Kirana',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedSampleBatches() async {
    final milk = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toned Milk 1L',
        unit: ProductUnit.piece,
        pricePaise: 6000,
        costPaise: 4800,
      ),
    );
    final curd = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Fresh Curd Cup',
        unit: ProductUnit.piece,
        pricePaise: 4000,
        costPaise: 3200,
      ),
    );
    final biscuits = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Digestive Biscuits',
        unit: ProductUnit.piece,
        pricePaise: 10000,
        costPaise: 7000,
      ),
    );
    final juice = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Mango Juice',
        unit: ProductUnit.piece,
        pricePaise: 5000,
        costPaise: 3800,
      ),
    );

    // Batch 1: Expired (-2d) -> blocked from clearance printing.
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: milk.id,
        qty: 4,
        costPaise: 4800,
        mrpPaise: 6000,
        batchNo: 'MLK-EXP',
        expiryDate: '2026-12-18',
      ),
    );
    // Batch 2: +5d (within 7d -> 25% OFF on ₹40.00 = ₹30.00, clamped to ₹32.00 cost floor).
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: curd.id,
        qty: 6,
        costPaise: 3200,
        mrpPaise: 4000,
        batchNo: 'CRD-5D',
        expiryDate: '2026-12-25',
      ),
    );
    // Batch 3: +12d (within 15d -> 15% OFF on ₹100.00 = ₹85.00).
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: biscuits.id,
        qty: 10,
        costPaise: 7000,
        mrpPaise: 10000,
        batchNo: 'BSC-12D',
        expiryDate: '2027-01-01',
      ),
    );
    // Batch 4: +25d (within 30d -> 10% OFF on ₹50.00 = ₹45.00).
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: juice.id,
        qty: 8,
        costPaise: 3800,
        mrpPaise: 5000,
        batchNo: 'JUC-25D',
        expiryDate: '2027-01-14',
      ),
    );
  }

  Future<void> pumpClearanceScreen(
    WidgetTester tester, {
    required LabelPrinterService printer,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(clock),
          labelPrinterServiceProvider.overrideWithValue(printer),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: const ExpiryClearanceScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'filters 7/15/30-day windows, enforces integer margin floor, adjusts markdown stepper, and prints single & batch clearance shelf labels',
    (WidgetTester tester) async {
      await seedSampleBatches();
      final printer = _RecordingLabelPrinter(
        nextChannel: PrintOutputChannel.thermal,
      );

      await pumpClearanceScreen(tester, printer: printer);

      // Default 30-day window shows all 4 lots (1 expired + 3 actionable).
      expect(find.text('Flagged: 4'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('clearance_batch_card_1')),
        findsOneWidget,
      );

      // Expired batch 1 must block clearance printing and show Write Off button.
      expect(
        find.byKey(const ValueKey<String>('clearance_print_label_btn_1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('clearance_writeoff_btn_1')),
        findsOneWidget,
      );

      // Scroll to Batch 2 (cost=3200p, price=4000p, 25% target -> clamped to ₹32.00).
      final listFinder = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('clearance_batch_card_2')),
        200,
        scrollable: listFinder,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('clearance_floor_badge_2')),
        findsOneWidget,
      );
      expect(find.textContaining('Clearance: ₹32.00'), findsOneWidget);

      // Verify >= 48dp touch targets on Print Shelf Label & stepper buttons.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('clearance_print_label_btn_2')),
        120,
        scrollable: listFinder,
      );
      final printBtnBox = tester.getSize(
        find.byKey(const ValueKey<String>('clearance_print_label_btn_2')),
      );
      expect(printBtnBox.height, greaterThanOrEqualTo(48.0));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('clearance_batch_card_3')),
        200,
        scrollable: listFinder,
      );
      await tester.pumpAndSettle();
      final incBtnBox = tester.getSize(
        find.byKey(const ValueKey<String>('clearance_inc_pct_btn_3')),
      );
      expect(incBtnBox.width, greaterThanOrEqualTo(48.0));
      expect(incBtnBox.height, greaterThanOrEqualTo(48.0));

      // Switch to +10% Margin floor -> Batch 3 (cost=7000p) floor = ceil(7000*10000/9000) = 7778p,
      // 15% off 10000 = 8500p (still above floor). Step +5% twice -> 25% -> 7500p clamped to 7778p!
      await tester.tap(find.byKey(const ValueKey<String>('clearance_floor_1000')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('clearance_inc_pct_btn_3')),
        200,
        scrollable: listFinder,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('clearance_inc_pct_btn_3')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('clearance_inc_pct_btn_3')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('clearance_floor_badge_3')),
        findsOneWidget,
      );
      expect(
        find.text('Clearance: ₹77.78/pc (22% OFF)'),
        findsOneWidget,
      );

      // One-tap Print Shelf Label on Batch 3 dispatches exact integer-paise label payload.
      final printBtn3 = find.byKey(
        const ValueKey<String>('clearance_print_label_btn_3'),
      );
      await tester.scrollUntilVisible(
        printBtn3,
        120,
        scrollable: listFinder,
      );
      await tester.ensureVisible(printBtn3);
      await tester.pumpAndSettle();
      await tester.tap(printBtn3);
      await tester.pumpAndSettle();

      expect(printer.printedBatches, hasLength(1));
      expect(printer.printedBatches.single, hasLength(1));
      final printedItem = printer.printedBatches.single.single;
      expect(printedItem.unitPricePaise, 7778);
      expect(printedItem.pricePaise, 7778);
      expect(printedItem.productName, contains('Digestive Biscuits'));
      expect(
        find.text('Sent Digestive Biscuits to thermal label printer.'),
        findsOneWidget,
      );

      // Switch to 15 Days window -> excludes 25d Juice (batch 4), keeps 3 flagged lots.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('clearance_window_15')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('clearance_window_15')));
      await tester.pumpAndSettle();
      expect(find.text('Flagged: 3'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('clearance_batch_card_4')),
        findsNothing,
      );

      // Switch to 7 Days window -> keeps expired + 5d Curd only.
      await tester.tap(find.byKey(const ValueKey<String>('clearance_window_7')));
      await tester.pumpAndSettle();
      expect(find.text('Flagged: 2'), findsOneWidget);
    },
  );

  testWidgets(
    'prints all actionable clearance labels and surfaces A4 PDF fallback notice when thermal transport falls back',
    (WidgetTester tester) async {
      await seedSampleBatches();
      final pdfFallbackPrinter = _RecordingLabelPrinter(
        nextChannel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer offline',
      );

      await pumpClearanceScreen(tester, printer: pdfFallbackPrinter);

      await tester.tap(
        find.byKey(const ValueKey<String>('clearance_print_all_btn')),
      );
      await tester.pumpAndSettle();

      expect(pdfFallbackPrinter.printedBatches, hasLength(1));
      // 3 non-expired batches printed (expired milk excluded).
      expect(pdfFallbackPrinter.printedBatches.single, hasLength(3));
      expect(
        find.text('Prepared A4 PDF fallback for 3 clearance label(s).'),
        findsOneWidget,
      );
    },
  );
}
