// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/domain/digital_bill/digital_bill_payload.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

typedef BillTextSharer = Future<void> Function(String text, {String? subject});

/// Shared Riverpod provider for offline Unicode customer bill PDF generation (`F15`).
final billReceiptPdfServiceProvider = Provider<BillReceiptPdfService>(
  (Ref ref) => BillReceiptPdfService(),
);

/// Injectable OS text-share seam for formatted WhatsApp/SMS receipts (`F15`).
final billTextShareProvider = Provider<BillTextSharer>((Ref ref) {
  return (String text, {String? subject}) => SharePlus.instance.share(
        ShareParams(text: text, subject: subject ?? 'BillBench Receipt'),
      );
});

/// Injectable OS PDF-share seam (`F15`) delegating to [a4PdfShareProvider].
final billPdfShareProvider = Provider<A4PdfShareCallback>(
  (Ref ref) => ref.watch(a4PdfShareProvider),
);

/// Pure integer-paise receipt formatters shared across text sharing, PDF export,
/// and ESC/POS thermal printing (`F6`, `F15`).
abstract final class BillReceiptFormatter {
  /// Formats Cash/UPI/Khata/Loyalty/Store-Credit split breakdown into a concise single line.
  static String tenderSummary(SavedBillSummary summary) {
    final parts = <String>[
      if (summary.cashPaise > 0)
        'Cash ${PaiseFormatter.format(summary.cashPaise)}',
      if (summary.upiPaise > 0)
        'UPI ${PaiseFormatter.format(summary.upiPaise)}',
      if (summary.khataPaise > 0)
        'Khata ${PaiseFormatter.format(summary.khataPaise)}',
      if (summary.loyaltyRedeemedPaise > 0)
        'Loyalty ${PaiseFormatter.format(summary.loyaltyRedeemedPaise)} (${summary.loyaltyRedeemedPoints} pts)',
      if (summary.storeCreditRedeemedPaise > 0)
        'Store Credit ${PaiseFormatter.format(summary.storeCreditRedeemedPaise)}',
    ];
    if (parts.isEmpty) return 'Paid: ₹0.00';
    return 'Paid: ${parts.join(' | ')}';
  }

  /// Formats [summary.bill.createdAt] as `dd-MM-yyyy HH:mm` local time.
  static String formatDateTimeLabel(String rawIso) {
    final parsed = DateTime.tryParse(rawIso)?.toLocal();
    if (parsed == null) return rawIso;
    final date = AppDates.formatDisplayDate(parsed);
    final hour = parsed.hour.toString().padLeft(2, '0');
    final min = parsed.minute.toString().padLeft(2, '0');
    return '$date $hour:$min';
  }

  /// Formats [summary] as clean plain text suitable for WhatsApp/SMS sharing (`F15`).
  static String formatPlainText(
    SavedBillSummary summary, {
    required String shopName,
    String? shopPhone,
    String? shopAddress,
  }) {
    final bill = summary.bill;
    final buffer = StringBuffer()..writeln(shopName.trim());

    final cleanPhone = shopPhone?.trim() ?? '';
    if (cleanPhone.isNotEmpty) {
      buffer.writeln('Phone: $cleanPhone');
    }
    final cleanAddress = shopAddress?.trim() ?? '';
    if (cleanAddress.isNotEmpty) {
      buffer.writeln(cleanAddress);
    }

    buffer
      ..writeln()
      ..writeln(
        summary.isCancelled
            ? 'Bill #${bill.billNo} [CANCELLED]'
            : 'Bill #${bill.billNo}',
      )
      ..writeln('Date: ${formatDateTimeLabel(bill.createdAt)}');

    if (summary.customer != null) {
      buffer.writeln('Customer: ${summary.customer!.name}');
    }

    buffer.writeln('--------------------------------');
    for (final item in summary.items) {
      final qtyLabel = QuantityFormatter.format(
        item.qty,
        summary.unitFor(item),
      );
      final amountLabel = PaiseFormatter.format(item.lineTotalPaise);
      buffer.writeln('• ${item.nameSnapshot} ($qtyLabel)  $amountLabel');
    }
    buffer.writeln('--------------------------------');

    buffer.writeln('Subtotal: ${PaiseFormatter.format(bill.subtotalPaise)}');
    if (bill.discountPaise > 0) {
      buffer.writeln(
        'Discount: -${PaiseFormatter.format(bill.discountPaise)}',
      );
    }
    buffer
      ..writeln('TOTAL: ${PaiseFormatter.format(bill.totalPaise)}')
      ..writeln(tenderSummary(summary));

    return buffer.toString().trimRight();
  }

