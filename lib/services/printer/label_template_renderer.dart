// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Shared Riverpod provider for custom-template PDF/TSPL/ESC-POS rendering (`Phase 110`).
final labelTemplateRendererProvider = Provider<LabelTemplateRenderer>(
  (Ref ref) => LabelTemplateRenderer(),
);

/// Compiles customizable [LabelTemplate] layouts into A4 `3 × 8` / sticker PDFs,
/// TSPL2 thermal commands, and ESC/POS receipt-roll commands (`Phase 110`).
class LabelTemplateRenderer {
  LabelTemplateRenderer({PdfFontThemeLoader? fontThemeLoader})
      : _fontThemeLoader =
            fontThemeLoader ?? A4LabelPdfService.loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  /// Resolves display text or barcode payload for a template [type] and [item].
  static String resolveElementValue(
    LabelElementType type,
    A4LabelPdfItem item,
  ) {
    return switch (type) {
      LabelElementType.shopName => item.shopName.toUpperCase(),
      LabelElementType.productName => () {
          final local = item.localName?.trim();
          return (local == null || local.isEmpty)
              ? item.productName
              : '${item.productName} ($local)';
        }(),
      LabelElementType.mrpPrice => PaiseFormatter.format(item.pricePaise),
      LabelElementType.weightQty => item.qty == null
          ? 'Static Pack'
          : QuantityFormatter.format(item.qty!, item.unit),
      LabelElementType.unitRate =>
        'Rate: ${PaiseFormatter.format(item.unitPricePaise)}${item.unit.rateSuffix}',
      LabelElementType.code128Barcode ||
      LabelElementType.qrCode =>
        item.code,
      LabelElementType.packedDate => AppDates.formatDisplayDate(item.packedAt),
    };
  }

  /// Renders [items] using [template] into 100%-scale PDF bytes.
  ///
  /// When [template.presetSize] is [LabelPresetSize.a4ThreeByEight], arranges up
  /// to 24 stickers per A4 sheet; otherwise emits one exact-sized sticker page
  /// per item (`38 × 25 mm` or `50 × 25 mm`).
  Future<Uint8List> renderPdfBytes({
    required LabelTemplate template,
    required List<A4LabelPdfItem> items,
    A4LabelSheetConfig a4Config = const A4LabelSheetConfig(),
  }) async {
    final doc = await renderDocument(
      template: template,
      items: items,
      a4Config: a4Config,
    );
    return doc.save();
  }

  Future<pw.Document> renderDocument({
    required LabelTemplate template,
    required List<A4LabelPdfItem> items,
    A4LabelSheetConfig a4Config = const A4LabelSheetConfig(),
  }) async {
    template.validate();
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to render.');
    }
    for (final item in items) {
      if (item.code.trim().isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }
    }

    final theme = _cachedTheme ??= await _fontThemeLoader();
    final document = pw.Document(theme: theme);

