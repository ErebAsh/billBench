// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// End-of-day cash drawer reconciliation modal sheet (`U3`, Screen 11A).
class DailyClosingSheet extends ConsumerStatefulWidget {
  const DailyClosingSheet({
    required this.businessDate,
    super.key,
  });

  final String businessDate;

  /// Opens [DailyClosingSheet] and returns the saved [DayClosingRow] if saved.
  static Future<DayClosingRow?> show(
    BuildContext context, {
    String? businessDate,
  }) {
    return showModalBottomSheet<DayClosingRow>(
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
        return Consumer(
          builder: (BuildContext _, WidgetRef ref, Widget? _) {
            final targetDate =
                businessDate ?? ref.read(appClockProvider).todayBusinessDate();
            return DailyClosingSheet(businessDate: targetDate);
          },
        );
      },
    );
  }

  @override
  ConsumerState<DailyClosingSheet> createState() => _DailyClosingSheetState();
}

class _DailyClosingSheetState extends ConsumerState<DailyClosingSheet> {
  final TextEditingController _openingCtrl = TextEditingController();
  final TextEditingController _cashOutCtrl = TextEditingController();
  final TextEditingController _countedCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  bool _seededFromPreview = false;
  bool _saving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _openingCtrl.dispose();
    _cashOutCtrl.dispose();
    _countedCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _seedControllersIfNeeded(DailyClosingPreview preview) {
    if (_seededFromPreview) return;
    _seededFromPreview = true;
    final existing = preview.existingClosing;
    if (existing != null) {
      _openingCtrl.text = PaiseFormatter.formatPlain(existing.openingCashPaise);
      _cashOutCtrl.text = PaiseFormatter.formatPlain(existing.cashOutPaise);
      _countedCtrl.text = PaiseFormatter.formatPlain(existing.countedCashPaise);
      _noteCtrl.text = existing.note ?? '';
    } else {
      _openingCtrl.text =
          PaiseFormatter.formatPlain(preview.suggestedOpeningCashPaise);
      _cashOutCtrl.text = '0.00';
      _countedCtrl.text = '';
    }
  }

  int _parseFieldPaise(TextEditingController ctrl, {bool defaultZero = false}) {
    final text = ctrl.text.trim();
    if (text.isEmpty && defaultZero) return 0;
    return PaiseFormatter.parseInput(text) ?? -1;
  }

  String _formatDisplayBusinessDate() {
    final parts = widget.businessDate.split('-');
    if (parts.length != 3) return widget.businessDate;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return widget.businessDate;
    return AppDates.formatDisplayDate(DateTime(y, m, d));
  }

