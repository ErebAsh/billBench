// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/deposit_repository.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens the modal [ContainerDepositsSheet] for [customerId] (`Phase 169`).
Future<void> showContainerDepositsSheet(
  BuildContext context, {
  required int customerId,
  required String customerName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext _) => FractionallySizedBox(
      heightFactor: 0.9,
      child: ContainerDepositsSheet(
        customerId: customerId,
        customerName: customerName,
      ),
    ),
  );
}

/// Interactive container/bottle security deposit & exchange return manager (`Phase 169`).
class ContainerDepositsSheet extends ConsumerStatefulWidget {
  const ContainerDepositsSheet({
    required this.customerId,
    required this.customerName,
    super.key,
  });

  final int customerId;
  final String customerName;

  @override
  ConsumerState<ContainerDepositsSheet> createState() =>
      _ContainerDepositsSheetState();
}

class _ContainerDepositsSheetState
    extends ConsumerState<ContainerDepositsSheet> {
  final TextEditingController _customLabelCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  final TextEditingController _rateCtrl = TextEditingController(
    text: PaiseFormatter.formatPlain(ContainerType.milkBottle.defaultDepositPaise),
  );

  ContainerType _selectedType = ContainerType.milkBottle;
  DepositSettlementMethod _issueMethod = DepositSettlementMethod.cash;
  bool _issuing = false;
  String? _issueError;

  @override
  void dispose() {
    _customLabelCtrl.dispose();
    _qtyCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  void _selectPreset(ContainerType type) {
    setState(() {
      _selectedType = type;
      _rateCtrl.text = PaiseFormatter.formatPlain(type.defaultDepositPaise);
      _issueError = null;
    });
  }

  Future<void> _submitIssue() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    final ratePaise = PaiseFormatter.parseInput(_rateCtrl.text);
    if (qty == null || qty <= 0) {
      setState(() => _issueError = 'Enter a container count of 1 or more.');
      return;
    }
    if (ratePaise == null || ratePaise <= 0) {
      setState(() => _issueError = 'Enter a deposit rate above ₹0.');
      return;
    }

    setState(() {
      _issuing = true;
      _issueError = null;
    });

    try {
      await ref.read(depositRepositoryProvider).issueContainerDeposit(
            customerId: widget.customerId,
            containerType: _selectedType,
            containerLabel: _selectedType == ContainerType.custom
                ? _customLabelCtrl.text
                : null,
            qty: qty,
            unitDepositPaise: ratePaise,
            settlementMethod: _issueMethod,
          );
      if (!mounted) return;
      setState(() {
        _issuing = false;
        _qtyCtrl.text = '1';
        _customLabelCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Issued $qty container${qty == 1 ? '' : 's'} with '
            '${PaiseFormatter.format(qty * ratePaise)} refundable deposit.',
          ),
        ),
      );
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _issuing = false;
        _issueError = e.message;
      });
    }
  }

  Future<void> _openReturnDialog(
    ContainerHoldingSummary holding,
    List<ContainerDepositEntryInput> entries,
  ) async {
    final result = await showDialog<({int qty, int refundPaise})?>(
      context: context,
      builder: (BuildContext _) => _ReturnContainersDialog(
        customerId: widget.customerId,
        holding: holding,
        entries: entries,
      ),
    );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Returned ${result.qty} ${holding.containerLabel} • '
            'Refunded ${PaiseFormatter.format(result.refundPaise)}.',
          ),
        ),
      );
    }
  }

  Future<void> _openExchangeDialog(ContainerHoldingSummary holding) async {
    final qty = await showDialog<int>(
      context: context,
      builder: (BuildContext _) => _ExchangeContainersDialog(
        customerId: widget.customerId,
        holding: holding,
      ),
    );
    if (qty != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recorded 1:1 exchange for $qty ${holding.containerLabel} (₹0.00 deposit change).',
          ),
        ),
      );
    }
  }

  Future<void> _openForfeitDialog(
    ContainerHoldingSummary holding,
    List<ContainerDepositEntryInput> entries,
  ) async {
    final quote = await showDialog<DepositReturnQuote>(
      context: context,
      builder: (BuildContext _) => _ForfeitContainersDialog(
        customerId: widget.customerId,
        holding: holding,
        entries: entries,
      ),
    );
    if (quote != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Forfeited ${quote.returnQty} ${holding.containerLabel} '
            '(${PaiseFormatter.format(quote.refundPaise)} released).',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summaryAsync =
        ref.watch(customerDepositLedgerProvider(widget.customerId));
    final theme = Theme.of(context);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceMd,
            AppTokens.screenMargin,
            AppTokens.spaceSm,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Container & Bottle Deposits',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      widget.customerName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey<String>('deposit_sheet_close_btn'),
                tooltip: 'Close',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: summaryAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (Object err, StackTrace _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.screenMargin),
                child: Text(
                  'Unable to load deposit ledger: $err',
                  style: const TextStyle(color: AppColors.danger),
                ),
              ),
            ),
            data: (CustomerDepositLedgerSummary summary) {
              return ListView(
                padding: const EdgeInsets.all(AppTokens.screenMargin),
                children: <Widget>[
                  _DepositSummaryBanner(summary: summary),
                  const SizedBox(height: AppTokens.spaceMd),
                  _buildIssueCard(theme),
                  const SizedBox(height: AppTokens.spaceLg),
                  Text(
                    'Active Container Holdings (${summary.holdings.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  if (summary.holdings.isEmpty)
                    Container(
                      key: const ValueKey<String>('deposit_no_holdings_card'),
                      padding: const EdgeInsets.all(AppTokens.spaceLg),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: const Text(
                        'No returnable containers issued yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  else
                    for (final h in summary.holdings)
                      Padding(
                        padding:
                            const EdgeInsets.only(bottom: AppTokens.spaceSm),
                        child: _HoldingCard(
                          holding: h,
                          onReturn: () => _openReturnDialog(h, summary.entries),
                          onExchange: () => _openExchangeDialog(h),
                          onForfeit: () => _openForfeitDialog(h, summary.entries),
                        ),
                      ),
                  if (summary.entries.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      'Deposit Audit Trail (${summary.entries.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    for (final e in summary.entries)
                      Padding(
                        padding:
                            const EdgeInsets.only(bottom: AppTokens.spaceXs),
                        child: _DepositHistoryTile(entry: e),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildIssueCard(ThemeData theme) {
    final qtyPreview = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final ratePreview = PaiseFormatter.parseInput(_rateCtrl.text) ?? 0;
    final totalPreview =
        (qtyPreview > 0 && ratePreview > 0) ? qtyPreview * ratePreview : 0;

    return Container(
      key: const ValueKey<String>('deposit_issue_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.cream.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.add_box_outlined,
                    size: 17,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Issue Returnable Container',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: ContainerType.values.map((ContainerType t) {
                return ChoiceChip(
                  key: ValueKey<String>('deposit_type_${t.dbValue}'),
                  label: Text(
                    '${t.displayLabel} (${PaiseFormatter.format(t.defaultDepositPaise)})',
                  ),
                  selected: _selectedType == t,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => _selectPreset(t),
                );
              }).toList(growable: false),
            ),
            if (_selectedType == ContainerType.custom) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              TextField(
                key: const ValueKey<String>('deposit_custom_label_input'),
                controller: _customLabelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Custom Container Name',
                  hintText: 'e.g. 5L Ghee Dabba',
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('deposit_issue_qty_input'),
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantity',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('deposit_issue_rate_input'),
                    controller: _rateCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Deposit / Unit (₹)',
                      prefixText: '₹ ',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <DepositSettlementMethod>[
                DepositSettlementMethod.cash,
                DepositSettlementMethod.upi,
                DepositSettlementMethod.khata,
              ].map((DepositSettlementMethod m) {
                return ChoiceChip(
                  key: ValueKey<String>('deposit_issue_method_${m.dbValue}'),
                  label: Text(m.displayLabel),
                  selected: _issueMethod == m,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(() => _issueMethod = m),
                );
              }).toList(growable: false),
            ),
            if (_issueError != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                _issueError!,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
            const SizedBox(height: AppTokens.spaceMd),
            CounterButton.primaryCta(
              key: const ValueKey<String>('deposit_issue_submit_btn'),
              label: _issuing
                  ? 'Recording...'
                  : 'Issue Container (${PaiseFormatter.format(totalPreview)})',
              icon: Icons.add_box_outlined,
              onPressed: _issuing ? null : _submitIssue,
            ),
          ],
      ),
    );
  }
}

class _DepositSummaryBanner extends StatelessWidget {
  const _DepositSummaryBanner({required this.summary});

  final CustomerDepositLedgerSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balanced = summary.isBalanced;

    return Container(
      key: const ValueKey<String>('deposit_summary_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Held Containers',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.cream.withValues(alpha: 0.9),
                        ),
                      ),
                      Text(
                        '${summary.totalOutstandingQty}',
                        key: const ValueKey<String>('deposit_held_qty_text'),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Refundable Deposit Held',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.cream.withValues(alpha: 0.9),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          PaiseFormatter.format(
                            summary.totalOutstandingLiabilityPaise,
                          ),
                          key: const ValueKey<String>(
                            'deposit_liability_paise_text',
                          ),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: balanced
                    ? Colors.white.withValues(alpha: 0.12)
                    : AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Issued ${PaiseFormatter.format(summary.totalChargedPaise)} • '
                'Refunded ${PaiseFormatter.format(summary.totalRefundedPaise)} • '
                'Variance ${PaiseFormatter.format(summary.reconciliationVariancePaise.abs())}',
                key: const ValueKey<String>('deposit_reconciliation_line'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: balanced ? AppColors.cream : AppColors.danger,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
      ),
    );
  }
}

class _HoldingCard extends StatelessWidget {
  const _HoldingCard({
    required this.holding,
    required this.onReturn,
    required this.onExchange,
    required this.onForfeit,
  });

  final ContainerHoldingSummary holding;
  final VoidCallback onReturn;
  final VoidCallback onExchange;
  final VoidCallback onForfeit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settled = holding.outstandingQty == 0;

    return Container(
      key: ValueKey<String>('deposit_holding_${holding.bucketKey}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    holding.containerLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: settled
                          ? AppColors.surfaceMuted
                          : AppColors.cream.withValues(alpha: 0.75),
                      borderRadius:
                          BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${holding.outstandingQty} held • '
                        '${PaiseFormatter.format(holding.outstandingLiabilityPaise)}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: settled
                              ? AppColors.textSecondary
                              : AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Issued: ${holding.issuedQty} • Returned: ${holding.returnedQty} • '
              'Exchanged: ${holding.exchangedQty} • Forfeited: ${holding.forfeitedQty}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (!settled) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Wrap(
                spacing: AppTokens.spaceXs,
                runSpacing: AppTokens.spaceXs,
                children: <Widget>[
                  CounterButton.primaryCta(
                    key: ValueKey<String>(
                      'deposit_return_btn_${holding.containerType.dbValue}',
                    ),
                    label: 'Return & Refund',
                    onPressed: onReturn,
                  ),
                  CounterButton(
                    key: ValueKey<String>(
                      'deposit_exchange_btn_${holding.containerType.dbValue}',
                    ),
                    label: '1:1 Exchange',
                    variant: CounterButtonVariant.secondary,
                    onPressed: onExchange,
                  ),
                  CounterButton(
                    key: ValueKey<String>(
                      'deposit_forfeit_btn_${holding.containerType.dbValue}',
                    ),
                    label: 'Forfeit',
                    variant: CounterButtonVariant.secondary,
                    onPressed: onForfeit,
                  ),
                ],
              ),
            ],
          ],
      ),
    );
  }
}

