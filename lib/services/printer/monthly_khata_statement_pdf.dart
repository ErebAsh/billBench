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

/// Shared Riverpod provider for monthly family Khata passbook PDFs (`Phase 170`).
final monthlyKhataStatementPdfProvider =
    Provider<MonthlyKhataStatementPdfService>(
  (Ref ref) => MonthlyKhataStatementPdfService(),
);

/// Accounting category of a single entry inside a monthly household passbook (`Phase 170`).
enum MonthlyPassbookEntryKind {
  creditBill('Credit Bill'),
  depositCharge('Container Deposit'),
  payment('Payment'),
  salesReturn('Sales Return'),
  billCancelled('Bill Cancelled'),
  depositRefundCredit('Deposit Return');

  const MonthlyPassbookEntryKind(this.label);

  final String label;

  bool get isDebit =>
      this == MonthlyPassbookEntryKind.creditBill ||
      this == MonthlyPassbookEntryKind.depositCharge;
}

/// Dated bill rollup entry summarized inside a monthly household passbook.
class MonthlyDatedBillSummary {
  const MonthlyDatedBillSummary({
    required this.createdAtIso,
    required this.displayDate,
    required this.billRef,
    required this.amountPaise,
    required this.itemSummaries,
  });

  final String createdAtIso;
  final String displayDate;
  final String billRef;
  final int amountPaise;
  final List<String> itemSummaries;
}

/// Single chronological passbook movement with running balance in integer paise.
class MonthlyPassbookLine {
  const MonthlyPassbookLine({
    required this.entryId,
    required this.createdAtIso,
    required this.displayDate,
    required this.kind,
    required this.referenceNo,
    required this.particulars,
    required this.itemSummaries,
    required this.debitPaise,
    required this.creditPaise,
    required this.runningBalancePaise,
    this.paymentMethod,
  });

  final int entryId;
  final String createdAtIso;
  final String displayDate;
  final MonthlyPassbookEntryKind kind;
  final String referenceNo;
  final String particulars;
  final List<String> itemSummaries;
  final int debitPaise;
  final int creditPaise;
  final int runningBalancePaise;
  final String? paymentMethod;
}

/// Monthly household Khata passbook snapshot with strict `opening + debits - credits == closing` parity (`Phase 170`).
class MonthlyPassbookData {
  const MonthlyPassbookData({
    required this.year,
    required this.month,
    required this.monthLabel,
    required this.customerId,
    required this.customerName,
    required this.shopName,
    required this.openingBalancePaise,
    required this.billDebitsPaise,
    required this.depositDebitsPaise,
    required this.paymentsPaise,
    required this.returnsPaise,
    required this.closingBalancePaise,
    required this.lines,
    required this.datedBills,
    this.customerPhone,
    this.shopPhone,
    this.shopAddress,
    this.shopUpiId,
    this.outstandingContainerQty = 0,
    this.outstandingContainerLiabilityPaise = 0,
  });

  final int year;
  final int month;
  final String monthLabel;
  final int customerId;
  final String customerName;
  final String? customerPhone;
  final String shopName;
  final String? shopPhone;
  final String? shopAddress;
  final String? shopUpiId;

  final int openingBalancePaise;
  final int billDebitsPaise;
  final int depositDebitsPaise;
  final int paymentsPaise;
  final int returnsPaise;
  final int closingBalancePaise;
  final List<MonthlyPassbookLine> lines;
  final List<MonthlyDatedBillSummary> datedBills;
  final int outstandingContainerQty;
  final int outstandingContainerLiabilityPaise;

  int get totalDebitsPaise => billDebitsPaise + depositDebitsPaise;

  int get totalCreditsPaise => paymentsPaise + returnsPaise;

  int get paymentCount => lines
      .where(
        (MonthlyPassbookLine l) => l.kind == MonthlyPassbookEntryKind.payment,
      )
      .length;

  int get returnCount => lines
      .where(
        (MonthlyPassbookLine l) =>
            l.kind == MonthlyPassbookEntryKind.salesReturn ||
            l.kind == MonthlyPassbookEntryKind.billCancelled ||
            l.kind == MonthlyPassbookEntryKind.depositRefundCredit,
      )
      .length;

