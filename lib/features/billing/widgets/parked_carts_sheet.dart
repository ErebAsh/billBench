// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens the held-bills modal sheet (`U5`) allowing instant resume/discard.
Future<void> showParkedCartsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (BuildContext _) => const ParkedCartsSheet(),
  );
}

/// Modal bottom sheet displaying locally persisted held bills (`U5`, `T17`).
class ParkedCartsSheet extends ConsumerWidget {
  const ParkedCartsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parkedState = ref.watch(parkedCartsProvider);
    final hasActiveCart = !ref.watch(cartProvider).isEmpty;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      key: const ValueKey<String>('parked_carts_sheet'),
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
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
                    child: Text(
                      'Held Bills (${parkedState.heldCount})',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('parked_carts_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              if (hasActiveCart && parkedState.carts.isNotEmpty) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  'Resuming a held bill automatically holds your current active cart.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              if (parkedState.errorMessage != null) ...[
                const SizedBox(height: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Text(
                    parkedState.errorMessage!,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.cardGap),
              if (parkedState.isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppTokens.spaceXl),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (parkedState.carts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppTokens.spaceXl,
                  ),
                  child: Center(
                    child: Text(
                      'No held bills right now.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: parkedState.carts.length,
                    separatorBuilder: (BuildContext _, int _) =>
                        const SizedBox(height: AppTokens.spaceSm),
                    itemBuilder: (BuildContext context, int index) {
                      final cart = parkedState.carts[index];
                      return _ParkedCartTile(
                        cart: cart,
                        isBusy: parkedState.isBusy,
                        onResume: () => _handleResume(context, ref, cart.id),
                        onDiscard: () => _handleDiscard(ref, cart.id),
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

  Future<void> _handleResume(
    BuildContext context,
    WidgetRef ref,
    String cartId,
  ) async {
    try {
      await ref.read(parkedCartsProvider.notifier).resumeParkedCart(cartId);
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    } on AppFailure {
      // Error message is surfaced via ParkedCartsState.errorMessage.
    }
  }

  Future<void> _handleDiscard(WidgetRef ref, String cartId) async {
    try {
      await ref.read(parkedCartsProvider.notifier).discardParkedCart(cartId);
    } on AppFailure {
      // Error message is surfaced via ParkedCartsState.errorMessage.
    }
  }
}

class _ParkedCartTile extends StatelessWidget {
  const _ParkedCartTile({
    required this.cart,
    required this.isBusy,
    required this.onResume,
    required this.onDiscard,
  });

  final ParkedCart cart;
  final bool isBusy;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final totals = computeBillTotals(
      <CartLine>[for (final item in cart.items) item.toCartLine()],
      cart.discountPaise,
    );
    final labelCount = cart.activeLabelIds.length;
    final parsedDate = DateTime.tryParse(cart.createdAt)?.toLocal();
    final timeLabel = parsedDate == null
        ? cart.createdAt
        : '${AppDates.formatDisplayDate(parsedDate)} '
            '${parsedDate.hour.toString().padLeft(2, '0')}:'
            '${parsedDate.minute.toString().padLeft(2, '0')}';

    final customerTitle = (cart.customerNameSnapshot?.trim().isNotEmpty ?? false)
        ? cart.customerNameSnapshot!.trim()
        : 'Walk-in Customer';

    return Container(
      key: ValueKey<String>('parked_cart_card_${cart.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  customerTitle,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                PaiseFormatter.format(totals.totalPaise),
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            '${cart.items.length} item${cart.items.length == 1 ? '' : 's'}'
            '${labelCount > 0 ? ' • $labelCount SL pack${labelCount == 1 ? '' : 's'}' : ''}'
            ' • $timeLabel',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: CounterButton(
                  key: ValueKey<String>('parked_cart_discard_${cart.id}'),
                  label: 'Discard',
                  variant: CounterButtonVariant.secondary,
                  onPressed: isBusy ? null : onDiscard,
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                flex: 2,
                child: CounterButton(
                  key: ValueKey<String>('parked_cart_resume_${cart.id}'),
                  label: 'Resume Bill',
                  icon: Icons.play_arrow_outlined,
                  variant: CounterButtonVariant.primary,
                  onPressed: isBusy ? null : onResume,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
