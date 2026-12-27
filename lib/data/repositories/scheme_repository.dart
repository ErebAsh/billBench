// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for Combo Packs, BOGO & Festival Schemes (`Phase 116`).
final schemeRepositoryProvider = Provider<SchemeRepository>((Ref ref) {
  return SchemeRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of all saved promotional schemes ordered by priority.
final allSchemesProvider = StreamProvider<List<PromoSchemeDefinition>>(
  (Ref ref) => ref.watch(schemeRepositoryProvider).watchSchemes(activeOnly: false),
);

/// Reactive stream of active promotional schemes for live counter billing.
final activeSchemesProvider = StreamProvider<List<PromoSchemeDefinition>>(
  (Ref ref) => ref.watch(schemeRepositoryProvider).watchSchemes(activeOnly: true),
);

/// Input payload for creating or updating a [PromoSchemeDefinition].
class PromoSchemeUpsertInput {
  const PromoSchemeUpsertInput({
    this.id,
    required this.code,
    required this.name,
    required this.schemeType,
    this.discountBps = 0,
    this.flatDiscountPaise = 0,
    this.bundlePricePaise = 0,
    this.minBillPaise = 0,
    this.priority = 0,
    this.isStackable = false,
    this.maxApplicationsPerBill,
    this.validFrom,
    this.validTo,
    this.active = true,
    this.components = const <PromoComponentRule>[],
  });

  final int? id;
  final String code;
  final String name;
  final PromoSchemeType schemeType;
  final int discountBps;
  final int flatDiscountPaise;
  final int bundlePricePaise;
  final int minBillPaise;
  final int priority;
  final bool isStackable;
  final int? maxApplicationsPerBill;
  final DateTime? validFrom;
  final DateTime? validTo;
  final bool active;
  final List<PromoComponentRule> components;
}

/// Transactional repository managing `promo_schemes` and `promo_scheme_components`
/// in SQLite (`Phase 116`).
class SchemeRepository {
  SchemeRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  /// Creates or updates a promotional scheme and replaces its components
  /// inside one atomic SQLite transaction.
  Future<PromoSchemeDefinition> saveScheme(PromoSchemeUpsertInput input) async {
    final normalizedCode = input.code.trim().toUpperCase();
    final trimmedName = input.name.trim();

    SchemeEngine.validateScheme(
      PromoSchemeDefinition(
        id: input.id ?? 0,
        code: normalizedCode,
        name: trimmedName,
        schemeType: input.schemeType,
        discountBps: input.discountBps,
        flatDiscountPaise: input.flatDiscountPaise,
        bundlePricePaise: input.bundlePricePaise,
        minBillPaise: input.minBillPaise,
        priority: input.priority,
        isStackable: input.isStackable,
        maxApplicationsPerBill: input.maxApplicationsPerBill,
        validFrom: input.validFrom,
        validTo: input.validTo,
        active: input.active,
        components: input.components,
      ),
    );

    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<PromoSchemeDefinition>(() async {
      // Verify every referenced product exists before foreign-key writes.
      for (final comp in input.components) {
        final product = await (db.select(db.products)
              ..where(($ProductsTable t) => t.id.equals(comp.productId)))
            .getSingleOrNull();
        if (product == null) {
          throw ValidationFailure('Product #${comp.productId} does not exist.');
        }
      }

      final duplicate = await (db.select(db.promoSchemes)
            ..where(($PromoSchemesTable t) => t.code.equals(normalizedCode)))
          .getSingleOrNull();
      if (duplicate != null && duplicate.id != input.id) {
        throw ValidationFailure('Scheme code "$normalizedCode" already exists.');
      }

      final int schemeId;
      if (input.id == null) {
        schemeId = await db.into(db.promoSchemes).insert(
              PromoSchemesCompanion.insert(
                code: normalizedCode,
                name: trimmedName,
                schemeType: input.schemeType.dbValue,
                discountBps: Value<int>(input.discountBps),
                flatDiscountPaise: Value<int>(input.flatDiscountPaise),
                bundlePricePaise: Value<int>(input.bundlePricePaise),
                minBillPaise: Value<int>(input.minBillPaise),
                priority: Value<int>(input.priority),
                isStackable: Value<bool>(input.isStackable),
                maxApplicationsPerBill:
                    Value<int?>(input.maxApplicationsPerBill),
                validFrom:
                    Value<String?>(input.validFrom?.toUtc().toIso8601String()),
                validTo:
                    Value<String?>(input.validTo?.toUtc().toIso8601String()),
                active: Value<bool>(input.active),
                createdAt: nowIso,
                updatedAt: nowIso,
              ),
            );
      } else {
        schemeId = input.id!;
        final updated = await (db.update(db.promoSchemes)
              ..where(($PromoSchemesTable t) => t.id.equals(schemeId)))
            .write(
          PromoSchemesCompanion(
            code: Value<String>(normalizedCode),
            name: Value<String>(trimmedName),
            schemeType: Value<String>(input.schemeType.dbValue),
            discountBps: Value<int>(input.discountBps),
            flatDiscountPaise: Value<int>(input.flatDiscountPaise),
            bundlePricePaise: Value<int>(input.bundlePricePaise),
            minBillPaise: Value<int>(input.minBillPaise),
            priority: Value<int>(input.priority),
            isStackable: Value<bool>(input.isStackable),
            maxApplicationsPerBill: Value<int?>(input.maxApplicationsPerBill),
            validFrom:
                Value<String?>(input.validFrom?.toUtc().toIso8601String()),
            validTo: Value<String?>(input.validTo?.toUtc().toIso8601String()),
            active: Value<bool>(input.active),
            updatedAt: Value<String>(nowIso),
          ),
        );
        if (updated == 0) {
          throw ValidationFailure('Scheme #$schemeId was not found.');
        }
        await (db.delete(db.promoSchemeComponents)
              ..where(($PromoSchemeComponentsTable t) =>
                  t.schemeId.equals(schemeId)))
            .go();
      }

      for (final comp in input.components) {
        await db.into(db.promoSchemeComponents).insert(
              PromoSchemeComponentsCompanion.insert(
                schemeId: schemeId,
                productId: comp.productId,
                role: comp.role.dbValue,
                requiredQty: comp.requiredQty,
              ),
            );
      }

      final loaded = await getById(schemeId);
      if (loaded == null) {
        throw const StorageFailure('Failed to reload saved promo scheme.');
      }
      return loaded;
    });
  }

  /// Toggles whether [schemeId] is enabled for live counter evaluation.
  Future<void> setActive(int schemeId, {required bool active}) async {
    final updated = await (db.update(db.promoSchemes)
          ..where(($PromoSchemesTable t) => t.id.equals(schemeId)))
        .write(
      PromoSchemesCompanion(
        active: Value<bool>(active),
        updatedAt: Value<String>(clock.nowIsoTimestamp()),
      ),
    );
    if (updated == 0) {
      throw ValidationFailure('Scheme #$schemeId was not found.');
    }
  }

  /// Removes a scheme and its component rows inside a single transaction.
  Future<void> deleteScheme(int schemeId) async {
    await db.transaction<void>(() async {
      await (db.delete(db.promoSchemeComponents)
            ..where(
              ($PromoSchemeComponentsTable t) => t.schemeId.equals(schemeId),
            ))
          .go();
      await (db.delete(db.promoSchemes)
            ..where(($PromoSchemesTable t) => t.id.equals(schemeId)))
          .go();
    });
  }

  Future<PromoSchemeDefinition?> getById(int schemeId) async {
    final row = await (db.select(db.promoSchemes)
          ..where(($PromoSchemesTable t) => t.id.equals(schemeId)))
        .getSingleOrNull();
    if (row == null) return null;
    final comps = await (db.select(db.promoSchemeComponents)
          ..where(($PromoSchemeComponentsTable t) => t.schemeId.equals(schemeId))
          ..orderBy(<OrderingTerm Function($PromoSchemeComponentsTable)>[
            ($PromoSchemeComponentsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return _hydrate(row, comps);
  }

  Future<List<PromoSchemeDefinition>> loadSchemes({
    bool activeOnly = false,
  }) async {
    final query = db.select(db.promoSchemes)
      ..orderBy(<OrderingTerm Function($PromoSchemesTable)>[
        ($PromoSchemesTable t) => OrderingTerm.desc(t.priority),
        ($PromoSchemesTable t) => OrderingTerm.asc(t.id),
      ]);
    if (activeOnly) {
      query.where(($PromoSchemesTable t) => t.active.equals(true));
    }
    final schemeRows = await query.get();
    if (schemeRows.isEmpty) return const <PromoSchemeDefinition>[];

    final ids = <int>[for (final r in schemeRows) r.id];
    final compRows = await (db.select(db.promoSchemeComponents)
          ..where(($PromoSchemeComponentsTable t) => t.schemeId.isIn(ids))
          ..orderBy(<OrderingTerm Function($PromoSchemeComponentsTable)>[
            ($PromoSchemeComponentsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final grouped = <int, List<PromoSchemeComponentRow>>{};
    for (final c in compRows) {
      grouped.putIfAbsent(c.schemeId, () => <PromoSchemeComponentRow>[]).add(c);
    }

    return <PromoSchemeDefinition>[
      for (final row in schemeRows)
        _hydrate(row, grouped[row.id] ?? const <PromoSchemeComponentRow>[]),
    ];
  }

  Stream<List<PromoSchemeDefinition>> watchSchemes({bool activeOnly = false}) {
    return (db.select(db.promoSchemes)).watch().asyncMap(
          (_) => loadSchemes(activeOnly: activeOnly),
        );
  }

  PromoSchemeDefinition _hydrate(
    PromoSchemeRow row,
    List<PromoSchemeComponentRow> comps,
  ) {
    return PromoSchemeDefinition(
      id: row.id,
      code: row.code,
      name: row.name,
      schemeType: PromoSchemeType.fromDbValue(row.schemeType),
      discountBps: row.discountBps,
      flatDiscountPaise: row.flatDiscountPaise,
      bundlePricePaise: row.bundlePricePaise,
      minBillPaise: row.minBillPaise,
      priority: row.priority,
      isStackable: row.isStackable,
      maxApplicationsPerBill: row.maxApplicationsPerBill,
      validFrom: row.validFrom == null ? null : DateTime.tryParse(row.validFrom!),
      validTo: row.validTo == null ? null : DateTime.tryParse(row.validTo!),
      active: row.active,
      components: <PromoComponentRule>[
        for (final c in comps)
          PromoComponentRule(
            productId: c.productId,
            role: PromoComponentRole.fromDbValue(c.role),
            requiredQty: c.requiredQty,
          ),
      ],
    );
  }
}
