// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/accounting/khata_risk_scorer.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:billbench/features/khata/widgets/reminder_preview_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN-locked Khata aging buckets (`0–7d`, `8–30d`, `31–60d`, `61+d`),
/// offline risk scoring, and one-tap Hindi/English recovery reminders (`Phase 166`).
class KhataAgingScreen extends ConsumerStatefulWidget {
  const KhataAgingScreen({super.key});

  @override
  ConsumerState<KhataAgingScreen> createState() => _KhataAgingScreenState();
}

class _KhataAgingScreenState extends ConsumerState<KhataAgingScreen> {
  KhataAgingBucket? _selectedBucket;
  KhataRiskTier? _selectedTier;
  bool _onlyOwing = true;

  @override
  Widget build(BuildContext context) {
    final portfolioAsync = ref.watch(khataAgingPortfolioProvider);
    final portfolio = portfolioAsync.asData?.value;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: 'Khata Aging & Risk',
      useScreenPadding: false,
      body: portfolioAsync.isLoading && portfolio == null
          ? const Center(child: CircularProgressIndicator())
          : portfolio == null
              ? const Center(child: Text('Unable to load Khata aging data.'))
              : _buildContent(context, portfolio, shop, textTheme),
    );
  }

  Widget _buildContent(
    BuildContext context,
    KhataAgingPortfolio portfolio,
    ShopProfile? shop,
    TextTheme textTheme,
  ) {
    final filtered = portfolio.profiles.where((CustomerRiskProfile p) {
      if (_onlyOwing && p.netBalancePaise <= 0) return false;
      if (_selectedTier != null && p.riskTier != _selectedTier) return false;
      if (_selectedBucket != null &&
          p.buckets.amountFor(_selectedBucket!) <= 0) {
        return false;
      }
      return true;
    }).toList(growable: false);

    return ListView(
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      children: <Widget>[
        _PortfolioTotalsCard(portfolio: portfolio),
        const SizedBox(height: AppTokens.spaceMd),
        Text(
          'Aging Buckets (Tap to Filter)',
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: AppTokens.spaceXs),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppTokens.spaceSm,
          crossAxisSpacing: AppTokens.spaceSm,
          childAspectRatio: 2.1,
          children: <Widget>[
            for (final bucket in KhataAgingBucket.values)
              _BucketTile(
                key: ValueKey<String>('aging_bucket_${bucket.name}'),
                bucket: bucket,
                amountPaise: portfolio.totalForBucket(bucket),
                accountCount: portfolio.countForBucket(bucket),
                selected: _selectedBucket == bucket,
                onTap: () => setState(() {
                  _selectedBucket =
                      _selectedBucket == bucket ? null : bucket;
                }),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceMd),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              FilterChip(
                key: const ValueKey<String>('aging_only_owing_chip'),
                label: const Text('Owing Only'),
                selected: _onlyOwing,
                onSelected: (bool v) => setState(() => _onlyOwing = v),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              for (final tier in KhataRiskTier.values) ...<Widget>[
                ChoiceChip(
                  key: ValueKey<String>('aging_tier_${tier.name}'),
                  label: Text(tier.displayLabel),
                  selected: _selectedTier == tier,
                  onSelected: (_) => setState(() {
                    _selectedTier = _selectedTier == tier ? null : tier;
                  }),
                ),
                const SizedBox(width: AppTokens.spaceXs),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTokens.spaceMd),
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Text(
              'No customer accounts match the selected aging or risk filters.',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          )
        else
          for (var i = 0; i < filtered.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppTokens.spaceSm),
            _CustomerAgingCard(
              profile: filtered[i],
              onOpenLedger: () => unawaited(
                AppRouter.goToCustomerLedger(
                  context,
                  args: CustomerLedgerArgs(
                    customerId: filtered[i].customerId,
                  ),
                ),
              ),
              onSendReminder: filtered[i].netBalancePaise > 0
                  ? () => unawaited(
                        showReminderPreviewSheet(
                          context,
                          customerName: filtered[i].customerName,
                          shopName: shop?.name ?? 'BillBench Shop',
                          duePaise: filtered[i].netBalancePaise,
                          initialLanguage: (shop?.language == 'hi')
                              ? ReminderLanguage.hindi
                              : ReminderLanguage.english,
                          customerPhone: filtered[i].phone,
                          shopUpiId: shop?.upiId,
                          daysPastDue: filtered[i].maxDaysPastDue,
                          riskTierLabel: filtered[i].riskTier.displayLabel,
                        ),
                      )
                  : null,
            ),
          ],
      ],
    );
  }
}

