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
class ProductTile extends StatefulWidget {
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
  State<ProductTile> createState() => _ProductTileState();
}

class _ProductTileState extends State<ProductTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final textTheme = Theme.of(context).textTheme;
    final unit = ProductUnit.fromDbValue(product.unit);
    final isLowStock =
        product.active && product.stockQty <= product.lowStockQty;
    final hasBarcode =
        product.barcode != null && product.barcode!.trim().isNotEmpty;
    final rateLabel =
        '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}';
    final stockLabel =
        'Stock: ${QuantityFormatter.format(product.stockQty, unit)}';

    final surfaceColor = !product.active
        ? AppColors.surfaceMuted
        : isLowStock
            ? AppColors.warningSoft
            : AppColors.surface;
    final borderColor =
        isLowStock ? AppColors.warningBorder : AppColors.borderSubtle;

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: Material(
        color: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: BorderSide(color: borderColor, width: AppTokens.borderWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>('product_tile_${product.id}'),
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          onTap: widget.onTap,
          onHighlightChanged: (bool highlighted) {
            if (_pressed != highlighted) {
              setState(() => _pressed = highlighted);
            }
          },
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: AppTokens.largeTileHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd,
                vertical: AppTokens.spaceMd,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _ProductThumbnail(
                    imagePath: product.imagePath,
                    unit: unit,
                    active: product.active,
                    isLowStock: isLowStock,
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
                                  fontWeight: FontWeight.w600,
                                  color: product.active
                                      ? AppColors.primary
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
                                fontWeight: FontWeight.w700,
                                color: product.active
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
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
                                background: AppColors.successSoft,
                                borderColor: AppColors.successBorder,
                                foreground: AppColors.success,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceXs),
                  IconButton(
                    key: ValueKey<String>(
                      'product_toggle_active_${product.id}',
                    ),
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
                    onPressed: widget.onToggleActive,
                  ),
                ],
              ),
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
    required this.unit,
    required this.active,
    required this.isLowStock,
  });

  final String? imagePath;
  final ProductUnit unit;
  final bool active;
  final bool isLowStock;

  @override
  Widget build(BuildContext context) {
    final trimmed = imagePath?.trim();
    final hasFile =
        trimmed != null && trimmed.isNotEmpty && File(trimmed).existsSync();

    final bgColor = !active
        ? AppColors.surface
        : isLowStock
            ? AppColors.surface
            : AppColors.surfaceMuted;

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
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
    final iconData = switch (unit) {
      ProductUnit.kg => Icons.scale_outlined,
      ProductUnit.litre => Icons.water_drop_outlined,
      ProductUnit.piece => Icons.inventory_2_outlined,
    };
    return Icon(
      iconData,
      size: 24,
      color: !active
          ? AppColors.border
          : isLowStock
              ? AppColors.warning
              : AppColors.secondary,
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
      ),
    );
  }
}
