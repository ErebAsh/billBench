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

    final created = await showDialog<ShopExpenseRow>(
      context: context,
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
    final confirmedReason = await showDialog<String>(
      context: context,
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
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      if (filteredEntries.isEmpty)
                        Card(
                          key: const ValueKey<String>('expenses_empty_card'),
                          child: Padding(
                            padding: const EdgeInsets.all(AppTokens.spaceLg),
                            child: Text(
                              'No expense entries recorded in this filter.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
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
                key: ValueKey<String>('expense_preset_${item.preset.name}'),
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

class _ExpensesSummaryCard extends StatelessWidget {
  const _ExpensesSummaryCard({required this.summary});

  final ExpenseBookSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey<String>('expenses_summary_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Expense & Petty Cash Summary',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceMd,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                _ExpenseKpi(
                  key: const ValueKey<String>('expense_kpi_total'),
                  label: 'Total Posted',
                  value: PaiseFormatter.format(summary.totalPostedPaise),
                  subtitle: '${summary.postedCount} active'
                      '${summary.voidedCount > 0 ? ' • ${summary.voidedCount} voided' : ''}',
                ),
                _ExpenseKpi(
                  key: const ValueKey<String>('expense_kpi_cash_drawer'),
                  label: 'Cash Drawer (Petty)',
                  value: PaiseFormatter.format(summary.cashDrawerOutflowsPaise),
                  valueColor: AppColors.warning,
                  subtitle: 'Reduces expected cash',
                ),
                _ExpenseKpi(
                  key: const ValueKey<String>('expense_kpi_bank_upi'),
                  label: 'Bank / UPI',
                  value: PaiseFormatter.format(summary.bankUpiOutflowsPaise),
                  subtitle: 'Non-drawer operating cost',
                ),
              ],
            ),
            if (summary.totalsByCategory.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Wrap(
                spacing: AppTokens.spaceXs,
                runSpacing: AppTokens.spaceXs,
                children: summary.totalsByCategory.entries.map((entry) {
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
          ],
        ),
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
      constraints: const BoxConstraints(minWidth: 136),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: AppColors.background,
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
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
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
    return Wrap(
      spacing: AppTokens.spaceXs,
      runSpacing: AppTokens.spaceXs,
      children: <Widget>[
        ChoiceChip(
          key: const ValueKey<String>('expense_filter_all'),
          label: const Text('All'),
          selected: selectedCategory == null,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onSelected: (_) => onSelectCategory(null),
        ),
        for (final cat in ExpenseCategory.values)
          ChoiceChip(
            key: ValueKey<String>('expense_filter_${cat.name}'),
            label: Text(cat.displayLabel),
            selected: selectedCategory == cat,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onSelectCategory(
              selectedCategory == cat ? null : cat,
            ),
          ),
        FilterChip(
          key: const ValueKey<String>('expense_filter_cash_drawer'),
          label: const Text('Cash Drawer Only'),
          selected: cashDrawerOnly,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onSelected: onToggleCashDrawerOnly,
        ),
      ],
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

    return Card(
      key: ValueKey<String>('expense_card_${row.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${row.expenseNo} • ${category.displayLabel}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      decoration: isVoided ? TextDecoration.lineThrough : null,
                      color: isVoided
                          ? AppColors.textSecondary
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  amountText,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    decoration: isVoided ? TextDecoration.lineThrough : null,
                    color: isVoided
                        ? AppColors.textSecondary
                        : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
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
                    key: ValueKey<String>('expense_closing_badge_${row.id}'),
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
              const SizedBox(height: AppTokens.spaceXs),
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
              const SizedBox(height: 2),
              Text(
                'Void reason: ${row.voidReason}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.danger,
                ),
              ),
            ],
            if (!isVoided) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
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
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text('Void'),
                ),
              ),
            ],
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
    return AlertDialog(
      key: const ValueKey<String>('expense_record_dialog'),
      title: const Text('Record Shop Expense'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Category',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: ExpenseCategory.values.map((cat) {
                return ChoiceChip(
                  key: ValueKey<String>('expense_cat_${cat.name}'),
                  label: Text(cat.displayLabel),
                  selected: _category == cat,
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
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              children: ExpensePaymentMode.values.map((mode) {
                return ChoiceChip(
                  key: ValueKey<String>('expense_mode_${mode.name}'),
                  label: Text(mode.displayLabel),
                  selected: _paymentMode == mode,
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
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('expense_paid_to_field'),
              controller: _paidToCtrl,
              decoration: const InputDecoration(
                labelText: 'Paid To (Optional)',
                hintText: 'e.g. Tea stall / Landlord / BESCOM',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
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
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('expense_cancel_btn'),
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('expense_save_btn'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: _saving ? null : () => unawaited(_submit()),
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textOnAccent,
                  ),
                )
              : const Text('Save'),
        ),
      ],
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
    return AlertDialog(
      key: const ValueKey<String>('expense_void_dialog'),
      title: Text('Void ${expense.expenseNo}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Amount: ${PaiseFormatter.format(expense.amountPaise)} • '
            '${ExpenseCategory.fromDbValue(expense.category).displayLabel}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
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
        ],
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('expense_void_confirm_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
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
          child: const Text('Void Expense'),
        ),
      ],
    );
  }
}
