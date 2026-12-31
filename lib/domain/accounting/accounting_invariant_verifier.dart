// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/domain/accounting/ledger_engine.dart';

/// Structured invariant violation emitted by [AccountingInvariantVerifier] (`Phase 135`).
class AccountingInvariantViolation {
  const AccountingInvariantViolation({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// Mathematical audit report produced across a [LedgerBookSummary] and optional
/// subsidiary SQLite sums (`Phase 135`).
class AccountingInvariantReport {
  const AccountingInvariantReport({
    required this.checkedJournalCount,
    required this.checkedLineCount,
    required this.totalDebitsPaise,
    required this.totalCreditsPaise,
    required this.trialBalanceVariancePaise,
    required this.accountingEquationVariancePaise,
    required this.violations,
  });

  final int checkedJournalCount;
  final int checkedLineCount;
  final int totalDebitsPaise;
  final int totalCreditsPaise;

  /// Signed `totalDebitsPaise - totalCreditsPaise` (must be `0`).
  final int trialBalanceVariancePaise;

  /// Signed `SUM(debit-normal accounts) - SUM(credit-normal accounts)` (must be `0`).
  final int accountingEquationVariancePaise;

  final List<AccountingInvariantViolation> violations;

  bool get isValid =>
      violations.isEmpty &&
      trialBalanceVariancePaise == 0 &&
      accountingEquationVariancePaise == 0;
}

/// Pure integer-paise verifier proving double-entry conservation, trial-balance
/// equality, running-balance continuity, and subsidiary ledger parity (`Phase 135`).
abstract final class AccountingInvariantVerifier {
  /// Audits [book] across 6 mathematical invariants without mutating state.
  static AccountingInvariantReport verifyLedgerBook(LedgerBookSummary book) {
    final violations = <AccountingInvariantViolation>[];
    var checkedLines = 0;

    // 1. Every individual journal entry must be structurally complete and balanced.
    var recomputedDr = 0;
    var recomputedCr = 0;
    for (final entry in book.entries) {
      if (entry.lines.length < 2) {
        violations.add(
          AccountingInvariantViolation(
            code: 'journal_line_count',
            message:
                'Voucher ${entry.voucherNo} has ${entry.lines.length} lines (< 2).',
          ),
        );
      }
      final entryDr = entry.totalDebitsPaise;
      final entryCr = entry.totalCreditsPaise;
      if (entryDr <= 0 || entryDr != entryCr || !entry.isBalanced) {
        violations.add(
          AccountingInvariantViolation(
            code: 'unbalanced_voucher',
            message:
                'Voucher ${entry.voucherNo} debits ($entryDr) != credits ($entryCr).',
          ),
        );
      }
      for (final line in entry.lines) {
        checkedLines += 1;
        if (line.debitPaise < 0 || line.creditPaise < 0) {
          violations.add(
            AccountingInvariantViolation(
              code: 'negative_line_amount',
              message:
                  'Voucher ${entry.voucherNo} carries negative posting amount.',
            ),
          );
        }
        recomputedDr += line.debitPaise;
        recomputedCr += line.creditPaise;
      }
    }

    // 2. Global Trial Balance totals must match recomputed sums with zero variance.
    final tbVariance = book.totalDebitsPaise - book.totalCreditsPaise;
    if (tbVariance != 0) {
      violations.add(
        AccountingInvariantViolation(
          code: 'trial_balance_variance',
          message:
              'Trial balance variance is $tbVariance paise '
              '(Dr ${book.totalDebitsPaise} != Cr ${book.totalCreditsPaise}).',
        ),
      );
    }
    if (recomputedDr != book.totalDebitsPaise ||
        recomputedCr != book.totalCreditsPaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'summary_total_mismatch',
          message:
              'Summary totals (${book.totalDebitsPaise}/${book.totalCreditsPaise}) '
              'do not match voucher line sums ($recomputedDr/$recomputedCr).',
        ),
      );
    }

    // 3. TrialBalanceRow aggregates must cover every account and conserve totals.
    var rowDrSum = 0;
    var rowCrSum = 0;
    var debitNormalSum = 0;
    var creditNormalSum = 0;
    final seenAccounts = <LedgerAccount>{};

    for (final row in book.trialBalance) {
      if (!seenAccounts.add(row.account)) {
        violations.add(
          AccountingInvariantViolation(
            code: 'duplicate_trial_row',
            message: 'Duplicate TrialBalanceRow for ${row.account.label}.',
          ),
        );
      }
      rowDrSum += row.totalDebitsPaise;
      rowCrSum += row.totalCreditsPaise;
      if (row.account.normalSide == AccountNormalSide.debit) {
        debitNormalSum += row.netNormalBalancePaise;
      } else {
        creditNormalSum += row.netNormalBalancePaise;
      }
    }

    if (rowDrSum != recomputedDr || rowCrSum != recomputedCr) {
      violations.add(
        AccountingInvariantViolation(
          code: 'trial_row_conservation',
          message:
              'TrialBalanceRow totals ($rowDrSum/$rowCrSum) diverge from '
              'journal totals ($recomputedDr/$recomputedCr).',
        ),
      );
    }

    // 4. Fundamental accounting identity across normal sides:
    //    Assets + Contra-Revenue + Expenses == Liabilities + Revenue + Contra-Cost.
    final equationVariance = debitNormalSum - creditNormalSum;
    if (equationVariance != 0) {
      violations.add(
        AccountingInvariantViolation(
          code: 'accounting_equation_variance',
          message:
              'Debit-normal ($debitNormalSum) != Credit-normal ($creditNormalSum); '
              'variance=$equationVariance.',
        ),
      );
    }

    // 5. Control account summary getters must match TrialBalanceRow net balances.
    final controlChecks = <(String, int, LedgerAccount)>[
      ('cashBalancePaise', book.cashBalancePaise, LedgerAccount.cashInHand),
      ('bankUpiBalancePaise', book.bankUpiBalancePaise, LedgerAccount.bankUpi),
      (
        'receivablesBalancePaise',
        book.receivablesBalancePaise,
        LedgerAccount.accountsReceivable,
      ),
      (
        'payablesBalancePaise',
        book.payablesBalancePaise,
        LedgerAccount.accountsPayable,
      ),
    ];
    for (final (name, reported, account) in controlChecks) {
      final expected = book.balanceFor(account);
      if (reported != expected) {
        violations.add(
          AccountingInvariantViolation(
            code: 'control_balance_mismatch',
            message:
                '$name ($reported) != TrialBalance ${account.label} ($expected).',
          ),
        );
      }
    }

    // 6. Chronological running-balance continuity for every Chart of Accounts node.
    for (final account in LedgerAccount.values) {
      final newestFirst = book.movementsFor(account);
      final chronological = newestFirst.reversed;
      var running = 0;
      for (final m in chronological) {
        final delta = account.normalSide == AccountNormalSide.debit
            ? (m.debitPaise - m.creditPaise)
            : (m.creditPaise - m.debitPaise);
        running += delta;
        if (m.runningBalancePaise != running) {
          violations.add(
            AccountingInvariantViolation(
              code: 'running_balance_discontinuity',
              message:
                  '${account.label} movement ${m.entry.voucherNo} running '
                  '${m.runningBalancePaise} != expected $running.',
            ),
          );
          break;
        }
      }
      final ending = book.balanceFor(account);
      if (running != ending) {
        violations.add(
          AccountingInvariantViolation(
            code: 'running_ending_mismatch',
            message:
                '${account.label} final running balance ($running) != '
                'trial ending balance ($ending).',
          ),
        );
      }
    }

    return AccountingInvariantReport(
      checkedJournalCount: book.entries.length,
      checkedLineCount: checkedLines,
      totalDebitsPaise: book.totalDebitsPaise,
      totalCreditsPaise: book.totalCreditsPaise,
      trialBalanceVariancePaise: tbVariance,
      accountingEquationVariancePaise: equationVariance,
      violations: List<AccountingInvariantViolation>.unmodifiable(violations),
    );
  }

  /// Cross-checks SQLite subsidiary ledger aggregates (`khata_entries` &
  /// `vendor_ledger_entries`) against [book] control-account balances.
  static List<AccountingInvariantViolation> verifySubsidiaryParity({
    required LedgerBookSummary book,
    required int rawKhataSumPaise,
    required int rawVendorPayablesSumPaise,
    int? rawContainerDepositLiabilitySumPaise,
    int? rawStoreCreditLiabilitySumPaise,
    int? fyRolloverCashPaise,
    int? fyRolloverBankUpiPaise,
    int? fyRolloverKhataPaise,
    int? fyRolloverPayablesPaise,
  }) {
    final baseReport = verifyLedgerBook(book);
    final violations = <AccountingInvariantViolation>[...baseReport.violations];

    if (rawKhataSumPaise != book.receivablesBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'khata_subsidiary_mismatch',
          message:
              'SUM(khata_entries.amount_paise)=$rawKhataSumPaise != '
              'LedgerEngine AR=${book.receivablesBalancePaise}.',
        ),
      );
    }
    if (rawVendorPayablesSumPaise != book.payablesBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'vendor_subsidiary_mismatch',
          message:
              'SUM(vendor_ledger_entries.signed_amount_paise)=$rawVendorPayablesSumPaise != '
              'LedgerEngine AP=${book.payablesBalancePaise}.',
        ),
      );
    }
    if (rawContainerDepositLiabilitySumPaise != null &&
        rawContainerDepositLiabilitySumPaise !=
            book.balanceFor(LedgerAccount.containerDepositLiability)) {
      violations.add(
        AccountingInvariantViolation(
          code: 'container_deposit_subsidiary_mismatch',
          message:
              'SUM(container_deposit_entries.signed_liability_paise)=$rawContainerDepositLiabilitySumPaise != '
              'LedgerEngine ContainerDeposit=${book.balanceFor(LedgerAccount.containerDepositLiability)}.',
        ),
      );
    }
    if (rawStoreCreditLiabilitySumPaise != null &&
        rawStoreCreditLiabilitySumPaise !=
            book.balanceFor(LedgerAccount.storeCreditLiability)) {
      violations.add(
        AccountingInvariantViolation(
          code: 'store_credit_subsidiary_mismatch',
          message:
              'StoreCredit+Loyalty net=$rawStoreCreditLiabilitySumPaise != '
              'LedgerEngine StoreCreditLiability=${book.balanceFor(LedgerAccount.storeCreditLiability)}.',
        ),
      );
    }
    if (fyRolloverCashPaise != null &&
        fyRolloverCashPaise != book.cashBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'fy_rollover_cash_mismatch',
          message:
              'FY Rollover cash ($fyRolloverCashPaise) != Ledger cash (${book.cashBalancePaise}).',
        ),
      );
    }
    if (fyRolloverBankUpiPaise != null &&
        fyRolloverBankUpiPaise != book.bankUpiBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'fy_rollover_bank_mismatch',
          message:
              'FY Rollover bank/UPI ($fyRolloverBankUpiPaise) != Ledger bank/UPI (${book.bankUpiBalancePaise}).',
        ),
      );
    }
    if (fyRolloverKhataPaise != null &&
        fyRolloverKhataPaise != book.receivablesBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'fy_rollover_khata_mismatch',
          message:
              'FY Rollover khata ($fyRolloverKhataPaise) != Ledger AR (${book.receivablesBalancePaise}).',
        ),
      );
    }
    if (fyRolloverPayablesPaise != null &&
        fyRolloverPayablesPaise != book.payablesBalancePaise) {
      violations.add(
        AccountingInvariantViolation(
          code: 'fy_rollover_payables_mismatch',
          message:
              'FY Rollover payables ($fyRolloverPayablesPaise) != Ledger AP (${book.payablesBalancePaise}).',
        ),
      );
    }

    return List<AccountingInvariantViolation>.unmodifiable(violations);
  }
}