    if (template.presetSize == LabelPresetSize.a4ThreeByEight) {
      const pageFormat = PdfPageFormat.a4;
      final cellSize = a4Config.resolveCellSize(pageFormat);
      final margin = pw.EdgeInsets.only(
        left: a4Config.marginLeftMm * PdfPageFormat.mm,
        right: a4Config.marginRightMm * PdfPageFormat.mm,
        top: a4Config.marginTopMm * PdfPageFormat.mm,
        bottom: a4Config.marginBottomMm * PdfPageFormat.mm,
      );
      final perPage = a4Config.labelsPerPage;
      final totalPages =
          A4LabelPdfService.pageCountFor(items.length, config: a4Config);

      for (var pageIdx = 0; pageIdx < totalPages; pageIdx++) {
        final start = pageIdx * perPage;
        final end =
            (start + perPage) > items.length ? items.length : start + perPage;
        final pageItems = items.sublist(start, end);

        document.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: margin,
            build: (pw.Context _) => _buildA4Grid(
              template: template,
              pageItems: pageItems,
              config: a4Config,
              cellWidth: cellSize.cellWidth,
              cellHeight: cellSize.cellHeight,
              barcodeFont: theme.defaultTextStyle.font,
            ),
          ),
        );
      }
      return document;
    }

    final stickerFormat = PdfPageFormat(
      template.presetSize.widthDeciMm / 10.0 * PdfPageFormat.mm,
      template.presetSize.heightDeciMm / 10.0 * PdfPageFormat.mm,
      marginAll: 0,
    );

    for (final item in items) {
      document.addPage(
        pw.Page(
          pageFormat: stickerFormat,
          margin: pw.EdgeInsets.zero,
          build: (pw.Context _) => _buildCustomSticker(
            template: template,
            item: item,
            targetWidthPt: stickerFormat.width,
            targetHeightPt: stickerFormat.height,
            barcodeFont: theme.defaultTextStyle.font,
          ),
        ),
      );
    }
    return document;
  }

  pw.Widget _buildA4Grid({
    required LabelTemplate template,
    required List<A4LabelPdfItem> pageItems,
    required A4LabelSheetConfig config,
    required double cellWidth,
    required double cellHeight,
    required pw.Font? barcodeFont,
  }) {
    final rowGap = config.rowGapMm * PdfPageFormat.mm;
    final colGap = config.columnGapMm * PdfPageFormat.mm;

    final rows = <pw.Widget>[];
    for (var r = 0; r < config.rows; r++) {
      final cells = <pw.Widget>[];
      for (var c = 0; c < config.columns; c++) {
        final idx = r * config.columns + c;
        final item = idx < pageItems.length ? pageItems[idx] : null;
        cells.add(
          pw.SizedBox(
            width: cellWidth,
            height: cellHeight,
            child: item == null
                ? pw.SizedBox.shrink()
                : _buildCustomSticker(
                    template: template,
                    item: item,
                    targetWidthPt: cellWidth,
                    targetHeightPt: cellHeight,
                    barcodeFont: barcodeFont,
                  ),
          ),
        );
        if (c < config.columns - 1 && colGap > 0) {
          cells.add(pw.SizedBox(width: colGap));
        }
      }
      rows.add(pw.Row(children: cells));
      if (r < config.rows - 1 && rowGap > 0) {
        rows.add(pw.SizedBox(height: rowGap));
      }
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: rows,
    );
  }

  pw.Widget _buildCustomSticker({
    required LabelTemplate template,
    required A4LabelPdfItem item,
    required double targetWidthPt,
    required double targetHeightPt,
    required pw.Font? barcodeFont,
  }) {
    final scaleX = targetWidthPt / template.presetSize.widthDeciMm;
    final scaleY = targetHeightPt / template.presetSize.heightDeciMm;

    final positionedChildren = <pw.Widget>[];
    for (final element in template.elements) {
      if (!element.visible) continue;
      final left = element.xDeciMm * scaleX;
      final top = element.yDeciMm * scaleY;
      final width = element.widthDeciMm * scaleX;
      final height = element.heightDeciMm * scaleY;
      final value = resolveElementValue(element.type, item);

      final pw.Widget child;
      if (element.type == LabelElementType.code128Barcode) {
        child = pw.BarcodeWidget(
          barcode: pw.Barcode.code128(),
          data: value,
          drawText: true,
          textStyle: pw.TextStyle(
            font: barcodeFont,
            fontSize: 6.0,
            color: PdfColors.black,
          ),
        );
      } else if (element.type == LabelElementType.qrCode) {
        child = pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: value,
          drawText: false,
        );
      } else {
        final align = switch (element.align) {
          LabelElementAlign.left => pw.TextAlign.left,
          LabelElementAlign.center => pw.TextAlign.center,
          LabelElementAlign.right => pw.TextAlign.right,
        };
        child = pw.Text(
          value,
          textAlign: align,
          maxLines: element.type == LabelElementType.productName ? 2 : 1,
          style: pw.TextStyle(
            fontSize: element.fontSizePt.toDouble(),
            fontWeight:
                element.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: element.type == LabelElementType.mrpPrice
                ? PdfColors.black
                : PdfColors.grey900,
          ),
        );
      }

      positionedChildren.add(
        pw.Positioned(
          left: left,
          top: top,
          child: pw.SizedBox(
            width: width,
            height: height,
            child: child,
          ),
        ),
      );
    }

    return pw.Container(
      width: targetWidthPt,
      height: targetHeightPt,
      decoration: template.showBorder
          ? pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
            )
          : null,
      child: pw.Stack(children: positionedChildren),
    );
  }

  /// Encodes [items] according to [template] into 203-dpi TSPL2 commands.
  Uint8List encodeTspl({
    required LabelTemplate template,
    required List<A4LabelPdfItem> items,
  }) {
    template.validate();
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to print.');
    }

    final widthMm = template.presetSize.widthMmRound;
    final heightMm = template.presetSize.heightMmRound;
    final buffer = StringBuffer();

    for (final item in items) {
      final code = sanitizeThermalText(item.code);
      if (code.isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }

      buffer
        ..write('SIZE $widthMm mm,$heightMm mm\r\n')
        ..write('GAP 2 mm,0 mm\r\n')
        ..write('DIRECTION 1\r\n')
        ..write('CLS\r\n');

      for (final element in template.elements) {
        if (!element.visible) continue;
        final xDot = LabelTemplateElement.to203DpiDots(element.xDeciMm);
        final yDot = LabelTemplateElement.to203DpiDots(element.yDeciMm);

        if (element.type == LabelElementType.code128Barcode) {
          final hDot =
              LabelTemplateElement.to203DpiDots(element.heightDeciMm).clamp(32, 160);
          buffer.write(
            'BARCODE $xDot,$yDot,"128",$hDot,1,0,2,4,"${_escapeTspl(code)}"\r\n',
          );
        } else if (element.type == LabelElementType.qrCode) {
          final cellWidth =
              (LabelTemplateElement.to203DpiDots(element.heightDeciMm) ~/ 25)
                  .clamp(2, 6);
          buffer.write(
            'QRCODE $xDot,$yDot,L,$cellWidth,A,0,"${_escapeTspl(code)}"\r\n',
          );
        } else {
          final rawValue = resolveElementValue(element.type, item);
          final sanitized = _escapeTspl(
            sanitizeThermalText(
              element.type == LabelElementType.mrpPrice
                  ? rawValue
                  : rawValue,
            ),
          );
          if (sanitized.isEmpty) continue;
          final fontId = element.fontSizePt >= 9 ? '2' : '1';
          buffer.write('TEXT $xDot,$yDot,"$fontId",0,1,1,"$sanitized"\r\n');
        }
      }

      buffer.write('PRINT 1,1\r\n');
    }

    return Uint8List.fromList(latin1.encode(buffer.toString()));
  }

  /// Encodes [items] according to [template] into ESC/POS thermal commands
  /// ordered top-to-bottom by element `yDeciMm`.
  Uint8List encodeEscPos({
    required LabelTemplate template,
    required List<A4LabelPdfItem> items,
  }) {
    template.validate();
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to print.');
    }

    final sorted = template.elements
        .where((LabelTemplateElement e) => e.visible)
        .toList(growable: false)
      ..sort((LabelTemplateElement a, LabelTemplateElement b) {
        final yCmp = a.yDeciMm.compareTo(b.yDeciMm);
        return yCmp != 0 ? yCmp : a.xDeciMm.compareTo(b.xDeciMm);
      });

    final builder = BytesBuilder();
    for (final item in items) {
      final code = sanitizeThermalText(item.code);
      if (code.isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }

      builder.add(const <int>[0x1B, 0x40]); // ESC @ initialize

      for (final element in sorted) {
        if (element.type == LabelElementType.code128Barcode) {
          final codeBytes = ascii.encode(code);
          final payload = <int>[0x7B, 0x42, ...codeBytes];
          builder
            ..add(const <int>[0x1B, 0x61, 0x01]) // center
            ..add(const <int>[0x1D, 0x48, 0x02]) // HRI below
            ..add(const <int>[0x1D, 0x68, 64]) // height 64 dots
            ..add(const <int>[0x1D, 0x77, 2]) // module width 2
            ..add(<int>[0x1D, 0x6B, 73, payload.length, ...payload]);
        } else if (element.type == LabelElementType.qrCode) {
          builder
            ..add(const <int>[0x1B, 0x61, 0x01])
            ..add(_encodeEscPosQr(code));
        } else {
          final text = sanitizeThermalText(
            resolveElementValue(element.type, item),
          );
          if (text.isEmpty) continue;
          final alignByte = switch (element.align) {
            LabelElementAlign.left => 0x00,
            LabelElementAlign.center => 0x01,
            LabelElementAlign.right => 0x02,
          };
          builder.add(<int>[0x1B, 0x61, alignByte]);
          if (element.bold) {
            builder.add(const <int>[0x1B, 0x45, 0x01]);
          }
          builder.add(ascii.encode('$text\n'));
          if (element.bold) {
            builder.add(const <int>[0x1B, 0x45, 0x00]);
          }
        }
      }

      builder
        ..add(const <int>[0x1B, 0x64, 3]) // feed 3 lines
        ..add(const <int>[0x1D, 0x56, 66, 0]); // partial cut
    }

    return builder.toBytes();
  }

  static List<int> _encodeEscPosQr(String data) {
    final dataBytes = utf8.encode(data);
    final len = dataBytes.length + 3;
    final pL = len & 0xFF;
    final pH = (len >> 8) & 0xFF;
    return <int>[
      0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00, // Model 2
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x05, // Module size 5
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x30, // ECC L
      0x1D, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30, ...dataBytes, // Store
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30, // Print
    ];
  }

  static String _escapeTspl(String raw) => raw.replaceAll('"', "'");
}
