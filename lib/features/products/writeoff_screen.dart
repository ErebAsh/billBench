// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/features/products/widgets/supplier_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counter screen for recording supplier purchase returns and damaged/expired
/// inventory write-offs with integer-paise P&L impact (`Phase 119`).
class WriteoffScreen extends ConsumerStatefulWidget {
  const WriteoffScreen({
    this.initialProductId,
    super.key,
  });

  final int? initialProductId;

  @override
  ConsumerState<WriteoffScreen> createState() => _WriteoffScreenState();
}

class _WriteoffScreenState extends ConsumerState<WriteoffScreen> {
  final TextEditingController _qtyController = TextEditingController(text: '1');
  final TextEditingController _costController = TextEditingController();
  final TextEditingController _recoveredController =
      TextEditingController(text: '0');
  final TextEditingController _notesController = TextEditingController();

  ProductRow? _selectedProduct;
  SupplierRow? _selectedSupplier;
  WriteoffReasonCode _reasonCode = WriteoffReasonCode.damaged;
  bool _submitting = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    final initialId = widget.initialProductId;
    if (initialId != null) {
      unawaited(_loadInitialProduct(initialId));
    }
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _costController.dispose();
    _recoveredController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialProduct(int productId) async {
    final prod = await ref.read(productRepositoryProvider).getById(productId);
    if (!mounted || prod == null) return;
    _selectProduct(prod);
  }

