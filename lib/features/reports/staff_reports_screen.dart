// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/domain/reports/staff_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected staff performance & cash-drawer variance screen (`Phase 127`).
class StaffReportsScreen extends ConsumerStatefulWidget {
  const StaffReportsScreen({super.key});

  @override
  ConsumerState<StaffReportsScreen> createState() => _StaffReportsScreenState();
}

class _StaffReportsScreenState extends ConsumerState<StaffReportsScreen> {
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;
  StaffMetricsSortBy _sortBy = StaffMetricsSortBy.salesDesc;
  bool _varianceOnly = false;
  int? _selectedStaffIdForShifts;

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

  void _openStaffDetailDialog(
    StaffPerformanceRow row,
    List<ShiftSummaryRow> allShifts,
  ) {
    final staffShifts = allShifts
        .where((ShiftSummaryRow s) => (s.staffId ?? 0) == row.staffId)
        .toList(growable: false);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) {
        final theme = Theme.of(ctx);
        return Container(
          key: const ValueKey<String>('staff_detail_dialog'),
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
                          color: _roleColor(row.role).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          _roleIcon(row.role),
                          color: _roleColor(row.role),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              row.staffName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                            Text(
                              '${row.role.displayLabel} • '
                              '${row.active ? 'Active Profile' : 'Inactive Profile'}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  _DetailLine(
                    label: 'Finalized Sales',
                    value:
                        '${PaiseFormatter.format(row.finalSalesPaise)} (${row.finalBillCount} bills)',
                  ),
                  _DetailLine(
                    label: 'Average Basket Size',
                    value: row.formatAvgBasket(),
                  ),
                  _DetailLine(
                    label: 'Billing Throughput',
                    value:
                        '${row.formatBillsPerHour()} (${row.formatDuration()})',
                  ),
                  _DetailLine(
                    label: 'Tender Split',
                    value: 'Cash ${PaiseFormatter.format(row.cashSalesPaise)} • '
                        'UPI ${PaiseFormatter.format(row.upiSalesPaise)} • '
                        'Khata ${PaiseFormatter.format(row.khataSalesPaise)}',
                  ),
                  _DetailLine(
                    label: 'Discounts Granted',
                    value: PaiseFormatter.format(row.discountTotalPaise),
                  ),
                  if (row.cancelledBillCount > 0)
                    _DetailLine(
                      label: 'Cancelled / Voided',
                      value:
                          '${row.cancelledBillCount} (${PaiseFormatter.format(row.cancelledTotalPaise)})',
                    ),
                  const Divider(
                    height: AppTokens.spaceMd,
                    color: AppColors.borderSubtle,
                  ),
                  _DetailLine(
                    label: 'Shifts Logged',
                    value:
                        '${row.shiftCount} total (${row.closedShiftCount} closed, ${row.openShiftCount} open)',
                  ),
                  _DetailLine(
                    label: 'Net Cash Variance',
                    value: row.formatNetVariance(),
                  ),
                  if (row.totalShortagePaise > 0)
                    _DetailLine(
                      label: 'Total Cash Shortages',
                      value: '-${PaiseFormatter.format(row.totalShortagePaise)} '
                          '(${row.shortShiftCount} shift${row.shortShiftCount == 1 ? '' : 's'})',
                    ),
                  if (row.totalExcessPaise > 0)
                    _DetailLine(
                      label: 'Total Cash Excesses',
                      value: '+${PaiseFormatter.format(row.totalExcessPaise)} '
                          '(${row.excessShiftCount} shift${row.excessShiftCount == 1 ? '' : 's'})',
                    ),
                  if (staffShifts.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm),
                    Text(
                      'Shifts in Range',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    for (final shift in staffShifts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '${shift.shiftNo}: ${shift.billCount} bills • '
                          '${PaiseFormatter.format(shift.salesPaise)} • '
                          '${shift.formatVarianceLabel()}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                  const SizedBox(height: AppTokens.spaceLg),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: SizedBox(
                          height: AppTokens.minTouchTarget,
                          child: OutlinedButton(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              setState(() {
                                _selectedStaffIdForShifts =
                                    _selectedStaffIdForShifts == row.staffId
                                        ? null
                                        : row.staffId;
                              });
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              _selectedStaffIdForShifts == row.staffId
                                  ? 'Show All Shifts'
                                  : 'Filter Shifts',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      Expanded(
                        child: SizedBox(
                          height: AppTokens.minTouchTarget,
                          child: FilledButton(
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
                      ),
                    ],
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
    final reportAsync = ref.watch(staffPerformanceProvider(range));

    return AppShell(
      title: 'Staff Performance',
      useScreenPadding: false,
      body: Column(
        children: <Widget>[
          _DateRangeFilterBar(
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
            child: reportAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to load staff performance report: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (StaffPerformanceSummary summary) {
                final sortedStaff = StaffMetricsCalculator.sortStaffRows(
                  summary.staffMetrics,
                  sortBy: _sortBy,
                );
                final visibleStaff = _varianceOnly
                    ? sortedStaff
                        .where((StaffPerformanceRow r) => r.hasVarianceAlert)
                        .toList(growable: false)
                    : sortedStaff;

                final visibleShifts = summary.shiftSummaries.where((ShiftSummaryRow s) {
                  if (_selectedStaffIdForShifts != null &&
                      (s.staffId ?? 0) != _selectedStaffIdForShifts) {
                    return false;
                  }
                  if (_varianceOnly && (s.variancePaise ?? 0) == 0) {
                    return false;
                  }
                  return true;
                }).toList(growable: false);

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _StoreStaffSummaryCard(summary: summary),
                      const SizedBox(height: AppTokens.spaceMd),
                      _SortAndFilterBar(
                        sortBy: _sortBy,
                        varianceOnly: _varianceOnly,
                        selectedStaffId: _selectedStaffIdForShifts,
                        onSortChanged: (StaffMetricsSortBy next) {
                          setState(() => _sortBy = next);
                        },
                        onToggleVarianceOnly: (bool next) {
                          setState(() => _varianceOnly = next);
                        },
                        onClearStaffFilter: () {
                          setState(() => _selectedStaffIdForShifts = null);
                        },
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        'Cashier Metrics (${visibleStaff.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (visibleStaff.isEmpty)
                        _EmptySectionCard(
                          key: const ValueKey<String>('staff_metrics_empty'),
                          message: _varianceOnly
                              ? 'No cashiers have cash variance alerts in this date range.'
                              : 'No cashier sales or shifts recorded for this date range.',
                        )
                      else
                        for (final row in visibleStaff)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _StaffPerformanceCard(
                              row: row,
                              onInspect: () => _openStaffDetailDialog(
                                row,
                                summary.shiftSummaries,
                              ),
                            ),
                          ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        'Shift Handover & Variance (${visibleShifts.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (visibleShifts.isEmpty)
                        _EmptySectionCard(
                          key: const ValueKey<String>('shift_summaries_empty'),
                          message: _varianceOnly
                              ? 'No shifts with non-zero variance in this selection.'
                              : 'No cash-drawer shifts in this date range.',
                        )
                      else
                        for (final shift in visibleShifts)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _ShiftSummaryCard(shift: shift),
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

class _DateRangeFilterBar extends StatelessWidget {
  const _DateRangeFilterBar({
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
                key: ValueKey<String>(
                  'staff_report_preset_${item.preset.name}',
                ),
                label: Text(item.label),
                selected: selected == item.preset,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => onSelectPreset(item.preset),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            _rangeCaption(),
            key: const ValueKey<String>('staff_report_range_caption'),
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

class _StoreStaffSummaryCard extends StatelessWidget {
  const _StoreStaffSummaryCard({required this.summary});

  final StaffPerformanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final varianceColor = summary.closedShifts == 0
        ? AppColors.textSecondary
        : summary.netVariancePaise == 0
            ? AppColors.primary
            : summary.netVariancePaise < 0
                ? AppColors.danger
                : AppColors.warning;

    return Container(
      key: const ValueKey<String>('staff_reports_summary_card'),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: AppColors.primary,
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.groups_2_outlined,
                  color: AppColors.cream,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Store Counter & Drawer Rollup',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppTokens.spaceSm,
              crossAxisSpacing: AppTokens.spaceSm,
              childAspectRatio: 2.0,
              children: <Widget>[
                _SummaryMetricBox(
                  key: const ValueKey<String>('staff_summary_sales'),
                  label: 'Final Sales',
                  value: PaiseFormatter.format(summary.totalSalesPaise),
                  subtitle: '${summary.totalFinalBills} bills',
                ),
                _SummaryMetricBox(
                  key: const ValueKey<String>('staff_summary_bph'),
                  label: 'Bills / Hour',
                  value: summary.formatStoreBillsPerHour(),
                  subtitle: StaffMetricsFormatters.formatDurationSeconds(
                    summary.totalShiftSeconds,
                  ),
                ),
                _SummaryMetricBox(
                  key: const ValueKey<String>('staff_summary_basket'),
                  label: 'Avg Basket',
                  value: summary.formatStoreAvgBasket(),
                  subtitle: '${summary.totalShifts} shifts',
                ),
                _SummaryMetricBox(
                  key: const ValueKey<String>('staff_summary_variance'),
                  label: 'Net Variance',
                  value: summary.formatNetVariance(),
                  valueColor: varianceColor,
                  subtitle:
                      'Short ${PaiseFormatter.format(summary.totalShortagePaise)} • '
                      'Over ${PaiseFormatter.format(summary.totalExcessPaise)}',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetricBox extends StatelessWidget {
  const _SummaryMetricBox({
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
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

class _SortAndFilterBar extends StatelessWidget {
  const _SortAndFilterBar({
    required this.sortBy,
    required this.varianceOnly,
    required this.selectedStaffId,
    required this.onSortChanged,
    required this.onToggleVarianceOnly,
    required this.onClearStaffFilter,
  });

  final StaffMetricsSortBy sortBy;
  final bool varianceOnly;
  final int? selectedStaffId;
  final ValueChanged<StaffMetricsSortBy> onSortChanged;
  final ValueChanged<bool> onToggleVarianceOnly;
  final VoidCallback onClearStaffFilter;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppTokens.spaceXs,
      runSpacing: AppTokens.spaceXs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final mode in StaffMetricsSortBy.values)
          ChoiceChip(
            key: ValueKey<String>('staff_sort_${mode.name}'),
            label: Text(mode.label),
            selected: sortBy == mode,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onSortChanged(mode),
          ),
        FilterChip(
          key: const ValueKey<String>('staff_filter_variance_only'),
          label: const Text('Variance Alerts'),
          selected: varianceOnly,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onSelected: onToggleVarianceOnly,
        ),
        if (selectedStaffId != null)
          ActionChip(
            key: const ValueKey<String>('staff_clear_shift_filter_chip'),
            label: const Text('Clear Shift Filter'),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onPressed: onClearStaffFilter,
          ),
      ],
    );
  }
}

class _StaffPerformanceCard extends StatelessWidget {
  const _StaffPerformanceCard({
    required this.row,
    required this.onInspect,
  });

  final StaffPerformanceRow row;
  final VoidCallback onInspect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roleColor = _roleColor(row.role);
    final varianceColor = row.closedShiftCount == 0
        ? AppColors.textSecondary
        : row.netVariancePaise == 0
            ? AppColors.primary
            : row.netVariancePaise < 0
                ? AppColors.danger
                : AppColors.warning;

    return Card(
      key: ValueKey<String>('staff_metric_card_${row.staffId}'),
      child: InkWell(
        onTap: onInspect,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(_roleIcon(row.role), color: roleColor, size: 20),
                  const SizedBox(width: AppTokens.spaceXs),
                  Expanded(
                    child: Text(
                      row.staffName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: roleColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    ),
                    child: Text(
                      row.role.displayLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: roleColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Wrap(
                spacing: AppTokens.spaceMd,
                runSpacing: AppTokens.spaceXs,
                children: <Widget>[
                  _KeyValueStat(
                    key: ValueKey<String>('staff_sales_${row.staffId}'),
                    label: 'Sales',
                    value:
                        '${PaiseFormatter.format(row.finalSalesPaise)} (${row.finalBillCount})',
                  ),
                  _KeyValueStat(
                    key: ValueKey<String>('staff_bph_${row.staffId}'),
                    label: 'Bills/hr',
                    value: row.formatBillsPerHour(),
                  ),
                  _KeyValueStat(
                    key: ValueKey<String>('staff_basket_${row.staffId}'),
                    label: 'Avg Basket',
                    value: row.formatAvgBasket(),
                  ),
                  _KeyValueStat(
                    key: ValueKey<String>('staff_variance_${row.staffId}'),
                    label: 'Variance',
                    value: row.formatNetVariance(),
                    valueColor: varianceColor,
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Shifts: ${row.shiftCount} (${row.formatDuration()}) • '
                'Cash ${PaiseFormatter.format(row.cashSalesPaise)} • '
                'UPI ${PaiseFormatter.format(row.upiSalesPaise)} • '
                'Khata ${PaiseFormatter.format(row.khataSalesPaise)}',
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

class _ShiftSummaryCard extends StatelessWidget {
  const _ShiftSummaryCard({required this.shift});

  final ShiftSummaryRow shift;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final varianceColor = (shift.isOpen || shift.variancePaise == null)
        ? AppColors.textSecondary
        : shift.variancePaise == 0
            ? AppColors.primary
            : shift.variancePaise! < 0
                ? AppColors.danger
                : AppColors.warning;

    return Card(
      key: ValueKey<String>('shift_summary_card_${shift.shiftId}'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${shift.shiftNo} • ${shift.staffName}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  shift.status.displayLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: shift.isOpen
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Duration ${shift.formatDuration()} • '
              '${shift.billCount} bills (${PaiseFormatter.format(shift.salesPaise)}) • '
              '${shift.formatBillsPerHour()} • Avg ${shift.formatAvgBasket()}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    shift.expectedCashPaise != null &&
                            shift.countedCashPaise != null
                        ? 'Expected ${PaiseFormatter.format(shift.expectedCashPaise!)} • '
                            'Counted ${PaiseFormatter.format(shift.countedCashPaise!)}'
                        : 'Opening Float ${PaiseFormatter.format(shift.openingCashPaise)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Text(
                  shift.formatVarianceLabel(),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: varianceColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (shift.handoverToName != null &&
                shift.handoverToName!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                'Handed over to ${shift.handoverToName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KeyValueStat extends StatelessWidget {
  const _KeyValueStat({
    required this.label,
    required this.value,
    this.valueColor,
    super.key,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.spaceXs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySectionCard extends StatelessWidget {
  const _EmptySectionCard({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ),
    );
  }
}

Color _roleColor(StaffRole role) => switch (role) {
      StaffRole.owner => AppColors.primary,
      StaffRole.manager => AppColors.primary,
      StaffRole.cashier => AppColors.textSecondary,
    };

IconData _roleIcon(StaffRole role) => switch (role) {
      StaffRole.owner => Icons.admin_panel_settings_outlined,
      StaffRole.manager => Icons.manage_accounts_outlined,
      StaffRole.cashier => Icons.person_outline,
    };
