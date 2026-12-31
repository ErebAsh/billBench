// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';

/// Canonical Chart of Accounts covering Cash, Bank/UPI, Receivables (Khata),
/// Payables (Vendors), Revenue, Purchases, and Expenses (`Phase 131`).
enum LedgerAccount {
  cashInHand('1010', 'Cash in Hand', AccountNormalSide.debit, isControlBook: true),
  bankUpi('1020', 'Bank / UPI', AccountNormalSide.debit, isControlBook: true),
  accountsReceivable(
    '1100',
    'Receivables (Khata)',
    AccountNormalSide.debit,
    isControlBook: true,
  ),
  accountsPayable(
    '2100',
    'Payables (Vendors)',
    AccountNormalSide.credit,
    isControlBook: true,
  ),
  storeCreditLiability('2200', 'Store Credit & Loyalty', AccountNormalSide.credit),
  containerDepositLiability(
    '2250',
    'Container Deposits (Refundable)',
    AccountNormalSide.credit,
  ),
  salesRevenue('4010', 'Sales Revenue', AccountNormalSide.credit),
  salesReturns('4020', 'Sales Returns', AccountNormalSide.debit),
  purchases('5010', 'Purchases / Stock', AccountNormalSide.debit),
  operatingExpenses('5020', 'Operating Expenses', AccountNormalSide.debit),
  purchaseReturns('5030', 'Purchase Returns', AccountNormalSide.credit);

  const LedgerAccount(
    this.code,
    this.label,
    this.normalSide, {
    this.isControlBook = false,
  });

  final String code;
  final String label;
  final AccountNormalSide normalSide;

  /// True for the four core balance-sheet control accounts surfaced as filterable
  /// books in [CashBankBookScreen].
  final bool isControlBook;
}

/// Normal accounting polarity of a [LedgerAccount].
enum AccountNormalSide {
  debit,
  credit,
}

/// Category of source business transaction producing a balanced [JournalEntry].
enum JournalSourceType {
  saleBill('Sale Bill'),
  khataRepayment('Khata Repayment'),
  salesReturn('Sales Return'),
  shopExpense('Shop Expense'),
  vendorCredit('Vendor Credit Bill'),
  vendorPayment('Vendor Payment'),
  vendorReturn('Vendor Return Credit'),
  contraTransfer('Cash ↔ Bank Transfer'),
  storeCreditAdvance('Store Credit Advance'),
  depositIssue('Container Deposit Issue'),
  depositRefund('Container Deposit Refund'),
  depositForfeit('Container Deposit Forfeit'),
  openingBalance('Opening Balance');

  const JournalSourceType(this.label);

  final String label;
}

/// Account book filter tabs on [CashBankBookScreen] (`Phase 131`).
enum LedgerBookFilter {
  all('All Journals', null),
  cash('Cash Book', LedgerAccount.cashInHand),
  bankUpi('Bank / UPI', LedgerAccount.bankUpi),
  khata('Khata (AR)', LedgerAccount.accountsReceivable),
  payables('Payables (AP)', LedgerAccount.accountsPayable);

  const LedgerBookFilter(this.label, this.account);

  final String label;
  final LedgerAccount? account;
}

/// Single debit or credit posting leg inside an immutable [JournalEntry] (`Phase 131`).
class JournalLine {
  JournalLine({
    required this.account,
    this.debitPaise = 0,
    this.creditPaise = 0,
    this.memo,
  }) {
    if (debitPaise < 0 || creditPaise < 0) {
      throw const ValidationFailure(
        'Journal line debit and credit paise cannot be negative.',
      );
    }
    if (debitPaise == 0 && creditPaise == 0) {
      throw const ValidationFailure(
        'Journal line must carry a positive debit or credit amount.',
      );
    }
    if (debitPaise > 0 && creditPaise > 0) {
      throw const ValidationFailure(
        'Journal line cannot carry both debit and credit simultaneously.',
      );
    }
  }

  final LedgerAccount account;
  final int debitPaise;
  final int creditPaise;
  final String? memo;

  bool get isDebit => debitPaise > 0;
  int get amountPaise => debitPaise > 0 ? debitPaise : creditPaise;
}

