// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/stock_transfer_repository.dart';
import 'package:billbench/domain/inventory/stock_transfer_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Inter-branch stock transfer workspace supporting two-phase dispatch,
/// partial/full receipts, remaining cancellation, and live in-transit tracking
/// (`Phase 174`).
class StockTransferScreen extends ConsumerStatefulWidget {
  const StockTransferScreen({super.key});

  @override
  ConsumerState<StockTransferScreen> createState() =>
      _StockTransferScreenState();
}

class _StockTransferScreenState extends ConsumerState<StockTransferScreen> {
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController(text: '1');

  int? _sourceBranchId;
  int? _destBranchId;
  int? _selectedProductId;
  StockTransferStatus? _statusFilter;
  final Map<int, ({ProductRow product, int qty})> _draftLines =
      <int, ({ProductRow product, int qty})>{};
  bool _submitting = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _noteController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(stockTransferRepositoryProvider);
    final branchesStream = Stream.fromFuture(repo.listBranches(activeOnly: true));
    final allProductsAsync = ref.watch(allProductsProvider);
    final vouchersStream = repo.watchVouchers(status: _statusFilter);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: AppColors.primary,
          title: Text(
            'Stock Transfers',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(54),
            child: Container(
              margin: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                0,
                AppTokens.screenMargin,
                8,
              ),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: TabBar(
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                labelColor: Colors.white,
                unselectedLabelColor: AppColors.textPrimary,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
                indicator: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                tabs: const <Tab>[
                  Tab(
                    key: ValueKey<String>('stock_transfer_tab_vouchers'),
                    height: 38,
                    text: 'Vouchers',
                  ),
                  Tab(
                    key: ValueKey<String>('stock_transfer_tab_dispatch'),
                    height: 38,
                    text: 'Dispatch New',
                  ),
                ],
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: StreamBuilder<List<BranchRow>>(
            stream: branchesStream,
            builder: (
              BuildContext context,
              AsyncSnapshot<List<BranchRow>> branchesSnap,
            ) {
              final branches = branchesSnap.data ?? const <BranchRow>[];
              _ensureDefaultSelections(branches);

              return Column(
                children: [
                  if (_statusMessage != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(
                        AppTokens.spaceMd,
                        AppTokens.spaceSm,
                        AppTokens.spaceMd,
                        0,
                      ),
                      padding: const EdgeInsets.all(AppTokens.spaceSm),
                      decoration: BoxDecoration(
                        color: _statusIsError
                            ? AppColors.dangerSoft
                            : AppColors.successSoft,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusMd),
                        border: Border.all(
                          color: _statusIsError
                              ? AppColors.danger
                              : AppColors.success,
                        ),
                      ),
                      child: Text(
                        _statusMessage!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: _statusIsError
                                  ? AppColors.danger
                                  : AppColors.success,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      children: <Widget>[
                        _buildVouchersTab(vouchersStream),
                        _buildDispatchTab(
                          branches: branches,
                          products: allProductsAsync.asData?.value ??
                              const <ProductRow>[],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _ensureDefaultSelections(List<BranchRow> branches) {
    if (branches.isEmpty) return;
    _sourceBranchId ??= branches.first.id;
    if (_destBranchId == null || _destBranchId == _sourceBranchId) {
      for (final b in branches) {
        if (b.id != _sourceBranchId) {
          _destBranchId = b.id;
          break;
        }
      }
    }
  }

  Widget _buildVouchersTab(Stream<List<StockTransferVoucherDetail>> stream) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            AppTokens.spaceMd,
            AppTokens.spaceSm,
            AppTokens.spaceMd,
            AppTokens.spaceXs,
          ),
          child: Row(
            children: <Widget>[
              _buildFilterChip(null, 'All'),
              const SizedBox(width: AppTokens.spaceXs),
              _buildFilterChip(StockTransferStatus.dispatched, 'In Transit'),
              const SizedBox(width: AppTokens.spaceXs),
              _buildFilterChip(
                StockTransferStatus.partiallyReceived,
                'Partial',
              ),
              const SizedBox(width: AppTokens.spaceXs),
              _buildFilterChip(StockTransferStatus.received, 'Received'),
              const SizedBox(width: AppTokens.spaceXs),
              _buildFilterChip(StockTransferStatus.cancelled, 'Cancelled'),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<StockTransferVoucherDetail>>(
            stream: stream,
            builder: (
              BuildContext context,
              AsyncSnapshot<List<StockTransferVoucherDetail>> snapshot,
            ) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final vouchers =
                  snapshot.data ?? const <StockTransferVoucherDetail>[];
              if (vouchers.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.spaceXl),
                    child: Text(
                      'No stock transfer vouchers yet.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                itemCount: vouchers.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppTokens.spaceSm),
                itemBuilder: (BuildContext context, int index) {
                  return _buildVoucherCard(vouchers[index]);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(StockTransferStatus? status, String label) {
    final selected = _statusFilter == status;
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.borderSubtle,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        onTap: () => setState(() => _statusFilter = status),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceSm,
            ),
            child: Center(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: selected
                          ? AppColors.textOnAccent
                          : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVoucherCard(StockTransferVoucherDetail detail) {
    final v = detail.voucher;
    final st = detail.status;
    final statusColor = switch (st) {
      StockTransferStatus.dispatched => AppColors.secondary,
      StockTransferStatus.partiallyReceived => AppColors.warning,
      StockTransferStatus.received => AppColors.success,
      StockTransferStatus.cancelled => AppColors.danger,
    };

    return Container(
      key: ValueKey<String>('transfer_voucher_${v.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.cream.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.local_shipping_outlined,
                    size: 19,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${v.voucherNo}  (${detail.sourceBranch.branchCode} -> ${detail.destBranch.branchCode})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    st.displayLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in detail.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.nameSnapshot,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                          ),
                          Text(
                            'Sent ${line.dispatchedQty} | Rcvd ${line.receivedQty} | Transit ${line.dispatchedQty - line.receivedQty - line.returnedQty}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: AppColors.textSecondary,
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
            ),
            if (!st.isClosed) ...[
              const SizedBox(height: AppTokens.spaceSm + 2),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: ValueKey<String>('receive_voucher_${v.id}_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(
                          AppTokens.minTouchTarget,
                          AppTokens.minTouchTarget,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _submitting
                          ? null
                          : () => _openReceiveDialog(detail),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Receive Stock',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey<String>('cancel_voucher_${v.id}_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: AppColors.dangerBorder),
                        minimumSize: const Size(
                          AppTokens.minTouchTarget,
                          AppTokens.minTouchTarget,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _submitting
                          ? null
                          : () => _cancelRemaining(detail),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Cancel Remaining',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
      ),
    );
  }

  Widget _buildDispatchTab({
    required List<BranchRow> branches,
    required List<ProductRow> products,
  }) {
    final activeProducts =
        products.where((ProductRow p) => p.active).toList(growable: false);
    if (_selectedProductId == null && activeProducts.isNotEmpty) {
      _selectedProductId = activeProducts.first.id;
    }

    if (branches.length < 2) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          child: Text(
            'Register at least two active branches in Branch Registry before dispatching inter-branch transfers.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            key: const ValueKey<String>('transfer_source_branch_dropdown'),
            initialValue: _sourceBranchId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Source Branch',
              border: OutlineInputBorder(),
            ),
            items: branches
                .map(
                  (BranchRow b) => DropdownMenuItem<int>(
                    value: b.id,
                    child: Text(
                      '${b.branchCode} - ${b.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(growable: false),
            onChanged: (int? val) {
              setState(() => _sourceBranchId = val);
            },
          ),
          const SizedBox(height: AppTokens.spaceSm),
          DropdownButtonFormField<int>(
            key: const ValueKey<String>('transfer_dest_branch_dropdown'),
            initialValue: _destBranchId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Destination Branch',
              border: OutlineInputBorder(),
            ),
            items: branches
                .map(
                  (BranchRow b) => DropdownMenuItem<int>(
                    value: b.id,
                    child: Text(
                      '${b.branchCode} - ${b.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(growable: false),
            onChanged: (int? val) {
              setState(() => _destBranchId = val);
            },
          ),
          const SizedBox(height: AppTokens.spaceMd),
          if (activeProducts.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<int>(
                    key: const ValueKey<String>('transfer_product_dropdown'),
                    initialValue: _selectedProductId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Item',
                      border: OutlineInputBorder(),
                    ),
                    items: activeProducts
                        .map(
                          (ProductRow p) => DropdownMenuItem<int>(
                            value: p.id,
                            child: Text(
                              '${p.name} (${ProductUnit.fromDbValue(p.unit).shortLabel})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (int? val) {
                      setState(() => _selectedProductId = val);
                    },
                  ),
                ),
                const SizedBox(width: AppTokens.spaceXs),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('transfer_qty_input'),
                    controller: _qtyController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Qty',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            OutlinedButton.icon(
              key: const ValueKey<String>('transfer_add_line_btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(
                  AppTokens.minTouchTarget,
                  AppTokens.minTouchTarget,
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add Item to Voucher'),
              onPressed: () => _addDraftLine(activeProducts),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm),
          for (final entry in _draftLines.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value.product.name),
              subtitle: Text('Qty: ${entry.value.qty}'),
              trailing: IconButton(
                style: IconButton.styleFrom(
                  minimumSize: const Size(
                    AppTokens.minTouchTarget,
                    AppTokens.minTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() => _draftLines.remove(entry.key));
                },
              ),
            ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('transfer_note_input'),
            controller: _noteController,
            decoration: const InputDecoration(
              labelText: 'Transfer Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          FilledButton(
            key: const ValueKey<String>('transfer_dispatch_btn'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
            ),
            onPressed: _submitting ? null : _submitDispatch,
            child: const Text('Dispatch Stock Transfer'),
          ),
        ],
      ),
    );
  }

  void _addDraftLine(List<ProductRow> products) {
    final prodId = _selectedProductId;
    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    if (prodId == null || qty <= 0) {
      setState(() {
        _statusMessage = 'Select a product and enter a quantity > 0.';
        _statusIsError = true;
      });
      return;
    }
    final product = products.firstWhere((ProductRow p) => p.id == prodId);
    setState(() {
      final existing = _draftLines[prodId];
      _draftLines[prodId] = (
        product: product,
        qty: (existing?.qty ?? 0) + qty,
      );
      _statusMessage = null;
    });
  }

  Future<void> _submitDispatch() async {
    final sourceId = _sourceBranchId;
    final destId = _destBranchId;
    if (sourceId == null || destId == null) return;
    setState(() {
      _submitting = true;
      _statusMessage = null;
    });
    try {
      final repo = ref.read(stockTransferRepositoryProvider);
      final created = await repo.dispatchTransfer(
        sourceBranchId: sourceId,
        destBranchId: destId,
        lines: _draftLines.entries
            .map(
              (MapEntry<int, ({ProductRow product, int qty})> e) =>
                  StockTransferLineRequest(
                productId: e.key,
                qty: e.value.qty,
              ),
            )
            .toList(growable: false),
        note: _noteController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _draftLines.clear();
        _noteController.clear();
        _statusMessage =
            'Dispatched ${created.voucher.voucherNo} (${created.totalInTransitQty} units in transit).';
        _statusIsError = false;
      });
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _openReceiveDialog(StockTransferVoucherDetail detail) async {
    final qtyMap = await showDialog<Map<int, int>>(
      context: context,
      builder: (BuildContext ctx) => _ReceiveTransferDialog(detail: detail),
    );
    if (qtyMap == null || qtyMap.isEmpty || !mounted) return;

    setState(() {
      _submitting = true;
      _statusMessage = null;
    });
    try {
      final updated = await ref
          .read(stockTransferRepositoryProvider)
          .receiveTransferLines(
            voucherId: detail.voucher.id,
            receivedQuantitiesByProduct: qtyMap,
          );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Updated ${updated.voucher.voucherNo} (${updated.status.displayLabel}).';
        _statusIsError = false;
      });
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _cancelRemaining(StockTransferVoucherDetail detail) async {
    setState(() {
      _submitting = true;
      _statusMessage = null;
    });
    try {
      final updated = await ref
          .read(stockTransferRepositoryProvider)
          .cancelRemainingTransfer(
            voucherId: detail.voucher.id,
            reason: 'Cancelled remaining in-transit stock',
          );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Cancelled remaining units on ${updated.voucher.voucherNo}; returned ${updated.totalReturnedQty} back to ${updated.sourceBranch.branchCode}.';
        _statusIsError = false;
      });
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }
}

class _ReceiveTransferDialog extends StatefulWidget {
  const _ReceiveTransferDialog({required this.detail});

  final StockTransferVoucherDetail detail;

  @override
  State<_ReceiveTransferDialog> createState() => _ReceiveTransferDialogState();
}

class _ReceiveTransferDialogState extends State<_ReceiveTransferDialog> {
  late final Map<int, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = <int, TextEditingController>{};
    for (final line in widget.detail.lines) {
      final remaining =
          line.dispatchedQty - line.receivedQty - line.returnedQty;
      if (remaining > 0) {
        _controllers[line.productId] =
            TextEditingController(text: remaining.toString());
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.move_to_inbox_rounded,
              color: AppColors.primary,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Receive ${widget.detail.voucher.voucherNo}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final line in widget.detail.lines)
              if (_controllers.containsKey(line.productId))
                Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                  child: TextField(
                    key: ValueKey<String>(
                      'receive_qty_${line.productId}_input',
                    ),
                    controller: _controllers[line.productId],
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: InputDecoration(
                      labelText:
                          '${line.nameSnapshot} (max ${line.dispatchedQty - line.receivedQty - line.returnedQty})',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back'),
        ),
        FilledButton(
          key: const ValueKey<String>('confirm_receive_transfer_btn'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: () {
            final qtyMap = <int, int>{};
            for (final entry in _controllers.entries) {
              final parsed = int.tryParse(entry.value.text.trim()) ?? 0;
              if (parsed > 0) {
                qtyMap[entry.key] = parsed;
              }
            }
            Navigator.of(context).pop(qtyMap);
          },
          child: const Text('Confirm Receive'),
        ),
      ],
    );
  }
}
