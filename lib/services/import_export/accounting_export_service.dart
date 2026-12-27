// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for CA-ready Tally XML & Excel-safe CSV exports (`Phase 133`).
final accountingExportServiceProvider = Provider<AccountingExportService>((
  Ref ref,
) {
  return AccountingExportService(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    gstConfig: ref.watch(gstConfigProvider),
    shopProfile: ref.watch(shopProfileProvider).asData?.value,
  );
});

/// Supported CA export document formats (`Phase 133`).
enum AccountingExportFormat {
  excelSafeCsv('CSV (Excel-Safe)', 'csv'),
  tallyXml('Tally XML', 'xml');

  const AccountingExportFormat(this.label, this.extension);

  final String label;
  final String extension;
}

/// Logical register exported for a Chartered Accountant or Tally import (`Phase 133`).
enum AccountingExportKind {
  salesRegister('Monthly Sales', 'sales'),
  purchaseRegister('Purchases', 'purchases'),
  expenseRegister('Expenses', 'expenses'),
  gstHsnSummary('GST / HSN Summary', 'gst_hsn'),
  fullBundle('Full Accounting Bundle', 'bundle');

  const AccountingExportKind(this.label, this.fileSlug);

  final String label;
  final String fileSlug;
}

/// Exportable sale bill row paired with tender splits (`Phase 133`).
class AccountingSaleRecord {
  const AccountingSaleRecord({
    required this.billNo,
    required this.dateIso,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.miscChargesPaise,
    required this.roundOffPaise,
    required this.totalPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    required this.status,
    this.customerName,
  });

  final String billNo;
  final String dateIso;
  final String? customerName;
  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final int roundOffPaise;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final String status;

  bool get isFinal => status == 'final';
}

/// Exportable stock-in purchase or vendor credit invoice row (`Phase 133`).
class AccountingPurchaseRecord {
  const AccountingPurchaseRecord({
    required this.voucherNo,
    required this.dateIso,
    required this.sourceKind,
    required this.supplierName,
    required this.productName,
    required this.qty,
    required this.unitCostPaise,
    required this.totalPaise,
    this.invoiceRef,
    this.note,
  });

  final String voucherNo;
  final String dateIso;
  final String sourceKind;
  final String supplierName;
  final String productName;
  final int qty;
  final int unitCostPaise;
  final int totalPaise;
  final String? invoiceRef;
  final String? note;
}

/// Exportable operating expense or petty-cash voucher (`Phase 133`).
class AccountingExpenseRecord {
  const AccountingExpenseRecord({
    required this.expenseNo,
    required this.businessDate,
    required this.category,
    required this.paymentMode,
    required this.amountPaise,
    required this.status,
    this.paidTo,
    this.dayClosingId,
    this.note,
  });

  final String expenseNo;
  final String businessDate;
  final ExpenseCategory category;
  final ExpensePaymentMode paymentMode;
  final int amountPaise;
  final String status;
  final String? paidTo;
  final int? dayClosingId;
  final String? note;

  bool get isPosted => status == ExpenseStatus.posted.dbValue;
}

/// Exportable sales return credit note (`Phase 133`).
class AccountingReturnRecord {
  const AccountingReturnRecord({
    required this.creditNoteNo,
    required this.dateIso,
    required this.cashRefundPaise,
    required this.upiRefundPaise,
    required this.khataCreditPaise,
    required this.totalRefundPaise,
    this.customerName,
    this.reason,
  });

  final String creditNoteNo;
  final String dateIso;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataCreditPaise;
  final int totalRefundPaise;
  final String? customerName;
  final String? reason;
}

/// Complete period snapshot serialized to Excel-Safe CSV or Tally XML (`Phase 133`).
class AccountingExportDataset {
  const AccountingExportDataset({
    required this.shopName,
    required this.startDate,
    required this.endDateInclusive,
    this.shopGstin,
    this.sales = const <AccountingSaleRecord>[],
    this.purchases = const <AccountingPurchaseRecord>[],
    this.expenses = const <AccountingExpenseRecord>[],
    this.returns = const <AccountingReturnRecord>[],
    this.hsnRows = const <HsnOutwardSummaryRow>[],
  });

  final String shopName;
  final String? shopGstin;
  final String startDate;
  final String endDateInclusive;
  final List<AccountingSaleRecord> sales;
  final List<AccountingPurchaseRecord> purchases;
  final List<AccountingExpenseRecord> expenses;
  final List<AccountingReturnRecord> returns;
  final List<HsnOutwardSummaryRow> hsnRows;

