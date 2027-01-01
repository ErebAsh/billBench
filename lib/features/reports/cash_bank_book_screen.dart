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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) {
        final theme = Theme.of(ctx);
        return Container(
          key: const ValueKey<String>('cash_bank_journal_dialog'),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.spaceLg,
            12,
            AppTokens.spaceLg,
            AppTokens.spaceLg,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    children: <Widget>[
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.cream.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.menu_book_rounded,
                          color: AppColors.primary,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm + 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${entry.voucherNo} • ${entry.sourceType.label}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                            Text(
                              entry.entryTimestamp,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceSm + 2),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      entry.description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.bodyText,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  for (final line in entry.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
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
                                    color: AppColors.primary,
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
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: line.isDebit
                                  ? AppColors.cream.withValues(alpha: 0.7)
                                  : AppColors.warningSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              line.isDebit
                                  ? 'Dr ${PaiseFormatter.format(line.debitPaise)}'
                                  : 'Cr ${PaiseFormatter.format(line.creditPaise)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: line.isDebit
                                    ? AppColors.primary
                                    : AppColors.warning,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(
                    height: AppTokens.spaceMd,
                    color: AppColors.borderSubtle,
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      Text(
                        'Total Dr: ${PaiseFormatter.format(entry.totalDebitsPaise)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      Text(
                        'Total Cr: ${PaiseFormatter.format(entry.totalCreditsPaise)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.warning,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                  SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: FilledButton(
                      key: const ValueKey<String>('journal_dialog_close_btn'),
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Close',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.spaceMd,
                    AppTokens.screenMargin,
                    AppTokens.spaceXl,
                  ),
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
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: LedgerBookFilter.values.map((f) {
                            final selected = _bookFilter == f;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Material(
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.surface,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusPill,
                                ),
                                child: InkWell(
                                  key: ValueKey<String>(
                                    'book_filter_${f.name}',
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusPill,
                                  ),
                                  onTap: () =>
                                      setState(() => _bookFilter = f),
                                  child: Container(
                                    height: 40,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        AppTokens.radiusPill,
                                      ),
                                      border: Border.all(
                                        color: selected
                                            ? AppColors.primary
                                            : AppColors.borderSubtle,
                                      ),
                                    ),
                                    child: Text(
                                      f.label,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? Colors.white
                                            : AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(growable: false),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              selectedAccount == null
                                  ? 'Double-Entry Journals (${summary.entries.length})'
                                  : '${_bookFilter.label} Entries (${movements.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (selectedAccount == null && summary.entries.isEmpty ||
                          selectedAccount != null && movements.isEmpty)
                        Container(
                          key: const ValueKey<String>('cash_bank_empty_card'),
                          padding: const EdgeInsets.all(AppTokens.spaceLg),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.borderSubtle),
                          ),
                          child: Text(
                            'No ledger postings recorded in this range.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textSecondary),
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
        AppTokens.spaceSm + 2,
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
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: presets.map((item) {
                final active = selected == item.preset;
                return Expanded(
                  child: Material(
                    color: active ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      key: ValueKey<String>('book_preset_${item.preset.name}'),
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => onSelectPreset(item.preset),
                      child: Container(
                        height: 38,
                        alignment: Alignment.center,
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? Colors.white
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              const Icon(
                Icons.calendar_today_outlined,
                size: 13,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                caption,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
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
    final toneColor = balanced ? AppColors.success : AppColors.danger;
    final bgColor = balanced ? AppColors.successSoft : AppColors.dangerSoft;
    final borderColor =
        balanced ? AppColors.successBorder : AppColors.dangerBorder;

    return Container(
      key: const ValueKey<String>('trial_balance_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: toneColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              balanced ? Icons.verified_outlined : Icons.error_outline,
              color: toneColor,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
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
                const SizedBox(height: 2),
                Text(
                  'Debits ${PaiseFormatter.format(summary.totalDebitsPaise)} • '
                  'Credits ${PaiseFormatter.format(summary.totalCreditsPaise)} • '
                  'Variance ${PaiseFormatter.format(summary.trialBalanceVariancePaise.abs())}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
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
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppTokens.spaceSm,
      crossAxisSpacing: AppTokens.spaceSm,
      childAspectRatio: 2.05,
      children: <Widget>[
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_cash'),
          label: 'Cash in Hand',
          icon: Icons.payments_outlined,
          balancePaise: summary.cashBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_bank_upi'),
          label: 'Bank / UPI',
          icon: Icons.account_balance_outlined,
          balancePaise: summary.bankUpiBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_khata'),
          label: 'Receivables (Khata)',
          icon: Icons.call_received_rounded,
          balancePaise: summary.receivablesBalancePaise,
          normalCredit: false,
        ),
        _ControlAccountTile(
          key: const ValueKey<String>('book_bal_payables'),
          label: 'Payables (Vendors)',
          icon: Icons.call_made_rounded,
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
    required this.icon,
    required this.balancePaise,
    required this.normalCredit,
    super.key,
  });

  final String label;
  final IconData icon;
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
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              LedgerEngine.formatSignedPaise(balancePaise),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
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

    return Container(
      key: const ValueKey<String>('cash_bank_recon_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.compare_arrows_rounded,
                  size: 17,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bank / UPI & Drawer Reconciliation',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          TextField(
            key: const ValueKey<String>('recon_bank_statement_input'),
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
            decoration: const InputDecoration(
              labelText: 'Bank / UPI Statement Net Inflow (₹)',
              prefixText: '₹ ',
              hintText: 'Enter settled UPI/bank figure to compare',
            ),
            onChanged: onStatementChanged,
          ),
          if (bankDiff != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color:
                    bankDiff == 0 ? AppColors.successSoft : AppColors.warningSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: bankDiff == 0
                      ? AppColors.successBorder
                      : AppColors.warningBorder,
                ),
              ),
              child: Text(
                bankDiff == 0
                    ? 'Bank / UPI Reconciled (₹0.00 difference)'
                    : 'Bank / UPI Diff: ${LedgerEngine.formatSignedPaise(bankDiff)}',
                key: const ValueKey<String>('recon_bank_diff_text'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: bankDiff == 0 ? AppColors.success : AppColors.warning,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
          if (summary.latestClosingCountedCashPaise != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Latest Day Closing (${summary.latestClosingDate}): '
              'Counted ${PaiseFormatter.format(summary.latestClosingCountedCashPaise!)} • '
              'vs Book Cash ${LedgerEngine.formatSignedPaise(summary.cashBalancePaise)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm + 2),
          SizedBox(
            height: AppTokens.minTouchTarget,
            child: FilledButton.tonalIcon(
              key: const ValueKey<String>('open_upi_reconciliation_btn'),
              onPressed: () => AppRouter.goToUpiReconciliation(context),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.cream.withValues(alpha: 0.75),
                foregroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.qr_code_2_outlined, size: 18),
              label: const Text(
                'Reconcile UPI UTRs & Settlements',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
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
    return Material(
      key: ValueKey<String>('journal_card_${entry.voucherNo}'),
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.receipt_outlined,
                  color: AppColors.primary,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${entry.voucherNo} • ${entry.sourceType.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                PaiseFormatter.format(entry.totalDebitsPaise),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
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
    return Material(
      key: ValueKey<String>('movement_card_${entry.voucherNo}'),
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${entry.voucherNo} • ${entry.description}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      <String>[
                        if (movement.debitPaise > 0)
                          'Dr ${PaiseFormatter.format(movement.debitPaise)}',
                        if (movement.creditPaise > 0)
                          'Cr ${PaiseFormatter.format(movement.creditPaise)}',
                      ].join(' • '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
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
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
