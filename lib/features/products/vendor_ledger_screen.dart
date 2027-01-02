// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/features/products/widgets/supplier_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN & RBAC protected wholesaler payable aging (`0–7 / 8–15 / 16–30 / 30+d`)
/// and supplier repayment ledger screen (`Phase 130`).
class VendorLedgerScreen extends ConsumerStatefulWidget {
  const VendorLedgerScreen({super.key});

  @override
  ConsumerState<VendorLedgerScreen> createState() => _VendorLedgerScreenState();
}

class _VendorLedgerScreenState extends ConsumerState<VendorLedgerScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  VendorPayableFilter _filter = VendorPayableFilter.all;
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<SupplierPayableSummary> _applyFilters(
    List<SupplierPayableSummary> all,
  ) {
    final trimmed = _searchQuery.trim().toLowerCase();
    return all.where((SupplierPayableSummary row) {
      if (trimmed.isNotEmpty) {
        final nameMatch = row.supplier.name.toLowerCase().contains(trimmed);
        final phoneMatch =
            (row.supplier.phone ?? '').toLowerCase().contains(trimmed);
        if (!nameMatch && !phoneMatch) return false;
      }
      return switch (_filter) {
        VendorPayableFilter.all => true,
        VendorPayableFilter.hasDue => row.balancePaise > 0,
        VendorPayableFilter.due0To7 => row.aging.bucket0To7Paise > 0,
        VendorPayableFilter.due8To15 => row.aging.bucket8To15Paise > 0,
        VendorPayableFilter.due16To30 => row.aging.bucket16To30Paise > 0,
        VendorPayableFilter.over30 => row.aging.bucketOver30Paise > 0,
      };
    }).toList(growable: false);
  }

  Future<void> _openCreditPurchaseDialog(
    List<SupplierPayableSummary> suppliers,
  ) async {
    if (suppliers.isEmpty) {
      final picked = await showSupplierPickerSheet(context);
      if (picked == null || !mounted) return;
    }
    final latestOverview =
        await ref.read(vendorLedgerRepositoryProvider).fetchOverview();
    if (!mounted || latestOverview.suppliers.isEmpty) return;

    final created = await showModalBottomSheet<VendorLedgerEntryRow>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordCreditPurchaseDialog(
        suppliers: latestOverview.suppliers
            .map((SupplierPayableSummary s) => s.supplier)
            .toList(growable: false),
      ),
    );
    if (created == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Posted credit bill ${created.voucherNo} '
            '(${PaiseFormatter.format(created.signedAmountPaise)})',
          ),
        ),
      );
  }

  Future<void> _openPaymentDialog(SupplierPayableSummary summary) async {
    final created = await showModalBottomSheet<VendorLedgerEntryRow>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordSupplierPaymentDialog(summary: summary),
    );
    if (created == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Recorded payment ${created.voucherNo} '
            '(${PaiseFormatter.format(-created.signedAmountPaise)})',
          ),
        ),
      );
  }

  Future<void> _openSupplierStatement(SupplierPayableSummary summary) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (_) => _SupplierStatementSheet(
        supplierId: summary.supplier.id,
        onRecordPayment: () => _openPaymentDialog(summary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(vendorPayablesOverviewProvider);

    return AppShell(
      title: 'Vendor Payables & Aging',
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('vendor_add_supplier_btn'),
          tooltip: 'Add Supplier',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.person_add_alt_1, color: AppColors.primary),
          onPressed: () => unawaited(showSupplierPickerSheet(context)),
        ),
      ],
      bottomCta: overviewAsync.asData?.value != null
          ? CounterButton.primaryCta(
              key: const ValueKey<String>('vendor_record_credit_btn'),
              label: 'Record Credit Bill',
              icon: Icons.receipt_long_outlined,
              onPressed: () => unawaited(
                _openCreditPurchaseDialog(
                  overviewAsync.asData!.value.suppliers,
                ),
              ),
            )
          : null,
      body: overviewAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Text(
              'Unable to load vendor payables: $err',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ),
        data: (VendorPayablesOverview overview) {
          final visible = _applyFilters(overview.suppliers);

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              AppTokens.screenMargin,
              AppTokens.screenMargin,
              AppTokens.spaceXl * 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _PayableAgingSummaryCard(overview: overview),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  key: const ValueKey<String>('vendor_search_input'),
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search wholesaler by name or phone...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                  onChanged: (String v) => setState(() => _searchQuery = v),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceXs,
                  runSpacing: AppTokens.spaceXs,
                  children: VendorPayableFilter.values.map((f) {
                    return ChoiceChip(
                      key: ValueKey<String>('vendor_filter_${f.name}'),
                      label: Text(f.label),
                      selected: _filter == f,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: (_) => setState(() => _filter = f),
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  'Suppliers (${visible.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                if (visible.isEmpty)
                  Card(
                    key: const ValueKey<String>('vendor_ledger_empty'),
                    child: Padding(
                      padding: const EdgeInsets.all(AppTokens.spaceLg),
                      child: Text(
                        overview.suppliers.isEmpty
                            ? 'Add a supplier first to track credit bills and aging.'
                            : 'No suppliers match the selected aging filter.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                    ),
                  )
                else
                  for (final row in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                      child: _SupplierPayableCard(
                        summary: row,
                        onOpenLedger: () =>
                            unawaited(_openSupplierStatement(row)),
                        onPay: () => unawaited(_openPaymentDialog(row)),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PayableAgingSummaryCard extends StatelessWidget {
  const _PayableAgingSummaryCard({required this.overview});

  final VendorPayablesOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = overview.storeAging;

    return Container(
      key: const ValueKey<String>('vendor_aging_summary_card'),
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
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            color: AppColors.primary,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Total Vendor Payable',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.cream.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        PaiseFormatter.format(overview.totalPayablePaise),
                        key: const ValueKey<String>('vendor_total_payable'),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: overview.totalPayablePaise > 0
                              ? const Color(0xFFFCA5A5)
                              : Colors.white,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                  child: Text(
                    '${overview.suppliersWithDueCount} due • As of ${overview.asOfDate}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.cream,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppTokens.spaceSm,
              crossAxisSpacing: AppTokens.spaceSm,
              childAspectRatio: 2.35,
              children: <Widget>[
                _AgingBucketChip(
                  key: const ValueKey<String>('aging_bucket_0_7'),
                  label: '0–7 Days',
                  valuePaise: a.bucket0To7Paise,
                  color: AppColors.primary,
                ),
                _AgingBucketChip(
                  key: const ValueKey<String>('aging_bucket_8_15'),
                  label: '8–15 Days',
                  valuePaise: a.bucket8To15Paise,
                  color: AppColors.warning,
                ),
                _AgingBucketChip(
                  key: const ValueKey<String>('aging_bucket_16_30'),
                  label: '16–30 Days',
                  valuePaise: a.bucket16To30Paise,
                  color: AppColors.warning,
                ),
                _AgingBucketChip(
                  key: const ValueKey<String>('aging_bucket_over_30'),
                  label: '30+ Days',
                  valuePaise: a.bucketOver30Paise,
                  color: AppColors.danger,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgingBucketChip extends StatelessWidget {
  const _AgingBucketChip({
    required this.label,
    required this.valuePaise,
    required this.color,
    super.key,
  });

  final String label;
  final int valuePaise;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: valuePaise > 0
              ? color.withValues(alpha: 0.35)
              : AppColors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              PaiseFormatter.format(valuePaise),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: valuePaise > 0 ? color : AppColors.textSecondary,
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

class _SupplierPayableCard extends StatelessWidget {
  const _SupplierPayableCard({
    required this.summary,
    required this.onOpenLedger,
    required this.onPay,
  });

  final SupplierPayableSummary summary;
  final VoidCallback onOpenLedger;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = summary.aging;

    return Card(
      key: ValueKey<String>('vendor_card_${summary.supplier.id}'),
      child: InkWell(
        onTap: onOpenLedger,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          summary.supplier.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${summary.entryCount} entries'
                          '${summary.supplier.phone == null ? '' : ' • ${summary.supplier.phone}'}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        PaiseFormatter.format(summary.balancePaise),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: summary.balancePaise > 0
                              ? AppColors.danger
                              : AppColors.primary,
                        ),
                      ),
                      Text(
                        summary.balancePaise == 0 ? 'Settled' : 'Payable Due',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Billed ${PaiseFormatter.format(summary.totalCreditsPaise)} • '
                'Paid ${PaiseFormatter.format(summary.totalPaymentsPaise)}'
                '${summary.totalReturnCreditsPaise > 0 ? ' • Returns ${PaiseFormatter.format(summary.totalReturnCreditsPaise)}' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (summary.balancePaise > 0) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Wrap(
                  spacing: AppTokens.spaceXs,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    if (a.bucket0To7Paise > 0)
                      _MiniBucketPill(
                        label: '0–7d: ${PaiseFormatter.format(a.bucket0To7Paise)}',
                        color: AppColors.primary,
                      ),
                    if (a.bucket8To15Paise > 0)
                      _MiniBucketPill(
                        label: '8–15d: ${PaiseFormatter.format(a.bucket8To15Paise)}',
                        color: AppColors.warning,
                      ),
                    if (a.bucket16To30Paise > 0)
                      _MiniBucketPill(
                        label: '16–30d: ${PaiseFormatter.format(a.bucket16To30Paise)}',
                        color: AppColors.warning,
                      ),
                    if (a.bucketOver30Paise > 0)
                      _MiniBucketPill(
                        label: '30+d: ${PaiseFormatter.format(a.bucketOver30Paise)}',
                        color: AppColors.danger,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppTokens.spaceXs),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    key: ValueKey<String>(
                      'vendor_statement_btn_${summary.supplier.id}',
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        AppTokens.minTouchTarget,
                        AppTokens.minTouchTarget,
                      ),
                    ),
                    onPressed: onOpenLedger,
                    child: const Text('Statement'),
                  ),
                  if (summary.balancePaise > 0) ...<Widget>[
                    const SizedBox(width: AppTokens.spaceXs),
                    FilledButton.tonalIcon(
                      key: ValueKey<String>(
                        'vendor_pay_btn_${summary.supplier.id}',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(
                          AppTokens.minTouchTarget,
                          AppTokens.minTouchTarget,
                        ),
                      ),
                      onPressed: onPay,
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Pay'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBucketPill extends StatelessWidget {
  const _MiniBucketPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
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

class _RecordCreditPurchaseDialog extends ConsumerStatefulWidget {
  const _RecordCreditPurchaseDialog({required this.suppliers});

  final List<SupplierRow> suppliers;

  @override
  ConsumerState<_RecordCreditPurchaseDialog> createState() =>
      _RecordCreditPurchaseDialogState();
}

class _RecordCreditPurchaseDialogState
    extends ConsumerState<_RecordCreditPurchaseDialog> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _invoiceRefCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  late int _selectedSupplierId;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedSupplierId = widget.suppliers.first.id;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _invoiceRefCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amountPaise = PaiseFormatter.parseInput(_amountCtrl.text.trim()) ?? 0;
    if (amountPaise <= 0) {
      setState(() => _errorMessage = 'Enter a positive credit invoice amount.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final actor = ref.read(effectiveStaffActorProvider);
      final entry =
          await ref.read(vendorLedgerRepositoryProvider).recordCreditPurchase(
                RecordCreditPurchaseInput(
                  supplierId: _selectedSupplierId,
                  amountPaise: amountPaise,
                  entryDate: ref.read(appClockProvider).todayBusinessDate(),
                  invoiceRef: _invoiceRefCtrl.text,
                  note: _noteCtrl.text,
                  staffId: actor.id > 0 ? actor.id : null,
                  staffNameSnapshot: actor.name,
                ),
              );
      if (!mounted) return;
      Navigator.of(context).pop(entry);
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('vendor_credit_dialog'),
      padding: EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        12,
        AppTokens.spaceLg,
        AppTokens.spaceLg + bottomInset,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Record Credit Bill',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              DropdownButtonFormField<int>(
                key: const ValueKey<String>('vendor_credit_supplier_dropdown'),
                initialValue: _selectedSupplierId,
                decoration: const InputDecoration(labelText: 'Wholesaler *'),
                items: widget.suppliers.map((SupplierRow s) {
                  return DropdownMenuItem<int>(
                    value: s.id,
                    child: Text(s.name),
                  );
                }).toList(growable: false),
                onChanged: (int? v) {
                  if (v != null) setState(() => _selectedSupplierId = v);
                },
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('vendor_credit_amount_field'),
                controller: _amountCtrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration(
                  labelText: 'Invoice Amount (₹) *',
                  prefixText: '₹ ',
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('vendor_credit_ref_field'),
                controller: _invoiceRefCtrl,
                decoration: const InputDecoration(
                  labelText: 'Wholesaler Invoice #',
                  hintText: 'e.g. INV-8841',
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('vendor_credit_note_field'),
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (Optional)',
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _errorMessage!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceLg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: OutlinedButton(
                        onPressed:
                            _saving ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: FilledButton(
                        key: const ValueKey<String>('vendor_credit_save_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _saving ? null : () => unawaited(_submit()),
                        child: const Text(
                          'Save Credit',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordSupplierPaymentDialog extends ConsumerStatefulWidget {
  const _RecordSupplierPaymentDialog({required this.summary});

  final SupplierPayableSummary summary;

  @override
  ConsumerState<_RecordSupplierPaymentDialog> createState() =>
      _RecordSupplierPaymentDialogState();
}

class _RecordSupplierPaymentDialogState
    extends ConsumerState<_RecordSupplierPaymentDialog> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _refCtrl = TextEditingController();

  VendorPaymentMethod _method = VendorPaymentMethod.cash;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _amountCtrl.text = PaiseFormatter.formatPlain(widget.summary.balancePaise);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amountPaise = PaiseFormatter.parseInput(_amountCtrl.text.trim()) ?? 0;
    if (amountPaise <= 0) {
      setState(() => _errorMessage = 'Enter a positive payment amount.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final actor = ref.read(effectiveStaffActorProvider);
      final entry =
          await ref.read(vendorLedgerRepositoryProvider).recordSupplierPayment(
                RecordSupplierPaymentInput(
                  supplierId: widget.summary.supplier.id,
                  amountPaise: amountPaise,
                  paymentMethod: _method,
                  entryDate: ref.read(appClockProvider).todayBusinessDate(),
                  referenceNo: _refCtrl.text,
                  staffId: actor.id > 0 ? actor.id : null,
                  staffNameSnapshot: actor.name,
                ),
              );
      if (!mounted) return;
      Navigator.of(context).pop(entry);
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('vendor_payment_dialog'),
      padding: EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        12,
        AppTokens.spaceLg,
        AppTokens.spaceLg + bottomInset,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Pay ${widget.summary.supplier.name}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Current Balance: ${PaiseFormatter.format(widget.summary.balancePaise)}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.danger,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: 6,
                children: VendorPaymentMethod.values.map((m) {
                  final selected = _method == m;
                  return ChoiceChip(
                    key: ValueKey<String>('vendor_pay_method_${m.name}'),
                    label: Text(m.displayLabel),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    checkmarkColor: Colors.white,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _method = m),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              TextField(
                key: const ValueKey<String>('vendor_payment_amount_field'),
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration(
                  labelText: 'Payment Amount (₹) *',
                  prefixText: '₹ ',
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
              ),
              const SizedBox(height: AppTokens.spaceSm + 2),
              TextField(
                key: const ValueKey<String>('vendor_payment_ref_field'),
                controller: _refCtrl,
                decoration: const InputDecoration(
                  labelText: 'UTR / Receipt Reference (Optional)',
                ),
              ),
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _errorMessage!,
                  key: const ValueKey<String>('vendor_payment_error'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceLg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: OutlinedButton(
                        onPressed:
                            _saving ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: FilledButton(
                        key: const ValueKey<String>('vendor_payment_save_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _saving ? null : () => unawaited(_submit()),
                        child: const Text(
                          'Record Payment',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SupplierStatementSheet extends ConsumerWidget {
  const _SupplierStatementSheet({
    required this.supplierId,
    required this.onRecordPayment,
  });

  final int supplierId;
  final VoidCallback onRecordPayment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(supplierLedgerDetailProvider(supplierId));

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (BuildContext ctx, ScrollController scrollCtrl) {
        return detailAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object err, StackTrace _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.screenMargin),
              child: Text('Unable to load statement: $err'),
            ),
          ),
          data: (SupplierLedgerDetail detail) {
            final s = detail.summary;
            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(AppTokens.screenMargin),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${s.supplier.name} Statement',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'Balance Due: ${PaiseFormatter.format(s.balancePaise)} • '
                  'Billed ${PaiseFormatter.format(s.totalCreditsPaise)} • '
                  'Paid ${PaiseFormatter.format(s.totalPaymentsPaise)}',
                  style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                for (final entry in detail.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${entry.voucherNo} • ${VendorLedgerEntryType.fromDbValue(entry.entryType).displayLabel}',
                      style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    subtitle: Text(
                      <String>[
                        entry.entryDate,
                        if (entry.invoiceRef != null) 'Ref: ${entry.invoiceRef}',
                        if (entry.note != null) entry.note!,
                      ].join(' • '),
                    ),
                    trailing: Text(
                      entry.signedAmountPaise >= 0
                          ? '+${PaiseFormatter.format(entry.signedAmountPaise)}'
                          : '-${PaiseFormatter.format(-entry.signedAmountPaise)}',
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: entry.signedAmountPaise >= 0
                                ? AppColors.danger
                                : AppColors.primary,
                          ),
                    ),
                  ),
                if (s.balancePaise > 0) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceMd),
                  CounterButton.primaryCta(
                    label: 'Pay Supplier',
                    icon: Icons.payments_outlined,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onRecordPayment();
                    },
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}