  /// Must strictly equal `0`: `(opening + debits - credits) - closing`.
  int get reconciliationVariancePaise =>
      (openingBalancePaise + totalDebitsPaise - totalCreditsPaise) -
      closingBalancePaise;

  bool get isBalanced => reconciliationVariancePaise == 0;
}

/// Pure passbook builder producing single-month or 12-month continuous Khata
/// statements from [CustomerLedgerSnapshot] (`Phase 170`).
abstract final class MonthlyKhataPassbookBuilder {
  static const List<String> _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// Formats `YYYY-MM` label e.g. `December 2026`.
  static String formatMonthLabel(int year, int month) {
    if (month < 1 || month > 12) {
      throw ValidationFailure('Invalid month $month; expected 1..12.');
    }
    return '${_monthNames[month - 1]} $year';
  }

  /// Computes itemized monthly passbook data for `[year, month]`.
  static MonthlyPassbookData buildForMonth({
    required CustomerLedgerSnapshot ledger,
    required String shopName,
    required int year,
    required int month,
    String? shopPhone,
    String? shopAddress,
    String? shopUpiId,
    int outstandingContainerQty = 0,
    int outstandingContainerLiabilityPaise = 0,
  }) {
    if (year < 2000 || year > 2100) {
      throw ValidationFailure('Invalid statement year $year.');
    }
    if (month < 1 || month > 12) {
      throw ValidationFailure('Invalid statement month $month; expected 1..12.');
    }

    final monthStr = month.toString().padLeft(2, '0');
    final startPrefix = '$year-$monthStr-01';
    final nextYear = month == 12 ? year + 1 : year;
    final nextMonthStr = (month == 12 ? 1 : month + 1).toString().padLeft(2, '0');
    final endExclusivePrefix = '$nextYear-$nextMonthStr-01';

    final chronological = List<KhataLedgerEntryDetail>.from(ledger.entries)
      ..sort((KhataLedgerEntryDetail a, KhataLedgerEntryDetail b) {
        final ts = a.entry.createdAt.compareTo(b.entry.createdAt);
        if (ts != 0) return ts;
        return a.entry.id.compareTo(b.entry.id);
      });

    var openingPaise = 0;
    final inMonth = <KhataLedgerEntryDetail>[];

    for (final detail in chronological) {
      final ts = detail.entry.createdAt;
      if (ts.compareTo(startPrefix) < 0) {
        openingPaise += detail.entry.amountPaise;
      } else if (ts.compareTo(endExclusivePrefix) < 0) {
        inMonth.add(detail);
      }
    }

    var running = openingPaise;
    var billDebitsPaise = 0;
    var depositDebitsPaise = 0;
    var paymentsPaise = 0;
    var returnsPaise = 0;

    final lines = <MonthlyPassbookLine>[];
    final datedBills = <MonthlyDatedBillSummary>[];

    for (final detail in inMonth) {
      final amount = detail.entry.amountPaise;
      final kind = _classify(detail);
      final displayDate = _formatDate(detail.entry.createdAt);
      final ref = _resolveReference(detail, kind);
      final itemSummaries = detail.billItems
          .map(
            (LedgerItemDetail item) =>
                '${item.nameSnapshot} (${QuantityFormatter.format(item.qty, item.unit)}) — '
                '${PaiseFormatter.format(item.lineTotalPaise)}',
          )
          .toList(growable: false);

      final int debitPaise;
      final int creditPaise;
      if (amount >= 0) {
        debitPaise = amount;
        creditPaise = 0;
        if (kind == MonthlyPassbookEntryKind.depositCharge) {
          depositDebitsPaise += debitPaise;
        } else {
          billDebitsPaise += debitPaise;
          datedBills.add(
            MonthlyDatedBillSummary(
              createdAtIso: detail.entry.createdAt,
              displayDate: displayDate,
              billRef: ref,
              amountPaise: debitPaise,
              itemSummaries: itemSummaries,
            ),
          );
        }
      } else {
        debitPaise = 0;
        creditPaise = -amount;
        if (kind == MonthlyPassbookEntryKind.payment) {
          paymentsPaise += creditPaise;
        } else {
          returnsPaise += creditPaise;
        }
      }

      running += amount;
      lines.add(
        MonthlyPassbookLine(
          entryId: detail.entry.id,
          createdAtIso: detail.entry.createdAt,
          displayDate: displayDate,
          kind: kind,
          referenceNo: ref,
          particulars: _describeParticulars(detail, kind, ref),
          itemSummaries: itemSummaries,
          debitPaise: debitPaise,
          creditPaise: creditPaise,
          runningBalancePaise: running,
          paymentMethod: detail.paymentMethod,
        ),
      );
    }

    return MonthlyPassbookData(
      year: year,
      month: month,
      monthLabel: formatMonthLabel(year, month),
      customerId: ledger.customer.id,
      customerName: ledger.customer.name,
      customerPhone: ledger.customer.phone,
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      shopPhone: _cleanOptional(shopPhone),
      shopAddress: _cleanOptional(shopAddress),
      shopUpiId: _cleanOptional(shopUpiId),
      openingBalancePaise: openingPaise,
      billDebitsPaise: billDebitsPaise,
      depositDebitsPaise: depositDebitsPaise,
      paymentsPaise: paymentsPaise,
      returnsPaise: returnsPaise,
      closingBalancePaise: running,
      lines: List<MonthlyPassbookLine>.unmodifiable(lines),
      datedBills: List<MonthlyDatedBillSummary>.unmodifiable(datedBills),
      outstandingContainerQty: outstandingContainerQty,
      outstandingContainerLiabilityPaise: outstandingContainerLiabilityPaise,
    );
  }

