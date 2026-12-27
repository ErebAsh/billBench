// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/hardware/scale_capture_calculator.dart';
import 'package:billbench/features/billing/quick_items_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Compact counter strip inside [BillingScreen] allowing one-tap capture of
/// stabilized weighing-scale weights into integer-paise cart lines (`Phase 109`).
class LiveScaleBar extends ConsumerStatefulWidget {
  const LiveScaleBar({
    this.onCaptured,
    this.onError,
    super.key,
  });

  final ValueChanged<CartLineEntry>? onCaptured;
  final ValueChanged<String>? onError;

  @override
  ConsumerState<LiveScaleBar> createState() => _LiveScaleBarState();
}

class _LiveScaleBarState extends ConsumerState<LiveScaleBar> {
  int? _selectedProductId;

  @override
  Widget build(BuildContext context) {
    final scaleState = ref.watch(scaleManagerProvider);
    if (!scaleState.config.isConfigured &&
        scaleState.connectionState == ScaleConnectionState.disconnected &&
        scaleState.activeDevice == null) {
      return const SizedBox.shrink();
    }

    final products =
        ref.watch(activeProductsProvider).asData?.value ?? const <ProductRow>[];
    final pinnedIds = ref.watch(pinnedQuickItemsProvider);
    final weighableProducts =
        ScaleCaptureCalculator.filterWeighableProducts(products);
    final selectedProduct = _resolveSelectedProduct(
      weighableProducts,
      pinnedIds: pinnedIds,
    );

    final eligibility = ScaleCaptureCalculator.evaluateForProduct(
      product: selectedProduct,
      scaleState: scaleState,
    );

    final reading = scaleState.latestReading;
    final statusStyle = _resolveBannerStyle(scaleState, reading, eligibility);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const Key('live_scale_bar'),
      margin: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        0,
      ),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: statusStyle.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: statusStyle.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.scale_outlined,
                color: statusStyle.accent,
                size: 22,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppTokens.spaceSm,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _weightHeading(scaleState, reading),
                          key: const Key('live_scale_weight_text'),
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        _StatusBadge(
                          key: const Key('live_scale_status_badge'),
                          label: statusStyle.badgeLabel,
                          color: statusStyle.accent,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subtitleText(
                        scaleState: scaleState,
                        product: selectedProduct,
                        eligibility: eligibility,
                      ),
                      key: const Key('live_scale_subtitle_text'),
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!scaleState.isConnected &&
                  scaleState.connectionState != ScaleConnectionState.connecting)
                CounterButton(
                  key: const Key('live_scale_connect_btn'),
                  label: 'Connect',
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => unawaited(
                    ref.read(scaleManagerProvider.notifier).connectSavedScale(),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('live_scale_product_picker_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      AppTokens.minTouchTarget,
                      AppTokens.minTouchTarget,
                    ),
                    alignment: Alignment.centerLeft,
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(
                      color: AppColors.border,
                      width: AppTokens.borderWidth,
                    ),
                  ),
                  onPressed: weighableProducts.isEmpty
                      ? null
                      : () => unawaited(
                            _openProductPicker(context, weighableProducts),
                          ),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: Text(
                    selectedProduct == null
                        ? 'No kg item'
                        : '${selectedProduct.name} (${PaiseFormatter.format(selectedProduct.pricePaise)}/kg)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              CounterButton(
                key: const Key('live_scale_tare_btn'),
                label: 'Tare',
                variant: CounterButtonVariant.secondary,
                onPressed: scaleState.isConnected
                    ? () => unawaited(
                          ref.read(scaleManagerProvider.notifier).tare(),
                        )
                    : null,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              CounterButton(
                key: const Key('live_scale_add_btn'),
                label: '+ Add',
                variant: CounterButtonVariant.primary,
                onPressed: eligibility is ScaleCaptureReady &&
                        selectedProduct != null
                    ? () => _captureToCart(selectedProduct, eligibility.preview)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  ProductRow? _resolveSelectedProduct(
    List<ProductRow> weighableProducts, {
    required List<int> pinnedIds,
  }) {
    if (weighableProducts.isEmpty) return null;
    if (_selectedProductId != null) {
      for (final p in weighableProducts) {
        if (p.id == _selectedProductId) return p;
      }
    }
    for (final pinnedId in pinnedIds) {
      for (final p in weighableProducts) {
        if (p.id == pinnedId) return p;
      }
    }
    return weighableProducts.first;
  }

  String _weightHeading(ScaleState state, ScaleReading? reading) {
    if (!state.isConnected) {
      return state.connectionState == ScaleConnectionState.connecting
          ? 'Connecting...'
          : 'Scale Offline';
    }
    if (reading == null) return '0 g';
    if (reading.stability == ScaleStability.overload) return 'OVERLOAD';
    if (reading.stability == ScaleStability.underload) return 'UNDERLOAD';
    return reading.formattedWeight;
  }

  String _subtitleText({
    required ScaleState scaleState,
    required ProductRow? product,
    required ScaleCaptureEligibility eligibility,
  }) {
    if (eligibility is ScaleCaptureReady && product != null) {
      return '${product.name} • ${eligibility.preview.formattedTotal}';
    }
    if (eligibility is ScaleCaptureBlocked) {
      return eligibility.reason;
    }
    return scaleState.config.deviceName ?? 'Weighing scale';
  }

  _ScaleBannerStyle _resolveBannerStyle(
    ScaleState state,
    ScaleReading? reading,
    ScaleCaptureEligibility eligibility,
  ) {
    if (!state.isConnected) {
      if (state.connectionState == ScaleConnectionState.error) {
        return const _ScaleBannerStyle(
          background: AppColors.dangerSoft,
          border: AppColors.dangerBorder,
          accent: AppColors.danger,
          badgeLabel: 'ERROR',
        );
      }
      return const _ScaleBannerStyle(
        background: AppColors.surfaceMuted,
        border: AppColors.border,
        accent: AppColors.textSecondary,
        badgeLabel: 'OFFLINE',
      );
    }

    if (reading != null && reading.isError) {
      return _ScaleBannerStyle(
        background: AppColors.dangerSoft,
        border: AppColors.dangerBorder,
        accent: AppColors.danger,
        badgeLabel: reading.stability == ScaleStability.overload
            ? 'OVERLOAD'
            : 'UNDERLOAD',
      );
    }

    if (eligibility is ScaleCaptureReady) {
      return const _ScaleBannerStyle(
        background: AppColors.primarySoft,
        border: AppColors.primaryBorder,
        accent: AppColors.primary,
        badgeLabel: 'STABLE',
      );
    }

    if (reading != null && !reading.isLockedStable) {
      return const _ScaleBannerStyle(
        background: AppColors.warningSoft,
        border: AppColors.warningBorder,
        accent: AppColors.warning,
        badgeLabel: 'SETTLING',
      );
    }

    return const _ScaleBannerStyle(
      background: AppColors.surface,
      border: AppColors.border,
      accent: AppColors.textSecondary,
      badgeLabel: 'READY',
    );
  }

  Future<void> _openProductPicker(
    BuildContext context,
    List<ProductRow> products,
  ) async {
    final chosen = await showModalBottomSheet<ProductRow>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select Loose Item (kg)',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: products.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: AppColors.borderSubtle),
                    itemBuilder: (BuildContext itemCtx, int index) {
                      final product = products[index];
                      return ListTile(
                        minTileHeight: AppTokens.minTouchTarget,
                        title: Text(product.name),
                        subtitle: product.localName == null
                            ? null
                            : Text(product.localName!),
                        trailing: Text(
                          '${PaiseFormatter.format(product.pricePaise)}/kg',
                          style: Theme.of(itemCtx).textTheme.titleSmall,
                        ),
                        onTap: () => Navigator.of(ctx).pop(product),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen != null && mounted) {
      setState(() {
        _selectedProductId = chosen.id;
      });
    }
  }

  void _captureToCart(ProductRow product, ScaleCapturePreview preview) {
    try {
      final entry = ref.read(cartProvider.notifier).addManualProduct(
            product,
            qty: preview.grams,
          );
      final cartTotalPaise = ref.read(cartProvider).totalPaise;
      unawaited(
        ref.read(counterTtsServiceProvider).speakConfirmedLines(
              lines: <CounterTtsLineItem>[
                CounterTtsLineItem(
                  name: product.name,
                  qty: preview.grams,
                  unit: preview.unit,
                  totalPaise: preview.lineTotalPaise,
                ),
              ],
              cartTotalPaise: cartTotalPaise,
            ),
      );
      widget.onCaptured?.call(entry);
    } on AppFailure catch (failure) {
      widget.onError?.call(failure.message);
    }
  }
}

class _ScaleBannerStyle {
  const _ScaleBannerStyle({
    required this.background,
    required this.border,
    required this.accent,
    required this.badgeLabel,
  });

  final Color background;
  final Color border;
  final Color accent;
  final String badgeLabel;
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.color,
    super.key,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: color, width: AppTokens.borderWidth),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
