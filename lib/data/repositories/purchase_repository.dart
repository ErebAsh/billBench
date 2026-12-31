// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/price_history_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic stock-in purchases and supplier records.
final purchaseRepositoryProvider = Provider<PurchaseRepository>((Ref ref) {
  return PurchaseRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive list of saved suppliers ordered alphabetically.
final suppliersProvider = StreamProvider<List<SupplierRow>>(
  (Ref ref) => ref.watch(purchaseRepositoryProvider).watchSuppliers(),
);

/// Reactive supplier spend & restock count summaries.
final supplierSummariesProvider = StreamProvider<List<SupplierSummary>>(
  (Ref ref) => ref.watch(purchaseRepositoryProvider).watchSupplierSummaries(),
);

/// Reactive feed of recent purchase entries joined with product/supplier names.
final recentPurchasesProvider = StreamProvider<List<PurchaseEntryDetail>>(
  (Ref ref) => ref.watch(purchaseRepositoryProvider).watchRecentPurchases(),
);

/// Input payload for creating or updating a local [SupplierRow].
class SupplierUpsertInput {
  const SupplierUpsertInput({
    required this.name,
    this.id,
    this.phone,
    this.notes,
  });

  final int? id;
  final String name;
  final String? phone;
  final String? notes;
}

/// Input payload for recording a single stock-in purchase entry (`Phase 70`).
class PurchaseInput {
  const PurchaseInput({
    required this.productId,
    required this.qty,
    required this.costPaise,
    this.supplierId,
    this.expiryDate,
    this.batchNo,
    this.mrpPaise,
    this.updateProductCost = true,
    this.onCredit = false,
    this.dueDate,
    this.invoiceRef,
  });

  final int productId;
  final int? supplierId;
  final int qty;
  final int costPaise;

  /// Optional ISO-8601 calendar date (`YYYY-MM-DD`).
  final String? expiryDate;

  /// Optional supplier lot/batch number (`Phase 158`, defaults to `LOT-PE-<id>`).
  final String? batchNo;

  /// Optional lot MRP in integer paise (defaults to product selling price).
  final int? mrpPaise;

  /// When `true`, also updates `products.cost_paise` to [costPaise].
  final bool updateProductCost;

  /// When `true`, posts `qty * costPaise` atomically into `vendor_ledger_entries`.
  final bool onCredit;
  final String? dueDate;
  final String? invoiceRef;
}

/// Atomic persistence output returned by [PurchaseRepository.recordPurchase].
class PurchaseRecordResult {
  const PurchaseRecordResult({
    required this.purchaseEntry,
    required this.updatedProduct,
    required this.stockMovement,
    this.supplier,
  });

  final PurchaseEntryRow purchaseEntry;
  final ProductRow updatedProduct;
  final StockMovementRow stockMovement;
  final SupplierRow? supplier;
}

/// Joined view row pairing a [PurchaseEntryRow] with product and supplier labels.
class PurchaseEntryDetail {
  const PurchaseEntryDetail({
    required this.entry,
    required this.productName,
    required this.productUnit,
    this.supplierName,
  });

  final PurchaseEntryRow entry;
  final String productName;
  final String productUnit;
  final String? supplierName;

  int get lineCostPaise => entry.qty * entry.costPaise;
}

/// Aggregated restock activity summary for a single supplier.
class SupplierSummary {
  const SupplierSummary({
    required this.supplier,
    required this.purchaseCount,
    required this.totalSpendPaise,
    this.lastPurchaseAt,
  });

  final SupplierRow supplier;
  final int purchaseCount;
  final int totalSpendPaise;
  final String? lastPurchaseAt;
}

/// Manages wholesaler suppliers and atomic SQLite stock-in purchases (`Phase 70`).
class PurchaseRepository {
  PurchaseRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  static final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  static String? _normalizeOptionalText(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  /// Validates and normalizes an optional `YYYY-MM-DD` calendar date string.
  static String? normalizeExpiryDate(String? rawDate) {
    final clean = _normalizeOptionalText(rawDate);
    if (clean == null) {
      return null;
    }
    final match = _isoDatePattern.firstMatch(clean);
    if (match == null) {
      throw const ValidationFailure(
        'Expiry date must follow YYYY-MM-DD format.',
      );
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      throw const ValidationFailure('Expiry date is not a valid calendar date.');
    }
    return AppDates.formatBusinessDate(parsed);
  }

  static void _validatePurchaseInput(
    PurchaseInput input, {
    required String? normalizedExpiry,
  }) {
    if (input.qty <= 0) {
      throw const ValidationFailure(
        'Purchase quantity must be greater than zero.',
      );
    }
    if (input.costPaise < 0) {
      throw const ValidationFailure(
        'Purchase cost cannot be negative.',
      );
    }
    if (input.mrpPaise != null && input.mrpPaise! < 0) {
      throw const ValidationFailure(
        'Batch MRP cannot be negative.',
      );
    }
    if (input.onCredit && input.supplierId == null) {
      throw const ValidationFailure(
        'Select a supplier before recording a credit purchase.',
      );
    }
    // normalizedExpiry already validated if non-null.
    if (normalizedExpiry != null && normalizedExpiry.length != 10) {
      throw const ValidationFailure(
        'Expiry date must follow YYYY-MM-DD format.',
      );
    }
  }

  /// Creates a new supplier when `input.id == null` or updates an existing one.
  Future<SupplierRow> upsertSupplier(SupplierUpsertInput input) async {
    final cleanName = input.name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Supplier name is required.');
    }
    final cleanPhone = _normalizeOptionalText(input.phone);
    final cleanNotes = _normalizeOptionalText(input.notes);

    return db.transaction<SupplierRow>(() async {
      final supplierId = input.id;
      if (supplierId == null) {
        final insertedId = await db.into(db.suppliers).insert(
              SuppliersCompanion.insert(
                name: cleanName,
                phone: Value<String?>(cleanPhone),
                notes: Value<String?>(cleanNotes),
              ),
            );
        return (db.select(db.suppliers)
              ..where(($SuppliersTable t) => t.id.equals(insertedId)))
            .getSingle();
      }

      final existing = await getSupplierById(supplierId);
      if (existing == null) {
        throw StorageFailure('Supplier #$supplierId was not found.');
      }

      await (db.update(db.suppliers)
            ..where(($SuppliersTable t) => t.id.equals(supplierId)))
          .write(
        SuppliersCompanion(
          name: Value<String>(cleanName),
          phone: Value<String?>(cleanPhone),
          notes: Value<String?>(cleanNotes),
        ),
      );

      return (db.select(db.suppliers)
            ..where(($SuppliersTable t) => t.id.equals(supplierId)))
          .getSingle();
    });
  }

  /// Fetches a single [SupplierRow] by [supplierId], or `null` if absent.
  Future<SupplierRow?> getSupplierById(int supplierId) {
    final query = db.select(db.suppliers)
      ..where(($SuppliersTable t) => t.id.equals(supplierId));
    return query.getSingleOrNull();
  }

  SimpleSelectStatement<$SuppliersTable, SupplierRow> _buildSuppliersQuery(
    String searchQuery,
  ) {
    final query = db.select(db.suppliers);
    final trimmed = searchQuery.trim().toLowerCase();
    if (trimmed.isNotEmpty) {
      final pattern = '%$trimmed%';
      query.where(
        ($SuppliersTable t) =>
            t.name.lower().like(pattern) | t.phone.lower().like(pattern),
      );
    }
    query.orderBy(<OrderingTerm Function($SuppliersTable)>[
      ($SuppliersTable t) => OrderingTerm.asc(t.name),
      ($SuppliersTable t) => OrderingTerm.asc(t.id),
    ]);
    return query;
  }

  /// Watches saved suppliers ordered alphabetically, optionally filtered by [searchQuery].
  Stream<List<SupplierRow>> watchSuppliers({String searchQuery = ''}) {
    return _buildSuppliersQuery(searchQuery).watch();
  }

  /// Loads saved suppliers once, optionally filtered by [searchQuery].
  Future<List<SupplierRow>> listSuppliers({String searchQuery = ''}) {
    return _buildSuppliersQuery(searchQuery).get();
  }

  Selectable<QueryRow> _buildSupplierSummaryStatement({
    String searchQuery = '',
  }) {
    final trimmed = searchQuery.trim().toLowerCase();
    final variables = <Variable<Object>>[];
    final whereClause = StringBuffer();
    if (trimmed.isNotEmpty) {
      final pattern = '%$trimmed%';
      whereClause.write(
        ' WHERE LOWER(s.name) LIKE ? OR LOWER(COALESCE(s.phone, \'\')) LIKE ?',
      );
      variables
        ..add(Variable.withString(pattern))
        ..add(Variable.withString(pattern));
    }

    return db.customSelect(
      'SELECT s.id, s.name, s.phone, s.notes, '
      'CAST(COUNT(pe.id) AS INTEGER) AS purchase_count, '
      'CAST(COALESCE(SUM(pe.qty * pe.cost_paise), 0) AS INTEGER) AS total_spend_paise, '
      'MAX(pe.created_at) AS last_purchase_at '
      'FROM suppliers s '
      'LEFT JOIN purchase_entries pe ON pe.supplier_id = s.id'
      '$whereClause '
      'GROUP BY s.id, s.name, s.phone, s.notes '
      'ORDER BY total_spend_paise DESC, LOWER(s.name) ASC, s.id ASC;',
      variables: variables,
      readsFrom: <TableInfo<Table, Object?>>{db.suppliers, db.purchaseEntries},
    );
  }

  SupplierSummary _mapSupplierSummary(QueryRow row) {
    return SupplierSummary(
      supplier: SupplierRow(
        id: row.read<int>('id'),
        name: row.read<String>('name'),
        phone: row.readNullable<String>('phone'),
        notes: row.readNullable<String>('notes'),
      ),
      purchaseCount: row.read<int>('purchase_count'),
      totalSpendPaise: row.read<int>('total_spend_paise'),
      lastPurchaseAt: row.readNullable<String>('last_purchase_at'),
    );
  }

  /// Watches suppliers paired with integer-paise spend and entry counts.
  Stream<List<SupplierSummary>> watchSupplierSummaries({
    String searchQuery = '',
  }) {
    return _buildSupplierSummaryStatement(searchQuery: searchQuery)
        .watch()
        .map((List<QueryRow> rows) => rows.map(_mapSupplierSummary).toList());
  }

  /// Loads suppliers paired with integer-paise spend and entry counts once.
  Future<List<SupplierSummary>> listSupplierSummaries({
    String searchQuery = '',
  }) async {
    final rows = await _buildSupplierSummaryStatement(
      searchQuery: searchQuery,
    ).get();
    return rows.map(_mapSupplierSummary).toList(growable: false);
  }

  /// Atomically records a single purchase stock-in inside one SQLite
  /// transaction (`Phase 70`):
  /// 1. Inserts `purchase_entries` row.
  /// 2. Increments `products.stock_qty` (and `products.cost_paise` when requested).
  /// 3. Appends `stock_movements` row with `reason = 'purchase'`.
  Future<PurchaseRecordResult> recordPurchase(PurchaseInput input) async {
    final results = await recordPurchaseBatch(<PurchaseInput>[input]);
    return results.single;
  }

  /// Atomically records a wholesale batch of purchase items in one SQLite
  /// transaction; any failure rolls back the entire batch cleanly.
  Future<List<PurchaseRecordResult>> recordPurchaseBatch(
    List<PurchaseInput> inputs,
  ) async {
    if (inputs.isEmpty) {
      throw const ValidationFailure('At least one purchase item is required.');
    }

    final prepared = <({PurchaseInput input, String? normalizedExpiry})>[];
    for (final input in inputs) {
      final normalizedExpiry = normalizeExpiryDate(input.expiryDate);
      _validatePurchaseInput(input, normalizedExpiry: normalizedExpiry);
      prepared.add((input: input, normalizedExpiry: normalizedExpiry));
    }

    final createdAt = clock.nowIsoTimestamp();

    return db.transaction<List<PurchaseRecordResult>>(() async {
      final results = <PurchaseRecordResult>[];
      for (final item in prepared) {
        results.add(
          await _recordSinglePurchaseInTx(
            item.input,
            normalizedExpiry: item.normalizedExpiry,
            createdAt: createdAt,
          ),
        );
      }
      return results;
    });
  }

  Future<PurchaseRecordResult> _recordSinglePurchaseInTx(
    PurchaseInput input, {
    required String? normalizedExpiry,
    required String createdAt,
  }) async {
    final existingProduct = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(input.productId)))
        .getSingleOrNull();
    if (existingProduct == null) {
      throw StorageFailure('Product #${input.productId} was not found.');
    }

    SupplierRow? supplier;
    final supplierId = input.supplierId;
    if (supplierId != null) {
      supplier = await getSupplierById(supplierId);
      if (supplier == null) {
        throw StorageFailure('Supplier #$supplierId was not found.');
      }
    }

    final purchaseId = await db.into(db.purchaseEntries).insert(
          PurchaseEntriesCompanion.insert(
            supplierId: Value<int?>(supplierId),
            productId: input.productId,
            qty: input.qty,
            costPaise: input.costPaise,
            expiryDate: Value<String?>(normalizedExpiry),
            createdAt: createdAt,
          ),
        );

    final nextStock = existingProduct.stockQty + input.qty;
    await (db.update(db.products)
          ..where(($ProductsTable t) => t.id.equals(input.productId)))
        .write(
      ProductsCompanion(
        stockQty: Value<int>(nextStock),
        costPaise: input.updateProductCost
            ? Value<int?>(input.costPaise)
            : const Value<int?>.absent(),
      ),
    );

    if (input.updateProductCost &&
        input.costPaise != existingProduct.costPaise) {
      await PriceHistoryRepository.recordIfChangedInTx(
        db: db,
        productId: input.productId,
        oldPricePaise: existingProduct.pricePaise,
        newPricePaise: existingProduct.pricePaise,
        oldCostPaise: existingProduct.costPaise,
        newCostPaise: input.costPaise,
        source: PriceChangeSource.purchaseCost,
        changedAt: createdAt,
      );
    }

    final movementId = await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            productId: input.productId,
            qtyChange: input.qty,
            reason: StockAdjustmentReason.purchase.dbValue,
            createdAt: createdAt,
          ),
        );

    await BatchRepository(db: db, clock: clock).syncPurchaseBatchInTx(
      productId: input.productId,
      purchaseEntryId: purchaseId,
      qty: input.qty,
      costPaise: input.costPaise,
      mrpPaise: input.mrpPaise ?? existingProduct.pricePaise,
      batchNo: input.batchNo,
      expiryDate: normalizedExpiry,
      createdAt: createdAt,
    );

    final lineTotalPaise = input.qty * input.costPaise;
    if (input.onCredit && supplierId != null && lineTotalPaise > 0) {
      await VendorLedgerRepository(db: db, clock: clock)
          .recordCreditPurchaseInTx(
        supplierId: supplierId,
        amountPaise: lineTotalPaise,
        entryDate: AppDates.formatBusinessDate(clock.now()),
        dueDate: input.dueDate,
        invoiceRef: input.invoiceRef,
        purchaseEntryId: purchaseId,
        note: 'Stock-in ${existingProduct.name} × ${input.qty}',
      );
    }

    final entryRow = await (db.select(db.purchaseEntries)
          ..where(($PurchaseEntriesTable t) => t.id.equals(purchaseId)))
        .getSingle();
    final updatedProduct = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(input.productId)))
        .getSingle();
    final movementRow = await (db.select(db.stockMovements)
          ..where(($StockMovementsTable t) => t.id.equals(movementId)))
        .getSingle();

    return PurchaseRecordResult(
      purchaseEntry: entryRow,
      updatedProduct: updatedProduct,
      stockMovement: movementRow,
      supplier: supplier,
    );
  }

  Selectable<QueryRow> _buildPurchaseDetailStatement({
    String whereSql = '',
    List<Variable<Object>> variables = const <Variable<Object>>[],
    String orderBySql = 'pe.created_at DESC, pe.id DESC',
    int? limit,
  }) {
    if (limit != null && limit <= 0) {
      throw const ValidationFailure('Query limit must be greater than zero.');
    }
    final limitClause = limit == null ? '' : ' LIMIT $limit';
    final whereClause = whereSql.isEmpty ? '' : ' WHERE $whereSql';
    return db.customSelect(
      'SELECT pe.id, pe.branch_id, pe.supplier_id, pe.product_id, pe.qty, pe.cost_paise, '
      'pe.expiry_date, pe.created_at, '
      'p.name AS product_name, p.unit AS product_unit, '
      's.name AS supplier_name '
      'FROM purchase_entries pe '
      'INNER JOIN products p ON p.id = pe.product_id '
      'LEFT JOIN suppliers s ON s.id = pe.supplier_id'
      '$whereClause '
      'ORDER BY $orderBySql$limitClause;',
      variables: variables,
      readsFrom: <TableInfo<Table, Object?>>{
        db.purchaseEntries,
        db.products,
        db.suppliers,
      },
    );
  }

  PurchaseEntryDetail _mapPurchaseDetail(QueryRow row) {
    return PurchaseEntryDetail(
      entry: PurchaseEntryRow(
        id: row.read<int>('id'),
        branchId: row.readNullable<int>('branch_id') ?? 1,
        supplierId: row.readNullable<int>('supplier_id'),
        productId: row.read<int>('product_id'),
        qty: row.read<int>('qty'),
        costPaise: row.read<int>('cost_paise'),
        expiryDate: row.readNullable<String>('expiry_date'),
        createdAt: row.read<String>('created_at'),
      ),
      productName: row.read<String>('product_name'),
      productUnit: row.read<String>('product_unit'),
      supplierName: row.readNullable<String>('supplier_name'),
    );
  }

  /// Watches recent stock-in entries across all products (newest-first).
  Stream<List<PurchaseEntryDetail>> watchRecentPurchases({int limit = 50}) {
    return _buildPurchaseDetailStatement(limit: limit)
        .watch()
        .map((List<QueryRow> rows) => rows.map(_mapPurchaseDetail).toList());
  }

  /// Watches stock-in purchase entries for a single [productId] (newest-first).
  Stream<List<PurchaseEntryDetail>> watchPurchasesForProduct(
    int productId, {
    int limit = 50,
  }) {
    return _buildPurchaseDetailStatement(
      whereSql: 'pe.product_id = ?',
      variables: <Variable<Object>>[Variable.withInt(productId)],
      limit: limit,
    ).watch().map((List<QueryRow> rows) => rows.map(_mapPurchaseDetail).toList());
  }

  /// Watches stock-in purchase entries supplied by [supplierId] (newest-first).
  Stream<List<PurchaseEntryDetail>> watchPurchasesBySupplier(
    int supplierId, {
    int limit = 100,
  }) {
    return _buildPurchaseDetailStatement(
      whereSql: 'pe.supplier_id = ?',
      variables: <Variable<Object>>[Variable.withInt(supplierId)],
      limit: limit,
    ).watch().map((List<QueryRow> rows) => rows.map(_mapPurchaseDetail).toList());
  }

  Selectable<QueryRow> _buildExpiringStatement({
    required String upToDateIso,
    bool includeOutOfStock = false,
    int limit = 200,
  }) {
    final normalizedCutoff = normalizeExpiryDate(upToDateIso);
    if (normalizedCutoff == null) {
      throw const ValidationFailure('Expiry cutoff date is required.');
    }
    final stockCondition = includeOutOfStock ? '' : ' AND p.stock_qty > 0';
    return _buildPurchaseDetailStatement(
      whereSql:
          'pe.expiry_date IS NOT NULL AND p.active = 1$stockCondition AND pe.expiry_date <= ?',
      variables: <Variable<Object>>[Variable.withString(normalizedCutoff)],
      orderBySql: 'pe.expiry_date ASC, pe.id ASC',
      limit: limit,
    );
  }

  /// Watches purchase batches expiring on or before [upToDateIso], sorted FEFO.
  Stream<List<PurchaseEntryDetail>> watchExpiringPurchases({
    required String upToDateIso,
    bool includeOutOfStock = false,
    int limit = 200,
  }) {
    return _buildExpiringStatement(
      upToDateIso: upToDateIso,
      includeOutOfStock: includeOutOfStock,
      limit: limit,
    ).watch().map((List<QueryRow> rows) => rows.map(_mapPurchaseDetail).toList());
  }

  /// Loads purchase batches expiring on or before [upToDateIso], sorted FEFO.
  Future<List<PurchaseEntryDetail>> listExpiringPurchases({
    required String upToDateIso,
    bool includeOutOfStock = false,
    int limit = 200,
  }) async {
    final rows = await _buildExpiringStatement(
      upToDateIso: upToDateIso,
      includeOutOfStock: includeOutOfStock,
      limit: limit,
    ).get();
    return rows.map(_mapPurchaseDetail).toList(growable: false);
  }
}