  /// Generates 12 consecutive monthly passbook statements starting at `[startYear, startMonth]`.
  static List<MonthlyPassbookData> buildTwelveMonthSeries({
    required CustomerLedgerSnapshot ledger,
    required String shopName,
    required int startYear,
    required int startMonth,
    String? shopPhone,
    String? shopAddress,
    String? shopUpiId,
  }) {
    if (startMonth < 1 || startMonth > 12) {
      throw ValidationFailure('Invalid start month $startMonth; expected 1..12.');
    }

    final result = <MonthlyPassbookData>[];
    var y = startYear;
    var m = startMonth;
    for (var i = 0; i < 12; i++) {
      result.add(
        buildForMonth(
          ledger: ledger,
          shopName: shopName,
          year: y,
          month: m,
          shopPhone: shopPhone,
          shopAddress: shopAddress,
          shopUpiId: shopUpiId,
        ),
      );
      if (m == 12) {
        y += 1;
        m = 1;
      } else {
        m += 1;
      }
    }
    return List<MonthlyPassbookData>.unmodifiable(result);
  }

  static MonthlyPassbookEntryKind _classify(KhataLedgerEntryDetail detail) {
    final amount = detail.entry.amountPaise;
    final note = detail.entry.note?.trim() ?? '';
    if (amount > 0) {
      if (detail.entry.billId == null && note.startsWith('Container Deposit:')) {
        return MonthlyPassbookEntryKind.depositCharge;
      }
      return MonthlyPassbookEntryKind.creditBill;
    }

    if (detail.isRepayment) {
      return MonthlyPassbookEntryKind.payment;
    }
    if (note.startsWith('Credit Note ')) {
      return MonthlyPassbookEntryKind.salesReturn;
    }
    if (note.startsWith('Container Return Credit:')) {
      return MonthlyPassbookEntryKind.depositRefundCredit;
    }
    if (detail.isCancellationReversal) {
      return MonthlyPassbookEntryKind.billCancelled;
    }
    return MonthlyPassbookEntryKind.salesReturn;
  }

  static String _resolveReference(
    KhataLedgerEntryDetail detail,
    MonthlyPassbookEntryKind kind,
  ) {
    if (detail.billNo != null && detail.billNo!.trim().isNotEmpty) {
      return detail.billNo!.trim();
    }
    if (detail.entry.paymentId != null) {
      return 'PMT-${detail.entry.paymentId}';
    }
    final note = detail.entry.note?.trim() ?? '';
    if (kind == MonthlyPassbookEntryKind.salesReturn && note.isNotEmpty) {
      final firstToken = note.split(' ').take(3).join(' ');
      if (firstToken.isNotEmpty) return firstToken;
    }
    return 'KH-${detail.entry.id}';
  }

