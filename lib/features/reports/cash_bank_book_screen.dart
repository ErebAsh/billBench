// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected Double-Entry Cash & Bank/UPI Reconciliation Book (`Phase 131`).
class CashBankBookScreen extends ConsumerStatefulWidget {
  const CashBankBookScreen({super.key});

  @override
  ConsumerState<CashBankBookScreen> createState() => _CashBankBookScreenState();
}

class _CashBankBookScreenState extends ConsumerState<CashBankBookScreen> {
  final TextEditingController _bankStatementCtrl = TextEditingController();
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;
  LedgerBookFilter _bookFilter = LedgerBookFilter.all;
  int? _statementBankPaise;

  @override
  void dispose() {
    _bankStatementCtrl.dispose();
    super.dispose();
  }

  ReportDateRange _activeRange() {
    final now = ref.read(appClockProvider).now();
    if (_selectedPreset == ReportPreset.custom && _customRange != null) {
      return _customRange!;
    }
    return ReportDateRange.forPreset(_selectedPreset, now);
  }

  Future<void> _pickCustomRange() async {
    final now = ref.read(appClockProvider).now();
    final current = _activeRange();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: current.startDate,
        end: current.endDateInclusive,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedPreset = ReportPreset.custom;
      _customRange = ReportDateRange(
        startDate: picked.start,
        endDateInclusive: picked.end,
      );
    });
  }

  void _openJournalDialog(JournalEntry entry) {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          key: const ValueKey<String>('cash_bank_journal_dialog'),
          title: Text('${entry.voucherNo} • ${entry.sourceType.label}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.description,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  entry.entryTimestamp,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const Divider(height: AppTokens.spaceMd),
                for (final line in entry.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${line.account.code} ${line.account.label}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (line.memo != null)
                                Text(
                                  line.memo!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Text(
                          line.isDebit
                              ? 'Dr ${PaiseFormatter.format(line.debitPaise)}'
                              : 'Cr ${PaiseFormatter.format(line.creditPaise)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: line.isDebit
                                ? AppColors.primary
                                : AppColors.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: AppTokens.spaceMd),
                Wrap(
                  spacing: AppTokens.spaceMd,
                  runSpacing: AppTokens.spaceXs,
                  alignment: WrapAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Total Dr: ${PaiseFormatter.format(entry.totalDebitsPaise)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Total Cr: ${PaiseFormatter.format(entry.totalCreditsPaise)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('journal_dialog_close_btn'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final bookAsync = ref.watch(cashBankBookProvider(range));

    return AppShell(
      title: 'Cash & Bank Book',
      useScreenPadding: false,
      body: Column(
        children: <Widget>[
          _BookDatePresetBar(
            selected: _selectedPreset,
            range: range,
            onSelectPreset: (ReportPreset preset) {
              if (preset == ReportPreset.custom) {
                _pickCustomRange();
                return;
              }
              setState(() => _selectedPreset = preset);
            },
          ),
          Expanded(
            child: bookAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to build accounting book: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (LedgerBookSummary summary) {
                final selectedAccount = _bookFilter.account;
                final movements = selectedAccount == null
                    ? const <AccountLedgerMovement>[]
                    : summary.movementsFor(selectedAccount);

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _TrialBalanceBanner(summary: summary),
                      const SizedBox(height: AppTokens.spaceMd),
                      _ControlAccountsGrid(summary: summary),
                      const SizedBox(height: AppTokens.spaceMd),
                      _ReconciliationCard(
                        summary: summary,
                        controller: _bankStatementCtrl,
                        statementBankPaise: _statementBankPaise,
                        onStatementChanged: (String raw) {
                          setState(() {
                            final trimmed = raw.trim();
                            _statementBankPaise = trimmed.isEmpty
                                ? null
                                : PaiseFormatter.parseInput(trimmed);
                          });
                        },
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Wrap(
                        spacing: AppTokens.spaceXs,
                        runSpacing: AppTokens.spaceXs,
                        children: LedgerBookFilter.values.map((f) {
                          return ChoiceChip(
                            key: ValueKey<String>('book_filter_${f.name}'),
                            label: Text(f.label),
                            selected: _bookFilter == f,
                            materialTapTargetSize:
                                MaterialTapTargetSize.padded,
                            onSelected: (_) =>
                                setState(() => _bookFilter = f),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        selectedAccount == null
                            ? 'Double-Entry Journals (${summary.entries.length})'
                            : '${_bookFilter.label} Entries (${movements.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (selectedAccount == null && summary.entries.isEmpty ||
                          selectedAccount != null && movements.isEmpty)
                        Card(
                          key: const ValueKey<String>('cash_bank_empty_card'),
                          child: Padding(
                            padding: const EdgeInsets.all(AppTokens.spaceLg),
                            child: Text(
                              'No ledger postings recorded in this range.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                          ),
                        )
                      else if (selectedAccount == null)
                        for (final entry in summary.entries)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _JournalCard(
                              entry: entry,
                              onTap: () => _openJournalDialog(entry),
                            ),
                          )
                      else
                        for (final mv in movements)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _AccountMovementCard(
                              movement: mv,
                              onTap: () => _openJournalDialog(mv.entry),
                            ),
                          ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BookDatePresetBar extends StatelessWidget {
  const _BookDatePresetBar({
    required this.selected,
    required this.range,
    required this.onSelectPreset,
  });

  final ReportPreset selected;
  final ReportDateRange range;
  final ValueChanged<ReportPreset> onSelectPreset;

  @override
  Widget build(BuildContext context) {
    final presets = <({ReportPreset preset, String label})>[
      (preset: ReportPreset.today, label: 'Today'),
      (preset: ReportPreset.yesterday, label: 'Yesterday'),
      (preset: ReportPreset.last7Days, label: '7D'),
      (preset: ReportPreset.custom, label: 'Custom'),
    ];
    final caption = range.startDate == range.endDateInclusive
        ? AppDates.formatDisplayDate(range.startDate)
        : '${AppDates.formatDisplayDate(range.startDate)} – '
            '${AppDates.formatDisplayDate(range.endDateInclusive)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            children: presets.map((item) {
              return ChoiceChip(
                key: ValueKey<String>('book_preset_${item.preset.name}'),
                label: Text(item.label),
                selected: selected == item.preset,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => onSelectPreset(item.preset),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            caption,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}

class _TrialBalanceBanner extends StatelessWidget {
  const _TrialBalanceBanner({required this.summary});

  final LedgerBookSummary summary;

  @override
  Widget build(BuildContext context) {
    final balanced = summary.isBalanced;
    final toneColor = balanced ? AppColors.primary : AppColors.danger;
    final bgColor = balanced ? AppColors.primarySoft : AppColors.dangerSoft;

    return Container(
      key: const ValueKey<String>('trial_balance_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: toneColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            balanced ? Icons.verified_outlined : Icons.error_outline,
            color: toneColor,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  balanced
                      ? 'Double-Entry Trial Balance Verified'
                      : 'Trial Balance Out of Balance',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: toneColor,
                      ),
                ),
                Text(
                  'Debits ${PaiseFormatter.format(summary.totalDebitsPaise)} • '
                  'Credits ${PaiseFormatter.format(summary.totalCreditsPaise)} • '
                  'Variance ${PaiseFormatter.format(summary.trialBalanceVariancePaise.abs())}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlAccountsGrid extends StatelessWidget {
  const _ControlAccountsGrid({required this.summary});

  final LedgerBookSummary summary;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppTokens.spaceSm,
      runSpacing: AppTokens.spaceSm,
      children: <Widget>[
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_cash'),
          label: 'Cash in Hand',
          balancePaise: summary.cashBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_bank_upi'),
          label: 'Bank / UPI',
          balancePaise: summary.bankUpiBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_khata'),
          label: 'Receivables (Khata)',
          balancePaise: summary.receivablesBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_payables'),
          label: 'Payables (Vendors)',
          balancePaise: summary.payablesBalancePaise,
          normalCredit: true,
        ),
      ],
    );
  }
}

class _ControlAccountTile extends StatelessWidget {
  const _ControlAccountTile({
    required this.label,
    required this.balancePaise,
    required this.normalCredit,
    super.key,
  });

  final String label;
  final int balancePaise;
  final bool normalCredit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = normalCredit && balancePaise > 0
        ? AppColors.danger
        : balancePaise >= 0
            ? AppColors.primary
            : AppColors.warning;

    return Container(
      constraints: const BoxConstraints(minWidth: 152),
      padding: const EdgeInsets.all(AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            LedgerEngine.formatSignedPaise(balancePaise),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReconciliationCard extends StatelessWidget {
  const _ReconciliationCard({
    required this.summary,
    required this.controller,
    required this.statementBankPaise,
    required this.onStatementChanged,
  });

  final LedgerBookSummary summary;
  final TextEditingController controller;
  final int? statementBankPaise;
  final ValueChanged<String> onStatementChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bankDiff = statementBankPaise == null
        ? null
        : summary.computeBankReconciliationVariancePaise(statementBankPaise!);

    return Card(
      key: const ValueKey<String>('cash_bank_recon_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Bank / UPI & Drawer Reconciliation',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('recon_bank_statement_input'),
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Bank / UPI Statement Net Inflow (₹)',
                prefixText: '₹ ',
                hintText: 'Enter settled UPI/bank figure to compare',
              ),
              onChanged: onStatementChanged,
            ),
            if (bankDiff != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                bankDiff == 0
                    ? 'Bank / UPI Reconciled (₹0.00 difference)'
                    : 'Bank / UPI Diff: ${LedgerEngine.formatSignedPaise(bankDiff)}',
                key: const ValueKey<String>('recon_bank_diff_text'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: bankDiff == 0 ? AppColors.primary : AppColors.warning,
                ),
              ),
            ],
            if (summary.latestClosingCountedCashPaise != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Latest Day Closing (${summary.latestClosingDate}): '
                'Counted ${PaiseFormatter.format(summary.latestClosingCountedCashPaise!)} • '
                'vs Book Cash ${LedgerEngine.formatSignedPaise(summary.cashBalancePaise)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('open_upi_reconciliation_btn'),
                onPressed: () => AppRouter.goToUpiReconciliation(context),
                icon: const Icon(Icons.qr_code_2_outlined, size: 18),
                label: const Text('Reconcile UPI UTRs & Settlements'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JournalCard extends StatelessWidget {
  const _JournalCard({
    required this.entry,
    required this.onTap,
  });

  final JournalEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey<String>('journal_card_${entry.voucherNo}'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${entry.voucherNo} • ${entry.sourceType.label}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    PaiseFormatter.format(entry.totalDebitsPaise),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                entry.description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountMovementCard extends StatelessWidget {
  const _AccountMovementCard({
    required this.movement,
    required this.onTap,
  });

  final AccountLedgerMovement movement;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = movement.entry;
    return Card(
      key: ValueKey<String>('movement_card_${entry.voucherNo}'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${entry.voucherNo} • ${entry.description}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      <String>[
                        if (movement.debitPaise > 0)
                          'Dr ${PaiseFormatter.format(movement.debitPaise)}',
                        if (movement.creditPaise > 0)
                          'Cr ${PaiseFormatter.format(movement.creditPaise)}',
                      ].join(' • '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                LedgerEngine.formatSignedPaise(movement.runningBalancePaise),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
