// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';

/// Immutable UI/state representation of a single item in the active bill cart.
class CartLineEntry {
  const CartLineEntry({
    required this.lineId,
    required this.productId,
    required this.nameSnapshot,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    this.labelId,
    this.isBudgetLocked = false,
    this.lockedLineTotalPaise,
    this.availableStockQty,
    this.baseRetailPricePaise,
    this.appliedTierLabel,
    this.overrideBatchId,
  });

  factory CartLineEntry.fromParkedItem(
    ParkedCartItem item, {
    required String lineId,
    int? availableStockQty,
  }) {
    return CartLineEntry(
      lineId: lineId,
      productId: item.productId,
      nameSnapshot: item.nameSnapshot,
      unit: item.unit,
      unitPricePaise: item.unitPricePaise,
      qty: item.qty,
      labelId: item.labelId,
      isBudgetLocked: item.isBudgetLocked,
      lockedLineTotalPaise: item.lockedLineTotalPaise,
      availableStockQty: availableStockQty,
    );
  }

  final String lineId;
  final int productId;
  final String nameSnapshot;
  final ProductUnit unit;
  final int unitPricePaise;
  final int qty;
  final int? labelId;
  final bool isBudgetLocked;
  final int? lockedLineTotalPaise;
  final int? availableStockQty;

  /// Original catalog retail unit price preserved across wholesale/slab repricing.
  final int? baseRetailPricePaise;
  final String? appliedTierLabel;

  /// Optional explicit lot ID overriding automatic FEFO selection at checkout (`Phase 159`).
  final int? overrideBatchId;

  int get effectiveBaseRetailPricePaise =>
      baseRetailPricePaise ?? unitPricePaise;

  bool get isWeighedLabel => labelId != null;

  /// Only standard unlabelled/packed lines allow inline qty increments;
  /// `SL` weighed packs (`T11`) and `₹`-budget orders (`T15`) keep immutable totals.
  bool get isQuantityEditable => !isWeighedLabel && !isBudgetLocked;

  bool get isNegativeStockWarning =>
      availableStockQty != null && (availableStockQty! - qty) < 0;

  int get lineTotalPaise => toCartLine().resolveLineTotalPaise();

  CartLine toCartLine() => CartLine(
        productId: productId,
        nameSnapshot: nameSnapshot,
        unit: unit,
        unitPricePaise: unitPricePaise,
        qty: qty,
        labelId: labelId,
        lockedLineTotalPaise: lockedLineTotalPaise,
        overrideBatchId: overrideBatchId,
      );

  ParkedCartItem toParkedCartItem() => ParkedCartItem.fromCartLine(
        toCartLine(),
        isBudgetLocked: isBudgetLocked,
      );

  CartLineEntry copyWith({
    String? lineId,
    int? productId,
    String? nameSnapshot,
    ProductUnit? unit,
    int? unitPricePaise,
    int? qty,
    Object? labelId = _sentinel,
    bool? isBudgetLocked,
    Object? lockedLineTotalPaise = _sentinel,
    Object? availableStockQty = _sentinel,
    Object? baseRetailPricePaise = _sentinel,
    Object? appliedTierLabel = _sentinel,
    Object? overrideBatchId = _sentinel,
  }) {
    return CartLineEntry(
      lineId: lineId ?? this.lineId,
      productId: productId ?? this.productId,
      nameSnapshot: nameSnapshot ?? this.nameSnapshot,
      unit: unit ?? this.unit,
      unitPricePaise: unitPricePaise ?? this.unitPricePaise,
      qty: qty ?? this.qty,
      labelId: labelId == _sentinel ? this.labelId : labelId as int?,
      isBudgetLocked: isBudgetLocked ?? this.isBudgetLocked,
      lockedLineTotalPaise: lockedLineTotalPaise == _sentinel
          ? this.lockedLineTotalPaise
          : lockedLineTotalPaise as int?,
      availableStockQty: availableStockQty == _sentinel
          ? this.availableStockQty
          : availableStockQty as int?,
      baseRetailPricePaise: baseRetailPricePaise == _sentinel
          ? this.baseRetailPricePaise
          : baseRetailPricePaise as int?,
      appliedTierLabel: appliedTierLabel == _sentinel
          ? this.appliedTierLabel
          : appliedTierLabel as String?,
      overrideBatchId: overrideBatchId == _sentinel
          ? this.overrideBatchId
          : overrideBatchId as int?,
    );
  }

  static const Object _sentinel = Object();
}

/// Sealed result returned by [CartNotifier.handleScannedBarcode].
sealed class BarcodeScanOutcome {
  const BarcodeScanOutcome();
}

