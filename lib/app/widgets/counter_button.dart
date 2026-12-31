// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Visual variant for [CounterButton] matching retail counter semantics.
enum CounterButtonVariant {
  primary,
  secondary,
  tonal,
  warning,
  danger,
}

/// High-contrast counter button guaranteeing at least a 48x48 dp touch target.
class CounterButton extends StatelessWidget {
  const CounterButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = CounterButtonVariant.primary,
    this.minHeight = AppTokens.minTouchTarget,
    this.expand = false,
    this.isLoading = false,
    super.key,
  });

  /// Convenience constructor for primary 56 dp bottom checkout/save CTAs.
  const CounterButton.primaryCta({
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
    CounterButtonVariant variant = CounterButtonVariant.primary,
    bool isLoading = false,
    Key? key,
  }) : this(
         label: label,
         onPressed: onPressed,
         icon: icon,
         variant: variant,
         minHeight: AppTokens.primaryCtaHeight,
         expand: true,
         isLoading: isLoading,
         key: key,
       );

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final CounterButtonVariant variant;
  final double minHeight;
  final bool expand;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final effectiveHeight = minHeight < AppTokens.minTouchTarget
        ? AppTokens.minTouchTarget
        : minHeight;
    final rawCallback = isLoading ? null : onPressed;
    final effectiveCallback = rawCallback == null
        ? null
        : () {
            HapticFeedback.selectionClick();
            rawCallback();
          };

    final content = isLoading
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              valueColor: AlwaysStoppedAnimation<Color>(_foregroundColor),
            ),
          )
        : Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: AppTokens.spaceSm),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    final button = switch (variant) {
      CounterButtonVariant.secondary => OutlinedButton(
          onPressed: effectiveCallback,
          style: OutlinedButton.styleFrom(
            minimumSize: Size(AppTokens.minTouchTarget, effectiveHeight),
            foregroundColor: AppColors.textPrimary,
            backgroundColor: AppColors.surface,
            side: const BorderSide(
              color: AppColors.border,
              width: AppTokens.borderWidth,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            ),
          ),
          child: content,
        ),
      CounterButtonVariant.tonal => FilledButton.tonal(
          onPressed: effectiveCallback,
          style: FilledButton.styleFrom(
            minimumSize: Size(AppTokens.minTouchTarget, effectiveHeight),
            backgroundColor: AppColors.surfaceMuted,
            foregroundColor: AppColors.textPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            ),
          ),
          child: content,
        ),
      CounterButtonVariant.primary ||
      CounterButtonVariant.warning ||
      CounterButtonVariant.danger =>
        FilledButton(
          onPressed: effectiveCallback,
          style: FilledButton.styleFrom(
            minimumSize: Size(AppTokens.minTouchTarget, effectiveHeight),
            backgroundColor: _backgroundColor,
            foregroundColor: _foregroundColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            ),
          ).copyWith(
            overlayColor: WidgetStateProperty.resolveWith<Color?>(
              (Set<WidgetState> states) {
                if (states.contains(WidgetState.pressed)) {
                  return AppColors.textOnAccent.withValues(alpha: 0.20);
                }
                return null;
              },
            ),
            elevation: WidgetStateProperty.resolveWith<double>(
              (Set<WidgetState> states) =>
                  states.contains(WidgetState.pressed) ? 0 : 1,
            ),
          ),
          child: content,
        ),
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: expand ? double.infinity : AppTokens.minTouchTarget,
        minHeight: effectiveHeight,
      ),
      child: button,
    );
  }

  Color get _backgroundColor => switch (variant) {
        CounterButtonVariant.primary => AppColors.primary,
        CounterButtonVariant.warning => AppColors.warning,
        CounterButtonVariant.danger => AppColors.danger,
        CounterButtonVariant.secondary => AppColors.surface,
        CounterButtonVariant.tonal => AppColors.surfaceMuted,
      };

  Color get _foregroundColor => switch (variant) {
        CounterButtonVariant.primary ||
        CounterButtonVariant.warning ||
        CounterButtonVariant.danger =>
          AppColors.textOnAccent,
        CounterButtonVariant.secondary ||
        CounterButtonVariant.tonal =>
          AppColors.textPrimary,
      };
}
