// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/widgets/category_visual_badge.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Picture-driven oversized grid billing workspace with 1-tap visual weight/rupee
/// selectors and optional `flutter_tts` guided prompts (`F19`).
class IconModeBillingView extends ConsumerStatefulWidget {
  const IconModeBillingView({
    required this.products,
    required this.cart,
    required this.onAddProduct,
    super.key,
  });

  final List<ProductRow> products;
  final CartState cart;
  final VoidCallback onAddProduct;

  @override
  ConsumerState<IconModeBillingView> createState() =>
      _IconModeBillingViewState();
}

class _IconModeBillingViewState extends ConsumerState<IconModeBillingView> {
  ProductVisualCategory? _selectedCategory;

  String _langCode() =>
      ref.read(appLocaleProvider).languageCode == 'hi' ? 'hi' : 'en';

  Future<void> _onTileTap(ProductRow product) async {
    final unit = ProductUnit.fromDbValue(product.unit);
    final lang = _langCode();
    unawaited(
      ref.read(counterTtsServiceProvider).speakIconItemPrompt(
            itemName: product.name,
            unit: unit,
            language: lang,
          ),
    );

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (BuildContext sheetContext) {
        return _VisualQuantitySelectorSheet(
          product: product,
          languageCode: lang,
          onSelectQty: (int qty) {
            final added = ref.read(cartProvider.notifier).addManualProduct(
                  product,
                  qty: qty,
                );
            final updatedTotal = ref.read(cartProvider).totalPaise;
            unawaited(
              ref.read(counterTtsServiceProvider).speakConfirmedLines(
                    lines: <CounterTtsLineItem>[
                      CounterTtsLineItem(
                        name: added.nameSnapshot,
                        qty: added.qty,
                        unit: added.unit,
                        totalPaise: added.lineTotalPaise,
                      ),
                    ],
                    cartTotalPaise: updatedTotal,
                    language: lang,
                  ),
            );
            Navigator.of(sheetContext).pop();
          },
          onSelectBudget: (int budgetPaise) {
            final computed = computeBudgetLine(
              budgetPaise: budgetPaise,
              pricePaise: product.pricePaise,
              unit: unit,
            );
            final added = ref.read(cartProvider.notifier).addManualProduct(
                  product,
                  qty: computed.qty,
                  lockedBudgetPaise: computed.lineTotalPaise,
                );
            final updatedTotal = ref.read(cartProvider).totalPaise;
            unawaited(
              ref.read(counterTtsServiceProvider).speakConfirmedLines(
                    lines: <CounterTtsLineItem>[
                      CounterTtsLineItem(
                        name: added.nameSnapshot,
                        qty: added.qty,
                        unit: added.unit,
                        totalPaise: added.lineTotalPaise,
                      ),
                    ],
                    cartTotalPaise: updatedTotal,
                    language: lang,
                  ),
            );
            Navigator.of(sheetContext).pop();
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(appLocaleProvider).languageCode == 'hi' ? 'hi' : 'en';
    final products = widget.products;

    if (products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.grid_view_rounded,
                size: 56,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                lang == 'hi'
                    ? 'चित्र बिलिंग के लिए पहले उत्पाद जोड़ें'
                    : 'Add products to start Picture Billing',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton(
                key: const ValueKey<String>('icon_mode_empty_add_btn'),
                label: lang == 'hi' ? 'उत्पाद जोड़ें' : 'Add Product',
                icon: Icons.add,
                onPressed: widget.onAddProduct,
              ),
            ],
          ),
        ),
      );
    }

    final presentCategories = products
        .map(CategoryVisualResolver.resolve)
        .toSet()
        .toList(growable: false);

    final activeFilter = presentCategories.contains(_selectedCategory)
        ? _selectedCategory
        : null;

    final filteredProducts = activeFilter == null
        ? products
        : products
            .where((ProductRow p) =>
                CategoryVisualResolver.resolve(p) == activeFilter)
            .toList(growable: false);