/// Balanced double-entry accounting voucher (`SUM(debits) == SUM(credits)`) (`Phase 131`).
class JournalEntry {
  JournalEntry({
    required this.voucherNo,
    required this.entryTimestamp,
    required this.sourceType,
    required this.description,
    required List<JournalLine> lines,
    this.referenceNo,
  }) : lines = List<JournalLine>.unmodifiable(lines) {
    if (this.lines.isEmpty) {
      throw const ValidationFailure(
        'Journal entry must contain at least two balanced lines.',
      );
    }
    final dr = totalDebitsPaise;
    final cr = totalCreditsPaise;
    if (dr <= 0 || dr != cr) {
      throw ValidationFailure(
        'Unbalanced journal $voucherNo: debits ($dr) != credits ($cr).',
      );
    }
  }

  final String voucherNo;
  final String entryTimestamp;
  final JournalSourceType sourceType;
  final String description;
  final String? referenceNo;
  final List<JournalLine> lines;

  int get totalDebitsPaise =>
      lines.fold<int>(0, (int sum, JournalLine l) => sum + l.debitPaise);

  int get totalCreditsPaise =>
      lines.fold<int>(0, (int sum, JournalLine l) => sum + l.creditPaise);

  bool get isBalanced => totalDebitsPaise == totalCreditsPaise;

  bool touchesAccount(LedgerAccount account) =>
      lines.any((JournalLine l) => l.account == account);

  int netImpactFor(LedgerAccount account) {
    var debits = 0;
    var credits = 0;
    for (final line in lines) {
      if (line.account == account) {
        debits += line.debitPaise;
        credits += line.creditPaise;
      }
    }
    return account.normalSide == AccountNormalSide.debit
        ? (debits - credits)
        : (credits - debits);
  }
}

/// Per-account aggregate debit, credit, and signed net balance for Trial Balance.
class TrialBalanceRow {
  const TrialBalanceRow({
    required this.account,
    required this.totalDebitsPaise,
    required this.totalCreditsPaise,
  });

  final LedgerAccount account;
  final int totalDebitsPaise;
  final int totalCreditsPaise;

  int get netNormalBalancePaise =>
      account.normalSide == AccountNormalSide.debit
          ? (totalDebitsPaise - totalCreditsPaise)
          : (totalCreditsPaise - totalDebitsPaise);
}

/// Running balance ledger line displayed when filtering Cash, Bank/UPI,
/// Receivables, or Payables book views.
class AccountLedgerMovement {
  const AccountLedgerMovement({
    required this.entry,
    required this.debitPaise,
    required this.creditPaise,
    required this.runningBalancePaise,
  });

  final JournalEntry entry;
  final int debitPaise;
  final int creditPaise;
  final int runningBalancePaise;
}

/// Pure input DTOs fed into [LedgerEngine.buildBook] (`Phase 131`).
class LedgerSaleInput {
  const LedgerSaleInput({
    required this.billId,
    required this.billNo,
    required this.createdAtIso,
    required this.totalPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    this.loyaltyPaise = 0,
    this.storeCreditPaise = 0,
    this.depositPaise = 0,
    this.customerName,
  });

  final int billId;
  final String billNo;
  final String createdAtIso;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final int loyaltyPaise;
  final int storeCreditPaise;

  /// Refundable container deposit portion embedded inside [totalPaise] (`Phase 169`).
  final int depositPaise;
  final String? customerName;
}

class LedgerKhataRepaymentInput {
  const LedgerKhataRepaymentInput({
    required this.paymentId,
    required this.paidAtIso,
    required this.method,
    required this.amountPaise,
    this.customerName,
  });

  final int paymentId;
  final String paidAtIso;
  final String method;
  final int amountPaise;
  final String? customerName;
}

class LedgerSalesReturnInput {
  const LedgerSalesReturnInput({
    required this.returnId,
    required this.creditNoteNo,
    required this.createdAtIso,
    required this.totalRefundPaise,
    required this.cashRefundPaise,
    required this.upiRefundPaise,
    required this.khataCreditPaise,
    required this.refundMethod,
  });

  final int returnId;
  final String creditNoteNo;
  final String createdAtIso;
  final int totalRefundPaise;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataCreditPaise;
  final ReturnRefundMethod refundMethod;
}

class LedgerExpenseInput {
  const LedgerExpenseInput({
    required this.expenseId,
    required this.expenseNo,
    required this.entryTimestamp,
    required this.category,
    required this.paymentMode,
    required this.amountPaise,
    this.paidTo,
  });

