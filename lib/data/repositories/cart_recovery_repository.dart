// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for SQLite-backed active cart persistence (`Phase 84`).
final cartRecoveryRepositoryProvider = Provider<CartRecoveryRepository>((Ref ref) {
  return CartRecoveryRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Persists active billing cart headers and line snapshots inside SQLite so an
/// unexpected OS process kill or battery drain mid-bill restores exact items,
/// `₹`-budget locks, discounts, and `SL` label locks (`Phase 84`).
class CartRecoveryRepository {
  CartRecoveryRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static const int singletonHeaderId = 1;

  final AppDatabase db;
  final AppClock clock;

  /// Atomically replaces the persisted active cart state in SQLite.
  Future<void> saveActiveCart(CartState state) {
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<void>(() async {
      await db.delete(db.activeCartLines).go();
      await db.delete(db.activeCartHeaders).go();

      if (state.isEmpty && state.selectedCustomerId == null) {
        return;
      }

      await db.into(db.activeCartHeaders).insert(
            ActiveCartHeadersCompanion.insert(
              id: const Value<int>(singletonHeaderId),
              discountPaise: Value<int>(state.discountPaise),
              selectedCustomerId: Value<int?>(state.selectedCustomerId),
              selectedCustomerName: Value<String?>(state.selectedCustomerName),
              updatedAt: nowIso,
            ),
          );

      for (var i = 0; i < state.lines.length; i++) {
        final line = state.lines[i];
        await db.into(db.activeCartLines).insert(
              ActiveCartLinesCompanion.insert(
                lineOrder: i,
                lineId: line.lineId,
                productId: line.productId,
                nameSnapshot: line.nameSnapshot,
                unit: line.unit.dbValue,
                unitPricePaise: line.unitPricePaise,
                qty: line.qty,
                labelId: Value<int?>(line.labelId),
                isBudgetLocked: Value<bool>(line.isBudgetLocked),
                lockedLineTotalPaise: Value<int?>(line.lockedLineTotalPaise),
                availableStockQty: Value<int?>(line.availableStockQty),
              ),
            );
      }
    });
  }

  /// Restores the last persisted [CartState] from SQLite, returning `null` if
  /// no active cart was saved.
  Future<CartState?> loadActiveCart() async {
    final header = await (db.select(db.activeCartHeaders)
          ..limit(1))
        .getSingleOrNull();
    final lineRows = await (db.select(db.activeCartLines)
          ..orderBy(<OrderingTerm Function($ActiveCartLinesTable)>[
            ($ActiveCartLinesTable t) => OrderingTerm.asc(t.lineOrder),
            ($ActiveCartLinesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    if (header == null && lineRows.isEmpty) {
      return null;
    }

    final restoredLines = <CartLineEntry>[
      for (final row in lineRows)
        CartLineEntry(
          lineId: row.lineId,
          productId: row.productId,
          nameSnapshot: row.nameSnapshot,
          unit: ProductUnit.fromDbValue(row.unit),
          unitPricePaise: row.unitPricePaise,
          qty: row.qty,
          labelId: row.labelId,
          isBudgetLocked: row.isBudgetLocked,
          lockedLineTotalPaise: row.lockedLineTotalPaise,
          availableStockQty: row.availableStockQty,
        ),
    ];

    final subtotal = computeBillTotals(
      <CartLine>[for (final l in restoredLines) l.toCartLine()],
      0,
      allowEmptyCart: true,
    ).subtotalPaise;
    final rawDiscount = header?.discountPaise ?? 0;
    final safeDiscount = rawDiscount > subtotal ? subtotal : rawDiscount;

    return CartState(
      lines: restoredLines,
      discountPaise: safeDiscount < 0 ? 0 : safeDiscount,
      selectedCustomerId: header?.selectedCustomerId,
      selectedCustomerName: header?.selectedCustomerName,
    );
  }

  /// Atomically removes any persisted active cart rows after checkout or clear.
  Future<void> clearActiveCart() {
    return db.transaction<void>(() async {
      await db.delete(db.activeCartLines).go();
      await db.delete(db.activeCartHeaders).go();
    });
  }
}

/// SQLite-backed implementation of [ParkedCartStore] persisting held carts and
/// `SL` label locks cleanly inside `parked_carts` (`Phase 84`).
class SqliteParkedCartStore implements ParkedCartStore {
  SqliteParkedCartStore({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  @override
  final AppClock clock;

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {
    cart.validate();
    final encodedItems = jsonEncode(
      <Map<String, Object?>>[
        for (final item in cart.items) item.toJson(),
      ],
    );
    await db.into(db.parkedCartRecords).insertOnConflictUpdate(
          ParkedCartRecordsCompanion.insert(
            parkedId: cart.id,
            label: cart.customerNameSnapshot?.trim().isNotEmpty == true
                ? cart.customerNameSnapshot!.trim()
                : 'Held Cart',
            createdAt: cart.createdAt,
            discountPaise: Value<int>(cart.discountPaise),
            customerId: Value<int?>(cart.customerId),
            customerName: Value<String?>(cart.customerNameSnapshot),
            itemsJson: encodedItems,
          ),
        );
  }

  @override
  Future<List<ParkedCart>> listParkedCarts() async {
    final rows = await (db.select(db.parkedCartRecords)
          ..orderBy(<OrderingTerm Function($ParkedCartRecordsTable)>[
            ($ParkedCartRecordsTable t) => OrderingTerm.desc(t.createdAt),
          ]))
        .get();
    return rows.map(_decodeRow).toList(growable: false);
  }

  @override
  Future<ParkedCart?> getParkedCart(String id) async {
    final row = await (db.select(db.parkedCartRecords)
          ..where(($ParkedCartRecordsTable t) => t.parkedId.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _decodeRow(row);
  }

  @override
  Future<bool> removeParkedCart(String id) async {
    final deleted = await (db.delete(db.parkedCartRecords)
          ..where(($ParkedCartRecordsTable t) => t.parkedId.equals(id)))
        .go();
    return deleted > 0;
  }

  @override
  Future<void> clearParkedCarts() async {
    await db.delete(db.parkedCartRecords).go();
  }

  ParkedCart _decodeRow(ParkedCartDbRow row) {
    final rawItems = jsonDecode(row.itemsJson) as List<dynamic>;
    final items = rawItems
        .map(
          (dynamic item) => ParkedCartItem.fromJson(
            Map<String, Object?>.from(item as Map<dynamic, dynamic>),
          ),
        )
        .toList(growable: false);
    return ParkedCart(
      id: row.parkedId,
      createdAt: row.createdAt,
      customerId: row.customerId,
      customerNameSnapshot: row.customerName,
      discountPaise: row.discountPaise,
      items: items,
    );
  }
}
