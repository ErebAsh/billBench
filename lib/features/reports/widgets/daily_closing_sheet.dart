// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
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
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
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
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.screenMargin + bottomInset,
      ),
      child: previewAsync.when(
        loading: () => const SizedBox(
          height: 220,
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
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
      final int c when c == expectedPaise => AppColors.success,
      final int c when c > expectedPaise => AppColors.warning,
      _ => AppColors.danger,
    };

    final varianceBg = switch (countedPaise) {
      null => AppColors.surface,
      final int c when c == expectedPaise => AppColors.successSoft,
      final int c when c > expectedPaise => AppColors.warningSoft,
      _ => AppColors.dangerSoft,
    };

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 44,
              height: 4,
              margin: const EdgeInsets.only(bottom: AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              ),
            ),
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Daily Closing (${_formatDisplayBusinessDate()})',
                  key: const ValueKey<String>('daily_closing_title'),
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 19,
                    color: AppColors.primary,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('daily_closing_close_btn'),
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppColors.primary,
                ),
                tooltip: 'Close',
              ),
            ],
          ),
          if (preview.existingClosing != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd,
                vertical: AppTokens.spaceSm,
              ),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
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
          ],
          const SizedBox(height: AppTokens.spaceSm),
          // Opening cash + inflow/outflow summary card.
          _SheetCard(
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.closingOpeningCash,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            key: const ValueKey<String>(
                              'closing_opening_cash_input',
                            ),
                            controller: _openingCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _compactDecoration(prefixText: '₹ '),
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceMd),
                _SignedLedgerRow(
                  key: const ValueKey<String>('closing_cash_sales_row'),
                  sign: '+',
                  signColor: AppColors.secondary,
                  label: l10n.closingCashSalesReceived,
                  value: PaiseFormatter.format(preview.cashSalesReceivedPaise),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                _SignedLedgerRow(
                  key: const ValueKey<String>('closing_cash_repay_row'),
                  sign: '+',
                  signColor: AppColors.secondary,
                  label: l10n.closingCashKhataRepayments,
                  value:
                      PaiseFormatter.format(preview.cashKhataRepaymentsPaise),
                ),
                if (preview.pettyCashOutflowsPaise > 0) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceSm),
                  _SignedLedgerRow(
                    key: const ValueKey<String>('closing_petty_cash_row'),
                    sign: '−',
                    signColor: AppColors.danger,
                    label: 'Petty Cash Book Outflows',
                    value: PaiseFormatter.format(preview.pettyCashOutflowsPaise),
                    valueColor: AppColors.danger,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          // Cash Paid Out card.
          _SheetCard(
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.redo_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.closingCashPaidOut,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey<String>('closing_cash_out_input'),
                        controller: _cashOutCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _compactDecoration(prefixText: '₹ '),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          // Highlighted Expected Cash in Drawer card.
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd + 2,
              vertical: AppTokens.spaceMd + 2,
            ),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.primaryBorder),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.inbox_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Text(
                    l10n.closingExpectedCash,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Text(
                  PaiseFormatter.format(expectedPaise),
                  key: const ValueKey<String>('closing_expected_cash_value'),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          // Counted Cash card.
          _SheetCard(
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.payments_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.closingCountedCash,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey<String>('closing_counted_cash_input'),
                        controller: _countedCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _compactDecoration(
                          hintText: 'Enter counted cash',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          // Variance card.
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd + 2,
              vertical: AppTokens.spaceMd,
            ),
            decoration: BoxDecoration(
              color: varianceBg,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.balance_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Text(
                  l10n.closingVariance,
                  style: textTheme.bodyLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    varianceLabel,
                    key: const ValueKey<String>('closing_variance_value'),
                    textAlign: TextAlign.end,
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: varianceColor,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          // Note card.
          _SheetCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.sticky_note_2_outlined,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Note (Optional)',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey<String>('closing_note_input'),
                        controller: _noteCtrl,
                        decoration: _compactDecoration(
                          hintText: 'Add a note...',
                        ),
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
          SizedBox(
            height: AppTokens.primaryCtaHeight,
            child: FilledButton.icon(
              key: const ValueKey<String>('closing_save_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.textOnAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
              ),
              onPressed: _saving ? null : _saveClosing,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textOnAccent,
                      ),
                    )
                  : const Icon(Icons.lock_outline_rounded, size: 19),
              label: Text(
                l10n.closingSaveButton.toUpperCase(),
                style: textTheme.labelLarge?.copyWith(
                  color: AppColors.textOnAccent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _compactDecoration({String? prefixText, String? hintText}) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      prefixText: prefixText,
      hintText: hintText,
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: 11,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.secondary, width: 1.8),
      ),
    );
  }
}

class _SheetCard extends StatelessWidget {
  const _SheetCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: child,
    );
  }
}

class _SignedLedgerRow extends StatelessWidget {
  const _SignedLedgerRow({
    required this.sign,
    required this.signColor,
    required this.label,
    required this.value,
    this.valueColor,
    super.key,
  });

  final String sign;
  final Color signColor;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 20,
          child: Text(
            sign,
            textAlign: TextAlign.center,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: signColor,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.bodyText,
              fontSize: 13.5,
            ),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Text(
          value,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: valueColor ?? AppColors.primary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}
