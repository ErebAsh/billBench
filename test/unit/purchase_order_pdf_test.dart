// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/inventory/reorder_forecaster.dart';
import 'package:billbench/features/products/po_preview_sheet.dart';
import 'package:billbench/services/printer/purchase_order_pdf_service.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingThermalTransport implements BluetoothThermalTransport {
  _RecordingThermalTransport({required this.configured});

  final bool configured;
  final List<Uint8List> sentFrames = <Uint8List>[];

  @override
  bool get isConfigured => configured;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    sentFrames.add(bytes);
  }
}

PurchaseOrderDraft _sampleDraft({int itemCount = 3}) {
  final sampleLines = <PurchaseOrderLineInput>[
    const PurchaseOrderLineInput(
      skuCode: 'SP101',
      productName: 'Assam Tea 250g',
      localName: 'असम चाय',
      unit: ProductUnit.piece,
      requestedQty: 12,
      lastCostPaise: 9250,
      packLabel: '1 pc',
    ),
    const PurchaseOrderLineInput(
      skuCode: 'SP102',
      productName: 'Toor Dal Loose',
      localName: 'तूर दाल',
      unit: ProductUnit.kg,
      requestedQty: 7500, // 7.5 kg * ₹133.00/kg = ₹997.50 (99750p)
      lastCostPaise: 13300,
      packLabel: '1 kg',
    ),
    const PurchaseOrderLineInput(
      skuCode: 'SP103',
      productName: 'Mustard Oil',
      localName: 'सरसों तेल',
      unit: ProductUnit.litre,
      requestedQty: 3250, // 3.25 L * ₹145.00/L = ₹471.25 (47125p)
      lastCostPaise: 14500,
      packLabel: '1 L',
    ),
  ];

  final lines = List<PurchaseOrderLineInput>.generate(itemCount, (int idx) {
    final template = sampleLines[idx % sampleLines.length];
    return PurchaseOrderLineInput(
      skuCode: '${template.skuCode}-$idx',
      productName: '${template.productName} #$idx',
      localName: template.localName,
      unit: template.unit,
      requestedQty: template.requestedQty,
      lastCostPaise: template.lastCostPaise,
      packLabel: template.packLabel,
    );
  });

  return PurchaseOrderDraft(
    poNumber: 'PO-20261228-1',
    issuedAt: DateTime(2026, 12, 28, 10, 30),
    shopName: 'Sharma Kirana Store',
    shopPhone: '9876543210',
    shopAddress: 'Main Bazaar, Sector 4',
    supplierName: 'Gupta Wholesale Agency',
    supplierPhone: '9123456789',
    notes: 'Deliver before 11 AM',
    lines: lines,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 163 PurchaseOrderPdfService Integer Math, PDF & Thermal Bytes', () {
    test('computes exact integer line totals and grand total across units', () {
      final draft = _sampleDraft(itemCount: 3);
      final summary = PurchaseOrderPdfService.computeSummary(draft);

      expect(summary.totalLineCount, 3);
      // 12 * 9250 = 111000p (₹1,110.00)
      expect(summary.lines[0].lineTotalPaise, 111000);
      // (13300 * 7500 + 500) ~/ 1000 = 99750p (₹997.50)
      expect(summary.lines[1].lineTotalPaise, 99750);
      // (14500 * 3250 + 500) ~/ 1000 = 47125p (₹471.25)
      expect(summary.lines[2].lineTotalPaise, 47125);
      expect(summary.grandTotalPaise, 111000 + 99750 + 47125);
    });

    test('bridges SupplierReorderGroup into exact PurchaseOrderDraft', () {
      final plan = ReorderForecaster.buildPlan(
        inputs: <SkuForecastInput>[
          SkuForecastInput(
            productId: 42,
            name: 'Amul Butter 100g',
            localName: 'मक्खन',
            unit: ProductUnit.piece,
            currentStockQty: 0,
            lowStockQty: 5,
            unitCostPaise: 5200,
            sellingPricePaise: 5800,
            packSizeQty: 5,
            supplierId: 7,
            supplierName: 'Dairy Hub',
            supplierPhone: '9988776655',
            dailyHistory: List<SkuDailyDemandPoint>.generate(
              7,
              (int i) => SkuDailyDemandPoint(
                date: '2026-12-2${i + 1}',
                soldQty: 2,
                endOfDayStockQty: 10,
              ),
            ),
          ),
        ],
      );

      final group = plan.supplierGroups.single;
      final draft = PurchaseOrderDraft.fromSupplierGroup(
        group: group,
        poNumber: 'PO-20261228-7',
        issuedAt: DateTime(2026, 12, 28),
        shopName: 'Sharma Kirana',
      );
      final summary = PurchaseOrderPdfService.computeSummary(draft);
      expect(draft.supplierName, 'Dairy Hub');
      expect(summary.lines.single.input.skuCode, 'SP42');
      expect(summary.lines.single.input.packLabel, '5 pc');
      expect(summary.grandTotalPaise, group.totalAllocatedCostPaise);
    });

    test('generates valid bilingual multi-page A4 PDF and 80mm roll PDF bytes', () async {
      final service = PurchaseOrderPdfService();

      // 28 bilingual items forces multi-page A4 table layout cleanly.
      final largeDraft = _sampleDraft(itemCount: 28);
      final a4Bytes = await service.buildPdf(
        largeDraft,
        format: PurchaseOrderSheetFormat.a4,
      );
      expect(a4Bytes.length, greaterThan(3000));
      expect(ascii.decode(a4Bytes.sublist(0, 5)), '%PDF-');

      // 80mm continuous slip PDF layout.
      final smallDraft = _sampleDraft(itemCount: 3);
      final rollBytes = await service.buildPdf(
        smallDraft,
        format: PurchaseOrderSheetFormat.roll80mm,
      );
      expect(rollBytes.length, greaterThan(2000));
      expect(ascii.decode(rollBytes.sublist(0, 5)), '%PDF-');
    });

    test('encodes sanitized 80mm ESC/POS bytes with totals and cut commands', () {
      final draft = _sampleDraft(itemCount: 3);
      final escBytes = PurchaseOrderPdfService.encodeThermalEscPos(draft);

      // Starts with ESC @ [0x1B, 0x40] and ends with GS V 66 0 partial cut.
      expect(escBytes.sublist(0, 2), <int>[0x1B, 0x40]);
      expect(escBytes.sublist(escBytes.length - 4), <int>[0x1D, 0x56, 0x42, 0x00]);

      final text = latin1.decode(escBytes, allowInvalid: true);
      expect(text, contains('PURCHASE ORDER / RESTOCK SLIP'));
      expect(text, contains('PO: PO-20261228-1'));
      expect(text, contains('Supplier: Gupta Wholesale Agency'));
      expect(text, contains('[SP101-0] Assam Tea 250g #0'));
      expect(text, contains('EST. TOTAL: Rs.2,578.75'));
    });

    test('validates required PO fields and positive quantities', () {
      final emptyDraft = _sampleDraft(itemCount: 0);
      expect(
        () => PurchaseOrderPdfService.computeSummary(emptyDraft),
        throwsA(isA<ValidationFailure>()),
      );

      final zeroQtyDraft = PurchaseOrderDraft(
        poNumber: 'PO-1',
        issuedAt: DateTime(2026, 12, 28),
        shopName: 'Shop',
        supplierName: 'Supplier',
        lines: const <PurchaseOrderLineInput>[
          PurchaseOrderLineInput(
            skuCode: 'SP1',
            productName: 'Item',
            unit: ProductUnit.piece,
            requestedQty: 0,
            lastCostPaise: 1000,
          ),
        ],
      );
      expect(
        () => PurchaseOrderPdfService.computeSummary(zeroQtyDraft),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 163 PoPreviewSheet UI', () {
    testWidgets(
      'supports A4 PDF print, 80mm thermal ESC/POS dispatch, and PDF share at 360x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final printedJobs = <(String, Uint8List)>[];
        final sharedFiles = <(String, Uint8List)>[];
        final thermal = _RecordingThermalTransport(configured: true);
        final draft = _sampleDraft(itemCount: 3);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              a4PdfPrintProvider.overrideWithValue(
                (Uint8List bytes, String name) async =>
                    printedJobs.add((name, bytes)),
              ),
              a4PdfShareProvider.overrideWithValue(
                (Uint8List bytes, String name) async =>
                    sharedFiles.add((name, bytes)),
              ),
              bluetoothThermalTransportProvider.overrideWithValue(thermal),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (BuildContext ctx) => Center(
                    child: FilledButton(
                      onPressed: () =>
                          unawaited(PoPreviewSheet.show(ctx, draft: draft)),
                      child: const Text('Open PO'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open PO'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('po_preview_sheet')), findsOneWidget);
        expect(find.text('Gupta Wholesale Agency'), findsOneWidget);
        expect(find.textContaining('₹2,578.75'), findsOneWidget);

        // Print A4 PDF.
        await tester.tap(find.byKey(const ValueKey<String>('po_print_btn')));
        await tester.pumpAndSettle();
        expect(printedJobs, hasLength(1));
        expect(printedJobs.single.$1, 'PO_PO-20261228-1.pdf');
        expect(ascii.decode(printedJobs.single.$2.sublist(0, 5)), '%PDF-');

        // Share A4 PDF.
        await tester.tap(find.byKey(const ValueKey<String>('po_share_pdf_btn')));
        await tester.pumpAndSettle();
        expect(sharedFiles, hasLength(1));
        expect(sharedFiles.single.$1, 'PO_PO-20261228-1.pdf');

        // Switch to 80mm Thermal Slip -> sends raw ESC/POS bytes cleanly.
        await tester.tap(
          find.byKey(const ValueKey<String>('po_format_roll80mm')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Print 80mm'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('po_print_btn')));
        await tester.pumpAndSettle();
        expect(thermal.sentFrames, hasLength(1));
        expect(
          latin1.decode(thermal.sentFrames.single, allowInvalid: true),
          contains('EST. TOTAL: Rs.2,578.75'),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
