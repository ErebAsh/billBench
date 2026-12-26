// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

List<A4LabelPdfItem> _makeLabels(int count) {
  final packedAt = DateTime(2026, 12, 8, 14, 0);
  return List<A4LabelPdfItem>.generate(count, (int i) {
    return A4LabelPdfItem(
      shopName: 'Sharma Kirana Store',
      productName: 'Sugar',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 750,
      pricePaise: 3300,
      packedAt: packedAt,
      code: 'SL${1001 + i}',
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late A4LabelPdfService service;

  setUp(() {
    service = A4LabelPdfService();
  });

  test(
    'buildPdf generates valid 100%-scale A4 3x8 PDFs for 1, 24, and 30 labels offline',
    () async {
      for (final entry in <({int count, int expectedPages})>[
        (count: 1, expectedPages: 1),
        (count: 24, expectedPages: 1),
        (count: 30, expectedPages: 2),
      ]) {
        final doc = await service.buildDocument(_makeLabels(entry.count));
        expect(doc.document.pdfPageList.pages.length, entry.expectedPages);

        final bytes = await service.buildPdf(_makeLabels(entry.count));
        expect(bytes.length, greaterThan(1000));
        expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
        expect(
          A4LabelPdfService.pageCountFor(entry.count),
          entry.expectedPages,
        );
      }
    },
  );

  test('buildPdf supports Static Pack (SP) items and custom sheet margins', () async {
    const customConfig = A4LabelSheetConfig(
      marginTopMm: 12.0,
      marginBottomMm: 12.0,
      marginLeftMm: 8.0,
      marginRightMm: 8.0,
      quietZoneMm: 5.0,
      showCellBorder: false,
    );

    final doc = await service.buildDocument(
      <A4LabelPdfItem>[
        A4LabelPdfItem(
          shopName: 'Gupta General Store',
          productName: 'Parle-G Gold',
          unit: ProductUnit.piece,
          unitPricePaise: 1000,
          qty: null,
          pricePaise: 1000,
          packedAt: DateTime(2026, 12, 8),
          code: 'SP7',
        ),
      ],
      config: customConfig,
    );
    expect(doc.document.pdfPageList.pages.length, 1);

    final bytes = await doc.save();
    expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
  });

  test('buildPdf rejects empty items, blank codes, and invalid grid configs', () async {
    await expectLater(
      service.buildPdf(const <A4LabelPdfItem>[]),
      throwsA(isA<ValidationFailure>()),
    );

    await expectLater(
      service.buildPdf(<A4LabelPdfItem>[
        A4LabelPdfItem(
          shopName: 'Shop',
          productName: 'Item',
          unit: ProductUnit.piece,
          unitPricePaise: 100,
          qty: 1,
          pricePaise: 100,
          packedAt: DateTime(2026, 12, 8),
          code: '   ',
        ),
      ]),
      throwsA(isA<ValidationFailure>()),
    );

    expect(
      () => const A4LabelSheetConfig(columns: 0).resolveCellSize(PdfPageFormat.a4),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => const A4LabelSheetConfig(marginLeftMm: 120, marginRightMm: 120)
          .resolveCellSize(PdfPageFormat.a4),
      throwsA(isA<ValidationFailure>()),
    );
  });
}
