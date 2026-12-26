// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter/material.dart';

/// High-contrast sticker preview card showing shop header, item snapshot price,
/// packing date, and a Code 128 barcode with blank quiet zones (`F4`).
class LabelPreviewCard extends StatelessWidget {
  const LabelPreviewCard({
    required this.shopName,
    required this.productName,
    required this.unit,
    required this.unitPricePaise,
    required this.pricePaise,
    required this.packedAt,
    required this.barcodeData,
    this.localName,
    this.qty,
    this.isUnsavedPreview = false,
    super.key,
  });

  final String shopName;
  final String productName;
  final String? localName;
  final ProductUnit unit;
  final int unitPricePaise;
  final int? qty;
  final int pricePaise;
  final DateTime packedAt;
  final String barcodeData;
  final bool isUnsavedPreview;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final trimmedLocal = localName?.trim();
    final itemTitle = (trimmedLocal == null || trimmedLocal.isEmpty)
        ? productName
        : '$productName ($trimmedLocal)';
    final qtyLabel = qty == null
        ? 'Static Pack'
        : QuantityFormatter.format(qty!, unit);
    final rateLabel =
        'Rate: ${PaiseFormatter.format(unitPricePaise)}${unit.rateSuffix}';

    return Container(
      key: const ValueKey<String>('label_preview_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  shopName.toUpperCase(),
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                AppDates.formatDisplayDate(packedAt),
                style: textTheme.bodyMedium,
              ),
            ],
          ),
          const Divider(height: AppTokens.spaceMd, color: AppColors.borderSubtle),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemTitle,
                      style: textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      qtyLabel,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(rateLabel, style: textTheme.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    PaiseFormatter.format(pricePaise),
                    style: textTheme.titleLarge?.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                  if (qty == null)
                    Text(
                      'Live Price',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceLg,
              vertical: AppTokens.spaceSm,
            ),
            child: BarcodeWidget(
              barcode: Barcode.code128(),
              data: barcodeData,
              height: 58,
              drawText: true,
              style: textTheme.labelLarge?.copyWith(
                color: AppColors.textPrimary,
                letterSpacing: 1.0,
              ),
            ),
          ),
          if (isUnsavedPreview) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Preview code — tap Create Labels to assign unique SL IDs.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
