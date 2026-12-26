// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter/material.dart';

/// Opens [VoiceChoicePicker] so the shopkeeper picks the exact product when
/// multiple items match a spoken term (`V3`, e.g., `"chawal"`).
Future<VoiceProductMatch?> showVoiceChoicePicker(
  BuildContext context,
  VoiceChoiceSegment choice,
) {
  return showModalBottomSheet<VoiceProductMatch>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (BuildContext _) => VoiceChoicePicker(choice: choice),
  );
}

/// Ranked product selection sheet for multi-match voice segments (`V3`).
class VoiceChoicePicker extends StatelessWidget {
  const VoiceChoicePicker({
    required this.choice,
    super.key,
  });

  final VoiceChoiceSegment choice;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      key: const ValueKey<String>('voice_choice_picker'),
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choose "${choice.spokenProductTerm}"',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceXs),
                        Text(
                          'Multiple catalog items matched "${choice.spokenProductTerm}". Select the right one:',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('voice_choice_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: choice.matches.length,
                  separatorBuilder: (BuildContext _, int _) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (BuildContext context, int index) {
                    final match = choice.matches[index];
                    final product = match.candidate.product;
                    final totalPaise = match.isBudgetLocked
                        ? (match.lockedBudgetPaise ?? 0)
                        : lineTotalPaise(
                            product.pricePaise,
                            match.qty,
                            match.unit,
                          );

                    return InkWell(
                      key: ValueKey<String>(
                        'voice_choice_option_${product.id}',
                      ),
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      onTap: () => Navigator.of(context).pop(match),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppTokens.minTouchTarget,
                        ),
                        padding: const EdgeInsets.all(AppTokens.spaceMd),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                          border: Border.all(
                            color: AppColors.borderSubtle,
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
                                    product.name,
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: AppTokens.spaceXs),
                                  Text(
                                    '${QuantityFormatter.format(match.qty, match.unit)} • '
                                    '${PaiseFormatter.format(product.pricePaise)}${match.unit.rateSuffix}'
                                    '${(product.localName?.trim().isNotEmpty ?? false) ? ' • ${product.localName!.trim()}' : ''}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppTokens.spaceSm),
                            Text(
                              PaiseFormatter.format(totalPaise),
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
