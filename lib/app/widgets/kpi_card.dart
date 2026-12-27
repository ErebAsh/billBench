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
class KpiCard extends StatefulWidget {
  const KpiCard({
    required this.label,
    required this.value,
    this.subtitle,
    this.icon,
    this.tone = KpiCardTone.neutral,
    this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final KpiCardTone tone;
  final VoidCallback? onTap;

  @override
  State<KpiCard> createState() => _KpiCardState();
}

class _KpiCardState extends State<KpiCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = _toneColors(widget.tone);

    final inner = Padding(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.icon != null) ...[
            Icon(widget.icon, size: 20, color: palette.iconColor),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: palette.labelColor,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              widget.value,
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
          if (widget.subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              widget.subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: palette.subtitleColor,
              ),
            ),
          ],
        ],
      ),
    );

    final card = AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: Material(
        color: palette.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: BorderSide(
            color: palette.border,
            width: AppTokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.onTap != null
            ? InkWell(
                onTap: widget.onTap,
                onHighlightChanged: (bool highlighted) {
                  if (_pressed != highlighted) {
                    setState(() => _pressed = highlighted);
                  }
                },
                child: inner,
              )
            : inner,
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: AppTokens.minTouchTarget,
        minHeight: AppTokens.minTouchTarget,
      ),
      child: card,
    );
  }

  _KpiTonePalette _toneColors(KpiCardTone tone) => switch (tone) {
        KpiCardTone.neutral => const _KpiTonePalette(
            background: AppColors.surface,
            border: AppColors.borderSubtle,
            iconColor: AppColors.primary,
            labelColor: AppColors.textSecondary,
            valueColor: AppColors.textPrimary,
            subtitleColor: AppColors.textSecondary,
          ),
        KpiCardTone.positive => const _KpiTonePalette(
            background: AppColors.successSoft,
            border: AppColors.successBorder,
            iconColor: AppColors.success,
            labelColor: AppColors.primary,
            valueColor: AppColors.textPrimary,
            subtitleColor: AppColors.bodyText,
          ),
        KpiCardTone.warning => const _KpiTonePalette(
            background: AppColors.warningSoft,
            border: AppColors.warningBorder,
            iconColor: AppColors.warning,
            labelColor: AppColors.warning,
            valueColor: AppColors.textPrimary,
            subtitleColor: AppColors.bodyText,
          ),
        KpiCardTone.danger => const _KpiTonePalette(
            background: AppColors.dangerSoft,
            border: AppColors.dangerBorder,
            iconColor: AppColors.danger,
            labelColor: AppColors.danger,
            valueColor: AppColors.danger,
            subtitleColor: AppColors.bodyText,
          ),
      };
}

class _KpiTonePalette {
  const _KpiTonePalette({
    required this.background,
    required this.border,
    required this.iconColor,
    required this.labelColor,
    required this.valueColor,
    required this.subtitleColor,
  });

  final Color background;
  final Color border;
  final Color iconColor;
  final Color labelColor;
  final Color valueColor;
  final Color subtitleColor;
}