  final int expenseId;
  final String expenseNo;
  final String entryTimestamp;
  final ExpenseCategory category;
  final ExpensePaymentMode paymentMode;
  final int amountPaise;
  final String? paidTo;
}

class LedgerVendorEntryInput {
  const LedgerVendorEntryInput({
    required this.entryId,
    required this.voucherNo,
    required this.supplierName,
    required this.entryType,
    required this.signedAmountPaise,
    required this.entryDateIso,
    this.paymentMethod,
    this.invoiceRef,
  });

  final int entryId;
  final String voucherNo;
  final String supplierName;
  final VendorLedgerEntryType entryType;
  final int signedAmountPaise;
  final String entryDateIso;
  final VendorPaymentMethod? paymentMethod;
  final String? invoiceRef;
}

class LedgerContraTransferInput {
  const LedgerContraTransferInput({
    required this.voucherNo,
    required this.entryTimestamp,
    required this.fromAccount,
    required this.toAccount,
    required this.amountPaise,
    this.note,
  });

  final String voucherNo;
  final String entryTimestamp;
  final LedgerAccount fromAccount;
  final LedgerAccount toAccount;
  final int amountPaise;
  final String? note;
}

/// Pure double-entry input for customer store-credit wallet cash/UPI top-ups (`Phase 171`).
class LedgerStoreCreditAdvanceInput {
  const LedgerStoreCreditAdvanceInput({
    required this.paymentId,
    required this.paidAtIso,
    required this.method,
    required this.amountPaise,
    this.customerName,
  });

  final int paymentId;
  final String paidAtIso;
  final String method;
  final int amountPaise;
  final String? customerName;
}

/// Pure double-entry accounting input for standalone container deposit events (`Phase 169`).
class LedgerDepositEventInput {
  const LedgerDepositEventInput({
    required this.voucherNo,
    required this.entryTimestamp,
    required this.eventType,
    required this.amountPaise,
    required this.settlementMethod,
    this.containerLabel,
    this.customerName,
  });

  final String voucherNo;
  final String entryTimestamp;
  final ContainerDepositEventType eventType;
  final int amountPaise;
  final DepositSettlementMethod settlementMethod;
  final String? containerLabel;
  final String? customerName;
}

/// Complete double-entry accounting book & Cash/Bank/UPI reconciliation result (`Phase 131`).
class LedgerBookSummary {
  const LedgerBookSummary({
    required this.entries,
    required this.trialBalance,
    required this.totalDebitsPaise,
    required this.totalCreditsPaise,
    required this.cashBalancePaise,
    required this.bankUpiBalancePaise,
    required this.receivablesBalancePaise,
    required this.payablesBalancePaise,
    this.latestClosingCountedCashPaise,
    this.latestClosingDate,
  });

  final List<JournalEntry> entries;
  final List<TrialBalanceRow> trialBalance;
  final int totalDebitsPaise;
  final int totalCreditsPaise;

  /// Net book Cash in Hand (Dr - Cr) in integer paise.
  final int cashBalancePaise;

  /// Net book Bank / UPI balance (Dr - Cr) in integer paise.
  final int bankUpiBalancePaise;

  /// Net Customer Receivables / Khata balance (Dr - Cr) in integer paise.
  final int receivablesBalancePaise;

  /// Net Supplier Payables balance (Cr - Dr) in integer paise.
  final int payablesBalancePaise;

  final int? latestClosingCountedCashPaise;
  final String? latestClosingDate;

  int get trialBalanceVariancePaise => totalDebitsPaise - totalCreditsPaise;

  bool get isBalanced =>
      trialBalanceVariancePaise == 0 &&
      entries.every((JournalEntry e) => e.isBalanced);

  int? get drawerCashDifferencePaise => latestClosingCountedCashPaise == null
      ? null
      : (latestClosingCountedCashPaise! - cashBalancePaise);

  /// Computes signed variance `statementBankPaise - bookBankUpiBalancePaise`.
  int computeBankReconciliationVariancePaise(int statementBankPaise) =>
      statementBankPaise - bankUpiBalancePaise;

  int balanceFor(LedgerAccount account) {
    for (final row in trialBalance) {
      if (row.account == account) return row.netNormalBalancePaise;
    }
    return 0;
  }