final class CartScanAdded extends BarcodeScanOutcome {
  const CartScanAdded(
    this.line, {
    this.incrementedExisting = false,
  });

  final CartLineEntry line;
  final bool incrementedExisting;
}

final class CartScanUnknownBarcode extends BarcodeScanOutcome {
  const CartScanUnknownBarcode(this.rawCode);

  final String rawCode;
}

final class CartScanRejected extends BarcodeScanOutcome {
  const CartScanRejected(this.failure);

  final AppFailure failure;
}

/// Immutable active billing cart state enforcing integer-paise math and `SL` locks.
class CartState {
  CartState({
    List<CartLineEntry> lines = const <CartLineEntry>[],
    this.discountPaise = 0,
    int? manualDiscountPaise,
    this.promoDiscountPaise = 0,
    List<AppliedSchemeApplication> appliedSchemes =
        const <AppliedSchemeApplication>[],
    this.selectedCustomerId,
    this.selectedCustomerName,
    this.activePriceListId,
    this.activePriceListName,
    this.sourcePreorderId,
  })  : lines = List<CartLineEntry>.unmodifiable(lines),
        manualDiscountPaise = manualDiscountPaise ?? discountPaise,
        appliedSchemes =
            List<AppliedSchemeApplication>.unmodifiable(appliedSchemes);

  final List<CartLineEntry> lines;
  final int discountPaise;
  final int manualDiscountPaise;
  final int promoDiscountPaise;
  final List<AppliedSchemeApplication> appliedSchemes;
  final int? selectedCustomerId;
  final String? selectedCustomerName;
  final int? activePriceListId;
  final String? activePriceListName;
  final int? sourcePreorderId;

  bool get isEmpty => lines.isEmpty;

  int get lineCount => lines.length;

  /// Active weighed `SL<id>` IDs locked in this cart (`T4`).
  Set<int> get activeLabelIds => <int>{
        for (final line in lines)
          if (line.labelId != null) line.labelId!,
      };

  BillTotals get totals => computeBillTotals(
        <CartLine>[for (final line in lines) line.toCartLine()],
        discountPaise,
        allowEmptyCart: true,
      );

  int get subtotalPaise => totals.subtotalPaise;

  int get totalPaise => totals.totalPaise;

  /// Combined quantity across all cart lines referencing [productId].
  int totalQtyForProduct(int productId) {
    var total = 0;
    for (final line in lines) {
      if (line.productId == productId) {
        total += line.qty;
      }
    }
    return total;
  }

  /// Non-blocking negative stock check (`F13`) for [productId].
  bool isNegativeStockForProduct(int productId) {
    int? stock;
    for (final line in lines) {
      if (line.productId == productId && line.availableStockQty != null) {
        stock = line.availableStockQty;
        break;
      }
    }
    if (stock == null) return false;
    return (stock - totalQtyForProduct(productId)) < 0;
  }

  /// True when any line in the cart pushes product stock below zero (`F13`).
  bool get hasNegativeStockWarning {
    final checked = <int>{};
    for (final line in lines) {
      if (checked.add(line.productId) &&
          isNegativeStockForProduct(line.productId)) {
        return true;
      }
    }
    return false;
  }

  CartState copyWith({
    List<CartLineEntry>? lines,
    int? discountPaise,
    int? manualDiscountPaise,
    int? promoDiscountPaise,
    List<AppliedSchemeApplication>? appliedSchemes,
    Object? selectedCustomerId = _sentinel,
    Object? selectedCustomerName = _sentinel,
    Object? activePriceListId = _sentinel,
    Object? activePriceListName = _sentinel,
    Object? sourcePreorderId = _sentinel,
  }) {
    return CartState(
      lines: lines ?? this.lines,
      discountPaise: discountPaise ?? this.discountPaise,
      manualDiscountPaise: manualDiscountPaise ?? this.manualDiscountPaise,
      promoDiscountPaise: promoDiscountPaise ?? this.promoDiscountPaise,
      appliedSchemes: appliedSchemes ?? this.appliedSchemes,
      selectedCustomerId: selectedCustomerId == _sentinel
          ? this.selectedCustomerId
          : selectedCustomerId as int?,
      selectedCustomerName: selectedCustomerName == _sentinel
          ? this.selectedCustomerName
          : selectedCustomerName as String?,
      activePriceListId: activePriceListId == _sentinel
          ? this.activePriceListId
          : activePriceListId as int?,
      activePriceListName: activePriceListName == _sentinel
          ? this.activePriceListName
          : activePriceListName as String?,
      sourcePreorderId: sourcePreorderId == _sentinel
          ? this.sourcePreorderId
          : sourcePreorderId as int?,
    );
  }

  static const Object _sentinel = Object();
}
