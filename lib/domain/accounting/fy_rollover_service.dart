// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for Financial Year closing & opening balance rollover (`Phase 134`).
final fyRolloverServiceProvider = Provider<FyRolloverService>((Ref ref) {
  return FyRolloverService(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of archived closed Financial Year snapshots newest-first.
final closedFiscalYearsProvider =
    StreamProvider.autoDispose<List<FiscalYearClosingRow>>(
  (Ref ref) => ref.watch(fyRolloverServiceProvider).watchClosedFiscalYears(),
);

/// Indian April-to-March Financial Year period descriptor (`Phase 134`).
class FiscalYearPeriod {
  FiscalYearPeriod({
    required this.fyLabel,
    required this.startDate,
    required this.endDateInclusive,
  })  : nextFyLabel = _deriveNextFyLabel(fyLabel, endDateInclusive),
        nextStartDate = AppDates.formatBusinessDate(
          DateTime(
            endDateInclusive.year,
            endDateInclusive.month,
            endDateInclusive.day + 1,
          ),
        );

  /// Standard Indian FY starting `1 April <startYear>` through `31 March <startYear + 1>`.
  factory FiscalYearPeriod.indianFy(int startYear) {
    final nextSuffix = (startYear + 1) % 100;
    final label =
        'FY $startYear-${nextSuffix.toString().padLeft(2, '0')}';
    return FiscalYearPeriod(
      fyLabel: label,
      startDate: DateTime(startYear, 4, 1),
      endDateInclusive: DateTime(startYear + 1, 3, 31),
    );
  }

  /// Resolves the Indian FY containing [date].
  factory FiscalYearPeriod.forDate(DateTime date) {
    final startYear = date.month >= 4 ? date.year : date.year - 1;
    return FiscalYearPeriod.indianFy(startYear);
  }

  final String fyLabel;
  final DateTime startDate;
  final DateTime endDateInclusive;
  final String nextFyLabel;
  final String nextStartDate;

  String get startPrefix => AppDates.formatBusinessDate(startDate);
  String get endPrefix => AppDates.formatBusinessDate(endDateInclusive);
  String get endExclusivePrefix => nextStartDate;

  static String _deriveNextFyLabel(String fyLabel, DateTime end) {
    final fyMatch = RegExp(r'^FY\s+(\d{4})-(\d{2})$').firstMatch(fyLabel.trim());
    if (fyMatch != null) {
      final startYear = int.parse(fyMatch.group(1)!) + 1;
      final endSuffix = (startYear + 1) % 100;
      return 'FY $startYear-${endSuffix.toString().padLeft(2, '0')}';
    }
    return 'Post-$fyLabel (${end.year + 1})';
  }
}

/// Verified closing/opening balance row for a single customer, vendor, or cash/bank book.
class FyEntityCarryForwardItem {
  const FyEntityCarryForwardItem({
    required this.entityType,
    required this.entityId,
    required this.entityName,
    required this.balancePaise,
  });

  final FyOpeningEntityType entityType;
  final int entityId;
  final String entityName;
  final int balancePaise;
}

/// Complete live preview prior to locking and archiving a Financial Year (`Phase 134`).
class FyClosingPreview {
  const FyClosingPreview({
    required this.period,
    required this.statement,
    required this.closingCashPaise,
    required this.closingBankUpiPaise,
    required this.closingKhataPaise,
    required this.closingPayablesPaise,
    required this.customerBalances,
    required this.vendorBalances,
    required this.alreadyClosed,
  });

  final FiscalYearPeriod period;
  final PnlStatement statement;
  final int closingCashPaise;
  final int closingBankUpiPaise;
  final int closingKhataPaise;
  final int closingPayablesPaise;
  final List<FyEntityCarryForwardItem> customerBalances;
  final List<FyEntityCarryForwardItem> vendorBalances;
  final bool alreadyClosed;
}

/// Output returned after closing a Financial Year and writing carried-forward opening rows.
class FyCloseResult {
  const FyCloseResult({
    required this.closing,
    required this.openingBalances,
  });

  final FiscalYearClosingRow closing;
  final List<FiscalYearOpeningBalanceRow> openingBalances;
}

/// FY-scoped Customer or Vendor balance sheet statement combining carried-forward
/// opening due with movements strictly inside [period] (`Phase 134`).
class FyScopedStatement {
  const FyScopedStatement({
    required this.period,
    required this.entityId,
    required this.entityName,
    required this.openingBalancePaise,
    required this.periodMovementsPaise,
    required this.closingBalancePaise,
    this.hasArchivedOpening = false,
  });

  final FiscalYearPeriod period;
  final int entityId;
  final String entityName;
  final int openingBalancePaise;
  final int periodMovementsPaise;
  final int closingBalancePaise;
  final bool hasArchivedOpening;
}

/// Archives closed Financial Year snapshots and carries forward verified customer,
/// vendor, cash, and bank/UPI opening balances strictly in integer paise (`Phase 134`).
class FyRolloverService {
  FyRolloverService({
    required this.db,
    this.clock = const SystemClock(),
    Sha256? sha256,
  }) : _sha256 = sha256 ?? Sha256();

  final AppDatabase db;
  final AppClock clock;
  final Sha256 _sha256;

  /// Watches archived closed Fiscal Years newest-first.
  Stream<List<FiscalYearClosingRow>> watchClosedFiscalYears() {
    final query = db.select(db.fiscalYearClosings)
      ..orderBy(<OrderingTerm Function($FiscalYearClosingsTable)>[
        ($FiscalYearClosingsTable t) => OrderingTerm.desc(t.endDate),
        ($FiscalYearClosingsTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch();
  }

  /// Lists all archived closed Fiscal Years newest-first.
  Future<List<FiscalYearClosingRow>> listClosedFiscalYears() {
    final query = db.select(db.fiscalYearClosings)
      ..orderBy(<OrderingTerm Function($FiscalYearClosingsTable)>[
        ($FiscalYearClosingsTable t) => OrderingTerm.desc(t.endDate),
        ($FiscalYearClosingsTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.get();
  }

  /// Computes a full dry-run preview of P&L, Cash/Bank closing balances, and
  /// all non-zero Customer Khata & Vendor Payable balances to roll over.
  Future<FyClosingPreview> previewClosing(FiscalYearPeriod period) async {
    _validatePeriod(period);
    final reportsRepo = ReportsRepository(db: db, clock: clock);

    final pnl = await reportsRepo.fetchPnlSummary(
      PnlReportQuery(
        range: PnlDateRange(
          startDate: period.startDate,
          endDateInclusive: period.endDateInclusive,
        ),
        granularity: PnlPeriodGranularity.monthly,
      ),
    );

    // Compute cumulative Cash & Bank/UPI book balances from genesis up to period.endExclusivePrefix.
    final fullHistoryRange = ReportDateRange(
      startDate: DateTime(1970, 1, 1),
      endDateInclusive: period.endDateInclusive,
    );
    final book = await reportsRepo.fetchCashBankBook(fullHistoryRange);

    final endExclusive = period.endExclusivePrefix;
    final customerRows = await db
        .customSelect(
          'SELECT c.id AS id, c.name AS name, '
          'COALESCE(SUM(k.amount_paise), 0) AS due_paise '
          'FROM customers c '
          'INNER JOIN khata_entries k ON k.customer_id = c.id '
          'WHERE k.created_at < ? '
          'GROUP BY c.id, c.name '
          'HAVING due_paise != 0 '
          'ORDER BY due_paise DESC, LOWER(c.name) ASC;',
          variables: <Variable<Object>>[Variable.withString(endExclusive)],
        )
        .get();

    final customerBalances = customerRows
        .map(
          (QueryRow r) => FyEntityCarryForwardItem(
            entityType: FyOpeningEntityType.customerKhata,
            entityId: r.read<int>('id'),
            entityName: r.read<String>('name'),
            balancePaise: r.read<int>('due_paise'),
          ),
        )
        .toList(growable: false);

    final vendorRows = await db
        .customSelect(
          'SELECT s.id AS id, s.name AS name, '
          'COALESCE(SUM(v.signed_amount_paise), 0) AS due_paise '
          'FROM suppliers s '
          'INNER JOIN vendor_ledger_entries v ON v.supplier_id = s.id '
          'WHERE v.entry_date < ? '
          'GROUP BY s.id, s.name '
          'HAVING due_paise != 0 '
          'ORDER BY due_paise DESC, LOWER(s.name) ASC;',
          variables: <Variable<Object>>[Variable.withString(endExclusive)],
        )
        .get();

    final vendorBalances = vendorRows
        .map(
          (QueryRow r) => FyEntityCarryForwardItem(
            entityType: FyOpeningEntityType.vendorPayable,
            entityId: r.read<int>('id'),
            entityName: r.read<String>('name'),
            balancePaise: r.read<int>('due_paise'),
          ),
        )
        .toList(growable: false);

    final closingKhata = customerBalances.fold<int>(
      0,
      (int sum, FyEntityCarryForwardItem i) => sum + i.balancePaise,
    );
    final closingPayables = vendorBalances.fold<int>(
      0,
      (int sum, FyEntityCarryForwardItem i) => sum + i.balancePaise,
    );

    final existing = await _findOverlappingOrDuplicate(period);

    return FyClosingPreview(
      period: period,
      statement: pnl.statement,
      closingCashPaise: book.cashBalancePaise,
      closingBankUpiPaise: book.bankUpiBalancePaise,
      closingKhataPaise: closingKhata,
      closingPayablesPaise: closingPayables,
      customerBalances: List<FyEntityCarryForwardItem>.unmodifiable(
        customerBalances,
      ),
      vendorBalances: List<FyEntityCarryForwardItem>.unmodifiable(
        vendorBalances,
      ),
      alreadyClosed: existing != null,
    );
  }

  /// Atomically archives the Financial Year snapshot, stores verified customer,
  /// vendor, cash & bank opening balances for `period.nextStartDate`, computes
  /// a SHA-256 snapshot seal, and logs the closing in `security_audit_log`.
  Future<FyCloseResult> closeFiscalYear(
    FiscalYearPeriod period, {
    StaffActor? actor,
    String? notes,
  }) async {
    _validatePeriod(period);
    final preview = await previewClosing(period);
    if (preview.alreadyClosed) {
      throw ValidationFailure(
        'Fiscal period ${period.fyLabel} (${period.startPrefix}..${period.endPrefix}) '
        'overlaps or is already closed.',
      );
    }

    final snapshotHash = await _computeSnapshotHash(preview);
    final closedAt = clock.nowIsoTimestamp();
    final cleanNotes = _normalizeOptional(notes);

    return db.transaction<FyCloseResult>(() async {
      final overlap = await _findOverlappingOrDuplicate(period);
      if (overlap != null) {
        throw ValidationFailure(
          'Fiscal period ${period.fyLabel} overlaps closed period ${overlap.fyLabel}.',
        );
      }

      final actorRow = actor != null && actor.id > 0
          ? await (db.select(db.staffProfiles)
                ..where(($StaffProfilesTable t) => t.id.equals(actor.id)))
              .getSingleOrNull()
          : null;
      final persistedActor = actorRow != null ? actor : null;

      final st = preview.statement;
      final closingId = await db.into(db.fiscalYearClosings).insert(
            FiscalYearClosingsCompanion.insert(
              fyLabel: period.fyLabel,
              startDate: period.startPrefix,
              endDate: period.endPrefix,
              nextFyLabel: period.nextFyLabel,
              nextStartDate: period.nextStartDate,
              netRevenuePaise: st.netRevenuePaise,
              netCogsPaise: st.netCogsPaise,
              grossProfitPaise: st.grossProfitPaise,
              operatingExpensesPaise: st.operatingExpensesPaise,
              writeoffLossPaise: st.writeoffLossPaise,
              netProfitPaise: st.netProfitPaise,
              closingCashPaise: preview.closingCashPaise,
              closingBankUpiPaise: preview.closingBankUpiPaise,
              closingKhataPaise: preview.closingKhataPaise,
              closingPayablesPaise: preview.closingPayablesPaise,
              customerCount: preview.customerBalances.length,
              vendorCount: preview.vendorBalances.length,
              snapshotSha256: snapshotHash,
              closedAt: closedAt,
              staffId: Value<int?>(persistedActor?.id),
              staffNameSnapshot: Value<String?>(actor?.name),
              notes: Value<String?>(cleanNotes),
            ),
          );

      // Carry forward Cash in Hand & Bank / UPI control account opening balances.
      final allCarryForwards = <FyEntityCarryForwardItem>[
        FyEntityCarryForwardItem(
          entityType: FyOpeningEntityType.cashInHand,
          entityId: 0,
          entityName: 'Cash in Hand',
          balancePaise: preview.closingCashPaise,
        ),
        FyEntityCarryForwardItem(
          entityType: FyOpeningEntityType.bankUpi,
          entityId: 0,
          entityName: 'Bank / UPI',
          balancePaise: preview.closingBankUpiPaise,
        ),
        ...preview.customerBalances,
        ...preview.vendorBalances,
      ];

      for (final item in allCarryForwards) {
        await db.into(db.fiscalYearOpeningBalances).insert(
              FiscalYearOpeningBalancesCompanion.insert(
                closingId: closingId,
                entityType: item.entityType.dbValue,
                entityId: Value<int>(item.entityId),
                entityNameSnapshot: item.entityName,
                openingBalancePaise: item.balancePaise,
                carriedForwardDate: period.nextStartDate,
              ),
            );
      }

      await AuditChainService(db: db, clock: clock).recordDataExport(
        exportKind: 'fy_closing_rollover',
        actor: persistedActor,
        details: <String, Object?>{
          'fyLabel': period.fyLabel,
          'nextFyLabel': period.nextFyLabel,
          'closingKhataPaise': preview.closingKhataPaise,
          'closingPayablesPaise': preview.closingPayablesPaise,
          'netProfitPaise': st.netProfitPaise,
          'snapshotSha256': snapshotHash,
        },
      );

      final closingRow = await (db.select(db.fiscalYearClosings)
            ..where(($FiscalYearClosingsTable t) => t.id.equals(closingId)))
          .getSingle();
      final openingRows = await (db.select(db.fiscalYearOpeningBalances)
            ..where(
              ($FiscalYearOpeningBalancesTable t) =>
                  t.closingId.equals(closingId),
            )
            ..orderBy(<OrderingTerm Function($FiscalYearOpeningBalancesTable)>[
              ($FiscalYearOpeningBalancesTable t) => OrderingTerm.asc(t.id),
            ]))
          .get();

      return FyCloseResult(
        closing: closingRow,
        openingBalances: List<FiscalYearOpeningBalanceRow>.unmodifiable(
          openingRows,
        ),
      );
    });
  }

  /// Fetches all carried-forward opening balances anchored to [fyStartDate].
  Future<List<FiscalYearOpeningBalanceRow>> fetchOpeningBalancesForStartDate(
    String fyStartDate,
  ) {
    final query = db.select(db.fiscalYearOpeningBalances)
      ..where(
        ($FiscalYearOpeningBalancesTable t) =>
            t.carriedForwardDate.equals(fyStartDate),
      )
      ..orderBy(<OrderingTerm Function($FiscalYearOpeningBalancesTable)>[
        ($FiscalYearOpeningBalancesTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.get();
  }

  /// Computes a Customer's FY-scoped statement combining archived opening balance
  /// for [period.startPrefix] with movements inside `[startPrefix .. endExclusivePrefix)`.
  Future<FyScopedStatement> computeFyCustomerStatement({
    required int customerId,
    required FiscalYearPeriod period,
  }) async {
    final customer = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (customer == null) {
      throw StorageFailure('Customer #$customerId was not found.');
    }

    final openingRow = await (db.select(db.fiscalYearOpeningBalances)
          ..where(
            ($FiscalYearOpeningBalancesTable t) =>
                t.carriedForwardDate.equals(period.startPrefix) &
                t.entityType.equals(FyOpeningEntityType.customerKhata.dbValue) &
                t.entityId.equals(customerId),
          ))
        .getSingleOrNull();

    final openingPaise = openingRow?.openingBalancePaise ??
        await _sumKhataBefore(customerId, period.startPrefix);

    final periodRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS net '
          'FROM khata_entries '
          'WHERE customer_id = ? AND created_at >= ? AND created_at < ?;',
          variables: <Variable<Object>>[
            Variable.withInt(customerId),
            Variable.withString(period.startPrefix),
            Variable.withString(period.endExclusivePrefix),
          ],
        )
        .getSingle();

    final periodMovements = periodRow.read<int>('net');

    return FyScopedStatement(
      period: period,
      entityId: customerId,
      entityName: customer.name,
      openingBalancePaise: openingPaise,
      periodMovementsPaise: periodMovements,
      closingBalancePaise: openingPaise + periodMovements,
      hasArchivedOpening: openingRow != null,
    );
  }

  /// Computes a Supplier's FY-scoped payable statement combining archived opening due
  /// for [period.startPrefix] with vendor ledger movements inside `[startPrefix .. endExclusivePrefix)`.
  Future<FyScopedStatement> computeFyVendorStatement({
    required int supplierId,
    required FiscalYearPeriod period,
  }) async {
    final supplier = await (db.select(db.suppliers)
          ..where(($SuppliersTable t) => t.id.equals(supplierId)))
        .getSingleOrNull();
    if (supplier == null) {
      throw StorageFailure('Supplier #$supplierId was not found.');
    }

    final openingRow = await (db.select(db.fiscalYearOpeningBalances)
          ..where(
            ($FiscalYearOpeningBalancesTable t) =>
                t.carriedForwardDate.equals(period.startPrefix) &
                t.entityType.equals(FyOpeningEntityType.vendorPayable.dbValue) &
                t.entityId.equals(supplierId),
          ))
        .getSingleOrNull();

    final openingPaise = openingRow?.openingBalancePaise ??
        await _sumVendorBefore(supplierId, period.startPrefix);

    final periodRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(signed_amount_paise), 0) AS net '
          'FROM vendor_ledger_entries '
          'WHERE supplier_id = ? AND entry_date >= ? AND entry_date < ?;',
          variables: <Variable<Object>>[
            Variable.withInt(supplierId),
            Variable.withString(period.startPrefix),
            Variable.withString(period.endExclusivePrefix),
          ],
        )
        .getSingle();

    final periodMovements = periodRow.read<int>('net');

    return FyScopedStatement(
      period: period,
      entityId: supplierId,
      entityName: supplier.name,
      openingBalancePaise: openingPaise,
      periodMovementsPaise: periodMovements,
      closingBalancePaise: openingPaise + periodMovements,
      hasArchivedOpening: openingRow != null,
    );
  }

  /// Recomputes and verifies the SHA-256 snapshot seal of an archived FY closing.
  Future<bool> verifyArchivedSnapshotHash(int closingId) async {
    final row = await (db.select(db.fiscalYearClosings)
          ..where(($FiscalYearClosingsTable t) => t.id.equals(closingId)))
        .getSingleOrNull();
    if (row == null) return false;

    final openings = await (db.select(db.fiscalYearOpeningBalances)
          ..where(
            ($FiscalYearOpeningBalancesTable t) =>
                t.closingId.equals(closingId),
          ))
        .get();

    final customers = openings
        .where(
          (o) => o.entityType == FyOpeningEntityType.customerKhata.dbValue,
        )
        .map(
          (o) => FyEntityCarryForwardItem(
            entityType: FyOpeningEntityType.customerKhata,
            entityId: o.entityId,
            entityName: o.entityNameSnapshot,
            balancePaise: o.openingBalancePaise,
          ),
        )
        .toList(growable: false);

    final vendors = openings
        .where(
          (o) => o.entityType == FyOpeningEntityType.vendorPayable.dbValue,
        )
        .map(
          (o) => FyEntityCarryForwardItem(
            entityType: FyOpeningEntityType.vendorPayable,
            entityId: o.entityId,
            entityName: o.entityNameSnapshot,
            balancePaise: o.openingBalancePaise,
          ),
        )
        .toList(growable: false);

    final canonical = _buildCanonicalSnapshotJson(
      fyLabel: row.fyLabel,
      startDate: row.startDate,
      endDate: row.endDate,
      nextStartDate: row.nextStartDate,
      netRevenuePaise: row.netRevenuePaise,
      netCogsPaise: row.netCogsPaise,
      grossProfitPaise: row.grossProfitPaise,
      operatingExpensesPaise: row.operatingExpensesPaise,
      writeoffLossPaise: row.writeoffLossPaise,
      netProfitPaise: row.netProfitPaise,
      closingCashPaise: row.closingCashPaise,
      closingBankUpiPaise: row.closingBankUpiPaise,
      closingKhataPaise: row.closingKhataPaise,
      closingPayablesPaise: row.closingPayablesPaise,
      customers: customers,
      vendors: vendors,
    );

    final digest = await _sha256.hash(utf8.encode(canonical));
    final computed = _bytesToHex(digest.bytes);
    return computed == row.snapshotSha256;
  }

  Future<int> _sumKhataBefore(int customerId, String beforeDate) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS due '
          'FROM khata_entries '
          'WHERE customer_id = ? AND created_at < ?;',
          variables: <Variable<Object>>[
            Variable.withInt(customerId),
            Variable.withString(beforeDate),
          ],
        )
        .getSingle();
    return row.read<int>('due');
  }

  Future<int> _sumVendorBefore(int supplierId, String beforeDate) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(signed_amount_paise), 0) AS due '
          'FROM vendor_ledger_entries '
          'WHERE supplier_id = ? AND entry_date < ?;',
          variables: <Variable<Object>>[
            Variable.withInt(supplierId),
            Variable.withString(beforeDate),
          ],
        )
        .getSingle();
    return row.read<int>('due');
  }

  Future<FiscalYearClosingRow?> _findOverlappingOrDuplicate(
    FiscalYearPeriod period,
  ) async {
    final rows = await db
        .select(db.fiscalYearClosings)
        .get();
    for (final row in rows) {
      if (row.fyLabel.toLowerCase() == period.fyLabel.toLowerCase()) {
        return row;
      }
      final overlaps = !(period.endPrefix.compareTo(row.startDate) < 0 ||
          period.startPrefix.compareTo(row.endDate) > 0);
      if (overlaps) return row;
    }
    return null;
  }

  Future<String> _computeSnapshotHash(FyClosingPreview preview) async {
    final st = preview.statement;
    final canonical = _buildCanonicalSnapshotJson(
      fyLabel: preview.period.fyLabel,
      startDate: preview.period.startPrefix,
      endDate: preview.period.endPrefix,
      nextStartDate: preview.period.nextStartDate,
      netRevenuePaise: st.netRevenuePaise,
      netCogsPaise: st.netCogsPaise,
      grossProfitPaise: st.grossProfitPaise,
      operatingExpensesPaise: st.operatingExpensesPaise,
      writeoffLossPaise: st.writeoffLossPaise,
      netProfitPaise: st.netProfitPaise,
      closingCashPaise: preview.closingCashPaise,
      closingBankUpiPaise: preview.closingBankUpiPaise,
      closingKhataPaise: preview.closingKhataPaise,
      closingPayablesPaise: preview.closingPayablesPaise,
      customers: preview.customerBalances,
      vendors: preview.vendorBalances,
    );
    final digest = await _sha256.hash(utf8.encode(canonical));
    return _bytesToHex(digest.bytes);
  }

  static String _buildCanonicalSnapshotJson({
    required String fyLabel,
    required String startDate,
    required String endDate,
    required String nextStartDate,
    required int netRevenuePaise,
    required int netCogsPaise,
    required int grossProfitPaise,
    required int operatingExpensesPaise,
    required int writeoffLossPaise,
    required int netProfitPaise,
    required int closingCashPaise,
    required int closingBankUpiPaise,
    required int closingKhataPaise,
    required int closingPayablesPaise,
    required List<FyEntityCarryForwardItem> customers,
    required List<FyEntityCarryForwardItem> vendors,
  }) {
    final sortedCust = List<FyEntityCarryForwardItem>.of(customers)
      ..sort((a, b) => a.entityId.compareTo(b.entityId));
    final sortedVend = List<FyEntityCarryForwardItem>.of(vendors)
      ..sort((a, b) => a.entityId.compareTo(b.entityId));

    return jsonEncode(<String, Object?>{
      'fyLabel': fyLabel,
      'startDate': startDate,
      'endDate': endDate,
      'nextStartDate': nextStartDate,
      'netRevenuePaise': netRevenuePaise,
      'netCogsPaise': netCogsPaise,
      'grossProfitPaise': grossProfitPaise,
      'operatingExpensesPaise': operatingExpensesPaise,
      'writeoffLossPaise': writeoffLossPaise,
      'netProfitPaise': netProfitPaise,
      'closingCashPaise': closingCashPaise,
      'closingBankUpiPaise': closingBankUpiPaise,
      'closingKhataPaise': closingKhataPaise,
      'closingPayablesPaise': closingPayablesPaise,
      'customers': sortedCust
          .map((c) => <Object?>[c.entityId, c.balancePaise])
          .toList(growable: false),
      'vendors': sortedVend
          .map((v) => <Object?>[v.entityId, v.balancePaise])
          .toList(growable: false),
    });
  }

  static void _validatePeriod(FiscalYearPeriod period) {
    if (period.fyLabel.trim().isEmpty) {
      throw const ValidationFailure('Fiscal year label is required.');
    }
    if (period.endDateInclusive.isBefore(period.startDate)) {
      throw const ValidationFailure(
        'Fiscal year end date cannot be before start date.',
      );
    }
  }

  static String? _normalizeOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static String _bytesToHex(List<int> bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
