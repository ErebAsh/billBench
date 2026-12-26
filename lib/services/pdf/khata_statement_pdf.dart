// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Shared Riverpod provider for date-range A4 customer Khata statement PDFs (`Phase 79`).
final khataStatementPdfServiceProvider = Provider<KhataStatementPdfService>(
  (Ref ref) => KhataStatementPdfService(),
);

/// Single chronological statement row pairing transaction details and running balance.
class KhataStatementRow {
  const KhataStatementRow({
    required this.detail,
    required this.runningBalancePaise,
  });

  final KhataLedgerEntryDetail detail;
  final int runningBalancePaise;
}

/// Date-filtered Khata statement snapshot with exact integer-paise reconciliation.
class KhataStatementData {
  const KhataStatementData({
    required this.customerName,
    required this.shopName,
    required this.openingBalancePaise,
    required this.totalCreditAddedPaise,
    required this.totalSettledPaise,
    required this.closingBalancePaise,
    required this.rows,
    this.customerPhone,
    this.startDate,
    this.endDateInclusive,
  });

  final String customerName;
  final String? customerPhone;
  final String shopName;
  final DateTime? startDate;
  final DateTime? endDateInclusive;
  final int openingBalancePaise;
  final int totalCreditAddedPaise;
  final int totalSettledPaise;
  final int closingBalancePaise;
  final List<KhataStatementRow> rows;
}

/// Pure date-range filter and integer-paise running balance builder (`Phase 79`).
abstract final class KhataStatementFilter {
  /// Filters [ledger.entries] cleanly to `[startDate, endDateInclusive]`,
  /// computing opening balance prior to [startDate] and chronological running balances.
  static KhataStatementData build({
    required CustomerLedgerSnapshot ledger,
    required String shopName,
    DateTime? startDate,
    DateTime? endDateInclusive,
  }) {
    final normStart = startDate == null
        ? null
        : DateTime(startDate.year, startDate.month, startDate.day);
    final normEnd = endDateInclusive == null
        ? null
        : DateTime(
            endDateInclusive.year,
            endDateInclusive.month,
            endDateInclusive.day,
          );
    if (normStart != null && normEnd != null && normStart.isAfter(normEnd)) {
      throw const ValidationFailure(
        'Statement start date cannot be after end date.',
      );
    }

    final startPrefix =
        normStart == null ? null : AppDates.formatBusinessDate(normStart);
    final endExclusivePrefix = normEnd == null
        ? null
        : AppDates.formatBusinessDate(
            DateTime(normEnd.year, normEnd.month, normEnd.day + 1),
          );

    final chronological = List<KhataLedgerEntryDetail>.from(ledger.entries)
      ..sort((KhataLedgerEntryDetail a, KhataLedgerEntryDetail b) {
        final ts = a.entry.createdAt.compareTo(b.entry.createdAt);
        if (ts != 0) return ts;
        return a.entry.id.compareTo(b.entry.id);
      });

    var openingPaise = 0;
    var periodDebits = 0;
    var periodSettled = 0;
    final inRange = <KhataLedgerEntryDetail>[];

    for (final item in chronological) {
      final ts = item.entry.createdAt;
      if (startPrefix != null && ts.compareTo(startPrefix) < 0) {
        openingPaise += item.entry.amountPaise;
        continue;
      }
      if (endExclusivePrefix != null &&
          ts.compareTo(endExclusivePrefix) >= 0) {
        continue;
      }
      inRange.add(item);
      if (item.entry.amountPaise > 0) {
        periodDebits += item.entry.amountPaise;
      } else {
        periodSettled += -item.entry.amountPaise;
      }
    }

    var running = openingPaise;
    final rows = <KhataStatementRow>[];
    for (final item in inRange) {
      running += item.entry.amountPaise;
      rows.add(
        KhataStatementRow(
          detail: item,
          runningBalancePaise: running,
        ),
      );
    }

    return KhataStatementData(
      customerName: ledger.customer.name,
      customerPhone: ledger.customer.phone,
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      startDate: normStart,
      endDateInclusive: normEnd,
      openingBalancePaise: openingPaise,
      totalCreditAddedPaise: periodDebits,
      totalSettledPaise: periodSettled,
      closingBalancePaise: running,
      rows: List<KhataStatementRow>.unmodifiable(rows),
    );
  }
}

