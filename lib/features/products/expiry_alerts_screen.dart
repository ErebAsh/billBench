// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared compact warning/danger banner surfaced on Home and Products whenever
/// expired or near-expiry batches exist within the 14-day window (`Phase 72`).
class ExpiryAlertBanner extends StatelessWidget {
  const ExpiryAlertBanner({
    required this.summary,
    required this.onReview,
    this.actionKey,
    super.key,
  });

  final ExpirySummary summary;
  final VoidCallback onReview;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final hasExpired = summary.expiredCount > 0;
    final bgColor = hasExpired ? AppColors.dangerSoft : AppColors.warningSoft;
    final borderColor =
        hasExpired ? AppColors.dangerBorder : AppColors.warningBorder;
    final fgColor = hasExpired ? AppColors.danger : AppColors.warning;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(
            Icons.event_busy_outlined,
            color: fgColor,
            size: 20,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              context.l10n.expiryBannerCount(summary.totalCount),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: fgColor,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          TextButton(
            key: actionKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
              foregroundColor: fgColor,
            ),
            onPressed: onReview,
            child: Text(context.l10n.expiryReviewAction),
          ),
        ],
      ),
    );
  }
}

/// FEFO-ordered expiry monitor displaying expired and near-expiry purchase
/// batches with one-tap stock write-off (`Phase 72`).
class ExpiryAlertsScreen extends ConsumerStatefulWidget {
  const ExpiryAlertsScreen({super.key});

  @override
  ConsumerState<ExpiryAlertsScreen> createState() => _ExpiryAlertsScreenState();
}

class _ExpiryAlertsScreenState extends ConsumerState<ExpiryAlertsScreen> {
  final Set<int> _writingOffIds = <int>{};
  final Set<int> _writtenOffEntryIds = <int>{};

  Future<void> _writeOffBatch(ExpiringBatchAlert alert) async {
    final entry = alert.detail.entry;
    setState(() => _writingOffIds.add(entry.id));

    try {
      final product =
          await ref.read(productRepositoryProvider).getById(entry.productId);
      if (!mounted) return;
      if (product == null) {
        setState(() {
          _writingOffIds.remove(entry.id);
          _writtenOffEntryIds.add(entry.id);
        });
        return;
      }

      final writeOffQty =
          product.stockQty < entry.qty ? product.stockQty : entry.qty;
      if (writeOffQty > 0) {
        await ref.read(stockRepositoryProvider).adjustStock(
              productId: entry.productId,
              qtyDelta: -writeOffQty,
              reason: StockAdjustmentReason.adjustment,
            );
      }

      if (!mounted) return;
      final unit = ProductUnit.fromDbValue(alert.detail.productUnit);
      final qtyStr = QuantityFormatter.format(writeOffQty, unit);
      setState(() {
        _writingOffIds.remove(entry.id);
        _writtenOffEntryIds.add(entry.id);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.expiryWriteOffSuccess(qtyStr, alert.detail.productName),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() => _writingOffIds.remove(entry.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failure.message),
          backgroundColor: AppColors.danger,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _writingOffIds.remove(entry.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not write off expired batch.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final expiryAsync = ref.watch(expiryAlertsProvider);

    return AppShell(
      title: l10n.navExpiryAlertsTitle,
      body: expiryAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Text(
            'Could not load expiry alerts.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
        data: (ExpirySummary summary) {
          final visibleAlerts = summary.alerts
              .where(
                (ExpiringBatchAlert a) =>
                    !_writtenOffEntryIds.contains(a.detail.entry.id),
              )
              .toList(growable: false);

          if (visibleAlerts.isEmpty) {
            return Center(
              key: const ValueKey<String>('expiry_alerts_empty_view'),
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.verified_outlined,
                      size: 48,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      l10n.expiryNoAlerts,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            );
          }

          final expiredCount = visibleAlerts
              .where((ExpiringBatchAlert a) => a.urgency == ExpiryUrgency.expired)
              .length;
          final soonCount = visibleAlerts.length - expiredCount;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SummaryPill(
                      label: 'Expired: $expiredCount',
                      backgroundColor: AppColors.dangerSoft,
                      borderColor: AppColors.dangerBorder,
                      textColor: AppColors.danger,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: _SummaryPill(
                      label: 'Within 14d: $soonCount',
                      backgroundColor: AppColors.warningSoft,
                      borderColor: AppColors.warningBorder,
                      textColor: AppColors.warning,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('expiry_open_clearance_btn'),
                label: 'Plan Clearance Markdowns & Labels',
                icon: Icons.local_offer_outlined,
                variant: CounterButtonVariant.secondary,
                onPressed: () => unawaited(AppRouter.goToExpiryClearance(context)),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Expanded(
                child: ListView.separated(
                  itemCount: visibleAlerts.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppTokens.cardGap),
                  itemBuilder: (BuildContext context, int index) {
                    final alert = visibleAlerts[index];
                    return _ExpiryAlertCard(
                      alert: alert,
                      isBusy: _writingOffIds.contains(alert.detail.entry.id),
                      onWriteOff: () => unawaited(_writeOffBatch(alert)),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
  });

  final String label;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
      ),
    );
  }
}

class _ExpiryAlertCard extends StatelessWidget {
  const _ExpiryAlertCard({
    required this.alert,
    required this.isBusy,
    required this.onWriteOff,
  });

  final ExpiringBatchAlert alert;
  final bool isBusy;
  final VoidCallback onWriteOff;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final detail = alert.detail;
    final unit = ProductUnit.fromDbValue(detail.productUnit);
    final qtyFormatted = QuantityFormatter.format(detail.entry.qty, unit);
    final dateFormatted = AppDates.formatDisplayDate(alert.expiryDate);

    final (Color bgColor, Color borderColor, Color textColor, String badgeText) =
        switch (alert.urgency) {
      ExpiryUrgency.expired => (
          AppColors.dangerSoft,
          AppColors.dangerBorder,
          AppColors.danger,
          l10n.expiryStatusExpired(-alert.daysRemaining),
        ),
      ExpiryUrgency.expiresToday => (
          AppColors.dangerSoft,
          AppColors.dangerBorder,
          AppColors.danger,
          l10n.expiryStatusToday,
        ),
      ExpiryUrgency.expiringSoon => (
          AppColors.warningSoft,
          AppColors.warningBorder,
          AppColors.warning,
          l10n.expiryStatusSoon(alert.daysRemaining),
        ),
    };

    final metaParts = <String>[
      'Batch: $qtyFormatted',
      'Exp: $dateFormatted',
      if (detail.supplierName != null) detail.supplierName!,
      PaiseFormatter.format(detail.lineCostPaise),
    ];

    return Container(
      key: ValueKey<String>('expiry_alert_card_${detail.entry.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  detail.productName,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceSm,
                  vertical: AppTokens.spaceXs,
                ),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  badgeText,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            metaParts.join(' • '),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Align(
            alignment: Alignment.centerRight,
            child: CounterButton(
              key: ValueKey<String>('expiry_write_off_btn_${detail.entry.id}'),
              label: l10n.expiryWriteOffBtn,
              icon: Icons.delete_sweep_outlined,
              variant: CounterButtonVariant.danger,
              isLoading: isBusy,
              onPressed: isBusy ? null : onWriteOff,
            ),
          ),
        ],
      ),
    );
  }
}
