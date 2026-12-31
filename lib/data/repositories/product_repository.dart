// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/price_history_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for catalog CRUD, barcode lookup, and multi-field search.
final productRepositoryProvider = Provider<ProductRepository>((Ref ref) {
  return ProductRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of active catalog items sorted alphabetically by name.
final activeProductsProvider = StreamProvider<List<ProductRow>>(
  (Ref ref) => ref.watch(productRepositoryProvider).watchActiveProducts(),
);

/// Reactive stream of all catalog items (active first, then inactive).
final allProductsProvider = StreamProvider<List<ProductRow>>(
  (Ref ref) => ref.watch(productRepositoryProvider).watchAllProducts(),
);

/// Reactive stream of active catalog items at or below their low-stock threshold.
final lowStockProductsProvider = StreamProvider<List<ProductRow>>(
  (Ref ref) => ref.watch(productRepositoryProvider).watchLowStockProducts(),
);

/// Validated input payload for creating or updating a catalog [ProductRow].
class ProductUpsertInput {
  const ProductUpsertInput({
    this.id,
    required this.name,
    this.localName,
    required this.unit,
    required this.pricePaise,
    this.costPaise,
    this.clearCostPaise = false,
    this.barcode,
    this.stockQty,
    this.lowStockQty = 0,
    this.imagePath,
    this.active = true,
    this.priceChangeSource,
    this.priceChangeReason,
  });

  final int? id;
  final String name;
  final String? localName;
  final ProductUnit unit;
  final int pricePaise;
  final int? costPaise;
  final bool clearCostPaise;
  final String? barcode;
  final int? stockQty;
  final int lowStockQty;
  final String? imagePath;
  final bool active;
  final PriceChangeSource? priceChangeSource;
  final String? priceChangeReason;
}

/// Repository managing `products` and `product_aliases` (`REQ-F2`, `REQ-F3`, `REQ-U1`).
class ProductRepository {
  ProductRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  /// Watches all active products ordered case-insensitively by `name`.
  Stream<List<ProductRow>> watchActiveProducts() {
    final query = db.select(db.products)
      ..where(($ProductsTable t) => t.active.equals(true))
      ..orderBy(<OrderingTerm Function($ProductsTable)>[
        ($ProductsTable t) => OrderingTerm(expression: t.name.lower()),
      ]);
    return query.watch();
  }

  /// Watches both active and soft-deactivated products (`active DESC, name ASC`).
  Stream<List<ProductRow>> watchAllProducts() {
    final query = db.select(db.products)
      ..orderBy(<OrderingTerm Function($ProductsTable)>[
        ($ProductsTable t) => OrderingTerm.desc(t.active),
        ($ProductsTable t) => OrderingTerm(expression: t.name.lower()),
      ]);
    return query.watch();
  }

  /// Watches active products where `stock_qty <= low_stock_qty`.
  Stream<List<ProductRow>> watchLowStockProducts() {
    return db
        .customSelect(
          'SELECT * FROM products '
          'WHERE active = 1 AND stock_qty <= low_stock_qty '
          'ORDER BY LOWER(name) ASC;',
          readsFrom: <TableInfo<Table, Object?>>{db.products},
        )
        .watch()
        .map((List<QueryRow> rows) => rows.map(_rowToProduct).toList());
  }

  /// Fetches a single product by primary key [id], or `null` if absent.
  Future<ProductRow?> getById(int id) {
    final query = db.select(db.products)
      ..where(($ProductsTable t) => t.id.equals(id));
    return query.getSingleOrNull();
  }

  /// Looks up a product matching exact trimmed manufacturer [code].
  Future<ProductRow?> findByBarcode(
    String code, {
    bool activeOnly = false,
  }) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return Future<ProductRow?>.value();

    final query = db.select(db.products)
      ..where(($ProductsTable t) {
        final barcodeMatch = t.barcode.equals(trimmed);
        return activeOnly ? barcodeMatch & t.active.equals(true) : barcodeMatch;
      });
    return query.getSingleOrNull();
  }

  /// Searches `name`, `local_name`, `barcode`, and `product_aliases` in one query.
  Future<List<ProductRow>> searchProducts(
    String query, {
    bool activeOnly = true,
    int limit = 100,
  }) {
    return _buildSearchQuery(
      query,
      activeOnly: activeOnly,
      limit: limit,
    ).get().then((List<QueryRow> rows) => rows.map(_rowToProduct).toList());
  }

  /// Reactive variant of [searchProducts] rebuilding on product/alias changes.
  Stream<List<ProductRow>> watchSearchProducts(
    String query, {
    bool activeOnly = true,
    int limit = 100,
  }) {
    return _buildSearchQuery(
      query,
      activeOnly: activeOnly,
      limit: limit,
    )
        .watch()
        .map((List<QueryRow> rows) => rows.map(_rowToProduct).toList());
  }

  /// Validates and creates or updates a product atomically in SQLite.
  ///
  /// Throws [DuplicateBarcodeFailure] if [input.barcode] already belongs to a
  /// different product row, and keeps `stock_movements` reconciled on stock changes.
  Future<ProductRow> upsertProduct(
    ProductUpsertInput input, {
    StaffActor? actingActor,
  }) async {
    final cleanName = input.name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Product name is required.');
    }
    if (input.pricePaise < 0) {
      throw const ValidationFailure('Product price cannot be negative.');
    }
    if (input.costPaise != null && input.costPaise! < 0) {
      throw const ValidationFailure('Product cost price cannot be negative.');
    }
    if (input.stockQty != null && input.stockQty! < 0) {
      throw const ValidationFailure('Stock quantity cannot be negative.');
    }
    if (input.lowStockQty < 0) {
      throw const ValidationFailure('Low-stock threshold cannot be negative.');
    }

    if (actingActor != null) {
      final editDecision =
          RbacPolicy.canPerform(actingActor, StaffAction.editPrices);
      if (!editDecision.allowed) {
        await _logBlockedPriceTamper(
          actingActor: actingActor,
          productId: input.id,
          productName: cleanName,
          attemptedPricePaise: input.pricePaise,
          attemptedCostPaise: input.costPaise,
          reason: editDecision.denialReason ?? 'Missing editPrices permission.',
        );
        throw AuthFailure(
          editDecision.denialReason ?? 'Not authorized to edit catalog prices.',
        );
      }
      if (input.costPaise != null || input.clearCostPaise) {
        final costDecision =
            RbacPolicy.canPerform(actingActor, StaffAction.viewCost);
        if (!costDecision.allowed) {
          await _logBlockedPriceTamper(
            actingActor: actingActor,
            productId: input.id,
            productName: cleanName,
            attemptedPricePaise: input.pricePaise,
            attemptedCostPaise: input.costPaise,
            reason:
                costDecision.denialReason ?? 'Missing viewCost permission.',
          );
          throw AuthFailure(
            costDecision.denialReason ?? 'Not authorized to edit product cost.',
          );
        }
      }
    }

    final cleanLocalName = ShopRepository.normalizeOptionalText(input.localName);
    final cleanBarcode = ShopRepository.normalizeOptionalText(input.barcode);
    final cleanImagePath = ShopRepository.normalizeOptionalText(input.imagePath);

    try {
      return await db.transaction<ProductRow>(() async {
        if (cleanBarcode != null) {
          final conflicting = await findByBarcode(cleanBarcode);
          if (conflicting != null && conflicting.id != input.id) {
            throw DuplicateBarcodeFailure(
              'Barcode "$cleanBarcode" is already assigned to "${conflicting.name}".',
              barcode: cleanBarcode,
              existingProductId: conflicting.id,
            );
          }
        }

        if (input.id == null) {
          final nowIso = clock.nowIsoTimestamp();
          final openingStock = input.stockQty ?? 0;
          final createdId = await db.into(db.products).insert(
                ProductsCompanion.insert(
                  name: cleanName,
                  localName: Value<String?>(cleanLocalName),
                  unit: input.unit.dbValue,
                  pricePaise: input.pricePaise,
                  costPaise: Value<int?>(input.costPaise),
                  barcode: Value<String?>(cleanBarcode),
                  stockQty: Value<int>(openingStock),
                  lowStockQty: Value<int>(input.lowStockQty),
                  imagePath: Value<String?>(cleanImagePath),
                  active: Value<bool>(input.active),
                ),
              );

          await PriceHistoryRepository.recordIfChangedInTx(
            db: db,
            productId: createdId,
            oldPricePaise: null,
            newPricePaise: input.pricePaise,
            oldCostPaise: null,
            newCostPaise: input.costPaise,
            source: input.priceChangeSource ?? PriceChangeSource.catalogCreate,
            reason: input.priceChangeReason,
            changedAt: nowIso,
          );

          if (openingStock > 0) {
            await db.into(db.stockMovements).insert(
                  StockMovementsCompanion.insert(
                    productId: createdId,
                    qtyChange: openingStock,
                    reason: 'opening',
                    createdAt: nowIso,
                  ),
                );
            await BatchRepository(db: db, clock: clock).syncStockDeltaInTx(
              productId: createdId,
              qtyDelta: openingStock,
              mrpPaise: input.pricePaise,
              costPaise: input.costPaise ?? 0,
              allocationType: BatchAllocationType.opening,
              note: 'Initial product opening stock',
              createdAt: nowIso,
            );
          }

          return (await getById(createdId))!;
        }

        final existing = await getById(input.id!);
        if (existing == null) {
          throw StorageFailure('Product #${input.id} was not found.');
        }

        final nowIso = clock.nowIsoTimestamp();
        final nextStock = input.stockQty ?? existing.stockQty;
        final stockDelta = nextStock - existing.stockQty;
        final nextCostPaise = input.clearCostPaise
            ? null
            : (input.costPaise ?? existing.costPaise);

        final update = db.update(db.products)
          ..where(($ProductsTable t) => t.id.equals(existing.id));
        await update.write(
          ProductsCompanion(
            name: Value<String>(cleanName),
            localName: Value<String?>(cleanLocalName),
            unit: Value<String>(input.unit.dbValue),
            pricePaise: Value<int>(input.pricePaise),
            costPaise: Value<int?>(nextCostPaise),
            barcode: Value<String?>(cleanBarcode),
            stockQty: Value<int>(nextStock),
            lowStockQty: Value<int>(input.lowStockQty),
            imagePath: Value<String?>(cleanImagePath),
            active: Value<bool>(input.active),
          ),
        );

        final priceHistoryId = await PriceHistoryRepository.recordIfChangedInTx(
          db: db,
          productId: existing.id,
          oldPricePaise: existing.pricePaise,
          newPricePaise: input.pricePaise,
          oldCostPaise: existing.costPaise,
          newCostPaise: nextCostPaise,
          source: input.priceChangeSource ?? PriceChangeSource.catalogEdit,
          reason: input.priceChangeReason,
          changedAt: nowIso,
        );
        if (priceHistoryId != null) {
          await AuditChainService(db: db, clock: clock).recordPriceEditInTx(
            productId: existing.id,
            productName: cleanName,
            oldPricePaise: existing.pricePaise,
            newPricePaise: input.pricePaise,
            oldCostPaise: existing.costPaise,
            newCostPaise: nextCostPaise,
            actor: actingActor,
            source: (input.priceChangeSource ?? PriceChangeSource.catalogEdit)
                .dbValue,
            reason: input.priceChangeReason,
          );
        }

        if (stockDelta != 0) {
          await db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  productId: existing.id,
                  qtyChange: stockDelta,
                  reason: 'adjustment',
                  createdAt: nowIso,
                ),
              );
          await BatchRepository(db: db, clock: clock).syncStockDeltaInTx(
            productId: existing.id,
            qtyDelta: stockDelta,
            mrpPaise: input.pricePaise,
            costPaise: nextCostPaise ?? 0,
            allocationType: BatchAllocationType.cycleAdjust,
            note: 'Catalog stock update',
            createdAt: nowIso,
          );
        }

        return (await getById(existing.id))!;
      });
    } on DuplicateBarcodeFailure {
      rethrow;
    } on ValidationFailure {
      rethrow;
    } on StorageFailure {
      rethrow;
    } catch (error) {
      final msg = error.toString();
      if (cleanBarcode != null &&
          msg.contains('UNIQUE constraint failed') &&
          msg.contains('products.barcode')) {
        throw DuplicateBarcodeFailure(
          'Barcode "$cleanBarcode" is already assigned to another product.',
          barcode: cleanBarcode,
          cause: error,
        );
      }
      throw StorageFailure('Failed to save product.', cause: error);
    }
  }

  Future<void> _logBlockedPriceTamper({
    required StaffActor actingActor,
    required int? productId,
    required String productName,
    required int attemptedPricePaise,
    required int? attemptedCostPaise,
    required String reason,
  }) {
    return AuditChainService(db: db, clock: clock).appendEvent(
      eventType: SecurityAuditEventType.priceEdit,
      severity: AuditSeverity.high,
      actor: actingActor,
      entityType: 'product',
      entityId: productId,
      summary:
          'Blocked unauthorized catalog price edit for "$productName" by ${actingActor.name}.',
      payload: <String, Object?>{
        'blocked': true,
        'productName': productName,
        'attemptedPricePaise': attemptedPricePaise,
        'attemptedCostPaise': ?attemptedCostPaise,
        'reason': reason,
      },
    );
  }

  /// Soft-deactivates product [id] so historical bills remain intact (`REQ-F2`).
  Future<void> deactivateProduct(int id) => setProductActive(id, active: false);

  /// Re-enables a soft-deactivated product [id] for active catalog use.
  Future<void> reactivateProduct(int id) => setProductActive(id, active: true);

  /// Updates `products.active` for [id], throwing [StorageFailure] if missing.
  Future<void> setProductActive(int id, {required bool active}) async {
    final update = db.update(db.products)
      ..where(($ProductsTable t) => t.id.equals(id));
    final affected = await update.write(ProductsCompanion(active: Value<bool>(active)));
    if (affected == 0) {
      throw StorageFailure('Product #$id was not found.');
    }
  }

  /// Watches all spoken aliases attached to [productId].
  Stream<List<ProductAliasRow>> watchAliasesForProduct(int productId) {
    final query = db.select(db.productAliases)
      ..where(($ProductAliasesTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($ProductAliasesTable)>[
        ($ProductAliasesTable t) => OrderingTerm(expression: t.alias.lower()),
      ]);
    return query.watch();
  }

  /// Fetches all active catalog items ordered case-insensitively by `name`.
  Future<List<ProductRow>> listActiveProducts() {
    final query = db.select(db.products)
      ..where(($ProductsTable t) => t.active.equals(true))
      ..orderBy(<OrderingTerm Function($ProductsTable)>[
        ($ProductsTable t) => OrderingTerm(expression: t.name.lower()),
      ]);
    return query.get();
  }

  /// Fetches all spoken aliases across products for voice matching (`V3`, `U1`).
  Future<List<ProductAliasRow>> listAllAliases() {
    return db.select(db.productAliases).get();
  }

  /// Fetches all spoken aliases attached to [productId].
  Future<List<ProductAliasRow>> listAliasesForProduct(int productId) {
    final query = db.select(db.productAliases)
      ..where(($ProductAliasesTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($ProductAliasesTable)>[
        ($ProductAliasesTable t) => OrderingTerm(expression: t.alias.lower()),
      ]);
    return query.get();
  }

  /// Attaches a spoken [alias] to [productId] idempotently (`REQ-U1`).
  Future<ProductAliasRow> addAlias({
    required int productId,
    required String alias,
    required String language,
  }) async {
    final cleanAlias = alias.trim();
    if (cleanAlias.isEmpty) {
      throw const ValidationFailure('Alias text cannot be empty.');
    }
    final cleanLanguage = ShopRepository.validateLanguage(language);

    return db.transaction<ProductAliasRow>(() async {
      final product = await getById(productId);
      if (product == null) {
        throw StorageFailure('Product #$productId was not found.');
      }

      final existingQuery = db.select(db.productAliases)
        ..where(
          ($ProductAliasesTable t) =>
              t.productId.equals(productId) & t.alias.equals(cleanAlias),
        );
      final existing = await existingQuery.getSingleOrNull();
      if (existing != null) {
        if (existing.language == cleanLanguage) return existing;
        final update = db.update(db.productAliases)
          ..where(($ProductAliasesTable t) => t.id.equals(existing.id));
        await update.write(
          ProductAliasesCompanion(language: Value<String>(cleanLanguage)),
        );
        return (await (db.select(db.productAliases)
                  ..where(($ProductAliasesTable t) => t.id.equals(existing.id)))
                .getSingle());
      }

      final insertedId = await db.into(db.productAliases).insert(
            ProductAliasesCompanion.insert(
              productId: productId,
              alias: cleanAlias,
              language: cleanLanguage,
            ),
          );
      return (await (db.select(db.productAliases)
                ..where(($ProductAliasesTable t) => t.id.equals(insertedId)))
              .getSingle());
    });
  }

  /// Deletes alias [aliasId] and returns `true` if a row was removed.
  Future<bool> deleteAlias(int aliasId) async {
    final delete = db.delete(db.productAliases)
      ..where(($ProductAliasesTable t) => t.id.equals(aliasId));
    return (await delete.go()) > 0;
  }

  Selectable<QueryRow> _buildSearchQuery(
    String query, {
    required bool activeOnly,
    required int limit,
  }) {
    if (limit <= 0) {
      throw const ValidationFailure('Search limit must be greater than zero.');
    }

    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return db.customSelect(
        'SELECT * FROM products '
        'WHERE (? = 0 OR active = 1) '
        'ORDER BY active DESC, LOWER(name) ASC '
        'LIMIT ?;',
        variables: <Variable<Object>>[
          Variable.withInt(activeOnly ? 1 : 0),
          Variable.withInt(limit),
        ],
        readsFrom: <TableInfo<Table, Object?>>{db.products},
      );
    }

    final lower = trimmed.toLowerCase();
    final escaped = _escapeLike(lower);
    final containsPattern = '%$escaped%';
    final prefixPattern = '$escaped%';

    return db.customSelect(
      'SELECT p.* '
      'FROM products p '
      'WHERE (? = 0 OR p.active = 1) '
      '  AND ('
      "    LOWER(p.name) LIKE ? ESCAPE '\\'"
      "    OR LOWER(COALESCE(p.local_name, '')) LIKE ? ESCAPE '\\'"
      "    OR LOWER(COALESCE(p.barcode, '')) LIKE ? ESCAPE '\\'"
      '    OR EXISTS ('
      '      SELECT 1 FROM product_aliases a '
      '      WHERE a.product_id = p.id '
      "        AND LOWER(a.alias) LIKE ? ESCAPE '\\'"
      '    )'
      '  ) '
      'ORDER BY '
      "  CASE WHEN LOWER(COALESCE(p.barcode, '')) = ? THEN 0 "
      "       WHEN LOWER(p.name) LIKE ? ESCAPE '\\' THEN 1 "
      '       ELSE 2 END ASC, '
      '  LOWER(p.name) ASC '
      'LIMIT ?;',
      variables: <Variable<Object>>[
        Variable.withInt(activeOnly ? 1 : 0),
        Variable.withString(containsPattern),
        Variable.withString(containsPattern),
        Variable.withString(containsPattern),
        Variable.withString(containsPattern),
        Variable.withString(lower),
        Variable.withString(prefixPattern),
        Variable.withInt(limit),
      ],
      readsFrom: <TableInfo<Table, Object?>>{db.products, db.productAliases},
    );
  }

  static String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  static ProductRow _rowToProduct(QueryRow row) => ProductRow(
        id: row.read<int>('id'),
        name: row.read<String>('name'),
        localName: row.read<String?>('local_name'),
        unit: row.read<String>('unit'),
        pricePaise: row.read<int>('price_paise'),
        costPaise: row.readNullable<int>('cost_paise'),
        barcode: row.read<String?>('barcode'),
        stockQty: row.read<int>('stock_qty'),
        lowStockQty: row.read<int>('low_stock_qty'),
        imagePath: row.read<String?>('image_path'),
        active: row.read<bool>('active'),
      );
}
