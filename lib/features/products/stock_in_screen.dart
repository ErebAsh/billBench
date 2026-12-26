// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/features/products/product_form_screen.dart';
import 'package:billbench/features/products/widgets/supplier_picker_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _stockInProductSearchProvider = StreamProvider.autoDispose
    .family<List<ProductRow>, String>((Ref ref, String query) {
  return ref
      .watch(productRepositoryProvider)
      .watchSearchProducts(query, activeOnly: true, limit: 8);
});

/// Fast scan-to-restock screen supporting barcode lookup, supplier selection,
/// integer-paise purchase cost, optional expiry date, and atomic stock updates (`Phase 71`).
class StockInScreen extends ConsumerStatefulWidget {
  const StockInScreen({
    this.initialProductId,
    super.key,
  });

  final int? initialProductId;

  @override
  ConsumerState<StockInScreen> createState() => _StockInScreenState();
}

class _StockInScreenState extends ConsumerState<StockInScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController(text: '1');
  final TextEditingController _costController = TextEditingController();
  final TextEditingController _expiryController = TextEditingController();

  ProductRow? _selectedProduct;
  SupplierRow? _selectedSupplier;
  String _searchQuery = '';
  String? _unknownBarcode;
  String? _errorMessage;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initialId = widget.initialProductId;
    if (initialId != null) {
      unawaited(_loadInitialProduct(initialId));
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _qtyController.dispose();
    _costController.dispose();
    _expiryController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialProduct(int productId) async {
    final product = await ref.read(productRepositoryProvider).getById(productId);
    if (!mounted || product == null) return;
    _selectProduct(product);
  }

  void _selectProduct(ProductRow product) {
    setState(() {
      _selectedProduct = product;
      _unknownBarcode = null;
      _errorMessage = null;
      _searchQuery = '';
      _searchController.clear();
      _qtyController.text = '1';
      _costController.text = product.costPaise != null
          ? PaiseFormatter.formatPlain(product.costPaise!)
          : '';
    });
  }

  Future<void> _scanBarcode() async {
    final scanned = await ref.read(productBarcodeScannerProvider)(context);
    if (!mounted || scanned == null) return;
    final cleanCode = scanned.trim();
    if (cleanCode.isEmpty) return;

    final match = await ref
        .read(productRepositoryProvider)
        .findByBarcode(cleanCode, activeOnly: true);
    if (!mounted) return;

    if (match != null) {
      _selectProduct(match);
      return;
    }

    setState(() {
      _unknownBarcode = cleanCode;
      _errorMessage = null;
    });
  }

  Future<void> _createProductForUnknownBarcode(String barcode) async {
    final created = await AppRouter.goToProductForm<ProductRow>(
      context,
      args: ProductFormArgs(prefilledBarcode: barcode),
    );
    if (!mounted || created == null) return;
    _selectProduct(created);
  }

  Future<void> _pickSupplier() async {
    final result = await showSupplierPickerSheet(
      context,
      selectedSupplierId: _selectedSupplier?.id,
    );
    if (!mounted || result == null) return;
    setState(() {
      _selectedSupplier = result.supplier;
    });
  }

  Future<void> _pickExpiryDate() async {
    final clockNow = ref.read(appClockProvider).now();
    final initial = _tryParseDate(_expiryController.text) ?? clockNow;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: clockNow.subtract(const Duration(days: 365)),
      lastDate: clockNow.add(const Duration(days: 3650)),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _expiryController.text = AppDates.formatBusinessDate(picked);
      _errorMessage = null;
    });
  }

  DateTime? _tryParseDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final normalized = PurchaseRepository.normalizeExpiryDate(trimmed);
      if (normalized == null) return null;
      return DateTime.parse(normalized);
    } on ValidationFailure {
      return null;
    }
  }

  void _bumpQty(int deltaMajor, ProductUnit unit) {
    final currentText = _qtyController.text.trim();
    if (unit == ProductUnit.piece) {
      final current = int.tryParse(currentText) ?? 0;
      _qtyController.text = '${current + deltaMajor}';
    } else {
      final base = QuantityFormatter.parseToBaseUnit(currentText, unit: unit) ?? 0;
      final nextBase = base + (deltaMajor * 1000);
      final whole = nextBase ~/ 1000;
      final rem = nextBase % 1000;
      if (rem == 0) {
        _qtyController.text = '$whole';
      } else {
        final frac = rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
        _qtyController.text = '$whole.$frac';
      }
    }
    setState(() => _errorMessage = null);
  }

  Future<void> _submitStockIn() async {
    final product = _selectedProduct;
    if (product == null) return;

    final unit = ProductUnit.fromDbValue(product.unit);
    final qty = QuantityFormatter.parseToBaseUnit(
      _qtyController.text,
      unit: unit,
    );
    final costPaise = PaiseFormatter.parseInput(_costController.text);

    if (qty == null || qty <= 0) {
      setState(() => _errorMessage = 'Enter a valid quantity greater than zero.');
      return;
    }
    if (costPaise == null || costPaise < 0) {
      setState(() => _errorMessage = 'Enter a valid non-negative cost price.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final result = await ref.read(purchaseRepositoryProvider).recordPurchase(
            PurchaseInput(
              productId: product.id,
              supplierId: _selectedSupplier?.id,
              qty: qty,
              costPaise: costPaise,
              expiryDate: _expiryController.text,
            ),
          );
      if (!mounted) return;

      final l10n = context.l10n;
      final addedFormatted = QuantityFormatter.format(qty, unit);
      final newStockFormatted =
          QuantityFormatter.format(result.updatedProduct.stockQty, unit);

      setState(() {
        _isSaving = false;
        _selectedProduct = result.updatedProduct;
        _qtyController.text = '1';
        _expiryController.clear();
        _costController.text = PaiseFormatter.formatPlain(costPaise);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.stockInSuccessMsg(
              addedFormatted,
              result.updatedProduct.name,
              newStockFormatted,
            ),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Could not save stock-in entry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final trimmedQuery = _searchQuery.trim();
    final searchAsync = trimmedQuery.isEmpty
        ? null
        : ref.watch(_stockInProductSearchProvider(trimmedQuery));
    final recentAsync = ref.watch(recentPurchasesProvider);

    return AppShell(
      title: l10n.navStockInTitle,
      body: ListView(
        children: [
          _buildLookupBar(context, l10n),
          if (searchAsync != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            _buildSearchDropdown(context, searchAsync),
          ],
          if (_unknownBarcode != null) ...[
            const SizedBox(height: AppTokens.spaceMd),
            _buildUnknownBarcodeBanner(context, _unknownBarcode!),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              key: const ValueKey<String>('stock_in_error_banner'),
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Text(
                _errorMessage!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          if (_selectedProduct != null)
            _buildStockInForm(context, _selectedProduct!)
          else
            _buildSelectPromptCard(context),
          const SizedBox(height: AppTokens.spaceLg),
          _buildRecentSection(context, recentAsync),
        ],
      ),
      bottomNavigationBar: _selectedProduct == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.screenMargin),
                child: SizedBox(
                  height: AppTokens.primaryCtaHeight,
                  child: CounterButton(
                    key: const ValueKey<String>('stock_in_save_btn'),
                    label: l10n.stockInSaveBtn,
                    icon: Icons.inventory_2_outlined,
                    isLoading: _isSaving,
                    onPressed: _isSaving ? null : _submitStockIn,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildLookupBar(BuildContext context, AppLocalizations l10n) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey<String>('stock_in_search_input'),
            controller: _searchController,
            decoration: InputDecoration(
              hintText: l10n.stockInSearchHint,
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
            onChanged: (String value) {
              setState(() {
                _searchQuery = value;
                _unknownBarcode = null;
              });
            },
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        CounterButton(
          key: const ValueKey<String>('stock_in_scan_btn'),
          label: l10n.stockInScanBarcodeBtn,
          icon: Icons.qr_code_scanner,
          variant: CounterButtonVariant.secondary,
          onPressed: _scanBarcode,
        ),
      ],
    );
  }

  Widget _buildSearchDropdown(
    BuildContext context,
    AsyncValue<List<ProductRow>> searchAsync,
  ) {
    return searchAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(AppTokens.spaceSm),
        child: LinearProgressIndicator(),
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (List<ProductRow> matches) {
        if (matches.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Text(
              'No matching catalog item found.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: matches.map((ProductRow item) {
              final unit = ProductUnit.fromDbValue(item.unit);
              return InkWell(
                key: ValueKey<String>('stock_in_search_item_${item.id}'),
                onTap: () => _selectProduct(item),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceMd,
                    vertical: AppTokens.spaceSm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      Text(
                        QuantityFormatter.format(item.stockQty, unit),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        );
      },
    );
  }

  Widget _buildUnknownBarcodeBanner(BuildContext context, String barcode) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey<String>('stock_in_unknown_barcode_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.qr_code_2, color: AppColors.warning),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Text(
              l10n.stockInUnknownBarcode(barcode),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          CounterButton(
            key: const ValueKey<String>('stock_in_create_product_btn'),
            label: l10n.stockInCreateProductBtn,
            icon: Icons.add,
            variant: CounterButtonVariant.secondary,
            onPressed: () => unawaited(_createProductForUnknownBarcode(barcode)),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectPromptCard(BuildContext context) {
    return Container(
      key: const ValueKey<String>('stock_in_empty_prompt'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.qr_code_scanner,
            size: 40,
            color: AppColors.primary,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            'Scan a barcode or search a product above to restock.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildStockInForm(BuildContext context, ProductRow product) {
    final l10n = context.l10n;
    final unit = ProductUnit.fromDbValue(product.unit);
    final parsedCost = PaiseFormatter.parseInput(_costController.text);
    final marginPaise =
        parsedCost == null ? null : (product.pricePaise - parsedCost);

    return Container(
      key: const ValueKey<String>('stock_in_form_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      key: const ValueKey<String>('stock_in_selected_name'),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      'In stock: ${QuantityFormatter.format(product.stockQty, unit)} • Sell: ${PaiseFormatter.format(product.pricePaise)}',
                      key: const ValueKey<String>('stock_in_selected_meta'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Change item',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: () {
                  setState(() {
                    _selectedProduct = null;
                    _errorMessage = null;
                  });
                },
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('stock_in_qty_input'),
            controller: _qtyController,
            keyboardType: TextInputType.numberWithOptions(
              decimal: unit != ProductUnit.piece,
            ),
            decoration: InputDecoration(
              labelText: l10n.stockInQtyLabel(unit.shortLabel),
            ),
            onChanged: (_) => setState(() => _errorMessage = null),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            children: <int>[1, 5, 10].map((int delta) {
              return ActionChip(
                label: Text('+$delta ${unit.shortLabel}'),
                onPressed: () => _bumpQty(delta, unit),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('stock_in_cost_input'),
            controller: _costController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.stockInCostLabel,
              helperText: marginPaise == null
                  ? null
                  : 'Est. unit margin: ${PaiseFormatter.format(marginPaise)}',
            ),
            onChanged: (_) => setState(() => _errorMessage = null),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          InkWell(
            key: const ValueKey<String>('stock_in_supplier_btn'),
            onTap: _pickSupplier,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppTokens.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd,
                vertical: AppTokens.spaceSm,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_shipping_outlined,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.stockInSupplierLabel,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                        ),
                        Text(
                          _selectedSupplier?.name ?? l10n.stockInNoSupplier,
                          key: const ValueKey<String>('stock_in_supplier_value'),
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (_selectedSupplier != null)
                    IconButton(
                      tooltip: 'Clear supplier',
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.minTouchTarget,
                        minHeight: AppTokens.minTouchTarget,
                      ),
                      onPressed: () => setState(() => _selectedSupplier = null),
                      icon: const Icon(Icons.clear),
                    )
                  else
                    const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('stock_in_expiry_input'),
                  controller: _expiryController,
                  decoration: InputDecoration(
                    labelText: l10n.stockInExpiryLabel,
                    suffixIcon: _expiryController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear date',
                            onPressed: () => setState(() {
                              _expiryController.clear();
                              _errorMessage = null;
                            }),
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                  onChanged: (_) => setState(() => _errorMessage = null),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('stock_in_pick_date_btn'),
                label: l10n.stockInPickDate,
                icon: Icons.calendar_today_outlined,
                variant: CounterButtonVariant.secondary,
                onPressed: _pickExpiryDate,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecentSection(
    BuildContext context,
    AsyncValue<List<PurchaseEntryDetail>> recentAsync,
  ) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.stockInRecentHeader,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
        ),
        const SizedBox(height: AppTokens.spaceSm),
        recentAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Text(
            'Could not load recent stock-in history.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          data: (List<PurchaseEntryDetail> items) {
            if (items.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
                child: Text(
                  l10n.stockInNoRecent,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              );
            }

            return Column(
              children: items.take(8).map((PurchaseEntryDetail detail) {
                final unit = ProductUnit.fromDbValue(detail.productUnit);
                final qtyStr = QuantityFormatter.format(detail.entry.qty, unit);
                final costStr = PaiseFormatter.format(detail.entry.costPaise);
                final metaParts = <String>[
                  '$qtyStr @ $costStr',
                  if (detail.supplierName != null) detail.supplierName!,
                  if (detail.entry.expiryDate != null)
                    'Exp ${detail.entry.expiryDate}',
                ];
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                  child: Container(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                detail.productName,
                                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(height: AppTokens.spaceXs),
                              Text(
                                metaParts.join(' • '),
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          PaiseFormatter.format(detail.lineCostPaise),
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}
