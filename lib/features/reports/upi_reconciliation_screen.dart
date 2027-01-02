// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/tables/upi_reconcile_tables.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _UpiQueueFilter {
  all('All Receipts'),
  unsettled('Unsettled'),
  matched('Matched'),
  missingUtr('Missing UTR'),
  disputed('Disputed'),
  bankEntries('Bank Entries');

  const _UpiQueueFilter(this.label);

  final String label;
}

/// PIN & RBAC protected UPI UTR Capture & Bank Settlement Matching Book (`Phase 168`).
class UpiReconciliationScreen extends ConsumerStatefulWidget {
  const UpiReconciliationScreen({super.key});

  @override
  ConsumerState<UpiReconciliationScreen> createState() =>
      _UpiReconciliationScreenState();
}

class _UpiReconciliationScreenState
    extends ConsumerState<UpiReconciliationScreen> {
  ReportPreset _selectedPreset = ReportPreset.today;
  ReportDateRange? _customRange;
  _UpiQueueFilter _filter = _UpiQueueFilter.all;

  ReportDateRange _activeRange() {
    final now = ref.read(appClockProvider).now();
    if (_selectedPreset == ReportPreset.custom && _customRange != null) {
      return _customRange!;
    }
    return ReportDateRange.forPreset(_selectedPreset, now);
  }

  Future<void> _pickCustomRange() async {
    final now = ref.read(appClockProvider).now();
    final current = _activeRange();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: current.startDate,
        end: current.endDateInclusive,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedPreset = ReportPreset.custom;
      _customRange = ReportDateRange(
        startDate: picked.start,
        endDateInclusive: picked.end,
      );
    });
  }

  Future<void> _openEditUtrDialog(UpiReceiptRecord receipt) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (BuildContext _) => _EditUtrDialog(receipt: receipt),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('UPI reference saved.')),
      );
    }
  }

  Future<void> _openAddBankEntryDialog(ReportDateRange range) async {
    final result = await showDialog<({int amountPaise, int autoMatchedCount})?>(
      context: context,
      builder: (BuildContext _) => _AddBankEntryDialog(
        defaultDate: range.endPrefixDate(),
      ),
    );
    if (result != null && mounted) {
      final suffix = result.autoMatchedCount > 0
          ? ' • Auto-matched ${result.autoMatchedCount} receipt'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recorded bank settlement ${PaiseFormatter.format(result.amountPaise)}$suffix.',
          ),
        ),
      );
    }
  }

  Future<void> _openPasteStatementDialog(ReportDateRange range) async {
    final result = await showDialog<UpiStatementImportResult?>(
      context: context,
      builder: (BuildContext _) => _PasteStatementDialog(
        defaultDate: range.endPrefixDate(),
      ),
    );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${result.importedCount} entries '
            '(${PaiseFormatter.format(result.totalImportedPaise)}), '
            'auto-matched ${result.autoMatchedCount}.',
          ),
        ),
      );
    }
  }

  Future<void> _openMatchReceiptDialog(
    UpiReceiptRecord receipt,
    UpiReconciliationSummary summary,
  ) async {
    final eligible = summary.settlements
        .where(
          (UpiBankSettlementEntry s) =>
              s.unallocatedPaise >= receipt.amountPaise,
        )
        .toList(growable: false);

    if (eligible.isEmpty) {
      await _openAddBankEntryDialog(summary.range);
      return;
    }

    final selectedId = await showDialog<int>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          key: ValueKey<String>('match_receipt_dialog_${receipt.paymentId}'),
          title: Text(
            'Match ${receipt.sourceLabel} (${PaiseFormatter.format(receipt.amountPaise)})',
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: eligible.length,
              separatorBuilder: (BuildContext ctx, int idx) =>
                  const SizedBox(height: 8),
              itemBuilder: (BuildContext ctx, int idx) {
                final entry = eligible[idx];
                return ListTile(
                  key: ValueKey<String>('match_target_settlement_${entry.row.id}'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    side: const BorderSide(color: AppColors.borderSubtle),
                  ),
                  title: Text(
                    '${entry.row.settlementDate} • ${PaiseFormatter.format(entry.row.amountPaise)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${entry.row.bankName ?? entry.source.displayLabel} • '
                    'Available ${PaiseFormatter.format(entry.unallocatedPaise)}',
                  ),
                  onTap: () => Navigator.of(ctx).pop(entry.row.id),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (selectedId == null || !mounted) return;
    try {
      await ref
          .read(upiReconciliationRepositoryProvider)
          .matchPaymentsToSettlement(
            settlementEntryId: selectedId,
            paymentIds: <int>[receipt.paymentId],
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('UPI receipt matched to bank entry.')),
      );
    } on AppFailure catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  Future<void> _openMatchBatchDialog(
    UpiBankSettlementEntry settlement,
    UpiReconciliationSummary summary,
  ) async {
    final candidates = summary.receipts
        .where(
          (UpiReceiptRecord r) =>
              r.settlementStatus != UpiSettlementStatus.matched,
        )
        .toList(growable: false);
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No unsettled UPI receipts to match.')),
      );
      return;
    }

    final selectedIds = <int>{};
    String? error;
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            final selectedTotal = candidates
                .where((UpiReceiptRecord r) => selectedIds.contains(r.paymentId))
                .fold<int>(0, (int sum, UpiReceiptRecord r) => sum + r.amountPaise);
            final exceeds = selectedTotal > settlement.unallocatedPaise;

            return AlertDialog(
              key: ValueKey<String>(
                'match_batch_dialog_${settlement.row.id}',
              ),
              title: Text(
                'Link Receipts (${PaiseFormatter.format(settlement.unallocatedPaise)} free)',
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'Selected: ${PaiseFormatter.format(selectedTotal)} / '
                      '${PaiseFormatter.format(settlement.unallocatedPaise)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: exceeds ? AppColors.danger : AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: candidates.length,
                        itemBuilder: (BuildContext ctx, int idx) {
                          final r = candidates[idx];
                          final checked = selectedIds.contains(r.paymentId);
                          return CheckboxListTile(
                            key: ValueKey<String>(
                              'batch_pick_payment_${r.paymentId}',
                            ),
                            value: checked,
                            title: Text(
                              '${r.sourceLabel} • ${PaiseFormatter.format(r.amountPaise)}',
                            ),
                            subtitle: Text(
                              r.hasUtr ? 'UTR ${r.utrCode}' : 'Missing UTR',
                            ),
                            onChanged: (bool? v) {
                              setLocal(() {
                                if (v == true) {
                                  selectedIds.add(r.paymentId);
                                } else {
                                  selectedIds.remove(r.paymentId);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    if (error != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceXs),
                      Text(
                        error!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ],
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                CounterButton.primaryCta(
                  key: const ValueKey<String>('confirm_batch_match_btn'),
                  label: saving ? 'Matching...' : 'Match Selected',
                  onPressed: (saving || selectedIds.isEmpty || exceeds)
                      ? null
                      : () async {
                          setLocal(() {
                            saving = true;
                            error = null;
                          });
                          try {
                            await ref
                                .read(upiReconciliationRepositoryProvider)
                                .matchPaymentsToSettlement(
                                  settlementEntryId: settlement.row.id,
                                  paymentIds: selectedIds.toList(),
                                );
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                          } on AppFailure catch (e) {
                            setLocal(() {
                              saving = false;
                              error = e.message;
                            });
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final summaryAsync = ref.watch(upiReconciliationProvider(range));

    return AppShell(
      title: 'UPI & Bank Matching Book',
      useScreenPadding: false,
      body: Column(
        children: <Widget>[
          _DatePresetBar(
            selected: _selectedPreset,
            range: range,
            onSelectPreset: (ReportPreset preset) {
              if (preset == ReportPreset.custom) {
                _pickCustomRange();
                return;
              }
              setState(() => _selectedPreset = preset);
            },
          ),
          Expanded(
            child: summaryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Text(
                    'Unable to load UPI reconciliation book: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (UpiReconciliationSummary summary) {
                final filteredReceipts = _filterReceipts(summary.receipts);
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _UpiSummaryBanner(summary: summary),
                      const SizedBox(height: AppTokens.spaceMd),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: CounterButton.primaryCta(
                              key: const ValueKey<String>(
                                'upi_add_bank_entry_btn',
                              ),
                              label: 'Add Bank Entry',
                              icon: Icons.account_balance_outlined,
                              onPressed: () => _openAddBankEntryDialog(range),
                            ),
                          ),
                          const SizedBox(width: AppTokens.spaceSm),
                          Expanded(
                            child: CounterButton(
                              key: const ValueKey<String>(
                                'upi_paste_statement_btn',
                              ),
                              label: 'Paste Statement',
                              icon: Icons.content_paste_go_outlined,
                              variant: CounterButtonVariant.secondary,
                              minHeight: AppTokens.primaryCtaHeight,
                              onPressed: () => _openPasteStatementDialog(range),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Wrap(
                        spacing: AppTokens.spaceXs,
                        runSpacing: AppTokens.spaceXs,
                        children: _UpiQueueFilter.values.map((f) {
                          return ChoiceChip(
                            key: ValueKey<String>('upi_filter_${f.name}'),
                            label: Text(f.label),
                            selected: _filter == f,
                            materialTapTargetSize:
                                MaterialTapTargetSize.padded,
                            onSelected: (_) => setState(() => _filter = f),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      if (_filter == _UpiQueueFilter.bankEntries) ...<Widget>[
                        Text(
                          'Bank Settlement Entries (${summary.settlements.length})',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        const SizedBox(height: AppTokens.spaceSm),
                        if (summary.settlements.isEmpty)
                          const Card(
                            key: ValueKey<String>('upi_no_settlements_card'),
                            child: Padding(
                              padding: EdgeInsets.all(AppTokens.spaceLg),
                              child: Text(
                                'No bank statement entries recorded for this period.',
                              ),
                            ),
                          )
                        else
                          for (final s in summary.settlements)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppTokens.spaceSm,
                              ),
                              child: _SettlementCard(
                                entry: s,
                                onMatchBatch: () =>
                                    _openMatchBatchDialog(s, summary),
                                onDelete: () => ref
                                    .read(upiReconciliationRepositoryProvider)
                                    .deleteSettlement(s.row.id),
                              ),
                            ),
                      ] else ...<Widget>[
                        Text(
                          'UPI Receipts (${filteredReceipts.length})',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        const SizedBox(height: AppTokens.spaceSm),
                        if (filteredReceipts.isEmpty)
                          const Card(
                            key: ValueKey<String>('upi_no_receipts_card'),
                            child: Padding(
                              padding: EdgeInsets.all(AppTokens.spaceLg),
                              child: Text(
                                'No UPI receipts match the selected filter.',
                              ),
                            ),
                          )
                        else
                          for (final r in filteredReceipts)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppTokens.spaceSm,
                              ),
                              child: _ReceiptCard(
                                receipt: r,
                                onEditUtr: () => _openEditUtrDialog(r),
                                onMatch: () =>
                                    _openMatchReceiptDialog(r, summary),
                                onUnmatch: () => ref
                                    .read(upiReconciliationRepositoryProvider)
                                    .unmatchPayment(r.paymentId),
                                onDispute: () => ref
                                    .read(upiReconciliationRepositoryProvider)
                                    .markDisputed(paymentId: r.paymentId),
                              ),
                            ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<UpiReceiptRecord> _filterReceipts(List<UpiReceiptRecord> all) {
    return switch (_filter) {
      _UpiQueueFilter.all || _UpiQueueFilter.bankEntries => all,
      _UpiQueueFilter.unsettled => all
          .where(
            (UpiReceiptRecord r) =>
                r.settlementStatus == UpiSettlementStatus.unsettled,
          )
          .toList(growable: false),
      _UpiQueueFilter.matched => all
          .where(
            (UpiReceiptRecord r) =>
                r.settlementStatus == UpiSettlementStatus.matched,
          )
          .toList(growable: false),
      _UpiQueueFilter.missingUtr =>
        all.where((UpiReceiptRecord r) => !r.hasUtr).toList(growable: false),
      _UpiQueueFilter.disputed => all
          .where(
            (UpiReceiptRecord r) =>
                r.settlementStatus == UpiSettlementStatus.disputed,
          )
          .toList(growable: false),
    };
  }
}

extension on ReportDateRange {
  String endPrefixDate() => AppDates.formatBusinessDate(endDateInclusive);
}

class _DatePresetBar extends StatelessWidget {
  const _DatePresetBar({
    required this.selected,
    required this.range,
    required this.onSelectPreset,
  });

  final ReportPreset selected;
  final ReportDateRange range;
  final ValueChanged<ReportPreset> onSelectPreset;

  @override
  Widget build(BuildContext context) {
    final presets = <({ReportPreset preset, String label})>[
      (preset: ReportPreset.today, label: 'Today'),
      (preset: ReportPreset.yesterday, label: 'Yesterday'),
      (preset: ReportPreset.last7Days, label: '7D'),
      (preset: ReportPreset.custom, label: 'Custom'),
    ];
    final caption = range.startDate == range.endDateInclusive
        ? AppDates.formatDisplayDate(range.startDate)
        : '${AppDates.formatDisplayDate(range.startDate)} – '
            '${AppDates.formatDisplayDate(range.endDateInclusive)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            children: presets.map((item) {
              return ChoiceChip(
                key: ValueKey<String>('upi_preset_${item.preset.name}'),
                label: Text(item.label),
                selected: selected == item.preset,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => onSelectPreset(item.preset),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            caption,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}

class _UpiSummaryBanner extends StatelessWidget {
  const _UpiSummaryBanner({required this.summary});

  final UpiReconciliationSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parityOk = summary.conservationVariancePaise == 0;
    final settledOk = summary.isBalanced;

    return Container(
      key: const ValueKey<String>('upi_summary_card'),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: AppColors.primary,
            child: Row(
              children: <Widget>[
                Icon(
                  settledOk
                      ? Icons.verified_outlined
                      : parityOk
                          ? Icons.account_balance_outlined
                          : Icons.error_outline,
                  color: settledOk
                      ? const Color(0xFFA7F3C0)
                      : parityOk
                          ? AppColors.cream
                          : const Color(0xFFFCA5A5),
                  size: 20,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    settledOk
                        ? 'UPI Book 100% Settled'
                        : 'UPI Collections vs Bank Settlement',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: <Widget>[
                    _MetricPill(
                      key: const ValueKey<String>('upi_total_collected_metric'),
                      label: 'POS UPI (${summary.totalCount})',
                      value:
                          PaiseFormatter.format(summary.totalUpiPaymentsPaise),
                      color: AppColors.textPrimary,
                    ),
                    _MetricPill(
                      key: const ValueKey<String>('upi_matched_metric'),
                      label: 'Matched (${summary.matchedCount})',
                      value: PaiseFormatter.format(summary.matchedPaise),
                      color: AppColors.primary,
                    ),
                    _MetricPill(
                      key: const ValueKey<String>('upi_unsettled_metric'),
                      label: 'Unsettled (${summary.unsettledCount})',
                      value: PaiseFormatter.format(summary.unsettledPaise),
                      color: summary.unsettledPaise == 0
                          ? AppColors.primary
                          : AppColors.warning,
                    ),
                    _MetricPill(
                      key: const ValueKey<String>('upi_bank_total_metric'),
                      label: 'Bank Credits (${summary.settlements.length})',
                      value: PaiseFormatter.format(
                        summary.bankStatementTotalPaise,
                      ),
                      color: AppColors.textPrimary,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Ledger Conservation Variance: '
              '${PaiseFormatter.format(summary.conservationVariancePaise.abs())} • '
              'Bank Gap: ${LedgerEngine.formatSignedPaise(summary.statementVariancePaise)}',
              key: const ValueKey<String>('upi_variance_line'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: parityOk ? AppColors.primary : AppColors.danger,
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
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.label,
    required this.value,
    required this.color,
    super.key,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 136),
      padding: const EdgeInsets.all(AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({
    required this.receipt,
    required this.onEditUtr,
    required this.onMatch,
    required this.onUnmatch,
    required this.onDispute,
  });

  final UpiReceiptRecord receipt;
  final VoidCallback onEditUtr;
  final VoidCallback onMatch;
  final VoidCallback onUnmatch;
  final VoidCallback onDispute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = receipt.settlementStatus;
    final statusColor = switch (status) {
      UpiSettlementStatus.matched => AppColors.primary,
      UpiSettlementStatus.unsettled => AppColors.warning,
      UpiSettlementStatus.disputed => AppColors.danger,
    };

    return Card(
      key: ValueKey<String>('upi_receipt_card_${receipt.paymentId}'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    receipt.customerName == null
                        ? receipt.sourceLabel
                        : '${receipt.sourceLabel} • ${receipt.customerName}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  PaiseFormatter.format(receipt.amountPaise),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                _StatusBadge(
                  label: status.displayLabel,
                  color: statusColor,
                ),
                _StatusBadge(
                  label: receipt.hasUtr
                      ? 'UTR ${receipt.utrCode}'
                      : 'Missing UTR',
                  color:
                      receipt.hasUtr ? AppColors.textPrimary : AppColors.warning,
                ),
                if (receipt.payerApp != null)
                  _StatusBadge(
                    label: receipt.payerApp!,
                    color: AppColors.textSecondary,
                  ),
              ],
            ),
            if (receipt.matchedSettlementDate != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Settled ${receipt.matchedSettlementDate}'
                '${receipt.matchedBankName == null ? '' : ' • ${receipt.matchedBankName}'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                CounterButton(
                  key: ValueKey<String>('edit_utr_btn_${receipt.paymentId}'),
                  label: receipt.hasUtr ? 'Edit UTR' : 'Add UTR',
                  variant: CounterButtonVariant.secondary,
                  onPressed: onEditUtr,
                ),
                if (status != UpiSettlementStatus.matched) ...<Widget>[
                  CounterButton(
                    key: ValueKey<String>('match_upi_btn_${receipt.paymentId}'),
                    label: 'Match Bank',
                    variant: CounterButtonVariant.secondary,
                    onPressed: onMatch,
                  ),
                  if (status != UpiSettlementStatus.disputed)
                    CounterButton(
                      key: ValueKey<String>(
                        'dispute_upi_btn_${receipt.paymentId}',
                      ),
                      label: 'Dispute',
                      variant: CounterButtonVariant.secondary,
                      onPressed: onDispute,
                    ),
                ] else
                  CounterButton(
                    key: ValueKey<String>(
                      'unmatch_upi_btn_${receipt.paymentId}',
                    ),
                    label: 'Unmatch',
                    variant: CounterButtonVariant.secondary,
                    onPressed: onUnmatch,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SettlementCard extends StatelessWidget {
  const _SettlementCard({
    required this.entry,
    required this.onMatchBatch,
    required this.onDelete,
  });

  final UpiBankSettlementEntry entry;
  final VoidCallback onMatchBatch;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey<String>('upi_settlement_card_${entry.row.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${entry.row.settlementDate} • '
                    '${entry.row.bankName ?? entry.source.displayLabel}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  PaiseFormatter.format(entry.row.amountPaise),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Allocated ${PaiseFormatter.format(entry.allocatedPaise)} '
              '(${entry.matchedCount} receipts) • '
              'Remaining ${PaiseFormatter.format(entry.unallocatedPaise)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: entry.isFullyAllocated
                    ? AppColors.primary
                    : AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (entry.row.bankUtr != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                'Bank UTR: ${entry.row.bankUtr}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                if (!entry.isFullyAllocated)
                  CounterButton(
                    key: ValueKey<String>('match_batch_btn_${entry.row.id}'),
                    label: 'Link Receipts',
                    variant: CounterButtonVariant.secondary,
                    onPressed: onMatchBatch,
                  ),
                CounterButton(
                  key: ValueKey<String>('delete_settlement_btn_${entry.row.id}'),
                  label: 'Remove',
                  variant: CounterButtonVariant.secondary,
                  onPressed: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: color.withValues(alpha: 0.35)),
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

class _EditUtrDialog extends ConsumerStatefulWidget {
  const _EditUtrDialog({required this.receipt});

  final UpiReceiptRecord receipt;

  @override
  ConsumerState<_EditUtrDialog> createState() => _EditUtrDialogState();
}

class _EditUtrDialogState extends ConsumerState<_EditUtrDialog> {
  late final TextEditingController _utrCtrl;
  late final TextEditingController _appCtrl;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _utrCtrl = TextEditingController(text: widget.receipt.utrCode ?? '');
    _appCtrl = TextEditingController(text: widget.receipt.payerApp ?? '');
  }

  @override
  void dispose() {
    _utrCtrl.dispose();
    _appCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(upiReconciliationRepositoryProvider).upsertPaymentUtr(
            paymentId: widget.receipt.paymentId,
            utrCode: _utrCtrl.text,
            payerApp: _appCtrl.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: ValueKey<String>('edit_utr_dialog_${widget.receipt.paymentId}'),
      title: Text('UPI Ref — ${widget.receipt.sourceLabel}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Amount: ${PaiseFormatter.format(widget.receipt.amountPaise)}',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('edit_utr_code_input'),
              controller: _utrCtrl,
              maxLength: 22,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: '12-digit UTR / Ref No.',
                hintText: 'e.g. 432198765432',
                counterText: '',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('edit_utr_app_input'),
              controller: _appCtrl,
              decoration: const InputDecoration(
                labelText: 'PSP / App (Optional)',
                hintText: 'GPay / PhonePe / Paytm / BHIM',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('save_utr_btn'),
          label: _saving ? 'Saving...' : 'Save UTR',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _AddBankEntryDialog extends ConsumerStatefulWidget {
  const _AddBankEntryDialog({required this.defaultDate});

  final String defaultDate;

  @override
  ConsumerState<_AddBankEntryDialog> createState() => _AddBankEntryDialogState();
}

class _AddBankEntryDialogState extends ConsumerState<_AddBankEntryDialog> {
  late final TextEditingController _dateCtrl;
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _utrCtrl = TextEditingController();
  final TextEditingController _bankCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  bool _autoMatch = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dateCtrl = TextEditingController(text: widget.defaultDate);
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _amountCtrl.dispose();
    _utrCtrl.dispose();
    _bankCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amountPaise = PaiseFormatter.parseInput(_amountCtrl.text);
    if (amountPaise == null || amountPaise <= 0) {
      setState(() => _error = 'Enter a valid credited amount above ₹0.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final staff = ref.read(activeStaffProvider);
      final res =
          await ref.read(upiReconciliationRepositoryProvider).recordBankSettlement(
                settlementDate: _dateCtrl.text,
                amountPaise: amountPaise,
                bankUtr: _utrCtrl.text,
                bankName: _bankCtrl.text,
                note: _noteCtrl.text,
                recordedByStaffId: (staff != null && staff.id > 0) ? staff.id : null,
                autoMatchByUtr: _autoMatch,
              );
      if (!mounted) return;
      Navigator.of(context).pop((
        amountPaise: res.settlement.amountPaise,
        autoMatchedCount: res.autoMatchedCount,
      ));
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('add_bank_settlement_dialog'),
      title: const Text('Add Bank / PSP Settlement'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('bank_settlement_date_input'),
              controller: _dateCtrl,
              decoration: const InputDecoration(
                labelText: 'Settlement Date (YYYY-MM-DD)',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('bank_settlement_amount_input'),
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Credited Amount (₹)',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('bank_settlement_utr_input'),
              controller: _utrCtrl,
              maxLength: 22,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: '12-digit UTR / Batch Ref (Optional)',
                hintText: 'Leave blank for daily bulk settlement',
                counterText: '',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('bank_settlement_bank_input'),
              controller: _bankCtrl,
              decoration: const InputDecoration(
                labelText: 'Bank / Merchant App (Optional)',
                hintText: 'HDFC / SBI / PhonePe Business',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('bank_settlement_note_input'),
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (Optional)',
              ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-match exact UTR receipt'),
              value: _autoMatch,
              onChanged: (bool? v) {
                setState(() => _autoMatch = v ?? true);
              },
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('save_bank_settlement_btn'),
          label: _saving ? 'Saving...' : 'Save Entry',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _PasteStatementDialog extends ConsumerStatefulWidget {
  const _PasteStatementDialog({required this.defaultDate});

  final String defaultDate;

  @override
  ConsumerState<_PasteStatementDialog> createState() =>
      _PasteStatementDialogState();
}

class _PasteStatementDialogState extends ConsumerState<_PasteStatementDialog> {
  final TextEditingController _textCtrl = TextEditingController();
  final TextEditingController _bankCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _textCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final staff = ref.read(activeStaffProvider);
      final res = await ref
          .read(upiReconciliationRepositoryProvider)
          .importBankStatementText(
            defaultDate: widget.defaultDate,
            rawText: _textCtrl.text,
            defaultBankName: _bankCtrl.text,
            recordedByStaffId: (staff != null && staff.id > 0) ? staff.id : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop(res);
    } on AppFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('paste_statement_dialog'),
      title: const Text('Paste Bank / PSP Statement'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('statement_bank_name_input'),
              controller: _bankCtrl,
              decoration: const InputDecoration(
                labelText: 'Default Bank / PSP (Optional)',
                hintText: 'e.g. HDFC Bank',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('statement_raw_lines_input'),
              controller: _textCtrl,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Statement Lines',
                hintText: '432198765432, ₹450.00\n432198765433, 220.00',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        CounterButton.primaryCta(
          key: const ValueKey<String>('import_statement_btn'),
          label: _saving ? 'Importing...' : 'Import & Match',
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}
