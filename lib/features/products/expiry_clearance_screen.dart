// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/inventory/expiry_markdown_planner.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pre-expiry clearance markdown planner & one-tap shelf-label printing UI (`Phase 160`).
class ExpiryClearanceScreen extends ConsumerStatefulWidget {
  const ExpiryClearanceScreen({super.key});

  @override
  ConsumerState<ExpiryClearanceScreen> createState() =>
      _ExpiryClearanceScreenState();
}

class _ExpiryClearanceScreenState extends ConsumerState<ExpiryClearanceScreen> {
  int _windowDays = 30;
  int _minMarginBps = 0;
  bool _allowBelowCost = false;
  final Map<int, int> _overridePctByBatchId = <int, int>{};
  final Set<int> _printingBatchIds = <int>{};
  bool _isPrintingAll = false;

  ExpiryMarkdownPolicy get _activePolicy => ExpiryMarkdownPolicy(
        windowDays: _windowDays,
        minMarginBps: _minMarginBps,
        allowBelowCostClearance: _allowBelowCost,
      );

  Future<void> _printSingleLabel(ClearanceMarkdownProposal proposal) async {
    if (proposal.isExpiredBlocked) return;
    final batchId = proposal.candidate.batchId;
    setState(() => _printingBatchIds.add(batchId));
    try {
      final shopName =
          ref.read(shopProfileProvider).asData?.value?.name ?? 'BillBench';
      final now = ref.read(appClockProvider).now();
      final item = ExpiryMarkdownPlanner.buildClearanceShelfLabel(
        proposal: proposal,
        shopName: shopName,
        packedAt: now,
      );
      final result = await ref
          .read(labelPrinterServiceProvider)
          .printLabels(<A4LabelPdfItem>[item]);
      if (!mounted) return;
      _showPrintResultSnack(
        result: result,
        labelCount: 1,
        productName: proposal.candidate.productName,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to print label: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _printingBatchIds.remove(batchId));
      }
    }
  }

  Future<void> _printAllClearanceLabels(
    List<ClearanceMarkdownProposal> proposals,
  ) async {
    final actionable = proposals
        .where((ClearanceMarkdownProposal p) => !p.isExpiredBlocked)
        .toList(growable: false);
    if (actionable.isEmpty) return;

    setState(() => _isPrintingAll = true);
    try {
      final shopName =
          ref.read(shopProfileProvider).asData?.value?.name ?? 'BillBench';
      final now = ref.read(appClockProvider).now();
      final labels = <A4LabelPdfItem>[
        for (final p in actionable)
          ExpiryMarkdownPlanner.buildClearanceShelfLabel(
            proposal: p,
            shopName: shopName,
            packedAt: now,
          ),
      ];
      final result =
          await ref.read(labelPrinterServiceProvider).printLabels(labels);
      if (!mounted) return;
      _showPrintResultSnack(result: result, labelCount: labels.length);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to print clearance labels: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _isPrintingAll = false);
      }
    }
  }

  void _showPrintResultSnack({
    required PrintExecutionResult result,
    required int labelCount,
    String? productName,
  }) {
    final target = productName ?? '$labelCount clearance label(s)';
    final message = result.usedPdfFallback
        ? 'Prepared A4 PDF fallback for $target.'
        : 'Sent $target to thermal label printer.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const ValueKey<String>('clearance_print_snackbar'),
        content: Text(message),
      ),
    );
  }

  void _stepDiscountPct(ClearanceMarkdownProposal proposal, int deltaPct) {
    final batchId = proposal.candidate.batchId;
    final current = _overridePctByBatchId[batchId] ??
        proposal.quote.requestedDiscountPct;
    final next = (current + deltaPct).clamp(0, 95);
    setState(() {
      _overridePctByBatchId[batchId] = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = ref.watch(appClockProvider).now();
    final batchesAsync = ref.watch(expiringBatchesProvider(_windowDays));

    return AppShell(
      title: 'Expiry Clearance',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildWindowAndFloorControls(theme),
          const SizedBox(height: AppTokens.spaceMd),
          Expanded(
            child: batchesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(
                child: Text(
                  'Could not load pre-expiry batches.',
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              data: (List<ExpiringBatchDetail> details) {
                final candidates = details
                    .map(BatchClearanceCandidate.fromExpiringDetail)
                    .toList(growable: false);
                final summary = ExpiryMarkdownPlanner.buildQueue(
                  candidates: candidates,
                  asOf: now,
                  policy: _activePolicy,
                  overridePctByBatchId: _overridePctByBatchId,
                );

                if (summary.proposals.isEmpty) {
                  return Center(
                    key: const ValueKey<String>('clearance_empty_view'),
                    child: Padding(
                      padding: const EdgeInsets.all(AppTokens.spaceXl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.verified_outlined,
                            size: 48,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                          Text(
                            'No batches expiring within $_windowDays days.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildSummaryBanner(theme, summary),
                    const SizedBox(height: AppTokens.spaceMd),
                    Expanded(
                      child: ListView.separated(
                        itemCount: summary.proposals.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppTokens.cardGap),
                        itemBuilder: (BuildContext context, int index) {
                          final proposal = summary.proposals[index];
                          final batchId = proposal.candidate.batchId;
                          return _ClearanceBatchCard(
                            proposal: proposal,
                            isPrinting: _printingBatchIds.contains(batchId),
                            onDecreasePct: () => _stepDiscountPct(proposal, -5),
                            onIncreasePct: () => _stepDiscountPct(proposal, 5),
                            onPrintLabel: () =>
                                unawaited(_printSingleLabel(proposal)),
                            onWriteOff: () => unawaited(
                              AppRouter.goToWriteoff(
                                context,
                                args: WriteoffArgs(
                                  initialProductId:
                                      proposal.candidate.productId,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWindowAndFloorControls(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Expiry Window',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs + 2),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final days in ExpiryMarkdownPolicy.windowPresets)
                ChoiceChip(
                  key: ValueKey<String>('clearance_window_$days'),
                  label: Text('$days Days'),
                  selected: _windowDays == days,
                  selectedColor: AppColors.primary,
                  checkmarkColor: Colors.white,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _windowDays == days
                        ? Colors.white
                        : AppColors.textPrimary,
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (bool selected) {
                    if (selected) {
                      setState(() => _windowDays = days);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          Text(
            'Margin Floor Protection',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs + 2),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final preset in const <(int bps, String label)>[
                (0, 'Cost Floor (0%)'),
                (500, '+5% Margin'),
                (1000, '+10% Margin'),
              ])
                ChoiceChip(
                  key: ValueKey<String>('clearance_floor_${preset.$1}'),
                  label: Text(preset.$2),
                  selected: !_allowBelowCost && _minMarginBps == preset.$1,
                  selectedColor: AppColors.primary,
                  checkmarkColor: Colors.white,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: (!_allowBelowCost && _minMarginBps == preset.$1)
                        ? Colors.white
                        : AppColors.textPrimary,
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (bool selected) {
                    if (selected) {
                      setState(() {
                        _allowBelowCost = false;
                        _minMarginBps = preset.$1;
                      });
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs + 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Allow below-cost clearance',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                Switch.adaptive(
                  key: const ValueKey<String>('clearance_below_cost_switch'),
                  value: _allowBelowCost,
                  onChanged: (bool value) {
                    setState(() => _allowBelowCost = value);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryBanner(
    ThemeData theme,
    ExpiryClearanceSummary summary,
  ) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _MetricChip(
                key: const ValueKey<String>('clearance_summary_flagged'),
                label: 'Flagged: ${summary.totalFlaggedCount}',
              ),
              _MetricChip(
                key: const ValueKey<String>('clearance_summary_recovery'),
                label:
                    'Recovery: ${PaiseFormatter.format(summary.totalProjectedRecoveryPaise)}',
              ),
              if (summary.floorClampedCount > 0)
                _MetricChip(
                  key: const ValueKey<String>('clearance_summary_clamped'),
                  label: 'Floor Clamped: ${summary.floorClampedCount}',
                ),
            ],
          ),
          if (summary.actionableClearanceCount > 0) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm + 2),
            CounterButton(
              key: const ValueKey<String>('clearance_print_all_btn'),
              label:
                  'Print All Clearance Labels (${summary.actionableClearanceCount})',
              icon: Icons.print_outlined,
              variant: CounterButtonVariant.secondary,
              isLoading: _isPrintingAll,
              onPressed: () =>
                  unawaited(_printAllClearanceLabels(summary.proposals)),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.label,
    super.key,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.cream,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}

class _ClearanceBatchCard extends StatelessWidget {
  const _ClearanceBatchCard({
    required this.proposal,
    required this.isPrinting,
    required this.onDecreasePct,
    required this.onIncreasePct,
    required this.onPrintLabel,
    required this.onWriteOff,
  });

  final ClearanceMarkdownProposal proposal;
  final bool isPrinting;
  final VoidCallback onDecreasePct;
  final VoidCallback onIncreasePct;
  final VoidCallback onPrintLabel;
  final VoidCallback onWriteOff;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = proposal.candidate;
    final q = proposal.quote;
    final qtyStr = QuantityFormatter.format(c.qtyRemaining, c.unit);

    final (Color badgeBg, Color badgeFg, String statusText) =
        switch (proposal.bucket) {
      ExpiryClearanceBucket.expired => (
          AppColors.dangerSoft,
          AppColors.danger,
          'Expired ${-proposal.daysRemaining}d ago',
        ),
      ExpiryClearanceBucket.within7Days => (
          AppColors.dangerSoft,
          AppColors.danger,
          proposal.daysRemaining == 0
              ? 'Expires Today'
              : '${proposal.daysRemaining}d left',
        ),
      ExpiryClearanceBucket.within15Days => (
          AppColors.warningSoft,
          AppColors.warning,
          '${proposal.daysRemaining}d left',
        ),
      ExpiryClearanceBucket.within30Days => (
          AppColors.surfaceMuted,
          AppColors.textPrimary,
          '${proposal.daysRemaining}d left',
        ),
    };

    return Container(
      key: ValueKey<String>('clearance_batch_card_${c.batchId}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(width: 4.5, color: badgeFg),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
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
                                c.productName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Lot ${c.batchNo} • Stock $qtyStr • Exp ${c.expiryDate}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusPill,
                            ),
                          ),
                          child: Text(
                            statusText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: badgeFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    if (proposal.isExpiredBlocked) ...<Widget>[
                      Text(
                        'Expired stock must be written off rather than discounted.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      CounterButton(
                        key: ValueKey<String>(
                          'clearance_writeoff_btn_${c.batchId}',
                        ),
                        label: 'Write Off Expired Lot',
                        icon: Icons.delete_sweep_outlined,
                        variant: CounterButtonVariant.danger,
                        onPressed: onWriteOff,
                      ),
                    ] else ...<Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Original: ${PaiseFormatter.format(q.originalUnitPricePaise)}${c.unit.rateSuffix}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Clearance: ${PaiseFormatter.format(q.clearanceUnitPricePaise)}${c.unit.rateSuffix} (${q.effectiveDiscountPct}% OFF)',
                                  key: ValueKey<String>(
                                    'clearance_price_label_${c.batchId}',
                                  ),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton.outlined(
                            key: ValueKey<String>(
                              'clearance_dec_pct_btn_${c.batchId}',
                            ),
                            tooltip: 'Decrease markdown by 5%',
                            constraints: const BoxConstraints(
                              minWidth: AppTokens.minTouchTarget,
                              minHeight: AppTokens.minTouchTarget,
                            ),
                            onPressed: q.requestedDiscountPct > 0
                                ? onDecreasePct
                                : null,
                            icon: const Icon(Icons.remove_rounded),
                          ),
                          const SizedBox(width: AppTokens.spaceXs),
                          IconButton.outlined(
                            key: ValueKey<String>(
                              'clearance_inc_pct_btn_${c.batchId}',
                            ),
                            tooltip: 'Increase markdown by 5%',
                            constraints: const BoxConstraints(
                              minWidth: AppTokens.minTouchTarget,
                              minHeight: AppTokens.minTouchTarget,
                            ),
                            onPressed: q.requestedDiscountPct < 95
                                ? onIncreasePct
                                : null,
                            icon: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Wrap(
                        spacing: AppTokens.spaceXs,
                        runSpacing: AppTokens.spaceXs,
                        children: <Widget>[
                          if (q.clampedByMarginFloor)
                            Container(
                              key: ValueKey<String>(
                                'clearance_floor_badge_${c.batchId}',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.spaceSm,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warningSoft,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusSm,
                                ),
                                border: Border.all(
                                  color: AppColors.warningBorder,
                                ),
                              ),
                              child: Text(
                                'Floor Clamped (>= ${PaiseFormatter.format(q.floorPricePaise)})',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: AppColors.warning,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          Text(
                            q.marginEvaluation.formatBannerMessage(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: q.marginEvaluation.isBelowCost
                                  ? AppColors.danger
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      CounterButton(
                        key: ValueKey<String>(
                          'clearance_print_label_btn_${c.batchId}',
                        ),
                        label: 'Print Shelf Label',
                        icon: Icons.print_outlined,
                        variant: CounterButtonVariant.primary,
                        isLoading: isPrinting,
                        onPressed: onPrintLabel,
                      ),
                    ],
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
