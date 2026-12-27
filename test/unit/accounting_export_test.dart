// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/features/reports/pnl_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/import_export/accounting_export_service.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  group('AccountingExportEscapers CSV formula injection & XML safety', () {
    test('neutralizes =, +, -, @, tab, CR, LF and leading-whitespace formula triggers across CSV cells', () {
      const dangerousPayloads = <String>[
        '=cmd|\'/C calc\'!A0',
        '+1+1',
        '-2+3+cmd|\'/C calc\'!A0',
        '@SUM(1+1)*cmd|\'/C calc\'!A0',
        '\t=HYPERLINK("http://evil")',
        '\r=1+1',
        '   =IMPORTXML("http://evil")',
      ];

      for (final payload in dangerousPayloads) {
        final escaped = AccountingExportEscapers.sanitizeExcelTextCell(payload);
        // Must NEVER leave raw unquoted trigger at start of spreadsheet cell!
        final unquoted = escaped.startsWith('"') && escaped.endsWith('"')
            ? escaped.substring(1, escaped.length - 1)
            : escaped;
        expect(
          unquoted.startsWith("'"),
          isTrue,
          reason: 'Expected leading single-quote neutralization for $payload -> $escaped',
        );
      }

      // Quotes & commas remain strictly RFC-4180 compliant.
      expect(
        AccountingExportEscapers.sanitizeExcelTextCell('Ram, "Super" Store'),
        '"Ram, ""Super"" Store"',
      );

      // XML strips invalid control chars and escapes entities cleanly.
      final xmlSafe = AccountingExportEscapers.escapeXmlText(
        'A & B <Corp> "Quoted" \'Tag\'\u0001\u0007',
      );
      expect(xmlSafe, 'A &amp; B &lt;Corp&gt; &quot;Quoted&quot; &apos;Tag&apos;');
      expect(AccountingExportEscapers.toTallyDate('2026-12-27T18:30:00Z'), '20261227');
    });

    test('encodes Sales, Purchases, Expenses & GST/HSN CSV registers with poisoned names safely neutralized', () {
      final dataset = AccountingExportDataset(
        shopName: 'Kumar & Sons',
        shopGstin: '27ABCDE1234F1Z5',
        startDate: '2026-12-01',
        endDateInclusive: '2026-12-31',
        sales: const <AccountingSaleRecord>[
          AccountingSaleRecord(
            billNo: 'BB-1001',
            dateIso: '2026-12-10T10:00:00',
            customerName: '=HYPERLINK("http://attacker")',
            subtotalPaise: 50000,
            discountPaise: 2500,
            miscChargesPaise: 0,
            roundOffPaise: 0,
            totalPaise: 47500,
            cashPaise: 27500,
            upiPaise: 20000,
            khataPaise: 0,
            status: 'final',
          ),
        ],
        purchases: const <AccountingPurchaseRecord>[
          AccountingPurchaseRecord(
            voucherNo: 'PE-1001',
            dateIso: '2026-12-05',
            sourceKind: 'stock_in',
            supplierName: '+Metro Wholesale',
            productName: '@Dal 1kg',
            qty: 10,
            unitCostPaise: 9500,
            totalPaise: 95000,
          ),
        ],
        expenses: const <AccountingExpenseRecord>[
          AccountingExpenseRecord(
            expenseNo: 'EX-1001',
            businessDate: '2026-12-08',
            category: ExpenseCategory.pettyCash,
            paymentMode: ExpensePaymentMode.cashDrawer,
            amountPaise: 4500,
            status: 'posted',
            paidTo: '-Tea Vendor',
            note: '  =2+2',
          ),
        ],
        hsnRows: const <HsnOutwardSummaryRow>[
          HsnOutwardSummaryRow(
            hsn: '1006',
            slab: GstSlab.five,
            taxablePaise: 45238,
            cgstPaise: 1131,
            sgstPaise: 1131,
            igstPaise: 0,
          ),
        ],
      );

      final salesCsv = AccountingExportService.encodeSalesCsv(dataset);
      expect(salesCsv, contains("'=HYPERLINK("));
      expect(salesCsv, contains('BB-1001,2026-12-10,'));
      expect(salesCsv, contains('475.00,275.00,200.00,0.00,final'));

      final purchasesCsv = AccountingExportService.encodePurchasesCsv(dataset);
      expect(purchasesCsv, contains("'+Metro Wholesale,'@Dal 1kg"));
      expect(purchasesCsv, contains('950.00'));

      final expensesCsv = AccountingExportService.encodeExpensesCsv(dataset);
      expect(expensesCsv, contains("'-Tea Vendor"));
      expect(expensesCsv, contains(",'  =2+2,"));

      final gstCsv = AccountingExportService.encodeGstHsnCsv(dataset);
      expect(gstCsv, contains('1006,5,452.38,11.31,11.31,0.00,475.00'));

      final bundleCsv = AccountingExportService.encodeMonthlyBundleCsv(dataset);
      expect(bundleCsv, contains('--- SALES REGISTER ---'));
      expect(bundleCsv, contains('--- PURCHASES REGISTER ---'));
      expect(bundleCsv, contains('--- EXPENSES REGISTER ---'));
      expect(bundleCsv, contains('--- GST HSN SUMMARY ---'));
    });

    test('generates well-formed Tally ENVELOPE XML where every <VOUCHER> nets to exact zero paise', () {
      final dataset = AccountingExportDataset(
        shopName: 'Sharma & Co <Retail>',
        shopGstin: '27ABCDE1234F1Z5',
        startDate: '2026-12-01',
        endDateInclusive: '2026-12-31',
        sales: const <AccountingSaleRecord>[
          AccountingSaleRecord(
            billNo: 'BB-1001',
            dateIso: '2026-12-15T12:00:00',
            customerName: 'A & B Traders',
            subtotalPaise: 50000,
            discountPaise: 0,
            miscChargesPaise: 0,
            roundOffPaise: 0,
            totalPaise: 50000,
            cashPaise: 20000,
            upiPaise: 15000,
            khataPaise: 15000,
            status: 'final',
          ),
        ],
        purchases: const <AccountingPurchaseRecord>[
          AccountingPurchaseRecord(
            voucherNo: 'VL-1001',
            dateIso: '2026-12-12',
            sourceKind: 'credit_invoice',
            supplierName: 'Metro <Wholesale>',
            productName: 'Wholesale Credit Invoice',
            qty: 1,
            unitCostPaise: 30000,
            totalPaise: 30000,
            invoiceRef: 'INV-88',
          ),
        ],
        expenses: const <AccountingExpenseRecord>[
          AccountingExpenseRecord(
            expenseNo: 'EX-1001',
            businessDate: '2026-12-14',
            category: ExpenseCategory.rent,
            paymentMode: ExpensePaymentMode.bankUpi,
            amountPaise: 800000,
            status: 'posted',
            paidTo: 'Landlord & Co',
          ),
        ],
        returns: const <AccountingReturnRecord>[
          AccountingReturnRecord(
            creditNoteNo: 'CN-1001',
            dateIso: '2026-12-16',
            cashRefundPaise: 5000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
            totalRefundPaise: 5000,
            reason: 'Damaged pack',
          ),
        ],
        hsnRows: const <HsnOutwardSummaryRow>[
          HsnOutwardSummaryRow(
            hsn: '1006',
            slab: GstSlab.five,
            taxablePaise: 47619,
            cgstPaise: 1191,
            sgstPaise: 1190,
            igstPaise: 0,
          ),
        ],
      );

      final xml = AccountingExportService.encodeTallyXml(dataset);

      // Well-formed XML header + company entity escape + core Tally envelope tags.
      expect(xml, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(xml, contains('<TALLYREQUEST>Import Data</TALLYREQUEST>'));
      expect(
        xml,
        contains('<SVCURRENTCOMPANY>Sharma &amp; Co &lt;Retail&gt;</SVCURRENTCOMPANY>'),
      );
      expect(xml, contains('<DATE>20261215</DATE>'));
      expect(xml, contains('<PARTYLEDGERNAME>A &amp; B Traders</PARTYLEDGERNAME>'));
      expect(xml, contains('<VOUCHER VCHTYPE="Sales" ACTION="Create">'));
      expect(xml, contains('<VOUCHER VCHTYPE="Credit Note" ACTION="Create">'));
      expect(xml, contains('<VOUCHER VCHTYPE="Purchase" ACTION="Create">'));
      expect(xml, contains('<VOUCHER VCHTYPE="Payment" ACTION="Create">'));
      expect(xml, contains('<HSNCODE>1006</HSNCODE>'));

      // Parse every <VOUCHER>...</VOUCHER> block and assert exact zero-paise ledger sum!
      final voucherPattern = RegExp(r'<VOUCHER[^>]*>([\s\S]*?)</VOUCHER>');
      final amountPattern = RegExp(r'<AMOUNT>(-?\d+\.\d{2})</AMOUNT>');
      final vouchers = voucherPattern.allMatches(xml).toList();
      expect(vouchers, hasLength(4));

      for (final v in vouchers) {
        var netPaise = 0;
        for (final amtMatch in amountPattern.allMatches(v.group(1)!)) {
          final parsed =
              AccountingExportTestHelpers.parseRupeesToPaise(amtMatch.group(1)!);
          netPaise += parsed;
        }
        expect(netPaise, 0, reason: 'Voucher XML amounts must net to 0 paise');
      }

      // Check tag stack balance cleanly across the whole document.
      expect(_areXmlTagsBalanced(xml), isTrue);
    });
  });

  group('AccountingExportService SQLite integration, audit logging & UI sheet', () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;
    late CustomerRepository customerRepo;
    late BillRepository billRepo;
    late PurchaseRepository purchaseRepo;
    late ExpenseRepository expenseRepo;
    late VendorLedgerRepository vendorRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 27, 15, 0));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      );
      await shopRepo.saveInitialSetup(
        name: 'Patel Kirana',
        language: 'en',
        pin: '1234',
        upiId: 'patel@upi',
      );
      productRepo = ProductRepository(db: db, clock: clock);
      customerRepo = CustomerRepository(db: db);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
      purchaseRepo = PurchaseRepository(db: db, clock: clock);
      expenseRepo = ExpenseRepository(db: db, clock: clock);
      vendorRepo = VendorLedgerRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    Future<GstConfig> seedExportDatabase() async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice 1kg',
          unit: ProductUnit.piece,
          pricePaise: 10500,
          costPaise: 8500,
          stockQty: 50,
        ),
      );
      final cust = await customerRepo.createCustomer(name: 'Rohan');
      final sup = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Agro Supply'),
      );

      await purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: rice.id,
          supplierId: sup.id,
          qty: 20,
          costPaise: 8500,
          onCredit: true,
          invoiceRef: 'AG-10',
        ),
      );
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: rice.id,
              nameSnapshot: rice.name,
              unit: ProductUnit.piece,
              qty: 2,
              unitPricePaise: 10500,
            ),
          ],
          discountPaise: 0,
          cashPaise: 10000,
          upiPaise: 11000,
          khataPaise: 0,
          customerId: cust.id,
        ),
      );
      await expenseRepo.recordExpense(
        const RecordExpenseInput(
          businessDate: '2026-12-27',
          category: ExpenseCategory.transport,
          amountPaise: 5000,
          paidTo: 'Rickshaw',
        ),
      );
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: sup.id,
          amountPaise: 40000,
          entryDate: '2026-12-27',
          invoiceRef: 'AG-EXTRA',
        ),
      );

      return GstConfig(
        enabled: true,
        gstin: '27ABCDE1234F1Z5',
        productRules: <int, ProductTaxRule>{
          rice.id: const ProductTaxRule(hsn: '1006', slab: GstSlab.five),
        },
      );
    }

    test('exports SQLite sales, purchases, expenses & GST/HSN in CSV and Tally XML and logs to SHA-256 audit chain', () async {
      final gst = await seedExportDatabase();
      final service = AccountingExportService(
        db: db,
        clock: clock,
        gstConfig: gst,
      );
      final range = ReportDateRange(
        startDate: DateTime(2026, 12, 1),
        endDateInclusive: DateTime(2026, 12, 31),
      );

      final csvOut = await service.generateExport(
        range: range,
        format: AccountingExportFormat.excelSafeCsv,
        kind: AccountingExportKind.fullBundle,
      );
      expect(csvOut.filename, 'billbench_bundle_2026-12-01_to_2026-12-31.csv');
      expect(csvOut.content, contains('BB-1001'));
      expect(csvOut.content, contains('Basmati Rice 1kg'));
      expect(csvOut.content, contains('EX-1001'));
      expect(csvOut.content, contains('1006,5,200.00,5.00,5.00,0.00,210.00'));

      final xmlOut = await service.generateExport(
        range: range,
        format: AccountingExportFormat.tallyXml,
        kind: AccountingExportKind.fullBundle,
      );
      expect(xmlOut.filename, 'billbench_bundle_2026-12-01_to_2026-12-31.xml');
      expect(_areXmlTagsBalanced(xmlOut.content), isTrue);
      expect(xmlOut.content, contains('<HSNCODE>1006</HSNCODE>'));

      final events = await AuditChainService(db: db, clock: clock).listEvents();
      expect(
        events
            .where((e) => e.eventType == SecurityAuditEventType.dataExport.dbValue)
            .length,
        2,
      );
      expect((await AuditChainService(db: db, clock: clock).verifyChain()).isValid, isTrue);
    });

    testWidgets(
      'PnlScreen opens AccountingExportSheet, exports Tally XML, shares payload, and passes 48dp targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final gst = await seedExportDatabase();
        String? sharedPayload;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              accountingExportServiceProvider.overrideWithValue(
                AccountingExportService(
                  db: db,
                  clock: clock,
                  gstConfig: gst,
                ),
              ),
              lowStockShareProvider.overrideWithValue((String text) async {
                sharedPayload = text;
              }),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const PnlScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        await tester.tap(find.byKey(const ValueKey<String>('pnl_ca_export_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('accounting_export_sheet')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey<String>('export_fmt_tallyXml')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('accounting_export_share_btn')),
        );
        await tester.pumpAndSettle();

        expect(sharedPayload, isNotNull);
        expect(sharedPayload, contains('<ENVELOPE>'));
        expect(sharedPayload, contains('BB-1001'));
        expect(
          find.byKey(const ValueKey<String>('accounting_export_status')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}

bool _areXmlTagsBalanced(String xml) {
  final withoutHeader = xml.replaceAll(RegExp(r'<\?xml[^>]*\?>'), '');
  final tagRegex = RegExp(r'<(/?)([A-Za-z0-9_.:-]+)[^>]*?(/?)>');
  final stack = <String>[];
  for (final match in tagRegex.allMatches(withoutHeader)) {
    final isClosing = match.group(1) == '/';
    final tagName = match.group(2)!;
    final isSelfClosing = match.group(3) == '/';
    if (isSelfClosing) continue;
    if (!isClosing) {
      stack.add(tagName);
    } else {
      if (stack.isEmpty || stack.last != tagName) return false;
      stack.removeLast();
    }
  }
  return stack.isEmpty;
}

abstract final class AccountingExportTestHelpers {
  static int parseRupeesToPaise(String raw) {
    final trimmed = raw.trim();
    final negative = trimmed.startsWith('-');
    final unsigned = negative ? trimmed.substring(1) : trimmed;
    final parts = unsigned.split('.');
    final rupees = int.parse(parts[0]);
    final paisePart = int.parse(parts[1]);
    final total = rupees * 100 + paisePart;
    return negative ? -total : total;
  }
}