  Future<void> _saveClosing() async {
    final openingPaise = _parseFieldPaise(_openingCtrl, defaultZero: true);
    final cashOutPaise = _parseFieldPaise(_cashOutCtrl, defaultZero: true);
    final countedPaise = _parseFieldPaise(_countedCtrl);

    if (openingPaise < 0) {
      setState(() => _errorMessage = 'Enter a valid Opening Cash amount.');
      return;
    }
    if (cashOutPaise < 0) {
      setState(() => _errorMessage = 'Enter a valid Cash Paid Out amount.');
      return;
    }
    if (countedPaise < 0) {
      setState(() => _errorMessage = 'Enter the Counted Cash in your drawer.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final saved = await ref.read(closingRepositoryProvider).saveDailyClosing(
            businessDate: widget.businessDate,
            openingCashPaise: openingPaise,
            cashOutPaise: cashOutPaise,
            countedCashPaise: countedPaise,
            note: _noteCtrl.text,
          );
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
    } on AppFailure catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorMessage = err.message;
        });
      }
    } catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorMessage = 'Could not save closing: $err';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewAsync =
        ref.watch(dailyClosingPreviewProvider(widget.businessDate));
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        AppTokens.screenMargin + bottomInset,
      ),
      child: previewAsync.when(
        loading: () => const SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (Object err, StackTrace _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceLg),
          child: Text(
            'Unable to load daily closing: $err',
            style: const TextStyle(color: AppColors.danger),
          ),
        ),
        data: (DailyClosingPreview preview) {
          _seedControllersIfNeeded(preview);
          return _buildForm(context, preview);
        },
      ),
    );
  }

  Widget _buildForm(BuildContext context, DailyClosingPreview preview) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final openingPaise = PaiseFormatter.parseInput(
          _openingCtrl.text.trim().isEmpty ? '0' : _openingCtrl.text,
        ) ??
        0;
    final cashOutPaise = PaiseFormatter.parseInput(
          _cashOutCtrl.text.trim().isEmpty ? '0' : _cashOutCtrl.text,
        ) ??
        0;
    final countedPaise = PaiseFormatter.parseInput(_countedCtrl.text);

    final expectedPaise = preview.computeExpectedCashPaise(
      openingCashPaise: openingPaise,
      cashOutPaise: cashOutPaise,
    );

    final varianceLabel = switch (countedPaise) {
      null => 'Enter counted cash to see variance',
      final int c when c == expectedPaise =>
        '${PaiseFormatter.format(0)} (Matched)',
      final int c when c > expectedPaise =>
        '+${PaiseFormatter.format(c - expectedPaise)} (Over)',
      final int c =>
        '-${PaiseFormatter.format(expectedPaise - c)} (Short)',
    };

    final varianceColor = switch (countedPaise) {
      null => AppColors.textSecondary,
      final int c when c == expectedPaise => AppColors.primary,
      final int c when c > expectedPaise => AppColors.warning,
      _ => AppColors.danger,
    };

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Daily Closing (${_formatDisplayBusinessDate()})',
                  key: const ValueKey<String>('daily_closing_title'),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('daily_closing_close_btn'),
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
                tooltip: 'Close',
              ),
            ],
          ),
          if (preview.existingClosing != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceMd,
                  vertical: AppTokens.spaceXs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Text(
                  'Closing already recorded for ${widget.businessDate}. Saving updates this record.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('closing_opening_cash_input'),
            controller: _openingCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.closingOpeningCash,
              prefixText: '₹ ',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          _LedgerReadoutRow(
            key: const ValueKey<String>('closing_cash_sales_row'),
            label: l10n.closingCashSalesReceived,
            value: PaiseFormatter.format(preview.cashSalesReceivedPaise),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          _LedgerReadoutRow(
            key: const ValueKey<String>('closing_cash_repay_row'),
            label: l10n.closingCashKhataRepayments,
            value: PaiseFormatter.format(preview.cashKhataRepaymentsPaise),
          ),
          if (preview.pettyCashOutflowsPaise > 0) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            _LedgerReadoutRow(
              key: const ValueKey<String>('closing_petty_cash_row'),
              label: 'Petty Cash Book Outflows',
              value:
                  '-${PaiseFormatter.format(preview.pettyCashOutflowsPaise)}',
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('closing_cash_out_input'),
            controller: _cashOutCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.closingCashPaidOut,
              prefixText: '₹ ',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.closingExpectedCash,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Text(
                  PaiseFormatter.format(expectedPaise),
                  key: const ValueKey<String>('closing_expected_cash_value'),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('closing_counted_cash_input'),
            controller: _countedCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.closingCountedCash,
              prefixText: '₹ ',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              Text(
                l10n.closingVariance,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  varianceLabel,
                  key: const ValueKey<String>('closing_variance_value'),
                  textAlign: TextAlign.end,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: varianceColor,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('closing_note_input'),
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Note (Optional)',
            ),
            maxLines: 2,
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              _errorMessage!,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceLg),
          CounterButton.primaryCta(
            key: const ValueKey<String>('closing_save_btn'),
            label: l10n.closingSaveButton,
            isLoading: _saving,
            onPressed: _saving ? null : _saveClosing,
          ),
        ],
      ),
    );
  }
}

class _LedgerReadoutRow extends StatelessWidget {
  const _LedgerReadoutRow({
    required this.label,
    required this.value,
    super.key,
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