class _PortfolioTotalsCard extends StatelessWidget {
  const _PortfolioTotalsCard({required this.portfolio});

  final KhataAgingPortfolio portfolio;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('aging_portfolio_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Total Receivables',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  PaiseFormatter.format(portfolio.totalReceivablesPaise),
                  key: const ValueKey<String>('aging_total_receivables_text'),
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                'Critical: ${portfolio.criticalCount}',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'High Risk: ${portfolio.highRiskCount}',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BucketTile extends StatelessWidget {
  const _BucketTile({
    required this.bucket,
    required this.amountPaise,
    required this.accountCount,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final KhataAgingBucket bucket;
  final int amountPaise;
  final int accountCount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isLate = bucket == KhataAgingBucket.overdue31to60 ||
        bucket == KhataAgingBucket.overdue61Plus;
    return Material(
      color: selected ? AppColors.primarySoft : AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceSm,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      bucket.label,
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: isLate && amountPaise > 0
                            ? AppColors.danger
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    '$accountCount',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  PaiseFormatter.format(amountPaise),
                  key: ValueKey<String>('aging_bucket_total_${bucket.name}'),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerAgingCard extends StatelessWidget {
  const _CustomerAgingCard({
    required this.profile,
    required this.onOpenLedger,
    required this.onSendReminder,
  });

  final CustomerRiskProfile profile;
  final VoidCallback onOpenLedger;
  final VoidCallback? onSendReminder;

  Color _tierColor(KhataRiskTier tier) => switch (tier) {
        KhataRiskTier.critical => AppColors.danger,
        KhataRiskTier.high => AppColors.warning,
        KhataRiskTier.watch => AppColors.secondary,
        KhataRiskTier.low => AppColors.success,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tierColor = _tierColor(profile.riskTier);

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      child: InkWell(
        key: ValueKey<String>('aging_customer_card_${profile.customerId}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        onTap: onOpenLedger,
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          profile.customerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Score ${profile.repaymentRegularityScore}/100 • '
                          '${profile.maxDaysPastDue}d overdue'
                          '${profile.isOverLimit ? ' • Over Limit' : ''}',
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
                        PaiseFormatter.format(profile.netBalancePaise),
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: profile.hasDue
                              ? AppColors.danger
                              : AppColors.success,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tierColor.withValues(alpha: 0.12),
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusSm),
                        ),
                        child: Text(
                          profile.riskTier.displayLabel,
                          style: textTheme.labelSmall?.copyWith(
                            color: tierColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (profile.hasDue) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceXs,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    for (final bucket in KhataAgingBucket.values)
                      if (profile.buckets.amountFor(bucket) > 0)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${bucket.label}: ${PaiseFormatter.format(profile.buckets.amountFor(bucket))}',
                            style: textTheme.labelSmall,
                          ),
                        ),
                  ],
                ),
              ],
              if (onSendReminder != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                SizedBox(
                  height: AppTokens.minTouchTarget,
                  child: OutlinedButton.icon(
                    key: ValueKey<String>(
                      'aging_reminder_btn_${profile.customerId}',
                    ),
                    onPressed: onSendReminder,
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('Send Recovery Reminder'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
