// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/preorder_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/voice/order_list_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _QueueFilter {
  active('Active'),
  intake('Intake'),
  packing('Packing'),
  ready('Ready'),
  converted('Converted');

  const _QueueFilter(this.label);
  final String label;
}

/// Neighborhood morning order intake parser & packing queue screen (`Phase 167`).
class PreorderQueueScreen extends ConsumerStatefulWidget {
  const PreorderQueueScreen({super.key});

  @override
  ConsumerState<PreorderQueueScreen> createState() =>
      _PreorderQueueScreenState();
}

class _PreorderQueueScreenState extends ConsumerState<PreorderQueueScreen> {
  _QueueFilter _filter = _QueueFilter.active;

  @override
  Widget build(BuildContext context) {
    final queueAsync = ref.watch(preorderQueueProvider);
    ref.watch(activeProductsProvider);
    ref.watch(customersWithBalanceProvider);
    final allOrders = queueAsync.asData?.value ?? const <PreorderDetail>[];
    final filtered = allOrders.where((PreorderDetail d) {
      return switch (_filter) {
        _QueueFilter.active => d.status.isActiveQueue,
        _QueueFilter.intake => d.status == PreorderStatus.intake,
        _QueueFilter.packing => d.status == PreorderStatus.packing,
        _QueueFilter.ready => d.status == PreorderStatus.ready,
        _QueueFilter.converted => d.status == PreorderStatus.converted,
      };
    }).toList(growable: false);

    int countFor(_QueueFilter f) => allOrders.where((PreorderDetail d) {
          return switch (f) {
            _QueueFilter.active => d.status.isActiveQueue,
            _QueueFilter.intake => d.status == PreorderStatus.intake,
            _QueueFilter.packing => d.status == PreorderStatus.packing,
            _QueueFilter.ready => d.status == PreorderStatus.ready,
            _QueueFilter.converted => d.status == PreorderStatus.converted,
          };
        }).length;

    return AppShell(
      title: 'Morning Pre-Orders',
      useScreenPadding: false,
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('preorder_new_intake_btn'),
        label: 'Paste / Add Morning Order',
        icon: Icons.playlist_add_rounded,
        onPressed: () => unawaited(_openIntakeSheet()),
      ),
      body: Column(
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              AppTokens.spaceSm,
              AppTokens.screenMargin,
              AppTokens.spaceSm + 2,
            ),
            child: Row(
              children: <Widget>[
                for (final f in _QueueFilter.values) ...<Widget>[
                  Material(
                    color: _filter == f
                        ? AppColors.primary
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    child: InkWell(
                      key: ValueKey<String>('preorder_filter_${f.name}'),
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      onTap: () => setState(() => _filter = f),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusPill,
                          ),
                          border: Border.all(
                            color: _filter == f
                                ? AppColors.primary
                                : AppColors.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _filter == f
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                            if (countFor(f) > 0) ...<Widget>[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: _filter == f
                                      ? Colors.white.withValues(alpha: 0.2)
                                      : AppColors.cream,
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusPill,
                                  ),
                                ),
                                child: Text(
                                  '${countFor(f)}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: _filter == f
                                        ? Colors.white
                                        : AppColors.primary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: queueAsync.isLoading && allOrders.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Container(
                          margin: const EdgeInsets.all(AppTokens.screenMargin),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.spaceLg,
                            vertical: AppTokens.spaceXl,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.borderSubtle),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  color: AppColors.cream.withValues(alpha: 0.7),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.inventory_outlined,
                                  color: AppColors.secondary,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: AppTokens.spaceMd),
                              Text(
                                'No pre-orders in ${_filter.label.toLowerCase()}. '
                                'Tap "Paste / Add Morning Order" to stage a household grocery list.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.screenMargin,
                          AppTokens.spaceXs,
                          AppTokens.screenMargin,
                          AppTokens.spaceXl,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (BuildContext _, int _) =>
                            const SizedBox(height: AppTokens.spaceMd),
                        itemBuilder: (BuildContext context, int index) {
                          final detail = filtered[index];
                          return _PreorderPackingCard(
                            detail: detail,
                            onTogglePacked: (PreorderLineRow line, bool next) =>
                                unawaited(
                              ref
                                  .read(preorderRepositoryProvider)
                                  .toggleLinePacked(line.id, isPacked: next),
                            ),
                            onResolveLine: (PreorderLineRow line) =>
                                unawaited(_openResolveLineDialog(line)),
                            onRemoveLine: (PreorderLineRow line) => unawaited(
                              ref
                                  .read(preorderRepositoryProvider)
                                  .removeLine(line.id),
                            ),
                            onCancelOrder: () => unawaited(
                              _confirmCancelOrder(detail),
                            ),
                            onConvertToBill: () => unawaited(
                              _convertToCheckout(detail),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _openIntakeSheet() async {
    final repo = ref.read(preorderRepositoryProvider);
    final customers =
        ref.read(customersWithBalanceProvider).asData?.value ??
            const <CustomerSummary>[];
    final catalog = await repo.loadCatalogForParsing();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return _MorningIntakeSheet(
          customers: customers,
          candidates: catalog.candidates,
          frequencies: catalog.frequencies,
          onCreate: (CreatePreorderInput input) async {
            await repo.createFromRawList(input);
          },
        );
      },
    );
  }

  Future<void> _openResolveLineDialog(PreorderLineRow line) async {
    final products = ref.read(activeProductsProvider).asData?.value ??
        await ref.read(productRepositoryProvider).listActiveProducts();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext dialogContext) {
        return _ResolvePreorderLineDialog(
          line: line,
          products: products,
          onSave: ({required int productId, required int qty}) async {
            await ref.read(preorderRepositoryProvider).resolveLineProduct(
                  lineId: line.id,
                  productId: productId,
                  qty: qty,
                );
          },
        );
      },
    );
  }

  Future<void> _confirmCancelOrder(PreorderDetail detail) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext dialogContext) {
        final textTheme = Theme.of(dialogContext).textTheme;
        return Container(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.spaceLg,
            12,
            AppTokens.spaceLg,
            AppTokens.spaceLg,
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
                        'Cancel ${detail.header.orderNo}?',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceSm + 2),
                Text(
                  'Cancelled pre-orders are removed from the active packing queue with zero stock changes.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SizedBox(
                        height: AppTokens.minTouchTarget,
                        child: OutlinedButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Keep',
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
                          key: ValueKey<String>(
                            'preorder_confirm_cancel_${detail.header.id}',
                          ),
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.danger,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Cancel Order',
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
      },
    );
    if (confirmed != true) return;
    await ref.read(preorderRepositoryProvider).cancelPreorder(detail.header.id);
  }

  Future<void> _convertToCheckout(PreorderDetail detail) async {
    try {
      final prepared = await ref
          .read(preorderRepositoryProvider)
          .prepareForCheckout(detail.header.id);
      ref.read(cartProvider.notifier).loadFromPreorder(
            preorderId: detail.header.id,
            cartLines: prepared.cartLines,
            stockByProduct: prepared.stockByProduct,
            customerId: prepared.detail.header.customerId,
            customerName: prepared.detail.header.customerId != null
                ? prepared.detail.header.customerName
                : null,
          );
      if (!mounted) return;
      await AppRouter.goToCheckout(context);
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(err.message)));
    }
  }
}

class _PreorderPackingCard extends StatelessWidget {
  const _PreorderPackingCard({
    required this.detail,
    required this.onTogglePacked,
    required this.onResolveLine,
    required this.onRemoveLine,
    required this.onCancelOrder,
    required this.onConvertToBill,
  });