  void _selectProduct(ProductRow product) {
    setState(() {
      _selectedProduct = product;
      _qtyController.text = '1';
      _costController.text =
          PaiseFormatter.formatPlain(product.costPaise ?? product.pricePaise);
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Future<void> _pickSupplier() async {
    final picked = await showSupplierPickerSheet(
      context,
      selectedSupplierId: _selectedSupplier?.id,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedSupplier = picked.supplier;
    });
  }

  Future<void> _submit() async {
    final product = _selectedProduct;
    if (product == null) {
      setState(() => _errorMessage = 'Select a product to write off.');
      return;
    }

    final unit = ProductUnit.fromDbValue(product.unit);
    final qty = QuantityFormatter.parseToBaseUnit(
      _qtyController.text.trim(),
      unit: unit,
    );
    if (qty == null || qty <= 0) {
      setState(() {
        _errorMessage = 'Enter a valid quantity in ${unit.shortLabel}.';
      });
      return;
    }

    final costPaise = PaiseFormatter.parseInput(_costController.text.trim());
    if (costPaise == null || costPaise < 0) {
      setState(() => _errorMessage = 'Enter a valid unit cost in rupees.');
      return;
    }

    var recoveredPaise = 0;
    if (_reasonCode.isSupplierReturn) {
      final parsedRecovered =
          PaiseFormatter.parseInput(_recoveredController.text.trim());
      if (parsedRecovered == null || parsedRecovered < 0) {
        setState(() => _errorMessage = 'Enter a valid recovered amount.');
        return;
      }
      recoveredPaise = parsedRecovered;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      final result = await ref.read(writeoffRepositoryProvider).recordWriteoff(
            StockWriteoffInput(
              productId: product.id,
              reasonCode: _reasonCode,
              qty: qty,
              unitCostPaise: costPaise,
              supplierId: _reasonCode.isSupplierReturn
                  ? _selectedSupplier?.id
                  : null,
              recoveredPaise: recoveredPaise,
              notes: _notesController.text.trim(),
            ),
          );
      if (!mounted) return;
      setState(() {
        _selectedProduct = result.updatedProduct;
        _qtyController.text = '1';
        _recoveredController.text = '0';
        _notesController.clear();
        _submitting = false;
        _successMessage =
            'Recorded ${result.writeoff.writeoffNo}: Net P&L impact '
            '${PaiseFormatter.format(result.writeoff.netLossPaise)}.';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final products =
        ref.watch(activeProductsProvider).asData?.value ?? const <ProductRow>[];
    final pnl = ref.watch(writeoffPnlSummaryProvider).asData?.value;
    final history =
        ref.watch(recentWriteoffsProvider).asData?.value ??
            const <StockWriteoffDetail>[];

    if (_selectedProduct == null && products.isNotEmpty) {
      _selectedProduct = products.first;
      _costController.text = PaiseFormatter.formatPlain(
        _selectedProduct!.costPaise ?? _selectedProduct!.pricePaise,
      );
    }

    final activeProd = _selectedProduct;
    final activeUnit = activeProd == null
        ? ProductUnit.piece
        : ProductUnit.fromDbValue(activeProd.unit);
    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: 'Stock Write-Off & Returns',
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('writeoff_submit_btn'),
        label: _reasonCode.isSupplierReturn
            ? 'Record Supplier Return'
            : 'Record Stock Write-Off',
        icon: Icons.check,
        isLoading: _submitting,
        onPressed: _submitting ? null : () => unawaited(_submit()),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PnlHeaderCard(pnl: pnl),
            const SizedBox(height: AppTokens.cardGap),
            if (_successMessage != null) ...[
              Container(
                key: const ValueKey<String>('writeoff_success_banner'),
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
                key: const ValueKey<String>('writeoff_error_banner'),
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
            if (products.isNotEmpty)
              DropdownButtonFormField<int>(
                key: const ValueKey<String>('writeoff_product_dd'),
                initialValue: activeProd?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Product *'),
                items: [
                  for (final p in products)
                    DropdownMenuItem<int>(
                      value: p.id,
                      child: Text(
                        '${p.name} (Stock: ${QuantityFormatter.format(p.stockQty, ProductUnit.fromDbValue(p.unit))})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (int? id) {
                  if (id == null) return;
                  for (final p in products) {
                    if (p.id == id) {
                      _selectProduct(p);
                      break;
                    }
                  }
                },
              ),
            const SizedBox(height: AppTokens.spaceSm),
            Text('Reason Code', style: textTheme.titleSmall),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: [
                for (final code in WriteoffReasonCode.values)
                  ChoiceChip(
                    key: ValueKey<String>('writeoff_reason_${code.dbValue}'),
                    label: Text(code.displayLabel),
                    selected: _reasonCode == code,
                    onSelected: (_) => setState(() {
                      _reasonCode = code;
                      _errorMessage = null;
                    }),
                  ),
              ],
            ),
            if (_reasonCode.isSupplierReturn) ...[
              const SizedBox(height: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('writeoff_supplier_btn'),
                label: _selectedSupplier == null
                    ? 'Select Supplier (Optional)'
                    : 'Supplier: ${_selectedSupplier!.name}',
                icon: Icons.local_shipping_outlined,
                variant: CounterButtonVariant.secondary,
                expand: true,
                onPressed: () => unawaited(_pickSupplier()),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('writeoff_qty_field'),
                    controller: _qtyController,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: activeUnit != ProductUnit.piece,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Qty (${activeUnit.shortLabel}) *',
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('writeoff_cost_field'),
                    controller: _costController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Unit Cost (₹/${activeUnit.shortLabel})',
                      prefixText: '₹ ',
                    ),
                  ),
                ),
              ],
            ),
            if (_reasonCode.isSupplierReturn) ...[
              const SizedBox(height: AppTokens.spaceSm),
              TextField(
                key: const ValueKey<String>('writeoff_recovered_field'),
                controller: _recoveredController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Supplier Credit / Cash Recovered (₹)',
                  prefixText: '₹ ',
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('writeoff_notes_field'),
              controller: _notesController,
              decoration: const InputDecoration(
                labelText: 'Notes (Optional)',
                hintText: 'e.g. Expired batch Dec 2026',
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              'Recent Write-Offs & Returns',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (history.isEmpty)
              Text(
                'No write-offs recorded yet.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              )
            else
              for (final detail in history)
                Container(
                  key: ValueKey<String>(
                    'writeoff_card_${detail.entry.writeoffNo}',
                  ),
                  margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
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
                              '${detail.entry.writeoffNo} • ${detail.productName}',
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${detail.reason.displayLabel} • '
                              '${QuantityFormatter.format(detail.entry.qty, detail.productUnit)}',
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Loss ${PaiseFormatter.format(detail.entry.netLossPaise)}',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: detail.entry.netLossPaise > 0
                              ? AppColors.danger
                              : AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _PnlHeaderCard extends StatelessWidget {
  const _PnlHeaderCard({required this.pnl});

  final WriteoffPnlSummary? pnl;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final totalCost = pnl?.totalCostImpactPaise ?? 0;
    final totalRecovered = pnl?.totalRecoveredPaise ?? 0;
    final totalLoss = pnl?.totalNetLossPaise ?? 0;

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
            child: _MetricCol(
              label: 'Cost Impact',
              value: PaiseFormatter.format(totalCost),
              style: textTheme,
            ),
          ),
          Expanded(
            child: _MetricCol(
              label: 'Recovered',
              value: PaiseFormatter.format(totalRecovered),
              style: textTheme,
            ),
          ),
          Expanded(
            child: _MetricCol(
              label: 'Net P&L Loss',
              value: PaiseFormatter.format(totalLoss),
              style: textTheme,
              highlightDanger: totalLoss > 0,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCol extends StatelessWidget {
  const _MetricCol({
    required this.label,
    required this.value,
    required this.style,
    this.highlightDanger = false,
  });

  final String label;
  final String value;
  final TextTheme style;
  final bool highlightDanger;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: style.labelSmall?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: style.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: highlightDanger ? AppColors.danger : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
