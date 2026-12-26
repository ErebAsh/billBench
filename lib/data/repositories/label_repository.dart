// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for weighed-pack (`SL`) label persistence.
final labelRepositoryProvider = Provider<LabelRepository>((Ref ref) {
  return LabelRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Hydrated weighed label row paired with its parent [ProductRow].
class LabelWithProduct {
  const LabelWithProduct({
    required this.label,
    required this.product,
  });

  final LabelRow label;
  final ProductRow product;

  bool get isSold => label.soldBillId != null;
}

/// Repository managing unique `SL<id>` weighed pack labels (`F4`, `T4`, `T11`).
class LabelRepository {
  LabelRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  /// Generates [copyCount] unique `SL<id>` label rows inside one transaction (`F4`).
  ///
  /// Each row stores its own immutable [pricePaise] snapshot so subsequent
  /// edits to `products.price_paise` never affect printed labels (`T11`).
  Future<List<LabelRow>> createBatchLabels({
    required int productId,
    required int qty,
    required int pricePaise,
    required int copyCount,
  }) async {
    if (qty <= 0) {
      throw const ValidationFailure('Label quantity must be greater than zero.');
    }
    if (pricePaise < 0) {
      throw const ValidationFailure('Label price cannot be negative.');
    }
    if (copyCount <= 0) {
      throw const ValidationFailure('Copy count must be at least 1.');
    }

    final createdAt = clock.nowIsoTimestamp();
    final nonceBase = clock.now().microsecondsSinceEpoch;

    return db.transaction<List<LabelRow>>(() async {
      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .getSingleOrNull();
      if (product == null) {
        throw StorageFailure('Product #$productId was not found.');
      }

      final created = <LabelRow>[];
      for (var i = 0; i < copyCount; i++) {
        // Insert with unique placeholder code, then bind canonical `SL<id>`.
        final tempCode = '__pending_${nonceBase}_$i';
        final insertedId = await db.into(db.labels).insert(
              LabelsCompanion.insert(
                code: tempCode,
                productId: productId,
                qty: qty,
                pricePaise: pricePaise,
                createdAt: createdAt,
              ),
            );
        final canonicalCode = BarcodeParser.formatWeighedLabelCode(insertedId);
        await (db.update(db.labels)
              ..where(($LabelsTable t) => t.id.equals(insertedId)))
            .write(LabelsCompanion(code: Value<String>(canonicalCode)));

        final row = await (db.select(db.labels)
              ..where(($LabelsTable t) => t.id.equals(insertedId)))
            .getSingle();
        created.add(row);
      }

      return created;
    });
  }

  /// Looks up a label row by its normalized code (`SL<id>`), or `null` if absent.
  Future<LabelRow?> getByCode(String code) {
    final trimmed = code.trim().toUpperCase();
    if (trimmed.isEmpty) return Future<LabelRow?>.value();

    final query = db.select(db.labels)
      ..where(($LabelsTable t) => t.code.equals(trimmed));
    return query.getSingleOrNull();
  }

  /// Looks up a label paired with its parent product for cart scanning (`T4`).
  Future<LabelWithProduct?> getDetailByCode(String code) async {
    final label = await getByCode(code);
    if (label == null) return null;

    final product = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(label.productId)))
        .getSingleOrNull();
    if (product == null) return null;

    return LabelWithProduct(label: label, product: product);
  }

  /// Watches the most recently generated labels (newest first).
  Stream<List<LabelRow>> watchRecentLabels({int limit = 50}) {
    final query = db.select(db.labels)
      ..orderBy(<OrderingTerm Function($LabelsTable)>[
        ($LabelsTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Watches generated labels belonging to [productId] (newest first).
  Stream<List<LabelRow>> watchLabelsForProduct(int productId) {
    final query = db.select(db.labels)
      ..where(($LabelsTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($LabelsTable)>[
        ($LabelsTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch();
  }
}