class _DepositHistoryTile extends StatelessWidget {
  const _DepositHistoryTile({required this.entry});

  final ContainerDepositEntryInput entry;

  @override
  Widget build(BuildContext context) {
    final qtyDisplay = switch (entry.eventType) {
      ContainerDepositEventType.issue => '+${entry.signedQty}',
      ContainerDepositEventType.returnRefund ||
      ContainerDepositEventType.forfeit =>
        '${entry.signedQty}',
      ContainerDepositEventType.exchange => '⇄ ${entry.exchangeQty}',
    };
    final paiseDisplay = entry.signedLiabilityPaise == 0
        ? '₹0.00'
        : entry.signedLiabilityPaise > 0
            ? '+${PaiseFormatter.format(entry.signedLiabilityPaise)}'
            : '-${PaiseFormatter.format(-entry.signedLiabilityPaise)}';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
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
                  '${entry.containerLabel} • ${entry.eventType.displayLabel}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  '$qtyDisplay (${entry.settlementMethod.displayLabel})',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          Text(
            paiseDisplay,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: entry.signedLiabilityPaise >= 0
                      ? AppColors.primary
                      : AppColors.warning,
                ),
          ),
        ],
      ),
    );
  }
}

class _ReturnContainersDialog extends ConsumerStatefulWidget {
  const _ReturnContainersDialog({
    required this.customerId,
    required this.holding,
    required this.entries,
  });

