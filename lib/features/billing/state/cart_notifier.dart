// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/cart_recovery_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/price_tier_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/scheme_repository.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for active billing cart mutations and scan guards.
final cartProvider = NotifierProvider<CartNotifier, CartState>(
  CartNotifier.new,
);

/// Atomic outcome returned by [CartNotifier.commitHidBatch] (`Phase 90`).
class HidBatchCommitResult {
  const HidBatchCommitResult({
    required this.committedScans,
    required this.unknownBarcodes,
    required this.rejectedMessages,
  });

  final int committedScans;
  final List<String> unknownBarcodes;
  final List<String> rejectedMessages;
}

/// Manages active bill cart lines, `SP`/`SL`/EAN barcode scans (`T3`, `T4`, `T5`),
/// discount bounds (`T8`), and non-blocking negative-stock warnings (`F13`).
class CartNotifier extends Notifier<CartState> {
  int _lineSequence = 0;
  bool _mutatedLocally = false;
  Future<void> _persistChain = Future<void>.value();
  Map<int, List<PriceSlabRule>> _rulesByProduct =
      const <int, List<PriceSlabRule>>{};
  List<PromoSchemeDefinition> _activeSchemes =
      const <PromoSchemeDefinition>[];

  /// Resolves once all queued SQLite cart crash-recovery writes complete (`Phase 84`).
  Future<void> get pendingPersistence => _persistChain;

  @override
  CartState build() {
    _mutatedLocally = false;
    _rulesByProduct = const <int, List<PriceSlabRule>>{};
    _activeSchemes = const <PromoSchemeDefinition>[];
    ref.listen<AsyncValue<Map<int, List<PriceSlabRule>>>>(
      activePriceRulesMapProvider,
      (_, AsyncValue<Map<int, List<PriceSlabRule>>> next) {
        final data = next.asData?.value;
        if (data == null) return;
        _rulesByProduct = data;
        if (ref.mounted && state.lines.isNotEmpty) {
          _setCartLinesWithoutMutatingTimestamp(state.lines);
        }
      },
      fireImmediately: true,
    );
    ref.listen<AsyncValue<List<PromoSchemeDefinition>>>(
      activeSchemesProvider,
      (_, AsyncValue<List<PromoSchemeDefinition>> next) {
        final data = next.asData?.value;
        if (data == null) return;
        _activeSchemes = data;
        if (ref.mounted && state.lines.isNotEmpty) {
          _setCartLinesWithoutMutatingTimestamp(state.lines);
        }
      },
      fireImmediately: true,
    );
    unawaited(restoreActiveCart());
    return CartState();
  }

  ProductRepository get _productRepo => ref.read(productRepositoryProvider);
  LabelRepository get _labelRepo => ref.read(labelRepositoryProvider);
  ParkedCartStore get _parkedStore => ref.read(parkedCartStoreProvider);
  CartRecoveryRepository get _recoveryRepo =>
      ref.read(cartRecoveryRepositoryProvider);
  PriceTierRepository get _priceTierRepo =>
      ref.read(priceTierRepositoryProvider);
  SchemeRepository get _schemeRepo => ref.read(schemeRepositoryProvider);

  /// Restores any SQLite-persisted active cart left after an unexpected OS kill
  /// unless the merchant already mutated the cart or [force] is `true`.
  Future<bool> restoreActiveCart({bool force = false}) async {
    try {
      final restored = await _recoveryRepo.loadActiveCart();
      if (restored == null) return false;
      if (!force && (_mutatedLocally || !ref.mounted)) return false;
      state = restored;
      return true;
    } on Object {
      return false;
    }
  }

  void _enqueuePersist(CartState snapshot) {
    _persistChain = _persistChain.then((_) async {
      try {
        await _recoveryRepo.saveActiveCart(snapshot);
      } on Object {
        // Ignore late writes if database was closed during teardown.
      }
    });
  }

  /// Standard single-scan increment in base integer units (`1 pc`, `1000 g`, `1000 ml`).
  static int defaultScanQtyForUnit(ProductUnit unit) => switch (unit) {
        ProductUnit.piece => 1,
        ProductUnit.kg || ProductUnit.litre => 1000,
      };

