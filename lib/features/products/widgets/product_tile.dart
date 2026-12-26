// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:flutter/material.dart';

/// High-contrast catalog card showing product thumbnail, unit rate, stock
/// status badges, and a `>= 48 dp` soft-deactivate/reactivate toggle (`F2`).
class ProductTile extends StatelessWidget {
  const ProductTile({
    required this.product,
    required this.onTap,
    required this.onToggleActive,
    super.key,
  });

  final ProductRow product;
  final VoidCallback onTap;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final unit = ProductUnit.fromDbValue(product.unit);
    final isLowStock = product.active && product.stockQty <= product.lowStockQty;
    final hasBarcode =
        product.barcode != null && product.barcode!.trim().isNotEmpty;
    final rateLabel =
        '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}';
    final stockLabel =
        'Stock: ${QuantityFormatter.format(product.stockQty, unit)}';

    final surfaceColor =
        product.active ? AppColors.surface : AppColors.surfaceMuted;
    final borderColor =
        isLowStock ? AppColors.warningBorder : AppColors.borderSubtle;

    return Material(
      color: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: InkWell(
        key: ValueKey<String>('product_tile_${product.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTokens.largeTileHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceMd,
              vertical: AppTokens.spaceSm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _ProductThumbnail(
                  imagePath: product.imagePath,
                  active: product.active,
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              _displayTitle(product),
                              style: textTheme.titleMedium?.copyWith(
                                color: product.active
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppTokens.spaceSm),
                          Text(
                            rateLabel,
                            style: textTheme.titleMedium?.copyWith(
                              color: product.active
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Wrap(
                        spacing: AppTokens.spaceSm,
                        runSpacing: AppTokens.spaceXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            stockLabel,
                            style: textTheme.bodyMedium?.copyWith(
                              color: isLowStock
                                  ? AppColors.warning
                                  : AppColors.textSecondary,
                              fontWeight: isLowStock
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                          if (isLowStock)
                            const _StatusBadge(
                              label: 'LOW',
                              background: AppColors.warningSoft,
                              borderColor: AppColors.warningBorder,
                              foreground: AppColors.warning,
                            ),
                          if (!product.active)
                            const _StatusBadge(
                              label: 'INACTIVE',
                              background: AppColors.surface,
                              borderColor: AppColors.border,
                              foreground: AppColors.textSecondary,
                            ),
                          if (hasBarcode)
                            const _StatusBadge(
                              label: 'EAN',
                              background: AppColors.primarySoft,
                              borderColor: AppColors.primaryBorder,
                              foreground: AppColors.primary,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.spaceXs),
                IconButton(
                  key: ValueKey<String>('product_toggle_active_${product.id}'),
                  tooltip: product.active
                      ? 'Deactivate product'
                      : 'Reactivate product',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: Icon(
                    product.active
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: product.active
                        ? AppColors.textSecondary
                        : AppColors.primary,
                  ),
                  onPressed: onToggleActive,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _displayTitle(ProductRow product) {
    final local = product.localName?.trim();
    if (local == null || local.isEmpty) {
      return product.name;
    }
    return '${product.name} ($local)';
  }
}

class _ProductThumbnail extends StatelessWidget {
  const _ProductThumbnail({
    required this.imagePath,
    required this.active,
  });

  final String? imagePath;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final trimmed = imagePath?.trim();
    final hasFile =
        trimmed != null && trimmed.isNotEmpty && File(trimmed).existsSync();

    return Container(
      width: AppTokens.minTouchTarget,
      height: AppTokens.minTouchTarget,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasFile
          ? Image.file(
              File(trimmed),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _placeholderIcon(),
            )
          : _placeholderIcon(),
    );
  }

  Widget _placeholderIcon() {
    return Icon(
      Icons.inventory_2_outlined,
      size: 22,
      color: active ? AppColors.textSecondary : AppColors.border,
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.background,
    required this.borderColor,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color borderColor;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