  final PreorderDetail detail;
  final void Function(PreorderLineRow line, bool next) onTogglePacked;
  final void Function(PreorderLineRow line) onResolveLine;
  final void Function(PreorderLineRow line) onRemoveLine;
  final VoidCallback onCancelOrder;
  final VoidCallback onConvertToBill;

  Color _statusColor(PreorderStatus status) => switch (status) {
        PreorderStatus.intake => AppColors.secondary,
        PreorderStatus.packing => AppColors.warning,
        PreorderStatus.ready => AppColors.success,
        PreorderStatus.converted => AppColors.primary,
        PreorderStatus.cancelled => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final status = detail.status;
    final statusColor = _statusColor(status);
    final editable = status != PreorderStatus.converted &&
        status != PreorderStatus.cancelled;
    final ratio = detail.totalLines > 0
        ? (detail.packedCount / detail.totalLines).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      key: ValueKey<String>('preorder_card_${detail.header.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(width: 4.5, color: statusColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${detail.header.orderNo} • ${detail.header.customerName}',
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${detail.packedCount}/${detail.totalLines} packed • '
                                'Est. ${PaiseFormatter.format(detail.estimatedTotalPaise)}',
                                key: ValueKey<String>(
                                  'preorder_progress_${detail.header.id}',
                                ),
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if ((detail.header.deliveryNote ?? '')
                                  .isNotEmpty) ...<Widget>[
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceMuted,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      const Icon(
                                        Icons.location_on_outlined,
                                        size: 12,
                                        color: AppColors.secondary,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          detail.header.deliveryNote!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.labelSmall?.copyWith(
                                            color: AppColors.secondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusPill,
                            ),
                          ),
                          child: Text(
                            status.displayLabel,
                            style: textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      child: SizedBox(
                        height: 5,
                        child: LinearProgressIndicator(
                          value: ratio,
                          backgroundColor: AppColors.surfaceMuted,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(statusColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    const Divider(height: 1, color: AppColors.borderSubtle),
                    for (final line in detail.lines)
                      _PreorderLineTile(
                        line: line,
                        editable: editable,
                        onTogglePacked: (bool next) =>
                            onTogglePacked(line, next),
                        onResolve: () => onResolveLine(line),
                        onRemove: () => onRemoveLine(line),
                      ),
                    if (editable) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceSm),
                      Row(
                        children: <Widget>[
                          SizedBox(
                            height: AppTokens.minTouchTarget,
                            child: OutlinedButton(
                              key: ValueKey<String>(
                                'preorder_cancel_btn_${detail.header.id}',
                              ),
                              onPressed: onCancelOrder,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                side: const BorderSide(
                                  color: AppColors.dangerBorder,
                                ),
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
                          const SizedBox(width: AppTokens.spaceSm),
                          Expanded(
                            child: SizedBox(
                              height: AppTokens.minTouchTarget,
                              child: FilledButton.icon(
                                key: ValueKey<String>(
                                  'preorder_convert_btn_${detail.header.id}',
                                ),
                                onPressed: detail.isReadyForCheckout
                                    ? onConvertToBill
                                    : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: Icon(
                                  detail.unresolvedCount > 0
                                      ? Icons.build_circle_outlined
                                      : Icons.shopping_cart_checkout_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  detail.unresolvedCount > 0
                                      ? 'Resolve ${detail.unresolvedCount} Item(s)'
                                      : 'Convert to Bill',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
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

class _PreorderLineTile extends StatelessWidget {
  const _PreorderLineTile({
    required this.line,
    required this.editable,
    required this.onTogglePacked,
    required this.onResolve,
    required this.onRemove,
  });

  final PreorderLineRow line;
  final bool editable;
  final ValueChanged<bool> onTogglePacked;
  final VoidCallback onResolve;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lineStatus = PreorderLineStatus.fromDbValue(line.status);
    final isMatched = lineStatus == PreorderLineStatus.matched;
    final qtyLabel = (isMatched && line.unitSnapshot != null && line.qty > 0)
        ? QuantityFormatter.format(
            line.qty,
            ProductUnit.fromDbValue(line.unitSnapshot!),
          )
        : 'Unmapped';
    final linePaise = PreorderDetail.lineTotal(line);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: AppTokens.minTouchTarget,
            height: AppTokens.minTouchTarget,
            child: Checkbox(
              key: ValueKey<String>('preorder_line_pack_${line.id}'),
              value: line.isPacked,
              onChanged: (!editable || !isMatched)
                  ? null
                  : (bool? v) => onTogglePacked(v ?? false),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  line.nameSnapshot,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    decoration:
                        line.isPacked ? TextDecoration.lineThrough : null,
                    color: isMatched
                        ? AppColors.textPrimary
                        : AppColors.danger,
                  ),
                ),
                Text(
                  isMatched
                      ? '$qtyLabel • ${PaiseFormatter.format(linePaise)}'
                      : 'From "${line.rawText}" (${lineStatus.displayLabel})',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (editable)
            IconButton(
              key: ValueKey<String>('preorder_line_resolve_${line.id}'),
              tooltip: isMatched ? 'Edit / Remap' : 'Resolve Item',
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              onPressed: onResolve,
              icon: Icon(
                isMatched ? Icons.edit_outlined : Icons.build_circle_outlined,
                color: isMatched ? AppColors.textSecondary : AppColors.warning,
              ),
            ),
          if (editable)
            IconButton(
              key: ValueKey<String>('preorder_line_remove_${line.id}'),
              tooltip: 'Remove Line',
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              onPressed: onRemove,
              icon: const Icon(Icons.close, size: 18),
            ),
        ],
      ),
    );
  }
}

class _MorningIntakeSheet extends StatefulWidget {
  const _MorningIntakeSheet({
    required this.customers,
    required this.candidates,
    required this.frequencies,
    required this.onCreate,
  });

  final List<CustomerSummary> customers;
  final List<VoiceProductCandidate> candidates;
  final Map<int, int> frequencies;
  final Future<void> Function(CreatePreorderInput input) onCreate;

  @override
  State<_MorningIntakeSheet> createState() => _MorningIntakeSheetState();
}

class _MorningIntakeSheetState extends State<_MorningIntakeSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _rawListCtrl = TextEditingController();

  int? _selectedCustomerId;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _noteCtrl.dispose();
    _rawListCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onCreate(
        CreatePreorderInput(
          customerName: _nameCtrl.text,
          customerId: _selectedCustomerId,
          customerPhone: _phoneCtrl.text,
          deliveryNote: _noteCtrl.text,
          rawListText: _rawListCtrl.text,
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _rawListCtrl.text.trim().isEmpty
        ? null
        : OrderListParser.parse(
            _rawListCtrl.text,
            candidates: widget.candidates,
            storeFrequencies: widget.frequencies,
          );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceMd,
          AppTokens.screenMargin,
          AppTokens.screenMargin + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Morning Order Intake',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              if (widget.customers.isNotEmpty) ...<Widget>[
                DropdownButtonFormField<int?>(
                  key: const ValueKey<String>('preorder_customer_dropdown'),
                  isExpanded: true,
                  initialValue: _selectedCustomerId,
                  decoration: const InputDecoration(
                    labelText: 'Saved Khata Customer (Optional)',
                  ),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Walk-in / Neighbor'),
                    ),
                    for (final c in widget.customers)
                      DropdownMenuItem<int?>(
                        value: c.id,
                        child: Text(c.name),
                      ),
                  ],
                  onChanged: (int? id) {
                    CustomerSummary? match;
                    for (final c in widget.customers) {
                      if (c.id == id) {
                        match = c;
                        break;
                      }
                    }
                    setState(() {
                      _selectedCustomerId = id;
                      if (match != null) {
                        _nameCtrl.text = match.name;
                        _phoneCtrl.text = match.phone ?? '';
                      }
                    });
                  },
                ),
                const SizedBox(height: AppTokens.spaceSm),
              ],
              TextField(
                key: const ValueKey<String>('preorder_customer_name_input'),
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Neighbor / Customer Name *',
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>(
                        'preorder_customer_phone_input',
                      ),
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone (Optional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>(
                        'preorder_delivery_note_input',
                      ),
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Flat / Delivery Note',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              TextField(
                key: const ValueKey<String>('preorder_raw_list_input'),
                controller: _rawListCtrl,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Paste WhatsApp / Voice Grocery List *',
                  hintText: '1. 2 kg Sugar\n2. 500 g Toor Dal\n3. Milk 2 litre',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (preview != null && !preview.isEmpty) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  'Parsed ${preview.lines.length} item(s): '
                  '${preview.matchedCount} matched, '
                  '${preview.ambiguousCount + preview.unresolvedCount} need review • '
                  'Est. ${PaiseFormatter.format(preview.estimatedSubtotalPaise)}',
                  key: const ValueKey<String>('preorder_parse_preview_text'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.danger),
                ),
              ],
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton.primaryCta(
                key: const ValueKey<String>('preorder_save_intake_btn'),
                label: 'Save Packing Card',
                icon: Icons.check_circle_outline,
                isLoading: _saving,
                onPressed: _saving ? null : () => unawaited(_submit()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResolvePreorderLineDialog extends StatefulWidget {
  const _ResolvePreorderLineDialog({
    required this.line,
    required this.products,
    required this.onSave,
  });

  final PreorderLineRow line;
  final List<ProductRow> products;
  final Future<void> Function({required int productId, required int qty}) onSave;

  @override
  State<_ResolvePreorderLineDialog> createState() =>
      _ResolvePreorderLineDialogState();
}

class _ResolvePreorderLineDialogState
    extends State<_ResolvePreorderLineDialog> {
  late int? _selectedProductId = widget.line.productId ??
      (widget.products.isNotEmpty ? widget.products.first.id : null);
  late final TextEditingController _qtyCtrl = TextEditingController(
    text: widget.line.qty > 0 ? '${widget.line.qty}' : '1',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('preorder_resolve_dialog'),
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
            Text(
              'Map "${widget.line.rawText}"',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            DropdownButtonFormField<int?>(
              key: const ValueKey<String>('preorder_resolve_product_dropdown'),
              isExpanded: true,
              initialValue: _selectedProductId,
              decoration: const InputDecoration(labelText: 'Catalog Item'),
              items: <DropdownMenuItem<int?>>[
                for (final p in widget.products)
                  DropdownMenuItem<int?>(
                    value: p.id,
                    child: Text(
                      '${p.name} (${PaiseFormatter.format(p.pricePaise)}/${p.unit})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (int? v) => setState(() => _selectedProductId = v),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
            TextField(
              key: const ValueKey<String>('preorder_resolve_qty_input'),
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Base Quantity (pieces / grams / ml)',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: const TextStyle(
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
                      key: const ValueKey<String>('preorder_resolve_save_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _saving
                          ? null
                          : () async {
                              final pid = _selectedProductId;
                              final qty = int.tryParse(_qtyCtrl.text.trim());
                              if (pid == null || qty == null || qty <= 0) {
                                setState(
                                  () => _error =
                                      'Select product and valid qty > 0.',
                                );
                                return;
                              }
                              setState(() => _saving = true);
                              try {
                                await widget.onSave(productId: pid, qty: qty);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              } on AppFailure catch (err) {
                                setState(() {
                                  _saving = false;
                                  _error = err.message;
                                });
                              }
                            },
                      child: const Text(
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
    );
  }
}