  int get totalRecordCount =>
      sales.length +
      purchases.length +
      expenses.length +
      returns.length +
      hsnRows.length;
}

/// Result returned after generating an export payload & recording audit event (`Phase 133`).
class AccountingExportOutput {
  const AccountingExportOutput({
    required this.format,
    required this.kind,
    required this.filename,
    required this.content,
    required this.recordCount,
  });

  final AccountingExportFormat format;
  final AccountingExportKind kind;
  final String filename;
  final String content;
  final int recordCount;
}

/// OWASP-hardened CSV formula-injection & Tally XML escapers (`Phase 133`).
abstract final class AccountingExportEscapers {
  static const String _formulaTriggers = '=+-@\t\r\n';

  /// Neutralizes spreadsheet formula injection (`=`, `+`, `-`, `@`, `\t`, `\r`, `\n`,
  /// including leading-whitespace obfuscations like `"  =CMD(...)"`) and applies
  /// strict RFC-4180 CSV quoting.
  static String sanitizeExcelTextCell(String raw) {
    final clean = raw.replaceAll('\u0000', '');
    final trimmedLeft = clean.trimLeft();
    final startsWithTrigger = clean.isNotEmpty &&
        (_formulaTriggers.contains(clean[0]) ||
            (trimmedLeft.isNotEmpty &&
                _formulaTriggers.contains(trimmedLeft[0])));
    final neutralized = startsWithTrigger ? "'$clean" : clean;
    return escapeRfc4180Field(neutralized);
  }

  /// Formats an integer-paise numeric column as plain rupees without formula risk
  /// (`0.00`, `-12.50`) quoted only if needed.
  static String formatRupeesCell(int paise) {
    if (paise < 0) {
      return '-${PaiseFormatter.formatPlain(-paise)}';
    }
    return PaiseFormatter.formatPlain(paise);
  }

  /// Wraps [value] in RFC-4180 double quotes when needed and doubles internal quotes.
  static String escapeRfc4180Field(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r') ||
        value.startsWith(' ') ||
        value.endsWith(' ');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Strips invalid XML 1.0 control characters and escapes `& < > " '`.
  static String escapeXmlText(String raw) {
    final buffer = StringBuffer();
    for (final codeUnit in raw.runes) {
      final validXmlChar = codeUnit == 0x09 ||
          codeUnit == 0x0A ||
          codeUnit == 0x0D ||
          (codeUnit >= 0x20 && codeUnit <= 0xD7FF) ||
          (codeUnit >= 0xE000 && codeUnit <= 0xFFFD) ||
          (codeUnit >= 0x10000 && codeUnit <= 0x10FFFF);
      if (!validXmlChar) continue;

      switch (codeUnit) {
        case 0x26:
          buffer.write('&amp;');
        case 0x3C:
          buffer.write('&lt;');
        case 0x3E:
          buffer.write('&gt;');
        case 0x22:
          buffer.write('&quot;');
        case 0x27:
          buffer.write('&apos;');
        default:
          buffer.writeCharCode(codeUnit);
      }
    }
    return buffer.toString();
  }

  /// Converts an ISO timestamp (`YYYY-MM-DD...`) into Tally `YYYYMMDD` date format.
  static String toTallyDate(String isoOrDate) {
    final prefix =
        isoOrDate.length >= 10 ? isoOrDate.substring(0, 10) : isoOrDate;
    final digits = prefix.replaceAll('-', '');
    if (digits.length == 8 && int.tryParse(digits) != null) {
      return digits;
    }
    return '20260101';
  }
}

/// Pure CSV & TallyPrime/ERP9 XML serializer + SQLite CA exporter (`Phase 133`).
class AccountingExportService {
  AccountingExportService({
    required this.db,
    this.clock = const SystemClock(),
    this.gstConfig = const GstConfig(),
    this.shopProfile,
  });

  final AppDatabase db;
  final AppClock clock;
  final GstConfig gstConfig;
  final ShopProfile? shopProfile;

