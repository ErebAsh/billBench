// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

/// Semantic tone for [KpiCard] accents.
enum KpiCardTone {
  neutral,
  positive,
  warning,
  danger,
}

/// High-contrast metric card used on Home, Khata, and Reports screens.
class KpiCard extends StatelessWidget {
  const KpiCard({
    required this.label,
    required this.value,
    this.subtitle,
    this.tone = KpiCardTone.neutral,
    this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final String? subtitle;
  final KpiCardTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = _toneColors(tone);

    final inner = Padding(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.labelColor,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: textTheme.titleLarge?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: palette.valueColor,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: AppTokens.minTouchTarget,
        minHeight: AppTokens.minTouchTarget,
      ),
      child: Material(
        color: palette.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: BorderSide(
            color: palette.border,
            width: AppTokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                child: inner,
              )
            : inner,
      ),
    );
  }

  _KpiTonePalette _toneColors(KpiCardTone tone) => switch (tone) {
        KpiCardTone.neutral => const _KpiTonePalette(
            background: AppColors.surface,
            border: AppColors.borderSubtle,
            labelColor: AppColors.textSecondary,
            valueColor: AppColors.textPrimary,
          ),
        KpiCardTone.positive => const _KpiTonePalette(
            background: AppColors.primarySoft,
            border: AppColors.primaryBorder,
            labelColor: AppColors.primary,
            valueColor: AppColors.textPrimary,
          ),
        KpiCardTone.warning => const _KpiTonePalette(
            background: AppColors.warningSoft,
            border: AppColors.warningBorder,
            labelColor: AppColors.warning,
            valueColor: AppColors.textPrimary,
          ),
        KpiCardTone.danger => const _KpiTonePalette(
            background: AppColors.dangerSoft,
            border: AppColors.dangerBorder,
            labelColor: AppColors.danger,
            valueColor: AppColors.danger,
          ),
      };
}

class _KpiTonePalette {
  const _KpiTonePalette({
    required this.background,
    required this.border,
    required this.labelColor,
    required this.valueColor,
  });

  final Color background;
  final Color border;
  final Color labelColor;
  final Color valueColor;
}
