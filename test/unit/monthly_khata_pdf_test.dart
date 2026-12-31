// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/services/printer/monthly_khata_statement_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  group('Phase 170: MonthlyKhataPassbookBuilder & PDF Service', () {
    test(
      'verifies opening + debits - credits == closing and continuous month-to-month carry-forward across 12-month fixtures',
      () async {
        final entries = <KhataLedgerEntryDetail>[];
        var nextId = 1;
        var nextBillId = 100;
        var nextPaymentId = 500;

        // Pre-period balance carried forward from 2025-12 (+₹450.00 = 45000 paise).
        entries.add(
          KhataLedgerEntryDetail(
            billNo: 'BB-990',
            billItems: const <LedgerItemDetail>[
              LedgerItemDetail(
                nameSnapshot: 'Atta 10kg',
                qty: 1,
                unit: ProductUnit.piece,
                lineTotalPaise: 45000,
              ),
            ],
            entry: KhataEntryRow(
              id: nextId++,
              branchId: 1,
              customerId: 7,
              billId: nextBillId++,
              amountPaise: 45000,
              createdAt: '2025-12-20T10:00:00Z',
              note: 'Credit on Bill BB-990',
            ),
          ),
        );

        // 12 months (2026-01 .. 2026-12) covering bills, payments, returns,
        // cancellations, deposits, and quiet zero-activity months.
        for (var month = 1; month <= 12; month++) {
          final m = month.toString().padLeft(2, '0');

          if (month == 5) {
            // Quiet zero-activity month -> carry forward opening unchanged.
            continue;
          }

          // Two credit bills every active month.
          final b1Paise = 15000 + (month * 500);
          entries.add(
            KhataLedgerEntryDetail(
              billNo: 'BB-$nextBillId',
              billItems: <LedgerItemDetail>[
                LedgerItemDetail(
                  nameSnapshot: 'Fresh Milk 2L',
                  qty: 2000,
                  unit: ProductUnit.litre,
                  lineTotalPaise: 12000,
                ),
                LedgerItemDetail(
                  nameSnapshot: 'Loose Sugar',
                  qty: 1000,
                  unit: ProductUnit.kg,
                  lineTotalPaise: b1Paise - 12000,
                ),
              ],
              entry: KhataEntryRow(
                id: nextId++,
                branchId: 1,
                customerId: 7,
                billId: nextBillId++,
                amountPaise: b1Paise,
                createdAt: '2026-$m-04T09:15:00Z',
                note: 'Credit on Bill BB-${nextBillId - 1}',
              ),
            ),
          );

          final b2Paise = 8000;
          final b2BillId = nextBillId++;
          entries.add(
            KhataLedgerEntryDetail(
              billNo: 'BB-$b2BillId',
              billItems: const <LedgerItemDetail>[
                LedgerItemDetail(
                  nameSnapshot: 'Toor Dal',
                  qty: 500,
                  unit: ProductUnit.kg,
                  lineTotalPaise: 8000,
                ),
              ],
              entry: KhataEntryRow(
                id: nextId++,
                branchId: 1,
                customerId: 7,
                billId: b2BillId,
                amountPaise: b2Paise,
                createdAt: '2026-$m-14T18:30:00Z',
                note: 'Credit on Bill BB-$b2BillId',
              ),
            ),
          );

          // Partial UPI/Cash payment mid-month.
          entries.add(
            KhataLedgerEntryDetail(
              paymentMethod: month.isEven ? 'upi' : 'cash',
              entry: KhataEntryRow(
                id: nextId++,
                branchId: 1,
                customerId: 7,
                paymentId: nextPaymentId++,
                amountPaise: -(12000 + (month * 250)),
                createdAt: '2026-$m-18T11:00:00Z',
                note: month.isEven ? 'UPI Repayment' : 'Cash Repayment',
              ),
            ),
          );

          // Quarterly sales returns, cancellations, or container deposits.
          if (month % 3 == 0) {
            entries.add(
              KhataLedgerEntryDetail(
                billNo: 'BB-$b2BillId',
                entry: KhataEntryRow(
                  id: nextId++,
                  branchId: 1,
                  customerId: 7,
                  billId: b2BillId,
                  amountPaise: -2500,
                  createdAt: '2026-$m-20T16:00:00Z',
                  note: 'Credit Note CN-$month for Bill BB-$b2BillId',
                ),
              ),
            );
          } else if (month == 7) {
            entries.add(
              KhataLedgerEntryDetail(
                billNo: 'BB-$b2BillId',
                billStatus: 'cancelled',
                entry: KhataEntryRow(
                  id: nextId++,
                  branchId: 1,
                  customerId: 7,
                  billId: b2BillId,
                  amountPaise: -b2Paise,
                  createdAt: '2026-$m-21T12:00:00Z',
                  note: 'Cancelled Bill BB-$b2BillId',
                ),
              ),
            );
          } else if (month == 10) {
            entries.add(
              KhataLedgerEntryDetail(
                entry: KhataEntryRow(
                  id: nextId++,
                  branchId: 1,
                  customerId: 7,
                  amountPaise: 5000,
                  createdAt: '2026-$m-22T09:00:00Z',
                  note: 'Container Deposit: 1 x Beverage / Dairy Crate',
                ),
              ),
            );
            entries.add(
              KhataLedgerEntryDetail(
                entry: KhataEntryRow(
                  id: nextId++,
                  branchId: 1,
                  customerId: 7,
                  amountPaise: -5000,
                  createdAt: '2026-$m-28T09:00:00Z',
                  note: 'Container Return Credit: 1 x Beverage / Dairy Crate',
                ),
              ),
            );
          }
        }

        final netExpectedClosing = entries.fold<int>(
          0,
          (int sum, KhataLedgerEntryDetail d) => sum + d.entry.amountPaise,
        );

        final snapshot = CustomerLedgerSnapshot(
          customer: const CustomerRow(
            id: 7,
            name: 'Verma Parivar',
            phone: '9876543210',
            isPinned: true,
          ),
          balancePaise: netExpectedClosing,
          entries: entries,
        );

        final series = MonthlyKhataPassbookBuilder.buildTwelveMonthSeries(
          ledger: snapshot,
          shopName: 'Shree Ganesh Kirana',
          shopPhone: '9811001122',
          shopAddress: 'Main Market, Sector 14',
          shopUpiId: 'ganesh@upi',
          startYear: 2026,
          startMonth: 1,
        );

        expect(series, hasLength(12));
        expect(series.first.openingBalancePaise, 45000);

        for (var i = 0; i < series.length; i++) {
          final m = series[i];
          expect(m.isBalanced, isTrue);
          expect(m.reconciliationVariancePaise, 0);
          expect(
            m.openingBalancePaise + m.totalDebitsPaise - m.totalCreditsPaise,
            m.closingBalancePaise,
          );
          if (i > 0) {
            expect(m.openingBalancePaise, series[i - 1].closingBalancePaise);
          }
        }

        // Verify quiet May passbook retains carried-forward due with 0 lines.
        final may = series[4];
        expect(may.month, 5);
        expect(may.lines, isEmpty);
        expect(may.openingBalancePaise, may.closingBalancePaise);

        // Verify March includes sales return bucket & dated bills.
        final march = series[2];
        expect(march.month, 3);
        expect(march.datedBills, hasLength(2));
        expect(march.paymentCount, 1);
        expect(march.returnCount, 1);
        expect(march.returnsPaise, 2500);

        // Verify October captures deposit charge + deposit refund cleanly.
        final oct = series[9];
        expect(oct.depositDebitsPaise, 5000);
        expect(oct.returnsPaise, 5000);

        expect(series.last.closingBalancePaise, netExpectedClosing);

        // Render A4 PDFs for populated, quiet, and deposit-bearing months.
        final pdfService = MonthlyKhataStatementPdfService(
          fontThemeLoader: () async => pw.ThemeData.base(),
        );
        for (final target in <MonthlyPassbookData>[march, may, oct]) {
          final bytes = await pdfService.buildPdf(target);
          expect(bytes.length, greaterThan(500));
          expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
        }
      },
    );

    test('renders multi-page PDF and handles year-rollover + invalid months', () async {
      final snapshot = CustomerLedgerSnapshot(
        customer: const CustomerRow(id: 9, name: 'Joshi Family', isPinned: false),
        balancePaise: 12000,
        entries: <KhataLedgerEntryDetail>[
          for (var i = 1; i <= 25; i++)
            KhataLedgerEntryDetail(
              billNo: 'BB-$i',
              billItems: const <LedgerItemDetail>[
                LedgerItemDetail(
                  nameSnapshot: 'Milk Bottle',
                  qty: 1,
                  unit: ProductUnit.piece,
                  lineTotalPaise: 480,
                ),
              ],
              entry: KhataEntryRow(
                id: i,
                branchId: 1,
                customerId: 9,
                billId: i,
                amountPaise: 480,
                createdAt:
                    '2026-12-${i.toString().padLeft(2, '0')}T08:00:00Z',
                note: 'Credit on Bill BB-$i',
              ),
            ),
        ],
      );

      final crossYearSeries = MonthlyKhataPassbookBuilder.buildTwelveMonthSeries(
        ledger: snapshot,
        shopName: 'Kiran Store',
        startYear: 2026,
        startMonth: 7,
      );
      expect(crossYearSeries.first.monthLabel, 'July 2026');
      expect(crossYearSeries.last.monthLabel, 'June 2027');

      final dec = MonthlyKhataPassbookBuilder.buildForMonth(
        ledger: snapshot,
        shopName: 'Kiran Store',
        year: 2026,
        month: 12,
        outstandingContainerQty: 4,
        outstandingContainerLiabilityPaise: 4000,
      );
      expect(dec.isBalanced, isTrue);
      expect(dec.closingBalancePaise, 12000);

      final pdfService = MonthlyKhataStatementPdfService(
        fontThemeLoader: () async => pw.ThemeData.base(),
      );
      final bytes = await pdfService.buildPdf(dec);
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');

      expect(
        () => MonthlyKhataPassbookBuilder.buildForMonth(
          ledger: snapshot,
          shopName: 'Kiran Store',
          year: 2026,
          month: 13,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
