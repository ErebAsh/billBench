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
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/hardware/scale_capture_calculator.dart';
import 'package:billbench/features/labels/widgets/label_preview_card.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Instant `SL<id>` label creation and thermal/PDF printing driven directly
/// from stabilized digital weighing-scale readings (`Phase 109`).
class ScaleLabelScreen extends ConsumerStatefulWidget {
  const ScaleLabelScreen({super.key});

  @override
  ConsumerState<ScaleLabelScreen> createState() => _ScaleLabelScreenState();
}

class _ScaleLabelScreenState extends ConsumerState<ScaleLabelScreen> {
  final AutoLabelTriggerLatch _autoLatch = AutoLabelTriggerLatch();
  final List<_PrintedScaleLabelEntry> _printedHistory =
      <_PrintedScaleLabelEntry>[];

  int? _selectedProductId;
  bool _autoPrintEnabled = false;
  bool _isPrinting = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(activeProductsProvider);
    final scaleState = ref.watch(scaleManagerProvider);
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench';
    final now = ref.watch(appClockProvider).now();

    ref.listen<ScaleState>(scaleManagerProvider, (ScaleState? prev, ScaleState next) {
      if (!_autoPrintEnabled || _isPrinting) return;
      final products =
          ref.read(activeProductsProvider).asData?.value ?? const <ProductRow>[];
      final weighable = ScaleCaptureCalculator.filterWeighableProducts(products);
      final selected = _resolveSelectedProduct(weighable);
      if (selected == null) return;

      final shouldTrigger = _autoLatch.shouldTriggerPrint(next.latestReading);
      if (!shouldTrigger) return;

      final eligibility = ScaleCaptureCalculator.evaluateForProduct(
        product: selected,
        scaleState: next,
        minCapturableGrams: _autoLatch.minTriggerGrams,
      );
      if (eligibility is ScaleCaptureReady) {
        unawaited(
          _createAndPrintLabel(
            shopName: shopName,
            product: selected,
            preview: eligibility.preview,
            packedAt: ref.read(appClockProvider).now(),
            isAutoTriggered: true,
          ),
        );
      }
    });

