// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/inventory/reorder_forecaster.dart';
import 'package:billbench/domain/pricing/line_calculator.dart' as line_calc;
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Shared Riverpod provider for bilingual A4 & 80mm Supplier PO PDF generation (`Phase 163`).
final purchaseOrderPdfServiceProvider = Provider<PurchaseOrderPdfService>(
  (Ref ref) => PurchaseOrderPdfService(),
);

/// Printable form factor for supplier purchase orders (`Phase 163`).
enum PurchaseOrderSheetFormat {
  a4('A4 Order Sheet'),
  roll80mm('80mm Thermal Slip');

  const PurchaseOrderSheetFormat(this.label);

  final String label;
}

/// Single SKU line included in a supplier restock purchase order (`Phase 163`).
class PurchaseOrderLineInput {
  const PurchaseOrderLineInput({
    required this.skuCode,
    required this.productName,
    required this.unit,
    required this.requestedQty,
    required this.lastCostPaise,
    this.localName,
    this.packLabel,
  });

  final String skuCode;
  final String productName;
  final String? localName;
  final ProductUnit unit;

  /// Base-unit quantity requested (`pieces`, `grams`, or `millilitres`).
  final int requestedQty;

  /// Last purchase cost per [unit] (`piece`, `kg`, or `litre`) in integer paise.
  final int lastCostPaise;

  /// Display pack/unit descriptor (defaults to [ProductUnit.shortLabel]).
  final String? packLabel;

  String get effectivePackLabel {
    final trimmed = packLabel?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return unit.shortLabel;
  }

  /// Exact integer-paise line total computed via `line_calculator`.
  int get lineTotalPaise =>
      line_calc.lineTotalPaise(lastCostPaise, requestedQty, unit);
}

/// Validated immutable Purchase Order document input (`Phase 163`).
class PurchaseOrderDraft {
  const PurchaseOrderDraft({
    required this.poNumber,
    required this.issuedAt,
    required this.shopName,
    required this.supplierName,
    required this.lines,
    this.shopPhone,
    this.shopAddress,
    this.supplierPhone,
    this.notes,
    this.bilingualHindi = true,
  });

  /// Builds a clean supplier purchase order from a Phase 161 [SupplierReorderGroup].
  factory PurchaseOrderDraft.fromSupplierGroup({
    required SupplierReorderGroup group,
    required String poNumber,
    required DateTime issuedAt,
    required String shopName,
    String? shopPhone,
    String? shopAddress,
    String? notes,
    bool bilingualHindi = true,
    bool preferAllocatedQty = true,
  }) {
    final lines = <PurchaseOrderLineInput>[];
    for (final rec in group.items) {
      final qty = preferAllocatedQty && rec.allocatedQty > 0
          ? rec.allocatedQty
          : (preferAllocatedQty && group.includedCount > 0
              ? 0
              : rec.suggestedOrderQty);
      if (qty <= 0) continue;

      final packText = rec.input.packSizeQty > 1
          ? QuantityFormatter.format(rec.input.packSizeQty, rec.input.unit)
          : rec.input.unit.shortLabel;

      lines.add(
        PurchaseOrderLineInput(
          skuCode: 'SP${rec.input.productId}',
          productName: rec.input.name,
          localName: rec.input.localName,
          unit: rec.input.unit,
          requestedQty: qty,
          lastCostPaise: rec.input.unitCostPaise,
          packLabel: packText,
        ),
      );
    }

    return PurchaseOrderDraft(
      poNumber: poNumber,
      issuedAt: issuedAt,
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      shopPhone: shopPhone,
      shopAddress: shopAddress,
      supplierName: group.supplierName,
      supplierPhone: group.supplierPhone,
      notes: notes,
      lines: lines,
      bilingualHindi: bilingualHindi,
    );
  }

  final String poNumber;
  final DateTime issuedAt;
  final String shopName;
  final String? shopPhone;
  final String? shopAddress;
  final String supplierName;
  final String? supplierPhone;
  final String? notes;
  final List<PurchaseOrderLineInput> lines;
  final bool bilingualHindi;

  PurchaseOrderDraft copyWith({
    bool? bilingualHindi,
    String? notes,
  }) {
    return PurchaseOrderDraft(
      poNumber: poNumber,
      issuedAt: issuedAt,
      shopName: shopName,
      shopPhone: shopPhone,
      shopAddress: shopAddress,
      supplierName: supplierName,
      supplierPhone: supplierPhone,
      notes: notes ?? this.notes,
      lines: lines,
      bilingualHindi: bilingualHindi ?? this.bilingualHindi,
    );
  }
}