    final qtyByProduct = <int, int>{};
    for (final line in widget.cart.lines) {
      qtyByProduct.update(
        line.productId,
        (int prev) => prev + line.qty,
        ifAbsent: () => line.qty,
      );
    }

    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          color: AppColors.surface,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.screenMargin,
            vertical: AppTokens.spaceSm,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                  child: ChoiceChip(
                    key: const ValueKey<String>('icon_cat_all'),
                    label: Text(lang == 'hi' ? 'सभी' : 'All'),
                    selected: activeFilter == null,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _selectedCategory = null),
                  ),
                ),
                ...presentCategories.map((ProductVisualCategory cat) {
                  return Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                    child: ChoiceChip(
                      key: ValueKey<String>('icon_cat_${cat.name}'),
                      avatar: Icon(cat.icon, size: 16, color: cat.foreground),
                      label: Text(cat.labelForLanguage(lang)),
                      selected: activeFilter == cat,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: (_) => setState(() => _selectedCategory = cat),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        if (widget.cart.lines.isNotEmpty)
          Container(
            width: double.infinity,
            color: AppColors.primarySoft,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.screenMargin,
              vertical: AppTokens.spaceSm,
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: widget.cart.lines.map((CartLineEntry line) {
                  return Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceSm),
                    child: Chip(
                      label: Text(
                        '${line.nameSnapshot} • ${QuantityFormatter.format(line.qty, line.unit)} (${PaiseFormatter.format(line.lineTotalPaise)})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      onDeleted: () => ref
                          .read(cartProvider.notifier)
                          .removeLine(line.lineId),
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
          ),
        const Divider(height: 1, color: AppColors.borderSubtle),
        Expanded(
          child: GridView.builder(
            key: const ValueKey<String>('icon_mode_grid'),
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: AppTokens.cardGap,
              crossAxisSpacing: AppTokens.cardGap,
              childAspectRatio: 0.96,
            ),
            itemCount: filteredProducts.length,
            itemBuilder: (BuildContext context, int index) {
              final product = filteredProducts[index];
              final unit = ProductUnit.fromDbValue(product.unit);
              final inCartQty = qtyByProduct[product.id] ?? 0;
              return _IconProductTile(
                product: product,
                unit: unit,
                inCartQty: inCartQty,
                onTap: () => unawaited(_onTileTap(product)),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IconProductTile extends StatelessWidget {
  const _IconProductTile({
    required this.product,
    required this.unit,
    required this.inCartQty,
    required this.onTap,
  });

  final ProductRow product;
  final ProductUnit unit;
  final int inCartQty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: BorderSide(
          color: inCartQty > 0 ? AppColors.primary : AppColors.borderSubtle,
          width: inCartQty > 0 ? 2 : AppTokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('icon_tile_${product.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Stack(
            children: <Widget>[
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    CategoryVisualBadge(product: product, size: 60),
                    const SizedBox(height: AppTokens.spaceSm),
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (inCartQty > 0)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      QuantityFormatter.format(inCartQty, unit),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisualQuantitySelectorSheet extends StatelessWidget {
  const _VisualQuantitySelectorSheet({
    required this.product,
    required this.languageCode,
    required this.onSelectQty,
    required this.onSelectBudget,
  });

  final ProductRow product;
  final String languageCode;
  final ValueChanged<int> onSelectQty;
  final ValueChanged<int> onSelectBudget;

  @override
  Widget build(BuildContext context) {
    final unit = ProductUnit.fromDbValue(product.unit);
    final textTheme = Theme.of(context).textTheme;

    final qtyChoices = switch (unit) {
      ProductUnit.piece => const <({int qty, String label})>[
          (qty: 1, label: '1 pc'),
          (qty: 2, label: '2 pc'),
          (qty: 5, label: '5 pc'),
          (qty: 10, label: '10 pc'),
        ],
      ProductUnit.kg => const <({int qty, String label})>[
          (qty: 250, label: '250 g'),
          (qty: 500, label: '500 g'),
          (qty: 1000, label: '1 kg'),
          (qty: 2000, label: '2 kg'),
        ],
      ProductUnit.litre => const <({int qty, String label})>[
          (qty: 250, label: '250 ml'),
          (qty: 500, label: '500 ml'),
          (qty: 1000, label: '1 L'),
          (qty: 2000, label: '2 L'),
        ],
    };

    const budgetChoicesPaise = <int>[1000, 2000, 5000, 10000];
    final supportsBudget =
        unit != ProductUnit.piece && product.pricePaise > 0;

    return Padding(
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              CategoryVisualBadge(product: product, size: 56),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      product.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
                tooltip: 'Close',
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceLg),
          Text(
            languageCode == 'hi' ? 'मात्रा चुनें' : 'Tap Quantity / Weight',
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: AppTokens.spaceSm,
            crossAxisSpacing: AppTokens.spaceSm,
            childAspectRatio: 2.3,
            children: qtyChoices.map((choice) {
              final linePrice =
                  lineTotalPaise(product.pricePaise, choice.qty, unit);
              return CounterButton(
                key: ValueKey<String>('icon_qty_${choice.qty}'),
                label: '${choice.label} (${PaiseFormatter.format(linePrice)})',
                variant: CounterButtonVariant.tonal,
                minHeight: AppTokens.largeTileHeight,
                onPressed: () => onSelectQty(choice.qty),
              );
            }).toList(growable: false),
          ),
          if (supportsBudget) ...<Widget>[
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              languageCode == 'hi' ? 'या रुपये के हिसाब से' : 'Or Tap Rupee Note',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: AppTokens.spaceSm,
              crossAxisSpacing: AppTokens.spaceSm,
              childAspectRatio: 2.3,
              children: budgetChoicesPaise.map((int budgetPaise) {
                final estQty =
                    qtyFromBudgetPaise(budgetPaise, product.pricePaise);
                return CounterButton(
                  key: ValueKey<String>('icon_budget_$budgetPaise'),
                  label:
                      '₹${budgetPaise ~/ 100} (${QuantityFormatter.format(estQty, unit)})',
                  variant: CounterButtonVariant.secondary,
                  minHeight: AppTokens.largeTileHeight,
                  onPressed: () => onSelectBudget(budgetPaise),
                );
              }).toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }
}