  /// Commits aggregated HID barcode counts atomically (`Phase 90`): all valid
  /// barcodes resolve and stage in memory before a single immutable cart update.
  Future<HidBatchCommitResult> commitHidBatch(
    Map<String, int> aggregatedCounts,
  ) async {
    if (aggregatedCounts.isEmpty) {
      return const HidBatchCommitResult(
        committedScans: 0,
        unknownBarcodes: <String>[],
        rejectedMessages: <String>[],
      );
    }

    var workingLines = List<CartLineEntry>.from(state.lines);
    final parkedCarts = await _listParkedCartsSafe();
    final parkedLabelIds = <int>{
      for (final p in parkedCarts) ...p.activeLabelIds,
    };

    var committedScans = 0;
    final unknownBarcodes = <String>[];
    final rejectedMessages = <String>[];

    for (final entry in aggregatedCounts.entries) {
      final rawCode = entry.key.trim();
      final scanCount = entry.value;
      if (rawCode.isEmpty || scanCount <= 0) continue;

      final ParsedBarcode parsed;
      try {
        parsed = BarcodeParser.parse(rawCode);
      } on AppFailure catch (error) {
        rejectedMessages.add(error.message);
        continue;
      }

      switch (parsed) {
        case WeighedLabelBarcode(:final labelId, :final code):
          if (scanCount > 1) {
            rejectedMessages.add('Weighed label $code can only be scanned once.');
            continue;
          }
          final detail = await _labelRepo.getDetailByCode(code);
          if (detail == null) {
            unknownBarcodes.add(code);
            continue;
          }
          if (!detail.product.active) {
            rejectedMessages.add('${detail.product.name} is inactive.');
            continue;
          }
          if (detail.isSold ||
              parkedLabelIds.contains(labelId) ||
              workingLines.any((CartLineEntry l) => l.labelId == labelId)) {
            rejectedMessages.add('Label $code is already locked or sold.');
            continue;
          }
          workingLines.add(
            CartLineEntry(
              lineId: _nextLineId('sl_$labelId'),
              productId: detail.product.id,
              nameSnapshot: detail.product.name,
              unit: ProductUnit.fromDbValue(detail.product.unit),
              unitPricePaise: detail.product.pricePaise,
              qty: detail.label.qty,
              labelId: labelId,
              lockedLineTotalPaise: detail.label.pricePaise,
              availableStockQty: detail.product.stockQty,
            ),
          );
          committedScans += 1;

        case ShopPackBarcode(:final productId, :final code):
          final product = await _productRepo.getById(productId);
          if (product == null || !product.active) {
            unknownBarcodes.add(code);
            continue;
          }
          workingLines = _mergeScannedProductBatch(
            workingLines,
            product: product,
            scanCount: scanCount,
          );
          committedScans += scanCount;

        case ManufacturerBarcode(:final code):
          final product = await _productRepo.findByBarcode(
            code,
            activeOnly: true,
          );
          if (product == null) {
            unknownBarcodes.add(code);
            continue;
          }
          workingLines = _mergeScannedProductBatch(
            workingLines,
            product: product,
            scanCount: scanCount,
          );
          committedScans += scanCount;
      }
    }

    if (committedScans > 0) {
      _updateLines(workingLines);
    }

    return HidBatchCommitResult(
      committedScans: committedScans,
      unknownBarcodes: List<String>.unmodifiable(unknownBarcodes),
      rejectedMessages: List<String>.unmodifiable(rejectedMessages),
    );
  }

  List<CartLineEntry> _mergeScannedProductBatch(
    List<CartLineEntry> workingLines, {
    required ProductRow product,
    required int scanCount,
  }) {
    final unit = ProductUnit.fromDbValue(product.unit);
    final increment = defaultScanQtyForUnit(unit) * scanCount;
    for (var i = 0; i < workingLines.length; i++) {
      final line = workingLines[i];
      if (line.productId == product.id && line.isQuantityEditable) {
        workingLines[i] = line.copyWith(
          qty: line.qty + increment,
          unitPricePaise: product.pricePaise,
          availableStockQty: product.stockQty,
        );
        return workingLines;
      }
    }
    workingLines.add(
      CartLineEntry(
        lineId: _nextLineId('prod_${product.id}'),
        productId: product.id,
        nameSnapshot: product.name,
        unit: unit,
        unitPricePaise: product.pricePaise,
        qty: increment,
        availableStockQty: product.stockQty,
        baseRetailPricePaise: product.pricePaise,
      ),
    );
    return workingLines;
  }

