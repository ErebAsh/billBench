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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
          child: CounterButton(
            key: const ValueKey<String>('gstr_export_csv_btn'),
            label: l10n.csvExportBtn,
            icon: Icons.share_outlined,
            variant: CounterButtonVariant.secondary,
            onPressed:
                config.enabled && rows.isNotEmpty ? () => unawaited(_exportCsv(rows)) : null,
          ),
        ),
      ],
      body: !config.enabled
          ? Center(
              key: const ValueKey<String>('gstr_disabled_view'),
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceXl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 48,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    Text(
                      l10n.gstrDisabledMsg,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    CounterButton(
                      key: const ValueKey<String>('gstr_open_settings_btn'),
                      label: l10n.gstSettingsTitle,
                      variant: CounterButtonVariant.secondary,
                      onPressed: () =>
                          unawaited(AppRouter.goToGstSettings(context)),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: AppTokens.spaceXs,
                  children: <ReportPreset>[
                    ReportPreset.today,
                    ReportPreset.yesterday,
                    ReportPreset.last7Days,
                  ].map((ReportPreset preset) {
                    return ChoiceChip(
                      label: Text(preset.name),
                      selected: _preset == preset,
                      onSelected: (_) => setState(() => _preset = preset),
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Expanded(
                  child: rowsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Center(
                      child: Text(
                        'Could not load GST summary.',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    data: (List<HsnOutwardSummaryRow> items) {
                      if (items.isEmpty) {
                        return Center(
                          child: Text(
                            l10n.reportsNoFinalizedSales,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                          ),
                        );
                      }
                      return ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppTokens.spaceSm),
                        itemBuilder: (BuildContext context, int index) {
                          final row = items[index];
                          return Container(
                            key: ValueKey<String>(
                              'gstr_hsn_row_${row.hsn}_${row.slab.percent}',
                            ),
                            padding: const EdgeInsets.all(AppTokens.spaceMd),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius:
                                  BorderRadius.circular(AppTokens.radiusMd),
                              border: Border.all(color: AppColors.borderSubtle),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        'HSN ${row.hsn} (${row.slab.percent}%)',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      PaiseFormatter.format(row.totalPaise),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppTokens.spaceXs),
                                Text(
                                  'Taxable: ${PaiseFormatter.format(row.taxablePaise)} • '
                                  'CGST: ${PaiseFormatter.format(row.cgstPaise)} • '
                                  'SGST: ${PaiseFormatter.format(row.sgstPaise)} • '
                                  'IGST: ${PaiseFormatter.format(row.igstPaise)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
