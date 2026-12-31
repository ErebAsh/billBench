// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/loyalty_tables.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for integer-points loyalty & store-credit ledger (`Phase 165`).
final loyaltyRepositoryProvider = Provider<LoyaltyRepository>((Ref ref) {
  return LoyaltyRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive store loyalty policy stream (`loyalty_configs` singleton `id = 1`).
final loyaltyConfigProvider = StreamProvider<LoyaltyPolicy>(
  (Ref ref) => ref.watch(loyaltyRepositoryProvider).watchConfig(),
);

/// Reactive customer loyalty wallet & store-credit ledger snapshot.
final customerLoyaltyWalletProvider =
    StreamProvider.autoDispose.family<LoyaltyWalletSnapshot?, int>(
  (Ref ref, int customerId) =>
      ref.watch(loyaltyRepositoryProvider).watchCustomerWallet(customerId),
);

/// Hydrated loyalty & store-credit wallet snapshot for one customer (`Phase 165`).
class LoyaltyWalletSnapshot {
  const LoyaltyWalletSnapshot({
    required this.customer,
    required this.policy,
    required this.pointsBalance,
    required this.redeemablePoints,
    required this.pointsValuePaise,
    required this.expiringSoonPoints,
    required this.pendingExpiryPoints,
    required this.storeCreditPaise,
    required this.loyaltyEntries,
    required this.storeCreditEntries,
  });

  final CustomerRow customer;
  final LoyaltyPolicy policy;

  /// Exact derived ledger sum `SUM(loyalty_entries.signed_points)`.
  final int pointsBalance;

  /// Unexpired spendable points `max(0, pointsBalance - pendingExpiryPoints)`.
  final int redeemablePoints;

  /// Exact rupee value of [redeemablePoints] at [LoyaltyPolicy.pointValuePaise].
  final int pointsValuePaise;

  /// Points scheduled to expire within the next 7 days.
  final int expiringSoonPoints;

  /// Unswept expired points detected by FIFO inspection (swept on next mutation).
  final int pendingExpiryPoints;

  /// Exact derived store-credit balance `SUM(store_credit_entries.signed_paise)`.
  final int storeCreditPaise;

  final List<LoyaltyEntryRow> loyaltyEntries;
  final List<StoreCreditEntryRow> storeCreditEntries;
}

/// Result of applying loyalty earn/redeem and store-credit redemption on a finalized bill.
class BillLoyaltyApplication {
  const BillLoyaltyApplication({
    required this.redeemedPoints,
    required this.redeemedPaise,
    required this.storeCreditRedeemedPaise,
    required this.earnedPoints,
  });

  static const BillLoyaltyApplication zero = BillLoyaltyApplication(
    redeemedPoints: 0,
    redeemedPaise: 0,
    storeCreditRedeemedPaise: 0,
    earnedPoints: 0,
  );

  final int redeemedPoints;
  final int redeemedPaise;
  final int storeCreditRedeemedPaise;
  final int earnedPoints;
}

/// Summary of loyalty & store-credit reversals recorded during `cancelBill`.
class BillLoyaltyReversal {
  const BillLoyaltyReversal({
    required this.clawedBackPoints,
    required this.restoredPoints,
    required this.restoredStoreCreditPaise,
  });

  static const BillLoyaltyReversal zero = BillLoyaltyReversal(
    clawedBackPoints: 0,
    restoredPoints: 0,
    restoredStoreCreditPaise: 0,
  );

  final int clawedBackPoints;
  final int restoredPoints;
  final int restoredStoreCreditPaise;
}

/// Per-customer ledger conservation mismatch reported by [LoyaltyRepository.verifyAllLoyaltyConservation].
class LoyaltyConservationMismatch {
  const LoyaltyConservationMismatch({
    required this.customerId,
    required this.kind,
    required this.expectedValue,
    required this.actualValue,
  });

  final int customerId;
  final String kind;
  final int expectedValue;
  final int actualValue;
}

/// Conservation check summary across all customers' loyalty & store-credit ledgers.
class LoyaltyConservationReport {
  const LoyaltyConservationReport({
    required this.checkedCustomers,
    required this.mismatches,
  });

  final int checkedCustomers;
  final List<LoyaltyConservationMismatch> mismatches;

  bool get isConserved => mismatches.isEmpty;
}

/// Atomic SQLite repository for append-only integer loyalty points and
/// store-credit wallets (`schema v20`, `Phase 165`).
class LoyaltyRepository {
  LoyaltyRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  static const int singletonConfigId = 1;
  static const Set<String> supportedTopUpMethods = <String>{'cash', 'upi'};

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  /// Converts a [LoyaltyConfigRow] into a pure [LoyaltyPolicy].
  static LoyaltyPolicy policyFromRow(LoyaltyConfigRow row) {
    return LoyaltyPolicy(
      enabled: row.enabled,
      earnSpendStepPaise: row.earnSpendStepPaise,
      earnPointsPerStep: row.earnPointsPerStep,
      minBillPaiseForEarn: row.minBillPaiseForEarn,
      pointValuePaise: row.pointValuePaise,
      maxRedeemBps: row.maxRedeemBps,
      minRedeemPoints: row.minRedeemPoints,
      expiryDays: row.expiryDays,
      allowEarnOnKhata: row.allowEarnOnKhata,
    );
  }

  /// Checks whether V20 loyalty tables exist in the active SQLite connection.
  Future<bool> hasLoyaltyTablesInTx() async {
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('loyalty_configs', 'loyalty_entries', 'store_credit_entries');",
        )
        .get();
    return rows.length == 3;
  }

  /// Watches singleton [LoyaltyPolicy] reactively, falling back to disabled
  /// defaults if not yet seeded.
  Stream<LoyaltyPolicy> watchConfig() {
    final query = db.select(db.loyaltyConfigs)
      ..where(($LoyaltyConfigsTable t) => t.id.equals(singletonConfigId));
    return query.watchSingleOrNull().map(
          (LoyaltyConfigRow? row) =>
              row == null ? LoyaltyPolicy.defaults() : policyFromRow(row),
        );
  }

  /// Reads singleton [LoyaltyPolicy] from SQLite, returning disabled defaults if absent.
  Future<LoyaltyPolicy> getConfig() async {
    if (!await hasLoyaltyTablesInTx()) {
      return LoyaltyPolicy.defaults();
    }
    final row = await (db.select(db.loyaltyConfigs)
          ..where(($LoyaltyConfigsTable t) => t.id.equals(singletonConfigId)))
        .getSingleOrNull();
    return row == null ? LoyaltyPolicy.defaults() : policyFromRow(row);
  }

  /// Validates and persists the singleton [LoyaltyPolicy] (`id = 1`).
  Future<LoyaltyPolicy> saveConfig(LoyaltyPolicy policy) async {
    policy.validate();
    final updatedAt = clock.nowIsoTimestamp();

    return db.transaction<LoyaltyPolicy>(() async {
      await db.into(db.loyaltyConfigs).insertOnConflictUpdate(
            LoyaltyConfigsCompanion.insert(
              id: const Value<int>(singletonConfigId),
              enabled: Value<bool>(policy.enabled),
              earnSpendStepPaise: Value<int>(policy.earnSpendStepPaise),
              earnPointsPerStep: Value<int>(policy.earnPointsPerStep),
              minBillPaiseForEarn: Value<int>(policy.minBillPaiseForEarn),
              pointValuePaise: Value<int>(policy.pointValuePaise),
              maxRedeemBps: Value<int>(policy.maxRedeemBps),
              minRedeemPoints: Value<int>(policy.minRedeemPoints),
              expiryDays: Value<int?>(policy.expiryDays),
              allowEarnOnKhata: Value<bool>(policy.allowEarnOnKhata),
              updatedAt: updatedAt,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'loyalty_config',
        entityId: singletonConfigId,
        eventType: 'loyalty_config.updated',
        payload: <String, Object?>{
          'enabled': policy.enabled,
          'earnSpendStepPaise': policy.earnSpendStepPaise,
          'earnPointsPerStep': policy.earnPointsPerStep,
          'minBillPaiseForEarn': policy.minBillPaiseForEarn,
          'pointValuePaise': policy.pointValuePaise,
          'maxRedeemBps': policy.maxRedeemBps,
          'minRedeemPoints': policy.minRedeemPoints,
          if (policy.expiryDays != null) 'expiryDays': policy.expiryDays,
          'allowEarnOnKhata': policy.allowEarnOnKhata,
        },
      );

      return getConfig();
    });
  }

  /// Watches [customerId]'s loyalty points & store-credit wallet reactively.
  Stream<LoyaltyWalletSnapshot?> watchCustomerWallet(int customerId) {
    final trigger = db.customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM loyalty_entries WHERE customer_id = ?) AS lc, '
      '(SELECT COUNT(*) FROM store_credit_entries WHERE customer_id = ?) AS sc;',
      variables: <Variable<Object>>[
        Variable.withInt(customerId),
        Variable.withInt(customerId),
      ],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.loyaltyConfigs,
        db.loyaltyEntries,
        db.storeCreditEntries,
      },
    );
    return trigger.watch().asyncMap(
          (List<QueryRow> _) => getCustomerWallet(customerId),
        );
  }

  /// Loads [customerId]'s derived loyalty points balance (`SUM(signed_points)`),
  /// FIFO expiry projection, and store-credit balance (`SUM(signed_paise)`).
  Future<LoyaltyWalletSnapshot?> getCustomerWallet(
    int customerId, {
    DateTime? asOf,
  }) async {
    final customer = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (customer == null) return null;

    final policy = await getConfig();
    final loyaltyRows = await (db.select(db.loyaltyEntries)
          ..where(($LoyaltyEntriesTable t) => t.customerId.equals(customerId))
          ..orderBy(<OrderingTerm Function($LoyaltyEntriesTable)>[
            ($LoyaltyEntriesTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();

    final storeCreditRows = await (db.select(db.storeCreditEntries)
          ..where(
            ($StoreCreditEntriesTable t) => t.customerId.equals(customerId),
          )
          ..orderBy(<OrderingTerm Function($StoreCreditEntriesTable)>[
            ($StoreCreditEntriesTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();

    final pointsBalance = loyaltyRows.fold<int>(
      0,
      (int sum, LoyaltyEntryRow r) => sum + r.signedPoints,
    );
    final storeCreditPaise = storeCreditRows.fold<int>(
      0,
      (int sum, StoreCreditEntryRow r) => sum + r.signedPaise,
    );

    final fifoPlan = _buildFifoPlan(
      chronologicalRows: loyaltyRows.reversed.toList(growable: false),
      asOf: asOf ?? clock.now(),
    );
    final redeemablePoints = math.max(
      0,
      pointsBalance - fifoPlan.totalPointsToExpire,
    );

    return LoyaltyWalletSnapshot(
      customer: customer,
      policy: policy,
      pointsBalance: pointsBalance,
      redeemablePoints: redeemablePoints,
      pointsValuePaise: redeemablePoints * policy.pointValuePaise,
      expiringSoonPoints: fifoPlan.expiringSoonPoints,
      pendingExpiryPoints: fifoPlan.totalPointsToExpire,
      storeCreditPaise: storeCreditPaise,
      loyaltyEntries: loyaltyRows,
      storeCreditEntries: storeCreditRows,
    );
  }

  /// Atomically sweeps all past-due FIFO loyalty earn lots into `'expire'` rows.
  ///
  /// When [customerId] is null, sweeps every customer with loyalty entries.
  Future<int> sweepExpiredPoints({
    int? customerId,
    DateTime? asOf,
  }) async {
    return db.transaction<int>(
      () => sweepExpiredPointsInTx(customerId: customerId, asOf: asOf),
    );
  }

  /// Transaction-scoped variant of [sweepExpiredPoints].
  Future<int> sweepExpiredPointsInTx({
    int? customerId,
    DateTime? asOf,
  }) async {
    if (!await hasLoyaltyTablesInTx()) return 0;
    final effectiveNow = asOf ?? clock.now();
    final createdAtIso = effectiveNow.toUtc().toIso8601String();

    final List<int> customerIds;
    if (customerId != null) {
      customerIds = <int>[customerId];
    } else {
      final rows = await db
          .customSelect('SELECT DISTINCT customer_id FROM loyalty_entries;')
          .get();
      customerIds = rows
          .map((QueryRow r) => r.read<int>('customer_id'))
          .toList(growable: false);
    }

    var totalExpired = 0;
    for (final cid in customerIds) {
      final rows = await (db.select(db.loyaltyEntries)
            ..where(($LoyaltyEntriesTable t) => t.customerId.equals(cid))
            ..orderBy(<OrderingTerm Function($LoyaltyEntriesTable)>[
              ($LoyaltyEntriesTable t) => OrderingTerm.asc(t.id),
            ]))
          .get();
      if (rows.isEmpty) continue;

      final plan = _buildFifoPlan(
        chronologicalRows: rows,
        asOf: effectiveNow,
      );
      if (plan.expiredActions.isEmpty) continue;

      for (final action in plan.expiredActions) {
        final signedPts = -action.pointsToExpire;
        final insertedId = await db.into(db.loyaltyEntries).insert(
              LoyaltyEntriesCompanion.insert(
                customerId: cid,
                entryType: LoyaltyEntryType.expire.dbValue,
                signedPoints: signedPts,
                pointValuePaiseSnapshot: action.pointValuePaiseSnapshot,
                paiseEquivalent: signedPts * action.pointValuePaiseSnapshot,
                sourceEarnEntryId: Value<int?>(action.sourceEarnEntryId),
                expiresAt: Value<String?>(action.expiresAtIso),
                note: Value<String?>(
                  'Expired points from earn lot #${action.sourceEarnEntryId}',
                ),
                createdAt: createdAtIso,
              ),
            );
        await _eventLog.appendEvent(
          entityType: 'loyalty_entry',
          entityId: insertedId,
          eventType: 'loyalty.points_expired',
          payload: <String, Object?>{
            'customerId': cid,
            'sourceEarnEntryId': action.sourceEarnEntryId,
            'expiredPoints': action.pointsToExpire,
            'expiresAt': action.expiresAtIso,
          },
        );
        totalExpired += action.pointsToExpire;
      }
    }
    return totalExpired;
  }

  /// Records a Cash or UPI customer advance deposit into [StoreCreditEntries].
  Future<StoreCreditEntryRow> issueStoreCreditAdvance({
    required int customerId,
    required int amountPaise,
    required String method,
    String? note,
    String? upiUtr,
  }) async {
    if (amountPaise <= 0) {
      throw const ValidationFailure(
        'Store credit advance amount must be greater than zero.',
      );
    }
    final normalizedMethod = method.trim().toLowerCase();
    if (!supportedTopUpMethods.contains(normalizedMethod)) {
      throw ValidationFailure('Unsupported payment method "$method".');
    }
    final validatedUtr = normalizedMethod == 'upi'
        ? UpiUtrValidator.validateOptional(upiUtr)
        : null;
    final createdAt = clock.nowIsoTimestamp();
    final cleanNote = note?.trim();

    return db.transaction<StoreCreditEntryRow>(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      final paymentId = await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              customerId: Value<int?>(customerId),
              method: normalizedMethod,
              amountPaise: amountPaise,
              paidAt: createdAt,
            ),
          );

      if (normalizedMethod == 'upi' && validatedUtr != null) {
        await UpiReconciliationRepository(
          db: db,
          clock: clock,
          eventLogRepository: _eventLog,
        ).attachReferenceInTx(
          paymentId: paymentId,
          createdAt: createdAt,
          utrCode: validatedUtr,
        );
      }

      final entryId = await db.into(db.storeCreditEntries).insert(
            StoreCreditEntriesCompanion.insert(
              customerId: customerId,
              entryType: StoreCreditEntryType.issueAdvance.dbValue,
              signedPaise: amountPaise,
              paymentId: Value<int?>(paymentId),
              note: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty)
                    ? 'Store credit advance (${normalizedMethod.toUpperCase()})'
                    : cleanNote,
              ),
              createdAt: createdAt,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'store_credit',
        entityId: entryId,
        eventType: 'store_credit.advance_issued',
        payload: <String, Object?>{
          'entryId': entryId,
          'customerId': customerId,
          'paymentId': paymentId,
          'method': normalizedMethod,
          'amountPaise': amountPaise,
        },
      );

      return (db.select(db.storeCreditEntries)
            ..where(($StoreCreditEntriesTable t) => t.id.equals(entryId)))
          .getSingle();
    });
  }

  /// Atomically converts [points] from a customer's loyalty wallet into
  /// non-expiring store credit at the current [LoyaltyPolicy.pointValuePaise].
  Future<StoreCreditEntryRow> convertPointsToStoreCredit({
    required int customerId,
    required int points,
    String? note,
  }) async {
    if (points <= 0) {
      throw const ValidationFailure(
        'Points to convert must be greater than zero.',
      );
    }
    final createdAt = clock.nowIsoTimestamp();
    final cleanNote = note?.trim();

    return db.transaction<StoreCreditEntryRow>(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      await sweepExpiredPointsInTx(customerId: customerId);
      final policy = await getConfig();
      final availablePoints = await _sumCustomerPointsInTx(customerId);
      if (points > availablePoints) {
        throw ValidationFailure(
          'Requested $points pts exceeds available balance ($availablePoints pts).',
        );
      }

      final paiseValue = points * policy.pointValuePaise;
      final loyaltyEntryId = await db.into(db.loyaltyEntries).insert(
            LoyaltyEntriesCompanion.insert(
              customerId: customerId,
              entryType: LoyaltyEntryType.redeem.dbValue,
              signedPoints: -points,
              pointValuePaiseSnapshot: policy.pointValuePaise,
              paiseEquivalent: -paiseValue,
              note: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty)
                    ? 'Converted $points pts to store credit'
                    : cleanNote,
              ),
              createdAt: createdAt,
            ),
          );

      final storeCreditEntryId = await db.into(db.storeCreditEntries).insert(
            StoreCreditEntriesCompanion.insert(
              customerId: customerId,
              entryType: StoreCreditEntryType.issuePointsConvert.dbValue,
              signedPaise: paiseValue,
              note: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty)
                    ? 'Converted from $points loyalty pts (#$loyaltyEntryId)'
                    : cleanNote,
              ),
              createdAt: createdAt,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'store_credit',
        entityId: storeCreditEntryId,
        eventType: 'loyalty.converted_to_store_credit',
        payload: <String, Object?>{
          'customerId': customerId,
          'points': points,
          'pointValuePaise': policy.pointValuePaise,
          'paiseValue': paiseValue,
          'loyaltyEntryId': loyaltyEntryId,
          'storeCreditEntryId': storeCreditEntryId,
        },
      );

      return (db.select(db.storeCreditEntries)
            ..where(
              ($StoreCreditEntriesTable t) => t.id.equals(storeCreditEntryId),
            ))
          .getSingle();
    });
  }

  /// Appends a manual signed loyalty-point adjustment (`adjust`).
  Future<LoyaltyEntryRow> adjustLoyaltyPoints({
    required int customerId,
    required int signedPoints,
    String? note,
  }) async {
    if (signedPoints == 0) {
      throw const ValidationFailure('Adjustment points cannot be zero.');
    }
    final createdAt = clock.nowIsoTimestamp();
    final cleanNote = note?.trim();

    return db.transaction<LoyaltyEntryRow>(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      final policy = await getConfig();
      if (signedPoints < 0) {
        await sweepExpiredPointsInTx(customerId: customerId);
        final current = await _sumCustomerPointsInTx(customerId);
        if (current + signedPoints < 0) {
          throw ValidationFailure(
            'Cannot deduct ${-signedPoints} pts; customer only has $current pts.',
          );
        }
      }

      final entryId = await db.into(db.loyaltyEntries).insert(
            LoyaltyEntriesCompanion.insert(
              customerId: customerId,
              entryType: LoyaltyEntryType.adjust.dbValue,
              signedPoints: signedPoints,
              pointValuePaiseSnapshot: policy.pointValuePaise,
              paiseEquivalent: signedPoints * policy.pointValuePaise,
              note: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty)
                    ? 'Manual loyalty adjustment'
                    : cleanNote,
              ),
              createdAt: createdAt,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'loyalty_entry',
        entityId: entryId,
        eventType: 'loyalty.adjusted',
        payload: <String, Object?>{
          'entryId': entryId,
          'customerId': customerId,
          'signedPoints': signedPoints,
          'pointValuePaise': policy.pointValuePaise,
        },
      );

      return (db.select(db.loyaltyEntries)
            ..where(($LoyaltyEntriesTable t) => t.id.equals(entryId)))
          .getSingle();
    });
  }

  /// Appends a manual signed store-credit adjustment inside a transaction.
  Future<StoreCreditEntryRow> adjustStoreCredit({
    required int customerId,
    required int signedPaise,
    String? note,
  }) async {
    if (signedPaise == 0) {
      throw const ValidationFailure('Adjustment amount cannot be zero.');
    }
    final createdAt = clock.nowIsoTimestamp();
    final cleanNote = note?.trim();

    return db.transaction<StoreCreditEntryRow>(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      if (signedPaise < 0) {
        final current = await _sumCustomerStoreCreditInTx(customerId);
        if (current + signedPaise < 0) {
          throw ValidationFailure(
            'Cannot deduct ${-signedPaise} paise; wallet balance is $current paise.',
          );
        }
      }

      final entryId = await db.into(db.storeCreditEntries).insert(
            StoreCreditEntriesCompanion.insert(
              customerId: customerId,
              entryType: StoreCreditEntryType.adjust.dbValue,
              signedPaise: signedPaise,
              note: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty)
                    ? 'Manual store credit adjustment'
                    : cleanNote,
              ),
              createdAt: createdAt,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'store_credit',
        entityId: entryId,
        eventType: 'store_credit.adjusted',
        payload: <String, Object?>{
          'entryId': entryId,
          'customerId': customerId,
          'signedPaise': signedPaise,
        },
      );

      return (db.select(db.storeCreditEntries)
            ..where(($StoreCreditEntriesTable t) => t.id.equals(entryId)))
          .getSingle();
    });
  }

  /// Atomically sweeps expired points, validates and posts redemptions, and
  /// awards earned points for [billId] inside an open `BillRepository.saveBill`
  /// SQLite transaction.
  Future<BillLoyaltyApplication> applyBillLoyaltyInTx({
    required int billId,
    required String billNo,
    required int? customerId,
    required int billTotalPaise,
    required int cashPaise,
    required int upiPaise,
    required int khataPaise,
    required int pointsToRedeem,
    required int storeCreditPaise,
    required String createdAtIso,
  }) async {
    if (!await hasLoyaltyTablesInTx()) {
      if (pointsToRedeem > 0 || storeCreditPaise > 0) {
        throw const StorageFailure(
          'Loyalty tables are unavailable on this database schema.',
        );
      }
      return BillLoyaltyApplication.zero;
    }

    if (customerId == null || customerId <= 0) {
      if (pointsToRedeem > 0 || storeCreditPaise > 0) {
        throw const ValidationFailure(
          'Select a customer before redeeming loyalty points or store credit.',
        );
      }
      return BillLoyaltyApplication.zero;
    }

    final policy = await getConfig();
    final parsedNow = DateTime.tryParse(createdAtIso) ?? clock.now();
    await sweepExpiredPointsInTx(customerId: customerId, asOf: parsedNow);

    var redeemedPoints = 0;
    var redeemedPaise = 0;
    if (pointsToRedeem > 0) {
      final availablePoints = await _sumCustomerPointsInTx(customerId);
      final redeemQuote = LoyaltyCalculator.validateAndQuoteRedemption(
        policy: policy,
        pointsToRedeem: pointsToRedeem,
        availablePoints: availablePoints,
        billTotalPaise: billTotalPaise,
        hasCustomer: true,
      );
      redeemedPoints = redeemQuote.pointsRedeemed;
      redeemedPaise = redeemQuote.redeemedPaise;

      await db.into(db.loyaltyEntries).insert(
            LoyaltyEntriesCompanion.insert(
              customerId: customerId,
              entryType: LoyaltyEntryType.redeem.dbValue,
              signedPoints: -redeemedPoints,
              pointValuePaiseSnapshot: policy.pointValuePaise,
              paiseEquivalent: -redeemedPaise,
              billId: Value<int?>(billId),
              note: Value<String?>('Redeemed on Bill $billNo'),
              createdAt: createdAtIso,
            ),
          );
    }

    var appliedStoreCredit = 0;
    if (storeCreditPaise > 0) {
      final availableCredit = await _sumCustomerStoreCreditInTx(customerId);
      appliedStoreCredit = LoyaltyCalculator.validateStoreCreditRedemption(
        requestedPaise: storeCreditPaise,
        availableStoreCreditPaise: availableCredit,
        remainingBillPaise: billTotalPaise - redeemedPaise,
        hasCustomer: true,
      );

      await db.into(db.storeCreditEntries).insert(
            StoreCreditEntriesCompanion.insert(
              customerId: customerId,
              entryType: StoreCreditEntryType.redeem.dbValue,
              signedPaise: -appliedStoreCredit,
              billId: Value<int?>(billId),
              note: Value<String?>('Redeemed on Bill $billNo'),
              createdAt: createdAtIso,
            ),
          );
    }

    final earnQuote = LoyaltyCalculator.computeEarnQuote(
      policy: policy,
      cashPaise: cashPaise,
      upiPaise: upiPaise,
      khataPaise: khataPaise,
      billTimestamp: parsedNow,
      hasCustomer: true,
    );

    if (earnQuote.earnedPoints > 0) {
      await db.into(db.loyaltyEntries).insert(
            LoyaltyEntriesCompanion.insert(
              customerId: customerId,
              entryType: LoyaltyEntryType.earn.dbValue,
              signedPoints: earnQuote.earnedPoints,
              pointValuePaiseSnapshot: earnQuote.pointValuePaise,
              paiseEquivalent: earnQuote.paiseEquivalent,
              billId: Value<int?>(billId),
              expiresAt: Value<String?>(earnQuote.expiresAtIso),
              note: Value<String?>('Earned on Bill $billNo'),
              createdAt: createdAtIso,
            ),
          );
    }

    return BillLoyaltyApplication(
      redeemedPoints: redeemedPoints,
      redeemedPaise: redeemedPaise,
      storeCreditRedeemedPaise: appliedStoreCredit,
      earnedPoints: earnQuote.earnedPoints,
    );
  }

  /// Atomically reverses earned loyalty points (`cancel_clawback`) and restores
  /// redeemed loyalty points & store credit (`cancel_restore`) on bill cancel.
  Future<BillLoyaltyReversal> reverseBillLoyaltyInTx({
    required int billId,
    required String billNo,
    required String cancelledAtIso,
  }) async {
    if (!await hasLoyaltyTablesInTx()) return BillLoyaltyReversal.zero;

    final entries = await (db.select(db.loyaltyEntries)
          ..where(($LoyaltyEntriesTable t) => t.billId.equals(billId))
          ..orderBy(<OrderingTerm Function($LoyaltyEntriesTable)>[
            ($LoyaltyEntriesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    var clawedBack = 0;
    var restoredPts = 0;

    if (entries.isNotEmpty) {
      final customerId = entries.first.customerId;
      final earnRows = entries
          .where(
            (LoyaltyEntryRow r) =>
                r.entryType == LoyaltyEntryType.earn.dbValue &&
                r.signedPoints > 0,
          )
          .toList(growable: false);
      final redeemRows = entries
          .where(
            (LoyaltyEntryRow r) =>
                r.entryType == LoyaltyEntryType.redeem.dbValue &&
                r.signedPoints < 0,
          )
          .toList(growable: false);

      for (final earn in earnRows) {
        final priorReturnClawbacks = entries
            .where(
              (LoyaltyEntryRow r) =>
                  r.entryType == LoyaltyEntryType.returnClawback.dbValue &&
                  r.signedPoints < 0,
            )
            .fold<int>(0, (int s, LoyaltyEntryRow r) => s + (-r.signedPoints));
        final alreadyExpiredRows = await (db.select(db.loyaltyEntries)
              ..where(
                ($LoyaltyEntriesTable t) =>
                    t.sourceEarnEntryId.equals(earn.id) &
                    t.entryType.equals(LoyaltyEntryType.expire.dbValue),
              ))
            .get();
        final alreadyExpired = alreadyExpiredRows.fold<int>(
          0,
          (int s, LoyaltyEntryRow r) => s + (-r.signedPoints),
        );
        final netToClawback = math.max(
          0,
          earn.signedPoints - priorReturnClawbacks - alreadyExpired,
        );
        if (netToClawback > 0) {
          await db.into(db.loyaltyEntries).insert(
                LoyaltyEntriesCompanion.insert(
                  customerId: customerId,
                  entryType: LoyaltyEntryType.cancelClawback.dbValue,
                  signedPoints: -netToClawback,
                  pointValuePaiseSnapshot: earn.pointValuePaiseSnapshot,
                  paiseEquivalent:
                      -netToClawback * earn.pointValuePaiseSnapshot,
                  billId: Value<int?>(billId),
                  sourceEarnEntryId: Value<int?>(earn.id),
                  note: Value<String?>(
                    'Clawback on cancelled Bill $billNo',
                  ),
                  createdAt: cancelledAtIso,
                ),
              );
          clawedBack += netToClawback;
        }
      }

      for (final redeem in redeemRows) {
        final pts = -redeem.signedPoints;
        if (pts <= 0) continue;
        await db.into(db.loyaltyEntries).insert(
              LoyaltyEntriesCompanion.insert(
                customerId: customerId,
                entryType: LoyaltyEntryType.cancelRestore.dbValue,
                signedPoints: pts,
                pointValuePaiseSnapshot: redeem.pointValuePaiseSnapshot,
                paiseEquivalent: pts * redeem.pointValuePaiseSnapshot,
                billId: Value<int?>(billId),
                note: Value<String?>(
                  'Restored points from cancelled Bill $billNo',
                ),
                createdAt: cancelledAtIso,
              ),
            );
        restoredPts += pts;
      }
    }

    final scEntries = await (db.select(db.storeCreditEntries)
          ..where(
            ($StoreCreditEntriesTable t) =>
                t.billId.equals(billId) &
                t.entryType.equals(StoreCreditEntryType.redeem.dbValue),
          ))
        .get();
    var restoredStoreCreditPaise = 0;
    for (final sc in scEntries) {
      final restoreAmt = -sc.signedPaise;
      if (restoreAmt <= 0) continue;
      await db.into(db.storeCreditEntries).insert(
            StoreCreditEntriesCompanion.insert(
              customerId: sc.customerId,
              entryType: StoreCreditEntryType.cancelRestore.dbValue,
              signedPaise: restoreAmt,
              billId: Value<int?>(billId),
              note: Value<String?>(
                'Restored store credit from cancelled Bill $billNo',
              ),
              createdAt: cancelledAtIso,
            ),
          );
      restoredStoreCreditPaise += restoreAmt;
    }

    return BillLoyaltyReversal(
      clawedBackPoints: clawedBack,
      restoredPoints: restoredPts,
      restoredStoreCreditPaise: restoredStoreCreditPaise,
    );
  }

  /// Atomically claws back proportional earned loyalty points when a sales return
  /// Credit Note is issued against [originalBillId].
  Future<int> applyReturnClawbackInTx({
    required int originalBillId,
    required String originalBillNo,
    required int salesReturnId,
    required String creditNoteNo,
    required int returnedPaise,
    required int billTotalPaise,
    required String createdAtIso,
  }) async {
    if (!await hasLoyaltyTablesInTx()) return 0;

    final billEntries = await (db.select(db.loyaltyEntries)
          ..where(($LoyaltyEntriesTable t) => t.billId.equals(originalBillId))
          ..orderBy(<OrderingTerm Function($LoyaltyEntriesTable)>[
            ($LoyaltyEntriesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    if (billEntries.isEmpty) return 0;

    final earnRows = billEntries
        .where(
          (LoyaltyEntryRow r) =>
              r.entryType == LoyaltyEntryType.earn.dbValue &&
              r.signedPoints > 0,
        )
        .toList(growable: false);
    if (earnRows.isEmpty) return 0;

    final originalEarned = earnRows.fold<int>(
      0,
      (int sum, LoyaltyEntryRow r) => sum + r.signedPoints,
    );
    final priorReversed = billEntries
        .where(
          (LoyaltyEntryRow r) =>
              (r.entryType == LoyaltyEntryType.returnClawback.dbValue ||
                  r.entryType == LoyaltyEntryType.cancelClawback.dbValue) &&
              r.signedPoints < 0,
        )
        .fold<int>(0, (int sum, LoyaltyEntryRow r) => sum + (-r.signedPoints));

    var alreadyExpired = 0;
    for (final earn in earnRows) {
      final expiredRows = await (db.select(db.loyaltyEntries)
            ..where(
              ($LoyaltyEntriesTable t) =>
                  t.sourceEarnEntryId.equals(earn.id) &
                  t.entryType.equals(LoyaltyEntryType.expire.dbValue),
            ))
          .get();
      alreadyExpired += expiredRows.fold<int>(
        0,
        (int sum, LoyaltyEntryRow r) => sum + (-r.signedPoints),
      );
    }

    final clawback = LoyaltyCalculator.computeReturnClawback(
      originalEarnedPoints: originalEarned,
      alreadyReversedPoints: priorReversed + alreadyExpired,
      returnedPaise: returnedPaise,
      billTotalPaise: billTotalPaise,
    );
    if (clawback <= 0) return 0;

    final firstEarn = earnRows.first;
    await db.into(db.loyaltyEntries).insert(
          LoyaltyEntriesCompanion.insert(
            customerId: firstEarn.customerId,
            entryType: LoyaltyEntryType.returnClawback.dbValue,
            signedPoints: -clawback,
            pointValuePaiseSnapshot: firstEarn.pointValuePaiseSnapshot,
            paiseEquivalent: -clawback * firstEarn.pointValuePaiseSnapshot,
            billId: Value<int?>(originalBillId),
            salesReturnId: Value<int?>(salesReturnId),
            sourceEarnEntryId: Value<int?>(firstEarn.id),
            note: Value<String?>(
              'Clawback on Credit Note $creditNoteNo (Bill $originalBillNo)',
            ),
            createdAt: createdAtIso,
          ),
        );

    return clawback;
  }

  /// Verifies strict append-only sum conservation and paise-equivalent parity
  /// across every customer in SQLite (`Phase 165`).
  Future<LoyaltyConservationReport> verifyAllLoyaltyConservation() async {
    final customers = await db.select(db.customers).get();
    final mismatches = <LoyaltyConservationMismatch>[];

    for (final c in customers) {
      final wallet = await getCustomerWallet(c.id);
      if (wallet == null) continue;

      final sqlPointsRow = await db
          .customSelect(
            'SELECT CAST(COALESCE(SUM(signed_points), 0) AS INTEGER) AS total '
            'FROM loyalty_entries WHERE customer_id = ?;',
            variables: <Variable<Object>>[Variable.withInt(c.id)],
          )
          .getSingle();
      final sqlPoints = sqlPointsRow.read<int>('total');
      if (wallet.pointsBalance != sqlPoints) {
        mismatches.add(
          LoyaltyConservationMismatch(
            customerId: c.id,
            kind: 'loyalty_points',
            expectedValue: sqlPoints,
            actualValue: wallet.pointsBalance,
          ),
        );
      }

      final sqlScRow = await db
          .customSelect(
            'SELECT CAST(COALESCE(SUM(signed_paise), 0) AS INTEGER) AS total '
            'FROM store_credit_entries WHERE customer_id = ?;',
            variables: <Variable<Object>>[Variable.withInt(c.id)],
          )
          .getSingle();
      final sqlSc = sqlScRow.read<int>('total');
      if (wallet.storeCreditPaise != sqlSc) {
        mismatches.add(
          LoyaltyConservationMismatch(
            customerId: c.id,
            kind: 'store_credit_paise',
            expectedValue: sqlSc,
            actualValue: wallet.storeCreditPaise,
          ),
        );
      }
    }

    return LoyaltyConservationReport(
      checkedCustomers: customers.length,
      mismatches: List<LoyaltyConservationMismatch>.unmodifiable(mismatches),
    );
  }

  Future<int> _sumCustomerPointsInTx(int customerId) async {
    final row = await db
        .customSelect(
          'SELECT CAST(COALESCE(SUM(signed_points), 0) AS INTEGER) AS total '
          'FROM loyalty_entries WHERE customer_id = ?;',
          variables: <Variable<Object>>[Variable.withInt(customerId)],
        )
        .getSingle();
    return row.read<int>('total');
  }

  Future<int> _sumCustomerStoreCreditInTx(int customerId) async {
    final row = await db
        .customSelect(
          'SELECT CAST(COALESCE(SUM(signed_paise), 0) AS INTEGER) AS total '
          'FROM store_credit_entries WHERE customer_id = ?;',
          variables: <Variable<Object>>[Variable.withInt(customerId)],
        )
        .getSingle();
    return row.read<int>('total');
  }

  /// Loads loyalty earn/redeem and store-credit redemption totals for [billId].
  Future<BillLoyaltyApplication> loadBillLoyaltyTotals(int billId) async {
    if (!await hasLoyaltyTablesInTx()) return BillLoyaltyApplication.zero;
    final lRows = await (db.select(db.loyaltyEntries)
          ..where(($LoyaltyEntriesTable t) => t.billId.equals(billId)))
        .get();
    var redeemedPts = 0;
    var redeemedPaise = 0;
    var earnedPts = 0;
    for (final r in lRows) {
      final type = LoyaltyEntryType.fromDbValue(r.entryType);
      if (type == LoyaltyEntryType.redeem && r.signedPoints < 0) {
        redeemedPts += -r.signedPoints;
        redeemedPaise += -r.paiseEquivalent;
      } else if (type == LoyaltyEntryType.earn && r.signedPoints > 0) {
        earnedPts += r.signedPoints;
      }
    }
    final scRows = await (db.select(db.storeCreditEntries)
          ..where(
            ($StoreCreditEntriesTable t) =>
                t.billId.equals(billId) &
                t.entryType.equals(StoreCreditEntryType.redeem.dbValue),
          ))
        .get();
    final scPaise = scRows.fold<int>(
      0,
      (int sum, StoreCreditEntryRow r) => sum + (-r.signedPaise),
    );
    return BillLoyaltyApplication(
      redeemedPoints: redeemedPts,
      redeemedPaise: redeemedPaise,
      storeCreditRedeemedPaise: scPaise,
      earnedPoints: earnedPts,
    );
  }

  LoyaltyFifoPlan _buildFifoPlan({
    required List<LoyaltyEntryRow> chronologicalRows,
    required DateTime asOf,
  }) {
    final earnLots = <LoyaltyEarnLot>[];
    var totalRestoresAndPositiveAdjustments = 0;
    var totalNonExpiryDebits = 0;
    final alreadyExpiredOrClawedBackByEarnId = <int, int>{};

    for (final row in chronologicalRows) {
      final type = LoyaltyEntryType.fromDbValue(row.entryType);
      if (type == LoyaltyEntryType.earn && row.signedPoints > 0) {
        earnLots.add(
          LoyaltyEarnLot(
            entryId: row.id,
            points: row.signedPoints,
            pointValuePaiseSnapshot: row.pointValuePaiseSnapshot,
            expiresAtIso: row.expiresAt,
          ),
        );
      } else if ((type == LoyaltyEntryType.expire ||
              type == LoyaltyEntryType.cancelClawback ||
              type == LoyaltyEntryType.returnClawback) &&
          row.signedPoints < 0) {
        final earnId = row.sourceEarnEntryId;
        if (earnId != null) {
          alreadyExpiredOrClawedBackByEarnId[earnId] =
              (alreadyExpiredOrClawedBackByEarnId[earnId] ?? 0) +
                  (-row.signedPoints);
        } else {
          totalNonExpiryDebits += -row.signedPoints;
        }
      } else if (row.signedPoints > 0) {
        totalRestoresAndPositiveAdjustments += row.signedPoints;
      } else if (row.signedPoints < 0) {
        totalNonExpiryDebits += -row.signedPoints;
      }
    }

    return LoyaltyCalculator.planFifoExpiry(
      earnLots: earnLots,
      totalRestoresAndPositiveAdjustments: totalRestoresAndPositiveAdjustments,
      totalNonExpiryDebits: totalNonExpiryDebits,
      alreadyExpiredByEarnId: alreadyExpiredOrClawedBackByEarnId,
      asOf: asOf,
    );
  }
}