  /// Resolves a scanned or typed barcode into an immutable cart mutation (`T3`, `T4`, `T5`).
  Future<BarcodeScanOutcome> handleScannedBarcode(String raw) async {
    final ParsedBarcode parsed;
    try {
      parsed = BarcodeParser.parse(raw);
    } on AppFailure catch (error) {
      return CartScanRejected(error);
    }

    switch (parsed) {
      case WeighedLabelBarcode(:final labelId, :final code):
        return _handleWeighedLabelScan(labelId: labelId, code: code);
      case ShopPackBarcode(:final productId, :final code):
        final product = await _productRepo.getById(productId);
        if (product == null || !product.active) {
          return CartScanUnknownBarcode(code);
        }
        return _incrementOrAddProductLine(product);
      case ManufacturerBarcode(:final code):
        final product = await _productRepo.findByBarcode(
          code,
          activeOnly: true,
        );
        if (product == null) {
          return CartScanUnknownBarcode(code);
        }
        return _incrementOrAddProductLine(product);
    }
  }

  /// Adds an unlabelled/loose product quantity or `₹`-budget locked line (`F8`, `T15`).
  CartLineEntry addManualProduct(
    ProductRow product, {
    required int qty,
    int? lockedBudgetPaise,
  }) {
    if (!product.active) {
      throw ValidationFailure('${product.name} is inactive.');
    }
    if (qty <= 0) {
      throw const ValidationFailure('Quantity must be greater than zero.');
    }
    if (lockedBudgetPaise != null && lockedBudgetPaise < 0) {
      throw const ValidationFailure('Budget total cannot be negative.');
    }

    final unit = ProductUnit.fromDbValue(product.unit);

    if (lockedBudgetPaise != null) {
      final entry = CartLineEntry(
        lineId: _nextLineId('budget_${product.id}'),
        productId: product.id,
        nameSnapshot: product.name,
        unit: unit,
        unitPricePaise: product.pricePaise,
        qty: qty,
        isBudgetLocked: true,
        lockedLineTotalPaise: lockedBudgetPaise,
        availableStockQty: product.stockQty,
      );
      _updateLines(<CartLineEntry>[...state.lines, entry]);
      return entry;
    }

    return _incrementOrAddProductLine(product, stepQty: qty).line;
  }

  /// Updates quantity of an editable (non-`SL`, non-budget-locked) cart line.
  void updateLineQty(String lineId, int nextQty) {
    final index = state.lines.indexWhere((CartLineEntry l) => l.lineId == lineId);
    if (index == -1) {
      throw const ValidationFailure('Cart line not found.');
    }
    final existing = state.lines[index];
    if (!existing.isQuantityEditable) {
      throw const ValidationFailure(
        'Weighed SL and budget-locked lines cannot have quantity edited.',
      );
    }

    if (nextQty <= 0) {
      removeLine(lineId);
      return;
    }

    final updated = List<CartLineEntry>.from(state.lines);
    updated[index] = existing.copyWith(qty: nextQty);
    _updateLines(updated);
  }

  /// Removes a single line from the active cart, clamping any excess discount.
  void removeLine(String lineId) {
    final updated = <CartLineEntry>[
      for (final line in state.lines)
        if (line.lineId != lineId) line,
    ];
    if (updated.length == state.lines.length) {
      throw const ValidationFailure('Cart line not found.');
    }
    _updateLines(updated);
  }

  /// Sets bill discount strictly within `0 <= discountPaise <= subtotalPaise` (`T8`).
  void setDiscountPaise(int discountPaise) {
    if (discountPaise < 0) {
      throw const ValidationFailure('Discount cannot be negative.');
    }
    final subtotal = state.subtotalPaise;
    if (discountPaise > subtotal) {
      throw const ValidationFailure('Discount cannot exceed bill subtotal.');
    }
    _mutatedLocally = true;
    final nextManual = discountPaise > state.promoDiscountPaise
        ? discountPaise - state.promoDiscountPaise
        : 0;
    final nextPromo = discountPaise < state.promoDiscountPaise
        ? discountPaise
        : state.promoDiscountPaise;
    final next = state.copyWith(
      discountPaise: discountPaise,
      manualDiscountPaise: nextManual,
      promoDiscountPaise: nextPromo,
    );
    state = next;
    _enqueuePersist(next);
  }

