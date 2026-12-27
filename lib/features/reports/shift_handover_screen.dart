// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Action mode while closing an active cash-drawer shift.
enum _ShiftClosingAction {
  close('Close Shift'),
  handover('Handover Shift');

  const _ShiftClosingAction(this.label);

  final String label;
}

/// Blind cash-drawer shift opening, denomination counting (`₹500` down to
/// `50p` coins), handover, and expected-vs-counted variance report (`Phase 123`).
class ShiftHandoverScreen extends ConsumerStatefulWidget {
  const ShiftHandoverScreen({super.key});

  @override
  ConsumerState<ShiftHandoverScreen> createState() =>
      _ShiftHandoverScreenState();
}

class _ShiftHandoverScreenState extends ConsumerState<ShiftHandoverScreen> {
  final Map<int, TextEditingController> _denomControllers =
      <int, TextEditingController>{};
  final TextEditingController _cashOutController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _handoverNameController = TextEditingController();

  _ShiftClosingAction _closingAction = _ShiftClosingAction.close;
  int? _selectedIncomingStaffId;
  int? _suggestedFloatPaise;
  bool _submitting = false;
  String? _errorMessage;
  ShiftReconciliationResult? _lastResult;

  @override
  void initState() {
    super.initState();
    for (final denom in kDrawerDenominationPaise) {
      _denomControllers[denom] = TextEditingController();
    }
    unawaited(_loadSuggestedFloat());
  }

  @override
  void dispose() {
    for (final c in _denomControllers.values) {
      c.dispose();
    }
    _cashOutController.dispose();
    _notesController.dispose();
    _handoverNameController.dispose();
    super.dispose();
  }

  Future<void> _loadSuggestedFloat() async {
    try {
      final floatPaise = await ref
          .read(shiftRepositoryProvider)
          .getSuggestedOpeningFloatPaise();
      if (!mounted) return;
      setState(() => _suggestedFloatPaise = floatPaise);
    } catch (_) {
      // Ignore optional suggestion failure cleanly.
    }
  }

  CashDenominationCount _currentDenomCount() {
    final map = <int, int>{};
    for (final denom in kDrawerDenominationPaise) {
      final raw = _denomControllers[denom]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = int.tryParse(raw);
      if (parsed == null || parsed < 0) {
        throw ValidationFailure(
          'Enter a valid non-negative count for ${formatDenominationLabel(denom)}.',
        );
      }
      map[denom] = parsed;
    }
    return CashDenominationCount(map);
  }

  int _previewDenomTotalPaise() {
    var total = 0;
    for (final denom in kDrawerDenominationPaise) {
      final parsed = int.tryParse(_denomControllers[denom]!.text.trim());
      if (parsed != null && parsed > 0) {
        total += denom * parsed;
      }
    }
    return total;
  }

  void _stepDenom(int denomPaise, int delta) {
    final ctrl = _denomControllers[denomPaise]!;
    final current = int.tryParse(ctrl.text.trim()) ?? 0;
    final next = (current + delta).clamp(0, 99999);
    setState(() {
      ctrl.text = next == 0 ? '' : '$next';
      _errorMessage = null;
    });
  }

  void _clearCounters() {
    for (final ctrl in _denomControllers.values) {
      ctrl.clear();
    }
    _cashOutController.clear();
    _notesController.clear();
    _handoverNameController.clear();
  }

  void _prefillSuggestedFloat(int floatPaise) {
    _clearCounters();
    var remaining = floatPaise;
    for (final denom in kDrawerDenominationPaise) {
      final qty = remaining ~/ denom;
      if (qty > 0) {
        _denomControllers[denom]!.text = '$qty';
        remaining -= qty * denom;
      }
    }
    setState(() => _errorMessage = null);
  }

