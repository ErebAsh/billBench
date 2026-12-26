// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider managing held customer carts (`U5`, `T17`).
final parkedCartsProvider =
    NotifierProvider<ParkedCartsNotifier, ParkedCartsState>(
  ParkedCartsNotifier.new,
);

/// Immutable state representing persisted held/parked customer bills (`U5`).
class ParkedCartsState {
  ParkedCartsState({
    List<ParkedCart> carts = const <ParkedCart>[],
    this.isLoading = false,
    this.isBusy = false,
    this.errorMessage,
  }) : carts = List<ParkedCart>.unmodifiable(carts);

  final List<ParkedCart> carts;
  final bool isLoading;
  final bool isBusy;
  final String? errorMessage;

  int get heldCount => carts.length;

  /// All weighed `SL<id>` label IDs currently locked across held carts (`T4`, `T17`).
  Set<int> get activeParkedLabelIds => <int>{
        for (final cart in carts) ...cart.activeLabelIds,
      };

  ParkedCartsState copyWith({
    List<ParkedCart>? carts,
    bool? isLoading,
    bool? isBusy,
    Object? errorMessage = _sentinel,
  }) {
    return ParkedCartsState(
      carts: carts ?? this.carts,
      isLoading: isLoading ?? this.isLoading,
      isBusy: isBusy ?? this.isBusy,
      errorMessage: errorMessage == _sentinel
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  static const Object _sentinel = Object();
}

/// Coordinates holding and resuming customer carts while keeping `SL` locks,
/// `₹`-budget locks, discounts, and customer bindings intact (`U5`, `T17`).
class ParkedCartsNotifier extends Notifier<ParkedCartsState> {
  int _idSequence = 0;

  @override
  ParkedCartsState build() {
    unawaited(Future<void>.microtask(refresh));
    return ParkedCartsState(isLoading: true);
  }

  ParkedCartStore get _store => ref.read(parkedCartStoreProvider);
  ProductRepository get _productRepo => ref.read(productRepositoryProvider);
  AppClock get _clock => ref.read(appClockProvider);

  /// Reloads held carts from [ParkedCartStore].
  Future<void> refresh() async {
    try {
      final carts = await _listCartsSafe();
      if (!ref.mounted) return;
      state = state.copyWith(
        carts: carts,
        isLoading: false,
        errorMessage: null,
      );
    } on AppFailure catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.message,
      );
    }
  }

  /// Persists the active cart to [ParkedCartStore] and clears `cartProvider` (`U5`).
  Future<ParkedCart> holdCurrentCart() async {
    final activeCart = ref.read(cartProvider);
    if (activeCart.isEmpty) {
      throw const ValidationFailure('Cannot hold an empty cart.');
    }

    state = state.copyWith(isBusy: true, errorMessage: null);
    try {
      final parked = await _persistCartState(activeCart);
      ref.read(cartProvider.notifier).clearCart();
      final updated = await _listCartsSafe();
      if (ref.mounted) {
        state = state.copyWith(
          carts: updated,
          isLoading: false,
          isBusy: false,
        );
      }
      return parked;
    } on AppFailure catch (error) {
      if (ref.mounted) {
        state = state.copyWith(isBusy: false, errorMessage: error.message);
      }
      rethrow;
    }
  }

  /// Restores a held cart (`lines`, budget locks, discount, `SL` locks, customer),
  /// automatically holding any non-empty active cart first (`T17`).
  Future<void> resumeParkedCart(String cartId) async {
    state = state.copyWith(isBusy: true, errorMessage: null);
    try {
      final target = await _store.getParkedCart(cartId);
      if (target == null) {
        throw const ValidationFailure('Held cart is no longer available.');
      }

      final restoredState = await _buildCartStateFromParked(target);
      final currentActive = ref.read(cartProvider);
      if (!currentActive.isEmpty) {
        await _persistCartState(currentActive);
      }

      await _store.removeParkedCart(cartId);
      ref.read(cartProvider.notifier).replaceCartState(restoredState);

      final updated = await _listCartsSafe();
      if (ref.mounted) {
        state = state.copyWith(
          carts: updated,
          isLoading: false,
          isBusy: false,
        );
      }
    } on AppFailure catch (error) {
      if (ref.mounted) {
        state = state.copyWith(isBusy: false, errorMessage: error.message);
      }
      rethrow;
    }
  }

  /// Deletes a held cart by [cartId] without modifying the active cart.
  Future<void> discardParkedCart(String cartId) async {
    state = state.copyWith(isBusy: true, errorMessage: null);
    try {
      await _store.removeParkedCart(cartId);
      final updated = await _listCartsSafe();
      if (ref.mounted) {
        state = state.copyWith(
          carts: updated,
          isLoading: false,
          isBusy: false,
        );
      }
    } on AppFailure catch (error) {
      if (ref.mounted) {
        state = state.copyWith(isBusy: false, errorMessage: error.message);
      }
      rethrow;
    }
  }

  Future<ParkedCart> _persistCartState(CartState cartState) async {
    _idSequence += 1;
    final now = _clock.now();
    final cartId = 'parked_${now.microsecondsSinceEpoch}_$_idSequence';
    final parked = ParkedCart(
      id: cartId,
      createdAt: _clock.nowIsoTimestamp(),
      customerId: cartState.selectedCustomerId,
      customerNameSnapshot: cartState.selectedCustomerName,
      discountPaise: cartState.discountPaise,
      items: <ParkedCartItem>[
        for (final line in cartState.lines) line.toParkedCartItem(),
      ],
    );
    await _store.saveParkedCart(parked);
    return parked;
  }

  Future<CartState> _buildCartStateFromParked(ParkedCart parked) async {
    final stockCache = <int, int?>{};
    final restoredLines = <CartLineEntry>[];

    for (var i = 0; i < parked.items.length; i++) {
      final item = parked.items[i];
      if (!stockCache.containsKey(item.productId)) {
        final product = await _productRepo.getById(item.productId);
        stockCache[item.productId] = product?.stockQty;
      }

      _idSequence += 1;
      final prefix = item.labelId != null ? 'sl_${item.labelId}' : 'resumed';
      restoredLines.add(
        CartLineEntry.fromParkedItem(
          item,
          lineId: '${prefix}_${_idSequence}_$i',
          availableStockQty: stockCache[item.productId],
        ),
      );
    }

    return CartState(
      lines: restoredLines,
      discountPaise: parked.discountPaise,
      selectedCustomerId: parked.customerId,
      selectedCustomerName: parked.customerNameSnapshot,
    );
  }

  Future<List<ParkedCart>> _listCartsSafe() async {
    try {
      return await _store.listParkedCarts();
    } on MissingPluginException {
      return const <ParkedCart>[];
    } on UnimplementedError {
      return const <ParkedCart>[];
    }
  }
}