  /// Loads SQLite sales, purchases, expenses, returns & GST/HSN data for [range].
  Future<AccountingExportDataset> loadDataset(ReportDateRange range) async {
    final start = range.startPrefix;
    final end = range.endExclusivePrefix;
    final vars = <Variable<Object>>[
      Variable.withString(start),
      Variable.withString(end),
    ];

    final shopRow = await db.select(db.shops).getSingleOrNull();
    final companyName = shopProfile?.name ?? shopRow?.name ?? 'BillBench Shop';

    final saleRows = await db
        .customSelect(
          'SELECT b.bill_no, b.created_at, b.subtotal_paise, b.discount_paise, '
          'b.misc_charges_paise, b.round_off_paise, b.total_paise, b.status, '
          'c.name AS customer_name, '
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'cash'), 0) AS cash_paise, "
          'COALESCE((SELECT SUM(p.amount_paise) FROM payments p '
          "WHERE p.bill_id = b.id AND p.method = 'upi'), 0) AS upi_paise, "
          'COALESCE((SELECT SUM(k.amount_paise) FROM khata_entries k '
          'WHERE k.bill_id = b.id AND k.amount_paise > 0), 0) AS khata_paise '
          'FROM bills b '
          'LEFT JOIN customers c ON c.id = b.customer_id '
          'WHERE b.created_at >= ? AND b.created_at < ? '
          'ORDER BY b.created_at ASC, b.id ASC;',
          variables: vars,
        )
        .get();

    final sales = saleRows
        .map(
          (QueryRow r) => AccountingSaleRecord(
            billNo: r.read<String>('bill_no'),
            dateIso: r.read<String>('created_at'),
            customerName: r.readNullable<String>('customer_name'),
            subtotalPaise: r.read<int>('subtotal_paise'),
            discountPaise: r.read<int>('discount_paise'),
            miscChargesPaise: r.read<int>('misc_charges_paise'),
            roundOffPaise: r.read<int>('round_off_paise'),
            totalPaise: r.read<int>('total_paise'),
            cashPaise: r.read<int>('cash_paise'),
            upiPaise: r.read<int>('upi_paise'),
            khataPaise: r.read<int>('khata_paise'),
            status: r.read<String>('status'),
          ),
        )
        .toList(growable: false);

    final stockPurchaseRows = await db
        .customSelect(
          'SELECT pe.id, pe.created_at, pe.qty, pe.cost_paise, '
          'p.name AS product_name, COALESCE(s.name, \'Cash Purchase\') AS supplier_name '
          'FROM purchase_entries pe '
          'INNER JOIN products p ON p.id = pe.product_id '
          'LEFT JOIN suppliers s ON s.id = pe.supplier_id '
          'WHERE pe.created_at >= ? AND pe.created_at < ? '
          'ORDER BY pe.created_at ASC, pe.id ASC;',
          variables: vars,
        )
        .get();

    final purchases = <AccountingPurchaseRecord>[
      for (final r in stockPurchaseRows)
        AccountingPurchaseRecord(
          voucherNo: 'PE-${1000 + r.read<int>('id')}',
          dateIso: r.read<String>('created_at'),
          sourceKind: 'stock_in',
          supplierName: r.read<String>('supplier_name'),
          productName: r.read<String>('product_name'),
          qty: r.read<int>('qty'),
          unitCostPaise: r.read<int>('cost_paise'),
          totalPaise: r.read<int>('qty') * r.read<int>('cost_paise'),
        ),
    ];

    final creditBillsRows = await db
        .customSelect(
          'SELECT v.voucher_no, v.entry_date, v.signed_amount_paise, '
          'v.invoice_ref, v.note, s.name AS supplier_name '
          'FROM vendor_ledger_entries v '
          'INNER JOIN suppliers s ON s.id = v.supplier_id '
          "WHERE v.entry_type = 'purchase_credit' "
          'AND v.purchase_entry_id IS NULL '
          'AND v.entry_date >= ? AND v.entry_date < ? '
          'ORDER BY v.entry_date ASC, v.id ASC;',
          variables: vars,
        )
        .get();

    for (final r in creditBillsRows) {
      final amt = r.read<int>('signed_amount_paise');
      purchases.add(
        AccountingPurchaseRecord(
          voucherNo: r.read<String>('voucher_no'),
          dateIso: r.read<String>('entry_date'),
          sourceKind: 'credit_invoice',
          supplierName: r.read<String>('supplier_name'),
          productName: 'Wholesale Credit Invoice',
          qty: 1,
          unitCostPaise: amt,
          totalPaise: amt,
          invoiceRef: r.readNullable<String>('invoice_ref'),
          note: r.readNullable<String>('note'),
        ),
      );
    }

