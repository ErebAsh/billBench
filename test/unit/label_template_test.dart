// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:billbench/services/printer/label_template_renderer.dart';
import 'package:billbench/services/printer/label_template_store.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  final sampleItem = A4LabelPdfItem(
    shopName: 'Sharma Kirana',
    productName: 'Sugar',
    localName: 'चीनी',
    unit: ProductUnit.kg,
    unitPricePaise: 4400,
    qty: 750,
    pricePaise: 3300,
    packedAt: DateTime(2026, 12, 27),
    code: 'SL1048',
  );

  group('LabelTemplate domain model', () {
    test('provides defaults for 38x25, 50x25, and A4 3x8 presets', () {
      final t38 = LabelTemplate.default38x25();
      final t50 = LabelTemplate.default50x25();
      final tA4 = LabelTemplate.defaultA43x8();

      expect(t38.presetSize.widthDeciMm, 380);
      expect(t38.presetSize.heightDeciMm, 250);
      expect(t50.presetSize.widthDeciMm, 500);
      expect(tA4.presetSize.widthDeciMm, 630);
      expect(t38.elementOf(LabelElementType.code128Barcode)!.visible, isTrue);
      expect(t38.elementOf(LabelElementType.qrCode)!.visible, isFalse);
    });

    test('snaps moves to 1 mm grid and enforces barcode quiet zones', () {
      final base = LabelTemplate.default50x25();

      // Move barcode far left -> must clamp at barcodeQuietZoneDeciMm (25 deciMm)
      final clampedLeft = base.moveElement(
        LabelElementType.code128Barcode,
        deltaXDeciMm: -200,
        deltaYDeciMm: 0,
      );
      final barcode = clampedLeft.elementOf(LabelElementType.code128Barcode)!;
      expect(barcode.xDeciMm, LabelTemplate.barcodeQuietZoneDeciMm);

      // Snap rounding: +14 deciMm snaps to +10 deciMm step from original x
      final moved = base.moveElement(
        LabelElementType.shopName,
        deltaXDeciMm: 14,
        deltaYDeciMm: 16,
      );
      final shop = moved.elementOf(LabelElementType.shopName)!;
      expect(shop.xDeciMm, 30); // 20 + 14 = 34 -> snaps to 30
      expect(shop.yDeciMm, 30); // 10 + 16 = 26 -> snaps to 30
    });
  });

  group('FileLabelTemplateStore', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_label_tpl_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists custom template positions and recovers from corrupt JSON', () async {
      final store = FileLabelTemplateStore(directoryProvider: () async => tempDir);
      final initial = await store.load();
      expect(initial.templates, hasLength(3));

      final modified = initial.activeTemplate.moveElement(
        LabelElementType.mrpPrice,
        deltaXDeciMm: -40,
        deltaYDeciMm: 20,
      );
      await store.save(
        LabelTemplateBundle(
          activeTemplateId: modified.id,
          templates: initial.templates
              .map((LabelTemplate t) => t.id == modified.id ? modified : t)
              .toList(),
        ),
      );

      final reloaded = await store.load();
      expect(
        reloaded.activeTemplate.elementOf(LabelElementType.mrpPrice)!.xDeciMm,
        modified.elementOf(LabelElementType.mrpPrice)!.xDeciMm,
      );

      final file = File(
        '${tempDir.path}${Platform.pathSeparator}${FileLabelTemplateStore.fileName}',
      );
      await file.writeAsString('{corrupt');
      final recovered = await store.load();
      expect(recovered.templates, hasLength(3));
    });
  });

  group('LabelTemplateRenderer', () {
    final renderer = LabelTemplateRenderer(
      fontThemeLoader: () async => pw.ThemeData.base(),
    );

    test('renders valid PDF bytes for 38x25, 50x25, and multi-page A4 3x8', () async {
      final pdf38 = await renderer.renderPdfBytes(
        template: LabelTemplate.default38x25(),
        items: <A4LabelPdfItem>[sampleItem],
      );
      expect(ascii.decode(pdf38.sublist(0, 5)), '%PDF-');

      final pdf50 = await renderer.renderPdfBytes(
        template: LabelTemplate.default50x25(),
        items: <A4LabelPdfItem>[sampleItem],
      );
      expect(ascii.decode(pdf50.sublist(0, 5)), '%PDF-');

      final batch26 = List<A4LabelPdfItem>.filled(26, sampleItem);
      final pdfA4 = await renderer.renderPdfBytes(
        template: LabelTemplate.defaultA43x8(),
        items: batch26,
      );
      expect(ascii.decode(pdfA4.sublist(0, 5)), '%PDF-');
    });

    test('encodes TSPL2 with exact 203-dpi dot coordinates & injection safety', () {
      final template = LabelTemplate.default38x25()
          .updateElement(LabelElementType.qrCode, visible: true);
      final unsafeItem = A4LabelPdfItem(
        shopName: 'Shop "Quote"\n\x1B',
        productName: 'Rice',
        unit: ProductUnit.kg,
        unitPricePaise: 6000,
        qty: 500,
        pricePaise: 3000,
        packedAt: DateTime(2026, 12, 27),
        code: 'SL42',
      );

      final tspl = latin1.decode(
        renderer.encodeTspl(
          template: template,
          items: <A4LabelPdfItem>[unsafeItem],
        ),
      );
      expect(tspl, contains('SIZE 38 mm,25 mm'));
      expect(tspl, contains('BARCODE 24,104,"128"'));
      expect(tspl, contains('QRCODE '));
      expect(tspl, contains("SHOP 'QUOTE'"));
      expect(tspl, isNot(contains('\x1B')));
      expect(tspl, endsWith('PRINT 1,1\r\n'));
    });

    test('encodes ESC/POS ordered top-to-bottom with Code 128 and QR', () {
      final template = LabelTemplate.default50x25()
          .updateElement(LabelElementType.qrCode, visible: true);
      final bytes = renderer.encodeEscPos(
        template: template,
        items: <A4LabelPdfItem>[sampleItem],
      );

      expect(bytes, isNotEmpty);
      final decoded = latin1.decode(bytes, allowInvalid: true);
      expect(decoded, contains('SHARMA KIRANA'));
      expect(decoded, contains('Rs.33.00'));
      // Code 128 command signature GS k 73
      expect(bytes.where((int b) => b == 0x1D).length, greaterThanOrEqualTo(4));
    });
  });
}
