// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for immutable `price_history` queries (`Phase 120`).
final priceHistoryRepositoryProvider = Provider<PriceHistoryRepository>((Ref ref) {
  return PriceHistoryRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of newest-first price & cost edits for a single product.
final productPriceHistoryProvider = StreamProvider.autoDispose
    .family<List<PriceHistoryEntryView>, int>((Ref ref, int productId) {
  return ref.watch(priceHistoryRepositoryProvider).watchForProduct(productId);
});

/// Joined view pairing a [PriceHistoryRow] with pure integer [MarginEvaluation]
/// and price/cost [PriceDeltaSummary] calculations (`Phase 120`).
class PriceHistoryEntryView {
  const PriceHistoryEntryView({
    required this.row,
    required this.source,
    required this.sellingDelta,
    required this.costDelta,
    required this.marginAfterEdit,
  });

  final PriceHistoryRow row;
  final PriceChangeSource source;
  final PriceDeltaSummary sellingDelta;
  final PriceDeltaSummary? costDelta;
  final MarginEvaluation marginAfterEdit;

  bool get didSellingPriceChange =>
      row.oldPricePaise == null || row.oldPricePaise != row.newPricePaise;

  bool get didCostPriceChange => row.oldCostPaise != row.newCostPaise;

  bool get isBelowCost => marginAfterEdit.isBelowCost;
}

/// Manages immutable `price_history` reads and shared transactional recording
/// helpers (`Phase 120`).
class PriceHistoryRepository {
  PriceHistoryRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  /// Records a `price_history` entry inside an active transaction when a new
  /// product is created or when selling price / cost price actually changes.
  ///
  /// Returns the inserted [PriceHistoryRow] id, or `null` if neither selling
  /// price nor cost price changed on an existing product.
  static Future<int?> recordIfChangedInTx({
    required AppDatabase db,
    required int productId,
    required int? oldPricePaise,
    required int newPricePaise,
    required int? oldCostPaise,
    required int? newCostPaise,
    required PriceChangeSource source,
    required String changedAt,
    String? reason,
  }) async {
    final isCreate = oldPricePaise == null;
    final priceChanged = oldPricePaise != newPricePaise;
    final costChanged = oldCostPaise != newCostPaise;
    if (!isCreate && !priceChanged && !costChanged) {
      return null;
    }

    final cleanReason = reason?.trim();
    return db.into(db.priceHistory).insert(
          PriceHistoryCompanion.insert(
            productId: productId,
            oldPricePaise: Value<int?>(oldPricePaise),
            newPricePaise: newPricePaise,
            oldCostPaise: Value<int?>(oldCostPaise),
            newCostPaise: Value<int?>(newCostPaise),
            changeSource: source.dbValue,
            reason: Value<String?>(
              cleanReason == null || cleanReason.isEmpty ? null : cleanReason,
            ),
            changedAt: changedAt,
          ),
        );
  }

  /// Watches all historical price & cost entries for [productId] newest first.
  Stream<List<PriceHistoryEntryView>> watchForProduct(int productId) {
    final query = db.select(db.priceHistory)
      ..where(($PriceHistoryTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($PriceHistoryTable)>[
        ($PriceHistoryTable t) => OrderingTerm.desc(t.changedAt),
        ($PriceHistoryTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch().map(
          (List<PriceHistoryRow> rows) =>
              rows.map(_toView).toList(growable: false),
        );
  }

  /// Lists all historical price & cost entries for [productId] newest first.
  Future<List<PriceHistoryEntryView>> listForProduct(int productId) async {
    final query = db.select(db.priceHistory)
      ..where(($PriceHistoryTable t) => t.productId.equals(productId))
      ..orderBy(<OrderingTerm Function($PriceHistoryTable)>[
        ($PriceHistoryTable t) => OrderingTerm.desc(t.changedAt),
        ($PriceHistoryTable t) => OrderingTerm.desc(t.id),
      ]);
    final rows = await query.get();
    return rows.map(_toView).toList(growable: false);
  }

  /// Fetches recent below-cost edits across the catalog for quick review.
  Future<List<PriceHistoryEntryView>> listBelowCostEdits({
    int limit = 50,
  }) async {
    final query = db.select(db.priceHistory)
      ..where(
        ($PriceHistoryTable t) =>
            t.newCostPaise.isNotNull() &
            t.newPricePaise.isSmallerThan(t.newCostPaise),
      )
      ..orderBy(<OrderingTerm Function($PriceHistoryTable)>[
        ($PriceHistoryTable t) => OrderingTerm.desc(t.changedAt),
        ($PriceHistoryTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    final rows = await query.get();
    return rows.map(_toView).toList(growable: false);
  }

  PriceHistoryEntryView _toView(PriceHistoryRow row) {
    final costDelta = row.newCostPaise == null && row.oldCostPaise == null
        ? null
        : (row.newCostPaise != null
            ? MarginGuard.computeDelta(
                oldPaise: row.oldCostPaise,
                newPaise: row.newCostPaise!,
              )
            : PriceDeltaSummary(
                oldPaise: row.oldCostPaise,
                newPaise: 0,
                deltaPaise: -(row.oldCostPaise ?? 0),
              ));

    return PriceHistoryEntryView(
      row: row,
      source: PriceChangeSource.fromDbValue(row.changeSource),
      sellingDelta: MarginGuard.computeDelta(
        oldPaise: row.oldPricePaise,
        newPaise: row.newPricePaise,
      ),
      costDelta: costDelta,
      marginAfterEdit: MarginGuard.evaluate(
        sellingPaise: row.newPricePaise,
        costPaise: row.newCostPaise,
      ),
    );
  }
}