  /// Binds or clears the selected customer for Khata / receipt context and
  /// applies any customer-specific price tier asynchronously.
  void selectCustomer(int? customerId, {String? customerName}) {
    if (customerId != null && customerId <= 0) {
      throw const ValidationFailure('Customer ID must be positive.');
    }
    _mutatedLocally = true;
    final next = state.copyWith(
      selectedCustomerId: customerId,
      selectedCustomerName: customerId == null ? null : customerName,
      activePriceListId: customerId == null ? null : state.activePriceListId,
      activePriceListName:
          customerId == null ? null : state.activePriceListName,
    );
    state = next;
    _enqueuePersist(next);
    if (customerId != null) {
      unawaited(_syncCustomerPriceList(customerId));
    } else if (state.lines.isNotEmpty) {
      _updateLines(_applyTierResolution(state.lines, activePriceListId: null));
    }
  }

  /// Switches the active counter price list (e.g. `Retail` vs `Wholesale`) and
  /// reprices all editable cart lines atomically while leaving `SL` and budget
  /// locks untouched (`Phase 115`).
  Future<void> setActivePriceList(
    int? priceListId, {
    String? priceListName,
  }) async {
    await refreshPricingAndSchemes();
    if (!ref.mounted) return;
    _mutatedLocally = true;
    final next = _buildRepricedCartState(
      state.lines,
      activePriceListId: priceListId,
      activePriceListName: priceListId == null ? null : priceListName,
    );
    state = next;
    _enqueuePersist(next);
  }

  /// Reloads active price-tier rules and promotional schemes from SQLite and
  /// refreshes active cart pricing cleanly (`Phase 115`, `Phase 116`).
  Future<void> refreshPricingAndSchemes() async {
    try {
      _rulesByProduct = await _priceTierRepo.loadAllActiveRulesByProduct();
    } on Object {
      // Keep cached rules if DB lookup fails in minimal mock harnesses.
    }
    try {
      _activeSchemes = await _schemeRepo.loadSchemes(activeOnly: true);
    } on Object {
      // Keep cached schemes if DB lookup fails in minimal mock harnesses.
    }
    if (!ref.mounted || state.lines.isEmpty) return;
    _setCartLinesWithoutMutatingTimestamp(state.lines);
  }

  Future<void> _syncCustomerPriceList(int customerId) async {
    try {
      final assigned = await _priceTierRepo.getCustomerPriceList(customerId);
      if (!ref.mounted || state.selectedCustomerId != customerId) return;
      await setActivePriceList(
        assigned?.id,
        priceListName: assigned?.name,
      );
    } on Object {
      // Ignore if DB was torn down or price tables are unavailable.
    }
  }

  /// Replaces active cart state (e.g., when resuming a held cart in Phase 28).
  void replaceCartState(CartState nextState) {
    // Re-validate total bounds so restored state never carries invalid discount.
    computeBillTotals(
      <CartLine>[for (final line in nextState.lines) line.toCartLine()],
      nextState.discountPaise,
      allowEmptyCart: nextState.lines.isEmpty,
    );
    _mutatedLocally = true;
    state = nextState;
    _enqueuePersist(nextState);
  }

  /// Loads resolved pre-order lines into the active cart for checkout without
  /// deducting stock until checkout finalizes (`Phase 167`).
  void loadFromPreorder({
    required int preorderId,
    required List<CartLine> cartLines,
    required Map<int, int> stockByProduct,
    int? customerId,
    String? customerName,
  }) {
    final entries = <CartLineEntry>[
      for (final line in cartLines)
        CartLineEntry(
          lineId: _nextLineId('po_${preorderId}_${line.productId}'),
          productId: line.productId,
          nameSnapshot: line.nameSnapshot,
          unit: line.unit,
          unitPricePaise: line.unitPricePaise,
          qty: line.qty,
          isBudgetLocked: line.lockedLineTotalPaise != null,
          lockedLineTotalPaise: line.lockedLineTotalPaise,
          availableStockQty: stockByProduct[line.productId],
          baseRetailPricePaise: line.unitPricePaise,
        ),
    ];
    final nextState = _buildRepricedCartState(
      entries,
      activePriceListId: null,
      activePriceListName: null,
    ).copyWith(
      selectedCustomerId: customerId,
      selectedCustomerName: customerName,
      sourcePreorderId: preorderId,
    );
    _mutatedLocally = true;
    state = nextState;
    _enqueuePersist(nextState);
    if (customerId != null) {
      unawaited(_syncCustomerPriceList(customerId));
    }
  }

