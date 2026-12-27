// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for tiered price lists and quantity-break slabs (`Phase 115`).
final priceTierRepositoryProvider = Provider<PriceTierRepository>((Ref ref) {
  return PriceTierRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of active store price lists (`Retail`, `Wholesale`, custom).
final activePriceListsProvider = StreamProvider<List<PriceListRow>>(
  (Ref ref) => ref.watch(priceTierRepositoryProvider).watchActivePriceLists(),
);

/// Reactive stream of active slab rules grouped by `productId`.
final activePriceRulesMapProvider =
    StreamProvider<Map<int, List<PriceSlabRule>>>(
  (Ref ref) =>
      ref.watch(priceTierRepositoryProvider).watchAllActiveRulesByProduct(),
);

/// Transactional repository managing `price_lists`, `price_tier_rules`, and
/// `customer_price_lists` (`Phase 115`).
class PriceTierRepository {
  PriceTierRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static const String retailCode = 'retail';
  static const String wholesaleCode = 'wholesale';

  final AppDatabase db;
  final AppClock clock;

  /// Ensures default `Retail` and `Wholesale` price lists exist idempotently.
  Future<({PriceListRow retail, PriceListRow wholesale})>
      ensureDefaultPriceLists() {
    return db.transaction(() async {
      final nowIso = clock.nowIsoTimestamp();

      var retail = await (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.code.equals(retailCode)))
          .getSingleOrNull();
      if (retail == null) {
        final retailId = await db.into(db.priceLists).insert(
              PriceListsCompanion.insert(
                code: retailCode,
                name: 'Retail',
                tierType: PriceTierType.retail.dbValue,
                isDefault: const Value<bool>(true),
                active: const Value<bool>(true),
                createdAt: nowIso,
              ),
            );
        retail = await (db.select(db.priceLists)
              ..where(($PriceListsTable t) => t.id.equals(retailId)))
            .getSingle();
      }

      var wholesale = await (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.code.equals(wholesaleCode)))
          .getSingleOrNull();
      if (wholesale == null) {
        final wholesaleId = await db.into(db.priceLists).insert(
              PriceListsCompanion.insert(
                code: wholesaleCode,
                name: 'Wholesale',
                tierType: PriceTierType.wholesale.dbValue,
                isDefault: const Value<bool>(false),
                active: const Value<bool>(true),
                createdAt: nowIso,
              ),
            );
        wholesale = await (db.select(db.priceLists)
              ..where(($PriceListsTable t) => t.id.equals(wholesaleId)))
            .getSingle();
      }

      return (retail: retail, wholesale: wholesale);
    });
  }

  /// Watches active price lists ordered default-first, then alphabetically.
  Stream<List<PriceListRow>> watchActivePriceLists() {
    final query = db.select(db.priceLists)
      ..where(($PriceListsTable t) => t.active.equals(true))
      ..orderBy(<OrderingTerm Function($PriceListsTable)>[
        ($PriceListsTable t) => OrderingTerm.desc(t.isDefault),
        ($PriceListsTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch();
  }

  Future<List<PriceListRow>> listActivePriceLists() {
    final query = db.select(db.priceLists)
      ..where(($PriceListsTable t) => t.active.equals(true))
      ..orderBy(<OrderingTerm Function($PriceListsTable)>[
        ($PriceListsTable t) => OrderingTerm.desc(t.isDefault),
        ($PriceListsTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.get();
  }

  /// Creates a custom or named price list after input validation.
  Future<PriceListRow> createPriceList({
    required String code,
    required String name,
    required PriceTierType tierType,
    bool isDefault = false,
  }) async {
    final normalizedCode = code.trim().toLowerCase();
    final trimmedName = name.trim();
    if (normalizedCode.isEmpty) {
      throw const ValidationFailure('Price list code cannot be empty.');
    }
    if (trimmedName.isEmpty) {
      throw const ValidationFailure('Price list name cannot be empty.');
    }

    return db.transaction(() async {
      final existing = await (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.code.equals(normalizedCode)))
          .getSingleOrNull();
      if (existing != null) {
        throw ValidationFailure(
          'Price list code "$normalizedCode" already exists.',
        );
      }

      if (isDefault) {
        await db.update(db.priceLists).write(
              const PriceListsCompanion(isDefault: Value<bool>(false)),
            );
      }

      final id = await db.into(db.priceLists).insert(
            PriceListsCompanion.insert(
              code: normalizedCode,
              name: trimmedName,
              tierType: tierType.dbValue,
              isDefault: Value<bool>(isDefault),
              active: const Value<bool>(true),
              createdAt: clock.nowIsoTimestamp(),
            ),
          );
      return (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.id.equals(id)))
          .getSingle();
    });
  }

  /// Atomically replaces all slabs for ([productId], [priceListId]).
  Future<List<PriceSlabRule>> saveProductSlabs({
    required int productId,
    required int priceListId,
    required List<PriceSlabRule> slabs,
  }) async {
    if (productId <= 0) {
      throw const ValidationFailure('Product ID must be positive.');
    }
    if (priceListId <= 0) {
      throw const ValidationFailure('Price list ID must be positive.');
    }

    final normalized = <PriceSlabRule>[
      for (final slab in slabs)
        slab.copyWith(productId: productId, priceListId: priceListId),
    ];
    TierResolver.validateRules(normalized);

    return db.transaction(() async {
      final listRow = await (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.id.equals(priceListId)))
          .getSingleOrNull();
      if (listRow == null) {
        throw const ValidationFailure('Selected price list does not exist.');
      }

      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .getSingleOrNull();
      if (product == null) {
        throw const ValidationFailure('Product does not exist.');
      }

      await (db.delete(db.priceTierRules)
            ..where(
              ($PriceTierRulesTable t) =>
                  t.productId.equals(productId) &
                  t.priceListId.equals(priceListId),
            ))
          .go();

      final nowIso = clock.nowIsoTimestamp();
      for (final rule in normalized) {
        await db.into(db.priceTierRules).insert(
              PriceTierRulesCompanion.insert(
                priceListId: priceListId,
                productId: productId,
                minQty: rule.minQty,
                unitPricePaise: rule.unitPricePaise,
                priority: Value<int>(rule.priority),
                validFrom:
                    Value<String?>(rule.validFrom?.toUtc().toIso8601String()),
                validTo: Value<String?>(rule.validTo?.toUtc().toIso8601String()),
                active: Value<bool>(rule.active),
                updatedAt: nowIso,
              ),
            );
      }

      return getSlabsForProduct(productId);
    });
  }

  /// Reads all active slabs defined for [productId] sorted by `minQty`.
  Future<List<PriceSlabRule>> getSlabsForProduct(
    int productId, {
    bool activeOnly = true,
  }) async {
    final lists = await db.select(db.priceLists).get();
    final listsById = <int, PriceListRow>{
      for (final l in lists) l.id: l,
    };

    final query = db.select(db.priceTierRules)
      ..where(($PriceTierRulesTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($PriceTierRulesTable)>[
        ($PriceTierRulesTable t) => OrderingTerm.asc(t.priceListId),
        ($PriceTierRulesTable t) => OrderingTerm.asc(t.minQty),
      ]);
    final rows = await query.get();
    final result = <PriceSlabRule>[];
    for (final row in rows) {
      final list = listsById[row.priceListId];
      if (activeOnly && (!row.active || (list != null && !list.active))) {
        continue;
      }
      result.add(_rowToRule(row, list: list));
    }
    return List<PriceSlabRule>.unmodifiable(result);
  }

  /// Loads every active tier rule in the database grouped by `productId`.
  Future<Map<int, List<PriceSlabRule>>> loadAllActiveRulesByProduct() async {
    final lists = await (db.select(db.priceLists)
          ..where(($PriceListsTable t) => t.active.equals(true)))
        .get();
    final activeLists = <int, PriceListRow>{
      for (final l in lists) l.id: l,
    };
    if (activeLists.isEmpty) return const <int, List<PriceSlabRule>>{};

    final rows = await (db.select(db.priceTierRules)
          ..where(($PriceTierRulesTable t) => t.active.equals(true))
          ..orderBy(<OrderingTerm Function($PriceTierRulesTable)>[
            ($PriceTierRulesTable t) => OrderingTerm.asc(t.productId),
            ($PriceTierRulesTable t) => OrderingTerm.asc(t.minQty),
          ]))
        .get();

    final grouped = <int, List<PriceSlabRule>>{};
    for (final row in rows) {
      final list = activeLists[row.priceListId];
      if (list == null) continue;
      grouped
          .putIfAbsent(row.productId, () => <PriceSlabRule>[])
          .add(_rowToRule(row, list: list));
    }
    return grouped;
  }

  /// Watches all active rules grouped by `productId`, refreshing when either
  /// `price_tier_rules` or `price_lists` changes.
  Stream<Map<int, List<PriceSlabRule>>> watchAllActiveRulesByProduct() {
    return (db.select(db.priceTierRules)).watch().asyncMap(
          (_) => loadAllActiveRulesByProduct(),
        );
  }

  /// Assigns or clears the default price list for a customer account.
  Future<void> assignCustomerPriceList({
    required int customerId,
    required int? priceListId,
  }) async {
    if (customerId <= 0) {
      throw const ValidationFailure('Customer ID must be positive.');
    }

    await db.transaction(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw const ValidationFailure('Customer not found.');
      }

      if (priceListId == null) {
        await (db.delete(db.customerPriceLists)
              ..where(($CustomerPriceListsTable t) =>
                  t.customerId.equals(customerId)))
            .go();
        return;
      }

      final priceList = await (db.select(db.priceLists)
            ..where(($PriceListsTable t) => t.id.equals(priceListId)))
          .getSingleOrNull();
      if (priceList == null || !priceList.active) {
        throw const ValidationFailure('Price list is missing or inactive.');
      }

      await db.into(db.customerPriceLists).insertOnConflictUpdate(
            CustomerPriceListsCompanion.insert(
              customerId: Value<int>(customerId),
              priceListId: priceListId,
              assignedAt: clock.nowIsoTimestamp(),
            ),
          );
    });
  }

  /// Returns the assigned active [PriceListRow] for [customerId], or `null`.
  Future<PriceListRow?> getCustomerPriceList(int customerId) async {
    final mapping = await (db.select(db.customerPriceLists)
          ..where(
            ($CustomerPriceListsTable t) => t.customerId.equals(customerId),
          ))
        .getSingleOrNull();
    if (mapping == null) return null;

    return (db.select(db.priceLists)
          ..where(
            ($PriceListsTable t) =>
                t.id.equals(mapping.priceListId) & t.active.equals(true),
          ))
        .getSingleOrNull();
  }

  PriceSlabRule _rowToRule(
    PriceTierRuleRow row, {
    PriceListRow? list,
  }) {
    return PriceSlabRule(
      id: row.id,
      priceListId: row.priceListId,
      productId: row.productId,
      minQty: row.minQty,
      unitPricePaise: row.unitPricePaise,
      tierType: list == null
          ? PriceTierType.retail
          : PriceTierType.fromDbValue(list.tierType),
      priority: row.priority,
      validFrom: row.validFrom == null ? null : DateTime.tryParse(row.validFrom!),
      validTo: row.validTo == null ? null : DateTime.tryParse(row.validTo!),
      active: row.active,
      priceListName: list?.name,
    );
  }
}