  Future<void> _openShift() async {
    final actor = ref.read(effectiveStaffActorProvider);
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final counts = _currentDenomCount();
      await ref.read(shiftRepositoryProvider).openShift(
            OpenShiftInput(
              staffId: actor.id > 0 ? actor.id : null,
              staffName: actor.name,
              denominations: counts,
              notes: _notesController.text,
            ),
          );
      if (!mounted) return;
      _clearCounters();
      setState(() {
        _submitting = false;
        _lastResult = null;
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = error.message;
      });
    }
  }

  Future<void> _submitCloseOrHandover(
    CashShiftRow openShift,
    List<StaffProfileRow> activeStaff,
  ) async {
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final counts = _currentDenomCount();
      final cashOutRaw = _cashOutController.text.trim();
      final cashOutPaise =
          cashOutRaw.isEmpty ? 0 : (PaiseFormatter.parseInput(cashOutRaw) ?? -1);
      if (cashOutPaise < 0) {
        throw const ValidationFailure(
          'Enter a valid non-negative cash paid out amount.',
        );
      }

      final repo = ref.read(shiftRepositoryProvider);
      final ShiftReconciliationResult result;
      if (_closingAction == _ShiftClosingAction.close) {
        result = await repo.closeShift(
          CloseShiftInput(
            shiftId: openShift.id,
            denominations: counts,
            cashOutPaise: cashOutPaise,
            notes: _notesController.text,
          ),
        );
      } else {
        StaffProfileRow? matchedStaff;
        for (final s in activeStaff) {
          if (s.id == _selectedIncomingStaffId) {
            matchedStaff = s;
            break;
          }
        }
        final incomingName =
            matchedStaff?.name ?? _handoverNameController.text.trim();
        result = await repo.handoverShift(
          HandoverShiftInput(
            outgoingShiftId: openShift.id,
            incomingStaffId: matchedStaff?.id,
            incomingStaffName: incomingName,
            denominations: counts,
            cashOutPaise: cashOutPaise,
            notes: _notesController.text,
          ),
        );
        if (matchedStaff != null && mounted) {
          ref.read(activeStaffProvider.notifier).signIn(
                StaffRepository.toActor(matchedStaff),
              );
        }
      }

      if (!mounted) return;
      _clearCounters();
      setState(() {
        _submitting = false;
        _lastResult = result;
        _suggestedFloatPaise = result.closedShift.countedCashPaise;
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final openShiftAsync = ref.watch(openShiftProvider);
    final historyAsync = ref.watch(shiftHistoryProvider);
    final staffList =
        ref.watch(activeStaffListProvider).asData?.value ??
            const <StaffProfileRow>[];
    final openShift = openShiftAsync.asData?.value;
    final history =
        historyAsync.asData?.value ?? const <CashShiftRow>[];
    final countedTotal = _previewDenomTotalPaise();

    return AppShell(
      title: 'Cash Drawer & Shifts',
      useScreenPadding: false,
      bottomCta: openShift == null
          ? CounterButton.primaryCta(
              key: const ValueKey<String>('shift_open_btn'),
              label: 'Open Shift (${PaiseFormatter.format(countedTotal)})',
              icon: Icons.lock_open_outlined,
              isLoading: _submitting,
              onPressed: () => unawaited(_openShift()),
            )
          : CounterButton.primaryCta(
              key: const ValueKey<String>('shift_submit_btn'),
              label: _closingAction == _ShiftClosingAction.close
                  ? 'Submit Blind Close (${PaiseFormatter.format(countedTotal)})'
                  : 'Complete Handover (${PaiseFormatter.format(countedTotal)})',
              icon: Icons.fact_check_outlined,
              isLoading: _submitting,
              onPressed: () =>
                  unawaited(_submitCloseOrHandover(openShift, staffList)),
            ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
          if (_errorMessage != null) ...<Widget>[
            Container(
              key: const ValueKey<String>('shift_error_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Text(
                _errorMessage!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
          if (_lastResult != null) ...<Widget>[
            _VarianceReportCard(result: _lastResult!),
            const SizedBox(height: AppTokens.cardGap),
          ],
          if (openShift != null) ...<Widget>[
            _OpenShiftBlindBanner(openShift: openShift),
            const SizedBox(height: AppTokens.cardGap),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                ChoiceChip(
                  key: const ValueKey<String>('shift_mode_close'),
                  label: const Text('Close Shift'),
                  selected: _closingAction == _ShiftClosingAction.close,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(
                    () => _closingAction = _ShiftClosingAction.close,
                  ),
                ),
                ChoiceChip(
                  key: const ValueKey<String>('shift_mode_handover'),
                  label: const Text('Handover to Next Staff'),
                  selected: _closingAction == _ShiftClosingAction.handover,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(
                    () => _closingAction = _ShiftClosingAction.handover,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            if (_closingAction == _ShiftClosingAction.handover) ...<Widget>[
              if (staffList.isNotEmpty)
                DropdownButtonFormField<int>(
                  key: const ValueKey<String>('shift_handover_staff_dropdown'),
                  initialValue: _selectedIncomingStaffId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Incoming Cashier / Manager *',
                  ),
                  items: <DropdownMenuItem<int>>[
                    for (final s in staffList)
                      DropdownMenuItem<int>(
                        value: s.id,
                        child: Text(
                          '${s.name} (${StaffRole.fromDbValue(s.role).displayLabel})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (int? id) => setState(() {
                    _selectedIncomingStaffId = id;
                    _errorMessage = null;
                  }),
                )
              else
                TextField(
                  key: const ValueKey<String>('shift_handover_name_field'),
                  controller: _handoverNameController,
                  decoration: const InputDecoration(
                    labelText: 'Incoming Staff Name *',
                    hintText: 'e.g. Meera Manager',
                  ),
                ),
              const SizedBox(height: AppTokens.spaceMd),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('shift_cash_out_field'),
                    controller: _cashOutController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Cash Paid Out (Opt.)',
                      prefixText: '₹ ',
                      hintText: '0.00',
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('shift_notes_field'),
                    controller: _notesController,
                    decoration: const InputDecoration(
                      labelText: 'Shift Note (Opt.)',
                      hintText: 'e.g. Evening handover',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.cardGap),
          ] else ...<Widget>[
            Container(
              key: const ValueKey<String>('shift_no_open_card'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Start New Drawer Shift',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  Text(
                    'Count your opening cash float below (`₹500` down to coins) before billing.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                  if (_suggestedFloatPaise != null &&
                      _suggestedFloatPaise! > 0) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: CounterButton(
                        key: const ValueKey<String>('shift_use_last_float_btn'),
                        label:
                            'Use Last Close (${PaiseFormatter.format(_suggestedFloatPaise!)})',
                        variant: CounterButtonVariant.secondary,
                        onPressed: () =>
                            _prefillSuggestedFloat(_suggestedFloatPaise!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
          _DenominationCounterCard(
            controllers: _denomControllers,
            totalPaise: countedTotal,
            onStep: _stepDenom,
            onChanged: () => setState(() => _errorMessage = null),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          Text(
            'Shift History (${history.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (history.isEmpty)
            Text(
              'No shifts recorded yet.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            )
          else
            for (final shift in history) ...<Widget>[
              _ShiftHistoryTile(shift: shift),
              const SizedBox(height: AppTokens.spaceSm),
            ],
          ],
        ),
      ),
    );
  }
}

class _OpenShiftBlindBanner extends StatelessWidget {
  const _OpenShiftBlindBanner({required this.openShift});

  final CashShiftRow openShift;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('shift_blind_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.visibility_off_outlined, color: AppColors.warning),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  '${openShift.shiftNo} Open • ${openShift.staffNameSnapshot}',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            'Blind Count Active: Expected drawer balance stays hidden until submitted. '
            'Opening Float: ${PaiseFormatter.format(openShift.openingCashPaise)}.',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _DenominationCounterCard extends StatelessWidget {
  const _DenominationCounterCard({
    required this.controllers,
    required this.totalPaise,
    required this.onStep,
    required this.onChanged,
  });

  final Map<int, TextEditingController> controllers;
  final int totalPaise;
  final void Function(int denomPaise, int delta) onStep;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Denomination Cash Counter',
                  style: textTheme.titleMedium,
                ),
              ),
              Text(
                PaiseFormatter.format(totalPaise),
                key: const ValueKey<String>('shift_counted_total_text'),
                style: textTheme.titleMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          for (final denom in kDrawerDenominationPaise) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceXs),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 64,
                    child: Text(
                      formatDenominationLabel(denom),
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey<String>('shift_denom_dec_$denom'),
                    tooltip: 'Decrease',
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => onStep(denom, -1),
                  ),
                  SizedBox(
                    width: 64,
                    child: TextField(
                      key: ValueKey<String>('shift_denom_input_$denom'),
                      controller: controllers[denom],
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '0',
                        isDense: true,
                      ),
                      onChanged: (_) => onChanged(),
                    ),
                  ),
                  IconButton(
                    key: ValueKey<String>('shift_denom_inc_$denom'),
                    tooltip: 'Increase',
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => onStep(denom, 1),
                  ),
                  Expanded(
                    child: Text(
                      PaiseFormatter.format(
                        (int.tryParse(controllers[denom]!.text.trim()) ?? 0) *
                            denom,
                      ),
                      textAlign: TextAlign.right,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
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

class _VarianceReportCard extends StatelessWidget {
  const _VarianceReportCard({required this.result});

  final ShiftReconciliationResult result;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final b = result.breakdown;
    final (Color bg, Color border, Color fg) = b.isBalanced
        ? (AppColors.primarySoft, AppColors.primaryBorder, AppColors.primary)
        : (b.isShort
            ? (AppColors.dangerSoft, AppColors.dangerBorder, AppColors.danger)
            : (
                AppColors.warningSoft,
                AppColors.warningBorder,
                AppColors.warning,
              ));

    return Container(
      key: const ValueKey<String>('shift_variance_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${result.closedShift.shiftNo} Variance Report',
                  style: textTheme.titleMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                b.formatVarianceLabel(),
                key: const ValueKey<String>('shift_variance_label'),
                style: textTheme.titleSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          _MetricRow('Opening Float', PaiseFormatter.format(b.openingCashPaise)),
          _MetricRow('+ Cash Sales', PaiseFormatter.format(b.cashSalesPaise)),
          if (b.cashKhataRepaymentsPaise > 0)
            _MetricRow(
              '+ Khata Cash Repayments',
              PaiseFormatter.format(b.cashKhataRepaymentsPaise),
            ),
          if (b.cashRefundsPaise > 0)
            _MetricRow(
              '- Cash Refunds',
              '-${PaiseFormatter.format(b.cashRefundsPaise)}',
            ),
          if (b.cashOutPaise > 0)
            _MetricRow(
              '- Cash Paid Out',
              '-${PaiseFormatter.format(b.cashOutPaise)}',
            ),
          const Divider(height: AppTokens.spaceMd),
          _MetricRow(
            'Expected Drawer Cash',
            PaiseFormatter.format(b.expectedCashPaise),
            bold: true,
          ),
          _MetricRow(
            'Physical Counted Cash',
            PaiseFormatter.format(b.countedCashPaise),
            bold: true,
          ),
          if (result.openedNextShift != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Handed over cleanly to ${result.openedNextShift!.staffNameSnapshot} '
              '(${result.openedNextShift!.shiftNo}).',
              style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _ShiftHistoryTile extends StatelessWidget {
  const _ShiftHistoryTile({required this.shift});

  final CashShiftRow shift;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final status = ShiftStatus.fromDbValue(shift.status);
    final variance = shift.variancePaise;
    final varianceText = variance == null
        ? 'In Progress'
        : (variance == 0
            ? 'Matched'
            : (variance > 0
                ? '+${PaiseFormatter.format(variance)} Over'
                : '-${PaiseFormatter.format(variance.abs())} Short'));

    return Container(
      key: ValueKey<String>('shift_history_card_${shift.shiftNo}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${shift.shiftNo} • ${shift.staffNameSnapshot}',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  status == ShiftStatus.open
                      ? 'Opened Float: ${PaiseFormatter.format(shift.openingCashPaise)}'
                      : 'Expected ${PaiseFormatter.format(shift.expectedCashPaise ?? 0)} • '
                          'Counted ${PaiseFormatter.format(shift.countedCashPaise ?? 0)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Text(
            varianceText,
            style: textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: variance == null
                  ? AppColors.warning
                  : (variance == 0
                      ? AppColors.primary
                      : (variance < 0 ? AppColors.danger : AppColors.warning)),
            ),
          ),
        ],
      ),
    );
  }
}