  final int customerId;
  final ContainerHoldingSummary holding;
  final List<ContainerDepositEntryInput> entries;

  @override
  ConsumerState<_ReturnContainersDialog> createState() =>
      _ReturnContainersDialogState();
}

class _ReturnContainersDialogState
    extends ConsumerState<_ReturnContainersDialog> {
  late final TextEditingController _qtyCtrl;
  DepositSettlementMethod _refundMethod = DepositSettlementMethod.cash;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qtyCtrl = TextEditingController(
      text: widget.holding.outstandingQty.toString(),
    );
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  DepositReturnQuote? _previewQuote() {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0 || qty > widget.holding.outstandingQty) {
      return null;
    }
    try {
      return DepositLedger.quotePartialReturn(
        entries: widget.entries,
        containerType: widget.holding.containerType,
        containerLabel: widget.holding.containerLabel,
        returnQty: qty,
      );
    } on AppFailure {
      return null;
    }
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Enter a valid return quantity.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(depositRepositoryProvider)
          .returnContainersAndRefund(
            customerId: widget.customerId,
            containerType: widget.holding.containerType,
            containerLabel: widget.holding.containerLabel,
            returnQty: qty,
            refundMethod: _refundMethod,
          );
      if (!mounted) return;
      Navigator.of(context).pop((
        qty: res.quote.returnQty,
        refundPaise: res.quote.refundPaise,
      ));
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _previewQuote();
    return AlertDialog(
      key: const ValueKey<String>('deposit_return_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Return ${widget.holding.containerLabel}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Held: ${widget.holding.outstandingQty} • '
              'Liability: ${PaiseFormatter.format(widget.holding.outstandingLiabilityPaise)}',
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('deposit_return_qty_input'),
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Return Quantity (Partial or Full)',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (quote != null)
              Text(
                'Exact Refund: ${PaiseFormatter.format(quote.refundPaise)} '
                '(Remaining held: ${quote.remainingQty})',
                key: const ValueKey<String>('deposit_return_quote_text'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <DepositSettlementMethod>[
                DepositSettlementMethod.cash,
                DepositSettlementMethod.upi,
                DepositSettlementMethod.khata,
              ].map((DepositSettlementMethod m) {
                return ChoiceChip(
                  key: ValueKey<String>('deposit_refund_method_${m.dbValue}'),
                  label: Text(
                    m == DepositSettlementMethod.khata
                        ? 'Khata Credit'
                        : m.displayLabel,
                  ),
                  selected: _refundMethod == m,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(() => _refundMethod = m),
                );
              }).toList(growable: false),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('deposit_return_confirm_btn'),
          label: _saving ? 'Saving...' : 'Refund & Return',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _ExchangeContainersDialog extends ConsumerStatefulWidget {
  const _ExchangeContainersDialog({
    required this.customerId,
    required this.holding,
  });

  final int customerId;
  final ContainerHoldingSummary holding;

  @override
  ConsumerState<_ExchangeContainersDialog> createState() =>
      _ExchangeContainersDialogState();
}

class _ExchangeContainersDialogState
    extends ConsumerState<_ExchangeContainersDialog> {
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Enter an exchange count of 1 or more.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(depositRepositoryProvider).recordContainerExchange(
            customerId: widget.customerId,
            containerType: widget.holding.containerType,
            containerLabel: widget.holding.containerLabel,
            exchangeQty: qty,
          );
      if (!mounted) return;
      Navigator.of(context).pop(qty);
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('deposit_exchange_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        '1:1 Exchange — ${widget.holding.containerLabel}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Swaps empty containers for full ones with ₹0.00 deposit change (Held: ${widget.holding.outstandingQty}).',
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('deposit_exchange_qty_input'),
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Exchanged Count'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('deposit_exchange_confirm_btn'),
          label: _saving ? 'Saving...' : 'Confirm Swap',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _ForfeitContainersDialog extends ConsumerStatefulWidget {
  const _ForfeitContainersDialog({
    required this.customerId,
    required this.holding,
    required this.entries,
  });

  final int customerId;
  final ContainerHoldingSummary holding;
  final List<ContainerDepositEntryInput> entries;

  @override
  ConsumerState<_ForfeitContainersDialog> createState() =>
      _ForfeitContainersDialogState();
}

class _ForfeitContainersDialogState
    extends ConsumerState<_ForfeitContainersDialog> {
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Enter a forfeit count of 1 or more.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(depositRepositoryProvider)
          .forfeitContainerDeposit(
            customerId: widget.customerId,
            containerType: widget.holding.containerType,
            containerLabel: widget.holding.containerLabel,
            forfeitQty: qty,
          );
      if (!mounted) return;
      Navigator.of(context).pop(res.quote);
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('deposit_forfeit_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Forfeit — ${widget.holding.containerLabel}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Releases security deposit for damaged or unreturned containers (Held: ${widget.holding.outstandingQty}).',
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('deposit_forfeit_qty_input'),
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Forfeited Count'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('deposit_forfeit_confirm_btn'),
          label: _saving ? 'Saving...' : 'Confirm Forfeit',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
