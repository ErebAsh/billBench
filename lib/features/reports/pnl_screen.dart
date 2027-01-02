// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/accounting/fy_rollover_service.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/services/import_export/accounting_export_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected Daily, Weekly & Monthly P&L + Cashflow screen (`Phase 132`).
class PnlScreen extends ConsumerStatefulWidget {
  const PnlScreen({super.key});

  @override
  ConsumerState<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends ConsumerState<PnlScreen> {
  PnlDatePreset _preset = PnlDatePreset.last7Days;
  PnlDateRange? _customRange;
  PnlPeriodGranularity _granularity = PnlPeriodGranularity.daily;

  PnlDateRange _activeRange() {
    final now = ref.read(appClockProvider).now();
    if (_preset == PnlDatePreset.custom && _customRange != null) {
      return _customRange!;
    }
    return PnlDateRange.forPreset(_preset, now);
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
      _preset = PnlDatePreset.custom;
      _customRange = PnlDateRange(
        startDate: picked.start,
        endDateInclusive: picked.end,
      );
    });
  }

  Future<void> _openCaExportSheet() async {
    final active = _activeRange();
    final reportRange = ReportDateRange(
      startDate: active.startDate,
      endDateInclusive: active.endDateInclusive,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (_) => AccountingExportSheet(range: reportRange),
    );
  }

  Future<void> _openFyClosingSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (_) => const FiscalYearClosingSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final summaryAsync = ref.watch(
      pnlReportProvider(
        PnlReportQuery(range: range, granularity: _granularity),
      ),
    );

    return AppShell(
      title: 'Profit & Loss + Cashflow',
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('pnl_fy_close_btn'),
          tooltip: 'Financial Year Closing',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.lock_clock_outlined),
          onPressed: () => unawaited(_openFyClosingSheet()),
        ),
        IconButton(
          key: const ValueKey<String>('pnl_ca_export_btn'),
          tooltip: 'CA Export (CSV / Tally XML)',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.file_download_outlined),
          onPressed: () => unawaited(_openCaExportSheet()),
        ),
      ],
      body: Column(
        children: <Widget>[
          _PnlFilterHeader(
            preset: _preset,
            range: range,
            granularity: _granularity,
            onSelectPreset: (PnlDatePreset next) {
              if (next == PnlDatePreset.custom) {
                _pickCustomRange();
                return;
              }
              setState(() => _preset = next);
            },
            onSelectGranularity: (PnlPeriodGranularity next) {
              setState(() => _granularity = next);
            },
          ),
          Expanded(
            child: summaryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to calculate P&L: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (PnlSummary summary) {
                final stmt = summary.statement;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _HeadlineProfitCard(statement: stmt),
                      if (stmt.uncostedRevenuePaise > 0) ...<Widget>[
                        const SizedBox(height: AppTokens.spaceSm),
                        _UncostedWarningBanner(
                          uncostedRevenuePaise: stmt.uncostedRevenuePaise,
                        ),
                      ],
                      const SizedBox(height: AppTokens.spaceMd),
                      _IncomeStatementCard(statement: stmt),
                      const SizedBox(height: AppTokens.spaceMd),
                      _CashflowCard(cashflow: stmt.cashflow),
                      if (stmt.expensesByCategory.isNotEmpty) ...<Widget>[
                        const SizedBox(height: AppTokens.spaceMd),
                        _ExpenseCategoryBreakdownCard(statement: stmt),
                      ],
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        '${summary.granularity.label} Breakdown (${summary.periods.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (summary.periods.isEmpty)
                        Card(
                          key: const ValueKey<String>('pnl_empty_card'),
                          child: Padding(
                            padding: const EdgeInsets.all(AppTokens.spaceLg),
                            child: Text(
                              'No sales, expenses, or cashflow activity recorded in this window.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                          ),
                        )
                      else
                        for (final bucket in summary.periods)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _PeriodPnlCard(bucket: bucket),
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

class _PnlFilterHeader extends StatelessWidget {
  const _PnlFilterHeader({
    required this.preset,
    required this.range,
    required this.granularity,
    required this.onSelectPreset,
    required this.onSelectGranularity,
  });

  final PnlDatePreset preset;
  final PnlDateRange range;
  final PnlPeriodGranularity granularity;
  final ValueChanged<PnlDatePreset> onSelectPreset;
  final ValueChanged<PnlPeriodGranularity> onSelectGranularity;

  @override
  Widget build(BuildContext context) {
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
            children: PnlDatePreset.values.map((p) {
              return ChoiceChip(
                key: ValueKey<String>('pnl_preset_${p.name}'),
                label: Text(p.label),
                selected: preset == p,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => onSelectPreset(p),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              for (final g in PnlPeriodGranularity.values)
                ChoiceChip(
                  key: ValueKey<String>('pnl_granularity_${g.name}'),
                  label: Text(g.label),
                  selected: granularity == g,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => onSelectGranularity(g),
                ),
              Text(
                caption,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeadlineProfitCard extends StatelessWidget {
  const _HeadlineProfitCard({required this.statement});

  final PnlStatement statement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profitable = statement.netProfitPaise >= 0;
    final profitColor = profitable ? AppColors.primary : AppColors.danger;

    return Container(
      key: const ValueKey<String>('pnl_headline_card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            color: AppColors.primary,
            child: Row(
              key: const ValueKey<String>('pnl_kpi_net_profit'),
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Net Profit / (Loss)',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.cream.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatSigned(statement.netProfitPaise),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: profitable
                              ? Colors.white
                              : const Color(0xFFFCA5A5),
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    'Net Margin ${statement.formatNetMarginPercent()}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.cream,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricBox(
                        key: const ValueKey<String>('pnl_kpi_gross_margin'),
                        label: 'Gross Profit',
                        value: _formatSigned(statement.grossProfitPaise),
                        subtitle:
                            'Gross Margin ${statement.formatGrossMarginPercent()}',
                        valueColor: statement.grossProfitPaise >= 0
                            ? AppColors.primary
                            : AppColors.danger,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: _MetricBox(
                        key: const ValueKey<String>('pnl_kpi_net_cashflow'),
                        label: 'Net Cashflow',
                        value: _formatSigned(statement.cashflow.netCashflowPaise),
                        subtitle:
                            'Cash ${_formatSigned(statement.cashflow.netCashDrawerFlowPaise)} • '
                            'Bank ${_formatSigned(statement.cashflow.netBankUpiFlowPaise)}',
                        valueColor: statement.cashflow.netCashflowPaise >= 0
                            ? AppColors.primary
                            : AppColors.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  '${statement.billCount} Final Bills • '
                  'Net Revenue ${PaiseFormatter.format(statement.netRevenuePaise)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: profitColor == AppColors.danger
                        ? AppColors.danger
                        : AppColors.textSecondary,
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

class _MetricBox extends StatelessWidget {
  const _MetricBox({
    required this.label,
    required this.value,
    required this.subtitle,
    this.valueColor,
    super.key,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: valueColor ?? AppColors.primary,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _UncostedWarningBanner extends StatelessWidget {
  const _UncostedWarningBanner({required this.uncostedRevenuePaise});

  final int uncostedRevenuePaise;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('pnl_uncosted_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Text(
        '${PaiseFormatter.format(uncostedRevenuePaise)} in sales come from items without purchase cost; set Cost Price in Products for exact COGS.',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.warning,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _IncomeStatementCard extends StatelessWidget {
  const _IncomeStatementCard({required this.statement});

  final PnlStatement statement;

  @override
  Widget build(BuildContext context) {
    final s = statement;
    return Card(
      key: const ValueKey<String>('pnl_income_statement_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Income Statement (P&L)',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            _LineItem(
              label: 'Gross Sales Subtotal',
              value: PaiseFormatter.format(s.grossSubtotalPaise),
            ),
            if (s.miscChargesPaise > 0)
              _LineItem(
                label: 'Carry-Bag / Misc Charges',
                value: '+${PaiseFormatter.format(s.miscChargesPaise)}',
              ),
            if (s.roundOffPaise != 0)
              _LineItem(
                label: 'Bill Round-Off',
                value: _formatSigned(s.roundOffPaise),
              ),
            _LineItem(
              label: 'Discounts Granted',
              value: '-${PaiseFormatter.format(s.discountsPaise)}',
              valueColor: AppColors.warning,
            ),
            _LineItem(
              label: 'Sales Returns (Credit Notes)',
              value: '-${PaiseFormatter.format(s.salesReturnsPaise)}',
              valueColor: AppColors.danger,
            ),
            const Divider(height: AppTokens.spaceMd),
            _LineItem(
              label: 'Net Revenue',
              value: _formatSigned(s.netRevenuePaise),
              bold: true,
            ),
            _LineItem(
              label: 'Cost of Goods Sold (Net of Returns)',
              value: '-${PaiseFormatter.format(s.netCogsPaise)}',
            ),
            _LineItem(
              label: 'Gross Margin (${s.formatGrossMarginPercent()})',
              value: _formatSigned(s.grossProfitPaise),
              bold: true,
              valueColor:
                  s.grossProfitPaise >= 0 ? AppColors.primary : AppColors.danger,
            ),
            const Divider(height: AppTokens.spaceMd),
            _LineItem(
              label: 'Operating Expenses',
              value: '-${PaiseFormatter.format(s.operatingExpensesPaise)}',
              valueColor: AppColors.danger,
            ),
            if (s.writeoffLossPaise > 0)
              _LineItem(
                label: 'Stock Write-Off / Wastage',
                value: '-${PaiseFormatter.format(s.writeoffLossPaise)}',
                valueColor: AppColors.danger,
              ),
            const Divider(height: AppTokens.spaceMd),
            _LineItem(
              label: 'Net Profit (${s.formatNetMarginPercent()})',
              value: _formatSigned(s.netProfitPaise),
              bold: true,
              valueColor:
                  s.netProfitPaise >= 0 ? AppColors.primary : AppColors.danger,
            ),
          ],
        ),
      ),
    );
  }
}

class _CashflowCard extends StatelessWidget {
  const _CashflowCard({required this.cashflow});

  final PnlCashflowSummary cashflow;

  @override
  Widget build(BuildContext context) {
    final c = cashflow;
    return Card(
      key: const ValueKey<String>('pnl_cashflow_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Cashflow Summary',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            _LineItem(
              label: 'Cash & UPI Sales Inflows',
              value:
                  '+${PaiseFormatter.format(c.cashSalesInflowPaise + c.upiSalesInflowPaise)}',
              valueColor: AppColors.primary,
            ),
            _LineItem(
              label: 'Khata Repayments Collected',
              value:
                  '+${PaiseFormatter.format(c.khataRepaymentsCashPaise + c.khataRepaymentsUpiPaise)}',
              valueColor: AppColors.primary,
            ),
            _LineItem(
              label: 'Cash & UPI Return Refunds',
              value:
                  '-${PaiseFormatter.format(c.cashRefundsOutflowPaise + c.upiRefundsOutflowPaise)}',
              valueColor: AppColors.danger,
            ),
            _LineItem(
              label: 'Operating Expense Outflows',
              value:
                  '-${PaiseFormatter.format(c.cashExpensesOutflowPaise + c.bankExpensesOutflowPaise)}',
              valueColor: AppColors.danger,
            ),
            _LineItem(
              label: 'Supplier Payments Outflows',
              value:
                  '-${PaiseFormatter.format(c.vendorCashPaymentsPaise + c.vendorBankUpiPaymentsPaise)}',
              valueColor: AppColors.danger,
            ),
            const Divider(height: AppTokens.spaceMd),
            _LineItem(
              label: 'Net Operating Cashflow',
              value: _formatSigned(c.netCashflowPaise),
              bold: true,
              valueColor:
                  c.netCashflowPaise >= 0 ? AppColors.primary : AppColors.warning,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseCategoryBreakdownCard extends StatelessWidget {
  const _ExpenseCategoryBreakdownCard({required this.statement});

  final PnlStatement statement;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Expenses by Category',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: statement.expensesByCategory.entries.map((entry) {
                return Chip(
                  label: Text(
                    '${entry.key.displayLabel}: ${PaiseFormatter.format(entry.value)}',
                  ),
                  backgroundColor: AppColors.surfaceMuted,
                  side: const BorderSide(color: AppColors.borderSubtle),
                );
              }).toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodPnlCard extends StatelessWidget {
  const _PeriodPnlCard({required this.bucket});

  final PnlPeriodBucket bucket;

  @override
  Widget build(BuildContext context) {
    final s = bucket.statement;
    final theme = Theme.of(context);
    final profitColor =
        s.netProfitPaise >= 0 ? AppColors.primary : AppColors.danger;

    return Card(
      key: ValueKey<String>('pnl_period_card_${bucket.periodKey}'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  bucket.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Net ${_formatSigned(s.netProfitPaise)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: profitColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Rev ${PaiseFormatter.format(s.netRevenuePaise)} • '
              'COGS ${PaiseFormatter.format(s.netCogsPaise)} • '
              'Exp ${PaiseFormatter.format(s.totalExpensesAndLossesPaise)} • '
              'Cashflow ${_formatSigned(s.cashflow.netCashflowPaise)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineItem extends StatelessWidget {
  const _LineItem({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

String _formatSigned(int paise) {
  if (paise < 0) return '-${PaiseFormatter.format(-paise)}';
  return PaiseFormatter.format(paise);
}

/// Modal sheet letting Owners/Managers export CA-ready Excel-safe CSV or
/// Tally XML packs for any [ReportDateRange] (`Phase 133`).
class AccountingExportSheet extends ConsumerStatefulWidget {
  const AccountingExportSheet({required this.range, super.key});

  final ReportDateRange range;

  @override
  ConsumerState<AccountingExportSheet> createState() =>
      _AccountingExportSheetState();
}

class _AccountingExportSheetState extends ConsumerState<AccountingExportSheet> {
  AccountingExportFormat _format = AccountingExportFormat.excelSafeCsv;
  AccountingExportKind _kind = AccountingExportKind.fullBundle;
  bool _exporting = false;
  String? _statusText;

  Future<void> _runExport() async {
    setState(() {
      _exporting = true;
      _statusText = null;
    });
    try {
      final actor = ref.read(effectiveStaffActorProvider);
      final output = await ref
          .read(accountingExportServiceProvider)
          .generateExport(
            range: widget.range,
            format: _format,
            kind: _kind,
            actor: actor.id > 0 ? actor : null,
          );
      await ref.read(lowStockShareProvider)(output.content);
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusText =
            'Exported ${output.filename} (${output.recordCount} records)';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusText = 'Export failed: $err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        AppTokens.screenMargin + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        key: const ValueKey<String>('accounting_export_sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'CA-Ready Accounting Export',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            'Period: ${widget.range.startPrefix} to '
            '${AppDates.formatBusinessDate(widget.range.endDateInclusive)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Text(
            'Format',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceXs,
            children: AccountingExportFormat.values.map((f) {
              return ChoiceChip(
                key: ValueKey<String>('export_fmt_${f.name}'),
                label: Text(f.label),
                selected: _format == f,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => setState(() => _format = f),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Text(
            'Register',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            children: AccountingExportKind.values.map((k) {
              return ChoiceChip(
                key: ValueKey<String>('export_kind_${k.name}'),
                label: Text(k.label),
                selected: _kind == k,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => setState(() => _kind = k),
              );
            }).toList(growable: false),
          ),
          if (_statusText != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              _statusText!,
              key: const ValueKey<String>('accounting_export_status'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceLg),
          FilledButton.icon(
            key: const ValueKey<String>('accounting_export_share_btn'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, AppTokens.minTouchTarget),
            ),
            onPressed: _exporting ? null : () => unawaited(_runExport()),
            icon: const Icon(Icons.ios_share_outlined),
            label: Text(_exporting ? 'Preparing...' : 'Export & Share'),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet to preview, seal, and roll over an Indian Financial Year (`Phase 134`).
class FiscalYearClosingSheet extends ConsumerStatefulWidget {
  const FiscalYearClosingSheet({super.key});

  @override
  ConsumerState<FiscalYearClosingSheet> createState() =>
      _FiscalYearClosingSheetState();
}

class _FiscalYearClosingSheetState
    extends ConsumerState<FiscalYearClosingSheet> {
  late final TextEditingController _notesController;
  late List<FiscalYearPeriod> _candidatePeriods;
  late FiscalYearPeriod _selectedPeriod;

  FyClosingPreview? _preview;
  bool _loadingPreview = true;
  bool _closing = false;
  String? _statusText;
  String? _verifiedSealMessage;

  @override
  void initState() {
    super.initState();
    _notesController = TextEditingController();
    final now = ref.read(appClockProvider).now();
    final currentFy = FiscalYearPeriod.forDate(now);
    final prevFy = FiscalYearPeriod.indianFy(currentFy.startDate.year - 1);
    _candidatePeriods = <FiscalYearPeriod>[prevFy, currentFy];
    _selectedPeriod = prevFy;
    unawaited(_loadPreview());
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadPreview({bool clearStatus = true}) async {
    setState(() {
      _loadingPreview = true;
      if (clearStatus) {
        _statusText = null;
      }
    });
    try {
      final preview = await ref
          .read(fyRolloverServiceProvider)
          .previewClosing(_selectedPeriod);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loadingPreview = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loadingPreview = false;
        _statusText = 'Failed to load FY preview: $err';
      });
    }
  }

  Future<void> _runCloseFy() async {
    final preview = _preview;
    if (preview == null || preview.alreadyClosed || _closing) return;
    setState(() {
      _closing = true;
      _statusText = null;
    });
    try {
      final actor = ref.read(effectiveStaffActorProvider);
      final res = await ref.read(fyRolloverServiceProvider).closeFiscalYear(
            _selectedPeriod,
            actor: actor.id > 0 ? actor : null,
            notes: _notesController.text,
          );
      if (!mounted) return;
      _notesController.clear();
      setState(() {
        _closing = false;
        _statusText =
            'Closed ${res.closing.fyLabel}. Rolled forward ${res.openingBalances.length} '
            'opening balances to ${res.closing.nextStartDate}.';
      });
      await _loadPreview(clearStatus: false);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _closing = false;
        _statusText = '$err';
      });
    }
  }

  Future<void> _verifySnapshot(FiscalYearClosingRow row) async {
    final ok = await ref
        .read(fyRolloverServiceProvider)
        .verifyArchivedSnapshotHash(row.id);
    if (!mounted) return;
    setState(() {
      _verifiedSealMessage = ok
          ? '${row.fyLabel} SHA-256 seal verified.'
          : '${row.fyLabel} SHA-256 seal mismatch!';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final closedAsync = ref.watch(closedFiscalYearsProvider);
    final preview = _preview;
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.spaceLg,
          AppTokens.spaceLg,
          AppTokens.spaceLg,
          AppTokens.spaceLg + viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Financial Year Closing & Rollover',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Lock period snapshot with SHA-256 seal and carry forward verified '
              'Customer Khata, Vendor Payables, Cash, and Bank/UPI opening balances.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: _candidatePeriods.map((p) {
                final selected = p.fyLabel == _selectedPeriod.fyLabel;
                return ChoiceChip(
                  key: ValueKey<String>('fy_period_${p.fyLabel}'),
                  label: Text(p.fyLabel),
                  selected: selected,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) {
                    if (selected) return;
                    setState(() => _selectedPeriod = p);
                    unawaited(_loadPreview());
                  },
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            if (_loadingPreview)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppTokens.spaceLg),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (preview != null) ...<Widget>[
              Container(
                key: const ValueKey<String>('fy_preview_card'),
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '${preview.period.startPrefix} to ${preview.period.endPrefix} '
                      '-> ${preview.period.nextFyLabel}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    _FyMetricRow(
                      label: 'Net Profit',
                      value: PaiseFormatter.format(
                        preview.statement.netProfitPaise,
                      ),
                    ),
                    _FyMetricRow(
                      label: 'Closing Cash in Hand',
                      value: PaiseFormatter.format(preview.closingCashPaise),
                    ),
                    _FyMetricRow(
                      label: 'Closing Bank / UPI',
                      value: PaiseFormatter.format(preview.closingBankUpiPaise),
                    ),
                    _FyMetricRow(
                      label:
                          'Khata Carry-Forward (${preview.customerBalances.length})',
                      value: PaiseFormatter.format(preview.closingKhataPaise),
                    ),
                    _FyMetricRow(
                      label:
                          'Vendor Payables (${preview.vendorBalances.length})',
                      value: PaiseFormatter.format(
                        preview.closingPayablesPaise,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              TextField(
                key: const ValueKey<String>('fy_closing_notes_field'),
                controller: _notesController,
                enabled: !preview.alreadyClosed && !_closing,
                decoration: const InputDecoration(
                  labelText: 'Closing notes (optional)',
                  hintText: 'CA verified year-end stock & balances',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              FilledButton.icon(
                key: const ValueKey<String>('fy_close_submit_btn'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                ),
                onPressed:
                    preview.alreadyClosed || _closing ? null : _runCloseFy,
                icon: Icon(
                  preview.alreadyClosed
                      ? Icons.verified_outlined
                      : Icons.lock_outline,
                ),
                label: Text(
                  preview.alreadyClosed
                      ? '${preview.period.fyLabel} Already Closed'
                      : _closing
                          ? 'Closing & Sealing...'
                          : 'Close ${preview.period.fyLabel} & Roll Over',
                ),
              ),
            ],
            if (_statusText != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _statusText!,
                key: const ValueKey<String>('fy_closing_status'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              'Archived Closed Years',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (_verifiedSealMessage != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                _verifiedSealMessage!,
                key: const ValueKey<String>('fy_seal_verify_status'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceXs),
            closedAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (err, _) => Text('Error: $err'),
              data: (List<FiscalYearClosingRow> rows) {
                if (rows.isEmpty) {
                  return Text(
                    'No fiscal years closed yet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  );
                }
                return Column(
                  children: rows.map((row) {
                    return Card(
                      key: ValueKey<String>('fy_closed_row_${row.id}'),
                      margin: const EdgeInsets.only(bottom: AppTokens.spaceXs),
                      child: ListTile(
                        title: Text(
                          '${row.fyLabel} (${row.startDate} to ${row.endDate})',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          'Profit ${PaiseFormatter.format(row.netProfitPaise)} • '
                          'Khata ${PaiseFormatter.format(row.closingKhataPaise)} • '
                          'Seal ${row.snapshotSha256.substring(0, 12)}...',
                        ),
                        trailing: TextButton(
                          key: ValueKey<String>('fy_verify_seal_${row.id}'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              AppTokens.minTouchTarget,
                              AppTokens.minTouchTarget,
                            ),
                          ),
                          onPressed: () => unawaited(_verifySnapshot(row)),
                          child: const Text('Verify'),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _FyMetricRow extends StatelessWidget {
  const _FyMetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
