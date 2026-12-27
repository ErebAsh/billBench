// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/accounting/fy_rollover_service.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic PRNG workload container producing mixed BillBench retail inputs.
class _SimulatedAccountingStream {
  final List<LedgerSaleInput> sales = <LedgerSaleInput>[];
  final List<LedgerKhataRepaymentInput> repays = <LedgerKhataRepaymentInput>[];
  final List<LedgerSalesReturnInput> returns = <LedgerSalesReturnInput>[];
  final List<LedgerExpenseInput> expenses = <LedgerExpenseInput>[];
  final List<LedgerVendorEntryInput> vendorEntries =
      <LedgerVendorEntryInput>[];
  final List<LedgerContraTransferInput> contraTransfers =
      <LedgerContraTransferInput>[];

  int totalGenerated = 0;
  int expectedReceivablesPaise = 0;
  int expectedPayablesPaise = 0;
  int expectedGrossSalesPaise = 0;
  int expectedReturnsPaise = 0;
  int expectedExpensesPaise = 0;
  int expectedContraVolumePaise = 0;
}

String _isoAtStep(int step) {
  final dayOffset = (step ~/ 4) % 360;
  final date = DateTime(2025, 4, 1).add(Duration(days: dayOffset));
  final hour = (9 + (step % 12)).toString().padLeft(2, '0');
  final minute = ((step * 7) % 60).toString().padLeft(2, '0');
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-${d}T$hour:$minute:00';
}

