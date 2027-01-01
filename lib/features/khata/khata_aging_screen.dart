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
              ? const Center(
                  child: Text(
                    'Unable to load Khata aging data.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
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
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.spaceXl,
      ),
      children: <Widget>[
        _PortfolioTotalsCard(portfolio: portfolio),
        const SizedBox(height: AppTokens.spaceLg),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Aging Buckets',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ),
            if (_selectedBucket != null)
              TextButton(
                onPressed: () => setState(() => _selectedBucket = null),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.secondary,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Clear bucket',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              )
            else
              Text(
                'Tap to filter',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppTokens.spaceSm,
          crossAxisSpacing: AppTokens.spaceSm,
          childAspectRatio: 2.05,
          children: <Widget>[
            for (final bucket in KhataAgingBucket.values)
              _BucketTile(
                key: ValueKey<String>('aging_bucket_${bucket.name}'),
                bucket: bucket,
                amountPaise: portfolio.totalForBucket(bucket),
                accountCount: portfolio.countForBucket(bucket),
                totalReceivablesPaise: portfolio.totalReceivablesPaise,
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
              _AgingFilterPill(
                key: const ValueKey<String>('aging_only_owing_chip'),
                label: 'Owing Only',
                selected: _onlyOwing,
                onTap: () => setState(() => _onlyOwing = !_onlyOwing),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              for (final tier in KhataRiskTier.values) ...<Widget>[
                _AgingFilterPill(
                  key: ValueKey<String>('aging_tier_${tier.name}'),
                  label: tier.displayLabel,
                  dotColor: _riskTierColor(tier),
                  selected: _selectedTier == tier,
                  onTap: () => setState(() {
                    _selectedTier = _selectedTier == tier ? null : tier;
                  }),
                ),
                const SizedBox(width: AppTokens.spaceSm),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppTokens.spaceLg),
        Row(
          children: <Widget>[
            Text(
              'Accounts',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              ),
              child: Text(
                '${filtered.length}',
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceLg,
              vertical: AppTokens.spaceXl,
            ),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Column(
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.cream.withValues(alpha: 0.65),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.verified_outlined,
                    color: AppColors.secondary,
                    size: 26,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  'No customer accounts match the selected aging or risk filters.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < filtered.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppTokens.spaceSm + 2),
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

Color _bucketAccentColor(KhataAgingBucket bucket) => switch (bucket) {
      KhataAgingBucket.current0to7 => AppColors.accent,
      KhataAgingBucket.overdue8to30 => const Color(0xFFD97706),
      KhataAgingBucket.overdue31to60 => const Color(0xFFEA580C),
      KhataAgingBucket.overdue61Plus => AppColors.danger,
    };

Color _riskTierColor(KhataRiskTier tier) => switch (tier) {
      KhataRiskTier.critical => AppColors.danger,
      KhataRiskTier.high => const Color(0xFFB45309),
      KhataRiskTier.watch => AppColors.secondary,
      KhataRiskTier.low => AppColors.success,
    };

class _PortfolioTotalsCard extends StatelessWidget {
  const _PortfolioTotalsCard({required this.portfolio});

  final KhataAgingPortfolio portfolio;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final total = portfolio.totalReceivablesPaise;
    final nonZeroBuckets = KhataAgingBucket.values
        .where((b) => portfolio.totalForBucket(b) > 0)
        .toList(growable: false);

    return Container(
      key: const ValueKey<String>('aging_portfolio_card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -28,
            top: -32,
            child: Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accent.withValues(alpha: 0.14),
              ),
            ),
          ),
          Positioned(
            left: -24,
            bottom: -44,
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.secondary.withValues(alpha: 0.25),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Total Receivables',
                            style: textTheme.labelMedium?.copyWith(
                              color: AppColors.cream.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            PaiseFormatter.format(total),
                            key: const ValueKey<String>(
                              'aging_total_receivables_text',
                            ),
                            style: textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: AppColors.surface,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        _HeroRiskPill(
                          label: 'Critical: ${portfolio.criticalCount}',
                          dotColor: const Color(0xFFFCA5A5),
                        ),
                        const SizedBox(height: 6),
                        _HeroRiskPill(
                          label: 'High Risk: ${portfolio.highRiskCount}',
                          dotColor: const Color(0xFFFCD34D),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceMd),
                // Proportional stacked aging distribution bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  child: SizedBox(
                    height: 8,
                    child: total <= 0 || nonZeroBuckets.isEmpty
                        ? ColoredBox(
                            color: Colors.white.withValues(alpha: 0.16),
                          )
                        : Row(
                            children: <Widget>[
                              for (final bucket in nonZeroBuckets)
                                Expanded(
                                  flex: portfolio.totalForBucket(bucket),
                                  child: Container(
                                    color: _bucketAccentColor(bucket),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final bucket in KhataAgingBucket.values)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: _bucketAccentColor(bucket),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            bucket.label,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.cream.withValues(alpha: 0.85),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroRiskPill extends StatelessWidget {
  const _HeroRiskPill({
    required this.label,
    required this.dotColor,
  });

  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgingFilterPill extends StatelessWidget {
  const _AgingFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dotColor,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected) ...<Widget>[
                const Icon(Icons.check, size: 14, color: Colors.white),
                const SizedBox(width: 5),
              ] else if (dotColor != null) ...<Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BucketTile extends StatelessWidget {
  const _BucketTile({
    required this.bucket,
    required this.amountPaise,
    required this.accountCount,
    required this.totalReceivablesPaise,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final KhataAgingBucket bucket;
  final int amountPaise;
  final int accountCount;
  final int totalReceivablesPaise;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final accent = _bucketAccentColor(bucket);
    final share = totalReceivablesPaise > 0
        ? (amountPaise / totalReceivablesPaise).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: selected
          ? accent.withValues(alpha: 0.10)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : AppColors.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: amountPaise > 0 ? accent : AppColors.border,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      bucket.label,
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    child: Text(
                      '$accountCount',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  PaiseFormatter.format(amountPaise),
                  key: ValueKey<String>('aging_bucket_total_${bucket.name}'),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                child: SizedBox(
                  height: 3.5,
                  child: LinearProgressIndicator(
                    value: share,
                    backgroundColor: AppColors.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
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

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tierColor = _riskTierColor(profile.riskTier);
    final initial = profile.customerName.trim().isNotEmpty
        ? profile.customerName.trim()[0].toUpperCase()
        : '?';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('aging_customer_card_${profile.customerId}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        onTap: onOpenLedger,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  width: 4.5,
                  color: profile.hasDue ? tierColor : AppColors.success,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: tierColor.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                initial,
                                style: textTheme.titleMedium?.copyWith(
                                  color: tierColor,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppTokens.spaceSm + 2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    profile.customerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 2,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        'Score ${profile.repaymentRegularityScore}/100 • '
                                        '${profile.maxDaysPastDue}d overdue',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: AppColors.textSecondary,
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      if (profile.isOverLimit)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.dangerSoft,
                                            borderRadius: BorderRadius.circular(
                                              AppTokens.radiusSm,
                                            ),
                                          ),
                                          child: Text(
                                            'Over Limit',
                                            style:
                                                textTheme.labelSmall?.copyWith(
                                              color: AppColors.danger,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppTokens.spaceSm),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: <Widget>[
                                Text(
                                  PaiseFormatter.format(
                                    profile.netBalancePaise,
                                  ),
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: profile.hasDue
                                        ? AppColors.danger
                                        : AppColors.success,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tierColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusPill,
                                    ),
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
                          const SizedBox(height: AppTokens.spaceSm + 2),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: <Widget>[
                              for (final bucket in KhataAgingBucket.values)
                                if (profile.buckets.amountFor(bucket) > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceMuted,
                                      borderRadius: BorderRadius.circular(
                                        AppTokens.radiusSm,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: _bucketAccentColor(bucket),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${bucket.label}: ${PaiseFormatter.format(profile.buckets.amountFor(bucket))}',
                                          style: textTheme.labelSmall?.copyWith(
                                            color: AppColors.bodyText,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                            ],
                          ),
                        ],
                        if (onSendReminder != null) ...<Widget>[
                          const SizedBox(height: AppTokens.spaceSm + 2),
                          Row(
                            children: <Widget>[
                              TextButton.icon(
                                onPressed: onOpenLedger,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.secondary,
                                  minimumSize: const Size(
                                    0,
                                    AppTokens.minTouchTarget,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Ledger',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: AppTokens.spaceSm),
                              Expanded(
                                child: SizedBox(
                                  height: AppTokens.minTouchTarget,
                                  child: FilledButton.tonalIcon(
                                    key: ValueKey<String>(
                                      'aging_reminder_btn_${profile.customerId}',
                                    ),
                                    onPressed: onSendReminder,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.cream,
                                      foregroundColor: AppColors.primary,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.notifications_active_outlined,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Send Recovery Reminder',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
