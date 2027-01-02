// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected shop operating expense & petty-cash book (`Phase 129`).
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;
  ExpenseCategory? _selectedCategory;
  bool _cashDrawerOnly = false;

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

  Future<void> _openRecordExpenseDialog() async {
    final defaultDate = _activeRange().startDate == _activeRange().endDateInclusive
        ? _activeRange().startPrefix
        : ref.read(appClockProvider).todayBusinessDate();

    final created = await showModalBottomSheet<ShopExpenseRow>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordExpenseDialog(initialDate: defaultDate),
    );
    if (created == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Recorded ${created.expenseNo} (${PaiseFormatter.format(created.amountPaise)})',
          ),
        ),
      );
  }

  Future<void> _promptVoidExpense(ShopExpenseRow expense) async {
    final confirmedReason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _VoidExpenseDialog(expense: expense),
    );
    if (confirmedReason == null || !mounted) return;

    try {
      await ref.read(expenseRepositoryProvider).voidExpense(
            expenseId: expense.id,
            reason: confirmedReason,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text('Voided ${expense.expenseNo}.')),
        );
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final summaryAsync = ref.watch(expenseSummaryProvider(range));

    return AppShell(
      title: 'Expenses & Petty Cash',
      useScreenPadding: false,
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('expense_add_btn'),
        label: 'Record Expense',
        icon: Icons.add_card_outlined,
        onPressed: () => unawaited(_openRecordExpenseDialog()),
      ),
      body: Column(
        children: <Widget>[
          _ExpenseDateBar(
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
            child: summaryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to load expenses: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (ExpenseBookSummary summary) {
                final filteredEntries = summary.entries.where((ShopExpenseRow row) {
                  if (_selectedCategory != null &&
                      ExpenseCategory.fromDbValue(row.category) !=
                          _selectedCategory) {
                    return false;
                  }
                  if (_cashDrawerOnly &&
                      ExpensePaymentMode.fromDbValue(row.paymentMode) !=
                          ExpensePaymentMode.cashDrawer) {
                    return false;
                  }
                  return true;
                }).toList(growable: false);

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.screenMargin,
                    AppTokens.screenMargin,
                    AppTokens.spaceXl * 2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _ExpensesSummaryCard(summary: summary),
                      const SizedBox(height: AppTokens.spaceMd),
                      _ExpenseFilterStrip(
                        selectedCategory: _selectedCategory,
                        cashDrawerOnly: _cashDrawerOnly,
                        onSelectCategory: (ExpenseCategory? cat) {
                          setState(() => _selectedCategory = cat);
                        },
                        onToggleCashDrawerOnly: (bool next) {
                          setState(() => _cashDrawerOnly = next);
                        },
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        'Expense Vouchers (${filteredEntries.length})',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (filteredEntries.isEmpty)
                        Container(
                          key: const ValueKey<String>('expenses_empty_card'),
                          padding: const EdgeInsets.all(AppTokens.spaceLg),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.borderSubtle),
                          ),
                          child: Column(
                            children: <Widget>[
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.cream.withValues(alpha: 0.65),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.receipt_long_outlined,
                                  color: AppColors.secondary,
                                ),
                              ),
                              const SizedBox(height: AppTokens.spaceSm),
                              Text(
                                'No expense entries recorded in this filter.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final row in filteredEntries)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppTokens.spaceSm),
                            child: _ExpenseEntryCard(
                              row: row,
                              onVoid: () => unawaited(_promptVoidExpense(row)),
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

class _ExpenseDateBar extends StatelessWidget {
  const _ExpenseDateBar({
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
                      key: ValueKey<String>(
                        'expense_preset_${item.preset.name}',
                      ),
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

class _ExpensesSummaryCard extends StatelessWidget {
  const _ExpensesSummaryCard({required this.summary});

  final ExpenseBookSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey<String>('expenses_summary_card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Dark Forest headline band
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            color: AppColors.primary,
            child: Row(
              key: const ValueKey<String>('expense_kpi_total'),
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Total Posted',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.cream.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        PaiseFormatter.format(summary.totalPostedPaise),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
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
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    '${summary.postedCount} active'
                    '${summary.voidedCount > 0 ? ' • ${summary.voidedCount} voided' : ''}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.cream,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Side-by-side Cash Drawer vs Bank/UPI KPIs
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ExpenseKpi(
                        key: const ValueKey<String>('expense_kpi_cash_drawer'),
                        label: 'Cash Drawer (Petty)',
                        value: PaiseFormatter.format(
                          summary.cashDrawerOutflowsPaise,
                        ),
                        valueColor: AppColors.warning,
                        subtitle: 'Reduces expected cash',
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: _ExpenseKpi(
                        key: const ValueKey<String>('expense_kpi_bank_upi'),
                        label: 'Bank / UPI',
                        value: PaiseFormatter.format(
                          summary.bankUpiOutflowsPaise,
                        ),
                        subtitle: 'Non-drawer operating cost',
                      ),
                    ),
                  ],
                ),
                if (summary.totalsByCategory.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceSm + 2),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: summary.totalsByCategory.entries.map((entry) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusPill,
                          ),
                        ),
                        child: Text(
                          '${entry.key.displayLabel}: ${PaiseFormatter.format(entry.value)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseKpi extends StatelessWidget {
  const _ExpenseKpi({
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
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: valueColor ?? AppColors.primary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 1),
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

class _ExpenseFilterStrip extends StatelessWidget {
  const _ExpenseFilterStrip({
    required this.selectedCategory,
    required this.cashDrawerOnly,
    required this.onSelectCategory,
    required this.onToggleCashDrawerOnly,
  });

  final ExpenseCategory? selectedCategory;
  final bool cashDrawerOnly;
  final ValueChanged<ExpenseCategory?> onSelectCategory;
  final ValueChanged<bool> onToggleCashDrawerOnly;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          ChoiceChip(
            key: const ValueKey<String>('expense_filter_all'),
            label: const Text('All'),
            selected: selectedCategory == null,
            selectedColor: AppColors.primary,
            checkmarkColor: Colors.white,
            labelStyle: TextStyle(
              fontWeight: FontWeight.w700,
              color: selectedCategory == null
                  ? Colors.white
                  : AppColors.textPrimary,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onSelectCategory(null),
          ),
          const SizedBox(width: 6),
          for (final cat in ExpenseCategory.values) ...<Widget>[
            ChoiceChip(
              key: ValueKey<String>('expense_filter_${cat.name}'),
              label: Text(cat.displayLabel),
              selected: selectedCategory == cat,
              selectedColor: AppColors.primary,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: selectedCategory == cat
                    ? Colors.white
                    : AppColors.textPrimary,
              ),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => onSelectCategory(
                selectedCategory == cat ? null : cat,
              ),
            ),
            const SizedBox(width: 6),
          ],
          FilterChip(
            key: const ValueKey<String>('expense_filter_cash_drawer'),
            label: const Text('Cash Drawer Only'),
            selected: cashDrawerOnly,
            selectedColor: AppColors.warningSoft,
            checkmarkColor: AppColors.warning,
            labelStyle: TextStyle(
              fontWeight: FontWeight.w700,
              color: cashDrawerOnly
                  ? AppColors.warning
                  : AppColors.textPrimary,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: onToggleCashDrawerOnly,
          ),
        ],
      ),
    );
  }
}

class _ExpenseEntryCard extends StatelessWidget {
  const _ExpenseEntryCard({
    required this.row,
    required this.onVoid,
  });

  final ShopExpenseRow row;
  final VoidCallback onVoid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = ExpenseCategory.fromDbValue(row.category);
    final mode = ExpensePaymentMode.fromDbValue(row.paymentMode);
    final isVoided =
        ExpenseStatus.fromDbValue(row.status) == ExpenseStatus.voided;
    final amountText = PaiseFormatter.format(row.amountPaise);
    final stripeColor = isVoided
        ? AppColors.danger
        : (mode == ExpensePaymentMode.cashDrawer
            ? AppColors.warning
            : AppColors.secondary);

    return Container(
      key: ValueKey<String>('expense_card_${row.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isVoided
              ? AppColors.dangerBorder.withValues(alpha: 0.7)
              : AppColors.borderSubtle,
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: <Widget>[
            Container(width: 4, color: stripeColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${row.expenseNo} • ${category.displayLabel}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              decoration:
                                  isVoided ? TextDecoration.lineThrough : null,
                              color: isVoided
                                  ? AppColors.textSecondary
                                  : AppColors.primary,
                            ),
                          ),
                        ),
                        Text(
                          amountText,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            decoration:
                                isVoided ? TextDecoration.lineThrough : null,
                            color: isVoided
                                ? AppColors.textSecondary
                                : AppColors.textPrimary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        _PillBadge(
                          label: mode.displayLabel,
                          color: mode == ExpensePaymentMode.cashDrawer
                              ? AppColors.warning
                              : AppColors.primary,
                        ),
                        Text(
                          row.businessDate,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (row.dayClosingId != null)
                          _PillBadge(
                            key: ValueKey<String>(
                              'expense_closing_badge_${row.id}',
                            ),
                            label: 'Linked to Closing',
                            color: AppColors.primary,
                          ),
                        if (isVoided)
                          const _PillBadge(
                            label: 'Voided',
                            color: AppColors.danger,
                          ),
                      ],
                    ),
                    if (row.paidTo != null || row.note != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        <String>[
                          if (row.paidTo != null) 'Paid to ${row.paidTo}',
                          if (row.note != null) row.note!,
                        ].join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    if (isVoided && row.voidReason != null) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        'Void reason: ${row.voidReason}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (!isVoided) ...<Widget>[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: ValueKey<String>('expense_void_btn_${row.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            minimumSize: const Size(
                              AppTokens.minTouchTarget,
                              AppTokens.minTouchTarget,
                            ),
                          ),
                          onPressed: onVoid,
                          icon: const Icon(Icons.cancel_outlined, size: 17),
                          label: const Text(
                            'Void',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.color,
    super.key,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _RecordExpenseDialog extends ConsumerStatefulWidget {
  const _RecordExpenseDialog({required this.initialDate});

  final String initialDate;

  @override
  ConsumerState<_RecordExpenseDialog> createState() =>
      _RecordExpenseDialogState();
}

class _RecordExpenseDialogState extends ConsumerState<_RecordExpenseDialog> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _paidToCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  ExpenseCategory _category = ExpenseCategory.pettyCash;
  ExpensePaymentMode _paymentMode = ExpensePaymentMode.cashDrawer;
  late String _businessDate;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _businessDate = widget.initialDate;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _paidToCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amountPaise = PaiseFormatter.parseInput(_amountCtrl.text.trim()) ?? 0;
    if (amountPaise <= 0) {
      setState(() => _errorMessage = 'Enter a positive expense amount.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final activeShift = ref.read(openShiftProvider).asData?.value;
      final actor = ref.read(effectiveStaffActorProvider);
      final saved = await ref.read(expenseRepositoryProvider).recordExpense(
            RecordExpenseInput(
              businessDate: _businessDate,
              category: _category,
              paymentMode: _paymentMode,
              amountPaise: amountPaise,
              paidTo: _paidToCtrl.text,
              note: _noteCtrl.text,
              shiftId: activeShift?.id,
              staffId: actor.id > 0 ? actor.id : null,
              staffNameSnapshot: actor.name,
            ),
          );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = err.message;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = 'Unable to record expense: $err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('expense_record_dialog'),
      padding: EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        12,
        AppTokens.spaceLg,
        AppTokens.spaceLg + bottomInset,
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
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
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
                      Icons.add_card_rounded,
                      color: AppColors.primary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm + 2),
                  Expanded(
                    child: Text(
                      'Record Shop Expense',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Category',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ExpenseCategory.values.map((cat) {
                  final selected = _category == cat;
                  return ChoiceChip(
                    key: ValueKey<String>('expense_cat_${cat.name}'),
                    label: Text(cat.displayLabel),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    checkmarkColor: Colors.white,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) {
                      setState(() {
                        _category = cat;
                        _paymentMode = cat.defaultPaymentMode;
                      });
                    },
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Paid From',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Wrap(
                spacing: 6,
                children: ExpensePaymentMode.values.map((mode) {
                  final selected = _paymentMode == mode;
                  return ChoiceChip(
                    key: ValueKey<String>('expense_mode_${mode.name}'),
                    label: Text(mode.displayLabel),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    checkmarkColor: Colors.white,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _paymentMode = mode),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              TextField(
                key: const ValueKey<String>('expense_amount_field'),
                controller: _amountCtrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount (₹) *',
                  prefixText: '₹ ',
                  hintText: '0.00',
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('expense_paid_to_field'),
                controller: _paidToCtrl,
                decoration: const InputDecoration(
                  labelText: 'Paid To (Optional)',
                  hintText: 'e.g. Tea stall / Landlord / BESCOM',
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('expense_note_field'),
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (Optional)',
                  hintText: 'Receipt or bill reference',
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _errorMessage!,
                  key: const ValueKey<String>('expense_form_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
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
                        key: const ValueKey<String>('expense_cancel_btn'),
                        onPressed:
                            _saving ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: FilledButton(
                        key: const ValueKey<String>('expense_save_btn'),
                        onPressed: _saving ? null : () => unawaited(_submit()),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.textOnAccent,
                                ),
                              )
                            : const Text(
                                'Save',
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
  }
}

class _VoidExpenseDialog extends StatefulWidget {
  const _VoidExpenseDialog({required this.expense});

  final ShopExpenseRow expense;

  @override
  State<_VoidExpenseDialog> createState() => _VoidExpenseDialogState();
}

class _VoidExpenseDialogState extends State<_VoidExpenseDialog> {
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expense = widget.expense;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('expense_void_dialog'),
      padding: EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        12,
        AppTokens.spaceLg,
        AppTokens.spaceLg + bottomInset,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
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
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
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
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.cancel_outlined,
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Void ${expense.expenseNo}?',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Amount: ${PaiseFormatter.format(expense.amountPaise)} • '
                '${ExpenseCategory.fromDbValue(expense.category).displayLabel}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.bodyText,
                    ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('expense_void_reason_field'),
              controller: _reasonCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Void Reason *',
                hintText: 'e.g. Duplicate entry',
                errorText: _error,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: FilledButton(
                      key: const ValueKey<String>('expense_void_confirm_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        final reason = _reasonCtrl.text.trim();
                        if (reason.isEmpty) {
                          setState(() => _error = 'Reason is required.');
                          return;
                        }
                        Navigator.of(context).pop(reason);
                      },
                      child: const Text(
                        'Void Expense',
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
    );
  }
}