  static String _describeParticulars(
    KhataLedgerEntryDetail detail,
    MonthlyPassbookEntryKind kind,
    String ref,
  ) {
    final cleanNote = detail.entry.note?.trim();
    return switch (kind) {
      MonthlyPassbookEntryKind.creditBill => 'Credit Bill $ref',
      MonthlyPassbookEntryKind.depositCharge =>
        (cleanNote != null && cleanNote.isNotEmpty)
            ? cleanNote
            : 'Container Deposit',
      MonthlyPassbookEntryKind.payment => () {
          final method = (detail.paymentMethod ?? 'cash').toUpperCase();
          return (cleanNote != null && cleanNote.isNotEmpty)
              ? '$method Payment — $cleanNote'
              : '$method Payment Received';
        }(),
      MonthlyPassbookEntryKind.salesReturn =>
        (cleanNote != null && cleanNote.isNotEmpty)
            ? cleanNote
            : 'Sales Return Credit',
      MonthlyPassbookEntryKind.billCancelled => 'Cancelled Bill $ref',
      MonthlyPassbookEntryKind.depositRefundCredit =>
        (cleanNote != null && cleanNote.isNotEmpty)
            ? cleanNote
            : 'Container Return Credit',
    };
  }

  static String _formatDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    return AppDates.formatDisplayDate(parsed.toLocal());
  }

  static String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

/// Renders A4 itemized monthly household Khata passbook PDFs (`Phase 170`).
class MonthlyKhataStatementPdfService {
  MonthlyKhataStatementPdfService({
    PdfFontThemeLoader? fontThemeLoader,
  }) : _fontThemeLoader =
            fontThemeLoader ?? A4LabelPdfService.loadBundledOfflineTheme;

  final PdfFontThemeLoader _fontThemeLoader;
  pw.ThemeData? _cachedTheme;

  /// Generates printable/shareable A4 PDF bytes for [data].
  Future<Uint8List> buildPdf(MonthlyPassbookData data) async {
    if (!data.isBalanced) {
      throw ValidationFailure(
        'Passbook ${data.monthLabel} fails balance equation '
        '(variance ${data.reconciliationVariancePaise} paise).',
      );
    }

    final theme = _cachedTheme ??= await _fontThemeLoader();
    final document = pw.Document(theme: theme);

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        header: (pw.Context _) => _buildHeader(data),
        footer: (pw.Context ctx) => pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Text(
            '${data.shopName} • ${data.customerName} (${data.monthLabel}) • Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (pw.Context _) => <pw.Widget>[
          _buildSummaryStrip(data),
          pw.SizedBox(height: 6),
          pw.Text(
            'Equation Check: Opening ${PaiseFormatter.format(data.openingBalancePaise)} '
            '+ Debits ${PaiseFormatter.format(data.totalDebitsPaise)} '
            '- Credits ${PaiseFormatter.format(data.totalCreditsPaise)} '
            '= Closing ${PaiseFormatter.format(data.closingBalancePaise)}',
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal800,
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Itemized Passbook Ledger',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (data.lines.isEmpty)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Text(
                'No new credit bills, payments, or returns recorded during ${data.monthLabel}. '
                'Balance carried forward: ${PaiseFormatter.format(data.closingBalancePaise)}.',
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            )
          else
            _buildLedgerTable(data),
          pw.SizedBox(height: 14),
          _buildSectionRollups(data),
          if (data.outstandingContainerQty > 0) ...<pw.Widget>[
            pw.SizedBox(height: 10),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Text(
                'Returnable Containers Held: ${data.outstandingContainerQty} '
                '(Refundable Security Deposit Held: '
                '${PaiseFormatter.format(data.outstandingContainerLiabilityPaise)})',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ],
          if (data.closingBalancePaise > 0 && data.shopUpiId != null) ...<pw.Widget>[
            pw.SizedBox(height: 10),
            pw.Text(
              'Pay Closing Due (${PaiseFormatter.format(data.closingBalancePaise)}) via UPI: ${data.shopUpiId}',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.teal900,
              ),
            ),
          ],
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _buildHeader(MonthlyPassbookData data) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    data.shopName,
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (data.shopAddress != null)
                    pw.Text(
                      data.shopAddress!,
                      style: const pw.TextStyle(
                        fontSize: 8.5,
                        color: PdfColors.grey700,
                      ),
                    ),
                  if (data.shopPhone != null)
                    pw.Text(
                      'Shop Tel: ${data.shopPhone!}',
                      style: const pw.TextStyle(
                        fontSize: 8.5,
                        color: PdfColors.grey700,
                      ),
                    ),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: <pw.Widget>[
                pw.Text(
                  'MONTHLY HOUSEHOLD KHATA PASSBOOK',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.teal800,
                  ),
                ),
                pw.Text(
                  data.monthLabel,
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Household: ${data.customerName}'
                  '${data.customerPhone == null ? '' : ' (${data.customerPhone})'}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Divider(color: PdfColors.grey400, thickness: 0.8),
        pw.SizedBox(height: 6),
      ],
    );
  }

