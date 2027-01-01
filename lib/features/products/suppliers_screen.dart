// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/features/products/widgets/supplier_picker_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/import_export/catalog_csv_service.dart';
import 'package:billbench/services/platform/native_file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _supplierLedgerStreamProvider = StreamProvider.autoDispose
    .family<List<SupplierSummary>, String>((Ref ref, String query) {
  return ref
      .watch(purchaseRepositoryProvider)
      .watchSupplierSummaries(searchQuery: query);
});

/// Supplier ledger, restock-list export, and bulk UTF-8 CSV catalog tools (`Phase 74`).
class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _shareLowStockRestockList() async {
    final lowStock = await ref
        .read(productRepositoryProvider)
        .watchLowStockProducts()
        .first;
    final shopName = ref.read(shopProfileProvider).asData?.value?.name;
    final text = StockRepository.formatLowStockShareText(
      lowStock,
      shopName: shopName,
    );
    await ref.read(lowStockShareProvider)(text);
  }

  Future<void> _openCsvModal() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _CatalogCsvSheet(),
    );
  }

  Future<void> _openSupplierHistory(SupplierSummary summary) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SupplierHistorySheet(summary: summary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final suppliersAsync = ref.watch(_supplierLedgerStreamProvider(_searchQuery));

    return AppShell(
      title: l10n.navSuppliersTitle,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('suppliers_vendor_ledger_btn'),
          tooltip: 'Payables & Aging',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.account_balance_outlined, color: AppColors.primary),
          onPressed: () => unawaited(AppRouter.goToVendorLedger(context)),
        ),
        IconButton(
          key: const ValueKey<String>('suppliers_add_btn'),
          tooltip: l10n.supplierAddNewBtn,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.person_add_alt_1, color: AppColors.primary),
          onPressed: () => unawaited(showSupplierPickerSheet(context)),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('suppliers_csv_btn'),
                  label: l10n.suppliersCsvBtn,
                  icon: Icons.upload_file_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => unawaited(_openCsvModal()),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('suppliers_restock_export_btn'),
                  label: l10n.suppliersRestockListBtn,
                  icon: Icons.share_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => unawaited(_shareLowStockRestockList()),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('suppliers_search_input'),
            controller: _searchController,
            decoration: InputDecoration(
              hintText: l10n.supplierSearchHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      icon: const Icon(Icons.clear),
                    ),
            ),
            onChanged: (String value) => setState(() => _searchQuery = value),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Expanded(
            child: suppliersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(
                child: Text(
                  'Could not load suppliers.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              data: (List<SupplierSummary> items) {
                if (items.isEmpty) {
                  return Center(
                    key: const ValueKey<String>('suppliers_empty_view'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: AppColors.cream.withValues(alpha: 0.7),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.local_shipping_outlined,
                            color: AppColors.primary,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        Text(
                          l10n.suppliersEmptyMsg,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppTokens.spaceSm + 2),
                  itemBuilder: (BuildContext context, int index) {
                    final s = items[index];
                    return Material(
                      key: ValueKey<String>('suppliers_card_${s.supplier.id}'),
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: () => unawaited(_openSupplierHistory(s)),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(AppTokens.spaceMd),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.borderSubtle),
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: AppColors.cream.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.local_shipping_outlined,
                                  color: AppColors.primary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      s.supplier.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primary,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${s.purchaseCount} purchases'
                                      '${s.supplier.phone == null ? '' : ' • ${s.supplier.phone}'}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: AppColors.textSecondary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                PaiseFormatter.format(s.totalSpendPaise),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textPrimary,
                                      fontFeatures: const <FontFeature>[
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          ),
                        ),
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

class _SupplierHistorySheet extends ConsumerWidget {
  const _SupplierHistorySheet({required this.summary});

  final SupplierSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyStream = ref
        .watch(purchaseRepositoryProvider)
        .watchPurchasesBySupplier(summary.supplier.id);
    return Padding(
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              summary.supplier.name,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Total Spend: ${PaiseFormatter.format(summary.totalSpendPaise)} • ${summary.purchaseCount} batches',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const Divider(height: AppTokens.spaceLg),
            Flexible(
              child: StreamBuilder<List<PurchaseEntryDetail>>(
                stream: historyStream,
                builder: (
                  BuildContext context,
                  AsyncSnapshot<List<PurchaseEntryDetail>> snapshot,
                ) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final items = snapshot.data!;
                  if (items.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppTokens.spaceLg),
                      child: Center(child: Text('No purchase entries recorded.')),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppTokens.spaceSm),
                    itemBuilder: (BuildContext context, int index) {
                      final entry = items[index];
                      final unit = ProductUnit.fromDbValue(entry.productUnit);
                      return Container(
                        padding: const EdgeInsets.all(AppTokens.spaceSm),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusSm),
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    entry.productName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${QuantityFormatter.format(entry.entry.qty, unit)} @ ${PaiseFormatter.format(entry.entry.costPaise)}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              PaiseFormatter.format(entry.lineCostPaise),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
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
      ),
    );
  }
}

class _CatalogCsvSheet extends ConsumerStatefulWidget {
  const _CatalogCsvSheet();

  @override
  ConsumerState<_CatalogCsvSheet> createState() => _CatalogCsvSheetState();
}

class _CatalogCsvSheetState extends ConsumerState<_CatalogCsvSheet> {
  final TextEditingController _csvController = TextEditingController();
  bool _busy = false;
  String? _statusMessage;
  List<CsvRowError> _errors = const <CsvRowError>[];

  @override
  void dispose() {
    _csvController.dispose();
    super.dispose();
  }

  Future<void> _exportCsv() async {
    setState(() {
      _busy = true;
      _errors = const <CsvRowError>[];
      _statusMessage = null;
    });
    final csv = await ref.read(catalogCsvServiceProvider).exportCatalog();
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _csvController.text = csv;
      _statusMessage = context.l10n.csvExportCopiedMsg;
    });
  }

  Future<void> _pickCsvFile() async {
    try {
      final picked = await NativeFilePicker.pickFile();
      if (picked == null || !mounted) return;
      final content = await picked.file.readAsString();
      if (!mounted) return;
      setState(() {
        _csvController.text = content;
        _errors = const <CsvRowError>[];
        _statusMessage = 'Loaded ${picked.displayName}. Tap Import to apply.';
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'File picker unavailable on this platform — paste CSV text below.';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not load CSV file: $err';
      });
    }
  }

  Future<void> _importCsv() async {
    setState(() {
      _busy = true;
      _errors = const <CsvRowError>[];
      _statusMessage = null;
    });
    final result = await ref
        .read(catalogCsvServiceProvider)
        .importCatalog(_csvController.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _errors = result.errors;
      _statusMessage = result.isSuccess
          ? context.l10n.csvImportSuccessMsg(result.importedCount)
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        AppTokens.screenMargin + bottomInset,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.suppliersCsvBtn,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('csv_pick_file_btn'),
                  onPressed: _busy ? null : () => unawaited(_pickCsvFile()),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Pick .csv File'),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('csv_text_input'),
              controller: _csvController,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText:
                    'name,local_name,unit,price_rupees,cost_rupees,barcode,stock_qty,low_stock_qty,active',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (_statusMessage != null)
              Text(
                _statusMessage!,
                key: const ValueKey<String>('csv_status_msg'),
                style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (_errors.isNotEmpty)
              Container(
                key: const ValueKey<String>('csv_errors_banner'),
                padding: const EdgeInsets.all(AppTokens.spaceSm),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  border: Border.all(color: AppColors.dangerBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _errors
                      .take(5)
                      .map(
                        (CsvRowError e) => Text(
                          e.toString(),
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: <Widget>[
                Expanded(
                  child: CounterButton(
                    key: const ValueKey<String>('csv_export_btn'),
                    label: l10n.csvExportBtn,
                    icon: Icons.copy_all_outlined,
                    variant: CounterButtonVariant.secondary,
                    onPressed: _busy ? null : () => unawaited(_exportCsv()),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: CounterButton(
                    key: const ValueKey<String>('csv_import_btn'),
                    label: l10n.csvImportBtn,
                    icon: Icons.download_done_outlined,
                    isLoading: _busy,
                    onPressed: _busy ? null : () => unawaited(_importCsv()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
