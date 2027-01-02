// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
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
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.reportsTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                fontSize: 20,
                height: 1.15,
              ),
            ),
            Text(
              'Sales Report',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.15,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('reports_bills_archive_btn'),
            tooltip: '100k Bills Archive',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(
              Icons.history_edu_outlined,
              color: AppColors.primary,
              size: 23,
            ),
            onPressed: () => AppRouter.goToBillsArchive(context),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceXs),
            child: IconButton(
              key: const ValueKey<String>('reports_gst_summary_btn'),
              tooltip: l10n.gstrSummaryTitle,
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              icon: const Icon(
                Icons.receipt_long_outlined,
                color: AppColors.primary,
                size: 23,
              ),
              onPressed: () => AppRouter.goToGstrSummary(context),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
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
                loading: () => const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
                error: (Object err, StackTrace _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.screenMargin),
                    child: Container(
                      padding: const EdgeInsets.all(AppTokens.spaceLg),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                        border: Border.all(color: AppColors.dangerBorder),
                      ),
                      child: Text(
                        'Unable to load sales report: $err',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
                data: (SalesReportSummary summary) => AnimatedSwitcher(
                  duration: AppTokens.motionMedium,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeIn,
                  child: _ReportsBody(
                    key: ValueKey<String>(
                      '${_selectedPreset.name}_${range.startPrefix}_${range.endExclusivePrefix}',
                    ),
                    summary: summary,
                    onDailyClosingTap: _handleDailyClosingTap,
                    onOpenBill: (int billId) => AppRouter.goToBillDetail(
                      context,
                      args: BillDetailArgs(billId: billId),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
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
    final textTheme = Theme.of(context).textTheme;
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
        AppTokens.spaceXs,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: items.map((item) {
                final isSelected = selected == item.preset;
                return Padding(
                  padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                  child: _PresetPill(
                    key: ValueKey<String>('report_preset_${item.preset.name}'),
                    label: item.label,
                    selected: isSelected,
                    onTap: () => onSelectPreset(item.preset),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              const Icon(
                Icons.calendar_today_outlined,
                size: 14,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _rangeCaption(),
                  key: const ValueKey<String>('report_range_caption'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PresetPill extends StatelessWidget {
  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: AnimatedContainer(
          duration: AppTokens.motionFast,
          curve: Curves.easeOut,
          constraints: const BoxConstraints(
            minHeight: AppTokens.minTouchTarget,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: selected ? AppTokens.spaceMd + 2 : AppTokens.spaceLg,
            vertical: AppTokens.spaceSm,
          ),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected) ...<Widget>[
                const Icon(
                  Icons.check_rounded,
                  size: 15,
                  color: AppColors.textOnAccent,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? AppColors.textOnAccent
                          : AppColors.bodyText,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportsBody extends StatelessWidget {
  const _ReportsBody({
    required this.summary,
    required this.onDailyClosingTap,
    required this.onOpenBill,
    super.key,
  });

  final SalesReportSummary summary;
  final VoidCallback onDailyClosingTap;
  final ValueChanged<int> onOpenBill;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final cancelledSuffix = summary.cancelledBillCount > 0
        ? ' • ${summary.cancelledBillCount} Cancelled (${PaiseFormatter.format(summary.cancelledTotalPaise)})'
        : ' • 0 Cancelled';

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AppTokens.motionMedium,
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double value, Widget? child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: child,
          ),
        );
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.spaceSm + 2),
            child: Text(
              'Quick Actions',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                fontSize: 15.5,
              ),
            ),
          ),
          _QuickActionsGrid(
            items: <_QuickActionItem>[
              _QuickActionItem(
                key: const ValueKey<String>('reports_daily_closing_btn'),
                title: l10n.reportsDailyClosingBtn,
                icon: Icons.receipt_long_outlined,
                onTap: onDailyClosingTap,
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_shift_handover_btn'),
                title: 'Shifts',
                icon: Icons.swap_horiz_rounded,
                onTap: () => AppRouter.goToShiftHandover(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_expenses_btn'),
                title: 'Expenses',
                icon: Icons.account_balance_wallet_outlined,
                onTap: () => AppRouter.goToExpenses(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_cash_bank_btn'),
                title: 'Cash/Bank Book',
                icon: Icons.menu_book_outlined,
                onTap: () => AppRouter.goToCashBankBook(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_upi_reconcile_btn'),
                title: 'UPI Book',
                icon: Icons.qr_code_2_outlined,
                onTap: () => AppRouter.goToUpiReconciliation(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_staff_reports_btn'),
                title: 'Staff',
                icon: Icons.badge_outlined,
                onTap: () => AppRouter.goToStaffReports(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_audit_log_btn'),
                title: 'Audit',
                icon: Icons.policy_outlined,
                onTap: () => AppRouter.goToAuditLog(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_reorder_planner_btn'),
                title: 'Reorder',
                icon: Icons.auto_graph_rounded,
                onTap: () => AppRouter.goToReorderPlanner(context),
              ),
              _QuickActionItem(
                key: const ValueKey<String>('reports_multi_branch_btn'),
                title: 'Branches',
                icon: Icons.store_mall_directory_outlined,
                onTap: () => AppRouter.goToMultiBranchDashboard(context),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.cardGap),
          _HeroNetSalesCard(
            key: const ValueKey<String>('report_net_sales_card'),
            label: l10n.reportsNetFinalizedSales,
            amount: PaiseFormatter.format(summary.finalSalesPaise),
            subtitle: '${summary.finalBillCount} Final Bills$cancelledSuffix',
            cashPaise: summary.cashPaise,
            upiPaise: summary.upiPaise,
            khataPaise: summary.khataPaise,
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SectionCard(
            title: l10n.reportsTopItemsSold,
            icon: Icons.check_circle_outline_rounded,
            trailing: summary.topItems.isEmpty
                ? null
                : _CountBadge(label: '${summary.topItems.length}'),
            child: summary.topItems.isEmpty
                ? _EmptySectionState(
                    icon: Icons.shopping_bag_outlined,
                    message: l10n.reportsNoFinalizedSales,
                  )
                : Column(
                    children: List<Widget>.generate(summary.topItems.length, (
                      int idx,
                    ) {
                      final item = summary.topItems[idx];
                      final isLast = idx == summary.topItems.length - 1;
                      final rankBg = switch (idx) {
                        0 => const Color(0xFFFDE68A),
                        1 => const Color(0xFFE5EAE2),
                        _ => const Color(0xFFEEE4D3),
                      };
                      final rankFg = switch (idx) {
                        0 => const Color(0xFF92400E),
                        1 => AppColors.primary,
                        _ => const Color(0xFF6B5335),
                      };

                      return Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppTokens.spaceSm,
                            ),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: rankBg,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${idx + 1}',
                                    style: textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                      color: rankFg,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppTokens.spaceSm + 2),
                                _TopItemThumbnail(
                                  imagePath: item.imagePath,
                                  fallbackIcon: _itemIcon(item.unit.name),
                                ),
                                const SizedBox(width: AppTokens.spaceSm + 2),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                      color: AppColors.bodyText,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppTokens.spaceXs),
                                Text(
                                  QuantityFormatter.format(
                                    item.totalQty,
                                    item.unit,
                                  ),
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: AppTokens.spaceSm + 2),
                                Text(
                                  PaiseFormatter.format(item.totalPaise),
                                  style: textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: AppColors.primary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isLast) const Divider(height: 1),
                        ],
                      );
                    }),
                  ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _TenderBreakdownCard(
            title: l10n.reportsByTenderMethod,
            summary: summary,
          ),
          const SizedBox(height: AppTokens.cardGap),
          MarginReportView(summary: summary.marginSummary),
          const SizedBox(height: AppTokens.spaceLg),
          _FeaturedPnlTile(
            key: const ValueKey<String>('reports_pnl_btn'),
            title: 'Profit & Loss + Cashflow',
            icon: Icons.assessment_outlined,
            onTap: () => AppRouter.goToPnl(context),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          _SectionCard(
            title: l10n.reportsBillsInPeriod,
            trailing: InkWell(
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              onTap: () => AppRouter.goToBillsArchive(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'View All',
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondary,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppColors.secondary,
                    ),
                  ],
                ),
              ),
            ),
            child: summary.bills.isEmpty
                ? _EmptySectionState(
                    icon: Icons.receipt_outlined,
                    message: l10n.reportsNoBillsRecorded,
                  )
                : Column(
                    children: List<Widget>.generate(summary.bills.length, (
                      int idx,
                    ) {
                      final entry = summary.bills[idx];
                      final isLast = idx == summary.bills.length - 1;
                      return Column(
                        children: <Widget>[
                          InkWell(
                            onTap: () => onOpenBill(entry.id),
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusSm),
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          entry.billNo,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodyLarge?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                        if (entry.customerName != null)
                                          Text(
                                            entry.customerName!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.bodySmall
                                                ?.copyWith(
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (entry.isCancelled) ...<Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.dangerSoft,
                                        borderRadius: BorderRadius.circular(
                                          AppTokens.radiusPill,
                                        ),
                                      ),
                                      child: const Text(
                                        'Cancelled',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.danger,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppTokens.spaceSm),
                                  ],
                                  Text(
                                    PaiseFormatter.format(entry.totalPaise),
                                    style: textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      decoration: entry.isCancelled
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: entry.isCancelled
                                          ? AppColors.textSecondary
                                          : AppColors.primary,
                                      fontFeatures: const <FontFeature>[
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: AppColors.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (!isLast) const Divider(height: 1),
                        ],
                      );
                    }),
                  ),
          ),
        ],
      ),
    );
  }

  IconData _itemIcon(String unitName) {
    return switch (unitName) {
      'kg' || 'g' => Icons.rice_bowl_outlined,
      'litre' || 'ml' => Icons.local_drink_outlined,
      _ => Icons.inventory_2_outlined,
    };
  }
}

class _HeroNetSalesCard extends StatelessWidget {
  const _HeroNetSalesCard({
    required this.label,
    required this.amount,
    required this.subtitle,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    super.key,
  });

  final String label;
  final String amount;
  final String subtitle;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  List<double> _barRatios() {
    final maxVal = <int>[cashPaise, upiPaise, khataPaise]
        .reduce((int a, int b) => a > b ? a : b);
    if (maxVal <= 0) {
      return const <double>[0.36, 0.62, 1.0];
    }
    return <double>[
      (cashPaise / maxVal).clamp(0.28, 1.0),
      (upiPaise / maxVal).clamp(0.28, 1.0),
      (khataPaise / maxVal).clamp(0.28, 1.0),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final ratios = _barRatios();
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1A3A24).withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: CustomPaint(
          painter: const _ReportsHeroWavePainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          color: const Color(0xFFF3F6EF),
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          amount,
                          style: textTheme.headlineSmall?.copyWith(
                            color: AppColors.textOnAccent,
                            fontWeight: FontWeight.w700,
                            fontSize: 34,
                            letterSpacing: -0.8,
                            height: 1.12,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: const Color(0xFFD9E4D2),
                          fontWeight: FontWeight.w500,
                          fontSize: 12.5,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 82,
                  height: 86,
                  child: CustomPaint(
                    painter: _ReportReceiptChartPainter(barRatios: ratios),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportsHeroWavePainter extends CustomPainter {
  const _ReportsHeroWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // Deep forest diagonal gradient matching brand banner.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1A4326),
            Color(0xFF214E2E),
            Color(0xFF396D3E),
          ],
          stops: <double>[0.0, 0.56, 1.0],
        ).createShader(rect),
    );

    // Subtle upper-right radial brightness behind the receipt icon.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.82, -0.35),
          radius: 0.72,
          colors: <Color>[
            const Color(0xFF568B4E).withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    // Back wave: tall soft forest hill sweeping across bottom-right.
    final backWave = Path()
      ..moveTo(w * 0.53, h)
      ..cubicTo(
        w * 0.62,
        h * 0.52,
        w * 0.76,
        h * 0.42,
        w,
        h * 0.24,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      backWave,
      Paint()..color = const Color(0xFF3B6F3E).withValues(alpha: 0.85),
    );

    // Middle wave: brighter leaf-sage ribbon curving up along the right edge.
    final midWave = Path()
      ..moveTo(w * 0.64, h)
      ..cubicTo(
        w * 0.72,
        h * 0.68,
        w * 0.86,
        h * 0.54,
        w,
        h * 0.48,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      midWave,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            Color(0xFF6B9F4D),
            Color(0xFF83B462),
          ],
        ).createShader(Rect.fromLTWH(w * 0.64, h * 0.48, w * 0.36, h * 0.52)),
    );

    // Front corner wave: richer forest curve grounding bottom-right corner.
    final frontWave = Path()
      ..moveTo(w * 0.69, h)
      ..cubicTo(
        w * 0.77,
        h * 0.80,
        w * 0.89,
        h * 0.66,
        w,
        h * 0.62,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      frontWave,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            Color(0xFF477E39),
            Color(0xFF5D9447),
          ],
        ).createShader(Rect.fromLTWH(w * 0.69, h * 0.62, w * 0.31, h * 0.38)),
    );
  }

  @override
  bool shouldRepaint(covariant _ReportsHeroWavePainter oldDelegate) => false;
}

class _ReportReceiptChartPainter extends CustomPainter {
  const _ReportReceiptChartPainter({required this.barRatios});

  final List<double> barRatios;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.save();
    canvas.translate(w * 0.50, h * 0.50);
    canvas.rotate(0.11);

    // Sculpted slightly-curled receipt sheet matching brand illustration.
    final sheet = Path()
      ..moveTo(-w * 0.31, -h * 0.38)
      ..quadraticBezierTo(-w * 0.24, -h * 0.45, -w * 0.14, -h * 0.44)
      ..lineTo(w * 0.26, -h * 0.40)
      ..quadraticBezierTo(w * 0.35, -h * 0.39, w * 0.33, -h * 0.30)
      ..quadraticBezierTo(w * 0.30, -h * 0.10, w * 0.34, h * 0.28)
      ..quadraticBezierTo(w * 0.35, h * 0.39, w * 0.24, h * 0.40)
      ..lineTo(-w * 0.26, h * 0.42)
      ..quadraticBezierTo(-w * 0.36, h * 0.42, -w * 0.34, h * 0.32)
      ..quadraticBezierTo(-w * 0.28, -h * 0.04, -w * 0.31, -h * 0.38)
      ..close();

    // Soft ambient shadow behind receipt.
    canvas.drawPath(
      sheet.shift(const Offset(-2, 5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    // Warm cream receipt fill with subtle curl shading.
    final bounds = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.72,
      height: h * 0.86,
    );
    canvas.drawPath(
      sheet,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFFFAFDF2),
            Color(0xFFEFF5E0),
            Color(0xFFE3ECcf),
          ],
          stops: <double>[0.0, 0.58, 1.0],
        ).createShader(bounds),
    );

    // Crisp subtle top-edge highlight.
    canvas.drawPath(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // Two rounded header lines at top of receipt.
    final topLinePaint = Paint()
      ..color = const Color(0xFF2B5636)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.2;
    canvas.drawLine(
      Offset(-w * 0.16, -h * 0.24),
      Offset(w * 0.18, -h * 0.23),
      topLinePaint,
    );
    canvas.drawLine(
      Offset(-w * 0.16, -h * 0.11),
      Offset(w * 0.04, -h * 0.105),
      Paint()
        ..color = const Color(0xFF4C7A50)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.8,
    );

    // Dynamic 3-bar chart anchored at receipt base.
    final baseY = h * 0.28;
    const maxBarH = 26.0;
    const barW = 9.2;
    const gap = 5.2;
    const startX = -(barW * 3 + gap * 2) / 2;
    const barColors = <Color>[
      Color(0xFF1F4B2C),
      Color(0xFF265734),
      Color(0xFF1B4326),
    ];

    for (var i = 0; i < 3; i++) {
      final bh = (maxBarH * barRatios[i]).clamp(7.0, maxBarH);
      final left = startX + i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, baseY - bh, barW, bh),
          const Radius.circular(2.6),
        ),
        Paint()..color = barColors[i],
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ReportReceiptChartPainter oldDelegate) {
    if (oldDelegate.barRatios.length != barRatios.length) return true;
    for (var i = 0; i < barRatios.length; i++) {
      if (oldDelegate.barRatios[i] != barRatios[i]) return true;
    }
    return false;
  }
}

class _TenderBreakdownCard extends StatelessWidget {
  const _TenderBreakdownCard({
    required this.title,
    required this.summary,
  });

  final String title;
  final SalesReportSummary summary;

  String _percent(int part, int total) {
    if (total <= 0) return '0.0%';
    final pct = (part * 100.0) / total;
    return '${pct.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final total = summary.cashPaise + summary.upiPaise + summary.khataPaise;
    final cashPct = _percent(summary.cashPaise, total);
    final upiPct = _percent(summary.upiPaise, total);
    final khataPct = _percent(summary.khataPaise, total);

    return _SectionCard(
      title: title,
      icon: Icons.account_balance_wallet_outlined,
      child: Column(
        children: <Widget>[
          _TenderRow(
            icon: Icons.payments_outlined,
            label: l10n.reportsTenderCash,
            value: PaiseFormatter.format(summary.cashPaise),
            percent: cashPct,
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          _TenderRow(
            icon: Icons.send_outlined,
            label: l10n.reportsTenderUpi,
            value: PaiseFormatter.format(summary.upiPaise),
            percent: upiPct,
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          _TenderRow(
            icon: Icons.credit_card_outlined,
            label: l10n.reportsTenderKhata,
            value: PaiseFormatter.format(summary.khataPaise),
            percent: khataPct,
          ),
          if (total > 0) ...<Widget>[
            const SizedBox(height: AppTokens.spaceMd),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              child: SizedBox(
                height: 11,
                child: Row(
                  children: <Widget>[
                    if (summary.cashPaise > 0)
                      Expanded(
                        flex: summary.cashPaise,
                        child: const ColoredBox(color: AppColors.primary),
                      ),
                    if (summary.upiPaise > 0)
                      Expanded(
                        flex: summary.upiPaise,
                        child: const ColoredBox(color: AppColors.secondary),
                      ),
                    if (summary.khataPaise > 0)
                      Expanded(
                        flex: summary.khataPaise,
                        child: const ColoredBox(color: AppColors.accent),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceMd,
              runSpacing: 4,
              children: <Widget>[
                _LegendDot(
                  color: AppColors.primary,
                  label: 'Cash  $cashPct',
                ),
                _LegendDot(
                  color: AppColors.secondary,
                  label: 'UPI  $upiPct',
                ),
                _LegendDot(
                  color: AppColors.accent,
                  label: 'Khata  $khataPct',
                ),
              ],
            ),
          ],
          if (summary.totalKhataRepaymentsPaise > 0) ...<Widget>[
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Khata Repayments Collected',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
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
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TenderRow extends StatelessWidget {
  const _TenderRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.percent,
  });

  final IconData icon;
  final String label;
  final String value;
  final String percent;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: AppTokens.spaceSm + 2),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w400,
              fontSize: 14,
              color: AppColors.bodyText,
            ),
          ),
        ),
        Text(
          value,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: AppColors.primary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Container(
          constraints: const BoxConstraints(minWidth: 46),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          ),
          child: Text(
            percent,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
  });

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
        ),
      ],
    );
  }
}

class _QuickActionItem {
  const _QuickActionItem({
    required this.key,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final Key key;
  final String title;
  final IconData icon;
  final VoidCallback onTap;
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({required this.items});

  final List<_QuickActionItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (var i = 0; i < items.length; i += 2) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _QuickActionTile(item: items[i])),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: i + 1 < items.length
                    ? _QuickActionTile(item: items[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          if (i + 2 < items.length) const SizedBox(height: AppTokens.spaceSm),
        ],
      ],
    );
  }
}

class _QuickActionTile extends StatefulWidget {
  const _QuickActionTile({required this.item});

  final _QuickActionItem item;

  @override
  State<_QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<_QuickActionTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: Material(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: InkWell(
          key: widget.item.key,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          onTap: widget.item.onTap,
          onHighlightChanged: (bool value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppTokens.minTouchTarget + 2,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceSm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  widget.item.icon,
                  size: 19,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    widget.item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                          fontSize: 13,
                        ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedPnlTile extends StatefulWidget {
  const _FeaturedPnlTile({
    required this.title,
    required this.icon,
    required this.onTap,
    super.key,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_FeaturedPnlTile> createState() => _FeaturedPnlTileState();
}

class _FeaturedPnlTileState extends State<_FeaturedPnlTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.98 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: Material(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          onTap: widget.onTap,
          onHighlightChanged: (bool value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppTokens.minTouchTarget + 2,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceSm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.primaryBorder),
            ),
            child: Row(
              children: <Widget>[
                Icon(widget.icon, size: 20, color: AppColors.primary),
                const SizedBox(width: AppTokens.spaceSm + 2),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                          fontSize: 13.5,
                        ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 19, color: AppColors.primary),
                  const SizedBox(width: AppTokens.spaceSm),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontSize: 15,
                        ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            child,
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 11,
              color: AppColors.primary,
            ),
      ),
    );
  }
}

class _EmptySectionState extends StatelessWidget {
  const _EmptySectionState({
    required this.icon,
    required this.message,
  });

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceLg,
      ),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 24, color: AppColors.inactiveNavIcon),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        ],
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
            color: AppColors.primary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopItemThumbnail extends StatelessWidget {
  const _TopItemThumbnail({
    required this.imagePath,
    required this.fallbackIcon,
  });

  final String? imagePath;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final trimmed = imagePath?.trim() ?? '';
    final hasFile = trimmed.isNotEmpty && File(trimmed).existsSync();

    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasFile
          ? Image.file(
              File(trimmed),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _placeholder(),
            )
          : _placeholder(),
    );
  }

  Widget _placeholder() {
    return Icon(
      fallbackIcon,
      size: 18,
      color: AppColors.secondary,
    );
  }
}
