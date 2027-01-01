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
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm + 2,
          AppTokens.screenMargin,
          AppTokens.spaceLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
          if (_errorMessage != null) ...<Widget>[
            Container(
              key: const ValueKey<String>('shift_error_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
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
            // Segmented Close / Handover Rail
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Material(
                      color: _closingAction == _ShiftClosingAction.close
                          ? AppColors.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: const ValueKey<String>('shift_mode_close'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(
                          () => _closingAction = _ShiftClosingAction.close,
                        ),
                        child: Container(
                          height: AppTokens.minTouchTarget,
                          alignment: Alignment.center,
                          child: Text(
                            'Close Shift',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: _closingAction == _ShiftClosingAction.close
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Material(
                      color: _closingAction == _ShiftClosingAction.handover
                          ? AppColors.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: const ValueKey<String>('shift_mode_handover'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(
                          () => _closingAction = _ShiftClosingAction.handover,
                        ),
                        child: Container(
                          height: AppTokens.minTouchTarget,
                          alignment: Alignment.center,
                          child: Text(
                            'Handover to Next Staff',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: _closingAction ==
                                      _ShiftClosingAction.handover
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_closingAction == _ShiftClosingAction.handover) ...<Widget>[
                    if (staffList.isNotEmpty)
                      DropdownButtonFormField<int>(
                        key: const ValueKey<String>(
                          'shift_handover_staff_dropdown',
                        ),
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
                        key: const ValueKey<String>(
                          'shift_handover_name_field',
                        ),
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
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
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
                ],
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
          ] else ...<Widget>[
            Container(
              key: const ValueKey<String>('shift_no_open_card'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.cream.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.point_of_sale_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Start New Drawer Shift',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                            ),
                            Text(
                              'Count opening cash float below (₹500 to coins).',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_suggestedFloatPaise != null &&
                      _suggestedFloatPaise! > 0) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm + 2),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: CounterButton(
                        key: const ValueKey<String>('shift_use_last_float_btn'),
                        label:
                            'Use Last Close (${PaiseFormatter.format(_suggestedFloatPaise!)})',
                        icon: Icons.history_rounded,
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
          Row(
            children: <Widget>[
              Text(
                'Shift History (${history.length})',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (history.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Text(
                'No shifts recorded yet.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.visibility_off_outlined,
              color: AppColors.warning,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${openShift.shiftNo} Open • ${openShift.staffNameSnapshot}',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.warning,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Blind Count Active: Expected drawer balance stays hidden until submitted. '
                  'Opening Float: ${PaiseFormatter.format(openShift.openingCashPaise)}.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.bodyText,
                    fontWeight: FontWeight.w500,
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
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Header strip with live counted total
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: 12,
            ),
            color: AppColors.primary,
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.calculate_outlined,
                  color: AppColors.cream,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Denomination Cash Counter',
                    style: textTheme.titleSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  PaiseFormatter.format(totalPaise),
                  key: const ValueKey<String>('shift_counted_total_text'),
                  style: textTheme.titleMedium?.copyWith(
                    color: AppColors.cream,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceSm + 4,
              vertical: AppTokens.spaceSm,
            ),
            child: Column(
              children: <Widget>[
                for (var idx = 0;
                    idx < kDrawerDenominationPaise.length;
                    idx++) ...<Widget>[
                  if (idx > 0)
                    const Divider(height: 1, color: AppColors.borderSubtle),
                  Builder(
                    builder: (BuildContext context) {
                      final denom = kDrawerDenominationPaise[idx];
                      final qty =
                          int.tryParse(controllers[denom]!.text.trim()) ?? 0;
                      final hasQty = qty > 0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 58,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 5,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: hasQty
                                    ? AppColors.cream
                                    : AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                formatDenominationLabel(denom),
                                style: textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: hasQty
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              key: ValueKey<String>('shift_denom_dec_$denom'),
                              tooltip: 'Decrease',
                              constraints: const BoxConstraints(
                                minWidth: AppTokens.minTouchTarget,
                                minHeight: AppTokens.minTouchTarget,
                              ),
                              icon: Icon(
                                Icons.remove_circle_outline_rounded,
                                color: hasQty
                                    ? AppColors.primary
                                    : AppColors.inactiveNavIcon,
                              ),
                              onPressed: () => onStep(denom, -1),
                            ),
                            SizedBox(
                              width: 54,
                              child: TextField(
                                key:
                                    ValueKey<String>('shift_denom_input_$denom'),
                                controller: controllers[denom],
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                                decoration: const InputDecoration(
                                  hintText: '0',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 10,
                                  ),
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
                              icon: const Icon(
                                Icons.add_circle_outline_rounded,
                                color: AppColors.primary,
                              ),
                              onPressed: () => onStep(denom, 1),
                            ),
                            Expanded(
                              child: Text(
                                PaiseFormatter.format(qty * denom),
                                textAlign: TextAlign.right,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: hasQty
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontWeight: hasQty
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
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

class _VarianceReportCard extends StatelessWidget {
  const _VarianceReportCard({required this.result});

  final ShiftReconciliationResult result;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final b = result.breakdown;
    final (Color bg, Color border, Color fg) = b.isBalanced
        ? (AppColors.successSoft, AppColors.successBorder, AppColors.success)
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
        borderRadius: BorderRadius.circular(16),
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
                  style: textTheme.titleSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                child: Text(
                  b.formatVarianceLabel(),
                  key: const ValueKey<String>('shift_variance_label'),
                  style: textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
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
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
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
    final badgeColor = variance == null
        ? AppColors.warning
        : (variance == 0
            ? AppColors.success
            : (variance < 0 ? AppColors.danger : AppColors.warning));

    return Container(
      key: ValueKey<String>('shift_history_card_${shift.shiftNo}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: <Widget>[
            Container(width: 4, color: badgeColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${shift.shiftNo} • ${shift.staffNameSnapshot}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            status == ShiftStatus.open
                                ? 'Opened Float: ${PaiseFormatter.format(shift.openingCashPaise)}'
                                : 'Expected ${PaiseFormatter.format(shift.expectedCashPaise ?? 0)} • '
                                    'Counted ${PaiseFormatter.format(shift.countedCashPaise ?? 0)}',
                            style: textTheme.bodySmall?.copyWith(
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                      ),
                      child: Text(
                        varianceText,
                        style: textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: badgeColor,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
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