/// Validated line item with precomputed exact integer-paise subtotal.
class PurchaseOrderLineComputed {
  const PurchaseOrderLineComputed({
    required this.lineNumber,
    required this.input,
    required this.lineTotalPaise,
  });

  final int lineNumber;
  final PurchaseOrderLineInput input;
  final int lineTotalPaise;
}

/// Reconciled integer-paise totals for a validated [PurchaseOrderDraft].
class PurchaseOrderSummary {
  const PurchaseOrderSummary({
    required this.lines,
    required this.grandTotalPaise,
    required this.totalLineCount,
  });

  final List<PurchaseOrderLineComputed> lines;
  final int grandTotalPaise;
  final int totalLineCount;
}

/// Generates offline bilingual English/Hindi supplier restock Purchase Orders
/// as A4 multi-page PDFs, 80mm thermal PDFs, and 80mm ESC/POS byte frames (`Phase 163`).
class PurchaseOrderPdfService {
  PurchaseOrderPdfService({PdfFontThemeLoader? fontThemeLoader})
      : _fontThemeLoader =
            fontThemeLoader ?? A4LabelPdfService.loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  static const List<int> _escInit = <int>[0x1B, 0x40];
  static const List<int> _alignLeft = <int>[0x1B, 0x61, 0x00];
  static const List<int> _alignCenter = <int>[0x1B, 0x61, 0x01];
  static const List<int> _boldOn = <int>[0x1B, 0x45, 0x01];
  static const List<int> _boldOff = <int>[0x1B, 0x45, 0x00];
  static const List<int> _feed3 = <int>[0x1B, 0x64, 0x03];
  static const List<int> _partialCut = <int>[0x1D, 0x56, 0x42, 0x00];

  /// Validates [draft] and computes exact integer-paise line & grand totals.
  static PurchaseOrderSummary computeSummary(PurchaseOrderDraft draft) {
    if (draft.poNumber.trim().isEmpty) {
      throw const ValidationFailure('Purchase Order number cannot be empty.');
    }
    if (draft.supplierName.trim().isEmpty) {
      throw const ValidationFailure('Supplier name is required for PO.');
    }
    if (draft.lines.isEmpty) {
      throw const ValidationFailure(
        'Purchase Order requires at least one requested SKU.',
      );
    }

    final computedLines = <PurchaseOrderLineComputed>[];
    var grandTotal = 0;

    for (var i = 0; i < draft.lines.length; i++) {
      final line = draft.lines[i];
      if (line.skuCode.trim().isEmpty || line.productName.trim().isEmpty) {
        throw ValidationFailure('Line ${i + 1} is missing SKU code or name.');
      }
      if (line.requestedQty <= 0) {
        throw ValidationFailure(
          'Requested quantity for ${line.productName} must be greater than zero.',
        );
      }
      if (line.lastCostPaise < 0) {
        throw ValidationFailure(
          'Last cost for ${line.productName} cannot be negative.',
        );
      }

      final lineTotal = line.lineTotalPaise;
      grandTotal += lineTotal;
      computedLines.add(
        PurchaseOrderLineComputed(
          lineNumber: i + 1,
          input: line,
          lineTotalPaise: lineTotal,
        ),
      );
    }

    return PurchaseOrderSummary(
      lines: List<PurchaseOrderLineComputed>.unmodifiable(computedLines),
      grandTotalPaise: grandTotal,
      totalLineCount: computedLines.length,
    );
  }

