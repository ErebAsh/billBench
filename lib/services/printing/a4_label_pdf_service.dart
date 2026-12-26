// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

typedef A4PdfPrintCallback = Future<void> Function(
  Uint8List pdfBytes,
  String jobName,
);
typedef A4PdfShareCallback = Future<void> Function(
  Uint8List pdfBytes,
  String fileName,
);
typedef PdfFontThemeLoader = Future<pw.ThemeData> Function();

/// Shared Riverpod provider for 100%-scale A4 `3 × 8` label PDF generation.
final a4LabelPdfServiceProvider = Provider<A4LabelPdfService>(
  (Ref ref) => A4LabelPdfService(),
);

/// Injectable OS print preview/spooler seam via `printing` (`F5`).
final a4PdfPrintProvider = Provider<A4PdfPrintCallback>((Ref ref) {
  return (Uint8List pdfBytes, String jobName) async {
    await Printing.layoutPdf(
      name: jobName,
      onLayout: (PdfPageFormat _) async => pdfBytes,
    );
  };
});

/// Injectable OS PDF share/save seam via `printing` (`F5`).
final a4PdfShareProvider = Provider<A4PdfShareCallback>((Ref ref) {
  return (Uint8List pdfBytes, String fileName) async {
    await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
  };
});

/// Immutable sticker-sheet layout configuration for A4 (`210 × 297 mm`) PDFs.
class A4LabelSheetConfig {
  const A4LabelSheetConfig({
    this.columns = 3,
    this.rows = 8,
    this.marginTopMm = 10.0,
    this.marginBottomMm = 10.0,
    this.marginLeftMm = 7.0,
    this.marginRightMm = 7.0,
    this.columnGapMm = 2.5,
    this.rowGapMm = 2.0,
    this.quietZoneMm = 4.0,
    this.showCellBorder = true,
  });

  final int columns;
  final int rows;
  final double marginTopMm;
  final double marginBottomMm;
  final double marginLeftMm;
  final double marginRightMm;
  final double columnGapMm;
  final double rowGapMm;
  final double quietZoneMm;
  final bool showCellBorder;

  int get labelsPerPage => columns * rows;

  /// Validates geometric bounds and returns exact sticker dimensions in points.
  ({double cellWidth, double cellHeight}) resolveCellSize(PdfPageFormat format) {
    if (columns <= 0 || rows <= 0) {
      throw const ValidationFailure(
        'A4 sheet columns and rows must both be positive.',
      );
    }
    if (marginTopMm < 0 ||
        marginBottomMm < 0 ||
        marginLeftMm < 0 ||
        marginRightMm < 0 ||
        columnGapMm < 0 ||
        rowGapMm < 0 ||
        quietZoneMm < 0) {
      throw const ValidationFailure(
        'A4 sheet margins, gaps, and quiet zones cannot be negative.',
      );
    }

    const mm = PdfPageFormat.mm;
    final availableW = format.width -
        (marginLeftMm + marginRightMm) * mm -
        (columns - 1) * columnGapMm * mm;
    final availableH = format.height -
        (marginTopMm + marginBottomMm) * mm -
        (rows - 1) * rowGapMm * mm;

    final cellWidth = availableW / columns;
    final cellHeight = availableH / rows;
    if (cellWidth <= 20 || cellHeight <= 20) {
      throw const ValidationFailure(
        'A4 margins/gaps leave insufficient space for label cells.',
      );
    }
    return (cellWidth: cellWidth, cellHeight: cellHeight);
  }
}

/// Single sticker item payload rendered into an A4 `3 × 8` PDF sheet cell.
class A4LabelPdfItem {
  const A4LabelPdfItem({
    required this.shopName,
    required this.productName,
    required this.unit,
    required this.unitPricePaise,
    required this.pricePaise,
    required this.packedAt,
    required this.code,
    this.localName,
    this.qty,
  });

  final String shopName;
  final String productName;
  final String? localName;
  final ProductUnit unit;
  final int unitPricePaise;
  final int? qty;
  final int pricePaise;
  final DateTime packedAt;
  final String code;
}

