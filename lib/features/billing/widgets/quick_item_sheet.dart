// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens [QuickItemSheet] to add an unlabelled item in `<= 3` counter taps (`F8`).
Future<void> showQuickItemSheet(BuildContext context, ProductRow product) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (BuildContext _) => QuickItemSheet(product: product),
  );
}

enum _CustomEntryMode {
  quantity,
  budget,
}

/// Fast weight/piece & `₹`-budget preset sheet for unlabelled items (`F8`, `T15`).
class QuickItemSheet extends ConsumerStatefulWidget {
  const QuickItemSheet({
    required this.product,
    super.key,
  });

  final ProductRow product;

  @override
  ConsumerState<QuickItemSheet> createState() => _QuickItemSheetState();
}

class _QuickItemSheetState extends ConsumerState<QuickItemSheet> {
  static const List<int> _looseQtyPresets = <int>[100, 250, 500, 750, 1000];
  static const List<int> _pieceQtyPresets = <int>[1, 2, 5, 10];
  static const List<int> _budgetRupeePresets = <int>[10, 20, 50, 100];

  final TextEditingController _customController = TextEditingController();
  _CustomEntryMode _customMode = _CustomEntryMode.quantity;
  String? _errorText;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unit = ProductUnit.fromDbValue(product.unit);
    final isLoose = unit == ProductUnit.kg || unit == ProductUnit.litre;
    final supportsBudget = isLoose && product.pricePaise > 0;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      key: const ValueKey<String>('quick_item_sheet'),
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.screenMargin,
          AppTokens.screenMargin,
          AppTokens.screenMargin + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceXs),
                        Text(
                          '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}'
                          '${(product.localName?.trim().isNotEmpty ?? false) ? ' • ${product.localName!.trim()}' : ''}',
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('quick_item_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),
              Text(
                isLoose ? 'Tap Weight / Volume' : 'Tap Quantity',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceSm,
                children: [
                  for (final qty
                      in isLoose ? _looseQtyPresets : _pieceQtyPresets)
                    CounterButton(
                      key: ValueKey<String>('quick_preset_qty_$qty'),
                      label: QuantityFormatter.format(qty, unit),
                      variant: CounterButtonVariant.secondary,
                      onPressed: () => _addByQty(qty),
                    ),
                ],
              ),
              if (supportsBudget) ...[
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  'Or Tap ₹ Budget',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: [
                    for (final rupees in _budgetRupeePresets)
                      CounterButton(
                        key: ValueKey<String>('quick_preset_budget_$rupees'),
                        label: '₹$rupees',
                        variant: CounterButtonVariant.tonal,
                        onPressed: () => _addByBudget(rupees * 100, unit),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppTokens.spaceLg),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    _customMode == _CustomEntryMode.budget
                        ? 'Custom ₹ Budget'
                        : 'Custom ${isLoose ? unit.shortLabel : 'Pieces'}',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (supportsBudget)
                    TextButton(
                      key: const ValueKey<String>('quick_custom_mode_btn'),
                      onPressed: () {
                        setState(() {
                          _customMode = _customMode == _CustomEntryMode.quantity
                              ? _CustomEntryMode.budget
                              : _CustomEntryMode.quantity;
                          _errorText = null;
                          _customController.clear();
                        });
                      },
                      child: Text(
                        _customMode == _CustomEntryMode.quantity
                            ? 'Enter ₹ Amount instead'
                            : 'Enter ${unit.shortLabel} instead',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('quick_custom_input'),
                      controller: _customController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        hintText: _customMode == _CustomEntryMode.budget
                            ? 'e.g. 35'
                            : (isLoose ? 'e.g. 0.5' : 'e.g. 3'),
                        errorText: _errorText,
                      ),
                      onSubmitted: (_) => _submitCustom(unit),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  CounterButton(
                    key: const ValueKey<String>('quick_custom_add_btn'),
                    label: 'Add',
                    variant: CounterButtonVariant.primary,
                    onPressed: () => _submitCustom(unit),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _addByQty(int qty) {
    ref.read(cartProvider.notifier).addManualProduct(widget.product, qty: qty);
    Navigator.of(context).pop();
  }

  void _addByBudget(int budgetPaise, ProductUnit unit) {
    final result = computeBudgetLine(
      budgetPaise: budgetPaise,
      pricePaise: widget.product.pricePaise,
      unit: unit,
    );
    ref.read(cartProvider.notifier).addManualProduct(
          widget.product,
          qty: result.qty,
          lockedBudgetPaise: result.lineTotalPaise,
        );
    Navigator.of(context).pop();
  }

  void _submitCustom(ProductUnit unit) {
    final raw = _customController.text.trim();
    if (_customMode == _CustomEntryMode.budget) {
      final paise = PaiseFormatter.parseInput(raw);
      if (paise == null || paise <= 0) {
        setState(() {
          _errorText = 'Enter a valid ₹ amount above 0.';
        });
        return;
      }
      _addByBudget(paise, unit);
      return;
    }

    final qty = QuantityFormatter.parseToBaseUnit(raw, unit: unit);
    if (qty == null || qty <= 0) {
      setState(() {
        _errorText = unit == ProductUnit.piece
            ? 'Enter whole piece count above 0.'
            : 'Enter valid quantity (up to 3 decimals).';
      });
      return;
    }
    _addByQty(qty);
  }
}