  static pw.Widget _buildSummaryStrip(MonthlyPassbookData data) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: <pw.Widget>[
          _metric('Opening Balance', PaiseFormatter.format(data.openingBalancePaise)),
          _metric('Bills & Debits (+)', PaiseFormatter.format(data.totalDebitsPaise)),
          _metric('Payments (-)', PaiseFormatter.format(data.paymentsPaise)),
          _metric('Returns / Adj (-)', PaiseFormatter.format(data.returnsPaise)),
          _metric(
            'Closing Due',
            PaiseFormatter.format(data.closingBalancePaise),
            highlight: true,
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildLedgerTable(MonthlyPassbookData data) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(1.5),
        1: pw.FlexColumnWidth(1.4),
        2: pw.FlexColumnWidth(3.3),
        3: pw.FlexColumnWidth(1.2),
        4: pw.FlexColumnWidth(1.2),
        5: pw.FlexColumnWidth(1.4),
      },
      children: <pw.TableRow>[
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: <pw.Widget>[
            _cell('Date', bold: true),
            _cell('Ref', bold: true),
            _cell('Particulars & Items', bold: true),
            _cell('Debit (+)', bold: true, alignRight: true),
            _cell('Credit (-)', bold: true, alignRight: true),
            _cell('Balance', bold: true, alignRight: true),
          ],
        ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey50),
          children: <pw.Widget>[
            _cell('Opening'),
            _cell('-'),
            _cell('Opening balance brought forward for ${data.monthLabel}'),
            _cell('-', alignRight: true),
            _cell('-', alignRight: true),
            _cell(
              PaiseFormatter.format(data.openingBalancePaise),
              bold: true,
              alignRight: true,
            ),
          ],
        ),
        ...data.lines.map((MonthlyPassbookLine line) {
          return pw.TableRow(
            children: <pw.Widget>[
              _cell(line.displayDate),
              _cell(line.referenceNo),
              pw.Padding(
                padding: const pw.EdgeInsets.all(5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(
                      line.particulars,
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    for (final item in line.itemSummaries)
                      pw.Text(
                        '• $item',
                        style: const pw.TextStyle(
                          fontSize: 7.8,
                          color: PdfColors.grey700,
                        ),
                      ),
                  ],
                ),
              ),
              _cell(
                line.debitPaise > 0
                    ? PaiseFormatter.format(line.debitPaise)
                    : '-',
                alignRight: true,
              ),
              _cell(
                line.creditPaise > 0
                    ? PaiseFormatter.format(line.creditPaise)
                    : '-',
                alignRight: true,
              ),
              _cell(
                PaiseFormatter.format(line.runningBalancePaise),
                bold: true,
                alignRight: true,
              ),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _buildSectionRollups(MonthlyPassbookData data) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  'Dated Bill Summaries (${data.datedBills.length})',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                if (data.datedBills.isEmpty)
                  pw.Text(
                    'No credit bills in ${data.monthLabel}.',
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey700,
                    ),
                  )
                else
                  for (final b in data.datedBills)
                    pw.Text(
                      '${b.displayDate} • ${b.billRef}: ${PaiseFormatter.format(b.amountPaise)}',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Text(
                  'Payments & Returns Summary',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Payments (${data.paymentCount}): ${PaiseFormatter.format(data.paymentsPaise)}',
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
                pw.Text(
                  'Returns / Cancellations (${data.returnCount}): ${PaiseFormatter.format(data.returnsPaise)}',
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
                pw.Text(
                  'Deposit Debits: ${PaiseFormatter.format(data.depositDebitsPaise)}',
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static pw.Widget _metric(
    String label,
    String value, {
    bool highlight = false,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 10.5,
            fontWeight: pw.FontWeight.bold,
            color: highlight ? PdfColors.teal900 : PdfColors.black,
          ),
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
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }
}
