// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/kpi_card.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/reports/consolidated_branch_metrics.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected Owner Multi-Branch Dashboard & Side-by-Side Comparison
/// screen (`Phase 175`).
class MultiBranchDashboardScreen extends ConsumerStatefulWidget {
  const MultiBranchDashboardScreen({super.key});

  @override
  ConsumerState<MultiBranchDashboardScreen> createState() =>
      _MultiBranchDashboardScreenState();
}

class _MultiBranchDashboardScreenState
    extends ConsumerState<MultiBranchDashboardScreen> {
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;
  BranchComparisonSortBy _sortBy = BranchComparisonSortBy.salesDesc;
  bool _includeInactive = false;
  bool _alertsOnly = false;

  ReportDateRange _activeRange() {
    final now = ref.read(appClockProvider).now();
    if (_selectedPreset == ReportPreset.custom && _customRange != null) {
      return _customRange!;
    }
    return ReportDateRange.forPreset(_selectedPreset, now);
  }

  String _rangeLabel(ReportDateRange range) {
    final startLabel = AppDates.formatDisplayDate(range.startDate);
    if (range.startDate == range.endDateInclusive) {
      return startLabel;
    }
    return '$startLabel – ${AppDates.formatDisplayDate(range.endDateInclusive)}';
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

  Future<void> _shareSummary(
    ConsolidatedBranchSummary summary,
    ReportDateRange range,
  ) async {
    final shopName = ref.read(shopProfileProvider).asData?.value?.name;
    final text = ConsolidatedBranchMetricsCalculator.formatShareSummary(
      summary,
      rangeLabel: _rangeLabel(range),
      shopName: shopName,
    );
    try {
      await ref.read(lowStockShareProvider)(text);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open share sheet.')),
      );
    }
  }

  Future<void> _openBranchDetailSheet(
    BranchComparisonRow branch,
    ConsolidatedBranchSummary summary,
  ) async {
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
      builder: (BuildContext ctx) {
        return _BranchDetailSheet(
          branch: branch,
          isTopSales: summary.topSalesBranchId == branch.branchId,
          isTopMargin: summary.topMarginBranchId == branch.branchId,
          onOpenTransfers: () {
            Navigator.of(ctx).pop();
            unawaited(AppRouter.goToStockTransfers(context));
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final query = MultiBranchReportQuery(
      range: range,
      sortBy: _sortBy,
      includeInactiveBranches: _includeInactive,
    );
    final summaryAsync = ref.watch(multiBranchDashboardProvider(query));
    final latestSummary = summaryAsync.asData?.value;
    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: 'Multi-Branch Overview',
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('multi_branch_transfers_btn'),
          tooltip: 'Stock Transfers',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.local_shipping_outlined,
            color: AppColors.primary,
          ),
          onPressed: () => unawaited(AppRouter.goToStockTransfers(context)),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceXs),
          child: IconButton(
            key: const ValueKey<String>('multi_branch_share_btn'),
            tooltip: 'Share Branch Summary',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(
              Icons.share_outlined,
              color: AppColors.primary,
            ),
            onPressed: latestSummary == null
                ? null
                : () => unawaited(_shareSummary(latestSummary, range)),
          ),
        ),
      ],
      body: Column(
        children: <Widget>[
          _DashboardControlsHeader(
            selectedPreset: _selectedPreset,
            rangeCaption: _rangeLabel(range),
            sortBy: _sortBy,
            includeInactive: _includeInactive,
            alertsOnly: _alertsOnly,
            onSelectPreset: (ReportPreset preset) {
              if (preset == ReportPreset.custom) {
                unawaited(_pickCustomRange());
                return;
              }
              setState(() => _selectedPreset = preset);
            },
            onSelectSort: (BranchComparisonSortBy next) {
              setState(() => _sortBy = next);
            },
            onToggleIncludeInactive: () {
              setState(() => _includeInactive = !_includeInactive);
            },
            onToggleAlertsOnly: () {
              setState(() => _alertsOnly = !_alertsOnly);
            },
          ),
          Expanded(
            child: summaryAsync.when(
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
                      'Unable to load multi-branch overview: $err',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              data: (ConsolidatedBranchSummary summary) {
                final visibleBranches = _alertsOnly
                    ? summary.branches
                        .where((BranchComparisonRow b) => b.hasAnyAlert)
                        .toList(growable: false)
                    : summary.branches;
                return _MultiBranchBody(
                  summary: summary,
                  visibleBranches: visibleBranches,
                  alertsOnly: _alertsOnly,
                  onTapBranch: (BranchComparisonRow branch) {
                    unawaited(_openBranchDetailSheet(branch, summary));
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardControlsHeader extends StatelessWidget {
  const _DashboardControlsHeader({
    required this.selectedPreset,
    required this.rangeCaption,
    required this.sortBy,
    required this.includeInactive,
    required this.alertsOnly,
    required this.onSelectPreset,
    required this.onSelectSort,
    required this.onToggleIncludeInactive,
    required this.onToggleAlertsOnly,
  });

  final ReportPreset selectedPreset;
  final String rangeCaption;
  final BranchComparisonSortBy sortBy;
  final bool includeInactive;
  final bool alertsOnly;
  final ValueChanged<ReportPreset> onSelectPreset;
  final ValueChanged<BranchComparisonSortBy> onSelectSort;
  final VoidCallback onToggleIncludeInactive;
  final VoidCallback onToggleAlertsOnly;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final presets = <({ReportPreset preset, String label})>[
      (preset: ReportPreset.today, label: 'Today'),
      (preset: ReportPreset.yesterday, label: 'Yesterday'),
      (preset: ReportPreset.last7Days, label: '7D'),
      (preset: ReportPreset.custom, label: 'Custom'),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceXs,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(
          bottom: BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: presets.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                  child: _ControlPill(
                    key: ValueKey<String>('mb_preset_${item.preset.name}'),
                    label: item.label,
                    selected: selectedPreset == item.preset,
                    onTap: () => onSelectPreset(item.preset),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final option in BranchComparisonSortBy.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                    child: _ControlPill(
                      key: ValueKey<String>('mb_sort_${option.name}'),
                      label: option.label,
                      selected: sortBy == option,
                      secondaryStyle: true,
                      onTap: () => onSelectSort(option),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                  child: _ControlPill(
                    key: const ValueKey<String>('mb_filter_alerts_btn'),
                    label: 'Alerts Only',
                    selected: alertsOnly,
                    secondaryStyle: true,
                    onTap: onToggleAlertsOnly,
                  ),
                ),
                _ControlPill(
                  key: const ValueKey<String>('mb_filter_inactive_btn'),
                  label: 'Show Inactive',
                  selected: includeInactive,
                  secondaryStyle: true,
                  onTap: onToggleIncludeInactive,
                ),
              ],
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
                  rangeCaption,
                  key: const ValueKey<String>('mb_range_caption'),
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

class _ControlPill extends StatelessWidget {
  const _ControlPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.secondaryStyle = false,
    super.key,
  });

  final String label;
  final bool selected;
  final bool secondaryStyle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeBg =
        secondaryStyle ? AppColors.secondary : AppColors.primary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: Container(
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceSm,
          ),
          decoration: BoxDecoration(
            color: selected ? activeBg : AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(
              color: selected ? activeBg : AppColors.border,
            ),
          ),
          alignment: Alignment.center,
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
                      fontSize: 12.5,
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

class _MultiBranchBody extends StatelessWidget {
  const _MultiBranchBody({
    required this.summary,
    required this.visibleBranches,
    required this.alertsOnly,
    required this.onTapBranch,
  });

  final ConsolidatedBranchSummary summary;
  final List<BranchComparisonRow> visibleBranches;
  final bool alertsOnly;
  final ValueChanged<BranchComparisonRow> onTapBranch;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final varianceTone = summary.reconciledBranchCount == 0
        ? KpiCardTone.neutral
        : summary.totalCashVariancePaise == 0
            ? KpiCardTone.positive
            : summary.totalCashVariancePaise < 0
                ? KpiCardTone.danger
                : KpiCardTone.warning;
    final marginTone = summary.consolidatedMarginSummary.itemsWithCostCount == 0
        ? KpiCardTone.neutral
        : summary.totalEstimatedGrossMarginPaise >= 0
            ? KpiCardTone.positive
            : KpiCardTone.danger;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        AppTokens.spaceXl,
      ),
      children: <Widget>[
        _ConsolidatedHeroCard(summary: summary),
        const SizedBox(height: AppTokens.cardGap),
        Row(
          children: <Widget>[
            Expanded(
              child: KpiCard(
                key: const ValueKey<String>('mb_kpi_margin'),
                icon: Icons.trending_up_rounded,
                label: 'Gross Margin',
                value: PaiseFormatter.format(
                  summary.totalEstimatedGrossMarginPaise,
                ),
                subtitle:
                    '${summary.consolidatedMarginSummary.formatMarginPercent()} • ${summary.consolidatedMarginSummary.itemsWithCostCount} costed',
                tone: marginTone,
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: KpiCard(
                key: const ValueKey<String>('mb_kpi_variance'),
                icon: Icons.point_of_sale_outlined,
                label: 'Cash Variance',
                value: summary.formatTotalCashVariance(),
                subtitle:
                    '${summary.branchesWithVarianceCount}/${summary.reconciledBranchCount} diff',
                tone: varianceTone,
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: KpiCard(
                key: const ValueKey<String>('mb_kpi_low_stock'),
                icon: Icons.inventory_2_outlined,
                label: 'Low Stock',
                value: '${summary.totalLowStockCount}',
                subtitle: summary.totalInTransitIncomingQty > 0
                    ? '${summary.totalInTransitIncomingQty} in-transit'
                    : '${summary.totalOutOfStockCount} out',
                tone: summary.totalLowStockCount > 0
                    ? KpiCardTone.warning
                    : KpiCardTone.neutral,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.cardGap),
        _ComparisonMatrixCard(
          branches: visibleBranches,
          alertsOnly: alertsOnly,
          onTapBranch: onTapBranch,
        ),
        const SizedBox(height: AppTokens.cardGap),
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Branch Breakdown (${visibleBranches.length})',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                    fontSize: 15.5,
                  ),
                ),
              ),
              if (summary.consolidatedMarginSummary.itemsMissingCostCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Text(
                    '${summary.consolidatedMarginSummary.itemsMissingCostCount} uncosted',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.warning,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (visibleBranches.isEmpty)
          _EmptyBranchState(alertsOnly: alertsOnly)
        else
          for (final branch in visibleBranches) ...<Widget>[
            _BranchDetailCard(
              branch: branch,
              isTopSales: summary.topSalesBranchId == branch.branchId,
              isTopMargin: summary.topMarginBranchId == branch.branchId,
              onTap: () => onTapBranch(branch),
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
      ],
    );
  }
}

class _ConsolidatedHeroCard extends StatelessWidget {
  const _ConsolidatedHeroCard({required this.summary});

  final ConsolidatedBranchSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final total = summary.totalFinalSalesPaise;
    final hasReturns = summary.totalReturnsPaise > 0;
    final subtitle = hasReturns
        ? '${summary.activeBranchCount} active branches • ${summary.totalFinalBillCount} bills • Net ${PaiseFormatter.format(summary.totalNetSalesPaise)}'
        : '${summary.activeBranchCount} active branches • ${summary.totalFinalBillCount} final bills';

    return Container(
      key: const ValueKey<String>('mb_hero_sales_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.store_mall_directory_outlined,
                color: AppColors.cream,
                size: 18,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'Consolidated Branch Sales',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.cream,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.secondary,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                child: Text(
                  '${summary.branches.length} shown',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textOnAccent,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              PaiseFormatter.format(total),
              key: const ValueKey<String>('mb_hero_total_sales'),
              style: textTheme.headlineMedium?.copyWith(
                color: AppColors.textOnAccent,
                fontWeight: FontWeight.w800,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.cream,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              _HeroTenderChip(
                label: 'Cash ${PaiseFormatter.format(summary.totalCashPaise)}',
              ),
              _HeroTenderChip(
                label: 'UPI ${PaiseFormatter.format(summary.totalUpiPaise)}',
              ),
              _HeroTenderChip(
                label: 'Khata ${PaiseFormatter.format(summary.totalKhataPaise)}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroTenderChip extends StatelessWidget {
  const _HeroTenderChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.secondary,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textOnAccent,
              fontWeight: FontWeight.w600,
              fontSize: 11.5,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
      ),
    );
  }
}

class _ComparisonMatrixCard extends StatelessWidget {
  const _ComparisonMatrixCard({
    required this.branches,
    required this.alertsOnly,
    required this.onTapBranch,
  });

  final List<BranchComparisonRow> branches;
  final bool alertsOnly;
  final ValueChanged<BranchComparisonRow> onTapBranch;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('mb_comparison_matrix_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.table_chart_outlined,
                size: 19,
                color: AppColors.primary,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'Side-by-Side Branch Comparison',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          if (branches.isEmpty)
            _EmptyBranchState(alertsOnly: alertsOnly)
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceSm,
                        vertical: AppTokens.spaceSm,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      ),
                      child: const Row(
                        children: <Widget>[
                          SizedBox(
                            width: 132,
                            child: _MatrixHeaderText('Branch'),
                          ),
                          SizedBox(
                            width: 100,
                            child: _MatrixHeaderText('Daily Sales', alignEnd: true),
                          ),
                          SizedBox(
                            width: 108,
                            child: _MatrixHeaderText('Gross Margin', alignEnd: true),
                          ),
                          SizedBox(
                            width: 104,
                            child: _MatrixHeaderText('Cash Var', alignEnd: true),
                          ),
                          SizedBox(
                            width: 76,
                            child: _MatrixHeaderText('Low Stock', alignEnd: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    for (var i = 0; i < branches.length; i++) ...<Widget>[
                      _ComparisonMatrixRow(
                        branch: branches[i],
                        onTap: () => onTapBranch(branches[i]),
                      ),
                      if (i < branches.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MatrixHeaderText extends StatelessWidget {
  const _MatrixHeaderText(this.text, {this.alignEnd = false});

  final String text;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: alignEnd ? TextAlign.right : TextAlign.left,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 11.5,
            color: AppColors.primary,
          ),
    );
  }
}

class _ComparisonMatrixRow extends StatelessWidget {
  const _ComparisonMatrixRow({
    required this.branch,
    required this.onTap,
  });

  final BranchComparisonRow branch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final varianceColor = branch.cashVarianceSource ==
            BranchCashVarianceSource.none
        ? AppColors.textSecondary
        : branch.cashVariancePaise == 0
            ? AppColors.success
            : branch.cashVariancePaise < 0
                ? AppColors.danger
                : AppColors.warning;

    return InkWell(
      key: ValueKey<String>('mb_matrix_row_${branch.branchId}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      child: Container(
        constraints: const BoxConstraints(minHeight: AppTokens.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceSm,
          vertical: AppTokens.spaceSm,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 132,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    branch.branchCode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    branch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                PaiseFormatter.format(branch.finalSalesPaise),
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  fontSize: 13,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 108,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    PaiseFormatter.format(branch.estimatedGrossMarginPaise),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: branch.estimatedGrossMarginPaise >= 0
                          ? AppColors.success
                          : AppColors.danger,
                      fontSize: 12.5,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  Text(
                    branch.marginSummary.formatMarginPercent(),
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 104,
              child: Text(
                branch.formatCashVariance(),
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: varianceColor,
                  fontSize: 12,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 76,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: branch.lowStockCount > 0
                        ? AppColors.warningSoft
                        : AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    '${branch.lowStockCount}',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: branch.lowStockCount > 0
                          ? AppColors.warning
                          : AppColors.primary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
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

class _BranchDetailCard extends StatelessWidget {
  const _BranchDetailCard({
    required this.branch,
    required this.isTopSales,
    required this.isTopMargin,
    required this.onTap,
  });

  final BranchComparisonRow branch;
  final bool isTopSales;
  final bool isTopMargin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final shareFraction = (branch.salesShareBps / 10000).clamp(0.0, 1.0);
    final varianceBg =
        branch.cashVarianceSource == BranchCashVarianceSource.none
            ? AppColors.surfaceMuted
            : branch.cashVariancePaise == 0
                ? AppColors.successSoft
                : branch.cashVariancePaise < 0
                    ? AppColors.dangerSoft
                    : AppColors.warningSoft;
    final varianceFg =
        branch.cashVarianceSource == BranchCashVarianceSource.none
            ? AppColors.textSecondary
            : branch.cashVariancePaise == 0
                ? AppColors.success
                : branch.cashVariancePaise < 0
                    ? AppColors.danger
                    : AppColors.warning;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('mb_branch_card_${branch.branchId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: branch.isPrimary
                          ? AppColors.cream
                          : AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      border: Border.all(color: AppColors.primaryBorder),
                    ),
                    child: Text(
                      branch.branchCode,
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          branch.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          '${branch.role.displayLabel} • ${branch.finalBillCount} bills (${branch.formatSalesSharePercent()} share)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                child: LinearProgressIndicator(
                  value: shareFraction,
                  minHeight: 6,
                  backgroundColor: AppColors.surfaceMuted,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.secondary,
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceXs,
                children: <Widget>[
                  _MetricChip(
                    label: 'Sales ${PaiseFormatter.format(branch.finalSalesPaise)}',
                    bg: AppColors.surfaceMuted,
                    fg: AppColors.primary,
                  ),
                  _MetricChip(
                    label:
                        'Margin ${PaiseFormatter.format(branch.estimatedGrossMarginPaise)} (${branch.marginSummary.formatMarginPercent()})',
                    bg: AppColors.cream,
                    fg: AppColors.primary,
                  ),
                  _MetricChip(
                    label: 'Var ${branch.formatCashVariance()}',
                    bg: varianceBg,
                    fg: varianceFg,
                  ),
                  _MetricChip(
                    label: 'Low Stock ${branch.lowStockCount}',
                    bg: branch.lowStockCount > 0
                        ? AppColors.warningSoft
                        : AppColors.surfaceMuted,
                    fg: branch.lowStockCount > 0
                        ? AppColors.warning
                        : AppColors.textSecondary,
                  ),
                  if (branch.inTransitIncomingQty > 0)
                    _MetricChip(
                      label: 'In-Transit ${branch.inTransitIncomingQty}',
                      bg: AppColors.infoSoft,
                      fg: AppColors.info,
                    ),
                  if (isTopSales)
                    const _MetricChip(
                      label: 'Top Sales',
                      bg: AppColors.successSoft,
                      fg: AppColors.success,
                    ),
                  if (isTopMargin && !isTopSales)
                    const _MetricChip(
                      label: 'Top Margin',
                      bg: AppColors.successSoft,
                      fg: AppColors.success,
                    ),
                  if (!branch.isActive)
                    const _MetricChip(
                      label: 'Inactive',
                      bg: AppColors.dangerSoft,
                      fg: AppColors.danger,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
              fontSize: 11.5,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
      ),
    );
  }
}

class _EmptyBranchState extends StatelessWidget {
  const _EmptyBranchState({required this.alertsOnly});

  final bool alertsOnly;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.storefront_outlined,
            size: 28,
            color: AppColors.inactiveNavIcon,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            alertsOnly
                ? 'No branches currently have cash variance or low-stock alerts.'
                : 'No synced branch data found for the selected filter.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        ],
      ),
    );
  }
}

class _BranchDetailSheet extends StatelessWidget {
  const _BranchDetailSheet({
    required this.branch,
    required this.isTopSales,
    required this.isTopMargin,
    required this.onOpenTransfers,
  });

  final BranchComparisonRow branch;
  final bool isTopSales;
  final bool isTopMargin;
  final VoidCallback onOpenTransfers;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey<String>('mb_branch_detail_sheet'),
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceLg,
        AppTokens.screenMargin,
        AppTokens.spaceXl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${branch.branchCode} • ${branch.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Text(
              '${branch.role.displayLabel} • ${branch.boundNodeCount} paired node(s)'
              '${isTopSales ? ' • Top Sales' : ''}'
              '${isTopMargin ? ' • Top Margin' : ''}',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            _SheetStatRow(
              label: 'Finalized Sales (${branch.finalBillCount} bills)',
              value: PaiseFormatter.format(branch.finalSalesPaise),
            ),
            _SheetStatRow(
              label: 'Sales Returns',
              value: PaiseFormatter.format(branch.returnsPaise),
            ),
            _SheetStatRow(
              label: 'Net Sales',
              value: PaiseFormatter.format(branch.netSalesPaise),
            ),
            _SheetStatRow(
              label: 'Cash / UPI / Khata',
              value:
                  '${PaiseFormatter.format(branch.cashPaise)} / ${PaiseFormatter.format(branch.upiPaise)} / ${PaiseFormatter.format(branch.khataPaise)}',
            ),
            const Divider(height: AppTokens.spaceLg),
            _SheetStatRow(
              label: 'Gross Margin (${branch.marginSummary.formatMarginPercent()})',
              value: PaiseFormatter.format(branch.estimatedGrossMarginPaise),
            ),
            _SheetStatRow(
              label: 'Costed / Missing Cost SKUs',
              value:
                  '${branch.marginSummary.itemsWithCostCount} / ${branch.marginSummary.itemsMissingCostCount}',
            ),
            const Divider(height: AppTokens.spaceLg),
            _SheetStatRow(
              label: 'Cash Variance (${branch.cashVarianceSource.label})',
              value: branch.formatCashVariance(),
            ),
            _SheetStatRow(
              label: 'Expected / Counted Cash',
              value: branch.reconciledCount == 0
                  ? '—'
                  : '${PaiseFormatter.format(branch.expectedCashPaise)} / ${PaiseFormatter.format(branch.countedCashPaise)}',
            ),
            const Divider(height: AppTokens.spaceLg),
            _SheetStatRow(
              label: 'Low Stock / Out of Stock SKUs',
              value: '${branch.lowStockCount} / ${branch.outOfStockCount}',
            ),
            _SheetStatRow(
              label: 'Tracked SKUs / Incoming In-Transit',
              value: '${branch.trackedSkuCount} / ${branch.inTransitIncomingQty}',
            ),
            const SizedBox(height: AppTokens.spaceLg),
            FilledButton.icon(
              key: const ValueKey<String>('mb_sheet_transfers_btn'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppTokens.minTouchTarget),
              ),
              onPressed: onOpenTransfers,
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Manage Stock Transfers'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetStatRow extends StatelessWidget {
  const _SheetStatRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Flexible(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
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