/// Generates [count] deterministic mixed retail transactions in whole paise.
void _appendSimulatedTransactions({
  required _SimulatedAccountingStream stream,
  required Random rng,
  required int count,
  int startStep = 1,
}) {
  const customerNames = <String>[
    'Ramesh Verma',
    'Sita Devi',
    'Mohan Kirana',
    'Kavita Sharma',
    'Anil Sweets',
  ];
  const supplierNames = <String>[
    'Metro Wholesale',
    'Anand Dairy',
    'Shakti Mills',
    'Gupta Agro',
  ];
  const expenseCategories = ExpenseCategory.values;

  for (var i = 0; i < count; i++) {
    final step = startStep + i;
    final ts = _isoAtStep(step);
    final opRoll = rng.nextInt(100);

    if (opRoll < 38 || stream.sales.isEmpty) {
      // Finalized Bill using exact LineCalculator integer-paise math & split tender.
      final useWeight = rng.nextBool();
      final unitPrice = (12 + rng.nextInt(250)) * 100; // ₹12..₹261 in paise
      final qty = useWeight
          ? (125 + rng.nextInt(2875)) // 125g .. 2999g
          : (1 + rng.nextInt(8));
      final subtotal = lineTotalPaise(
        unitPrice,
        qty,
        useWeight ? ProductUnit.kg : ProductUnit.piece,
      );
      final maxDiscount = subtotal ~/ 5;
      final discount = maxDiscount > 0 ? rng.nextInt(maxDiscount + 1) : 0;
      final misc = rng.nextBool() ? rng.nextInt(25) * 100 : 0;
      final preRound = subtotal - discount + misc;
      final roundOff = preRound >= 100 ? (rng.nextInt(199) - 99) : 0;
      final total = preRound + roundOff;

      // Choose tender profile: 0=Cash, 1=UPI, 2=Khata, 3=Split(Cash+UPI+Khata)
      final mode = rng.nextInt(4);
      var cash = 0;
      var upi = 0;
      var khata = 0;
      String? custName;
      if (mode == 0) {
        cash = total;
      } else if (mode == 1) {
        upi = total;
      } else if (mode == 2) {
        khata = total;
        custName = customerNames[rng.nextInt(customerNames.length)];
      } else {
        cash = rng.nextInt(total + 1);
        final rem = total - cash;
        upi = rng.nextInt(rem + 1);
        khata = rem - upi;
        if (khata > 0) {
          custName = customerNames[rng.nextInt(customerNames.length)];
        }
      }

      stream.sales.add(
        LedgerSaleInput(
          billId: step,
          billNo: 'BB-${1000 + step}',
          createdAtIso: ts,
          totalPaise: total,
          cashPaise: cash,
          upiPaise: upi,
          khataPaise: khata,
          customerName: custName,
        ),
      );
      stream.expectedReceivablesPaise += khata;
      stream.expectedGrossSalesPaise += total;
    } else if (opRoll < 52) {
      // Customer Khata Repayment (Cash or UPI).
      final baseDue = stream.expectedReceivablesPaise;
      final amount = baseDue > 5000
          ? (500 + rng.nextInt((baseDue ~/ 2).clamp(500, 40000)))
          : (1000 + rng.nextInt(15000));
      final method = rng.nextBool() ? 'cash' : 'upi';
      stream.repays.add(
        LedgerKhataRepaymentInput(
          paymentId: step,
          paidAtIso: ts,
          method: method,
          amountPaise: amount,
          customerName: customerNames[rng.nextInt(customerNames.length)],
        ),
      );
      stream.expectedReceivablesPaise -= amount;
    } else if (opRoll < 62) {
      // Sales Return (partial or full credit note).
      final refund = 500 + rng.nextInt(25000);
      final cashPart = rng.nextInt(refund + 1);
      final rem = refund - cashPart;
      final upiPart = rng.nextInt(rem + 1);
      final khataPart = rem - upiPart;
      final method = khataPart == refund
          ? ReturnRefundMethod.khata
          : (cashPart >= upiPart
              ? ReturnRefundMethod.cash
              : ReturnRefundMethod.upi);

      stream.returns.add(
        LedgerSalesReturnInput(
          returnId: step,
          creditNoteNo: 'CN-${1000 + step}',
          createdAtIso: ts,
          totalRefundPaise: refund,
          cashRefundPaise: cashPart,
          upiRefundPaise: upiPart,
          khataCreditPaise: khataPart,
          refundMethod: method,
        ),
      );
      stream.expectedReceivablesPaise -= khataPart;
      stream.expectedReturnsPaise += refund;
    } else if (opRoll < 74) {
      // Shop Operating Expense.
      final category =
          expenseCategories[rng.nextInt(expenseCategories.length)];
      final mode = rng.nextBool()
          ? ExpensePaymentMode.cashDrawer
          : ExpensePaymentMode.bankUpi;
      final amount = 2500 + rng.nextInt(120000);
      stream.expenses.add(
        LedgerExpenseInput(
          expenseId: step,
          expenseNo: 'EX-${1000 + step}',
          entryTimestamp: ts,
          category: category,
          paymentMode: mode,
          amountPaise: amount,
          paidTo: 'Vendor #$step',
        ),
      );
      stream.expectedExpensesPaise += amount;
    } else if (opRoll < 90) {
      // Vendor Ledger Event (Credit, Payment, ReturnCredit, or +/- Adjustment).
      final kind = rng.nextInt(5);
      final supp = supplierNames[rng.nextInt(supplierNames.length)];
      final rawAmount = 5000 + rng.nextInt(250000);
      if (kind == 0 || kind == 1) {
        stream.vendorEntries.add(
          LedgerVendorEntryInput(
            entryId: step,
            voucherNo: 'VC-${1000 + step}',
            supplierName: supp,
            entryType: VendorLedgerEntryType.purchaseCredit,
            signedAmountPaise: rawAmount,
            entryDateIso: ts,
            invoiceRef: 'INV-$step',
          ),
        );
        stream.expectedPayablesPaise += rawAmount;
      } else if (kind == 2) {
        final payMode = rng.nextBool()
            ? VendorPaymentMethod.cash
            : VendorPaymentMethod.upi;
        stream.vendorEntries.add(
          LedgerVendorEntryInput(
            entryId: step,
            voucherNo: 'VP-${1000 + step}',
            supplierName: supp,
            entryType: VendorLedgerEntryType.payment,
            signedAmountPaise: -rawAmount,
            entryDateIso: ts,
            paymentMethod: payMode,
          ),
        );
        stream.expectedPayablesPaise -= rawAmount;
      } else if (kind == 3) {
        stream.vendorEntries.add(
          LedgerVendorEntryInput(
            entryId: step,
            voucherNo: 'VR-${1000 + step}',
            supplierName: supp,
            entryType: VendorLedgerEntryType.returnCredit,
            signedAmountPaise: -rawAmount,
            entryDateIso: ts,
            invoiceRef: 'RET-$step',
          ),
        );
        stream.expectedPayablesPaise -= rawAmount;
      } else {
        final signed = rng.nextBool() ? rawAmount : -rawAmount;
        stream.vendorEntries.add(
          LedgerVendorEntryInput(
            entryId: step,
            voucherNo: 'VA-${1000 + step}',
            supplierName: supp,
            entryType: VendorLedgerEntryType.adjustment,
            signedAmountPaise: signed,
            entryDateIso: ts,
          ),
        );
        stream.expectedPayablesPaise += signed;
      }
    } else {
      // Cash <-> Bank Contra Transfer.
      final toBank = rng.nextBool();
      final amount = 10000 + rng.nextInt(150000);
      stream.contraTransfers.add(
        LedgerContraTransferInput(
          voucherNo: 'CT-${1000 + step}',
          entryTimestamp: ts,
          fromAccount:
              toBank ? LedgerAccount.cashInHand : LedgerAccount.bankUpi,
          toAccount: toBank ? LedgerAccount.bankUpi : LedgerAccount.cashInHand,
          amountPaise: amount,
          note: toBank ? 'Cash bank deposit' : 'ATM / Petty withdrawal',
        ),
      );
      stream.expectedContraVolumePaise += amount;
    }

    stream.totalGenerated += 1;
  }
}

