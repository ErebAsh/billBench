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
    final qtyLabel =
        qty == null ? 'Static Pack' : QuantityFormatter.format(qty!, unit);
    final rateLabel =
        'Rate: ${PaiseFormatter.format(unitPricePaise)}${unit.rateSuffix}';

    return Container(
      key: const ValueKey<String>('label_preview_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primaryBorder,
          width: 1.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      shopName.toUpperCase(),
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                AppDates.formatDisplayDate(packedAt),
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const Divider(
            height: AppTokens.spaceLg,
            color: AppColors.borderSubtle,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      itemTitle,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      qtyLabel,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.bodyText,
                      ),
                    ),
                    Text(
                      rateLabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    PaiseFormatter.format(pricePaise),
                    style: textTheme.headlineSmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  if (qty == null)
                    Container(
                      margin: const EdgeInsets.only(top: 3),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                      ),
                      child: Text(
                        'Live Price',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceLg,
              vertical: AppTokens.spaceSm + 2,
            ),
            child: BarcodeWidget(
              barcode: Barcode.code128(),
              data: barcodeData,
              height: 60,
              drawText: true,
              style: textTheme.labelLarge?.copyWith(
                color: AppColors.textPrimary,
                letterSpacing: 1.0,
              ),
            ),
          ),
          if (isUnsavedPreview) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Preview code — tap Create Labels to assign unique SL IDs.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontSize: 11.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
