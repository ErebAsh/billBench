// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/reports/margin_calculator.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Displays integer-paise cost-vs-selling summary and uncosted item flags (`Phase 73`).
class MarginReportView extends StatelessWidget {
  const MarginReportView({
    required this.summary,
    super.key,
  });

  final MarginSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final marginPositive = summary.estimatedGrossMarginPaise >= 0;
    final visibleItems = summary.items.take(8).toList(growable: false);

    return Container(
      key: const ValueKey<String>('reports_margin_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.trending_up_rounded,
                size: 19,
                color: AppColors.primary,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  l10n.reportsMarginTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: AppColors.primary,
                  ),
                ),
              ),
              if (summary.itemsWithCostCount > 0) ...<Widget>[
                const SizedBox(width: AppTokens.spaceXs),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceSm + 2,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: marginPositive
                            ? AppColors.cream
                            : AppColors.dangerSoft,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                        border: Border.all(
                          color: marginPositive
                              ? AppColors.primaryBorder
                              : AppColors.dangerBorder,
                        ),
                      ),
                      child: Text(
                        '${PaiseFormatter.format(summary.estimatedGrossMarginPaise)} (${summary.formatMarginPercent()})',
                        key: const ValueKey<String>(
                          'reports_margin_total_badge',
                        ),
                        style: textTheme.labelLarge?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: marginPositive
                              ? AppColors.primary
                              : AppColors.danger,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          if (summary.items.isEmpty)
            Text(
              l10n.reportsNoFinalizedSales,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            )
          else ...<Widget>[
            _MarginStatRow(
              label: l10n.reportsMarginCoveredRevenue,
              value: PaiseFormatter.format(summary.coveredRevenuePaise),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            _MarginStatRow(
              label: l10n.reportsMarginCostTotal,
              value: PaiseFormatter.format(summary.coveredCostPaise),
            ),
            if (summary.itemsMissingCostCount > 0) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Container(
                key: const ValueKey<String>(
                  'reports_margin_missing_cost_banner',
                ),
                padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: Text(
                        l10n.reportsMarginMissingCostNotice(
                          summary.itemsMissingCostCount,
                        ),
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: AppTokens.spaceLg),
            ...List<Widget>.generate(visibleItems.length, (int idx) {
              final item = visibleItems[idx];
              final isLast = idx == visibleItems.length - 1;
              return Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : AppTokens.spaceSm),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${item.productName} (${QuantityFormatter.format(item.totalQty, item.unit)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.bodyText,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    if (item.hasCostData)
                      Text(
                        PaiseFormatter.format(item.marginPaise!),
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: item.marginPaise! >= 0
                              ? AppColors.primary
                              : AppColors.danger,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      )
                    else
                      Text(
                        'Cost missing',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _MarginStatRow extends StatelessWidget {
  const _MarginStatRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 13.5,
            ),
          ),
        ),
        Text(
          value,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: AppColors.primary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}
