// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

typedef LowStockTextSharer = Future<void> Function(String text);

/// Injectable OS share-sheet seam (`F14`), overridden in widget tests.
final lowStockShareProvider = Provider<LowStockTextSharer>((Ref ref) {
  return (String text) => SharePlus.instance.share(
        ShareParams(text: text, subject: 'Low Stock List'),
      );
});

/// Screen listing active products at or below `low_stock_qty` with quick
/// purchase restocking (`F13`) and OS list sharing (`F14`).
class LowStockScreen extends ConsumerWidget {
  const LowStockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lowStockAsync = ref.watch(lowStockProductsProvider);
    final shopName = ref.watch(shopProfileProvider).asData?.value?.name;
    final items = lowStockAsync.asData?.value ?? const <ProductRow>[];

    final l10n = context.l10n;
    return AppShell(
      title: items.isEmpty
          ? l10n.navLowStockAlertsTitle
          : '${l10n.navLowStockAlertsTitle} (${items.length})',
      actions: [
        IconButton(
          key: const ValueKey<String>('low_stock_reorder_planner_btn'),
          tooltip: 'Smart Reorder Planner',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.auto_graph_rounded,
            color: AppColors.primary,
          ),
          onPressed: () => unawaited(AppRouter.goToReorderPlanner(context)),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: CounterButton(
            key: const ValueKey<String>('low_stock_share_btn'),
            label: l10n.actionShare,
            icon: Icons.share_outlined,
            variant: CounterButtonVariant.secondary,
            onPressed: items.isEmpty
                ? null
                : () => unawaited(
                      _shareList(
                        context,
                        ref,
                        items: items,
                        shopName: shopName,
                      ),
                    ),
          ),
        ),
      ],
      body: lowStockAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load low-stock items.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton(
                label: 'Retry',
                variant: CounterButtonVariant.secondary,
                onPressed: () => ref.invalidate(lowStockProductsProvider),
              ),
            ],
          ),
        ),
        data: (List<ProductRow> rows) {
          if (rows.isEmpty) {
            return const _AllStockedEmptyView();
          }

          return ListView.separated(
            key: const ValueKey<String>('low_stock_list_view'),
            itemCount: rows.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppTokens.spaceSm),
            itemBuilder: (BuildContext context, int index) {
              final product = rows[index];
              return _LowStockCard(
                product: product,
                onRestock: () => unawaited(
                  _openRestockDialog(context, ref, product),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _shareList(
    BuildContext context,
    WidgetRef ref, {
    required List<ProductRow> items,
    String? shopName,
  }) async {
    final text = StockRepository.formatLowStockShareText(
      items,
      shopName: shopName,
    );
    try {
      await ref.read(lowStockShareProvider)(text);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open share sheet.')),
      );
    }
  }

  Future<void> _openRestockDialog(
    BuildContext context,
    WidgetRef ref,
    ProductRow product,
  ) async {
    final qtyDelta = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _RestockDialog(product: product);
      },
    );
    if (qtyDelta == null || qtyDelta <= 0 || !context.mounted) return;

    try {
      await ref.read(stockRepositoryProvider).adjustStock(
            productId: product.id,
            qtyDelta: qtyDelta,
            reason: StockAdjustmentReason.purchase,
          );
      if (!context.mounted) return;
      final unit = ProductUnit.fromDbValue(product.unit);
      final addedLabel = QuantityFormatter.format(qtyDelta, unit);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Restocked ${product.name} (+$addedLabel).')),
        );
    } on AppFailure catch (failure) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update stock.')),
      );
    }
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({
    required this.product,
    required this.onRestock,
  });

  final ProductRow product;
  final VoidCallback onRestock;

  @override
  Widget build(BuildContext context) {
    final unit = ProductUnit.fromDbValue(product.unit);
    final local = product.localName?.trim();
    final title = (local == null || local.isEmpty)
        ? product.name
        : '${product.name} ($local)';
    final stockText = QuantityFormatter.format(product.stockQty, unit);
    final limitText = QuantityFormatter.format(product.lowStockQty, unit);

    return Container(
      key: ValueKey<String>('low_stock_card_${product.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.warningBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  'Stock: $stockText (Limit: $limitText)',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.warning,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          CounterButton(
            key: ValueKey<String>('low_stock_restock_btn_${product.id}'),
            label: 'Restock',
            icon: Icons.add,
            onPressed: onRestock,
          ),
        ],
      ),
    );
  }
}

class _RestockDialog extends StatefulWidget {
  const _RestockDialog({required this.product});

  final ProductRow product;

  @override
  State<_RestockDialog> createState() => _RestockDialogState();
}

class _RestockDialogState extends State<_RestockDialog> {
  final TextEditingController _customController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = ProductUnit.fromDbValue(widget.product.unit);
    final presets = _presetsForUnit(unit);

    return AlertDialog(
      title: Text('Restock ${widget.product.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Current: ${QuantityFormatter.format(widget.product.stockQty, unit)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: presets
                  .map(
                    (_RestockPreset preset) => CounterButton(
                      key: ValueKey<String>('restock_preset_${preset.baseQty}'),
                      label: '+${preset.label}',
                      variant: CounterButtonVariant.secondary,
                      onPressed: () =>
                          Navigator.of(context).pop(preset.baseQty),
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('restock_custom_qty_field'),
              controller: _customController,
              keyboardType: TextInputType.numberWithOptions(
                decimal: unit != ProductUnit.piece,
              ),
              decoration: InputDecoration(
                labelText: 'Custom qty (${unit.shortLabel})',
                hintText: unit == ProductUnit.piece ? 'e.g. 12' : 'e.g. 2.5',
                errorText: _errorText,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey<String>('restock_cancel_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CounterButton(
          key: const ValueKey<String>('restock_confirm_btn'),
          label: 'Add Stock',
          onPressed: () => _submitCustom(unit),
        ),
      ],
    );
  }

  void _submitCustom(ProductUnit unit) {
    final parsed = QuantityFormatter.parseToBaseUnit(
      _customController.text,
      unit: unit,
    );
    if (parsed == null || parsed <= 0) {
      setState(() => _errorText = 'Enter a quantity greater than 0.');
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  static List<_RestockPreset> _presetsForUnit(ProductUnit unit) => switch (unit) {
        ProductUnit.kg => const <_RestockPreset>[
            _RestockPreset(label: '5 kg', baseQty: 5000),
            _RestockPreset(label: '10 kg', baseQty: 10000),
            _RestockPreset(label: '25 kg', baseQty: 25000),
          ],
        ProductUnit.litre => const <_RestockPreset>[
            _RestockPreset(label: '5 L', baseQty: 5000),
            _RestockPreset(label: '10 L', baseQty: 10000),
            _RestockPreset(label: '20 L', baseQty: 20000),
          ],
        ProductUnit.piece => const <_RestockPreset>[
            _RestockPreset(label: '10 pc', baseQty: 10),
            _RestockPreset(label: '25 pc', baseQty: 25),
            _RestockPreset(label: '50 pc', baseQty: 50),
          ],
      };
}

class _RestockPreset {
  const _RestockPreset({required this.label, required this.baseQty});

  final String label;
  final int baseQty;
}

class _AllStockedEmptyView extends StatelessWidget {
  const _AllStockedEmptyView();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_outline,
              size: 40,
              color: AppColors.primary,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              'All items are stocked',
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'No active products are at or below their low-stock threshold.',
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
