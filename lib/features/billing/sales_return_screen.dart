// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counter screen for issuing partial/full Sales Returns and numbered Credit
/// Notes (`CN-1001`, ...) linked to an original finalized bill (`Phase 117`).
class SalesReturnScreen extends ConsumerStatefulWidget {
  const SalesReturnScreen({
    required this.billId,
    super.key,
  });

  final int? billId;

  @override
  ConsumerState<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends ConsumerState<SalesReturnScreen> {
  final Map<int, int> _selectedQtyByBillItem = <int, int>{};
  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _cashController = TextEditingController(text: '0');
  final TextEditingController _upiController = TextEditingController(text: '0');
  final TextEditingController _khataController =
      TextEditingController(text: '0');

  ReturnRefundMethod _refundMethod = ReturnRefundMethod.cash;
  bool _submitting = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void dispose() {
    _reasonController.dispose();
    _cashController.dispose();
    _upiController.dispose();
    _khataController.dispose();
    super.dispose();
  }

  List<ReturnLineRequest> _buildRequests(
    List<ReturnableBillItemState> states,
  ) {
    final requests = <ReturnLineRequest>[];
    for (final item in states) {
      final qty = _selectedQtyByBillItem[item.billItemId] ?? 0;
      if (qty > 0) {
        requests.add(
          ReturnLineRequest(billItemId: item.billItemId, qtyReturned: qty),
        );
      }
    }
    return requests;
  }

  SalesReturnQuote? _tryComputeQuote(ReturnableBillSnapshot snapshot) {
    final requests = _buildRequests(snapshot.returnableItems);
    if (requests.isEmpty) return null;
    try {
      return ReturnsCalculator.computeQuote(
        items: snapshot.returnableItems,
        requests: requests,
        billSubtotalPaise: snapshot.billSummary.bill.subtotalPaise,
        billTotalPaise: snapshot.billSummary.bill.totalPaise,
      );
    } on ValidationFailure {
      return null;
    }
  }

  void _stepItemQty(
    ReturnableBillItemState item,
    ProductUnit unit,
    int deltaMultiplier,
  ) {
    final step = switch (unit) {
      ProductUnit.piece => 1,
      ProductUnit.kg || ProductUnit.litre => 250,
    };
    final current = _selectedQtyByBillItem[item.billItemId] ?? 0;
    final next = (current + step * deltaMultiplier).clamp(0, item.remainingQty);
    setState(() {
      _selectedQtyByBillItem[item.billItemId] = next;
      _errorMessage = null;
      _successMessage = null;
    });
  }

  void _setReturnAll(ReturnableBillSnapshot snapshot) {
    setState(() {
      for (final item in snapshot.returnableItems) {
        _selectedQtyByBillItem[item.billItemId] = item.remainingQty;
      }
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Future<void> _submitReturn(
    ReturnableBillSnapshot snapshot,
    SalesReturnQuote quote,
  ) async {
    final total = quote.totalRefundPaise;
    var cash = 0;
    var upi = 0;
    var khata = 0;

    switch (_refundMethod) {
      case ReturnRefundMethod.cash:
        cash = total;
      case ReturnRefundMethod.upi:
        upi = total;
      case ReturnRefundMethod.khata:
        khata = total;
      case ReturnRefundMethod.split:
        cash = PaiseFormatter.parseInput(_cashController.text.trim()) ?? 0;
        upi = PaiseFormatter.parseInput(_upiController.text.trim()) ?? 0;
        khata = PaiseFormatter.parseInput(_khataController.text.trim()) ?? 0;
    }

    try {
      ReturnsCalculator.validateRefundSplit(
        totalRefundPaise: total,
        cashRefundPaise: cash,
        upiRefundPaise: upi,
        khataCreditPaise: khata,
        customerId: snapshot.billSummary.bill.customerId,
      );
    } on ValidationFailure catch (failure) {
      setState(() => _errorMessage = failure.message);
      return;
    }

    final pin = await _promptPinDialog(context);
    if (!mounted || pin == null || pin.trim().isEmpty) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final record = await ref.read(returnsRepositoryProvider).processReturn(
            SalesReturnDraft(
              originalBillId: snapshot.billSummary.bill.id,
              items: _buildRequests(snapshot.returnableItems),
              cashRefundPaise: cash,
              upiRefundPaise: upi,
              khataCreditPaise: khata,
              customerId: snapshot.billSummary.bill.customerId,
              reason: _reasonController.text.trim(),
            ),
            pin: pin,
          );
      if (!mounted) return;
      setState(() {
        _selectedQtyByBillItem.clear();
        _reasonController.clear();
        _submitting = false;
        _successMessage =
            'Issued Credit Note ${record.creditNote.creditNoteNo} (${PaiseFormatter.format(record.creditNote.totalRefundPaise)}).';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = failure.message;
      });
    }
  }

  Future<String?> _promptPinDialog(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (_) => const _ReturnPinDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetId = widget.billId;
    if (targetId == null || targetId <= 0) {
      return const AppShell(
        title: 'Sales Return',
        body: Center(child: Text('Bill reference is missing.')),
      );
    }

    final snapshotAsync = ref.watch(returnableBillSummaryProvider(targetId));
    final snapshot = snapshotAsync.asData?.value;
    final title = snapshot == null
        ? 'Sales Return'
        : 'Return • Bill #${snapshot.billSummary.bill.billNo}';

    if (snapshotAsync.isLoading && snapshot == null) {
      return AppShell(
        title: title,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (snapshot == null) {
      return AppShell(
        title: title,
        body: const Center(child: Text('Bill not found.')),
      );
    }

    final summary = snapshot.billSummary;
    final quote = _tryComputeQuote(snapshot);
    final hasCustomer = summary.bill.customerId != null;
    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: title,
      bottomCta: summary.isCancelled || !snapshot.hasAnyRemaining
          ? null
          : CounterButton.primaryCta(
              key: const ValueKey<String>('sales_return_submit_btn'),
              label: quote == null
                  ? 'Select Return Items'
                  : 'Issue Credit Note (${PaiseFormatter.format(quote.totalRefundPaise)})',
              icon: Icons.assignment_return_outlined,
              isLoading: _submitting,
              onPressed: quote == null || _submitting
                  ? null
                  : () => unawaited(_submitReturn(snapshot, quote)),
            ),
      body: ListView(
        children: [
          if (summary.isCancelled)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: const Text(
                'This bill is cancelled. Sales returns are disabled.',
              ),
            ),
          if (_successMessage != null) ...[
            Container(
              key: const ValueKey<String>('sales_return_success_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Text(_successMessage!, style: textTheme.bodyMedium),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          if (_errorMessage != null) ...[
            Container(
              key: const ValueKey<String>('sales_return_error_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Text(
                _errorMessage!,
                style: textTheme.bodyMedium?.copyWith(color: AppColors.danger),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  'Billable Items',
                  style: textTheme.titleMedium,
                ),
              ),
              if (snapshot.hasAnyRemaining && !summary.isCancelled)
                CounterButton(
                  key: const ValueKey<String>('sales_return_all_btn'),
                  label: 'Return All',
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => _setReturnAll(snapshot),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          for (final item in snapshot.returnableItems) ...[
            _ReturnItemRowTile(
              item: item,
              unit: summary.unitByProductId[item.productId] ?? ProductUnit.piece,
              selectedQty: _selectedQtyByBillItem[item.billItemId] ?? 0,
              disabled: summary.isCancelled || item.remainingQty == 0,
              onDecrement: () => _stepItemQty(
                item,
                summary.unitByProductId[item.productId] ?? ProductUnit.piece,
                -1,
              ),
              onIncrement: () => _stepItemQty(
                item,
                summary.unitByProductId[item.productId] ?? ProductUnit.piece,
                1,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          if (snapshot.hasAnyRemaining && !summary.isCancelled) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text('Refund Method', style: textTheme.titleSmall),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: [
                for (final method in ReturnRefundMethod.values)
                  if (method != ReturnRefundMethod.khata || hasCustomer)
                    ChoiceChip(
                      key: ValueKey<String>('refund_method_${method.dbValue}'),
                      label: Text(method.displayLabel),
                      selected: _refundMethod == method,
                      onSelected: (_) => setState(() {
                        _refundMethod = method;
                        _errorMessage = null;
                      }),
                    ),
              ],
            ),
            if (_refundMethod == ReturnRefundMethod.split) ...[
              const SizedBox(height: AppTokens.spaceSm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('return_split_cash_field'),
                      controller: _cashController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Cash (₹)'),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('return_split_upi_field'),
                      controller: _upiController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'UPI (₹)'),
                    ),
                  ),
                  if (hasCustomer) ...[
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('return_split_khata_field'),
                        controller: _khataController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration:
                            const InputDecoration(labelText: 'Khata (₹)'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('sales_return_reason_field'),
              controller: _reasonController,
              decoration: const InputDecoration(
                labelText: 'Return Reason (Optional)',
                hintText: 'e.g. Damaged pack / customer exchange',
              ),
            ),
          ],
          if (snapshot.issuedCreditNotes.isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceLg),
            Text('Issued Credit Notes', style: textTheme.titleMedium),
            const SizedBox(height: AppTokens.spaceSm),
            for (final rec in snapshot.issuedCreditNotes)
              Container(
                key: ValueKey<String>(
                  'credit_note_card_${rec.creditNote.creditNoteNo}',
                ),
                margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            rec.creditNote.creditNoteNo,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          PaiseFormatter.format(rec.creditNote.totalRefundPaise),
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${ReturnRefundMethod.fromDbValue(rec.creditNote.refundMethod).displayLabel}'
                      ' • ${rec.items.length} item(s)',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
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

class _ReturnItemRowTile extends StatelessWidget {
  const _ReturnItemRowTile({
    required this.item,
    required this.unit,
    required this.selectedQty,
    required this.disabled,
    required this.onDecrement,
    required this.onIncrement,
  });

  final ReturnableBillItemState item;
  final ProductUnit unit;
  final int selectedQty;
  final bool disabled;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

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
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.nameSnapshot,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Billed ${QuantityFormatter.format(item.originalQty, unit)} • '
                  'Left ${QuantityFormatter.format(item.remainingQty, unit)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('return_dec_${item.billItemId}'),
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: disabled || selectedQty <= 0 ? null : onDecrement,
          ),
          SizedBox(
            width: 56,
            child: Text(
              selectedQty == 0
                  ? '0'
                  : QuantityFormatter.format(selectedQty, unit),
              key: ValueKey<String>('return_qty_${item.billItemId}'),
              textAlign: TextAlign.center,
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            key: ValueKey<String>('return_inc_${item.billItemId}'),
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.add_circle_outline),
            onPressed:
                disabled || selectedQty >= item.remainingQty ? null : onIncrement,
          ),
        ],
      ),
    );
  }
}

class _ReturnPinDialog extends StatefulWidget {
  const _ReturnPinDialog();

  @override
  State<_ReturnPinDialog> createState() => _ReturnPinDialogState();
}

class _ReturnPinDialogState extends State<_ReturnPinDialog> {
  final TextEditingController _pinController = TextEditingController();

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Shopkeeper PIN'),
      content: TextField(
        key: const ValueKey<String>('sales_return_pin_field'),
        controller: _pinController,
        obscureText: true,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Enter PIN to approve refund',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('sales_return_pin_confirm_btn'),
          onPressed: () => Navigator.of(context).pop(_pinController.text.trim()),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}
