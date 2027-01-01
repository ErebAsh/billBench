// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _gstOutwardSummaryProvider = FutureProvider.autoDispose
    .family<List<HsnOutwardSummaryRow>, ReportDateRange>((
  Ref ref,
  ReportDateRange range,
) async {
  final config = ref.watch(gstConfigProvider);
  if (!config.enabled) return const <HsnOutwardSummaryRow>[];
  final lines = await ref.read(reportsRepositoryProvider).fetchOutwardGstLines(range);
  return GstCalculator.aggregateByHsn(lines, config);
});

/// PIN-locked HSN-wise outward GST summary & CA CSV export screen (`Phase 75`).
class GstrSummaryScreen extends ConsumerStatefulWidget {
  const GstrSummaryScreen({super.key});

  @override
  ConsumerState<GstrSummaryScreen> createState() => _GstrSummaryScreenState();
}

class _GstrSummaryScreenState extends ConsumerState<GstrSummaryScreen> {
  ReportPreset _preset = ReportPreset.today;

  Future<void> _exportCsv(List<HsnOutwardSummaryRow> rows) async {
    final csv = GstCalculator.exportHsnCsv(rows);
    await ref.read(lowStockShareProvider)(csv);
  }

  String _presetLabel(ReportPreset preset) => switch (preset) {
        ReportPreset.today => 'Today',
        ReportPreset.yesterday => 'Yesterday',
        ReportPreset.last7Days => 'Last 7 Days',
        _ => preset.name,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final config = ref.watch(gstConfigProvider);
    final range =
        ReportDateRange.forPreset(_preset, ref.read(appClockProvider).now());
    final rowsAsync = ref.watch(_gstOutwardSummaryProvider(range));
    final rows = rowsAsync.asData?.value ?? const <HsnOutwardSummaryRow>[];

    return AppShell(
      title: l10n.gstrSummaryTitle,
      actions: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: Center(
            child: OutlinedButton.icon(
              key: const ValueKey<String>('gstr_export_csv_btn'),
              onPressed: config.enabled && rows.isNotEmpty
                  ? () => unawaited(_exportCsv(rows))
                  : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                disabledForegroundColor: AppColors.inactiveNavIcon,
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: config.enabled && rows.isNotEmpty
                      ? AppColors.border
                      : AppColors.borderSubtle,
                ),
                minimumSize: const Size(0, AppTokens.minTouchTarget),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
              ),
              icon: const Icon(Icons.share_outlined, size: 16),
              label: Text(
                l10n.csvExportBtn,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
      body: !config.enabled
          ? Center(
              key: const ValueKey<String>('gstr_disabled_view'),
              child: Container(
                margin: const EdgeInsets.all(AppTokens.spaceSm),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceLg,
                  vertical: AppTokens.spaceXl,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppColors.cream.withValues(alpha: 0.75),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.receipt_long_outlined,
                        size: 32,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      l10n.gstSettingsTitle,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      l10n.gstrDisabledMsg,
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    SizedBox(
                      width: double.infinity,
                      child: CounterButton(
                        key: const ValueKey<String>('gstr_open_settings_btn'),
                        label: l10n.gstSettingsTitle,
                        icon: Icons.settings_outlined,
                        variant: CounterButtonVariant.primary,
                        onPressed: () =>
                            unawaited(AppRouter.goToGstSettings(context)),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Segmented period rail
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    children: <ReportPreset>[
                      ReportPreset.today,
                      ReportPreset.yesterday,
                      ReportPreset.last7Days,
                    ].map((ReportPreset preset) {
                      final selected = _preset == preset;
                      return Expanded(
                        child: Material(
                          color: selected
                              ? AppColors.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _preset = preset),
                            child: Container(
                              height: 40,
                              alignment: Alignment.center,
                              child: Text(
                                _presetLabel(preset),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Expanded(
                  child: rowsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Center(
                      child: Text(
                        'Could not load GST summary.',
                        style: textTheme.bodyLarge?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    data: (List<HsnOutwardSummaryRow> items) {
                      if (items.isEmpty) {
                        return Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTokens.spaceLg,
                              vertical: AppTokens.spaceXl,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusLg,
                              ),
                              border:
                                  Border.all(color: AppColors.borderSubtle),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color:
                                        AppColors.cream.withValues(alpha: 0.65),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.description_outlined,
                                    color: AppColors.secondary,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(height: AppTokens.spaceMd),
                                Text(
                                  l10n.reportsNoFinalizedSales,
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final totalSupply = items.fold<int>(
                        0,
                        (sum, r) => sum + r.totalPaise,
                      );
                      final totalTaxable = items.fold<int>(
                        0,
                        (sum, r) => sum + r.taxablePaise,
                      );
                      final totalCgst = items.fold<int>(
                        0,
                        (sum, r) => sum + r.cgstPaise,
                      );
                      final totalSgst = items.fold<int>(
                        0,
                        (sum, r) => sum + r.sgstPaise,
                      );
                      final totalIgst = items.fold<int>(
                        0,
                        (sum, r) => sum + r.igstPaise,
                      );

                      return ListView(
                        padding: const EdgeInsets.only(
                          bottom: AppTokens.spaceLg,
                        ),
                        children: <Widget>[
                          _GstTotalsCard(
                            supplyTypeLabel:
                                config.supplyType == GstSupplyType.interState
                                    ? 'Inter-State (IGST)'
                                    : 'Intra-State (CGST + SGST)',
                            totalSupplyPaise: totalSupply,
                            taxablePaise: totalTaxable,
                            cgstPaise: totalCgst,
                            sgstPaise: totalSgst,
                            igstPaise: totalIgst,
                            hsnCount: items.length,
                          ),
                          const SizedBox(height: AppTokens.spaceLg),
                          Row(
                            children: <Widget>[
                              Text(
                                'HSN Breakdown',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: AppTokens.spaceSm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.cream,
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusPill,
                                  ),
                                ),
                                child: Text(
                                  '${items.length}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppTokens.spaceSm),
                          for (var i = 0; i < items.length; i++) ...<Widget>[
                            if (i > 0)
                              const SizedBox(height: AppTokens.spaceSm + 2),
                            _HsnBreakdownCard(row: items[i]),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _GstTotalsCard extends StatelessWidget {
  const _GstTotalsCard({
    required this.supplyTypeLabel,
    required this.totalSupplyPaise,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.hsnCount,
  });

  final String supplyTypeLabel;
  final int totalSupplyPaise;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int hsnCount;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 4,
            color: AppColors.primary,
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Total Outward Supply',
                            style: textTheme.labelMedium?.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PaiseFormatter.format(totalSupplyPaise),
                            style: textTheme.headlineSmall?.copyWith(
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
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.cream.withValues(alpha: 0.75),
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                        ),
                        child: Text(
                          supplyTypeLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: <Widget>[
                      _TaxMetricCell(
                        label: 'Taxable',
                        paise: taxablePaise,
                      ),
                      _TaxMetricCell(
                        label: 'CGST',
                        paise: cgstPaise,
                      ),
                      _TaxMetricCell(
                        label: 'SGST',
                        paise: sgstPaise,
                      ),
                      _TaxMetricCell(
                        label: 'IGST',
                        paise: igstPaise,
                      ),
                    ],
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

class _HsnBreakdownCard extends StatelessWidget {
  const _HsnBreakdownCard({required this.row});

  final HsnOutwardSummaryRow row;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ValueKey<String>('gstr_hsn_row_${row.hsn}_${row.slab.percent}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      ),
                      child: Text(
                        'HSN ${row.hsn}',
                        style: textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cream.withValues(alpha: 0.8),
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                      child: Text(
                        '${row.slab.percent}% GST',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                fit: FlexFit.loose,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    PaiseFormatter.format(row.totalPaise),
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.borderSubtle),
          ),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: 6,
            children: <Widget>[
              _TaxInlineChip(
                text: 'Taxable: ${PaiseFormatter.format(row.taxablePaise)}',
                emphasize: row.taxablePaise > 0,
              ),
              _TaxInlineChip(
                text: 'CGST: ${PaiseFormatter.format(row.cgstPaise)}',
                emphasize: row.cgstPaise > 0,
              ),
              _TaxInlineChip(
                text: 'SGST: ${PaiseFormatter.format(row.sgstPaise)}',
                emphasize: row.sgstPaise > 0,
              ),
              _TaxInlineChip(
                text: 'IGST: ${PaiseFormatter.format(row.igstPaise)}',
                emphasize: row.igstPaise > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TaxInlineChip extends StatelessWidget {
  const _TaxInlineChip({
    required this.text,
    required this.emphasize,
  });

  final String text;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: emphasize
            ? AppColors.cream.withValues(alpha: 0.45)
            : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: emphasize
                  ? AppColors.textPrimary
                  : AppColors.textSecondary,
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}

class _TaxMetricCell extends StatelessWidget {
  const _TaxMetricCell({
    required this.label,
    required this.paise,
  });

  final String label;
  final int paise;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              PaiseFormatter.format(paise),
              style: textTheme.labelMedium?.copyWith(
                color: paise > 0
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
                fontWeight: paise > 0 ? FontWeight.w800 : FontWeight.w600,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
