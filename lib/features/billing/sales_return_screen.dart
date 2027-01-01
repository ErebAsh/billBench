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
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ReturnPinDialog(),
    );
  }

  IconData _methodIcon(ReturnRefundMethod method) => switch (method) {
        ReturnRefundMethod.cash => Icons.payments_outlined,
        ReturnRefundMethod.upi => Icons.qr_code_2_outlined,
        ReturnRefundMethod.khata => Icons.menu_book_outlined,
        ReturnRefundMethod.split => Icons.call_split_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final targetId = widget.billId;
    if (targetId == null || targetId <= 0) {
      return const AppShell(
        title: 'Sales Return',
        body: Center(
          child: Text(
            'Bill reference is missing.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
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
        body: const Center(
          child: Text(
            'Bill not found.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final summary = snapshot.billSummary;
    final quote = _tryComputeQuote(snapshot);
    final hasCustomer = summary.bill.customerId != null;
    final selectedLineCount = _selectedQtyByBillItem.values
        .where((int q) => q > 0)
        .length;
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
        padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
        children: [
          // Original Bill Overview Card
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: summary.isCancelled
                        ? AppColors.dangerSoft
                        : AppColors.cream.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    summary.isCancelled
                        ? Icons.cancel_outlined
                        : Icons.receipt_long_outlined,
                    color: summary.isCancelled
                        ? AppColors.danger
                        : AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bill #${summary.bill.billNo}',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${snapshot.returnableItems.length} item(s) • '
                        '${summary.isCancelled ? "Cancelled" : snapshot.hasAnyRemaining ? "Eligible for return" : "Fully returned"}',
                        style: textTheme.bodySmall?.copyWith(
                          color: summary.isCancelled
                              ? AppColors.danger
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Bill Total',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      PaiseFormatter.format(summary.bill.totalPaise),
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),

          if (summary.isCancelled) ...[
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: const Row(
                children: [
                  Icon(Icons.block_rounded, color: AppColors.danger, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This bill is cancelled. Sales returns are disabled.',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
          ],
          if (_successMessage != null) ...[
            Container(
              key: const ValueKey<String>('sales_return_success_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.successSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.successBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    color: AppColors.success,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _successMessage!,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
          ],
          if (_errorMessage != null) ...[
            Container(
              key: const ValueKey<String>('sales_return_error_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
          ],

          // Live refund quote strip
          if (quote != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Refund Preview',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.cream.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '$selectedLineCount item(s) selected',
                          style: textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    PaiseFormatter.format(quote.totalRefundPaise),
                    style: textTheme.titleLarge?.copyWith(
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
            const SizedBox(height: AppTokens.spaceMd),
          ],

          Row(
            children: [
              Expanded(
                child: Text(
                  'Billable Items',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
              if (snapshot.hasAnyRemaining && !summary.isCancelled)
                OutlinedButton.icon(
                  key: const ValueKey<String>('sales_return_all_btn'),
                  onPressed: () => _setReturnAll(snapshot),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: AppColors.surface,
                    side: const BorderSide(color: AppColors.border),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                  ),
                  icon: const Icon(Icons.done_all_rounded, size: 17),
                  label: const Text(
                    'Return All',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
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
                children: [
                  Text(
                    'Refund Method',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  Wrap(
                    spacing: AppTokens.spaceSm,
                    runSpacing: AppTokens.spaceSm,
                    children: [
                      for (final method in ReturnRefundMethod.values)
                        if (method != ReturnRefundMethod.khata || hasCustomer)
                          _RefundMethodPill(
                            key: ValueKey<String>(
                              'refund_method_${method.dbValue}',
                            ),
                            label: method.displayLabel,
                            icon: _methodIcon(method),
                            selected: _refundMethod == method,
                            onTap: () => setState(() {
                              _refundMethod = method;
                              _errorMessage = null;
                            }),
                          ),
                    ],
                  ),
                  if (_refundMethod == ReturnRefundMethod.split) ...[
                    const SizedBox(height: AppTokens.spaceMd),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>(
                              'return_split_cash_field',
                            ),
                            controller: _cashController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Cash (₹)',
                            ),
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>(
                              'return_split_upi_field',
                            ),
                            controller: _upiController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'UPI (₹)',
                            ),
                          ),
                        ),
                        if (hasCustomer) ...[
                          const SizedBox(width: AppTokens.spaceSm),
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>(
                                'return_split_khata_field',
                              ),
                              controller: _khataController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Khata (₹)',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: AppTokens.spaceMd),
                  TextField(
                    key: const ValueKey<String>('sales_return_reason_field'),
                    controller: _reasonController,
                    decoration: const InputDecoration(
                      labelText: 'Return Reason (Optional)',
                      hintText: 'e.g. Damaged pack / customer exchange',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (snapshot.issuedCreditNotes.isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceLg),
            Row(
              children: [
                Text(
                  'Issued Credit Notes',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    '${snapshot.issuedCreditNotes.length}',
                    style: textTheme.labelSmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            for (final rec in snapshot.issuedCreditNotes)
              Container(
                key: ValueKey<String>(
                  'credit_note_card_${rec.creditNote.creditNoteNo}',
                ),
                margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Container(width: 4, color: AppColors.secondary),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTokens.spaceMd),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rec.creditNote.creditNoteNo,
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primary,
                                        fontFeatures: const <FontFeature>[
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 3),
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
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.cream.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusPill,
                                  ),
                                ),
                                child: Text(
                                  PaiseFormatter.format(
                                    rec.creditNote.totalRefundPaise,
                                  ),
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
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
              ),
          ],
        ],
      ),
    );
  }
}

class _RefundMethodPill extends StatelessWidget {
  const _RefundMethodPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceMuted,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: AppTokens.minTouchTarget,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : AppColors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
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
    final hasSelection = selectedQty > 0;
    return AnimatedContainer(
      duration: AppTokens.motionFast,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: hasSelection
            ? AppColors.cream.withValues(alpha: 0.28)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasSelection ? AppColors.primary : AppColors.borderSubtle,
          width: hasSelection ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.nameSnapshot,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: disabled
                        ? AppColors.textSecondary
                        : AppColors.primary,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Billed ${QuantityFormatter.format(item.originalQty, unit)}',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: item.remainingQty > 0
                            ? AppColors.cream.withValues(alpha: 0.7)
                            : AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Left ${QuantityFormatter.format(item.remainingQty, unit)}',
                        style: textTheme.labelSmall?.copyWith(
                          color: item.remainingQty > 0
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              color: hasSelection ? AppColors.surface : AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasSelection
                    ? AppColors.primaryBorder
                    : AppColors.borderSubtle,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: ValueKey<String>('return_dec_${item.billItemId}'),
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: Icon(
                    Icons.remove_rounded,
                    color: disabled || selectedQty <= 0
                        ? AppColors.inactiveNavIcon
                        : AppColors.primary,
                  ),
                  onPressed: disabled || selectedQty <= 0 ? null : onDecrement,
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    selectedQty == 0
                        ? '0'
                        : QuantityFormatter.format(selectedQty, unit),
                    key: ValueKey<String>('return_qty_${item.billItemId}'),
                    textAlign: TextAlign.center,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: hasSelection
                          ? AppColors.primary
                          : AppColors.textSecondary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey<String>('return_inc_${item.billItemId}'),
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: Icon(
                    Icons.add_rounded,
                    color: disabled || selectedQty >= item.remainingQty
                        ? AppColors.inactiveNavIcon
                        : AppColors.primary,
                  ),
                  onPressed: disabled || selectedQty >= item.remainingQty
                      ? null
                      : onIncrement,
                ),
              ],
            ),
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
  bool _obscure = true;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Material(
      color: AppColors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.spaceLg,
          12,
          AppTokens.spaceLg,
          AppTokens.spaceLg + bottomInset,
        ),
        child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.lock_outline_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Shopkeeper PIN',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                      Text(
                        'Approve this refund & credit note.',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('sales_return_pin_field'),
              controller: _pinController,
              obscureText: _obscure,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Enter PIN to approve refund',
                prefixIcon: const Icon(Icons.pin_outlined),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Row(
              children: [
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
                    child: FilledButton.icon(
                      key: const ValueKey<String>(
                        'sales_return_pin_confirm_btn',
                      ),
                      onPressed: () =>
                          Navigator.of(context).pop(_pinController.text.trim()),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text(
                        'Confirm',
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
