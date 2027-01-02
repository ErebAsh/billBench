// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:billbench/features/billing/widgets/scanner_viewport.dart';
import 'package:billbench/features/products/price_history_sheet.dart';
import 'package:billbench/features/products/widgets/alias_editor_sheet.dart';
import 'package:billbench/features/products/widgets/price_tiers_sheet.dart';
import 'package:billbench/services/media/local_image_service.dart';
import 'package:billbench/services/platform/native_file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ProductBarcodeScanner = Future<String?> Function(BuildContext context);
typedef ProductImagePicker = Future<Uint8List?> Function(BuildContext context);

/// Injectable inline barcode scanner seam (`F3`), overridden in widget tests.
final productBarcodeScannerProvider = Provider<ProductBarcodeScanner>(
  (Ref ref) => _openMobileScannerSheet,
);

/// Injectable product image source seam (`F2`), overridden in widget tests.
final productImagePickerProvider = Provider<ProductImagePicker>(
  (Ref ref) => _pickProductImage,
);

final _formAliasesProvider = StreamProvider.autoDispose
    .family<List<ProductAliasRow>, int>((Ref ref, int productId) {
  return ref.watch(productRepositoryProvider).watchAliasesForProduct(productId);
});

/// Create / edit catalog product form (`F2`, `F3`, `U1`).
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    this.productId,
    this.prefilledBarcode,
    this.prefilledName,
    super.key,
  });

  final int? productId;
  final String? prefilledBarcode;
  final String? prefilledName;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _localNameController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _costController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _stockController =
      TextEditingController(text: '0');
  final TextEditingController _lowStockController =
      TextEditingController(text: '0');

  ProductUnit _unit = ProductUnit.kg;
  bool _active = true;
  String? _imagePath;
  String? _initialImagePath;
  List<PendingProductAlias> _pendingAliases = const <PendingProductAlias>[];

  bool _isLoading = false;
  bool _isSaving = false;
  bool _productMissing = false;
  String? _errorMessage;
  int? _conflictingProductId;

  bool get _isEditMode => widget.productId != null;

  @override
  void initState() {
    super.initState();
    final prefilledBarcode = widget.prefilledBarcode?.trim();
    if (prefilledBarcode != null && prefilledBarcode.isNotEmpty) {
      _barcodeController.text = prefilledBarcode;
    }
    final prefilledName = widget.prefilledName?.trim();
    if (prefilledName != null && prefilledName.isNotEmpty) {
      _nameController.text = prefilledName;
    }
    if (_isEditMode) {
      unawaited(_loadExistingProduct());
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _localNameController.dispose();
    _priceController.dispose();
    _costController.dispose();
    _barcodeController.dispose();
    _stockController.dispose();
    _lowStockController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingProduct() async {
    setState(() => _isLoading = true);
    try {
      final row =
          await ref.read(productRepositoryProvider).getById(widget.productId!);
      if (!mounted) return;
      if (row == null) {
        setState(() {
          _isLoading = false;
          _productMissing = true;
        });
        return;
      }

      final unit = ProductUnit.fromDbValue(row.unit);
      setState(() {
        _nameController.text = row.name;
        _localNameController.text = row.localName ?? '';
        _unit = unit;
        _priceController.text = PaiseFormatter.formatPlain(row.pricePaise);
        _costController.text = row.costPaise == null
            ? ''
            : PaiseFormatter.formatPlain(row.costPaise!);
        _barcodeController.text = row.barcode ?? '';
        _stockController.text = _formatEditableQuantity(row.stockQty, unit);
        _lowStockController.text =
            _formatEditableQuantity(row.lowStockQty, unit);
        _imagePath = row.imagePath;
        _initialImagePath = row.imagePath;
        _active = row.active;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load product details.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEditMode ? 'Edit Product' : 'Add Product';

    if (_isLoading) {
      return AppShell(
        title: title,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_productMissing) {
      return AppShell(
        title: title,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Product was not found.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton(
                label: 'Go Back',
                variant: CounterButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    final staffActor = ref.watch(effectiveStaffActorProvider);
    final canViewCost =
        RbacPolicy.canPerform(staffActor, StaffAction.viewCost).allowed;
    final canEditPrices =
        RbacPolicy.canPerform(staffActor, StaffAction.editPrices).allowed;

    final aliases = _isEditMode
        ? (ref.watch(_formAliasesProvider(widget.productId!)).asData?.value ??
                const <ProductAliasRow>[])
            .map(
              (ProductAliasRow r) => PendingProductAlias(
                alias: r.alias,
                language: r.language,
              ),
            )
            .toList(growable: false)
        : _pendingAliases;

    return AppShell(
      title: title,
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('product_form_save_btn'),
        label: 'Save Item',
        icon: Icons.check,
        isLoading: _isSaving,
        onPressed: () => unawaited(_handleSave()),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                _ErrorBanner(
                  message: _errorMessage!,
                  conflictingProductId: _conflictingProductId,
                  onOpenExisting: _conflictingProductId == null
                      ? null
                      : () => _openConflictingProduct(_conflictingProductId!),
                ),
                const SizedBox(height: AppTokens.spaceMd),
              ],
              _buildPhotoSection(),
              const SizedBox(height: AppTokens.spaceMd),

              // Section 1: Basic Item Details
              _FormSectionCard(
                title: 'Basic Details',
                icon: Icons.inventory_2_outlined,
                children: [
                  TextFormField(
                    key: const ValueKey<String>('product_name_field'),
                    controller: _nameController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Item Name *',
                      hintText: 'e.g. Sugar',
                    ),
                    validator: (String? value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Product name is required.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  TextFormField(
                    key: const ValueKey<String>('product_local_name_field'),
                    controller: _localNameController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Local Name (Hindi / Regional)',
                      hintText: 'e.g. चीनी',
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Text(
                    'Unit *',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  _buildUnitSelector(),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),

              // Section 2: Pricing & Margin
              _FormSectionCard(
                title: 'Pricing & Margin',
                icon: Icons.currency_rupee_rounded,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey<String>('product_price_field'),
                          controller: _priceController,
                          readOnly: _isEditMode && !canEditPrices,
                          enabled: !_isEditMode || canEditPrices,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                          decoration: InputDecoration(
                            labelText: 'Sell Price (₹/${_unit.shortLabel}) *',
                            hintText: 'e.g. 44.00',
                            prefixText: '₹ ',
                            helperText: (_isEditMode && !canEditPrices)
                                ? 'Locked (${staffActor.role.displayLabel})'
                                : null,
                          ),
                          onChanged: (_) => setState(() {}),
                          validator: (String? value) {
                            final parsed =
                                PaiseFormatter.parseInput(value ?? '');
                            if (parsed == null || parsed < 0) {
                              return 'Enter a valid non-negative rupee amount.';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      if (canViewCost)
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey<String>('product_cost_field'),
                            controller: _costController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: TextInputAction.next,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            decoration: InputDecoration(
                              labelText: 'Cost (₹/${_unit.shortLabel}, Opt.)',
                              hintText: 'e.g. 38.00',
                              prefixText: '₹ ',
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: (String? value) {
                              final trimmed = (value ?? '').trim();
                              if (trimmed.isEmpty) return null;
                              final parsed = PaiseFormatter.parseInput(trimmed);
                              if (parsed == null || parsed < 0) {
                                return 'Enter a valid non-negative cost amount.';
                              }
                              return null;
                            },
                          ),
                        )
                      else
                        Expanded(
                          child: Container(
                            key: const ValueKey<String>(
                              'product_cost_hidden_notice',
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTokens.spaceSm,
                              vertical: AppTokens.spaceMd,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: AppColors.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.visibility_off_outlined,
                                  size: 16,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Cost hidden (${staffActor.role.displayLabel})',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (canViewCost) ..._buildMarginGuardBannerSection(context),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),

              // Section 3: Stock & Barcode
              _FormSectionCard(
                title: 'Stock & Barcode',
                icon: Icons.qr_code_2_outlined,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey<String>('product_barcode_field'),
                          controller: _barcodeController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Barcode (Optional)',
                            hintText: 'EAN / UPC / Code 128',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      SizedBox(
                        height: 54,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey<String>(
                            'product_scan_barcode_btn',
                          ),
                          onPressed: () => unawaited(_scanBarcode()),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.cream,
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_scanner, size: 19),
                          label: const Text(
                            'Scan',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey<String>('product_stock_field'),
                          controller: _stockController,
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: _unit != ProductUnit.piece,
                          ),
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                          decoration: InputDecoration(
                            labelText: _isEditMode
                                ? 'Stock (${_unit.shortLabel})'
                                : 'Opening Stock (${_unit.shortLabel})',
                          ),
                          validator: (String? value) =>
                              _validateQuantity(value, fieldLabel: 'stock'),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      Expanded(
                        child: TextFormField(
                          key: const ValueKey<String>(
                            'product_low_stock_field',
                          ),
                          controller: _lowStockController,
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: _unit != ProductUnit.piece,
                          ),
                          textInputAction: TextInputAction.done,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                          decoration: InputDecoration(
                            labelText: 'Low Limit (${_unit.shortLabel})',
                          ),
                          validator: (String? value) => _validateQuantity(
                            value,
                            fieldLabel: 'low limit',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),

              _buildAliasesSection(aliases),

              if (_isEditMode) ...[
                const SizedBox(height: AppTokens.spaceMd),
                // Grouped quick tools card
                Material(
                  color: AppColors.surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppColors.borderSubtle),
                  ),
                  child: Column(
                    children: [
                      _FormActionRow(
                        key: const ValueKey<String>(
                          'product_form_price_tiers_btn',
                        ),
                        icon: Icons.layers_outlined,
                        title: 'Wholesale & Quantity Price Tiers',
                        subtitle: 'Set bulk discounts per pack or weight',
                        onTap: _isSaving
                            ? null
                            : () => unawaited(
                                  showPriceTiersSheet(
                                    context,
                                    productId: widget.productId!,
                                    productName:
                                        _nameController.text.trim().isEmpty
                                            ? 'Item'
                                            : _nameController.text.trim(),
                                    unit: _unit,
                                    retailPricePaise: PaiseFormatter.parseInput(
                                          _priceController.text.trim(),
                                        ) ??
                                        0,
                                  ),
                                ),
                      ),
                      const Divider(
                        height: 1,
                        indent: 62,
                        color: AppColors.borderSubtle,
                      ),
                      _FormActionRow(
                        key: const ValueKey<String>(
                          'product_form_price_history_btn',
                        ),
                        icon: Icons.history_rounded,
                        title: 'Price History',
                        subtitle: 'Audit past sell & cost changes',
                        onTap: _isSaving
                            ? null
                            : () => unawaited(
                                  showPriceHistorySheet(
                                    context,
                                    productId: widget.productId!,
                                    productName:
                                        _nameController.text.trim().isEmpty
                                            ? 'Item'
                                            : _nameController.text.trim(),
                                    unit: _unit,
                                    currentPricePaise:
                                        PaiseFormatter.parseInput(
                                              _priceController.text.trim(),
                                            ) ??
                                            0,
                                    currentCostPaise: _parseOptionalCostPaise(),
                                  ),
                                ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                SizedBox(
                  height: AppTokens.minTouchTarget + 4,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>(
                      'product_form_toggle_active_btn',
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => setState(() => _active = !_active),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          _active ? AppColors.danger : AppColors.primary,
                      backgroundColor: _active
                          ? AppColors.dangerSoft.withValues(alpha: 0.45)
                          : AppColors.cream.withValues(alpha: 0.55),
                      side: BorderSide(
                        color: _active
                            ? AppColors.dangerBorder
                            : AppColors.primaryBorder,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: Icon(
                      _active
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 19,
                    ),
                    label: Text(
                      _active ? 'Deactivate Product' : 'Reactivate Product',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoSection() {
    final trimmed = _imagePath?.trim();
    final hasFile =
        trimmed != null && trimmed.isNotEmpty && File(trimmed).existsSync();

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: hasFile
                  ? AppColors.surfaceMuted
                  : AppColors.cream.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasFile
                    ? AppColors.borderSubtle
                    : AppColors.primaryBorder,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: hasFile
                ? Image.file(
                    File(trimmed),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.inventory_2_outlined,
                      color: AppColors.textSecondary,
                      size: 28,
                    ),
                  )
                : const Icon(
                    Icons.add_photo_alternate_outlined,
                    color: AppColors.secondary,
                    size: 30,
                  ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasFile ? 'Product Photo' : 'Add Product Photo',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Shown on billing tiles & low stock list.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: [
                    CounterButton(
                      key: const ValueKey<String>('product_photo_btn'),
                      label: _imagePath == null ? 'Add Photo' : 'Change Photo',
                      icon: Icons.photo_camera_outlined,
                      variant: CounterButtonVariant.secondary,
                      onPressed: () => unawaited(_pickPhoto()),
                    ),
                    if (_imagePath != null)
                      CounterButton(
                        key: const ValueKey<String>('product_photo_remove_btn'),
                        label: 'Remove',
                        variant: CounterButtonVariant.tonal,
                        onPressed: () => setState(() => _imagePath = null),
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

  Widget _buildUnitSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: <ProductUnit>[
          ProductUnit.kg,
          ProductUnit.litre,
          ProductUnit.piece,
        ].map((ProductUnit unit) {
          final selected = _unit == unit;
          return Expanded(
            child: Material(
              color: selected ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: ValueKey<String>('product_unit_${unit.dbValue}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _unit = unit),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (selected) ...[
                        const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        unit.dbValue.toUpperCase(),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildAliasesSection(List<PendingProductAlias> aliases) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.record_voice_over_outlined,
                  color: AppColors.primary,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Voice Aliases (${aliases.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
              ),
              CounterButton(
                key: const ValueKey<String>('product_manage_aliases_btn'),
                label: 'Manage',
                icon: Icons.edit_outlined,
                variant: CounterButtonVariant.secondary,
                onPressed: () => unawaited(_openAliasEditor()),
              ),
            ],
          ),
          if (aliases.isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: aliases
                  .map(
                    (PendingProductAlias a) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                      ),
                      child: Text(
                        '${a.alias} (${a.language})',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
          ] else ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Optional spoken nicknames for Hindi/English voice billing.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  String? _validateQuantity(String? raw, {required String fieldLabel}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) {
      return 'Enter $fieldLabel (0 or more).';
    }
    final parsed = QuantityFormatter.parseToBaseUnit(trimmed, unit: _unit);
    if (parsed == null || parsed < 0) {
      return _unit == ProductUnit.piece
          ? 'Enter a whole number for piece $fieldLabel.'
          : 'Enter a valid non-negative ${_unit.shortLabel} value (up to 3 decimals).';
    }
    return null;
  }

  static String _formatEditableQuantity(int baseQty, ProductUnit unit) {
    if (unit == ProductUnit.piece) {
      return '$baseQty';
    }
    final major = baseQty ~/ 1000;
    final rem = baseQty % 1000;
    if (rem == 0) {
      return '$major';
    }
    final frac =
        rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '$major.$frac';
  }

  Future<void> _scanBarcode() async {
    final scanner = ref.read(productBarcodeScannerProvider);
    final scanned = await scanner(context);
    if (!mounted || scanned == null) return;

    final cleaned = scanned.trim();
    if (cleaned.isNotEmpty) {
      setState(() {
        _barcodeController.text = cleaned;
        _errorMessage = null;
        _conflictingProductId = null;
      });
    }
  }

  Future<void> _pickPhoto() async {
    final picker = ref.read(productImagePickerProvider);
    final bytes = await picker(context);
    if (!mounted || bytes == null) return;

    try {
      final imageService = ref.read(localImageServiceProvider);
      final savedPath = await imageService.saveProductThumbnailBytes(bytes);
      if (!mounted) return;
      final previousUnsavedPath =
          _imagePath != _initialImagePath ? _imagePath : null;
      setState(() {
        _imagePath = savedPath;
        _errorMessage = null;
      });
      if (previousUnsavedPath != null) {
        await imageService.deleteThumbnailIfOwned(previousUnsavedPath);
      }
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() => _errorMessage = failure.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Could not save selected product image.');
    }
  }

  Future<void> _openAliasEditor() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext _) {
        return AliasEditorSheet(
          productId: widget.productId,
          pendingAliases: _pendingAliases,
          onPendingChanged: (List<PendingProductAlias> updated) {
            if (!mounted) return;
            setState(() => _pendingAliases = updated);
          },
        );
      },
    );
  }

  Future<void> _handleSave() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final staffActor = ref.read(effectiveStaffActorProvider);
    final canViewCost =
        RbacPolicy.canPerform(staffActor, StaffAction.viewCost).allowed;
    final pricePaise = PaiseFormatter.parseInput(_priceController.text);
    final costPaise = canViewCost ? _parseOptionalCostPaise() : null;
    final stockQty = QuantityFormatter.parseToBaseUnit(
      _stockController.text,
      unit: _unit,
    );
    final lowStockQty = QuantityFormatter.parseToBaseUnit(
      _lowStockController.text,
      unit: _unit,
    );

    if (pricePaise == null || stockQty == null || lowStockQty == null) {
      setState(() => _errorMessage = 'Please check numeric inputs and try again.');
      return;
    }

    String? priceChangeReason;
    if (canViewCost) {
      final marginEval = MarginGuard.evaluate(
        sellingPaise: pricePaise,
        costPaise: costPaise,
      );
      if (marginEval.isBelowCost) {
        final decision = await _confirmBelowCostSave(marginEval);
        if (!mounted || !decision.confirmed) return;
        priceChangeReason = decision.reason;
      }
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
      _conflictingProductId = null;
    });

    final repo = ref.read(productRepositoryProvider);
    try {
      final saved = await repo.upsertProduct(
        ProductUpsertInput(
          id: widget.productId,
          name: _nameController.text,
          localName: _localNameController.text,
          unit: _unit,
          pricePaise: pricePaise,
          costPaise: costPaise,
          clearCostPaise: _isEditMode && canViewCost && costPaise == null,
          barcode: _barcodeController.text,
          stockQty: stockQty,
          lowStockQty: lowStockQty,
          imagePath: _imagePath,
          active: _active,
          priceChangeReason: priceChangeReason,
        ),
      );

      if (!_isEditMode && _pendingAliases.isNotEmpty) {
        for (final alias in _pendingAliases) {
          await repo.addAlias(
            productId: saved.id,
            alias: alias.alias,
            language: alias.language,
          );
        }
      }

      if (_initialImagePath != null && _initialImagePath != _imagePath) {
        await ref
            .read(localImageServiceProvider)
            .deleteThumbnailIfOwned(_initialImagePath);
      }

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on DuplicateBarcodeFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = failure.message;
        _conflictingProductId = failure.existingProductId;
      });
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
        _errorMessage = 'Could not save product. Please try again.';
      });
    }
  }

  void _openConflictingProduct(int existingProductId) {
    unawaited(
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.productForm,
        arguments: ProductFormArgs(productId: existingProductId),
      ),
    );
  }

  int? _parseOptionalCostPaise() {
    final trimmed = _costController.text.trim();
    if (trimmed.isEmpty) return null;
    return PaiseFormatter.parseInput(trimmed);
  }

  List<Widget> _buildMarginGuardBannerSection(BuildContext context) {
    final sellingPaise = PaiseFormatter.parseInput(_priceController.text);
    final costPaise = _parseOptionalCostPaise();
    if (sellingPaise == null || costPaise == null) {
      return const <Widget>[];
    }

    final eval = MarginGuard.evaluate(
      sellingPaise: sellingPaise,
      costPaise: costPaise,
    );
    final (Color bg, Color border, Color fg, IconData icon) = switch (
      eval.status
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

    return <Widget>[
      const SizedBox(height: AppTokens.spaceSm),
      Container(
        key: const ValueKey<String>('product_margin_guard_banner'),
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
                eval.formatBannerMessage(),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Future<({bool confirmed, String? reason})> _confirmBelowCostSave(
    MarginEvaluation eval,
  ) async {
    final result =
        await showModalBottomSheet<({bool confirmed, String? reason})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BelowCostConfirmDialog(eval: eval),
    );
    return result ?? (confirmed: false, reason: null);
  }
}

class _FormSectionCard extends StatelessWidget {
  const _FormSectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: AppColors.primary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          ...children,
        ],
      ),
    );
  }
}

class _FormActionRow extends StatelessWidget {
  const _FormActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.cream.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.inactiveNavIcon,
            ),
          ],
        ),
      ),
    );
  }
}

class _BelowCostConfirmDialog extends StatefulWidget {
  const _BelowCostConfirmDialog({required this.eval});

  final MarginEvaluation eval;

  @override
  State<_BelowCostConfirmDialog> createState() =>
      _BelowCostConfirmDialogState();
}

class _BelowCostConfirmDialogState extends State<_BelowCostConfirmDialog> {
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      key: const ValueKey<String>('below_cost_confirm_dialog'),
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Text(
                    'Selling Below Cost',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Text(
                widget.eval.formatBannerMessage(),
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('below_cost_reason_field'),
              controller: _reasonController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Reason (Optional)',
                hintText: 'e.g. Clearance, Near Expiry',
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      key: const ValueKey<String>('below_cost_cancel_btn'),
                      onPressed: () => Navigator.of(context).pop(
                        (confirmed: false, reason: null),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Adjust Price',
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
                      key: const ValueKey<String>(
                        'below_cost_confirm_save_btn',
                      ),
                      onPressed: () => Navigator.of(context).pop(
                        (
                          confirmed: true,
                          reason: _reasonController.text.trim(),
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Save Below Cost',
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
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    this.conflictingProductId,
    this.onOpenExisting,
  });

  final String message;
  final int? conflictingProductId;
  final VoidCallback? onOpenExisting;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: conflictingProductId != null
          ? const ValueKey<String>('product_duplicate_barcode_banner')
          : const ValueKey<String>('product_form_error_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.dangerBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
          ),
          if (onOpenExisting != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Align(
              alignment: Alignment.centerLeft,
              child: CounterButton(
                key: const ValueKey<String>('product_open_existing_btn'),
                label: 'Open Existing Item',
                variant: CounterButtonVariant.secondary,
                onPressed: onOpenExisting,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<String?> _openMobileScannerSheet(BuildContext context) async {
  var popped = false;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Scan Product Barcode',
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              ScannerViewport(
                height: 280,
                onBarcodeDetected: (String code) {
                  if (popped) return;
                  popped = true;
                  Navigator.of(sheetContext).pop(code);
                },
                onManualSearchFallback: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<Uint8List?> _pickProductImage(BuildContext context) async {
  try {
    return await NativeFilePicker.pickImageBytes();
  } on MissingPluginException {
    if (!context.mounted) return null;
    return _openLocalImagePathDialog(context);
  } on AppFailure catch (err) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
    return null;
  }
}

Future<Uint8List?> _openLocalImagePathDialog(BuildContext context) async {
  final pathController = TextEditingController();
  String? errorText;

  try {
    return await showDialog<Uint8List?>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setDialogState) {
            return AlertDialog(
              title: const Text('Select Image File'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: pathController,
                    decoration: InputDecoration(
                      labelText: 'Local image path',
                      hintText: '/storage/emulated/0/Download/item.jpg',
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final path = pathController.text.trim();
                    if (path.isEmpty) {
                      setDialogState(() => errorText = 'Enter a file path.');
                      return;
                    }
                    final file = File(path);
                    if (!file.existsSync()) {
                      setDialogState(() => errorText = 'File not found.');
                      return;
                    }
                    final bytes = await file.readAsBytes();
                    if (!dialogContext.mounted) return;
                    Navigator.of(dialogContext).pop(bytes);
                  },
                  child: const Text('Use Photo'),
                ),
              ],
            );
          },
        );
      },
    );
  } finally {
    pathController.dispose();
  }
}
