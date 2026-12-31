// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for container/bottle deposit & exchange tracking (`Phase 169`).
final depositRepositoryProvider = Provider<DepositRepository>((Ref ref) {
  return DepositRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive deposit ledger stream for a single [customerId].
final customerDepositLedgerProvider =
    StreamProvider.autoDispose.family<CustomerDepositLedgerSummary, int>(
  (Ref ref, int customerId) =>
      ref.watch(depositRepositoryProvider).watchCustomerDeposits(customerId),
);

/// Reactive global deposit liability summary across all customers.
final globalDepositSummaryProvider = StreamProvider<GlobalDepositSummary>(
  (Ref ref) => ref.watch(depositRepositoryProvider).watchGlobalSummary(),
);

/// Repository persisting append-only returnable container deposit entries (`Phase 169`).
class DepositRepository {
  DepositRepository({
    required this.db,
    required this.clock,
    EventLogRepository? eventLogRepository,
  }) : _eventLog = eventLogRepository ??
            EventLogRepository(db: db, clock: clock);

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository _eventLog;

  /// Reactive stream of reconciled holdings & history for [customerId].
  Stream<CustomerDepositLedgerSummary> watchCustomerDeposits(int customerId) {
    final query = db.select(db.containerDepositEntries)
      ..where(($ContainerDepositEntriesTable t) => t.customerId.equals(customerId))
      ..orderBy(<OrderingTerm Function($ContainerDepositEntriesTable)>[
        ($ContainerDepositEntriesTable t) => OrderingTerm.desc(t.createdAt),
        ($ContainerDepositEntriesTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch().map(
          (List<ContainerDepositEntryRow> rows) =>
              DepositLedger.reconcileCustomer(
            customerId: customerId,
            entries: rows.map(_toDomain).toList(growable: false),
          ),
        );
  }

  /// Reactive stream summarizing global outstanding container liabilities.
  Stream<GlobalDepositSummary> watchGlobalSummary() {
    final query = db.select(db.containerDepositEntries)
      ..orderBy(<OrderingTerm Function($ContainerDepositEntriesTable)>[
        ($ContainerDepositEntriesTable t) => OrderingTerm.desc(t.createdAt),
        ($ContainerDepositEntriesTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch().map(
          (List<ContainerDepositEntryRow> rows) =>
              DepositLedger.reconcileAll(
            rows.map(_toDomain).toList(growable: false),
          ),
        );
  }

  /// Synchronously queries and reconciles [customerId]'s deposit holdings.
  Future<CustomerDepositLedgerSummary> getCustomerDeposits(
    int customerId,
  ) async {
    final rows = await _loadCustomerRows(customerId);
    return DepositLedger.reconcileCustomer(
      customerId: customerId,
      entries: rows.map(_toDomain).toList(growable: false),
    );
  }

  /// Issues returnable containers with refundable security deposit collected via
  /// Cash, UPI, or added to customer Khata (`billId == null` for standalone issue).
  Future<ContainerDepositEntryRow> issueContainerDeposit({
    required int customerId,
    required ContainerType containerType,
    String? containerLabel,
    required int qty,
    int? unitDepositPaise,
    DepositSettlementMethod settlementMethod = DepositSettlementMethod.cash,
    int? billId,
    String? note,
  }) async {
    if (settlementMethod == DepositSettlementMethod.none) {
      throw const ValidationFailure(
        'Select Cash, UPI, or Khata to record container deposit.',
      );
    }
    final ratePaise = unitDepositPaise ?? containerType.defaultDepositPaise;
    final totalDepositPaise = DepositLedger.computeIssueAmountPaise(
      qty: qty,
      unitDepositPaise: ratePaise,
    );
    final label = DepositLedger.normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final cleanNote = _cleanOptional(note);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<ContainerDepositEntryRow>(() async {
      await _requireCustomerInTx(customerId);

      final id = await db.into(db.containerDepositEntries).insert(
            ContainerDepositEntriesCompanion.insert(
              customerId: customerId,
              billId: Value<int?>(billId),
              containerType: containerType.dbValue,
              containerLabel: label,
              eventType: ContainerDepositEventType.issue.dbValue,
              signedQty: qty,
              exchangeQty: const Value<int>(0),
              unitDepositPaise: ratePaise,
              signedLiabilityPaise: totalDepositPaise,
              settlementMethod: Value<String>(settlementMethod.dbValue),
              note: Value<String?>(cleanNote),
              createdAt: nowIso,
            ),
          );

      if (billId == null) {
        if (settlementMethod == DepositSettlementMethod.khata) {
          await db.into(db.khataEntries).insert(
                KhataEntriesCompanion.insert(
                  customerId: customerId,
                  amountPaise: totalDepositPaise,
                  createdAt: nowIso,
                  note: Value<String?>(
                    cleanNote ?? 'Container Deposit: $qty x $label',
                  ),
                ),
              );
        } else {
          await db.into(db.payments).insert(
                PaymentsCompanion.insert(
                  billId: const Value<int?>(null),
                  customerId: Value<int?>(customerId),
                  method: settlementMethod.dbValue,
                  amountPaise: totalDepositPaise,
                  paidAt: nowIso,
                ),
              );
        }
      }

      await _eventLog.appendEvent(
        entityType: 'container_deposit',
        entityId: id,
        eventType: 'deposit.issued',
        payload: <String, Object?>{
          'customerId': customerId,
          'containerType': containerType.dbValue,
          'containerLabel': label,
          'qty': qty,
          'unitDepositPaise': ratePaise,
          'totalDepositPaise': totalDepositPaise,
          'settlementMethod': settlementMethod.dbValue,
        },
      );

      return (db.select(db.containerDepositEntries)
            ..where(($ContainerDepositEntriesTable t) => t.id.equals(id)))
          .getSingle();
    });
  }

  /// Atomically processes a partial or full container return using FIFO deposit
  /// lot calculation and refunds via Cash, UPI, or Khata Credit.
  Future<({ContainerDepositEntryRow entry, DepositReturnQuote quote})>
      returnContainersAndRefund({
    required int customerId,
    required ContainerType containerType,
    required String containerLabel,
    required int returnQty,
    DepositSettlementMethod refundMethod = DepositSettlementMethod.cash,
    String? note,
  }) async {
    if (refundMethod == DepositSettlementMethod.none) {
      throw const ValidationFailure(
        'Select Cash, UPI, or Khata Credit to refund security deposit.',
      );
    }
    final normalizedLabel = DepositLedger.normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final cleanNote = _cleanOptional(note);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<
        ({ContainerDepositEntryRow entry, DepositReturnQuote quote})>(
      () async {
        await _requireCustomerInTx(customerId);
        final rows = await _loadCustomerRows(customerId);
        final quote = DepositLedger.quotePartialReturn(
          entries: rows.map(_toDomain).toList(growable: false),
          containerType: containerType,
          containerLabel: normalizedLabel,
          returnQty: returnQty,
        );

        final id = await db.into(db.containerDepositEntries).insert(
              ContainerDepositEntriesCompanion.insert(
                customerId: customerId,
                containerType: containerType.dbValue,
                containerLabel: normalizedLabel,
                eventType: ContainerDepositEventType.returnRefund.dbValue,
                signedQty: -quote.returnQty,
                exchangeQty: const Value<int>(0),
                unitDepositPaise: quote.weightedUnitDepositPaise > 0
                    ? quote.weightedUnitDepositPaise
                    : containerType.defaultDepositPaise,
                signedLiabilityPaise: -quote.refundPaise,
                settlementMethod: Value<String>(refundMethod.dbValue),
                note: Value<String?>(cleanNote),
                createdAt: nowIso,
              ),
            );

        if (refundMethod == DepositSettlementMethod.khata) {
          await db.into(db.khataEntries).insert(
                KhataEntriesCompanion.insert(
                  customerId: customerId,
                  amountPaise: -quote.refundPaise,
                  createdAt: nowIso,
                  note: Value<String?>(
                    cleanNote ??
                        'Container Return Credit: ${quote.returnQty} x $normalizedLabel',
                  ),
                ),
              );
        }

        await _eventLog.appendEvent(
          entityType: 'container_deposit',
          entityId: id,
          eventType: 'deposit.returned',
          payload: <String, Object?>{
            'customerId': customerId,
            'containerType': containerType.dbValue,
            'containerLabel': normalizedLabel,
            'returnQty': quote.returnQty,
            'refundPaise': quote.refundPaise,
            'remainingQty': quote.remainingQty,
            'remainingLiabilityPaise': quote.remainingLiabilityPaise,
            'refundMethod': refundMethod.dbValue,
          },
        );

        final entry = await (db.select(db.containerDepositEntries)
              ..where(($ContainerDepositEntriesTable t) => t.id.equals(id)))
            .getSingle();
        return (entry: entry, quote: quote);
      },
    );
  }

  /// Logs a 1:1 empty-for-full container swap with `0` deposit charge/refund.
  Future<ContainerDepositEntryRow> recordContainerExchange({
    required int customerId,
    required ContainerType containerType,
    required String containerLabel,
    required int exchangeQty,
    bool requireExistingHolding = true,
    String? note,
  }) async {
    final normalizedLabel = DepositLedger.normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final cleanNote = _cleanOptional(note);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<ContainerDepositEntryRow>(() async {
      await _requireCustomerInTx(customerId);
      final rows = await _loadCustomerRows(customerId);
      DepositLedger.validateExchange(
        entries: rows.map(_toDomain).toList(growable: false),
        containerType: containerType,
        containerLabel: normalizedLabel,
        exchangeQty: exchangeQty,
        requireExistingHolding: requireExistingHolding,
      );

      final existingRate = rows.isNotEmpty
          ? rows.last.unitDepositPaise
          : containerType.defaultDepositPaise;

      final id = await db.into(db.containerDepositEntries).insert(
            ContainerDepositEntriesCompanion.insert(
              customerId: customerId,
              containerType: containerType.dbValue,
              containerLabel: normalizedLabel,
              eventType: ContainerDepositEventType.exchange.dbValue,
              signedQty: 0,
              exchangeQty: Value<int>(exchangeQty),
              unitDepositPaise: existingRate > 0
                  ? existingRate
                  : containerType.defaultDepositPaise,
              signedLiabilityPaise: 0,
              settlementMethod: Value<String>(DepositSettlementMethod.none.dbValue),
              note: Value<String?>(cleanNote),
              createdAt: nowIso,
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'container_deposit',
        entityId: id,
        eventType: 'deposit.exchanged',
        payload: <String, Object?>{
          'customerId': customerId,
          'containerType': containerType.dbValue,
          'containerLabel': normalizedLabel,
          'exchangeQty': exchangeQty,
        },
      );

      return (db.select(db.containerDepositEntries)
            ..where(($ContainerDepositEntriesTable t) => t.id.equals(id)))
          .getSingle();
    });
  }

  /// Releases deposit liability when containers are damaged or permanently lost.
  Future<({ContainerDepositEntryRow entry, DepositReturnQuote quote})>
      forfeitContainerDeposit({
    required int customerId,
    required ContainerType containerType,
    required String containerLabel,
    required int forfeitQty,
    String? note,
  }) async {
    final normalizedLabel = DepositLedger.normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final cleanNote = _cleanOptional(note);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<
        ({ContainerDepositEntryRow entry, DepositReturnQuote quote})>(
      () async {
        await _requireCustomerInTx(customerId);
        final rows = await _loadCustomerRows(customerId);
        final quote = DepositLedger.quotePartialReturn(
          entries: rows.map(_toDomain).toList(growable: false),
          containerType: containerType,
          containerLabel: normalizedLabel,
          returnQty: forfeitQty,
        );

        final id = await db.into(db.containerDepositEntries).insert(
              ContainerDepositEntriesCompanion.insert(
                customerId: customerId,
                containerType: containerType.dbValue,
                containerLabel: normalizedLabel,
                eventType: ContainerDepositEventType.forfeit.dbValue,
                signedQty: -quote.returnQty,
                exchangeQty: const Value<int>(0),
                unitDepositPaise: quote.weightedUnitDepositPaise > 0
                    ? quote.weightedUnitDepositPaise
                    : containerType.defaultDepositPaise,
                signedLiabilityPaise: -quote.refundPaise,
                settlementMethod:
                    Value<String>(DepositSettlementMethod.none.dbValue),
                note: Value<String?>(cleanNote),
                createdAt: nowIso,
              ),
            );

        await _eventLog.appendEvent(
          entityType: 'container_deposit',
          entityId: id,
          eventType: 'deposit.forfeited',
          payload: <String, Object?>{
            'customerId': customerId,
            'containerType': containerType.dbValue,
            'containerLabel': normalizedLabel,
            'forfeitQty': quote.returnQty,
            'forfeitedPaise': quote.refundPaise,
          },
        );

        final entry = await (db.select(db.containerDepositEntries)
              ..where(($ContainerDepositEntriesTable t) => t.id.equals(id)))
            .getSingle();
        return (entry: entry, quote: quote);
      },
    );
  }

  Future<CustomerRow> _requireCustomerInTx(int customerId) async {
    final customer = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (customer == null) {
      throw StorageFailure('Customer #$customerId was not found.');
    }
    return customer;
  }

  Future<List<ContainerDepositEntryRow>> _loadCustomerRows(int customerId) {
    return (db.select(db.containerDepositEntries)
          ..where(
            ($ContainerDepositEntriesTable t) => t.customerId.equals(customerId),
          )
          ..orderBy(<OrderingTerm Function($ContainerDepositEntriesTable)>[
            ($ContainerDepositEntriesTable t) => OrderingTerm.asc(t.createdAt),
            ($ContainerDepositEntriesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  ContainerDepositEntryInput _toDomain(ContainerDepositEntryRow row) {
    return ContainerDepositEntryInput(
      id: row.id,
      customerId: row.customerId,
      containerType: ContainerType.fromDbValue(row.containerType),
      containerLabel: row.containerLabel,
      eventType: ContainerDepositEventType.fromDbValue(row.eventType),
      signedQty: row.signedQty,
      exchangeQty: row.exchangeQty,
      unitDepositPaise: row.unitDepositPaise,
      signedLiabilityPaise: row.signedLiabilityPaise,
      settlementMethod: DepositSettlementMethod.fromDbValue(
        row.settlementMethod,
      ),
      billId: row.billId,
      note: row.note,
      createdAtIso: row.createdAt,
    );
  }

  String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
