// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/kpi_card.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/features/reports/margin_report_view.dart';
import 'package:billbench/features/reports/widgets/daily_closing_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN-locked sales report and tender breakdown screen (`F16`, Screen 11).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({
    this.onDailyClosingTap,
    super.key,
  });

  final VoidCallback? onDailyClosingTap;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;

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

  Future<void> _handleDailyClosingTap() async {
    if (widget.onDailyClosingTap != null) {
      widget.onDailyClosingTap!();
      return;
    }
    final range = _activeRange();
    final targetDate = range.startDate == range.endDateInclusive
        ? range.startPrefix
        : ref.read(appClockProvider).todayBusinessDate();
    final saved = await DailyClosingSheet.show(
      context,
      businessDate: targetDate,
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Daily closing saved for ${saved.businessDate} '
          '(Expected ${PaiseFormatter.format(saved.expectedCashPaise)}, '
          'Counted ${PaiseFormatter.format(saved.countedCashPaise)}).',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final reportAsync = ref.watch(salesReportProvider(range));
    final l10n = context.l10n;

    return AppShell(
      title: l10n.reportsTitle,
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('reports_bills_archive_btn'),
          tooltip: '100k Bills Archive',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.history_edu_outlined),
          onPressed: () => AppRouter.goToBillsArchive(context),
        ),
        IconButton(
          key: const ValueKey<String>('reports_gst_summary_btn'),
          tooltip: l10n.gstrSummaryTitle,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.receipt_long_outlined),
          onPressed: () => AppRouter.goToGstrSummary(context),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: TextButton.icon(
            key: const ValueKey<String>('reports_daily_closing_btn'),
            onPressed: _handleDailyClosingTap,
            icon: const Icon(Icons.point_of_sale_outlined, size: 18),
            label: Text(l10n.reportsDailyClosingBtn),
          ),
        ),
      ],
      body: Column(
        children: <Widget>[
          _PresetFilterBar(
            selected: _selectedPreset,
            range: range,
            onSelectPreset: (ReportPreset preset) {
              if (preset == ReportPreset.custom) {
                _pickCustomRange();
                return;
              }
              setState(() {
                _selectedPreset = preset;
              });
            },
          ),
          Expanded(
            child: reportAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to load sales report: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (SalesReportSummary summary) => _ReportsBody(
                summary: summary,
                onOpenBill: (int billId) => AppRouter.goToBillDetail(
                  context,
                  args: BillDetailArgs(billId: billId),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetFilterBar extends StatelessWidget {
  const _PresetFilterBar({
    required this.selected,
    required this.range,
    required this.onSelectPreset,
  });

  final ReportPreset selected;
  final ReportDateRange range;
  final ValueChanged<ReportPreset> onSelectPreset;

  String _rangeCaption() {
    final startLabel = AppDates.formatDisplayDate(range.startDate);
    if (range.startDate == range.endDateInclusive) {
      return startLabel;
    }
    return '$startLabel – ${AppDates.formatDisplayDate(range.endDateInclusive)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = <({ReportPreset preset, String label})>[
      (preset: ReportPreset.today, label: l10n.reportsPresetToday),
      (preset: ReportPreset.yesterday, label: l10n.reportsPresetYesterday),
      (preset: ReportPreset.last7Days, label: l10n.reportsPreset7D),
      (preset: ReportPreset.custom, label: l10n.reportsPresetCustom),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.spaceMd,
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
            children: items.map((item) {
              final isSelected = selected == item.preset;
              return ChoiceChip(
                key: ValueKey<String>('report_preset_${item.preset.name}'),
                label: Text(item.label),
                selected: isSelected,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => onSelectPreset(item.preset),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            _rangeCaption(),
            key: const ValueKey<String>('report_range_caption'),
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

class _ReportsBody extends StatelessWidget {
  const _ReportsBody({
    required this.summary,
    required this.onOpenBill,
  });

  final SalesReportSummary summary;
  final ValueChanged<int> onOpenBill;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final cancelledSuffix = summary.cancelledBillCount > 0
        ? ' • ${summary.cancelledBillCount} Cancelled (${PaiseFormatter.format(summary.cancelledTotalPaise)})'
        : ' • 0 Cancelled';

    return ListView(
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      children: <Widget>[
        KpiCard(
          key: const ValueKey<String>('report_net_sales_card'),
          label: l10n.reportsNetFinalizedSales,
          value: PaiseFormatter.format(summary.finalSalesPaise),
          subtitle: '${summary.finalBillCount} Final Bills$cancelledSuffix',
          tone: KpiCardTone.positive,
        ),
        const SizedBox(height: AppTokens.cardGap),
        _SectionCard(
          title: l10n.reportsByTenderMethod,
          child: Column(
            children: <Widget>[
              _KeyValueRow(
                label: l10n.reportsTenderCash,
                value: PaiseFormatter.format(summary.cashPaise),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              _KeyValueRow(
                label: l10n.reportsTenderUpi,
                value: PaiseFormatter.format(summary.upiPaise),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              _KeyValueRow(
                label: l10n.reportsTenderKhata,
                value: PaiseFormatter.format(summary.khataPaise),
              ),
              if (summary.totalKhataRepaymentsPaise > 0) ...<Widget>[
                const Divider(height: AppTokens.spaceLg),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Khata Repayments Collected',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                if (summary.khataRepaymentsCashPaise > 0)
                  _KeyValueRow(
                    label: 'Repayments (Cash)',
                    value: PaiseFormatter.format(
                      summary.khataRepaymentsCashPaise,
                    ),
                  ),
                if (summary.khataRepaymentsUpiPaise > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AppTokens.spaceXs),
                    child: _KeyValueRow(
                      label: 'Repayments (UPI)',
                      value: PaiseFormatter.format(
                        summary.khataRepaymentsUpiPaise,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTokens.cardGap),
        MarginReportView(summary: summary.marginSummary),
        const SizedBox(height: AppTokens.cardGap),
        _SectionCard(
          title: l10n.reportsTopItemsSold,
          child: summary.topItems.isEmpty
              ? Text(
                  l10n.reportsNoFinalizedSales,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                )
              : Column(
                  children: List<Widget>.generate(summary.topItems.length, (
                    int idx,
                  ) {
                    final item = summary.topItems[idx];
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: idx == summary.topItems.length - 1
                            ? 0
                            : AppTokens.spaceSm,
                      ),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${idx + 1}.',
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppTokens.spaceSm),
                          Text(
                            QuantityFormatter.format(item.totalQty, item.unit),
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: AppTokens.spaceMd),
                          Text(
                            PaiseFormatter.format(item.totalPaise),
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
        ),
        const SizedBox(height: AppTokens.cardGap),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('reports_shift_handover_btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => AppRouter.goToShiftHandover(context),
                icon: const Icon(
                  Icons.published_with_changes_outlined,
                  size: 18,
                ),
                label: const Text(
                  'Shifts',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.spaceXs),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('reports_staff_reports_btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => AppRouter.goToStaffReports(context),
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: const Text(
                  'Staff',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.spaceXs),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('reports_audit_log_btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => AppRouter.goToAuditLog(context),
                icon: const Icon(Icons.policy_outlined, size: 18),
                label: const Text(
                  'Audit',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceXs),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('reports_expenses_btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => AppRouter.goToExpenses(context),
                icon: const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 18,
                ),
                label: const Text(
                  'Expenses',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.spaceXs),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('reports_cash_bank_btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => AppRouter.goToCashBankBook(context),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text(
                  'Cash/Bank Book',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceXs),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('reports_pnl_btn'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, AppTokens.minTouchTarget),
            ),
            onPressed: () => AppRouter.goToPnl(context),
            icon: const Icon(Icons.assessment_outlined, size: 18),
            label: const Text('Profit & Loss + Cashflow'),
          ),
        ),
        const SizedBox(height: AppTokens.cardGap),
        _SectionCard(
          title: l10n.reportsBillsInPeriod,
          child: summary.bills.isEmpty
              ? Text(
                  l10n.reportsNoBillsRecorded,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                )
              : Column(
                  children: summary.bills.map((ReportBillEntry entry) {
                    return InkWell(
                      onTap: () => onOpenBill(entry.id),
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppTokens.minTouchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppTokens.spaceSm,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Text(
                                        entry.billNo,
                                        style: textTheme.bodyMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (entry.isCancelled) ...<Widget>[
                                        const SizedBox(width: AppTokens.spaceSm),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.dangerSoft,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: AppColors.dangerBorder,
                                            ),
                                          ),
                                          child: const Text(
                                            'CANCELLED',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (entry.customerName != null)
                                    Text(
                                      entry.customerName!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              PaiseFormatter.format(entry.totalPaise),
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: entry.isCancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: entry.isCancelled
                                    ? AppColors.textSecondary
                                    : AppColors.textPrimary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(growable: false),
                ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            child,
          ],
        ),
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Text(
          value,
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}