  /// Clears all cart lines, discount, and customer binding cleanly.
  void clearCart() {
    _mutatedLocally = true;
    state = CartState();
    _enqueuePersist(state);
  }

  Future<BarcodeScanOutcome> _handleWeighedLabelScan({
    required int labelId,
    required String code,
  }) async {
    final detail = await _labelRepo.getDetailByCode(code);
    if (detail == null) {
      return CartScanUnknownBarcode(code);
    }
    if (!detail.product.active) {
      return CartScanRejected(
        ValidationFailure('${detail.product.name} is inactive.'),
      );
    }
    if (detail.isSold) {
      return CartScanRejected(
        DuplicateLabelFailure(
          'Label $code was already sold on Bill #${detail.label.soldBillId}.',
          labelCode: code,
          soldBillId: detail.label.soldBillId,
        ),
      );
    }
    if (state.activeLabelIds.contains(labelId)) {
      return CartScanRejected(
        DuplicateLabelFailure(
          'Label $code is already in this cart.',
          labelCode: code,
        ),
      );
    }

    final parkedCarts = await _listParkedCartsSafe();
    for (final parked in parkedCarts) {
      if (parked.activeLabelIds.contains(labelId)) {
        return CartScanRejected(
          DuplicateLabelFailure(
            'Label $code is already locked in a held cart.',
            labelCode: code,
          ),
        );
      }
    }

    final unit = ProductUnit.fromDbValue(detail.product.unit);
    final entry = CartLineEntry(
      lineId: _nextLineId('sl_$labelId'),
      productId: detail.product.id,
      nameSnapshot: detail.product.name,
      unit: unit,
      unitPricePaise: detail.product.pricePaise,
      qty: detail.label.qty,
      labelId: labelId,
      lockedLineTotalPaise: detail.label.pricePaise,
      availableStockQty: detail.product.stockQty,
    );
    _updateLines(<CartLineEntry>[...state.lines, entry]);
    return CartScanAdded(entry);
  }

  CartScanAdded _incrementOrAddProductLine(
    ProductRow product, {
    int? stepQty,
  }) {
    final unit = ProductUnit.fromDbValue(product.unit);
    final increment = stepQty ?? defaultScanQtyForUnit(unit);
    final updated = List<CartLineEntry>.from(state.lines);

    for (var i = 0; i < updated.length; i++) {
      final line = updated[i];
      if (line.productId == product.id && line.isQuantityEditable) {
        final merged = line.copyWith(
          qty: line.qty + increment,
          unitPricePaise: product.pricePaise,
          baseRetailPricePaise: product.pricePaise,
          availableStockQty: product.stockQty,
        );
        updated[i] = merged;
        _updateLines(updated);
        return CartScanAdded(merged, incrementedExisting: true);
      }
    }

    final entry = CartLineEntry(
      lineId: _nextLineId('prod_${product.id}'),
      productId: product.id,
      nameSnapshot: product.name,
      unit: unit,
      unitPricePaise: product.pricePaise,
      qty: increment,
      availableStockQty: product.stockQty,
      baseRetailPricePaise: product.pricePaise,
    );
    updated.add(entry);
    _updateLines(updated);
    return CartScanAdded(entry);
  }

  void _updateLines(List<CartLineEntry> nextLines) {
    _mutatedLocally = true;
    final next = _buildRepricedCartState(
      nextLines,
      activePriceListId: state.activePriceListId,
      activePriceListName: state.activePriceListName,
    );
    state = next;
    _enqueuePersist(next);
  }

  void _setCartLinesWithoutMutatingTimestamp(List<CartLineEntry> inputLines) {
    state = _buildRepricedCartState(
      inputLines,
      activePriceListId: state.activePriceListId,
      activePriceListName: state.activePriceListName,
    );
  }