  /// Builds 80mm thermal ESC/POS command bytes (`48`-col ASCII safe) for direct
  /// Bluetooth printer dispatch (`Phase 163`).
  static Uint8List encodeThermalEscPos(PurchaseOrderDraft draft) {
    final summary = computeSummary(draft);
    final shop = sanitizeThermalText(draft.shopName);
    final supplier = sanitizeThermalText(draft.supplierName);
    final poNo = sanitizeThermalText(draft.poNumber);
    final dateStr = AppDates.formatDisplayDate(draft.issuedAt);
    const divider = '------------------------------------------------\n';

    final bytes = BytesBuilder()
      ..add(_escInit)
      ..add(_alignCenter)
      ..add(_boldOn)
      ..add(ascii.encode('${shop.isEmpty ? 'BILLBENCH SHOP' : shop}\n'))
      ..add(ascii.encode('PURCHASE ORDER / RESTOCK SLIP\n'))
      ..add(_boldOff)
      ..add(_alignLeft)
      ..add(ascii.encode('PO: $poNo   Date: $dateStr\n'))
      ..add(ascii.encode('Supplier: $supplier\n'));

    final supPhone = sanitizeThermalText(draft.supplierPhone ?? '');
    if (supPhone.isNotEmpty) {
      bytes.add(ascii.encode('Ph: $supPhone\n'));
    }

    bytes
      ..add(ascii.encode(divider))
      ..add(_boldOn)
      ..add(ascii.encode('SKU / Item          Pack    Cost     Qty   Total\n'))
      ..add(_boldOff)
      ..add(ascii.encode(divider));

    for (final row in summary.lines) {
      final item = row.input;
      final name = sanitizeThermalText(item.productName);
      final sku = sanitizeThermalText(item.skuCode);
      final pack = sanitizeThermalText(item.effectivePackLabel);
      final costStr = sanitizeThermalText(
        PaiseFormatter.format(item.lastCostPaise, useGrouping: false),
      );
      final qtyStr = sanitizeThermalText(
        QuantityFormatter.format(item.requestedQty, item.unit),
      );
      final totalStr = sanitizeThermalText(
        PaiseFormatter.format(row.lineTotalPaise, useGrouping: false),
      );

      bytes.add(ascii.encode('${row.lineNumber}. [$sku] $name\n'));
      bytes.add(
        ascii.encode(
          '   Pack:$pack  @$costStr  x$qtyStr  => $totalStr\n',
        ),
      );
    }

    final grandStr = sanitizeThermalText(
      PaiseFormatter.format(summary.grandTotalPaise),
    );
    bytes
      ..add(ascii.encode(divider))
      ..add(_boldOn)
      ..add(
        ascii.encode(
          'Items: ${summary.totalLineCount}   EST. TOTAL: $grandStr\n',
        ),
      )
      ..add(_boldOff);

    final notes = sanitizeThermalText(draft.notes ?? '');
    if (notes.isNotEmpty) {
      bytes.add(ascii.encode('Note: $notes\n'));
    }

    bytes
      ..add(_feed3)
      ..add(_partialCut);

    return bytes.toBytes();
  }

  /// Generates printable PDF bytes in either A4 sheet or 80mm thermal slip format.
  Future<Uint8List> buildPdf(
    PurchaseOrderDraft draft, {
    PurchaseOrderSheetFormat format = PurchaseOrderSheetFormat.a4,
  }) async {
    final document = await buildDocument(draft, format: format);
    return document.save();
  }