  /// Extracts chronological running-balance movements touching [account].
  List<AccountLedgerMovement> movementsFor(LedgerAccount account) {
    final chronological = List<JournalEntry>.of(entries)
      ..sort((JournalEntry a, JournalEntry b) {
        final cmp = a.entryTimestamp.compareTo(b.entryTimestamp);
        if (cmp != 0) return cmp;
        return a.voucherNo.compareTo(b.voucherNo);
      });

    var running = 0;
    final result = <AccountLedgerMovement>[];
    for (final entry in chronological) {
      var dr = 0;
      var cr = 0;
      for (final line in entry.lines) {
        if (line.account == account) {
          dr += line.debitPaise;
          cr += line.creditPaise;
        }
      }
      if (dr == 0 && cr == 0) continue;
      running += account.normalSide == AccountNormalSide.debit
          ? (dr - cr)
          : (cr - dr);
      result.add(
        AccountLedgerMovement(
          entry: entry,
          debitPaise: dr,
          creditPaise: cr,
          runningBalancePaise: running,
        ),
      );
    }
    return List<AccountLedgerMovement>.unmodifiable(result.reversed);
  }
}

/// Pure integer-paise double-entry ledger & trial-balance builder (`Phase 131`).
abstract final class LedgerEngine {
  /// Builds balanced debit/credit journal postings across Cash, Bank/UPI,
  /// Receivables (Khata), Payables, Sales, Purchases, Returns, and Expenses.
  static LedgerBookSummary buildBook({
    List<LedgerSaleInput> sales = const <LedgerSaleInput>[],
    List<LedgerKhataRepaymentInput> khataRepayments =
        const <LedgerKhataRepaymentInput>[],
    List<LedgerSalesReturnInput> salesReturns =
        const <LedgerSalesReturnInput>[],
    List<LedgerExpenseInput> expenses = const <LedgerExpenseInput>[],
    List<LedgerVendorEntryInput> vendorEntries =
        const <LedgerVendorEntryInput>[],
    List<LedgerContraTransferInput> contraTransfers =
        const <LedgerContraTransferInput>[],
    List<LedgerStoreCreditAdvanceInput> storeCreditAdvances =
        const <LedgerStoreCreditAdvanceInput>[],
    List<LedgerDepositEventInput> depositEvents =
        const <LedgerDepositEventInput>[],
    List<JournalEntry> openingEntries = const <JournalEntry>[],
    int? latestClosingCountedCashPaise,
    String? latestClosingDate,
  }) {
    final entries = <JournalEntry>[];

    for (final open in openingEntries) {
      _assertBalanced(open);
      entries.add(open);
    }

    for (final sale in sales) {
      if (sale.totalPaise <= 0) continue;
      if (sale.depositPaise < 0 || sale.depositPaise > sale.totalPaise) {
        throw ValidationFailure(
          'Sale ${sale.billNo} depositPaise (${sale.depositPaise}) must be between 0 and ${sale.totalPaise}.',
        );
      }
      final splitSum = sale.cashPaise +
          sale.upiPaise +
          sale.khataPaise +
          sale.loyaltyPaise +
          sale.storeCreditPaise;
      if (splitSum != sale.totalPaise) {
        throw ValidationFailure(
          'Sale ${sale.billNo} tender sum ($splitSum) does not match bill total (${sale.totalPaise}).',
        );
      }
      final revenuePaise = sale.totalPaise - sale.depositPaise;
      final lines = <JournalLine>[
        if (sale.cashPaise > 0)
          JournalLine(
            account: LedgerAccount.cashInHand,
            debitPaise: sale.cashPaise,
            memo: 'Cash tender on ${sale.billNo}',
          ),
        if (sale.upiPaise > 0)
          JournalLine(
            account: LedgerAccount.bankUpi,
            debitPaise: sale.upiPaise,
            memo: 'UPI tender on ${sale.billNo}',
          ),
        if (sale.khataPaise > 0)
          JournalLine(
            account: LedgerAccount.accountsReceivable,
            debitPaise: sale.khataPaise,
            memo: sale.customerName ?? 'Customer credit on ${sale.billNo}',
          ),
        if (sale.loyaltyPaise + sale.storeCreditPaise > 0)
          JournalLine(
            account: LedgerAccount.storeCreditLiability,
            debitPaise: sale.loyaltyPaise + sale.storeCreditPaise,
            memo: 'Loyalty/Store credit redeemed on ${sale.billNo}',
          ),
        if (revenuePaise > 0)
          JournalLine(
            account: LedgerAccount.salesRevenue,
            creditPaise: revenuePaise,
            memo: 'Sales revenue ${sale.billNo}',
          ),
        if (sale.depositPaise > 0)
          JournalLine(
            account: LedgerAccount.containerDepositLiability,
            creditPaise: sale.depositPaise,
            memo: 'Container security deposit on ${sale.billNo}',
          ),
      ];
      entries.add(
        JournalEntry(
          voucherNo: sale.billNo,
          entryTimestamp: sale.createdAtIso,
          sourceType: JournalSourceType.saleBill,
          referenceNo: sale.billNo,
          description: sale.customerName == null
              ? 'Finalized sale ${sale.billNo}'
              : 'Sale ${sale.billNo} (${sale.customerName})',
          lines: lines,
        ),
      );
    }

    for (final repay in khataRepayments) {
      if (repay.amountPaise <= 0) continue;
      final debitAccount = repay.method == 'upi'
          ? LedgerAccount.bankUpi
          : LedgerAccount.cashInHand;
      entries.add(
        JournalEntry(
          voucherNo: 'KR-${1000 + repay.paymentId}',
          entryTimestamp: repay.paidAtIso,
          sourceType: JournalSourceType.khataRepayment,
          description: repay.customerName == null
              ? 'Khata repayment (${repay.method.toUpperCase()})'
              : 'Khata repayment from ${repay.customerName}',
          lines: <JournalLine>[
            JournalLine(
              account: debitAccount,
              debitPaise: repay.amountPaise,
              memo: 'Collected via ${repay.method.toUpperCase()}',
            ),
            JournalLine(
              account: LedgerAccount.accountsReceivable,
              creditPaise: repay.amountPaise,
              memo: 'Reduced customer khata receivable',
            ),
          ],
        ),
      );
    }

    for (final adv in storeCreditAdvances) {
      if (adv.amountPaise <= 0) continue;
      final debitAccount = adv.method.trim().toLowerCase() == 'upi'
          ? LedgerAccount.bankUpi
          : LedgerAccount.cashInHand;
      entries.add(
        JournalEntry(
          voucherNo: 'SC-${1000 + adv.paymentId}',
          entryTimestamp: adv.paidAtIso,
          sourceType: JournalSourceType.storeCreditAdvance,
          description: adv.customerName == null
              ? 'Store credit advance (${adv.method.toUpperCase()})'
              : 'Store credit advance from ${adv.customerName}',
          lines: <JournalLine>[
            JournalLine(
              account: debitAccount,
              debitPaise: adv.amountPaise,
              memo: 'Collected via ${adv.method.toUpperCase()}',
            ),
            JournalLine(
              account: LedgerAccount.storeCreditLiability,
              creditPaise: adv.amountPaise,
              memo: 'Customer store-credit liability',
            ),
          ],
        ),
      );
    }

    for (final ret in salesReturns) {
      if (ret.totalRefundPaise <= 0) continue;
      final sum =
          ret.cashRefundPaise + ret.upiRefundPaise + ret.khataCreditPaise;
      if (sum != ret.totalRefundPaise) {
        throw ValidationFailure(
          'Credit note ${ret.creditNoteNo} refund split ($sum) does not match total (${ret.totalRefundPaise}).',
        );
      }
      entries.add(
        JournalEntry(
          voucherNo: ret.creditNoteNo,
          entryTimestamp: ret.createdAtIso,
          sourceType: JournalSourceType.salesReturn,
          referenceNo: ret.creditNoteNo,
          description: 'Sales return ${ret.creditNoteNo}',
          lines: <JournalLine>[
            JournalLine(
              account: LedgerAccount.salesReturns,
              debitPaise: ret.totalRefundPaise,
              memo: 'Return allowance ${ret.creditNoteNo}',
            ),
            if (ret.cashRefundPaise > 0)
              JournalLine(
                account: LedgerAccount.cashInHand,
                creditPaise: ret.cashRefundPaise,
                memo: 'Cash refund',
              ),
            if (ret.upiRefundPaise > 0)
              JournalLine(
                account: LedgerAccount.bankUpi,
                creditPaise: ret.upiRefundPaise,
                memo: 'UPI refund',
              ),
            if (ret.khataCreditPaise > 0)
              JournalLine(
                account: LedgerAccount.accountsReceivable,
                creditPaise: ret.khataCreditPaise,
                memo: 'Khata credit adjustment',
              ),
          ],
        ),
      );
    }

    for (final exp in expenses) {
      if (exp.amountPaise <= 0) continue;
      final creditAccount = exp.paymentMode == ExpensePaymentMode.cashDrawer
          ? LedgerAccount.cashInHand
          : LedgerAccount.bankUpi;
      entries.add(
        JournalEntry(
          voucherNo: exp.expenseNo,
          entryTimestamp: exp.entryTimestamp,
          sourceType: JournalSourceType.shopExpense,
          referenceNo: exp.expenseNo,
          description: exp.paidTo == null
              ? '${exp.category.displayLabel} expense'
              : '${exp.category.displayLabel} • ${exp.paidTo}',
          lines: <JournalLine>[
            JournalLine(
              account: LedgerAccount.operatingExpenses,
              debitPaise: exp.amountPaise,
              memo: exp.category.displayLabel,
            ),
            JournalLine(
              account: creditAccount,
              creditPaise: exp.amountPaise,
              memo: exp.paymentMode.displayLabel,
            ),
          ],
        ),
      );
    }

    for (final v in vendorEntries) {
      final absAmount = v.signedAmountPaise.abs();
      if (absAmount <= 0) continue;

      switch (v.entryType) {
        case VendorLedgerEntryType.purchaseCredit:
          if (v.signedAmountPaise > 0) {
            entries.add(
              JournalEntry(
                voucherNo: v.voucherNo,
                entryTimestamp: v.entryDateIso,
                sourceType: JournalSourceType.vendorCredit,
                referenceNo: v.invoiceRef,
                description: 'Credit purchase from ${v.supplierName}',
                lines: <JournalLine>[
                  JournalLine(
                    account: LedgerAccount.purchases,
                    debitPaise: absAmount,
                    memo: 'Inventory purchase credit',
                  ),
                  JournalLine(
                    account: LedgerAccount.accountsPayable,
                    creditPaise: absAmount,
                    memo: v.supplierName,
                  ),
                ],
              ),
            );
          } else {
            entries.add(
              JournalEntry(
                voucherNo: v.voucherNo,
                entryTimestamp: v.entryDateIso,
                sourceType: JournalSourceType.vendorCredit,
                referenceNo: v.invoiceRef,
                description: 'Payable reversal (${v.supplierName})',
                lines: <JournalLine>[
                  JournalLine(
                    account: LedgerAccount.accountsPayable,
                    debitPaise: absAmount,
                    memo: v.supplierName,
                  ),
                  JournalLine(
                    account: LedgerAccount.purchaseReturns,
                    creditPaise: absAmount,
                  ),
                ],
              ),
            );
          }
        case VendorLedgerEntryType.payment:
          final creditAccount =
              (v.paymentMethod ?? VendorPaymentMethod.cash) ==
                      VendorPaymentMethod.cash
                  ? LedgerAccount.cashInHand
                  : LedgerAccount.bankUpi;
          entries.add(
            JournalEntry(
              voucherNo: v.voucherNo,
              entryTimestamp: v.entryDateIso,
              sourceType: JournalSourceType.vendorPayment,
              referenceNo: v.invoiceRef,
              description: 'Paid ${v.supplierName} (${(v.paymentMethod ?? VendorPaymentMethod.cash).displayLabel})',
              lines: <JournalLine>[
                JournalLine(
                  account: LedgerAccount.accountsPayable,
                  debitPaise: absAmount,
                  memo: v.supplierName,
                ),
                JournalLine(
                  account: creditAccount,
                  creditPaise: absAmount,
                  memo: (v.paymentMethod ?? VendorPaymentMethod.cash).displayLabel,
                ),
              ],
            ),
          );
        case VendorLedgerEntryType.returnCredit:
          entries.add(
            JournalEntry(
              voucherNo: v.voucherNo,
              entryTimestamp: v.entryDateIso,
              sourceType: JournalSourceType.vendorReturn,
              referenceNo: v.invoiceRef,
              description: 'Return credit from ${v.supplierName}',
              lines: <JournalLine>[
                JournalLine(
                  account: LedgerAccount.accountsPayable,
                  debitPaise: absAmount,
                  memo: v.supplierName,
                ),
                JournalLine(
                  account: LedgerAccount.purchaseReturns,
                  creditPaise: absAmount,
                ),
              ],
            ),
          );
        case VendorLedgerEntryType.adjustment:
          if (v.signedAmountPaise > 0) {
            entries.add(
              JournalEntry(
                voucherNo: v.voucherNo,
                entryTimestamp: v.entryDateIso,
                sourceType: JournalSourceType.vendorCredit,
                referenceNo: v.invoiceRef,
                description: 'Payable adjustment (${v.supplierName})',
                lines: <JournalLine>[
                  JournalLine(
                    account: LedgerAccount.purchases,
                    debitPaise: absAmount,
                  ),
                  JournalLine(
                    account: LedgerAccount.accountsPayable,
                    creditPaise: absAmount,
                    memo: v.supplierName,
                  ),
                ],
              ),
            );
          } else {
            entries.add(
              JournalEntry(
                voucherNo: v.voucherNo,
                entryTimestamp: v.entryDateIso,
                sourceType: JournalSourceType.vendorReturn,
                referenceNo: v.invoiceRef,
                description: 'Payable adjustment reduction (${v.supplierName})',
                lines: <JournalLine>[
                  JournalLine(
                    account: LedgerAccount.accountsPayable,
                    debitPaise: absAmount,
                    memo: v.supplierName,
                  ),
                  JournalLine(
                    account: LedgerAccount.purchaseReturns,
                    creditPaise: absAmount,
                  ),
                ],
              ),
            );
          }
      }
    }

    for (final xfer in contraTransfers) {
      if (xfer.amountPaise <= 0) {
        throw const ValidationFailure(
          'Contra transfer amount must be greater than zero.',
        );
      }
      if (xfer.fromAccount == xfer.toAccount) {
        throw const ValidationFailure(
          'Contra transfer source and destination accounts must differ.',
        );
      }
      entries.add(
        JournalEntry(
          voucherNo: xfer.voucherNo,
          entryTimestamp: xfer.entryTimestamp,
          sourceType: JournalSourceType.contraTransfer,
          description: xfer.note?.trim().isNotEmpty == true
              ? xfer.note!.trim()
              : '${xfer.fromAccount.label} -> ${xfer.toAccount.label}',
          lines: <JournalLine>[
            JournalLine(
              account: xfer.toAccount,
              debitPaise: xfer.amountPaise,
              memo: 'Transfer in',
            ),
            JournalLine(
              account: xfer.fromAccount,
              creditPaise: xfer.amountPaise,
              memo: 'Transfer out',
            ),
          ],
        ),
      );
    }

    for (final dep in depositEvents) {
      if (dep.eventType == ContainerDepositEventType.exchange ||
          dep.amountPaise <= 0) {
        continue;
      }
      final label = dep.containerLabel?.trim().isNotEmpty == true
          ? dep.containerLabel!.trim()
          : 'Container';
      final who = dep.customerName == null ? '' : ' (${dep.customerName})';
      LedgerAccount settlementAccount() => switch (dep.settlementMethod) {
            DepositSettlementMethod.cash => LedgerAccount.cashInHand,
            DepositSettlementMethod.upi => LedgerAccount.bankUpi,
            DepositSettlementMethod.khata => LedgerAccount.accountsReceivable,
            DepositSettlementMethod.none => throw ValidationFailure(
                'Deposit event ${dep.voucherNo} requires a settlement account.',
              ),
          };

      switch (dep.eventType) {
        case ContainerDepositEventType.issue:
          entries.add(
            JournalEntry(
              voucherNo: dep.voucherNo,
              entryTimestamp: dep.entryTimestamp,
              sourceType: JournalSourceType.depositIssue,
              description: 'Issued $label deposit$who',
              lines: <JournalLine>[
                JournalLine(
                  account: settlementAccount(),
                  debitPaise: dep.amountPaise,
                  memo: 'Collected ${dep.settlementMethod.displayLabel}',
                ),
                JournalLine(
                  account: LedgerAccount.containerDepositLiability,
                  creditPaise: dep.amountPaise,
                  memo: '$label refundable deposit',
                ),
              ],
            ),
          );
        case ContainerDepositEventType.returnRefund:
          entries.add(
            JournalEntry(
              voucherNo: dep.voucherNo,
              entryTimestamp: dep.entryTimestamp,
              sourceType: JournalSourceType.depositRefund,
              description: 'Refunded $label deposit$who',
              lines: <JournalLine>[
                JournalLine(
                  account: LedgerAccount.containerDepositLiability,
                  debitPaise: dep.amountPaise,
                  memo: '$label returned',
                ),
                JournalLine(
                  account: settlementAccount(),
                  creditPaise: dep.amountPaise,
                  memo: 'Refund via ${dep.settlementMethod.displayLabel}',
                ),
              ],
            ),
          );
        case ContainerDepositEventType.forfeit:
          entries.add(
            JournalEntry(
              voucherNo: dep.voucherNo,
              entryTimestamp: dep.entryTimestamp,
              sourceType: JournalSourceType.depositForfeit,
              description: 'Forfeited $label deposit$who',
              lines: <JournalLine>[
                JournalLine(
                  account: LedgerAccount.containerDepositLiability,
                  debitPaise: dep.amountPaise,
                  memo: '$label forfeit',
                ),
                JournalLine(
                  account: LedgerAccount.salesRevenue,
                  creditPaise: dep.amountPaise,
                  memo: 'Container forfeit income',
                ),
              ],
            ),
          );
        case ContainerDepositEventType.exchange:
          break;
      }
    }

    // Sort newest-first consistently for UI timelines.
    entries.sort((JournalEntry a, JournalEntry b) {
      final cmp = b.entryTimestamp.compareTo(a.entryTimestamp);
      if (cmp != 0) return cmp;
      return b.voucherNo.compareTo(a.voucherNo);
    });

    return summarizeEntries(
      entries,
      latestClosingCountedCashPaise: latestClosingCountedCashPaise,
      latestClosingDate: latestClosingDate,
    );
  }