LedgerBookSummary _buildFromStream(_SimulatedAccountingStream stream) {
  return LedgerEngine.buildBook(
    sales: stream.sales,
    khataRepayments: stream.repays,
    salesReturns: stream.returns,
    expenses: stream.expenses,
    vendorEntries: stream.vendorEntries,
    contraTransfers: stream.contraTransfers,
  );
}

void main() {
  group(
    'Phase 135: 1,250+ mixed-transaction Trial Balance & equation invariants',
    () {
      test(
        'maintains exact 0-paise variance across 1,250 sequential mixed transactions at every checkpoint',
        () {
          final rng = Random(20261227);
          final stream = _SimulatedAccountingStream();

          const totalTx = 1250;
          const checkpointSize = 50;
          var verifiedCheckpoints = 0;

          for (var offset = 0; offset < totalTx; offset += checkpointSize) {
            _appendSimulatedTransactions(
              stream: stream,
              rng: rng,
              count: checkpointSize,
              startStep: offset + 1,
            );

            final book = _buildFromStream(stream);
            final report = AccountingInvariantVerifier.verifyLedgerBook(book);

            expect(
              report.violations,
              isEmpty,
              reason:
                  'Checkpoint ${offset + checkpointSize} invariant violation: ${report.violations}',
            );
            expect(report.isValid, isTrue);
            expect(report.trialBalanceVariancePaise, 0);
            expect(report.accountingEquationVariancePaise, 0);
            expect(book.isBalanced, isTrue);
            expect(book.totalDebitsPaise, equals(book.totalCreditsPaise));
            expect(book.receivablesBalancePaise, stream.expectedReceivablesPaise);
            expect(book.payablesBalancePaise, stream.expectedPayablesPaise);
            expect(
              book.balanceFor(LedgerAccount.salesRevenue),
              stream.expectedGrossSalesPaise,
            );
            expect(
              book.balanceFor(LedgerAccount.salesReturns),
              stream.expectedReturnsPaise,
            );
            expect(
              book.balanceFor(LedgerAccount.operatingExpenses),
              stream.expectedExpensesPaise,
            );

            verifiedCheckpoints += 1;
          }

          expect(verifiedCheckpoints, totalTx ~/ checkpointSize);
          expect(stream.totalGenerated, totalTx);

          final finalBook = _buildFromStream(stream);
          final finalReport =
              AccountingInvariantVerifier.verifyLedgerBook(finalBook);

          expect(finalReport.checkedJournalCount, greaterThanOrEqualTo(1200));
          expect(finalReport.checkedLineCount, greaterThanOrEqualTo(2400));
          expect(finalReport.trialBalanceVariancePaise, 0);
          expect(finalReport.accountingEquationVariancePaise, 0);

          // Verify gross-sales vs return vs expense profit equation consistency:
          // Net Accounting Equity = NetIncome(Rev - Ret - Purch - Exp + PurchRet)
          //                      == Cash + Bank + Receivables - Payables.
          final netIncomePaise =
              finalBook.balanceFor(LedgerAccount.salesRevenue) -
                  finalBook.balanceFor(LedgerAccount.salesReturns) -
                  finalBook.balanceFor(LedgerAccount.purchases) -
                  finalBook.balanceFor(LedgerAccount.operatingExpenses) +
                  finalBook.balanceFor(LedgerAccount.purchaseReturns);
          final netAssetsPaise = finalBook.cashBalancePaise +
              finalBook.bankUpiBalancePaise +
              finalBook.receivablesBalancePaise -
              finalBook.payablesBalancePaise;
          expect(netIncomePaise, equals(netAssetsPaise));
        },
      );

      test(
        'preserves Cash + Bank liquid invariant across 250 contra transfers & rejects invalid transfers',
        () {
          final rng = Random(991177);
          final stream = _SimulatedAccountingStream();
          _appendSimulatedTransactions(
            stream: stream,
            rng: rng,
            count: 250,
            startStep: 1,
          );

          final beforeContra = _buildFromStream(stream);
          final liquidBefore =
              beforeContra.cashBalancePaise + beforeContra.bankUpiBalancePaise;

          // Inject 250 pure Cash <-> Bank contra transfers.
          final xfers = List<LedgerContraTransferInput>.of(
            stream.contraTransfers,
          );
          for (var i = 0; i < 250; i++) {
            final toBank = rng.nextBool();
            xfers.add(
              LedgerContraTransferInput(
                voucherNo: 'XC-${5000 + i}',
                entryTimestamp: _isoAtStep(250 + i),
                fromAccount:
                    toBank ? LedgerAccount.cashInHand : LedgerAccount.bankUpi,
                toAccount:
                    toBank ? LedgerAccount.bankUpi : LedgerAccount.cashInHand,
                amountPaise: 100 + rng.nextInt(50000),
              ),
            );
          }

          final afterContra = LedgerEngine.buildBook(
            sales: stream.sales,
            khataRepayments: stream.repays,
            salesReturns: stream.returns,
            expenses: stream.expenses,
            vendorEntries: stream.vendorEntries,
            contraTransfers: xfers,
          );

          final report =
              AccountingInvariantVerifier.verifyLedgerBook(afterContra);
          expect(report.isValid, isTrue);
          expect(
            afterContra.cashBalancePaise + afterContra.bankUpiBalancePaise,
            liquidBefore,
          );
          expect(
            afterContra.receivablesBalancePaise,
            beforeContra.receivablesBalancePaise,
          );
          expect(
            afterContra.payablesBalancePaise,
            beforeContra.payablesBalancePaise,
          );

          // Same-account or non-positive contra transfers must fail cleanly.
          expect(
            () => LedgerEngine.buildBook(
              contraTransfers: const <LedgerContraTransferInput>[
                LedgerContraTransferInput(
                  voucherNo: 'BAD-CT-1',
                  entryTimestamp: '2026-04-01T10:00:00',
                  fromAccount: LedgerAccount.cashInHand,
                  toAccount: LedgerAccount.cashInHand,
                  amountPaise: 5000,
                ),
              ],
            ),
            throwsA(isA<ValidationFailure>()),
          );
          expect(
            () => LedgerEngine.buildBook(
              contraTransfers: const <LedgerContraTransferInput>[
                LedgerContraTransferInput(
                  voucherNo: 'BAD-CT-2',
                  entryTimestamp: '2026-04-01T10:00:00',
                  fromAccount: LedgerAccount.cashInHand,
                  toAccount: LedgerAccount.bankUpi,
                  amountPaise: 0,
                ),
              ],
            ),
            throwsA(isA<ValidationFailure>()),
          );
        },
      );

      test(
        'maintains multi-period opening-balance continuity across 600 transactions in two sequential cycles',
        () {
          final rng = Random(445566);

          // Period 1 (300 tx)
          final p1Stream = _SimulatedAccountingStream();
          _appendSimulatedTransactions(
            stream: p1Stream,
            rng: rng,
            count: 300,
            startStep: 1,
          );
          final p1Book = _buildFromStream(p1Stream);
          expect(
            AccountingInvariantVerifier.verifyLedgerBook(p1Book).isValid,
            isTrue,
          );

          // Build balanced opening JournalEntries for Period 2 carrying Period 1
          // ending balances for all 4 balance-sheet control accounts, offset against
          // retained capital suspense (`purchaseReturns` / `salesRevenue` proxy).
          // To conserve exact double-entry across Period 2 without altering control accounts,
          // carry forward every TrialBalanceRow's exact total debits & credits via paired
          // balanced opening journals per net balance-sheet item.
          final netEquity = p1Book.cashBalancePaise +
              p1Book.bankUpiBalancePaise +
              p1Book.receivablesBalancePaise -
              p1Book.payablesBalancePaise;

          final openingLines = <JournalLine>[
            if (p1Book.cashBalancePaise > 0)
              JournalLine(
                account: LedgerAccount.cashInHand,
                debitPaise: p1Book.cashBalancePaise,
              )
            else if (p1Book.cashBalancePaise < 0)
              JournalLine(
                account: LedgerAccount.cashInHand,
                creditPaise: -p1Book.cashBalancePaise,
              ),
            if (p1Book.bankUpiBalancePaise > 0)
              JournalLine(
                account: LedgerAccount.bankUpi,
                debitPaise: p1Book.bankUpiBalancePaise,
              )
            else if (p1Book.bankUpiBalancePaise < 0)
              JournalLine(
                account: LedgerAccount.bankUpi,
                creditPaise: -p1Book.bankUpiBalancePaise,
              ),
            if (p1Book.receivablesBalancePaise > 0)
              JournalLine(
                account: LedgerAccount.accountsReceivable,
                debitPaise: p1Book.receivablesBalancePaise,
              )
            else if (p1Book.receivablesBalancePaise < 0)
              JournalLine(
                account: LedgerAccount.accountsReceivable,
                creditPaise: -p1Book.receivablesBalancePaise,
              ),
            if (p1Book.payablesBalancePaise > 0)
              JournalLine(
                account: LedgerAccount.accountsPayable,
                creditPaise: p1Book.payablesBalancePaise,
              )
            else if (p1Book.payablesBalancePaise < 0)
              JournalLine(
                account: LedgerAccount.accountsPayable,
                debitPaise: -p1Book.payablesBalancePaise,
              ),
            if (netEquity > 0)
              JournalLine(
                account: LedgerAccount.salesRevenue,
                creditPaise: netEquity,
              )
            else if (netEquity < 0)
              JournalLine(
                account: LedgerAccount.operatingExpenses,
                debitPaise: -netEquity,
              ),
          ];

          final p2Opening = openingLines.length >= 2
              ? <JournalEntry>[
                  JournalEntry(
                    voucherNo: 'OPEN-FY2',
                    entryTimestamp: '2026-04-01T00:00:00',
                    sourceType: JournalSourceType.openingBalance,
                    description: 'Opening Balance Carry-Forward',
                    lines: openingLines,
                  ),
                ]
              : const <JournalEntry>[];

          // Period 2 (next 300 tx using separate stream)
          final p2OnlyStream = _SimulatedAccountingStream();
          _appendSimulatedTransactions(
            stream: p2OnlyStream,
            rng: rng,
            count: 300,
            startStep: 301,
          );
          final p2BookWithOpening = LedgerEngine.buildBook(
            openingEntries: p2Opening,
            sales: p2OnlyStream.sales,
            khataRepayments: p2OnlyStream.repays,
            salesReturns: p2OnlyStream.returns,
            expenses: p2OnlyStream.expenses,
            vendorEntries: p2OnlyStream.vendorEntries,
            contraTransfers: p2OnlyStream.contraTransfers,
          );

          // Combined single-span stream (all 600 tx):
          final combinedStream = _SimulatedAccountingStream()
            ..sales.addAll(p1Stream.sales)
            ..sales.addAll(p2OnlyStream.sales)
            ..repays.addAll(p1Stream.repays)
            ..repays.addAll(p2OnlyStream.repays)
            ..returns.addAll(p1Stream.returns)
            ..returns.addAll(p2OnlyStream.returns)
            ..expenses.addAll(p1Stream.expenses)
            ..expenses.addAll(p2OnlyStream.expenses)
            ..vendorEntries.addAll(p1Stream.vendorEntries)
            ..vendorEntries.addAll(p2OnlyStream.vendorEntries)
            ..contraTransfers.addAll(p1Stream.contraTransfers)
            ..contraTransfers.addAll(p2OnlyStream.contraTransfers);
          final combinedBook = _buildFromStream(combinedStream);

          expect(
            AccountingInvariantVerifier.verifyLedgerBook(p2BookWithOpening)
                .isValid,
            isTrue,
          );
          expect(
            AccountingInvariantVerifier.verifyLedgerBook(combinedBook).isValid,
            isTrue,
          );
          expect(
            p2BookWithOpening.cashBalancePaise,
            combinedBook.cashBalancePaise,
          );
          expect(
            p2BookWithOpening.bankUpiBalancePaise,
            combinedBook.bankUpiBalancePaise,
          );
          expect(
            p2BookWithOpening.receivablesBalancePaise,
            combinedBook.receivablesBalancePaise,
          );
          expect(
            p2BookWithOpening.payablesBalancePaise,
            combinedBook.payablesBalancePaise,
          );
        },
      );
    },
  );

  group(
    'Phase 135: Adversarial integer-paise boundaries, rejection & tamper detection',
    () {
      test(
        'conserves value at 1-paisa minimum, ₹99,99,999.99 ceiling, kg rounding & round-off limits',
        () {
          // Exact T1, T2, and budget conservation checks.
          final sugar750 = lineTotalPaise(4400, 750, ProductUnit.kg);
          expect(sugar750, 3300);
          final dal333 = lineTotalPaise(6000, 333, ProductUnit.kg);
          expect(dal333, 1998);
          final budgetQty = qtyFromBudgetPaise(2000, 4400);
          expect(budgetQty, 455);

          const hugeTotal = 999999999; // ₹99,99,999.99
          const tinyTotal = 1; // ₹0.01

          final book = LedgerEngine.buildBook(
            sales: <LedgerSaleInput>[
              const LedgerSaleInput(
                billId: 1,
                billNo: 'BB-1001',
                createdAtIso: '2026-04-02T09:00:00',
                totalPaise: tinyTotal,
                cashPaise: 1,
                upiPaise: 0,
                khataPaise: 0,
              ),
              LedgerSaleInput(
                billId: 2,
                billNo: 'BB-1002',
                createdAtIso: '2026-04-02T09:05:00',
                totalPaise: sugar750 + dal333 + 2000,
                cashPaise: 2000,
                upiPaise: sugar750,
                khataPaise: dal333,
                customerName: 'Boundary Customer',
              ),
              const LedgerSaleInput(
                billId: 3,
                billNo: 'BB-1003',
                createdAtIso: '2026-04-02T09:10:00',
                totalPaise: hugeTotal,
                cashPaise: 333333333,
                upiPaise: 333333333,
                khataPaise: 333333333,
                customerName: 'Bulk Buyer',
              ),
            ],
            vendorEntries: const <LedgerVendorEntryInput>[
              LedgerVendorEntryInput(
                entryId: 1,
                voucherNo: 'VC-1001',
                supplierName: 'Mega Distributor',
                entryType: VendorLedgerEntryType.purchaseCredit,
                signedAmountPaise: hugeTotal,
                entryDateIso: '2026-04-02T10:00:00',
              ),
              LedgerVendorEntryInput(
                entryId: 2,
                voucherNo: 'VA-1002',
                supplierName: 'Mega Distributor',
                entryType: VendorLedgerEntryType.adjustment,
                signedAmountPaise: -1,
                entryDateIso: '2026-04-02T10:05:00',
              ),
            ],
          );

          final report = AccountingInvariantVerifier.verifyLedgerBook(book);
          expect(report.isValid, isTrue);
          expect(report.trialBalanceVariancePaise, 0);
          expect(report.accountingEquationVariancePaise, 0);
          expect(book.payablesBalancePaise, hugeTotal - 1);
          expect(book.receivablesBalancePaise, dal333 + 333333333);
        },
      );

      test(
        'rejects 1-paisa tender/refund mismatches & flags corrupted LedgerBookSummary',
        () {
          expect(
            () => LedgerEngine.buildBook(
              sales: const <LedgerSaleInput>[
                LedgerSaleInput(
                  billId: 1,
                  billNo: 'BB-9999',
                  createdAtIso: '2026-04-02T11:00:00',
                  totalPaise: 10000,
                  cashPaise: 5000,
                  upiPaise: 5000,
                  khataPaise: 1,
                ),
              ],
            ),
            throwsA(isA<ValidationFailure>()),
          );

          expect(
            () => LedgerEngine.buildBook(
              salesReturns: const <LedgerSalesReturnInput>[
                LedgerSalesReturnInput(
                  returnId: 1,
                  creditNoteNo: 'CN-9999',
                  createdAtIso: '2026-04-02T11:05:00',
                  totalRefundPaise: 5000,
                  cashRefundPaise: 4999,
                  upiRefundPaise: 0,
                  khataCreditPaise: 0,
                  refundMethod: ReturnRefundMethod.cash,
                ),
              ],
            ),
            throwsA(isA<ValidationFailure>()),
          );

          // Construct an artificially corrupted LedgerBookSummary (Dr != Cr)
          // and prove AccountingInvariantVerifier detects all discrepancies.
          final validBook = LedgerEngine.buildBook(
            sales: const <LedgerSaleInput>[
              LedgerSaleInput(
                billId: 1,
                billNo: 'BB-1001',
                createdAtIso: '2026-04-02T12:00:00',
                totalPaise: 5000,
                cashPaise: 5000,
                upiPaise: 0,
                khataPaise: 0,
              ),
            ],
          );

          final corruptedBook = LedgerBookSummary(
            entries: validBook.entries,
            trialBalance: validBook.trialBalance,
            totalDebitsPaise: validBook.totalDebitsPaise + 1,
            totalCreditsPaise: validBook.totalCreditsPaise,
            cashBalancePaise: validBook.cashBalancePaise + 1,
            bankUpiBalancePaise: validBook.bankUpiBalancePaise,
            receivablesBalancePaise: validBook.receivablesBalancePaise,
            payablesBalancePaise: validBook.payablesBalancePaise,
          );

          final corruptReport =
              AccountingInvariantVerifier.verifyLedgerBook(corruptedBook);
          expect(corruptReport.isValid, isFalse);
          expect(corruptReport.trialBalanceVariancePaise, 1);
          expect(
            corruptReport.violations.map((v) => v.code),
            containsAll(<String>[
              'trial_balance_variance',
              'summary_total_mismatch',
              'control_balance_mismatch',
            ]),
          );
        },
      );
    },
  );

  group(
    'Phase 135: End-to-end SQLite + Drift Repository Trial Balance & Parity',
    () {
      late AppDatabase db;
      late FixedClock clock;
      late ShopRepository shopRepo;
      late ProductRepository productRepo;
      late CustomerRepository customerRepo;
      late PurchaseRepository purchaseRepo;
      late BillRepository billRepo;
      late KhataRepository khataRepo;
      late ReturnsRepository returnsRepo;
      late ExpenseRepository expenseRepo;
      late VendorLedgerRepository vendorRepo;
      late ReportsRepository reportsRepo;
      late FyRolloverService fyService;

      setUp(() async {
        db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        clock = FixedClock(DateTime(2026, 2, 10, 10, 0));
        shopRepo = ShopRepository(
          db: db,
          pinHasher: PinHasher(iterations: 100),
        );
        await shopRepo.saveInitialSetup(
          name: 'Gupta Super Mart',
          language: 'en',
          pin: '1234',
          upiId: 'gupta@upi',
        );
        productRepo = ProductRepository(db: db, clock: clock);
        customerRepo = CustomerRepository(db: db);
        purchaseRepo = PurchaseRepository(db: db, clock: clock);
        billRepo = BillRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
        );
        khataRepo = KhataRepository(db: db, clock: clock);
        returnsRepo = ReturnsRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
          billRepository: billRepo,
        );
        expenseRepo = ExpenseRepository(db: db, clock: clock);
        vendorRepo = VendorLedgerRepository(db: db, clock: clock);
        reportsRepo = ReportsRepository(db: db, clock: clock);
        fyService = FyRolloverService(db: db, clock: clock);
      });

      tearDown(() async {
        await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      });

      test(
        'verifies 0-paise trial balance & subsidiary parity across bills, cancellations, returns, expenses, vendor ledger, P&L & FY close',
        () async {
          final rice = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Basmati Rice 1kg',
              unit: ProductUnit.piece,
              pricePaise: 12000,
              costPaise: 9500,
              stockQty: 500,
            ),
          );
          final oil = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Mustard Oil 1L',
              unit: ProductUnit.piece,
              pricePaise: 18000,
              costPaise: 15000,
              stockQty: 500,
            ),
          );
          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Loose Sugar',
              unit: ProductUnit.kg,
              pricePaise: 4400,
              costPaise: 3800,
              stockQty: 500000, // 500 kg in grams
            ),
          );

          final custA = await customerRepo.createCustomer(
            name: 'Ramesh Verma',
            phone: '9876500001',
          );
          final custB = await customerRepo.createCustomer(
            name: 'Sita Devi',
            phone: '9876500002',
          );

          final suppA = await purchaseRepo.upsertSupplier(
            const SupplierUpsertInput(
              name: 'Metro Wholesale',
              phone: '9800011111',
            ),
          );
          final suppB = await purchaseRepo.upsertSupplier(
            const SupplierUpsertInput(
              name: 'Anand Dairy',
              phone: '9800022222',
            ),
          );

          final rng = Random(20260210);
          final createdBills = <SavedBillSummary>[];

          // Run 40 mixed real SQLite bills across Feb–Mar 2026 (within FY 2025-26).
          for (var i = 0; i < 40; i++) {
            clock.current =
                DateTime(2026, 2, 10 + (i ~/ 2), 9 + (i % 8), (i * 5) % 60);
            final riceQty = 1 + rng.nextInt(4);
            final oilQty = rng.nextBool() ? 1 + rng.nextInt(2) : 0;
            final sugarGrams = 250 + rng.nextInt(1500);

            final lines = <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.piece,
                unitPricePaise: rice.pricePaise,
                qty: riceQty,
              ),
              if (oilQty > 0)
                CartLine(
                  productId: oil.id,
                  nameSnapshot: oil.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: oil.pricePaise,
                  qty: oilQty,
                ),
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.kg,
                unitPricePaise: sugar.pricePaise,
                qty: sugarGrams,
              ),
            ];

            final discount = i.isEven ? 500 : 0;
            final misc = (i % 5 == 0) ? 1000 : 0;
            final totals = computeBillTotals(
              lines,
              discount,
              miscChargesPaise: misc,
            );

            final customer = i.isEven ? custA : custB;
            final cash = totals.totalPaise ~/ 3;
            final upi = totals.totalPaise ~/ 3;
            final khata = totals.totalPaise - cash - upi;

            final saved = await billRepo.saveBill(
              CheckoutDraft(
                lines: lines,
                discountPaise: discount,
                miscChargesPaise: misc,
                cashPaise: cash,
                upiPaise: upi,
                khataPaise: khata,
                customerId: khata > 0 ? customer.id : null,
              ),
            );
            createdBills.add(saved);
          }

          // Cancel 2 finalized bills via PIN to exercise reversal integrity.
          clock.current = DateTime(2026, 3, 5, 14, 0);
          await billRepo.cancelBill(
            billId: createdBills[3].bill.id,
            pin: '1234',
          );
          await billRepo.cancelBill(
            billId: createdBills[7].bill.id,
            pin: '1234',
          );

          // Process 4 partial sales returns on surviving bills.
          for (final idx in <int>[0, 1, 5, 10]) {
            clock.current = DateTime(2026, 3, 8 + idx ~/ 2, 16, 0);
            final target = createdBills[idx];
            final firstItem = target.items.first;
            final qtyToReturn = 1;
            final refundAmount = firstItem.unitPricePaise;
            await returnsRepo.processReturn(
              SalesReturnDraft(
                originalBillId: target.bill.id,
                items: <ReturnLineRequest>[
                  ReturnLineRequest(
                    billItemId: firstItem.id,
                    qtyReturned: qtyToReturn,
                  ),
                ],
                cashRefundPaise: refundAmount,
                upiRefundPaise: 0,
                khataCreditPaise: 0,
                reason: 'Damaged pack exchange',
              ),
              pin: '1234',
            );
          }

          // Post 10 Khata repayments (alternating Cash & UPI).
          for (var i = 0; i < 10; i++) {
            clock.current = DateTime(2026, 3, 12 + i, 18, 0);
            await khataRepo.recordRepayment(
              customerId: i.isEven ? custA.id : custB.id,
              amountPaise: 5000 + (i * 500),
              method: i.isEven ? 'cash' : 'upi',
              note: 'Repayment #$i',
            );
          }

          // Post 12 Shop Expenses (cash drawer + bank/UPI).
          for (var i = 0; i < 12; i++) {
            final bizDate =
                '2026-03-${(10 + i).toString().padLeft(2, '0')}';
            clock.current = DateTime(2026, 3, 10 + i, 19, 0);
            await expenseRepo.recordExpense(
              RecordExpenseInput(
                businessDate: bizDate,
                category: ExpenseCategory
                    .values[i % ExpenseCategory.values.length],
                paymentMode: i.isEven
                    ? ExpensePaymentMode.cashDrawer
                    : ExpensePaymentMode.bankUpi,
                amountPaise: 2500 + i * 300,
                paidTo: 'Store Expense #$i',
              ),
            );
          }

          // Post 18 Vendor Ledger entries (credits, payments, returns).
          for (var i = 0; i < 6; i++) {
            final supplier = i.isEven ? suppA : suppB;
            final dCredit = '2026-02-${(12 + i).toString().padLeft(2, '0')}';
            final dPay = '2026-03-${(15 + i).toString().padLeft(2, '0')}';
            await vendorRepo.recordCreditPurchase(
              RecordCreditPurchaseInput(
                supplierId: supplier.id,
                amountPaise: 80000 + i * 5000,
                entryDate: dCredit,
                invoiceRef: 'MW-$i',
              ),
            );
            await vendorRepo.recordSupplierPayment(
              RecordSupplierPaymentInput(
                supplierId: supplier.id,
                amountPaise: 30000 + i * 2000,
                paymentMethod:
                    i.isEven ? VendorPaymentMethod.cash : VendorPaymentMethod.upi,
                entryDate: dPay,
              ),
            );
            await vendorRepo.recordReturnCredit(
              RecordVendorReturnCreditInput(
                supplierId: supplier.id,
                amountPaise: 5000,
                entryDate: dPay,
                referenceNo: 'VRET-$i',
              ),
            );
          }

          // Query SQLite LedgerBookSummary across full FY 2025-26.
          final fy2025 = FiscalYearPeriod.indianFy(2025);
          final range = ReportDateRange(
            startDate: fy2025.startDate,
            endDateInclusive: fy2025.endDateInclusive,
          );
          final book = await reportsRepo.fetchCashBankBook(range);
          final pnl = await reportsRepo.fetchPnlSummary(
            PnlReportQuery(
              range: PnlDateRange(
                startDate: fy2025.startDate,
                endDateInclusive: fy2025.endDateInclusive,
              ),
              granularity: PnlPeriodGranularity.monthly,
            ),
          );

          // Compare directly against raw SQLite sums & FY Rollover snapshot!
          final rawKhataRow = await db
              .customSelect(
                'SELECT COALESCE(SUM(amount_paise), 0) AS due FROM khata_entries;',
              )
              .getSingle();
          final rawVendorRow = await db
              .customSelect(
                'SELECT COALESCE(SUM(signed_amount_paise), 0) AS due FROM vendor_ledger_entries;',
              )
              .getSingle();

          clock.current = DateTime(2026, 4, 1, 9, 0);
          final fyClose = await fyService.closeFiscalYear(fy2025);

          final parityViolations =
              AccountingInvariantVerifier.verifySubsidiaryParity(
            book: book,
            rawKhataSumPaise: rawKhataRow.read<int>('due'),
            rawVendorPayablesSumPaise: rawVendorRow.read<int>('due'),
            fyRolloverCashPaise: fyClose.closing.closingCashPaise,
            fyRolloverBankUpiPaise: fyClose.closing.closingBankUpiPaise,
            fyRolloverKhataPaise: fyClose.closing.closingKhataPaise,
            fyRolloverPayablesPaise: fyClose.closing.closingPayablesPaise,
          );

          expect(
            parityViolations,
            isEmpty,
            reason: 'SQLite parity violations: $parityViolations',
          );
          expect(book.trialBalanceVariancePaise, 0);
          expect(
            book.cashBalancePaise,
            pnl.statement.cashflow.netCashDrawerFlowPaise,
          );
          expect(
            book.bankUpiBalancePaise,
            pnl.statement.cashflow.netBankUpiFlowPaise,
          );
          expect(
            await fyService.verifyArchivedSnapshotHash(fyClose.closing.id),
            isTrue,
          );
        },
      );
    },
  );
}