  CartState _buildRepricedCartState(
    List<CartLineEntry> inputLines, {
    required int? activePriceListId,
    required String? activePriceListName,
  }) {
    final repricedLines = _applyTierResolution(
      inputLines,
      activePriceListId: activePriceListId,
    );
    final nextSubtotal = computeBillTotals(
      <CartLine>[for (final line in repricedLines) line.toCartLine()],
      0,
      allowEmptyCart: true,
    ).subtotalPaise;

    var promoDiscount = 0;
    var appliedSchemes = const <AppliedSchemeApplication>[];
    if (_activeSchemes.isNotEmpty && repricedLines.isNotEmpty) {
      final eval = SchemeEngine.evaluate(
        items: <SchemeCartItem>[
          for (final line in repricedLines)
            SchemeCartItem(
              lineId: line.lineId,
              productId: line.productId,
              nameSnapshot: line.nameSnapshot,
              unit: line.unit,
              unitPricePaise: line.unitPricePaise,
              qty: line.qty,
              isLockedSnapshot: !line.isQuantityEditable,
              lockedTotalPaise: line.lockedLineTotalPaise,
            ),
        ],
        schemes: _activeSchemes,
        at: ref.read(appClockProvider).now(),
      );
      promoDiscount = eval.totalDiscountPaise;
      appliedSchemes = eval.appliedSchemes;
    }

    final clampedManual = state.manualDiscountPaise > nextSubtotal
        ? nextSubtotal
        : state.manualDiscountPaise;
    final maxAdditionalPromo = nextSubtotal - clampedManual;
    final clampedPromo =
        promoDiscount > maxAdditionalPromo ? maxAdditionalPromo : promoDiscount;
    final combinedDiscount = clampedManual + clampedPromo;

    return state.copyWith(
      lines: repricedLines,
      discountPaise: combinedDiscount,
      manualDiscountPaise: clampedManual,
      promoDiscountPaise: clampedPromo,
      appliedSchemes: appliedSchemes,
      activePriceListId: activePriceListId,
      activePriceListName: activePriceListName,
    );
  }

  List<CartLineEntry> _applyTierResolution(
    List<CartLineEntry> inputLines, {
    required int? activePriceListId,
  }) {
    if (inputLines.isEmpty) return inputLines;
    if (_rulesByProduct.isEmpty && activePriceListId == null) {
      var hasPreviouslyDiscounted = false;
      for (final line in inputLines) {
        if (line.baseRetailPricePaise != null &&
            line.unitPricePaise != line.baseRetailPricePaise) {
          hasPreviouslyDiscounted = true;
          break;
        }
      }
      if (!hasPreviouslyDiscounted) return inputLines;
    }

    final clock = ref.read(appClockProvider);
    final tierInputs = <CartTierItemInput>[
      for (final line in inputLines)
        CartTierItemInput(
          lineId: line.lineId,
          productId: line.productId,
          unit: line.unit,
          baseRetailPricePaise: line.effectiveBaseRetailPricePaise,
          qty: line.qty,
          isLockedSnapshot: !line.isQuantityEditable,
          lockedTotalPaise: line.lockedLineTotalPaise,
        ),
    ];

    final resolved = TierResolver.resolveCart(
      items: tierInputs,
      rulesByProductId: _rulesByProduct,
      at: clock.now(),
      activePriceListId: activePriceListId,
    );

    return <CartLineEntry>[
      for (final line in inputLines)
        () {
          final r = resolved.linesById[line.lineId];
          if (r == null || r.isLockedSnapshot) return line;
          return line.copyWith(
            unitPricePaise: r.effectiveUnitPricePaise,
            baseRetailPricePaise: r.baseRetailUnitPricePaise,
            appliedTierLabel: r.appliedRule?.priceListName,
          );
        }(),
    ];
  }

  Future<List<ParkedCart>> _listParkedCartsSafe() async {
    try {
      return await _parkedStore.listParkedCarts();
    } on MissingPluginException {
      return const <ParkedCart>[];
    } on UnimplementedError {
      return const <ParkedCart>[];
    }
  }

  String _nextLineId(String prefix) {
    _lineSequence += 1;
    return '${prefix}_$_lineSequence';
  }
}