  /// Computes a strictly balanced Trial Balance and control-account summary from
  /// an explicit list of [JournalEntry] postings.
  static LedgerBookSummary summarizeEntries(
    List<JournalEntry> entries, {
    int? latestClosingCountedCashPaise,
    String? latestClosingDate,
  }) {
    final debits = <LedgerAccount, int>{
      for (final a in LedgerAccount.values) a: 0,
    };
    final credits = <LedgerAccount, int>{
      for (final a in LedgerAccount.values) a: 0,
    };

    var totalDebits = 0;
    var totalCredits = 0;

    for (final entry in entries) {
      _assertBalanced(entry);
      for (final line in entry.lines) {
        debits[line.account] = (debits[line.account] ?? 0) + line.debitPaise;
        credits[line.account] = (credits[line.account] ?? 0) + line.creditPaise;
        totalDebits += line.debitPaise;
        totalCredits += line.creditPaise;
      }
    }

    final trialRows = LedgerAccount.values.map((LedgerAccount account) {
      return TrialBalanceRow(
        account: account,
        totalDebitsPaise: debits[account] ?? 0,
        totalCreditsPaise: credits[account] ?? 0,
      );
    }).toList(growable: false);

    int bal(LedgerAccount account) => trialRows
        .firstWhere((TrialBalanceRow r) => r.account == account)
        .netNormalBalancePaise;

    return LedgerBookSummary(
      entries: List<JournalEntry>.unmodifiable(entries),
      trialBalance: List<TrialBalanceRow>.unmodifiable(trialRows),
      totalDebitsPaise: totalDebits,
      totalCreditsPaise: totalCredits,
      cashBalancePaise: bal(LedgerAccount.cashInHand),
      bankUpiBalancePaise: bal(LedgerAccount.bankUpi),
      receivablesBalancePaise: bal(LedgerAccount.accountsReceivable),
      payablesBalancePaise: bal(LedgerAccount.accountsPayable),
      latestClosingCountedCashPaise: latestClosingCountedCashPaise,
      latestClosingDate: latestClosingDate,
    );
  }

  /// Formats signed normal-balance paise (`₹500.00` or `-₹50.00`).
  static String formatSignedPaise(int paise) {
    if (paise < 0) return '-${PaiseFormatter.format(-paise)}';
    return PaiseFormatter.format(paise);
  }

  static void _assertBalanced(JournalEntry entry) {
    if (!entry.isBalanced) {
      throw ValidationFailure(
        'Unbalanced journal entry ${entry.voucherNo}: '
        '${entry.totalDebitsPaise} != ${entry.totalCreditsPaise}.',
      );
    }
  }
}