/// Generates printable/shareable A4 Khata customer statement PDFs (`Phase 79`).
class KhataStatementPdfService {
  KhataStatementPdfService({
    PdfFontThemeLoader? fontThemeLoader,
  }) : _fontThemeLoader =
            fontThemeLoader ?? A4LabelPdfService.loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  Future<Uint8List> buildPdf(KhataStatementData statement) async {
    final theme = _cachedTheme ??= await _fontThemeLoader();
    final document = pw.Document(theme: theme);

    final rangeLabel = statement.startDate == null &&
            statement.endDateInclusive == null
        ? 'All Dates'
        : '${statement.startDate == null ? '...' : AppDates.formatDisplayDate(statement.startDate!)}'
            ' to '
            '${statement.endDateInclusive == null ? '...' : AppDates.formatDisplayDate(statement.endDateInclusive!)}';

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context _) => <pw.Widget>[
          pw.Text(
            statement.shopName,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'Customer Khata Statement — ${statement.customerName}',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          if (statement.customerPhone != null &&
              statement.customerPhone!.trim().isNotEmpty)
            pw.Text(
              'Phone: ${statement.customerPhone!.trim()}',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
          pw.Text(
            'Period: $rangeLabel',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: <pw.Widget>[
                _metric('Opening', PaiseFormatter.format(statement.openingBalancePaise)),
                _metric('Credit Added', PaiseFormatter.format(statement.totalCreditAddedPaise)),
                _metric('Repaid / Reversed', PaiseFormatter.format(statement.totalSettledPaise)),
                _metric('Closing Due', PaiseFormatter.format(statement.closingBalancePaise)),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          if (statement.rows.isEmpty)
            pw.Text('No ledger entries in selected date range.')
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
              columnWidths: const <int, pw.TableColumnWidth>{
                0: pw.FlexColumnWidth(2.0),
                1: pw.FlexColumnWidth(4.2),
                2: pw.FlexColumnWidth(1.8),
                3: pw.FlexColumnWidth(1.8),
              },
              children: <pw.TableRow>[
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: <pw.Widget>[
                    _cell('Date', bold: true),
                    _cell('Particulars', bold: true),
                    _cell('Amount', bold: true, alignRight: true),
                    _cell('Balance', bold: true, alignRight: true),
                  ],
                ),
                ...statement.rows.map((KhataStatementRow row) {
                  final d = row.detail;
                  final dateText = _shortDate(d.entry.createdAt);
                  final particulars = _describeDetail(d);
                  final amountText = d.entry.amountPaise >= 0
                      ? '+${PaiseFormatter.format(d.entry.amountPaise)}'
                      : '-${PaiseFormatter.format(-d.entry.amountPaise)}';
                  return pw.TableRow(
                    children: <pw.Widget>[
                      _cell(dateText),
                      _cell(particulars),
                      _cell(amountText, alignRight: true),
                      _cell(
                        PaiseFormatter.format(row.runningBalancePaise),
                        alignRight: true,
                      ),
                    ],
                  );
                }),
              ],
            ),
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _metric(String label, String value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
      ],
    );
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    bool alignRight = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static String _shortDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    return AppDates.formatDisplayDate(parsed.toLocal());
  }

  static String _describeDetail(KhataLedgerEntryDetail detail) {
    final base = detail.isRepayment
        ? 'Payment (${(detail.paymentMethod ?? 'cash').toUpperCase()})'
        : detail.isCancellationReversal
            ? 'Bill Cancelled${detail.billNo == null ? '' : ' (${detail.billNo})'}'
            : 'Credit Bill${detail.billNo == null ? '' : ' (${detail.billNo})'}';

    if (detail.billItems.isEmpty) {
      final note = detail.entry.note?.trim();
      return note == null || note.isEmpty ? base : '$base — $note';
    }
    final itemsStr = detail.billItems
        .map(
          (LedgerItemDetail item) =>
              '${item.nameSnapshot} (${QuantityFormatter.format(item.qty, item.unit)})',
        )
        .join(', ');
    return '$base: $itemsStr';
  }
}