  /// Converts [summary] into [ReceiptPrintPayload] for thermal/PDF printing (`F6`).
  static ReceiptPrintPayload toPrintPayload(
    SavedBillSummary summary, {
    required String shopName,
  }) {
    final bill = summary.bill;
    final createdAt = DateTime.tryParse(bill.createdAt)?.toLocal() ??
        DateTime.now();

    return ReceiptPrintPayload(
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      billNo: bill.billNo,
      createdAt: createdAt,
      lines: <ReceiptPrintLine>[
        for (final item in summary.items)
          ReceiptPrintLine(
            name: item.nameSnapshot,
            qtyLabel: QuantityFormatter.format(
              item.qty,
              summary.unitFor(item),
            ),
            lineTotalPaise: item.lineTotalPaise,
          ),
      ],
      subtotalPaise: bill.subtotalPaise,
      discountPaise: bill.discountPaise,
      totalPaise: bill.totalPaise,
      tenderSummary: tenderSummary(summary),
    );
  }

  /// Converts [summary] into a privacy-minimized [DigitalBillPayload] (`B1`, `SECURITY.md §3.3`),
  /// strictly omitting customer phone numbers and outstanding Khata dues.
  static DigitalBillPayload toDigitalBillPayload(
    SavedBillSummary summary, {
    required String shopName,
    String? shopPhone,
    String? shopAddress,
    String? shopUpiId,
  }) {
    final bill = summary.bill;
    return DigitalBillPayload(
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      shopPhone: shopPhone,
      shopAddress: shopAddress,
      shopUpiId: shopUpiId,
      billNo: bill.billNo,
      createdAt: formatDateTimeLabel(bill.createdAt),
      status: bill.status,
      customerName: summary.customer?.name,
      items: <DigitalBillItemPayload>[
        for (final item in summary.items)
          DigitalBillItemPayload(
            name: item.nameSnapshot,
            qtyLabel: QuantityFormatter.format(
              item.qty,
              summary.unitFor(item),
            ),
            totalPaise: item.lineTotalPaise,
          ),
      ],
      subtotalPaise: bill.subtotalPaise,
      discountPaise: bill.discountPaise,
      totalPaise: bill.totalPaise,
      cashPaise: summary.cashPaise,
      upiPaise: summary.upiPaise,
      khataPaise: summary.khataPaise,
    );
  }
}

/// Offline customer receipt PDF generator using bundled NotoSans + Devanagari TTFs (`F15`).
class BillReceiptPdfService {
  BillReceiptPdfService({PdfFontThemeLoader? fontThemeLoader})
      : _fontThemeLoader =
            fontThemeLoader ?? A4LabelPdfService.loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  /// Generates printable customer PDF bytes with `₹` and local script support.
  Future<Uint8List> buildReceiptPdf(
    SavedBillSummary summary, {
    required String shopName,
    String? shopPhone,
    String? shopAddress,
  }) async {
    final theme = _cachedTheme ??= await _fontThemeLoader();
    final doc = pw.Document(theme: theme);
    final bill = summary.bill;
    final cleanShop = shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim();
    final cleanPhone = shopPhone?.trim() ?? '';
    final cleanAddress = shopAddress?.trim() ?? '';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context _) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          cleanShop,
                          style: pw.TextStyle(
                            fontSize: 18,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        if (cleanAddress.isNotEmpty)
                          pw.Text(
                            cleanAddress,
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.grey700,
                            ),
                          ),
                        if (cleanPhone.isNotEmpty)
                          pw.Text(
                            'Phone: $cleanPhone',
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.grey700,
                            ),
                          ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Bill #${bill.billNo}',
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        BillReceiptFormatter.formatDateTimeLabel(bill.createdAt),
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey700,
                        ),
                      ),
                      if (summary.isCancelled)
                        pw.Text(
                          'CANCELLED',
                          style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.red700,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (summary.customer != null) ...[
                pw.SizedBox(height: 8),
                pw.Text(
                  'Customer: ${summary.customer!.name}',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
              pw.SizedBox(height: 14),
              pw.Divider(color: PdfColors.grey400),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 4,
                      child: pw.Text(
                        'Item',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'Qty',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'Amount',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              pw.Divider(color: PdfColors.grey400),
              for (final item in summary.items)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  child: pw.Row(
                    children: [
                      pw.Expanded(
                        flex: 4,
                        child: pw.Text(item.nameSnapshot),
                      ),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          QuantityFormatter.format(
                            item.qty,
                            summary.unitFor(item),
                          ),
                        ),
                      ),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          PaiseFormatter.format(item.lineTotalPaise),
                          textAlign: pw.TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
              pw.Divider(color: PdfColors.grey400),
              pw.SizedBox(height: 6),
              _pdfTotalRow(
                'Subtotal',
                PaiseFormatter.format(bill.subtotalPaise),
              ),
              if (bill.discountPaise > 0)
                _pdfTotalRow(
                  'Discount',
                  '-${PaiseFormatter.format(bill.discountPaise)}',
                ),
              pw.SizedBox(height: 4),
              _pdfTotalRow(
                'TOTAL',
                PaiseFormatter.format(bill.totalPaise),
                isBold: true,
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                BillReceiptFormatter.tenderSummary(summary),
                style: const pw.TextStyle(
                  fontSize: 10,
                  color: PdfColors.grey800,
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _pdfTotalRow(String label, String value, {bool isBold = false}) {
    final style = pw.TextStyle(
      fontSize: isBold ? 13 : 11,
      fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: style),
        pw.Text(value, style: style),
      ],
    );
  }
}
