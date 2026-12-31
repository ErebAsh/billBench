// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/pdf/khata_statement_pdf.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  test('KhataStatementFilter computes opening, period, and closing balances across date range', () {
    final snapshot = CustomerLedgerSnapshot(
      customer: const CustomerRow(
        id: 1,
        name: 'Ramesh Verma',
        phone: '9876543210',
        isPinned: false,
      ),
      balancePaise: 17000,
      entries: <KhataLedgerEntryDetail>[
        // Before range (opening = 10000p)
        KhataLedgerEntryDetail(
          billNo: 'BB-1',
          entry: const KhataEntryRow(
            id: 1,
            branchId: 1,
            customerId: 1,
            billId: 1,
            amountPaise: 10000,
            createdAt: '2026-11-15T10:00:00Z',
          ),
        ),
        // In range credit +12000p -> running 22000p
        KhataLedgerEntryDetail(
          billNo: 'BB-2',
          billItems: const <LedgerItemDetail>[
            LedgerItemDetail(
              nameSnapshot: 'Sugar 1kg',
              qty: 2000,
              unit: ProductUnit.kg,
              lineTotalPaise: 12000,
            ),
          ],
          entry: const KhataEntryRow(
            id: 2,
            branchId: 1,
            customerId: 1,
            billId: 2,
            amountPaise: 12000,
            createdAt: '2026-12-05T11:00:00Z',
          ),
        ),
        // In range repayment -5000p -> running 17000p
        KhataLedgerEntryDetail(
          paymentMethod: 'upi',
          entry: const KhataEntryRow(
            id: 3,
            branchId: 1,
            customerId: 1,
            paymentId: 1,
            amountPaise: -5000,
            createdAt: '2026-12-10T12:00:00Z',
          ),
        ),
        // After range (excluded)
        KhataLedgerEntryDetail(
          billNo: 'BB-3',
          entry: const KhataEntryRow(
            id: 4,
            branchId: 1,
            customerId: 1,
            billId: 3,
            amountPaise: 8000,
            createdAt: '2026-12-25T10:00:00Z',
          ),
        ),
      ],
    );

    final statement = KhataStatementFilter.build(
      ledger: snapshot,
      shopName: 'Sharma Kirana',
      startDate: DateTime(2026, 12, 1),
      endDateInclusive: DateTime(2026, 12, 20),
    );

    expect(statement.openingBalancePaise, 10000);
    expect(statement.totalCreditAddedPaise, 12000);
    expect(statement.totalSettledPaise, 5000);
    expect(statement.closingBalancePaise, 17000);
    expect(statement.rows, hasLength(2));
    expect(statement.rows[0].runningBalancePaise, 22000);
    expect(statement.rows[1].runningBalancePaise, 17000);

    expect(
      () => KhataStatementFilter.build(
        ledger: snapshot,
        shopName: 'Sharma Kirana',
        startDate: DateTime(2026, 12, 20),
        endDateInclusive: DateTime(2026, 12, 1),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('KhataStatementPdfService generates non-empty valid A4 PDF bytes', () async {
    final service = KhataStatementPdfService(
      fontThemeLoader: () async => pw.ThemeData.base(),
    );
    final data = KhataStatementFilter.build(
      ledger: CustomerLedgerSnapshot(
        customer: const CustomerRow(id: 2, name: 'Asha Devi', isPinned: true),
        balancePaise: 4400,
        entries: const <KhataLedgerEntryDetail>[
          KhataLedgerEntryDetail(
            billNo: 'BB-10',
            billItems: <LedgerItemDetail>[
              LedgerItemDetail(
                nameSnapshot: 'Atta',
                qty: 1000,
                unit: ProductUnit.kg,
                lineTotalPaise: 4400,
              ),
            ],
            entry: KhataEntryRow(
              id: 10,
              branchId: 1,
              customerId: 2,
              billId: 10,
              amountPaise: 4400,
              createdAt: '2026-12-12T09:00:00Z',
            ),
          ),
        ],
      ),
      shopName: 'Kirana Mart',
    );

    final bytes = await service.buildPdf(data);
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });

  testWidgets('CustomerLedgerScreen exports date-range statement PDF on tap', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final clock = FixedClock(DateTime(2026, 12, 27, 16, 0));

    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(name: 'Statement Shop', language: 'en', pin: '1234');

    final product = await ProductRepository(db: db, clock: clock).upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal',
        unit: ProductUnit.kg,
        pricePaise: 15000,
        stockQty: 5000,
      ),
    );
    final customer = await CustomerRepository(db: db).createCustomer(name: 'Meena');
    await BillRepository(db: db, clock: clock).saveBill(
      CheckoutDraft(
        lines: <CartLine>[
          CartLine(
            productId: product.id,
            nameSnapshot: product.name,
            unit: ProductUnit.kg,
            unitPricePaise: 15000,
            qty: 1000,
          ),
        ],
        discountPaise: 0,
        cashPaise: 0,
        upiPaise: 0,
        khataPaise: 15000,
        customerId: customer.id,
      ),
    );

    Uint8List? sharedPdf;
    String? sharedName;

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(clock),
          shopConfiguredProvider.overrideWithValue(true),
          pinVerifierProvider.overrideWithValue((_) async => true),
          khataStatementPdfServiceProvider.overrideWithValue(
            KhataStatementPdfService(
              fontThemeLoader: () async => pw.ThemeData.base(),
            ),
          ),
          a4PdfShareProvider.overrideWithValue((
            Uint8List bytes,
            String fileName,
          ) async {
            sharedPdf = bytes;
            sharedName = fileName;
          }),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(
      AppRouter.goToCustomerLedger(
        navKey.currentContext!,
        args: CustomerLedgerArgs(customerId: customer.id),
      ),
    );
    await tester.pumpAndSettle();

    for (final d in <String>['1', '2', '3', '4']) {
      await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('ledger_statement_pdf_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('statement_pdf_30d_btn')));
    await tester.pumpAndSettle();

    expect(sharedPdf, isNotNull);
    expect(sharedPdf!.length, greaterThan(500));
    expect(sharedName, 'khata_statement_${customer.id}.pdf');
    expect(const Value<int>(1).present, isTrue);
  });
}
