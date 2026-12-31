// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/price_tier_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/continuous_voice_bar.dart';
import 'package:billbench/features/billing/icon_mode_billing_view.dart';
import 'package:billbench/features/billing/quick_items_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:billbench/features/billing/widgets/batch_scan_banner.dart';
import 'package:billbench/features/billing/widgets/live_scale_bar.dart';
import 'package:billbench/features/billing/widgets/parked_carts_sheet.dart';
import 'package:billbench/features/billing/widgets/product_search_sheet.dart';
import 'package:billbench/features/billing/widgets/quick_item_sheet.dart';
import 'package:billbench/features/billing/widgets/scanner_viewport.dart';
import 'package:billbench/features/billing/widgets/voice_draft_sheet.dart';
import 'package:billbench/features/settings/counter_mode_store.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/display/customer_display_server.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:billbench/services/scanner/hid_batch_scanner.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Fast single-screen counter billing UI supporting barcode scan, hold/resume,
/// frequent quick-item strip, `<= 3`-tap loose/budget entry, and checkout (`F8`).
class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({
    this.initialScannerExpanded = false,
    this.scannerService,
    this.scannerPreviewBuilder,
    this.onMicPressed,
    super.key,
  });

  final bool initialScannerExpanded;
  final BarcodeScannerService? scannerService;
  final WidgetBuilder? scannerPreviewBuilder;
  final VoidCallback? onMicPressed;

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  late bool _scannerExpanded;
  bool _handsFreeExpanded = false;
  String? _bannerMessage;
  bool _bannerIsError = false;
  String? _unknownBarcode;

  @override
  void initState() {
    super.initState();
    _scannerExpanded = widget.initialScannerExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final parkedState = ref.watch(parkedCartsProvider);
    final productsAsync = ref.watch(activeProductsProvider);
    final products = productsAsync.asData?.value ?? const <ProductRow>[];
    final ttsConfig = ref.watch(ttsSettingsProvider);
    final ttsService = ref.read(counterTtsServiceProvider);
    final iconModeEnabled = ref.watch(iconModeEnabledProvider);
    final hidBatch = ref.watch(hidBatchScannerProvider);
    final priceLists =
        ref.watch(activePriceListsProvider).asData?.value ??
            const <PriceListRow>[];
    final drawerConfigured = ref.watch(
      cashDrawerTransportProvider
          .select((CashDrawerTransport t) => t.isConfigured),
    );
    final textTheme = Theme.of(context).textTheme;

    ref.listen<CartState>(cartProvider, (CartState? prev, CartState next) {
      final shopName =
          ref.read(shopProfileProvider).asData?.value?.name ?? 'BillBench';
      ref.read(customerDisplayServerProvider.notifier).publishCart(
            shopName: shopName,
            cart: next,
          );

      if (next.isEmpty) {
        if (prev != null && !prev.isEmpty) {
          unawaited(ref.read(poleDisplayProvider.notifier).clear());
        }
        return;
      }
      final latestLine = next.lines.last;
      unawaited(
        ref.read(poleDisplayProvider.notifier).showCartLine(
              itemName: latestLine.nameSnapshot,
              qtyLabel:
                  QuantityFormatter.format(latestLine.qty, latestLine.unit),
              lineTotalPaise: latestLine.lineTotalPaise,
              billTotalPaise: next.totalPaise,
            ),
      );
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.l10n.navNewBillTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                fontSize: 20,
                height: 1.15,
              ),
            ),
            Text(
              cart.isEmpty
                  ? 'Scan, speak or tap items'
                  : '${cart.lineCount} item${cart.lineCount == 1 ? '' : 's'} in cart',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.15,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          if (priceLists.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: AppTokens.spaceXs),
              child: Center(
                child: _HeaderPillButton(
                  key: const ValueKey<String>('billing_price_tier_btn'),
                  icon: Icons.layers_outlined,
                  label: cart.activePriceListName ?? 'Retail',
                  onTap: () => unawaited(
                    _openPriceListPicker(
                      context,
                      priceLists,
                      cart.activePriceListId,
                    ),
                  ),
                ),
              ),
            ),
          if (drawerConfigured)
            IconButton(
              key: const ValueKey<String>('billing_open_drawer_btn'),
              tooltip: 'Open Cash Drawer (PIN)',
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              onPressed: () => unawaited(_promptPinAndOpenDrawer(context)),
              icon: const Icon(
                Icons.point_of_sale_outlined,
                color: AppColors.primary,
              ),
            ),
          IconButton(
            key: const ValueKey<String>('billing_preorder_queue_btn'),
            tooltip: 'Morning Pre-Orders',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            onPressed: () => unawaited(AppRouter.goToPreorderQueue(context)),
            icon: const Icon(
              Icons.playlist_add_check_rounded,
              color: AppColors.primary,
            ),
          ),
          IconButton(
            key: const ValueKey<String>('billing_handsfree_btn'),
            tooltip: _handsFreeExpanded
                ? 'Hide Hands-Free VAD'
                : 'Hands-Free VAD Voice',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            onPressed: () {
              final nextExpanded = !_handsFreeExpanded;
              if (!nextExpanded) {
                final vad = ref.read(vadStreamControllerProvider);
                if (vad.isSessionActive ||
                    vad.phase == VadSessionPhase.initializing) {
                  unawaited(vad.stopSession());
                }
              }
              setState(() {
                _handsFreeExpanded = nextExpanded;
              });
            },
            icon: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _handsFreeExpanded
                    ? AppColors.primary
                    : AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(
                  color: _handsFreeExpanded
                      ? AppColors.primary
                      : AppColors.borderSubtle,
                ),
              ),
              child: Icon(
                Icons.record_voice_over_outlined,
                size: 19,
                color: _handsFreeExpanded
                    ? AppColors.textOnAccent
                    : AppColors.primary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceSm),
            child: Center(
              child: _HeaderPillButton(
                key: const ValueKey<String>('billing_icon_mode_toggle_btn'),
                icon: iconModeEnabled
                    ? Icons.list_alt_outlined
                    : Icons.grid_view_rounded,
                label: iconModeEnabled ? 'Standard' : 'Icons',
                isHighlighted: iconModeEnabled,
                onTap: () => unawaited(
                  ref
                      .read(iconModeEnabledProvider.notifier)
                      .setEnabled(!iconModeEnabled),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _BillingBottomBar(
        cart: cart,
        ttsEnabled: ttsConfig.enabled,
        onReadTotal: () => unawaited(
          ttsService.speakBillTotal(
            lineCount: cart.lineCount,
            totalPaise: cart.totalPaise,
          ),
        ),
        onCheckout: cart.isEmpty
            ? null
            : () => unawaited(AppRouter.goToCheckout(context)),
      ),
      body: SafeArea(
        bottom: false,
        child: Focus(
          onKeyEvent: (FocusNode node, KeyEvent event) {
            // Only intercept physical wedge key bursts when no TextField holds primary focus.
            final primaryFocus = FocusManager.instance.primaryFocus;
            if (primaryFocus?.context?.widget is EditableText) {
              return KeyEventResult.ignored;
            }
            ref.read(hidBatchScannerProvider.notifier).handleKeyEvent(event);
            return KeyEventResult.ignored;
          },
          child: Column(
            children: <Widget>[
              _TopActionBar(
                heldCount: parkedState.heldCount,
                hasActiveCart: !cart.isEmpty,
                scannerExpanded: _scannerExpanded,
                isHoldBusy: parkedState.isBusy,
                ttsEnabled: ttsConfig.enabled,
                onHoldOrViewPressed: () =>
                    unawaited(_onHoldOrViewPressed(cart.isEmpty)),
                onViewHeldPressed: () =>
                    unawaited(showParkedCartsSheet(context)),
                onToggleScanner: () {
                  setState(() {
                    _scannerExpanded = !_scannerExpanded;
                  });
                },
                onToggleTts: () =>
                    unawaited(ref.read(ttsSettingsProvider.notifier).toggle()),
                onMicPressed: _handleMicPressed,
                onSearchPressed: () => unawaited(_openSearch()),
              ),
              if (_handsFreeExpanded)
                ContinuousVoiceBar(
                  onCloseRequested: () {
                    setState(() {
                      _handsFreeExpanded = false;
                    });
                  },
                ),
              if (!hidBatch.isEmpty)
                BatchScanBanner(
                  totalScans: hidBatch.totalScans,
                  distinctBarcodes: hidBatch.distinctBarcodes,
                  onCommit: () => unawaited(_commitHidBatch()),
                  onClear: () =>
                      ref.read(hidBatchScannerProvider.notifier).clear(),
                ),
              if (_bannerMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.spaceSm,
                    AppTokens.screenMargin,
                    0,
                  ),
                  child: _FeedbackBanner(
                    message: _bannerMessage!,
                    isError: _bannerIsError,
                    unknownBarcode: _unknownBarcode,
                    onDismiss: () {
                      setState(() {
                        _bannerMessage = null;
                        _unknownBarcode = null;
                      });
                    },
                    onAddUnknownProduct: _unknownBarcode == null
                        ? null
                        : () {
                            final code = _unknownBarcode!;
                            setState(() {
                              _bannerMessage = null;
                              _unknownBarcode = null;
                            });
                            unawaited(
                              AppRouter.goToProductForm(
                                context,
                                args: ProductFormArgs(prefilledBarcode: code),
                              ),
                            );
                          },
                  ),
                ),
              if (_scannerExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.spaceSm,
                    AppTokens.screenMargin,
                    0,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    child: ScannerViewport(
                      height: 170,
                      scannerService: widget.scannerService,
                      previewBuilder: widget.scannerPreviewBuilder,
                      onBarcodeDetected: (String code) =>
                          unawaited(_onBarcodeScanned(code)),
                      onManualSearchFallback: () => unawaited(_openSearch()),
                    ),
                  ),
                ),
              if (iconModeEnabled)
                Expanded(
                  child: IconModeBillingView(
                    products: products,
                    cart: cart,
                    onAddProduct: () =>
                        unawaited(AppRouter.goToProductForm(context)),
                  ),
                )
              else ...<Widget>[
                LiveScaleBar(
                  onCaptured: (CartLineEntry entry) {
                    if (entry.isNegativeStockWarning) {
                      setState(() {
                        _bannerMessage =
                            'Low stock warning: ${entry.nameSnapshot} stock dropped below zero.';
                        _bannerIsError = false;
                      });
                    }
                  },
                  onError: (String message) {
                    setState(() {
                      _bannerMessage = message;
                      _bannerIsError = true;
                    });
                  },
                ),
                QuickItemsBar(
                  products: products,
                  onProductTap: (ProductRow product) =>
                      unawaited(showQuickItemSheet(context, product)),
                  onAddProduct: () =>
                      unawaited(AppRouter.goToProductForm(context)),
                ),
                const Divider(height: 1, color: AppColors.borderSubtle),
                Expanded(
                  child: cart.isEmpty
                      ? _EmptyCartView(
                          onSearchPressed: () => unawaited(_openSearch()),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            AppTokens.screenMargin,
                            AppTokens.spaceMd,
                            AppTokens.screenMargin,
                            AppTokens.spaceLg,
                          ),
                          itemCount: cart.lines.length,
                          separatorBuilder: (BuildContext _, int _) =>
                              const SizedBox(height: AppTokens.spaceSm),
                          itemBuilder: (BuildContext context, int index) {
                            final line = cart.lines[index];
                            return _CartLineTile(
                              index: index,
                              line: line,
                              hasNegativeStock: cart
                                  .isNegativeStockForProduct(line.productId),
                              onIncrement: line.isQuantityEditable
                                  ? () => _stepLineQty(line, 1)
                                  : null,
                              onDecrement: line.isQuantityEditable
                                  ? () => _stepLineQty(line, -1)
                                  : null,
                              onRemove: () => ref
                                  .read(cartProvider.notifier)
                                  .removeLine(line.lineId),
                            );
                          },
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _commitHidBatch() async {
    final batch = ref.read(hidBatchScannerProvider.notifier).drainBatch();
    final result = await ref.read(cartProvider.notifier).commitHidBatch(batch);
    if (!mounted) return;
    if (result.unknownBarcodes.isNotEmpty) {
      setState(() {
        _bannerMessage =
            'Committed ${result.committedScans} scans; unknown barcode: "${result.unknownBarcodes.first}".';
        _bannerIsError = true;
        _unknownBarcode = result.unknownBarcodes.first;
      });
    } else if (result.rejectedMessages.isNotEmpty) {
      setState(() {
        _bannerMessage =
            'Committed ${result.committedScans} scans (${result.rejectedMessages.first}).';
        _bannerIsError = true;
        _unknownBarcode = null;
      });
    } else {
      setState(() {
        _bannerMessage = 'Committed ${result.committedScans} scanned item(s).';
        _bannerIsError = false;
        _unknownBarcode = null;
      });
    }
  }

  Future<void> _onHoldOrViewPressed(bool isCartEmpty) async {
    if (isCartEmpty) {
      await showParkedCartsSheet(context);
      return;
    }

    try {
      await ref.read(parkedCartsProvider.notifier).holdCurrentCart();
      if (!mounted) return;
      setState(() {
        _bannerMessage = 'Held current bill for later.';
        _bannerIsError = false;
        _unknownBarcode = null;
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _bannerMessage = error.message;
        _bannerIsError = true;
        _unknownBarcode = null;
      });
    }
  }

  Future<void> _onBarcodeScanned(String rawCode) async {
    final outcome =
        await ref.read(cartProvider.notifier).handleScannedBarcode(rawCode);
    if (!mounted) return;

    switch (outcome) {
      case CartScanAdded(:final line, :final incrementedExisting):
        setState(() {
          _bannerMessage = incrementedExisting
              ? 'Updated ${line.nameSnapshot} (${QuantityFormatter.format(line.qty, line.unit)})'
              : 'Added ${line.nameSnapshot}';
          _bannerIsError = false;
          _unknownBarcode = null;
        });
      case CartScanUnknownBarcode(:final rawCode):
        setState(() {
          _bannerMessage = 'No product matches barcode "$rawCode".';
          _bannerIsError = true;
          _unknownBarcode = rawCode;
        });
      case CartScanRejected(:final failure):
        setState(() {
          _bannerMessage = failure.message;
          _bannerIsError = true;
          _unknownBarcode = null;
        });
    }
  }

  void _handleMicPressed() {
    if (widget.onMicPressed != null) {
      widget.onMicPressed!();
      return;
    }
    unawaited(_openPushToTalkAfterStoppingVad());
  }

  Future<void> _openPushToTalkAfterStoppingVad() async {
    if (_handsFreeExpanded) {
      final vad = ref.read(vadStreamControllerProvider);
      if (vad.isSessionActive || vad.phase == VadSessionPhase.initializing) {
        await vad.stopSession();
      }
    }
    if (!mounted) return;
    await showVoiceDraftSheet(context);
  }

  Future<void> _openSearch({String? unknownBarcode}) async {
    final selected = await showProductSearchSheet(
      context,
      unknownBarcode: unknownBarcode,
    );
    if (!mounted || selected == null) return;
    await showQuickItemSheet(context, selected);
  }

  void _stepLineQty(CartLineEntry line, int direction) {
    final step = line.unit == ProductUnit.piece ? 1 : 250;
    final nextQty = line.qty + (step * direction);
    ref.read(cartProvider.notifier).updateLineQty(line.lineId, nextQty);
  }

  Future<void> _promptPinAndOpenDrawer(BuildContext context) async {
    var enteredPin = '';
    final pin = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Open Cash Drawer'),
          content: TextField(
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onChanged: (String value) => enteredPin = value,
            decoration: const InputDecoration(
              labelText: 'Shopkeeper PIN',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(enteredPin.trim()),
              child: const Text('Open Drawer'),
            ),
          ],
        );
      },
    );
    if (!mounted || pin == null || pin.isEmpty) return;
    try {
      final result =
          await ref.read(cashDrawerProvider.notifier).openManuallyWithPin(pin);
      if (!mounted) return;
      setState(() {
        _bannerMessage = result.message ?? 'Cash drawer opened.';
        _bannerIsError = !result.didKick;
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _bannerMessage = failure.message;
        _bannerIsError = true;
      });
    }
  }

  Future<void> _openPriceListPicker(
    BuildContext context,
    List<PriceListRow> priceLists,
    int? activeListId,
  ) async {
    final picked = await showModalBottomSheet<PriceListRow?>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Counter Price List',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                for (final list in priceLists)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.spaceXs),
                    child: Material(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      child: ListTile(
                        key: ValueKey<String>(
                          'billing_price_list_${list.code}',
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                          side: const BorderSide(color: AppColors.borderSubtle),
                        ),
                        minTileHeight: AppTokens.minTouchTarget,
                        leading: Icon(
                          list.id == activeListId ||
                                  (activeListId == null && list.isDefault)
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          list.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                        subtitle: Text(list.tierType.toUpperCase()),
                        onTap: () => Navigator.of(ctx).pop(list),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || picked == null) return;
    await ref.read(cartProvider.notifier).setActivePriceList(
          picked.isDefault ? null : picked.id,
          priceListName: picked.isDefault ? null : picked.name,
        );
  }
}

class _HeaderPillButton extends StatelessWidget {
  const _HeaderPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isHighlighted = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final bg = isHighlighted ? AppColors.primary : AppColors.surface;
    final fg = isHighlighted ? AppColors.textOnAccent : AppColors.primary;
    final border = isHighlighted ? AppColors.primary : AppColors.borderSubtle;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: Container(
          constraints: const BoxConstraints(
            minHeight: 38,
            minWidth: AppTokens.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopActionBar extends StatelessWidget {
  const _TopActionBar({
    required this.heldCount,
    required this.hasActiveCart,
    required this.scannerExpanded,
    required this.isHoldBusy,
    required this.ttsEnabled,
    required this.onHoldOrViewPressed,
    required this.onViewHeldPressed,
    required this.onToggleScanner,
    required this.onToggleTts,
    required this.onMicPressed,
    required this.onSearchPressed,
  });

  final int heldCount;
  final bool hasActiveCart;
  final bool scannerExpanded;
  final bool isHoldBusy;
  final bool ttsEnabled;
  final VoidCallback onHoldOrViewPressed;
  final VoidCallback onViewHeldPressed;
  final VoidCallback onToggleScanner;
  final VoidCallback onToggleTts;
  final VoidCallback onMicPressed;
  final VoidCallback onSearchPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceXs,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: <Widget>[
              _ActionPill(
                key: const ValueKey<String>('billing_hold_btn'),
                label: hasActiveCart ? 'Hold' : 'Hold ($heldCount)',
                icon: Icons.pause_circle_outline_rounded,
                tone: hasActiveCart ? _PillTone.neutral : _PillTone.cream,
                isLoading: isHoldBusy,
                onPressed: onHoldOrViewPressed,
              ),
              if (hasActiveCart && heldCount > 0)
                _ActionPill(
                  key: const ValueKey<String>('billing_held_list_btn'),
                  label: 'Held ($heldCount)',
                  tone: _PillTone.cream,
                  onPressed: onViewHeldPressed,
                ),
              _ActionPill(
                key: const ValueKey<String>('billing_scan_toggle_btn'),
                label: scannerExpanded ? 'Hide Scan' : 'Scan',
                icon: Icons.qr_code_scanner_outlined,
                tone: scannerExpanded ? _PillTone.primary : _PillTone.neutral,
                onPressed: onToggleScanner,
              ),
              _ActionPill(
                key: const ValueKey<String>('billing_mic_btn'),
                label: 'Mic',
                icon: Icons.mic_none_rounded,
                tone: _PillTone.neutral,
                onPressed: onMicPressed,
              ),
              _ActionPill(
                key: const ValueKey<String>('billing_tts_toggle_btn'),
                label: ttsEnabled ? 'Tally: ON' : 'Tally',
                icon: ttsEnabled
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_outlined,
                tone: ttsEnabled ? _PillTone.primary : _PillTone.neutral,
                onPressed: onToggleTts,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Material(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: InkWell(
              key: const ValueKey<String>('billing_search_btn'),
              onTap: onSearchPressed,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              child: Container(
                height: AppTokens.minTouchTarget,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceMd,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppTokens.spaceSm + 2),
                    Expanded(
                      child: Text(
                        'Search name, Hindi, alias, barcode',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _PillTone { neutral, cream, primary }

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.label,
    required this.tone,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    super.key,
  });

  final String label;
  final _PillTone tone;
  final VoidCallback onPressed;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (tone) {
      _PillTone.primary => (
          AppColors.primary,
          AppColors.primary,
          AppColors.textOnAccent,
        ),
      _PillTone.cream => (
          AppColors.cream,
          AppColors.primaryBorder,
          AppColors.primary,
        ),
      _PillTone.neutral => (
          AppColors.surface,
          AppColors.borderSubtle,
          AppColors.primary,
        ),
    };

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: InkWell(
        onTap: isLoading ? null : onPressed,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: AnimatedContainer(
          duration: AppTokens.motionFast,
          curve: Curves.easeOut,
          constraints: const BoxConstraints(
            minHeight: AppTokens.minTouchTarget,
            minWidth: AppTokens.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (isLoading) ...<Widget>[
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (icon != null) ...<Widget>[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({
    required this.index,
    required this.line,
    required this.hasNegativeStock,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  final int index;
  final CartLineEntry line;
  final bool hasNegativeStock;
  final VoidCallback? onIncrement;
  final VoidCallback? onDecrement;
  final VoidCallback onRemove;

  IconData _unitIcon(ProductUnit unit) => switch (unit) {
        ProductUnit.kg => Icons.scale_outlined,
        ProductUnit.litre => Icons.water_drop_outlined,
        ProductUnit.piece => Icons.inventory_2_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ValueKey<String>('cart_line_tile_$index'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(
          color: hasNegativeStock
              ? AppColors.warningBorder
              : AppColors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: hasNegativeStock
                      ? AppColors.warningSoft
                      : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
                child: Icon(
                  _unitIcon(line.unit),
                  size: 20,
                  color: hasNegativeStock
                      ? AppColors.warning
                      : AppColors.secondary,
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      line.nameSnapshot,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: AppTokens.spaceXs,
                      runSpacing: AppTokens.spaceXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '${QuantityFormatter.format(line.qty, line.unit)} @ '
                          '${PaiseFormatter.format(line.unitPricePaise)}${line.unit.rateSuffix}',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (line.isWeighedLabel)
                          _Badge(
                            label: 'SL#${line.labelId}',
                            background: AppColors.cream,
                            foreground: AppColors.primary,
                          ),
                        if (line.isBudgetLocked)
                          const _Badge(
                            label: '₹ Budget',
                            background: AppColors.cream,
                            foreground: AppColors.primary,
                          ),
                        if (line.appliedTierLabel != null)
                          _Badge(
                            label: line.appliedTierLabel!,
                            background: AppColors.cream,
                            foreground: AppColors.primary,
                          ),
                        if (hasNegativeStock)
                          const _Badge(
                            label: 'Low Stock',
                            background: AppColors.warningSoft,
                            foreground: AppColors.warning,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                PaiseFormatter.format(line.lineTotalPaise),
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          Row(
            children: <Widget>[
              if (line.isQuantityEditable)
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _StepperIconButton(
                        key: ValueKey<String>('cart_line_dec_$index'),
                        icon: Icons.remove_rounded,
                        tooltip: 'Decrease quantity',
                        onPressed: onDecrement,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.spaceSm + 2,
                        ),
                        child: Text(
                          QuantityFormatter.format(line.qty, line.unit),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      _StepperIconButton(
                        key: ValueKey<String>('cart_line_inc_$index'),
                        icon: Icons.add_rounded,
                        tooltip: 'Increase quantity',
                        onPressed: onIncrement,
                      ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Text(
                    line.isWeighedLabel
                        ? 'Weighed sticker price locked'
                        : 'Rupee budget price locked',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (line.isQuantityEditable) const Spacer(),
              Material(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                child: IconButton(
                  key: ValueKey<String>('cart_line_remove_$index'),
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  tooltip: 'Remove item',
                  onPressed: onRemove,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepperIconButton extends StatelessWidget {
  const _StepperIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      constraints: const BoxConstraints(
        minWidth: AppTokens.minTouchTarget,
        minHeight: AppTokens.minTouchTarget,
      ),
      icon: Icon(icon, color: AppColors.primary, size: 20),
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
              fontSize: 10.5,
            ),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({
    required this.message,
    required this.isError,
    required this.onDismiss,
    this.unknownBarcode,
    this.onAddUnknownProduct,
  });

  final String message;
  final bool isError;
  final String? unknownBarcode;
  final VoidCallback onDismiss;
  final VoidCallback? onAddUnknownProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fg = isError ? AppColors.danger : AppColors.primary;
    return Container(
      key: ValueKey<String>(
        isError ? 'billing_error_banner' : 'billing_status_banner',
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceXs + 2,
      ),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.cream,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (unknownBarcode != null && onAddUnknownProduct != null) ...<Widget>[
            const SizedBox(width: AppTokens.spaceXs),
            TextButton(
              key: const ValueKey<String>('billing_unknown_add_product_btn'),
              onPressed: onAddUnknownProduct,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Add Product'),
            ),
          ],
          IconButton(
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 18, color: fg),
            tooltip: 'Dismiss',
          ),
        ],
      ),
    );
  }
}

class _EmptyCartView extends StatelessWidget {
  const _EmptyCartView({required this.onSearchPressed});

  final VoidCallback onSearchPressed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.cream,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  size: 32,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Bill cart is empty',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Tap a quick item above, scan a barcode, or search your catalog.',
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceLg),
              SizedBox(
                height: AppTokens.minTouchTarget,
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('billing_empty_search_btn'),
                  onPressed: onSearchPressed,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primaryBorder),
                    backgroundColor: AppColors.surfaceMuted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceLg,
                    ),
                  ),
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text('Search Catalog'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillingBottomBar extends StatelessWidget {
  const _BillingBottomBar({
    required this.cart,
    required this.ttsEnabled,
    required this.onReadTotal,
    required this.onCheckout,
  });

  final CartState cart;
  final bool ttsEnabled;
  final VoidCallback onReadTotal;
  final VoidCallback? onCheckout;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final checkoutEnabled = onCheckout != null;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: const Border(
          top: BorderSide(color: AppColors.borderSubtle),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceMd,
            AppTokens.screenMargin,
            AppTokens.spaceMd,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      cart.isEmpty
                          ? '0 items'
                          : '${cart.lineCount} line${cart.lineCount == 1 ? '' : 's'}'
                              '${cart.promoDiscountPaise > 0 ? ' • Offer -${PaiseFormatter.format(cart.promoDiscountPaise)}' : ''}'
                              '${cart.hasNegativeStockWarning ? ' • Low stock warning' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: cart.hasNegativeStockWarning
                            ? AppColors.warning
                            : AppColors.textSecondary,
                        fontWeight: cart.hasNegativeStockWarning
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'TOTAL ${PaiseFormatter.format(cart.totalPaise)}',
                        key: const ValueKey<String>('billing_total_text'),
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontSize: 20,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (ttsEnabled && !cart.isEmpty) ...<Widget>[
                const SizedBox(width: AppTokens.spaceXs),
                Material(
                  color: AppColors.cream,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  child: IconButton(
                    key: const ValueKey<String>('billing_tts_read_total_btn'),
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(
                      Icons.volume_up_outlined,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Read bill total aloud',
                    onPressed: onReadTotal,
                  ),
                ),
              ],
              const SizedBox(width: AppTokens.spaceSm),
              SizedBox(
                height: AppTokens.primaryCtaHeight - 2,
                child: FilledButton.icon(
                  key: const ValueKey<String>('billing_checkout_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: checkoutEnabled
                        ? AppColors.primary
                        : const Color(0xFFB5C2B8),
                    foregroundColor: AppColors.textOnAccent,
                    minimumSize: const Size(136, AppTokens.minTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: onCheckout,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                  iconAlignment: IconAlignment.end,
                  label: Text(
                    'CHECKOUT',
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.textOnAccent,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