/// Generates 100%-scale A4 (`210 × 297 mm`, `3 × 8` grid) sticker-sheet PDFs
/// using bundled offline Noto Sans + Devanagari fonts (`F5`, `T14`).
class A4LabelPdfService {
  A4LabelPdfService({PdfFontThemeLoader? fontThemeLoader})
      : _fontThemeLoader = fontThemeLoader ?? loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  /// Loads bundled TTF fonts directly from app assets (zero network calls).
  static Future<pw.ThemeData> loadBundledOfflineTheme() async {
    final regularData = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
    final devRegularData = await rootBundle.load(
      'assets/fonts/NotoSansDevanagari-Regular.ttf',
    );
    final devBoldData = await rootBundle.load(
      'assets/fonts/NotoSansDevanagari-Bold.ttf',
    );

    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final devRegular = pw.Font.ttf(devRegularData);
    final devBold = pw.Font.ttf(devBoldData);

    return pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      fontFallback: <pw.Font>[devRegular, devBold],
    );
  }

  /// Computes total A4 pages required for [itemCount] stickers.
  static int pageCountFor(
    int itemCount, {
    A4LabelSheetConfig config = const A4LabelSheetConfig(),
  }) {
    if (itemCount <= 0) return 0;
    return (itemCount + config.labelsPerPage - 1) ~/ config.labelsPerPage;
  }

  /// Builds 100%-scale A4 PDF bytes for [items] arranged in a `3 × 8` grid.
  Future<Uint8List> buildPdf(
    List<A4LabelPdfItem> items, {
    A4LabelSheetConfig config = const A4LabelSheetConfig(),
  }) async {
    final document = await buildDocument(items, config: config);
    return document.save();
  }

  /// Builds the underlying [pw.Document] for [items] on A4 (`3 × 8` grid).
  Future<pw.Document> buildDocument(
    List<A4LabelPdfItem> items, {
    A4LabelSheetConfig config = const A4LabelSheetConfig(),
  }) async {
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to build PDF.');
    }
    for (final item in items) {
      if (item.code.trim().isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }
    }

    const pageFormat = PdfPageFormat.a4;
    final cellSize = config.resolveCellSize(pageFormat);
    final theme = _cachedTheme ??= await _fontThemeLoader();
    final document = pw.Document(theme: theme);

    final margin = pw.EdgeInsets.only(
      left: config.marginLeftMm * PdfPageFormat.mm,
      right: config.marginRightMm * PdfPageFormat.mm,
      top: config.marginTopMm * PdfPageFormat.mm,
      bottom: config.marginBottomMm * PdfPageFormat.mm,
    );

    final perPage = config.labelsPerPage;
    final totalPages = pageCountFor(items.length, config: config);

    for (var pageIdx = 0; pageIdx < totalPages; pageIdx++) {
      final start = pageIdx * perPage;
      final end = (start + perPage) > items.length
          ? items.length
          : start + perPage;
      final pageItems = items.sublist(start, end);

      document.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: margin,
          build: (pw.Context _) => _buildPageGrid(
            pageItems: pageItems,
            config: config,
            cellWidth: cellSize.cellWidth,
            cellHeight: cellSize.cellHeight,
            barcodeFont: theme.defaultTextStyle.font,
          ),
        ),
      );
    }

    return document;
  }

  pw.Widget _buildPageGrid({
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
        final itemIdx = r * config.columns + c;
        final item = itemIdx < pageItems.length ? pageItems[itemIdx] : null;
        cells.add(
          pw.SizedBox(
            width: cellWidth,
            height: cellHeight,
            child: item == null
                ? pw.SizedBox.shrink()
                : _buildStickerCell(
                    item: item,
                    config: config,
                    cellHeight: cellHeight,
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

  pw.Widget _buildStickerCell({
    required A4LabelPdfItem item,
    required A4LabelSheetConfig config,
    required double cellHeight,
    required pw.Font? barcodeFont,
  }) {
    final trimmedLocal = item.localName?.trim();
    final itemTitle = (trimmedLocal == null || trimmedLocal.isEmpty)
        ? item.productName
        : '${item.productName} ($trimmedLocal)';
    final qtyLabel = item.qty == null
        ? 'Static Pack'
        : QuantityFormatter.format(item.qty!, item.unit);
    final priceLabel = PaiseFormatter.format(item.pricePaise);
    final rateLabel =
        'Rate: ${PaiseFormatter.format(item.unitPricePaise)}${item.unit.rateSuffix}';
    final dateLabel = AppDates.formatDisplayDate(item.packedAt);
    final barcodeHeight = (cellHeight * 0.36).clamp(24.0, 38.0);

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      decoration: config.showCellBorder
          ? pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
            )
          : null,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  item.shopName.toUpperCase(),
                  maxLines: 1,
                  style: pw.TextStyle(
                    fontSize: 6.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey800,
                  ),
                ),
              ),
              pw.SizedBox(width: 4),
              pw.Text(
                dateLabel,
                style: const pw.TextStyle(
                  fontSize: 6.0,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      itemTitle,
                      maxLines: 1,
                      style: pw.TextStyle(
                        fontSize: 8.0,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      '$qtyLabel  |  $rateLabel',
                      maxLines: 1,
                      style: const pw.TextStyle(
                        fontSize: 6.5,
                        color: PdfColors.grey800,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 4),
              pw.Text(
                priceLabel,
                style: pw.TextStyle(
                  fontSize: 9.0,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
          pw.Container(
            color: PdfColors.white,
            padding: pw.EdgeInsets.symmetric(
              horizontal: config.quietZoneMm * PdfPageFormat.mm,
            ),
            child: pw.BarcodeWidget(
              barcode: pw.Barcode.code128(),
              data: item.code.trim(),
              height: barcodeHeight,
              drawText: true,
              textStyle: pw.TextStyle(
                font: barcodeFont,
                fontNormal: barcodeFont,
                fontBold: barcodeFont,
                fontSize: 7.0,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
