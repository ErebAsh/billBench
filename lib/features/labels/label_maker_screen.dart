// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/features/labels/widgets/label_preview_card.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Label generation modes supported by [LabelMakerScreen] (`F4`).
enum LabelMode {
  byWeight,
  byBudget,
  staticPack,
}

/// Weight-first, rupee-budget (`T15`), and static-pack (`SP`) Code 128 label
/// maker screen (`F4`).
class LabelMakerScreen extends ConsumerStatefulWidget {
  const LabelMakerScreen({super.key});

  @override
  ConsumerState<LabelMakerScreen> createState() => _LabelMakerScreenState();
}

class _LabelMakerScreenState extends ConsumerState<LabelMakerScreen> {
  static const int minCopies = 1;
  static const int maxCopies = 24;

  final TextEditingController _qtyController =
      TextEditingController(text: '0.5');
  final TextEditingController _budgetController =
      TextEditingController(text: '20');

  int? _selectedProductId;
  LabelMode _mode = LabelMode.byWeight;
  int _copyCount = 1;
  bool _isCreating = false;
  bool _isExportingPdf = false;
  String? _errorMessage;
  List<LabelRow> _generatedBatch = const <LabelRow>[];

  @override
  void dispose() {
    _qtyController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(activeProductsProvider);
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench';
    final now = ref.watch(appClockProvider).now();

    final l10n = context.l10n;
    return productsAsync.when(
      loading: () => AppShell(
        title: l10n.navLabelMakerTitle,
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => AppShell(
        title: l10n.navLabelMakerTitle,
        body: Center(
          child: CounterButton(
            label: 'Retry',
            variant: CounterButtonVariant.secondary,
            onPressed: () => ref.invalidate(activeProductsProvider),
          ),
        ),
      ),
      data: (List<ProductRow> products) {
        if (products.isEmpty) {
          return AppShell(
            title: 'Label Maker',
            body: _EmptyCatalogView(
              onAddProduct: () => unawaited(AppRouter.goToProductForm(context)),
            ),
          );
        }

        final selected = _resolveSelectedProduct(products);
        final unit = ProductUnit.fromDbValue(selected.unit);
        final supportsBudget =
            unit != ProductUnit.piece && selected.pricePaise > 0;
        final effectiveMode =
            (!supportsBudget && _mode == LabelMode.byBudget)
                ? LabelMode.byWeight
                : _mode;

        final draft = _computeDraft(
          product: selected,
          unit: unit,
          mode: effectiveMode,
        );

        final previewCode = effectiveMode == LabelMode.staticPack
            ? BarcodeParser.formatShopPackCode(selected.id)
            : (_generatedBatch.isNotEmpty
                ? _generatedBatch.first.code
                : 'SLPREVIEW');

        final isUnsavedPreview =
            effectiveMode != LabelMode.staticPack && _generatedBatch.isEmpty;

        return AppShell(
          title: 'Label Maker',
          actions: <Widget>[
            IconButton(
              key: const ValueKey<String>('label_open_designer_btn'),
              tooltip: 'Design',
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              onPressed: () => unawaited(AppRouter.goToLabelDesigner(context)),
              icon: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: const Icon(
                  Icons.design_services_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: AppTokens.spaceXs),
              child: IconButton(
                key: const ValueKey<String>('label_open_scale_btn'),
                tooltip: 'Scale',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: () => unawaited(AppRouter.goToScaleLabels(context)),
                icon: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: const Icon(
                    Icons.scale_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
          ],
          bottomCta: CounterButton.primaryCta(
            key: const ValueKey<String>('label_generate_btn'),
            label: effectiveMode == LabelMode.staticPack
                ? 'Generate ${BarcodeParser.formatShopPackCode(selected.id)} Preview'
                : 'Create $_copyCount ${_copyCount == 1 ? 'Label' : 'Labels'}',
            icon: Icons.qr_code_2_outlined,
            isLoading: _isCreating,
            onPressed: draft == null
                ? null
                : () => unawaited(
                      _handleGenerate(
                        product: selected,
                        mode: effectiveMode,
                        draft: draft,
                      ),
                    ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.dangerBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                ],
                // Grouped Label Builder Card
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildProductSelector(products, selected),
                      const SizedBox(height: AppTokens.spaceMd),
                      _buildModeSelector(
                        activeMode: effectiveMode,
                        supportsBudget: supportsBudget,
                      ),
                      if (effectiveMode != LabelMode.staticPack) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(
                            height: 1,
                            color: AppColors.borderSubtle,
                          ),
                        ),
                        if (effectiveMode == LabelMode.byWeight)
                          _buildWeightInputs(unit)
                        else
                          _buildBudgetInputs(selected, unit, draft),
                      ],
                    ],
                  ),
                ),
                if (effectiveMode != LabelMode.staticPack) ...[
                  const SizedBox(height: AppTokens.spaceMd),
                  _buildCopyStepper(),
                ],
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  'Live Label Preview',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: draft != null
                      ? LabelPreviewCard(
                          shopName: shopName,
                          productName: selected.name,
                          localName: selected.localName,
                          unit: unit,
                          unitPricePaise: selected.pricePaise,
                          qty: draft.qty,
                          pricePaise: draft.pricePaise,
                          packedAt: now,
                          barcodeData: previewCode,
                          isUnsavedPreview: isUnsavedPreview,
                        )
                      : _InvalidDraftPlaceholder(
                          mode: effectiveMode,
                          unit: unit,
                        ),
                ),
                if (_generatedBatch.isNotEmpty &&
                    effectiveMode != LabelMode.staticPack) ...[
                  const SizedBox(height: AppTokens.spaceMd),
                  _GeneratedBatchSummary(
                    labels: _generatedBatch,
                    isExportingPdf: _isExportingPdf,
                    onPrintA4: () => unawaited(
                      _exportA4Pdf(
                        shareOnly: false,
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                    onSharePdf: () => unawaited(
                      _exportA4Pdf(
                        shareOnly: true,
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                    onThermalPrint: () => unawaited(
                      _printThermalLabels(
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                  ),
                ] else if (effectiveMode == LabelMode.staticPack) ...[
                  const SizedBox(height: AppTokens.spaceMd),
                  _A4ExportActionRow(
                    isExportingPdf: _isExportingPdf,
                    onPrintA4: () => unawaited(
                      _exportA4Pdf(
                        shareOnly: false,
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                    onSharePdf: () => unawaited(
                      _exportA4Pdf(
                        shareOnly: true,
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                    onThermalPrint: () => unawaited(
                      _printThermalLabels(
                        shopName: shopName,
                        product: selected,
                        unit: unit,
                        packedAt: now,
                        mode: effectiveMode,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  ProductRow _resolveSelectedProduct(List<ProductRow> products) {
    if (_selectedProductId != null) {
      for (final p in products) {
        if (p.id == _selectedProductId) return p;
      }
    }
    return products.first;
  }

  Widget _buildProductSelector(
    List<ProductRow> products,
    ProductRow selected,
  ) {
    return DropdownButtonFormField<int>(
      key: const ValueKey<String>('label_product_dropdown'),
      initialValue: selected.id,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Product'),
      items: products.map((ProductRow p) {
        final unit = ProductUnit.fromDbValue(p.unit);
        final rate = PaiseFormatter.format(p.pricePaise);
        return DropdownMenuItem<int>(
          value: p.id,
          child: Text(
            '${p.name} ($rate${unit.rateSuffix})',
            overflow: TextOverflow.ellipsis,
          ),
        );
      }).toList(growable: false),
      onChanged: (int? nextId) {
        if (nextId == null) return;
        final nextProduct = products.firstWhere((ProductRow p) => p.id == nextId);
        final nextUnit = ProductUnit.fromDbValue(nextProduct.unit);
        setState(() {
          _selectedProductId = nextId;
          _generatedBatch = const <LabelRow>[];
          _errorMessage = null;
          _qtyController.text = _defaultQtyInput(nextUnit);
          if (_mode == LabelMode.byBudget &&
              (nextUnit == ProductUnit.piece || nextProduct.pricePaise <= 0)) {
            _mode = LabelMode.byWeight;
          }
        });
      },
    );
  }

  Widget _buildModeSelector({
    required LabelMode activeMode,
    required bool supportsBudget,
  }) {
    return Row(
      children: [
        Expanded(
          child: _ModeChip(
            key: const ValueKey<String>('label_mode_weight'),
            label: 'By Weight',
            selected: activeMode == LabelMode.byWeight,
            onTap: () => setState(() {
              _mode = LabelMode.byWeight;
              _generatedBatch = const <LabelRow>[];
              _errorMessage = null;
            }),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: _ModeChip(
            key: const ValueKey<String>('label_mode_budget'),
            label: 'By ₹ Budget',
            selected: activeMode == LabelMode.byBudget,
            enabled: supportsBudget,
            onTap: supportsBudget
                ? () => setState(() {
                      _mode = LabelMode.byBudget;
                      _generatedBatch = const <LabelRow>[];
                      _errorMessage = null;
                    })
                : null,
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: _ModeChip(
            key: const ValueKey<String>('label_mode_sp'),
            label: 'Pack (SP)',
            selected: activeMode == LabelMode.staticPack,
            onTap: () => setState(() {
              _mode = LabelMode.staticPack;
              _generatedBatch = const <LabelRow>[];
              _errorMessage = null;
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildWeightInputs(ProductUnit unit) {
    final presets = _weightPresets(unit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppTokens.spaceSm,
          runSpacing: AppTokens.spaceSm,
          children: presets.map((_PresetOption opt) {
            return CounterButton(
              key: ValueKey<String>('label_qty_preset_${opt.inputText}'),
              label: opt.label,
              variant: CounterButtonVariant.secondary,
              onPressed: () => setState(() {
                _qtyController.text = opt.inputText;
                _generatedBatch = const <LabelRow>[];
              }),
            );
          }).toList(growable: false),
        ),
        const SizedBox(height: AppTokens.spaceMd),
        TextField(
          key: const ValueKey<String>('label_custom_qty_field'),
          controller: _qtyController,
          keyboardType: TextInputType.numberWithOptions(
            decimal: unit != ProductUnit.piece,
          ),
          decoration: InputDecoration(
            labelText: 'Quantity (${unit.shortLabel})',
            hintText: unit == ProductUnit.piece ? 'e.g. 2' : 'e.g. 0.75',
          ),
          onChanged: (_) => setState(() => _generatedBatch = const <LabelRow>[]),
        ),
      ],
    );
  }

  Widget _buildBudgetInputs(
    ProductRow product,
    ProductUnit unit,
    _LabelDraft? draft,
  ) {
    const presets = <_PresetOption>[
      _PresetOption(label: '₹10', inputText: '10'),
      _PresetOption(label: '₹20', inputText: '20'),
      _PresetOption(label: '₹50', inputText: '50'),
      _PresetOption(label: '₹100', inputText: '100'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppTokens.spaceSm,
          runSpacing: AppTokens.spaceSm,
          children: presets.map((_PresetOption opt) {
            return CounterButton(
              key: ValueKey<String>('label_budget_preset_${opt.inputText}'),
              label: opt.label,
              variant: CounterButtonVariant.secondary,
              onPressed: () => setState(() {
                _budgetController.text = opt.inputText;
                _generatedBatch = const <LabelRow>[];
              }),
            );
          }).toList(growable: false),
        ),
        const SizedBox(height: AppTokens.spaceMd),
        TextField(
          key: const ValueKey<String>('label_budget_field'),
          controller: _budgetController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Target Rupee Budget',
            prefixText: '₹ ',
            hintText: 'e.g. 20',
          ),
          onChanged: (_) => setState(() => _generatedBatch = const <LabelRow>[]),
        ),
        if (draft != null && draft.qty != null) ...[
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            'Computed weight: ${QuantityFormatter.format(draft.qty!, unit)} '
            'at ${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ],
    );
  }

  Widget _buildCopyStepper() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd + 2,
        vertical: AppTokens.spaceSm + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            ),
            child: const Icon(
              Icons.copy_all_outlined,
              size: 19,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Copies',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                ),
                Text(
                  'Creates $_copyCount unique SL codes',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  key: const ValueKey<String>('label_copies_dec_btn'),
                  tooltip: 'Decrease copies',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.remove_rounded, size: 20),
                  onPressed: _copyCount > minCopies
                      ? () => setState(() {
                            _copyCount -= 1;
                            _generatedBatch = const <LabelRow>[];
                          })
                      : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '$_copyCount',
                    key: const ValueKey<String>('label_copies_count'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('label_copies_inc_btn'),
                  tooltip: 'Increase copies',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  onPressed: _copyCount < maxCopies
                      ? () => setState(() {
                            _copyCount += 1;
                            _generatedBatch = const <LabelRow>[];
                          })
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  _LabelDraft? _computeDraft({
    required ProductRow product,
    required ProductUnit unit,
    required LabelMode mode,
  }) {
    if (mode == LabelMode.staticPack) {
      return _LabelDraft(qty: null, pricePaise: product.pricePaise);
    }

    if (mode == LabelMode.byWeight) {
      final qty = QuantityFormatter.parseToBaseUnit(
        _qtyController.text,
        unit: unit,
      );
      if (qty == null || qty <= 0) return null;
      return _LabelDraft(
        qty: qty,
        pricePaise: lineTotalPaise(product.pricePaise, qty, unit),
      );
    }

    if (unit == ProductUnit.piece || product.pricePaise <= 0) return null;
    final budgetPaise = PaiseFormatter.parseInput(_budgetController.text);
    if (budgetPaise == null || budgetPaise <= 0) return null;

    final budgetLine = computeBudgetLine(
      budgetPaise: budgetPaise,
      pricePaise: product.pricePaise,
      unit: unit,
    );
    if (budgetLine.qty <= 0) return null;

    return _LabelDraft(
      qty: budgetLine.qty,
      pricePaise: budgetLine.lineTotalPaise,
    );
  }

  Future<void> _handleGenerate({
    required ProductRow product,
    required LabelMode mode,
    required _LabelDraft draft,
  }) async {
    if (mode == LabelMode.staticPack) {
      final spCode = BarcodeParser.formatShopPackCode(product.id);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Static pack label $spCode ready.')),
        );
      return;
    }

    setState(() {
      _isCreating = true;
      _errorMessage = null;
    });

    try {
      final batch = await ref.read(labelRepositoryProvider).createBatchLabels(
            productId: product.id,
            qty: draft.qty!,
            pricePaise: draft.pricePaise,
            copyCount: _copyCount,
          );
      if (!mounted) return;
      setState(() {
        _isCreating = false;
        _generatedBatch = batch;
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isCreating = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCreating = false;
        _errorMessage = 'Could not generate labels.';
      });
    }
  }

  Future<void> _exportA4Pdf({
    required bool shareOnly,
    required String shopName,
    required ProductRow product,
    required ProductUnit unit,
    required DateTime packedAt,
    required LabelMode mode,
  }) async {
    final items = _buildPdfItems(
      shopName: shopName,
      product: product,
      unit: unit,
      packedAt: packedAt,
      mode: mode,
    );
    if (items.isEmpty) return;

    setState(() {
      _isExportingPdf = true;
      _errorMessage = null;
    });

    try {
      final Uint8List pdfBytes =
          await ref.read(a4LabelPdfServiceProvider).buildPdf(items);
      if (!mounted) return;
      if (shareOnly) {
        await ref.read(a4PdfShareProvider)(pdfBytes, 'billbench_labels.pdf');
      } else {
        await ref.read(a4PdfPrintProvider)(pdfBytes, 'BillBench Labels');
      }
      if (!mounted) return;
      setState(() => _isExportingPdf = false);
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isExportingPdf = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isExportingPdf = false;
        _errorMessage = 'Could not export A4 label PDF.';
      });
    }
  }

  Future<void> _printThermalLabels({
    required String shopName,
    required ProductRow product,
    required ProductUnit unit,
    required DateTime packedAt,
    required LabelMode mode,
  }) async {
    final items = _buildPdfItems(
      shopName: shopName,
      product: product,
      unit: unit,
      packedAt: packedAt,
      mode: mode,
    );
    if (items.isEmpty) return;

    setState(() {
      _isExportingPdf = true;
      _errorMessage = null;
    });

    try {
      final result =
          await ref.read(labelPrinterServiceProvider).printLabels(items);
      if (!mounted) return;
      setState(() => _isExportingPdf = false);
      final notice = result.usedPdfFallback
          ? (result.fallbackReason ?? 'Thermal printer unavailable; opened PDF.')
          : 'Sent ${items.length} ${items.length == 1 ? 'label' : 'labels'} to thermal printer.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isExportingPdf = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isExportingPdf = false;
        _errorMessage = 'Could not print thermal labels.';
      });
    }
  }

  List<A4LabelPdfItem> _buildPdfItems({
    required String shopName,
    required ProductRow product,
    required ProductUnit unit,
    required DateTime packedAt,
    required LabelMode mode,
  }) {
    if (mode == LabelMode.staticPack) {
      return <A4LabelPdfItem>[
        A4LabelPdfItem(
          shopName: shopName,
          productName: product.name,
          localName: product.localName,
          unit: unit,
          unitPricePaise: product.pricePaise,
          qty: null,
          pricePaise: product.pricePaise,
          packedAt: packedAt,
          code: BarcodeParser.formatShopPackCode(product.id),
        ),
      ];
    }

    return _generatedBatch
        .map(
          (LabelRow row) => A4LabelPdfItem(
            shopName: shopName,
            productName: product.name,
            localName: product.localName,
            unit: unit,
            unitPricePaise: product.pricePaise,
            qty: row.qty,
            pricePaise: row.pricePaise,
            packedAt: packedAt,
            code: row.code,
          ),
        )
        .toList(growable: false);
  }

  static String _defaultQtyInput(ProductUnit unit) => switch (unit) {
        ProductUnit.kg => '0.5',
        ProductUnit.litre => '0.5',
        ProductUnit.piece => '1',
      };

  static List<_PresetOption> _weightPresets(ProductUnit unit) => switch (unit) {
        ProductUnit.kg => const <_PresetOption>[
            _PresetOption(label: '250g', inputText: '0.25'),
            _PresetOption(label: '500g', inputText: '0.5'),
            _PresetOption(label: '750g', inputText: '0.75'),
            _PresetOption(label: '1 kg', inputText: '1'),
          ],
        ProductUnit.litre => const <_PresetOption>[
            _PresetOption(label: '250ml', inputText: '0.25'),
            _PresetOption(label: '500ml', inputText: '0.5'),
            _PresetOption(label: '1 L', inputText: '1'),
            _PresetOption(label: '2 L', inputText: '2'),
          ],
        ProductUnit.piece => const <_PresetOption>[
            _PresetOption(label: '1 pc', inputText: '1'),
            _PresetOption(label: '2 pc', inputText: '2'),
            _PresetOption(label: '5 pc', inputText: '5'),
            _PresetOption(label: '10 pc', inputText: '10'),
          ],
      };
}

class _LabelDraft {
  const _LabelDraft({required this.qty, required this.pricePaise});

  final int? qty;
  final int pricePaise;
}

class _PresetOption {
  const _PresetOption({required this.label, required this.inputText});

  final String label;
  final String inputText;
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final background = !enabled
        ? AppColors.surfaceMuted
        : (selected ? AppColors.primary : AppColors.surface);
    final borderColor = !enabled
        ? AppColors.borderSubtle
        : (selected ? AppColors.primary : AppColors.borderSubtle);
    final foreground = !enabled
        ? AppColors.textSecondary
        : (selected ? AppColors.textOnAccent : AppColors.primary);

    return AnimatedContainer(
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceSm),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GeneratedBatchSummary extends StatelessWidget {
  const _GeneratedBatchSummary({
    required this.labels,
    required this.isExportingPdf,
    required this.onPrintA4,
    required this.onSharePdf,
    required this.onThermalPrint,
  });

  final List<LabelRow> labels;
  final bool isExportingPdf;
  final VoidCallback onPrintA4;
  final VoidCallback onSharePdf;
  final VoidCallback onThermalPrint;

  @override
  Widget build(BuildContext context) {
    final codes = labels.map((LabelRow l) => l.code).join(', ');
    return Container(
      key: const ValueKey<String>('label_generated_batch_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: AppColors.successSoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: AppColors.success,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Created ${labels.length} unique ${labels.length == 1 ? 'label' : 'labels'}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              codes,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          _A4ExportActionRow(
            isExportingPdf: isExportingPdf,
            onPrintA4: onPrintA4,
            onSharePdf: onSharePdf,
            onThermalPrint: onThermalPrint,
          ),
        ],
      ),
    );
  }
}

class _A4ExportActionRow extends StatelessWidget {
  const _A4ExportActionRow({
    required this.isExportingPdf,
    required this.onPrintA4,
    required this.onSharePdf,
    required this.onThermalPrint,
  });

  final bool isExportingPdf;
  final VoidCallback onPrintA4;
  final VoidCallback onSharePdf;
  final VoidCallback onThermalPrint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: CounterButton(
                key: const ValueKey<String>('label_print_a4_btn'),
                label: 'Print A4 (3×8)',
                icon: Icons.print_outlined,
                variant: CounterButtonVariant.secondary,
                expand: true,
                isLoading: isExportingPdf,
                onPressed: onPrintA4,
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: CounterButton(
                key: const ValueKey<String>('label_share_pdf_btn'),
                label: 'Share PDF',
                icon: Icons.picture_as_pdf_outlined,
                variant: CounterButtonVariant.secondary,
                expand: true,
                isLoading: isExportingPdf,
                onPressed: onSharePdf,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        CounterButton(
          key: const ValueKey<String>('label_thermal_print_btn'),
          label: 'Thermal Print (50×25 mm)',
          icon: Icons.bluetooth_connected_outlined,
          variant: CounterButtonVariant.tonal,
          expand: true,
          isLoading: isExportingPdf,
          onPressed: onThermalPrint,
        ),
      ],
    );
  }
}

class _InvalidDraftPlaceholder extends StatelessWidget {
  const _InvalidDraftPlaceholder({required this.mode, required this.unit});

  final LabelMode mode;
  final ProductUnit unit;

  @override
  Widget build(BuildContext context) {
    final message = mode == LabelMode.byBudget
        ? 'Enter a valid rupee amount (> ₹0) to preview label.'
        : 'Enter a valid quantity (> 0 ${unit.shortLabel}) to preview label.';
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium,
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _EmptyCatalogView extends StatelessWidget {
  const _EmptyCatalogView({required this.onAddProduct});

  final VoidCallback onAddProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.cream.withValues(alpha: 0.75),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.qr_code_2_rounded,
                size: 32,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              'Add a product before printing labels',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Register at least one active item to generate weighed SL or pack SP labels.',
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceLg),
            CounterButton.primaryCta(
              key: const ValueKey<String>('label_empty_add_product_btn'),
              label: 'Add Product',
              icon: Icons.add,
              onPressed: onAddProduct,
            ),
          ],
        ),
      ),
    );
  }
}