  /// Builds the underlying [pw.Document] for [draft] in [format].
  Future<pw.Document> buildDocument(
    PurchaseOrderDraft draft, {
    PurchaseOrderSheetFormat format = PurchaseOrderSheetFormat.a4,
  }) async {
    final summary = computeSummary(draft);
    final theme = _cachedTheme ??= await _fontThemeLoader();
    final document = pw.Document(theme: theme);

    if (format == PurchaseOrderSheetFormat.roll80mm) {
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          build: (pw.Context _) => _build80mmSlip(draft, summary),
        ),
      );
      return document;
    }

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        header: (pw.Context ctx) => ctx.pageNumber == 1
            ? _buildA4Header(draft)
            : _buildContinuationHeader(draft, ctx.pageNumber, ctx.pagesCount),
        footer: (pw.Context ctx) => _buildA4Footer(ctx),
        build: (pw.Context _) => <pw.Widget>[
          pw.SizedBox(height: 12),
          _buildA4LinesTable(draft, summary),
          pw.SizedBox(height: 12),
          _buildA4SummaryBlock(draft, summary),
        ],
      ),
    );
    return document;
  }

  pw.Widget _buildA4Header(PurchaseOrderDraft draft) {
    final bi = draft.bilingualHindi;
    final cleanShop = draft.shopName.trim().isEmpty
        ? 'BillBench Shop'
        : draft.shopName.trim();
    final dateLabel = AppDates.formatDisplayDate(draft.issuedAt);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromInt(0xFFF7F9F4),
            border: pw.Border.all(color: PdfColor.fromInt(0xFFB8C4B2)),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(
                      bi ? 'PURCHASE ORDER  |  क्रय आदेश' : 'PURCHASE ORDER',
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromInt(0xFF253E2F),
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      cleanShop,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (draft.shopPhone != null &&
                        draft.shopPhone!.trim().isNotEmpty)
                      pw.Text(
                        'Phone: ${draft.shopPhone!.trim()}',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                    if (draft.shopAddress != null &&
                        draft.shopAddress!.trim().isNotEmpty)
                      pw.Text(
                        draft.shopAddress!.trim(),
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                  ],
                ),
              ),
              pw.SizedBox(width: 16),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: <pw.Widget>[
                  pw.Text(
                    'PO #: ${draft.poNumber.trim()}',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    bi ? 'Date / दिनांक: $dateLabel' : 'Date: $dateLabel',
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    bi
                        ? 'Supplier / आपूर्तिकर्ता: ${draft.supplierName.trim()}'
                        : 'Supplier: ${draft.supplierName.trim()}',
                    style: pw.TextStyle(
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (draft.supplierPhone != null &&
                      draft.supplierPhone!.trim().isNotEmpty)
                    pw.Text(
                      'Ph: ${draft.supplierPhone!.trim()}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildContinuationHeader(
    PurchaseOrderDraft draft,
    int page,
    int total,
  ) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: <pw.Widget>[
        pw.Text(
          'PO #${draft.poNumber.trim()} — ${draft.supplierName.trim()}',
          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          'Page $page of $total',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ],
    );
  }

  pw.Widget _buildA4LinesTable(
    PurchaseOrderDraft draft,
    PurchaseOrderSummary summary,
  ) {
    final bi = draft.bilingualHindi;
    final headerStyle = pw.TextStyle(
      fontSize: 8.5,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    );

    pw.Widget headerCell(
      String text, {
      pw.Alignment alignment = pw.Alignment.centerLeft,
    }) {
      return pw.Container(
        alignment: alignment,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: pw.Text(text, style: headerStyle),
      );
    }

    pw.Widget bodyCell(
      pw.Widget child, {
      pw.Alignment alignment = pw.Alignment.centerLeft,
    }) {
      return pw.Container(
        alignment: alignment,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: child,
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColor.fromInt(0xFFD5DDD0), width: 0.6),
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FixedColumnWidth(24),
        1: pw.FlexColumnWidth(3.2),
        2: pw.FlexColumnWidth(1.0),
        3: pw.FlexColumnWidth(1.3),
        4: pw.FlexColumnWidth(1.2),
        5: pw.FlexColumnWidth(1.4),
      },
      children: <pw.TableRow>[
        pw.TableRow(
          decoration: pw.BoxDecoration(color: PdfColor.fromInt(0xFF253E2F)),
          children: <pw.Widget>[
            headerCell('#', alignment: pw.Alignment.center),
            headerCell(bi ? 'SKU & Item / वस्तु' : 'SKU & Item'),
            headerCell(bi ? 'Pack\nपैक' : 'Pack'),
            headerCell(
              bi ? 'Last Cost\nअंतिम दर' : 'Last Cost',
              alignment: pw.Alignment.centerRight,
            ),
            headerCell(
              bi ? 'Req. Qty\nमात्रा' : 'Req. Qty',
              alignment: pw.Alignment.centerRight,
            ),
            headerCell(
              bi ? 'Est. Total\nकुल ₹' : 'Est. Total',
              alignment: pw.Alignment.centerRight,
            ),
          ],
        ),
        ...summary.lines.map((PurchaseOrderLineComputed row) {
          final item = row.input;
          final costLabel =
              '${PaiseFormatter.format(item.lastCostPaise)}${item.unit.rateSuffix}';
          final qtyLabel = QuantityFormatter.format(item.requestedQty, item.unit);
          final totalLabel = PaiseFormatter.format(row.lineTotalPaise);

          final hasHindiName = bi &&
              item.localName != null &&
              item.localName!.trim().isNotEmpty &&
              item.localName!.trim() != item.productName.trim();

          return pw.TableRow(
            decoration: row.lineNumber.isEven
                ? pw.BoxDecoration(color: PdfColor.fromInt(0xFFFAFBF8))
                : null,
            children: <pw.Widget>[
              bodyCell(
                pw.Text(
                  '${row.lineNumber}',
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
                alignment: pw.Alignment.center,
              ),
              bodyCell(
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(
                      item.productName.trim(),
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      hasHindiName
                          ? '${item.skuCode.trim()} • ${item.localName!.trim()}'
                          : item.skuCode.trim(),
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ),
              bodyCell(
                pw.Text(
                  item.effectivePackLabel,
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
              ),
              bodyCell(
                pw.Text(costLabel, style: const pw.TextStyle(fontSize: 8.5)),
                alignment: pw.Alignment.centerRight,
              ),
              bodyCell(
                pw.Text(
                  qtyLabel,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                alignment: pw.Alignment.centerRight,
              ),
              bodyCell(
                pw.Text(
                  totalLabel,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                alignment: pw.Alignment.centerRight,
              ),
            ],
          );
        }),
      ],
    );
  }

  pw.Widget _buildA4SummaryBlock(
    PurchaseOrderDraft draft,
    PurchaseOrderSummary summary,
  ) {
    final bi = draft.bilingualHindi;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: <pw.Widget>[
        pw.Expanded(
          flex: 3,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              if (draft.notes != null && draft.notes!.trim().isNotEmpty) ...<pw.Widget>[
                pw.Text(
                  bi ? 'Notes / टिप्पणी:' : 'Notes:',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  draft.notes!.trim(),
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
                pw.SizedBox(height: 10),
              ],
              pw.Text(
                bi
                    ? 'Authorized By / हस्ताक्षर: ________________________'
                    : 'Authorized By: ________________________',
                style: const pw.TextStyle(fontSize: 8.5),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 24),
        pw.Expanded(
          flex: 2,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFEDF1E7),
              border: pw.Border.all(color: PdfColor.fromInt(0xFFB8C4B2)),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: <pw.Widget>[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[
                    pw.Text(
                      bi ? 'Line Items / कुल वस्तुएं:' : 'Line Items:',
                      style: const pw.TextStyle(fontSize: 8.5),
                    ),
                    pw.Text(
                      '${summary.totalLineCount}',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[
                    pw.Text(
                      bi ? 'Est. Total / कुल राशि:' : 'Est. Total:',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      PaiseFormatter.format(summary.grandTotalPaise),
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromInt(0xFF253E2F),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  pw.Widget _buildA4Footer(pw.Context ctx) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: <pw.Widget>[
        pw.Text(
          'Generated offline by BillBench',
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
        ),
        pw.Text(
          'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
        ),
      ],
    );
  }

  pw.Widget _build80mmSlip(
    PurchaseOrderDraft draft,
    PurchaseOrderSummary summary,
  ) {
    final bi = draft.bilingualHindi;
    final dateStr = AppDates.formatDisplayDate(draft.issuedAt);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        pw.Center(
          child: pw.Text(
            draft.shopName.trim(),
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.Center(
          child: pw.Text(
            bi ? 'PURCHASE ORDER | क्रय आदेश' : 'PURCHASE ORDER',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text('PO: ${draft.poNumber.trim()}', style: const pw.TextStyle(fontSize: 8)),
        pw.Text('Date: $dateStr', style: const pw.TextStyle(fontSize: 8)),
        pw.Text(
          bi
              ? 'Supplier / आपूर्तिकर्ता: ${draft.supplierName.trim()}'
              : 'Supplier: ${draft.supplierName.trim()}',
          style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
        ),
        if (draft.supplierPhone != null && draft.supplierPhone!.trim().isNotEmpty)
          pw.Text(
            'Ph: ${draft.supplierPhone!.trim()}',
            style: const pw.TextStyle(fontSize: 7.5),
          ),
        pw.Divider(thickness: 0.6),
        ...summary.lines.map((PurchaseOrderLineComputed row) {
          final item = row.input;
          final title = (bi &&
                  item.localName != null &&
                  item.localName!.trim().isNotEmpty)
              ? '${item.productName.trim()} (${item.localName!.trim()})'
              : item.productName.trim();
          final qtyLabel = QuantityFormatter.format(item.requestedQty, item.unit);
          final costLabel =
              '${PaiseFormatter.format(item.lastCostPaise)}${item.unit.rateSuffix}';
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: <pw.Widget>[
                pw.Text(
                  '${row.lineNumber}. [${item.skuCode}] $title',
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[
                    pw.Text(
                      'Pack:${item.effectivePackLabel} | $costLabel | Qty:$qtyLabel',
                      style: const pw.TextStyle(fontSize: 7.2),
                    ),
                    pw.Text(
                      PaiseFormatter.format(row.lineTotalPaise),
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        pw.Divider(thickness: 0.6),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: <pw.Widget>[
            pw.Text(
              bi
                  ? 'Total (${summary.totalLineCount}) / कुल:'
                  : 'Total (${summary.totalLineCount}):',
              style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              PaiseFormatter.format(summary.grandTotalPaise),
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
      ],
    );
  }
}