    return productsAsync.when(
      loading: () => const AppShell(
        title: 'Scale Labels',
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => AppShell(
        title: 'Scale Labels',
        body: Center(
          child: CounterButton(
            label: 'Retry',
            variant: CounterButtonVariant.secondary,
            onPressed: () => ref.invalidate(activeProductsProvider),
          ),
        ),
      ),
      data: (List<ProductRow> allProducts) {
        final weighableProducts =
            ScaleCaptureCalculator.filterWeighableProducts(allProducts);
        if (weighableProducts.isEmpty) {
          return AppShell(
            title: 'Scale Labels',
            body: _NoWeighableProductsView(
              onAddProduct: () => unawaited(AppRouter.goToProductForm(context)),
            ),
          );
        }

        final selected = _resolveSelectedProduct(weighableProducts)!;
        final unit = ProductUnit.fromDbValue(selected.unit);
        final eligibility = ScaleCaptureCalculator.evaluateForProduct(
          product: selected,
          scaleState: scaleState,
        );

        final previewQty = eligibility is ScaleCaptureReady
            ? eligibility.preview.grams
            : (scaleState.latestReading != null &&
                    scaleState.latestReading!.grams > 0
                ? scaleState.latestReading!.grams
                : 0);
        final previewPrice = eligibility is ScaleCaptureReady
            ? eligibility.preview.lineTotalPaise
            : 0;

        final latestMatching = _printedHistory
            .where((_PrintedScaleLabelEntry e) => e.productId == selected.id)
            .firstOrNull;
        final barcodeData =
            latestMatching != null ? latestMatching.label.code : 'SLPREVIEW';

        return AppShell(
          title: 'Scale Labels',
          bottomCta: CounterButton.primaryCta(
            key: const Key('scale_label_print_btn'),
            label: 'Print SL Label',
            icon: Icons.print_outlined,
            isLoading: _isPrinting,
            onPressed: eligibility is ScaleCaptureReady && !_isPrinting
                ? () => unawaited(
                      _createAndPrintLabel(
                        shopName: shopName,
                        product: selected,
                        preview: eligibility.preview,
                        packedAt: now,
                        isAutoTriggered: false,
                      ),
                    )
                : null,
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ScaleStatusPanel(
                  scaleState: scaleState,
                  eligibility: eligibility,
                  onConnectSaved: () => unawaited(
                    ref.read(scaleManagerProvider.notifier).connectSavedScale(),
                  ),
                  onScanAndPair: () => unawaited(_openScalePicker(context)),
                  onTare: () => unawaited(
                    ref.read(scaleManagerProvider.notifier).tare(),
                  ),
                  onClearTare: () =>
                      ref.read(scaleManagerProvider.notifier).clearSoftwareTare(),
                ),
                const SizedBox(height: AppTokens.cardGap),
                DropdownButtonFormField<int>(
                  key: const Key('scale_label_product_dropdown'),
                  initialValue: selected.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Weighable Product (kg)',
                  ),
                  items: weighableProducts.map((ProductRow p) {
                    return DropdownMenuItem<int>(
                      value: p.id,
                      child: Text(
                        '${p.name} (${PaiseFormatter.format(p.pricePaise)}/kg)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(growable: false),
                  onChanged: (int? nextId) {
                    if (nextId == null) return;
                    setState(() {
                      _selectedProductId = nextId;
                      _autoLatch.reset();
                      _errorMessage = null;
                    });
                  },
                ),
                const SizedBox(height: AppTokens.cardGap),
                Material(
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    side: const BorderSide(
                      color: AppColors.border,
                      width: AppTokens.borderWidth,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile.adaptive(
                    key: const Key('scale_label_autoprint_switch'),
                    title: const Text('Auto-Print on Stabilize'),
                    subtitle: Text(
                      _autoPrintEnabled
                          ? (_autoLatch.isArmed
                              ? 'Armed: place >= ${_autoLatch.minTriggerGrams} g to print 1 SL label'
                              : 'Printed: remove pack (<= ${_autoLatch.resetThresholdGrams} g) to re-arm')
                          : 'Prints 1 SL label when weight stabilizes, then waits for 0 g.',
                    ),
                    value: _autoPrintEnabled,
                    onChanged: (bool next) {
                      setState(() {
                        _autoPrintEnabled = next;
                        _autoLatch.reset();
                      });
                    },
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: AppTokens.cardGap),
                  _MessageBanner(
                    key: const Key('scale_label_error_banner'),
                    message: _errorMessage!,
                    isError: true,
                  ),
                ],
                if (_statusMessage != null) ...[
                  const SizedBox(height: AppTokens.cardGap),
                  _MessageBanner(
                    key: const Key('scale_label_status_banner'),
                    message: _statusMessage!,
                    isError: false,
                  ),
                ],
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  'Live Sticker Preview',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.spaceSm),
                LabelPreviewCard(
                  shopName: shopName,
                  productName: selected.name,
                  localName: selected.localName,
                  unit: unit,
                  unitPricePaise: selected.pricePaise,
                  qty: previewQty,
                  pricePaise: previewPrice,
                  packedAt: now,
                  barcodeData: barcodeData,
                  isUnsavedPreview: latestMatching == null,
                ),
                if (_printedHistory.isNotEmpty) ...[
                  const SizedBox(height: AppTokens.spaceLg),
                  Text(
                    'Printed This Session (${_printedHistory.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  for (final entry in _printedHistory)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                      child: _PrintedLabelTile(entry: entry),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  ProductRow? _resolveSelectedProduct(List<ProductRow> products) {
    if (products.isEmpty) return null;
    if (_selectedProductId != null) {
      for (final p in products) {
        if (p.id == _selectedProductId) return p;
      }
    }
    return products.first;
  }

  Future<void> _createAndPrintLabel({
    required String shopName,
    required ProductRow product,
    required ScaleCapturePreview preview,
    required DateTime packedAt,
    required bool isAutoTriggered,
  }) async {
    setState(() {
      _isPrinting = true;
      _errorMessage = null;
    });

    try {
      final created = await ref.read(labelRepositoryProvider).createBatchLabels(
            productId: product.id,
            qty: preview.grams,
            pricePaise: preview.lineTotalPaise,
            copyCount: 1,
          );
      final label = created.single;
      final item = A4LabelPdfItem(
        shopName: shopName,
        productName: product.name,
        localName: product.localName,
        unit: preview.unit,
        unitPricePaise: product.pricePaise,
        qty: label.qty,
        pricePaise: label.pricePaise,
        packedAt: packedAt,
        code: label.code,
      );

      final result =
          await ref.read(labelPrinterServiceProvider).printLabels(
                <A4LabelPdfItem>[item],
              );
      if (!mounted) return;
      final prefix = isAutoTriggered ? 'Auto-printed' : 'Printed';
      final channelSuffix = result.usedPdfFallback
          ? ' (${result.fallbackReason ?? 'PDF fallback'})'
          : ' via thermal printer';
      setState(() {
        _isPrinting = false;
        _printedHistory.insert(
          0,
          _PrintedScaleLabelEntry(
            productId: product.id,
            productName: product.name,
            label: label,
            usedPdfFallback: result.usedPdfFallback,
          ),
        );
        _statusMessage =
            '$prefix ${label.code} • ${preview.formattedWeight} • ${preview.formattedTotal}$channelSuffix';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isPrinting = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPrinting = false;
        _errorMessage = 'Failed to create and print SL label.';
      });
    }
  }

  Future<void> _openScalePicker(BuildContext context) async {
    final notifier = ref.read(scaleManagerProvider.notifier);
    final devices = await notifier.scanDevices();
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Connect Weighing Scale',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.spaceMd),
                if (devices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppTokens.spaceMd),
                    child: Text(
                      'No BLE or USB-Serial scales detected. Check Bluetooth/OTG cable.',
                    ),
                  )
                else
                  for (final device in devices)
                    ListTile(
                      minTileHeight: AppTokens.minTouchTarget,
                      leading: Icon(
                        device.transportType == ScaleTransportType.bleGatt
                            ? Icons.bluetooth_outlined
                            : Icons.usb_outlined,
                      ),
                      title: Text(device.name),
                      subtitle: Text(device.id),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        unawaited(notifier.connect(device));
                      },
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScaleStatusPanel extends StatelessWidget {
  const _ScaleStatusPanel({
    required this.scaleState,
    required this.eligibility,
    required this.onConnectSaved,
    required this.onScanAndPair,
    required this.onTare,
    required this.onClearTare,
  });

  final ScaleState scaleState;
  final ScaleCaptureEligibility eligibility;
  final VoidCallback onConnectSaved;
  final VoidCallback onScanAndPair;
  final VoidCallback onTare;
  final VoidCallback onClearTare;

  @override
  Widget build(BuildContext context) {
    final reading = scaleState.latestReading;
    final isReady = eligibility is ScaleCaptureReady;
    final bg = !scaleState.isConnected
        ? AppColors.surfaceMuted
        : (reading != null && reading.isError
            ? AppColors.dangerSoft
            : (isReady ? AppColors.primarySoft : AppColors.warningSoft));
    final border = !scaleState.isConnected
        ? AppColors.border
        : (reading != null && reading.isError
            ? AppColors.dangerBorder
            : (isReady ? AppColors.primaryBorder : AppColors.warningBorder));

    final weightDisplay = !scaleState.isConnected
        ? 'Scale Offline'
        : (reading == null
            ? '0 g'
            : (reading.isError
                ? reading.stability.name.toUpperCase()
                : reading.formattedWeight));

    final statusNote = eligibility is ScaleCaptureReady
        ? 'Stabilized • Ready to print (${(eligibility as ScaleCaptureReady).preview.formattedTotal})'
        : (eligibility as ScaleCaptureBlocked).reason;

    return Container(
      key: const Key('scale_label_status_panel'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: border, width: AppTokens.borderWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.scale_outlined, color: AppColors.textPrimary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      weightDisplay,
                      key: const Key('scale_label_live_weight'),
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                    ),
                    Text(
                      statusNote,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: [
              if (!scaleState.isConnected && scaleState.config.isConfigured)
                CounterButton(
                  key: const Key('scale_label_connect_btn'),
                  label: 'Reconnect',
                  variant: CounterButtonVariant.secondary,
                  onPressed: onConnectSaved,
                ),
              CounterButton(
                key: const Key('scale_label_pair_btn'),
                label: scaleState.isConnected ? 'Switch Scale' : 'Pair Scale',
                variant: CounterButtonVariant.secondary,
                isLoading: scaleState.isScanning,
                onPressed: onScanAndPair,
              ),
              CounterButton(
                key: const Key('scale_label_tare_btn'),
                label: 'Tare',
                variant: CounterButtonVariant.secondary,
                onPressed: scaleState.isConnected ? onTare : null,
              ),
              if (scaleState.softwareTareGrams != 0)
                CounterButton(
                  key: const Key('scale_label_clear_tare_btn'),
                  label: 'Clear Tare',
                  variant: CounterButtonVariant.secondary,
                  onPressed: onClearTare,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PrintedScaleLabelEntry {
  const _PrintedScaleLabelEntry({
    required this.productId,
    required this.productName,
    required this.label,
    required this.usedPdfFallback,
  });

  final int productId;
  final String productName;
  final LabelRow label;
  final bool usedPdfFallback;
}

class _PrintedLabelTile extends StatelessWidget {
  const _PrintedLabelTile({required this.entry});

  final _PrintedScaleLabelEntry entry;

  @override
  Widget build(BuildContext context) {
    final weight = QuantityFormatter.format(entry.label.qty, ProductUnit.kg);
    final price = PaiseFormatter.format(entry.label.pricePaise);
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.qr_code_2_outlined, color: AppColors.primary),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry.label.code} • ${entry.productName}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  '$weight • ${entry.usedPdfFallback ? 'PDF fallback' : 'Thermal'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          Text(
            price,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.message,
    required this.isError,
    super.key,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isError ? AppColors.danger : AppColors.textPrimary,
            ),
      ),
    );
  }
}

class _NoWeighableProductsView extends StatelessWidget {
  const _NoWeighableProductsView({required this.onAddProduct});

  final VoidCallback onAddProduct;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.scale_outlined,
              size: 48,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              'No weight-based (kg) products found.',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Add a loose kg item first to weigh and print SL labels.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceLg),
            CounterButton(
              label: '+ Add Product',
              onPressed: onAddProduct,
            ),
          ],
        ),
      ),
    );
  }
}
