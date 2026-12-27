// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/repositories/price_history_repository.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Filter mode for entries displayed in [PriceHistorySheet].
enum PriceHistoryFilter {
  all('All'),
  sellingOnly('Selling Price'),
  costOnly('Cost Price');

  const PriceHistoryFilter(this.label);

  final String label;
}

/// Opens the modal bottom sheet inspecting `price_history` for a product (`Phase 120`).
Future<void> showPriceHistorySheet(
  BuildContext context, {
  required int productId,
  required String productName,
  required ProductUnit unit,
  required int currentPricePaise,
  int? currentCostPaise,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PriceHistorySheet(
      productId: productId,
      productName: productName,
      unit: unit,
      currentPricePaise: currentPricePaise,
      currentCostPaise: currentCostPaise,
    ),
  );
}

/// Counter-friendly bottom sheet presenting immutable selling & cost price edits
/// alongside per-edit margin protection status (`Phase 120`).
class PriceHistorySheet extends ConsumerStatefulWidget {
  const PriceHistorySheet({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.currentPricePaise,
    this.currentCostPaise,
    super.key,
  });

  final int productId;
  final String productName;
  final ProductUnit unit;
  final int currentPricePaise;
  final int? currentCostPaise;

  @override
  ConsumerState<PriceHistorySheet> createState() => _PriceHistorySheetState();
}

