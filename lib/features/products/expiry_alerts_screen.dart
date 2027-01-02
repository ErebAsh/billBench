// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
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

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: 'Back',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.primary),
        ),
        title: Text(
          l10n.navExpiryAlertsTitle,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm,
          AppTokens.screenMargin,
          0,
        ),
        child: expiryAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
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
                      Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEAF1DF),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.verified_outlined,
                          size: 32,
                          color: AppColors.primary,
                        ),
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
                .where(
                  (ExpiringBatchAlert a) => a.urgency == ExpiryUrgency.expired,
                )
                .length;
            final soonCount = visibleAlerts.length - expiredCount;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Two-metric urgency triage row.
                Row(
                  children: [
                    Expanded(
                      child: _TriageMetricCard(
                        icon: Icons.error_outline_rounded,
                        label: 'Expired',
                        count: expiredCount,
                        caption: 'Expired: $expiredCount',
                        bgColor: AppColors.dangerSoft,
                        borderColor: AppColors.dangerBorder,
                        fgColor: AppColors.danger,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm + 2),
                    Expanded(
                      child: _TriageMetricCard(
                        icon: Icons.schedule_rounded,
                        label: 'Within 14d',
                        count: soonCount,
                        caption: 'Within 14d: $soonCount',
                        bgColor: AppColors.warningSoft,
                        borderColor: AppColors.warningBorder,
                        fgColor: AppColors.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceSm + 2),
                // Compact clearance markdown planner action strip.
                Material(
                  color: const Color(0xFFEAF1DF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.primaryBorder),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey<String>('expiry_open_clearance_btn'),
                    onTap: () => unawaited(AppRouter.goToExpiryClearance(context)),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceMd,
                        vertical: AppTokens.spaceMd,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.local_offer_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          SizedBox(width: AppTokens.spaceSm + 2),
                          Expanded(
                            child: Text(
                              'Plan Clearance Markdowns & Labels',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.primary,
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: AppTokens.spaceXl),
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
      ),
    );
  }
}

class _TriageMetricCard extends StatelessWidget {
  const _TriageMetricCard({
    required this.icon,
    required this.label,
    required this.count,
    required this.caption,
    required this.bgColor,
    required this.borderColor,
    required this.fgColor,
  });

  final IconData icon;
  final String label;
  final int count;
  final String caption;
  final Color bgColor;
  final Color borderColor;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, color: fgColor, size: 24),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: fgColor,
                    height: 1.05,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ],
            ),
          ),
        ],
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
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: textColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            detail.productName,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15.5,
                                  color: AppColors.primary,
                                ),
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceXs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: bgColor,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusPill),
                            border: Border.all(color: borderColor),
                          ),
                          child: Text(
                            badgeText,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: textColor,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      metaParts.join(' • '),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm + 2),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        key: ValueKey<String>(
                          'expiry_write_off_btn_${detail.entry.id}',
                        ),
                        onPressed: isBusy ? null : onWriteOff,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppTokens.minTouchTarget),
                          foregroundColor: AppColors.danger,
                          backgroundColor: AppColors.dangerSoft,
                          side: const BorderSide(color: AppColors.dangerBorder),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        icon: isBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.danger,
                                ),
                              )
                            : const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: Text(l10n.expiryWriteOffBtn),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