    final expenseRows = await (db.select(db.shopExpenses)
          ..where(
            ($ShopExpensesTable t) =>
                t.businessDate.isBiggerOrEqualValue(start) &
                t.businessDate.isSmallerThanValue(end),
          )
          ..orderBy(<OrderingTerm Function($ShopExpensesTable)>[
            ($ShopExpensesTable t) => OrderingTerm.asc(t.businessDate),
            ($ShopExpensesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final expenses = expenseRows
        .map(
          (ShopExpenseRow e) => AccountingExpenseRecord(
            expenseNo: e.expenseNo,
            businessDate: e.businessDate,
            category: ExpenseCategory.fromDbValue(e.category),
            paymentMode: ExpensePaymentMode.fromDbValue(e.paymentMode),
            amountPaise: e.amountPaise,
            status: e.status,
            paidTo: e.paidTo,
            dayClosingId: e.dayClosingId,
            note: e.note,
          ),
        )
        .toList(growable: false);

    final returnRows = await db
        .customSelect(
          'SELECT sr.credit_note_no, sr.created_at, sr.cash_refund_paise, '
          'sr.upi_refund_paise, sr.khata_credit_paise, sr.total_refund_paise, '
          'sr.reason, c.name AS customer_name '
          'FROM sales_returns sr '
          'LEFT JOIN customers c ON c.id = sr.customer_id '
          'WHERE sr.created_at >= ? AND sr.created_at < ? '
          'ORDER BY sr.created_at ASC, sr.id ASC;',
          variables: vars,
        )
        .get();

    final returns = returnRows
        .map(
          (QueryRow r) => AccountingReturnRecord(
            creditNoteNo: r.read<String>('credit_note_no'),
            dateIso: r.read<String>('created_at'),
            cashRefundPaise: r.read<int>('cash_refund_paise'),
            upiRefundPaise: r.read<int>('upi_refund_paise'),
            khataCreditPaise: r.read<int>('khata_credit_paise'),
            totalRefundPaise: r.read<int>('total_refund_paise'),
            customerName: r.readNullable<String>('customer_name'),
            reason: r.readNullable<String>('reason'),
          ),
        )
        .toList(growable: false);

    final gstLines =
        await ReportsRepository(db: db, clock: clock).fetchOutwardGstLines(range);
    final hsnRows = gstConfig.enabled
        ? GstCalculator.aggregateByHsn(gstLines, gstConfig)
        : const <HsnOutwardSummaryRow>[];

    return AccountingExportDataset(
      shopName: companyName,
      shopGstin: gstConfig.gstin,
      startDate: start,
      endDateInclusive: AppDates.formatBusinessDate(range.endDateInclusive),
      sales: List<AccountingSaleRecord>.unmodifiable(sales),
      purchases: List<AccountingPurchaseRecord>.unmodifiable(purchases),
      expenses: List<AccountingExpenseRecord>.unmodifiable(expenses),
      returns: List<AccountingReturnRecord>.unmodifiable(returns),
      hsnRows: List<HsnOutwardSummaryRow>.unmodifiable(hsnRows),
    );
  }

  /// Loads SQLite dataset, serializes Excel-safe CSV or Tally XML, and logs
  /// the export event into `security_audit_log` (`Phase 133`).
  Future<AccountingExportOutput> generateExport({
    required ReportDateRange range,
    required AccountingExportFormat format,
    required AccountingExportKind kind,
    StaffActor? actor,
  }) async {
    final dataset = await loadDataset(range);
    final dateTag = dataset.startDate == dataset.endDateInclusive
        ? dataset.startDate
        : '${dataset.startDate}_to_${dataset.endDateInclusive}';
    final filename =
        'billbench_${kind.fileSlug}_$dateTag.${format.extension}';

    final content = switch (format) {
      AccountingExportFormat.excelSafeCsv => switch (kind) {
          AccountingExportKind.salesRegister => encodeSalesCsv(dataset),
          AccountingExportKind.purchaseRegister => encodePurchasesCsv(dataset),
          AccountingExportKind.expenseRegister => encodeExpensesCsv(dataset),
          AccountingExportKind.gstHsnSummary => encodeGstHsnCsv(dataset),
          AccountingExportKind.fullBundle => encodeMonthlyBundleCsv(dataset),
        },
      AccountingExportFormat.tallyXml => encodeTallyXml(dataset, kind: kind),
    };

    final count = switch (kind) {
      AccountingExportKind.salesRegister => dataset.sales.length,
      AccountingExportKind.purchaseRegister => dataset.purchases.length,
      AccountingExportKind.expenseRegister => dataset.expenses.length,
      AccountingExportKind.gstHsnSummary => dataset.hsnRows.length,
      AccountingExportKind.fullBundle => dataset.totalRecordCount,
    };

    await AuditChainService(db: db, clock: clock).recordDataExport(
      exportKind: format == AccountingExportFormat.tallyXml
          ? 'accounting_tally_xml_${kind.fileSlug}'
          : 'accounting_csv_${kind.fileSlug}',
      actor: actor,
      details: <String, Object?>{
        'startDate': dataset.startDate,
        'endDate': dataset.endDateInclusive,
        'recordCount': count,
      },
    );

    return AccountingExportOutput(
      format: format,
      kind: kind,
      filename: filename,
      content: content,
      recordCount: count,
    );
  }

  /// Encodes finalized & cancelled bills with formula-injection protection.
  static String encodeSalesCsv(AccountingExportDataset dataset) {
    const header = <String>[
      'bill_no',
      'date',
      'customer_name',
      'subtotal_inr',
      'discount_inr',
      'misc_charges_inr',
      'round_off_inr',
      'net_total_inr',
      'cash_inr',
      'upi_inr',
      'khata_inr',
      'status',
    ];
    final buf = StringBuffer()..writeln(header.join(','));
    for (final s in dataset.sales) {
      final dateOnly =
          s.dateIso.length >= 10 ? s.dateIso.substring(0, 10) : s.dateIso;
      buf.writeln(<String>[
        AccountingExportEscapers.sanitizeExcelTextCell(s.billNo),
        AccountingExportEscapers.sanitizeExcelTextCell(dateOnly),
        AccountingExportEscapers.sanitizeExcelTextCell(s.customerName ?? 'Walk-in'),
        AccountingExportEscapers.formatRupeesCell(s.subtotalPaise),
        AccountingExportEscapers.formatRupeesCell(s.discountPaise),
        AccountingExportEscapers.formatRupeesCell(s.miscChargesPaise),
        AccountingExportEscapers.formatRupeesCell(s.roundOffPaise),
        AccountingExportEscapers.formatRupeesCell(s.totalPaise),
        AccountingExportEscapers.formatRupeesCell(s.cashPaise),
        AccountingExportEscapers.formatRupeesCell(s.upiPaise),
        AccountingExportEscapers.formatRupeesCell(s.khataPaise),
        AccountingExportEscapers.sanitizeExcelTextCell(s.status),
      ].join(','));
    }
    return buf.toString();
  }

  /// Encodes stock-in & wholesaler credit purchases with formula-injection protection.
  static String encodePurchasesCsv(AccountingExportDataset dataset) {
    const header = <String>[
      'voucher_no',
      'date',
      'source_kind',
      'supplier_name',
      'product_name',
      'qty',
      'unit_cost_inr',
      'total_inr',
      'invoice_ref',
      'note',
    ];
    final buf = StringBuffer()..writeln(header.join(','));
    for (final p in dataset.purchases) {
      final dateOnly =
          p.dateIso.length >= 10 ? p.dateIso.substring(0, 10) : p.dateIso;
      buf.writeln(<String>[
        AccountingExportEscapers.sanitizeExcelTextCell(p.voucherNo),
        AccountingExportEscapers.sanitizeExcelTextCell(dateOnly),
        AccountingExportEscapers.sanitizeExcelTextCell(p.sourceKind),
        AccountingExportEscapers.sanitizeExcelTextCell(p.supplierName),
        AccountingExportEscapers.sanitizeExcelTextCell(p.productName),
        '${p.qty}',
        AccountingExportEscapers.formatRupeesCell(p.unitCostPaise),
        AccountingExportEscapers.formatRupeesCell(p.totalPaise),
        AccountingExportEscapers.sanitizeExcelTextCell(p.invoiceRef ?? ''),
        AccountingExportEscapers.sanitizeExcelTextCell(p.note ?? ''),
      ].join(','));
    }
    return buf.toString();
  }

  /// Encodes operating expenses & petty-cash vouchers with formula-injection protection.
  static String encodeExpensesCsv(AccountingExportDataset dataset) {
    const header = <String>[
      'expense_no',
      'business_date',
      'category',
      'payment_mode',
      'amount_inr',
      'paid_to',
      'day_closing_id',
      'note',
      'status',
    ];
    final buf = StringBuffer()..writeln(header.join(','));
    for (final e in dataset.expenses) {
      buf.writeln(<String>[
        AccountingExportEscapers.sanitizeExcelTextCell(e.expenseNo),
        AccountingExportEscapers.sanitizeExcelTextCell(e.businessDate),
        AccountingExportEscapers.sanitizeExcelTextCell(e.category.dbValue),
        AccountingExportEscapers.sanitizeExcelTextCell(e.paymentMode.dbValue),
        AccountingExportEscapers.formatRupeesCell(e.amountPaise),
        AccountingExportEscapers.sanitizeExcelTextCell(e.paidTo ?? ''),
        e.dayClosingId == null ? '' : '${e.dayClosingId}',
        AccountingExportEscapers.sanitizeExcelTextCell(e.note ?? ''),
        AccountingExportEscapers.sanitizeExcelTextCell(e.status),
      ].join(','));
    }
    return buf.toString();
  }

  /// Encodes GST / HSN outward tax summary with formula-injection protection.
  static String encodeGstHsnCsv(AccountingExportDataset dataset) {
    const header = <String>[
      'hsn',
      'rate_percent',
      'taxable_inr',
      'cgst_inr',
      'sgst_inr',
      'igst_inr',
      'total_inr',
    ];
    final buf = StringBuffer()..writeln(header.join(','));
    for (final r in dataset.hsnRows) {
      buf.writeln(<String>[
        AccountingExportEscapers.sanitizeExcelTextCell(r.hsn),
        '${r.slab.percent}',
        AccountingExportEscapers.formatRupeesCell(r.taxablePaise),
        AccountingExportEscapers.formatRupeesCell(r.cgstPaise),
        AccountingExportEscapers.formatRupeesCell(r.sgstPaise),
        AccountingExportEscapers.formatRupeesCell(r.igstPaise),
        AccountingExportEscapers.formatRupeesCell(r.totalPaise),
      ].join(','));
    }
    return buf.toString();
  }

  /// Encodes combined multi-section CA bundle CSV for the selected range.
  static String encodeMonthlyBundleCsv(AccountingExportDataset dataset) {
    final buf = StringBuffer()
      ..writeln(
        <String>[
          AccountingExportEscapers.sanitizeExcelTextCell('SHOP'),
          AccountingExportEscapers.sanitizeExcelTextCell(dataset.shopName),
          AccountingExportEscapers.sanitizeExcelTextCell(
            '${dataset.startDate}..${dataset.endDateInclusive}',
          ),
          AccountingExportEscapers.sanitizeExcelTextCell(
            dataset.shopGstin ?? 'UNREGISTERED',
          ),
        ].join(','),
      )
      ..writeln()
      ..writeln('--- SALES REGISTER ---')
      ..write(encodeSalesCsv(dataset))
      ..writeln()
      ..writeln('--- PURCHASES REGISTER ---')
      ..write(encodePurchasesCsv(dataset))
      ..writeln()
      ..writeln('--- EXPENSES REGISTER ---')
      ..write(encodeExpensesCsv(dataset))
      ..writeln()
      ..writeln('--- GST HSN SUMMARY ---')
      ..write(encodeGstHsnCsv(dataset));
    return buf.toString();
  }

  /// Encodes balanced TallyPrime / Tally.ERP 9 compliant `<ENVELOPE>` XML
  /// across Sales, Credit Notes, Purchases, Payment/Expense vouchers, and HSN
  /// reference metadata (`Phase 133`).
  static String encodeTallyXml(
    AccountingExportDataset dataset, {
    AccountingExportKind kind = AccountingExportKind.fullBundle,
  }) {
    final e = AccountingExportEscapers.escapeXmlText;
    final company = e(dataset.shopName);
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<ENVELOPE>')
      ..writeln('  <HEADER>')
      ..writeln('    <TALLYREQUEST>Import Data</TALLYREQUEST>')
      ..writeln('  </HEADER>')
      ..writeln('  <BODY>')
      ..writeln('    <IMPORTDATA>')
      ..writeln('      <REQUESTDESC>')
      ..writeln('        <REPORTNAME>Vouchers</REPORTNAME>')
      ..writeln('        <STATICVARIABLES>')
      ..writeln('          <SVCURRENTCOMPANY>$company</SVCURRENTCOMPANY>')
      ..writeln('        </STATICVARIABLES>')
      ..writeln('      </REQUESTDESC>')
      ..writeln('      <REQUESTDATA>');

    final includeSales = kind == AccountingExportKind.fullBundle ||
        kind == AccountingExportKind.salesRegister ||
        kind == AccountingExportKind.gstHsnSummary;
    final includePurchases = kind == AccountingExportKind.fullBundle ||
        kind == AccountingExportKind.purchaseRegister;
    final includeExpenses = kind == AccountingExportKind.fullBundle ||
        kind == AccountingExportKind.expenseRegister;

    if (includeSales) {
      for (final s in dataset.sales) {
        if (!s.isFinal || s.totalPaise <= 0) continue;
        final legs = <_TallyLedgerLeg>[
          if (s.cashPaise > 0)
            _TallyLedgerLeg(
              ledgerName: 'Cash',
              isDeemedPositive: true,
              paise: -s.cashPaise,
            ),
          if (s.upiPaise > 0)
            _TallyLedgerLeg(
              ledgerName: 'Bank / UPI',
              isDeemedPositive: true,
              paise: -s.upiPaise,
            ),
          if (s.khataPaise > 0)
            _TallyLedgerLeg(
              ledgerName: s.customerName ?? 'Sundry Debtors (Khata)',
              isDeemedPositive: true,
              paise: -s.khataPaise,
            ),
          _TallyLedgerLeg(
            ledgerName: 'Sales Account',
            isDeemedPositive: false,
            paise: s.totalPaise,
          ),
        ];
        _writeTallyVoucher(
          buf,
          vchType: 'Sales',
          voucherNo: s.billNo,
          tallyDate: AccountingExportEscapers.toTallyDate(s.dateIso),
          partyLedgerName: s.customerName ?? 'Cash',
          narration:
              'Bill ${s.billNo} (${s.customerName ?? 'Walk-in'})',
          legs: legs,
        );
      }

      if (kind == AccountingExportKind.fullBundle) {
        for (final ret in dataset.returns) {
          if (ret.totalRefundPaise <= 0) continue;
          final legs = <_TallyLedgerLeg>[
            _TallyLedgerLeg(
              ledgerName: 'Sales Returns',
              isDeemedPositive: true,
              paise: -ret.totalRefundPaise,
            ),
            if (ret.cashRefundPaise > 0)
              _TallyLedgerLeg(
                ledgerName: 'Cash',
                isDeemedPositive: false,
                paise: ret.cashRefundPaise,
              ),
            if (ret.upiRefundPaise > 0)
              _TallyLedgerLeg(
                ledgerName: 'Bank / UPI',
                isDeemedPositive: false,
                paise: ret.upiRefundPaise,
              ),
            if (ret.khataCreditPaise > 0)
              _TallyLedgerLeg(
                ledgerName: ret.customerName ?? 'Sundry Debtors (Khata)',
                isDeemedPositive: false,
                paise: ret.khataCreditPaise,
              ),
          ];
          _writeTallyVoucher(
            buf,
            vchType: 'Credit Note',
            voucherNo: ret.creditNoteNo,
            tallyDate: AccountingExportEscapers.toTallyDate(ret.dateIso),
            partyLedgerName: ret.customerName ?? 'Cash',
            narration: ret.reason ?? 'Sales Return ${ret.creditNoteNo}',
            legs: legs,
          );
        }
      }
    }

    if (includePurchases) {
      for (final p in dataset.purchases) {
        if (p.totalPaise <= 0) continue;
        final party = p.supplierName.trim().isEmpty
            ? 'Cash Purchase'
            : p.supplierName;
        final legs = <_TallyLedgerLeg>[
          _TallyLedgerLeg(
            ledgerName: 'Purchase Account',
            isDeemedPositive: true,
            paise: -p.totalPaise,
          ),
          _TallyLedgerLeg(
            ledgerName: party,
            isDeemedPositive: false,
            paise: p.totalPaise,
          ),
        ];
        _writeTallyVoucher(
          buf,
          vchType: 'Purchase',
          voucherNo: p.voucherNo,
          tallyDate: AccountingExportEscapers.toTallyDate(p.dateIso),
          partyLedgerName: party,
          narration:
              '${p.productName} × ${p.qty}${p.invoiceRef == null ? '' : ' (Ref: ${p.invoiceRef})'}',
          legs: legs,
        );
      }
    }

    if (includeExpenses) {
      for (final exp in dataset.expenses) {
        if (!exp.isPosted || exp.amountPaise <= 0) continue;
        final payLedger = exp.paymentMode == ExpensePaymentMode.cashDrawer
            ? 'Cash'
            : 'Bank / UPI';
        final legs = <_TallyLedgerLeg>[
          _TallyLedgerLeg(
            ledgerName: '${exp.category.displayLabel} Expense',
            isDeemedPositive: true,
            paise: -exp.amountPaise,
          ),
          _TallyLedgerLeg(
            ledgerName: payLedger,
            isDeemedPositive: false,
            paise: exp.amountPaise,
          ),
        ];
        _writeTallyVoucher(
          buf,
          vchType: 'Payment',
          voucherNo: exp.expenseNo,
          tallyDate: AccountingExportEscapers.toTallyDate(exp.businessDate),
          partyLedgerName: payLedger,
          narration: <String>[
            exp.category.displayLabel,
            if (exp.paidTo != null) 'to ${exp.paidTo}',
            if (exp.note != null) exp.note!,
          ].join(' • '),
          legs: legs,
        );
      }
    }

    if ((kind == AccountingExportKind.gstHsnSummary ||
            kind == AccountingExportKind.fullBundle) &&
        dataset.hsnRows.isNotEmpty) {
      buf.writeln('        <TALLYMESSAGE xmlns:UDF="TallyUDF">');
      buf.writeln('          <GSTHSNSUMMARY>');
      for (final r in dataset.hsnRows) {
        buf
          ..writeln('            <HSNITEM>')
          ..writeln('              <HSNCODE>${e(r.hsn)}</HSNCODE>')
          ..writeln('              <GSTRATE>${r.slab.percent}</GSTRATE>')
          ..writeln(
            '              <TAXABLEVALUE>${AccountingExportEscapers.formatRupeesCell(r.taxablePaise)}</TAXABLEVALUE>',
          )
          ..writeln(
            '              <CGST>${AccountingExportEscapers.formatRupeesCell(r.cgstPaise)}</CGST>',
          )
          ..writeln(
            '              <SGST>${AccountingExportEscapers.formatRupeesCell(r.sgstPaise)}</SGST>',
          )
          ..writeln(
            '              <IGST>${AccountingExportEscapers.formatRupeesCell(r.igstPaise)}</IGST>',
          )
          ..writeln('            </HSNITEM>');
      }
      buf
        ..writeln('          </GSTHSNSUMMARY>')
        ..writeln('        </TALLYMESSAGE>');
    }

    buf
      ..writeln('      </REQUESTDATA>')
      ..writeln('    </IMPORTDATA>')
      ..writeln('  </BODY>')
      ..writeln('</ENVELOPE>');

    return buf.toString();
  }

  static void _writeTallyVoucher(
    StringBuffer buf, {
    required String vchType,
    required String voucherNo,
    required String tallyDate,
    required String partyLedgerName,
    required String narration,
    required List<_TallyLedgerLeg> legs,
  }) {
    final e = AccountingExportEscapers.escapeXmlText;
    final balanceCheck =
        legs.fold<int>(0, (int sum, _TallyLedgerLeg l) => sum + l.paise);
    if (balanceCheck != 0) {
      throw ValidationFailure(
        'Unbalanced Tally voucher $voucherNo: net $balanceCheck paise.',
      );
    }

    buf
      ..writeln('        <TALLYMESSAGE xmlns:UDF="TallyUDF">')
      ..writeln('          <VOUCHER VCHTYPE="${e(vchType)}" ACTION="Create">')
      ..writeln('            <DATE>$tallyDate</DATE>')
      ..writeln('            <VOUCHERTYPENAME>${e(vchType)}</VOUCHERTYPENAME>')
      ..writeln('            <VOUCHERNUMBER>${e(voucherNo)}</VOUCHERNUMBER>')
      ..writeln(
        '            <PARTYLEDGERNAME>${e(partyLedgerName)}</PARTYLEDGERNAME>',
      )
      ..writeln('            <NARRATION>${e(narration)}</NARRATION>');

    for (final leg in legs) {
      buf
        ..writeln('            <ALLLEDGERENTRIES.LIST>')
        ..writeln(
          '              <LEDGERNAME>${e(leg.ledgerName)}</LEDGERNAME>',
        )
        ..writeln(
          '              <ISDEEMEDPOSITIVE>${leg.isDeemedPositive ? 'Yes' : 'No'}</ISDEEMEDPOSITIVE>',
        )
        ..writeln(
          '              <AMOUNT>${AccountingExportEscapers.formatRupeesCell(leg.paise)}</AMOUNT>',
        )
        ..writeln('            </ALLLEDGERENTRIES.LIST>');
    }

    buf
      ..writeln('          </VOUCHER>')
      ..writeln('        </TALLYMESSAGE>');
  }
}

class _TallyLedgerLeg {
  const _TallyLedgerLeg({
    required this.ledgerName,
    required this.isDeemedPositive,
    required this.paise,
  });

  final String ledgerName;
  final bool isDeemedPositive;
  final int paise;
}