class _PriceHistorySheetState extends ConsumerState<PriceHistorySheet> {
  PriceHistoryFilter _filter = PriceHistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final historyAsync =
        ref.watch(productPriceHistoryProvider(widget.productId));
    final currentMargin = MarginGuard.evaluate(
      sellingPaise: widget.currentPricePaise,
      costPaise: widget.currentCostPaise,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceMd,
          AppTokens.screenMargin,
          MediaQuery.viewInsetsOf(context).bottom + AppTokens.screenMargin,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.history, size: 22),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Price History: ${widget.productName}',
                        style: textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _buildSubtitle(),
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('price_history_close_btn'),
                  tooltip: 'Close',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (currentMargin.hasCostData) ...[
              _MarginSummaryStrip(evaluation: currentMargin),
              const SizedBox(height: AppTokens.spaceSm),
            ],
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: [
                for (final filter in PriceHistoryFilter.values)
                  ChoiceChip(
                    key: ValueKey<String>('price_history_filter_${filter.name}'),
                    label: Text(filter.label),
                    selected: _filter == filter,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Flexible(
              child: historyAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppTokens.spaceXl),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (Object error, StackTrace _) => Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppTokens.spaceLg,
                  ),
                  child: Text(
                    'Could not load price history: $error',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.danger,
                    ),
                  ),
                ),
                data: (List<PriceHistoryEntryView> entries) {
                  final filtered = _applyFilter(entries);
                  if (filtered.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppTokens.spaceXl,
                      ),
                      child: Text(
                        'No matching price changes recorded yet.',
                        key: const ValueKey<String>('price_history_empty_state'),
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppTokens.spaceSm),
                    itemBuilder: (BuildContext context, int index) {
                      return _PriceHistoryCard(
                        entry: filtered[index],
                        unit: widget.unit,
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _buildSubtitle() {
    final sell =
        'Sell: ${PaiseFormatter.format(widget.currentPricePaise)} / ${widget.unit.shortLabel}';
    final cost = widget.currentCostPaise;
    if (cost == null) return sell;
    return '$sell • Cost: ${PaiseFormatter.format(cost)}';
  }

  List<PriceHistoryEntryView> _applyFilter(List<PriceHistoryEntryView> entries) {
    return switch (_filter) {
      PriceHistoryFilter.all => entries,
      PriceHistoryFilter.sellingOnly =>
        entries.where((e) => e.didSellingPriceChange).toList(growable: false),
      PriceHistoryFilter.costOnly =>
        entries.where((e) => e.didCostPriceChange).toList(growable: false),
    };
  }
}

class _MarginSummaryStrip extends StatelessWidget {
  const _MarginSummaryStrip({required this.evaluation});

  final MarginEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg, IconData icon) = switch (
      evaluation.status
    ) {
      MarginStatus.belowCost => (
          AppColors.dangerSoft,
          AppColors.dangerBorder,
          AppColors.danger,
          Icons.warning_amber_rounded,
        ),
      MarginStatus.zeroMargin => (
          AppColors.warningSoft,
          AppColors.warningBorder,
          AppColors.warning,
          Icons.info_outline,
        ),
      MarginStatus.healthy || MarginStatus.unknownCost => (
          AppColors.primarySoft,
          AppColors.primaryBorder,
          AppColors.primary,
          Icons.trending_up,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              evaluation.formatBannerMessage(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceHistoryCard extends StatelessWidget {
  const _PriceHistoryCard({
    required this.entry,
    required this.unit,
  });

  final PriceHistoryEntryView entry;
  final ProductUnit unit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final row = entry.row;
    final isOpening = entry.source == PriceChangeSource.catalogCreate;
    final borderColor =
        entry.isBelowCost ? AppColors.dangerBorder : AppColors.borderSubtle;

    return Container(
      key: ValueKey<String>('price_history_row_${row.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: entry.isBelowCost ? AppColors.dangerSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _PillBadge(
                label: entry.source.displayLabel,
                background: AppColors.surfaceMuted,
                border: AppColors.border,
                foreground: AppColors.textPrimary,
              ),
              if (entry.isBelowCost)
                _PillBadge(
                  key: ValueKey<String>('price_history_below_cost_${row.id}'),
                  label: 'BELOW COST',
                  background: AppColors.dangerSoft,
                  border: AppColors.dangerBorder,
                  foreground: AppColors.danger,
                ),
              Text(
                _formatTimestamp(row.changedAt),
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (entry.didSellingPriceChange)
            Text(
              isOpening
                  ? 'Opening Sell: ${PaiseFormatter.format(row.newPricePaise)} / ${unit.shortLabel}'
                  : 'Sell: ${PaiseFormatter.format(row.oldPricePaise!)} → ${PaiseFormatter.format(row.newPricePaise)} (${entry.sellingDelta.formatDeltaLabel()})',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          if (entry.didCostPriceChange) ...[
            if (entry.didSellingPriceChange)
              const SizedBox(height: AppTokens.spaceXs),
            Text(
              _formatCostChangeText(row),
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (entry.marginAfterEdit.hasCostData) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              entry.marginAfterEdit.isBelowCost
                  ? 'Loss after change: ${PaiseFormatter.format(entry.marginAfterEdit.lossPerUnitPaise)} / ${unit.shortLabel} (${entry.marginAfterEdit.formatMarginPercent() ?? ''})'
                  : 'Margin after change: ${PaiseFormatter.format(entry.marginAfterEdit.profitPerUnitPaise ?? 0)} / ${unit.shortLabel} (${entry.marginAfterEdit.formatMarginPercent() ?? ''})',
              style: textTheme.bodySmall?.copyWith(
                color: entry.isBelowCost
                    ? AppColors.danger
                    : AppColors.textSecondary,
                fontWeight:
                    entry.isBelowCost ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
          if (row.reason != null && row.reason!.trim().isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Note: ${row.reason}',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatCostChangeText(dynamic row) {
    final oldCost = row.oldCostPaise as int?;
    final newCost = row.newCostPaise as int?;
    if (oldCost == null && newCost != null) {
      return 'Cost set: ${PaiseFormatter.format(newCost)} / ${unit.shortLabel}';
    }
    if (oldCost != null && newCost == null) {
      return 'Cost cleared (was ${PaiseFormatter.format(oldCost)})';
    }
    return 'Cost: ${PaiseFormatter.format(oldCost ?? 0)} → ${PaiseFormatter.format(newCost ?? 0)}';
  }

  static String _formatTimestamp(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.background,
    required this.border,
    required this.foreground,
    super.key,
  });

  final String label;
  final Color background;
  final Color border;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
