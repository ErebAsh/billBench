// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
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
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: 'Back',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.primary),
        ),
        title: Text(
          items.isEmpty
              ? l10n.navLowStockAlertsTitle
              : '${l10n.navLowStockAlertsTitle} (${items.length})',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 19,
                color: AppColors.primary,
              ),
        ),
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
            child: Center(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('low_stock_share_btn'),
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
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppTokens.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
                icon: const Icon(Icons.share_outlined, size: 17),
                label: Text(l10n.actionShare),
              ),
            ),
          ),
        ],
      ),
      body: lowStockAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load low-stock items.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              OutlinedButton(
                onPressed: () => ref.invalidate(lowStockProductsProvider),
                child: const Text('Retry'),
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
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              AppTokens.spaceSm,
              AppTokens.screenMargin,
              AppTokens.spaceXl,
            ),
            itemCount: rows.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppTokens.spaceSm + 2),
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
    final qtyDelta = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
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
    final ratio = product.lowStockQty <= 0
        ? 0.0
        : (product.stockQty / product.lowStockQty).clamp(0.0, 1.0);
    final isCritical = ratio <= 0.35;
    final accentColor = isCritical ? AppColors.danger : AppColors.warning;
    final softColor = isCritical ? AppColors.dangerSoft : AppColors.warningSoft;
    final borderColor =
        isCritical ? AppColors.dangerBorder : AppColors.warningBorder;
    final imgPath = product.imagePath?.trim() ?? '';
    final hasImage = imgPath.isNotEmpty && File(imgPath).existsSync();

    return Container(
      key: ValueKey<String>('low_stock_card_${product.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: softColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: hasImage
                ? Image.file(
                    File(imgPath),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.inventory_2_outlined,
                      size: 22,
                      color: accentColor,
                    ),
                  )
                : Icon(
                    Icons.inventory_2_outlined,
                    size: 22,
                    color: accentColor,
                  ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Stock: $stockText (Limit: $limitText)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: accentColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 5,
                    color: accentColor,
                    backgroundColor: softColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm + 2),
          ElevatedButton.icon(
            key: ValueKey<String>('low_stock_restock_btn_${product.id}'),
            onPressed: onRestock,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, AppTokens.minTouchTarget),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.textOnAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Restock'),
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin + 2,
          AppTokens.spaceSm + 2,
          AppTokens.screenMargin + 2,
          AppTokens.screenMargin + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),
              Text(
                'Restock ${widget.product.name}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                'Current: ${QuantityFormatter.format(widget.product.stockQty, unit)}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceSm,
                children: presets
                    .map(
                      (_RestockPreset preset) => OutlinedButton(
                        key: ValueKey<String>(
                          'restock_preset_${preset.baseQty}',
                        ),
                        onPressed: () =>
                            Navigator.of(context).pop(preset.baseQty),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppTokens.minTouchTarget),
                          backgroundColor: const Color(0xFFEAF1DF),
                          foregroundColor: AppColors.primary,
                          side:
                              const BorderSide(color: AppColors.primaryBorder),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusPill),
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        child: Text('+${preset.label}'),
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
              const SizedBox(height: AppTokens.spaceLg),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: OutlinedButton(
                      key: const ValueKey<String>('restock_cancel_btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    flex: 5,
                    child: ElevatedButton.icon(
                      key: const ValueKey<String>('restock_confirm_btn'),
                      onPressed: () => _submitCustom(unit),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        elevation: 0,
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.textOnAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 19),
                      label: const Text('Add Stock'),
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
