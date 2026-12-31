// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Filter options for keyset-paginated bill history queries (`Phase 143`).
enum BillArchiveStatusFilter {
  all(null, 'All'),
  finalized('final', 'Finalized'),
  cancelled('cancelled', 'Cancelled');

  const BillArchiveStatusFilter(this.dbValue, this.label);

  final String? dbValue;
  final String label;
}

/// Filter parameters for [PaginatedBillsRepository.fetchBillsPage].
class BillArchiveQuery {
  const BillArchiveQuery({
    this.statusFilter = BillArchiveStatusFilter.all,
    this.customerId,
    this.staffId,
    this.billNoPrefix,
    this.fromCreatedAtIso,
    this.toCreatedAtIso,
    this.pageSize = 40,
  });

  final BillArchiveStatusFilter statusFilter;
  final int? customerId;
  final int? staffId;
  final String? billNoPrefix;
  final String? fromCreatedAtIso;
  final String? toCreatedAtIso;
  final int pageSize;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BillArchiveQuery &&
        other.statusFilter == statusFilter &&
        other.customerId == customerId &&
        other.staffId == staffId &&
        other.billNoPrefix == billNoPrefix &&
        other.fromCreatedAtIso == fromCreatedAtIso &&
        other.toCreatedAtIso == toCreatedAtIso &&
        other.pageSize == pageSize;
  }

  @override
  int get hashCode => Object.hash(
        statusFilter,
        customerId,
        staffId,
        billNoPrefix,
        fromCreatedAtIso,
        toCreatedAtIso,
        pageSize,
      );
}

/// Lightweight summary row rendered inside virtualized 100k-bill lists (`Phase 143`).
class BillArchiveItem {
  const BillArchiveItem({
    required this.billId,
    required this.billNo,
    required this.createdAt,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    required this.status,
    this.customerId,
    this.customerName,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
  });

  final int billId;
  final String billNo;
  final String createdAt;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final String status;
  final int? customerId;
  final String? customerName;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  bool get isCancelled => status == 'cancelled';
}

/// Lightweight keyset-paginated Khata ledger entry for deep customer histories (`Phase 143`).
class KhataArchiveItem {
  const KhataArchiveItem({
    required this.entryId,
    required this.customerId,
    required this.amountPaise,
    required this.createdAt,
    this.billId,
    this.billNo,
    this.paymentId,
    this.paymentMethod,
    this.note,
  });

  final int entryId;
  final int customerId;
  final int amountPaise;
  final String createdAt;
  final int? billId;
  final String? billNo;
  final int? paymentId;
  final String? paymentMethod;
  final String? note;

  bool get isCredit => amountPaise > 0;
  bool get isRepayment => paymentId != null && amountPaise < 0;
}

/// Zero-OFFSET cursor page result carrying query execution microseconds (`Phase 143`).
class KeysetPage<T> {
  const KeysetPage({
    required this.items,
    required this.hasMore,
    required this.queryDurationMicros,
    this.nextCursorId,
  });

  final List<T> items;
  final bool hasMore;
  final int? nextCursorId;
  final int queryDurationMicros;

  double get queryDurationMs => queryDurationMicros / 1000.0;
}

/// High-scale $O(\log N)$ keyset pagination repository for 100,000+ bill history
/// and deep Khata customer ledgers (`Phase 143`).
///
/// Strictly avoids SQL `OFFSET` scans by seeking on primary key (`WHERE id < ?
/// ORDER BY id DESC LIMIT ?`), fetching payment and customer badges only for the
/// current visible window.
class PaginatedBillsRepository {
  PaginatedBillsRepository({required this.db});

  static const int maxPageSize = 200;

  final AppDatabase db;
  bool _indexesInitialized = false;

  /// Creates non-breaking $O(\log N)$ covering indexes for 100k+ keyset
  /// pagination if not yet present. Idempotent on existing V2/V3 databases.
  Future<void> ensureScaleIndexes() async {
    if (_indexesInitialized) return;
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_bills_status_id '
      'ON bills (status, id DESC);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_payments_bill_id '
      'ON payments (bill_id);',
    );
    // Covering indexes let the per-page cash/UPI/khata totals stay index-only
    // instead of visiting the table for each of the visible bills.
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_payments_bill_method_amount '
      'ON payments (bill_id, method, amount_paise);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_khata_entries_bill_id '
      'ON khata_entries (bill_id);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_khata_bill_amount '
      'ON khata_entries (bill_id, amount_paise);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_khata_customer_entry_id '
      'ON khata_entries (customer_id, id DESC);',
    );
    _indexesInitialized = true;
  }

  /// Fetches one keyset-paginated page of bills strictly below [beforeId]
  /// (`ORDER BY id DESC`). Passing `beforeId == null` returns the newest page.
  Future<KeysetPage<BillArchiveItem>> fetchBillsPage({
    int? beforeId,
    BillArchiveQuery query = const BillArchiveQuery(),
  }) async {
    final limit = query.pageSize;
    if (limit <= 0 || limit > maxPageSize) {
      throw ValidationFailure(
        'pageSize must be between 1 and $maxPageSize, got $limit.',
      );
    }

    await ensureScaleIndexes();
    final sw = Stopwatch()..start();

    final whereClauses = <String>[];
    final variables = <Variable<Object>>[];

    if (beforeId != null) {
      whereClauses.add('b.id < ?');
      variables.add(Variable<int>(beforeId));
    }
    if (query.statusFilter.dbValue != null) {
      whereClauses.add('b.status = ?');
      variables.add(Variable<String>(query.statusFilter.dbValue!));
    }
    if (query.customerId != null) {
      whereClauses.add('b.customer_id = ?');
      variables.add(Variable<int>(query.customerId!));
    }
    if (query.staffId != null) {
      whereClauses.add('b.staff_id = ?');
      variables.add(Variable<int>(query.staffId!));
    }
    final cleanPrefix = query.billNoPrefix?.trim() ?? '';
    if (cleanPrefix.isNotEmpty) {
      final escaped = cleanPrefix
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      whereClauses.add("b.bill_no LIKE ? ESCAPE '\\'");
      variables.add(Variable<String>('$escaped%'));
    }
    if (query.fromCreatedAtIso != null && query.fromCreatedAtIso!.isNotEmpty) {
      whereClauses.add('b.created_at >= ?');
      variables.add(Variable<String>(query.fromCreatedAtIso!));
    }
    if (query.toCreatedAtIso != null && query.toCreatedAtIso!.isNotEmpty) {
      whereClauses.add('b.created_at <= ?');
      variables.add(Variable<String>(query.toCreatedAtIso!));
    }

    final whereSql =
        whereClauses.isEmpty ? '' : 'WHERE ${whereClauses.join(' AND ')}';

    variables.add(Variable<int>(limit + 1));

    final rows = await db
        .customSelect(
          'WITH page AS ('
          '  SELECT b.id, b.bill_no, b.created_at, b.customer_id, '
          '         b.subtotal_paise, b.discount_paise, b.total_paise, b.status '
          '  FROM bills b '
          '  $whereSql '
          '  ORDER BY b.id DESC '
          '  LIMIT ?'
          '), '
          'pay AS ('
          '  SELECT bill_id, '
          "    SUM(CASE WHEN method = 'cash' THEN amount_paise ELSE 0 END) AS cash_paise, "
          "    SUM(CASE WHEN method = 'upi' THEN amount_paise ELSE 0 END) AS upi_paise "
          '  FROM payments '
          '  WHERE bill_id IN (SELECT id FROM page) '
          '  GROUP BY bill_id'
          '), '
          'kh AS ('
          '  SELECT bill_id, SUM(amount_paise) AS khata_paise '
          '  FROM khata_entries '
          '  WHERE bill_id IN (SELECT id FROM page) AND amount_paise > 0 '
          '  GROUP BY bill_id'
          ') '
          'SELECT p.*, c.name AS customer_name, '
          '  COALESCE(pay.cash_paise, 0) AS cash_paise, '
          '  COALESCE(pay.upi_paise, 0) AS upi_paise, '
          '  COALESCE(kh.khata_paise, 0) AS khata_paise '
          'FROM page p '
          'LEFT JOIN customers c ON c.id = p.customer_id '
          'LEFT JOIN pay ON pay.bill_id = p.id '
          'LEFT JOIN kh ON kh.bill_id = p.id '
          'ORDER BY p.id DESC;',
          variables: variables,
          readsFrom: <TableInfo<Table, Object?>>{
            db.bills,
            db.payments,
            db.khataEntries,
            db.customers,
          },
        )
        .get();

    final hasMore = rows.length > limit;
    final pageRows = hasMore ? rows.sublist(0, limit) : rows;
    final items = <BillArchiveItem>[
      for (final r in pageRows)
        BillArchiveItem(
          billId: r.read<int>('id'),
          billNo: r.read<String>('bill_no'),
          createdAt: r.read<String>('created_at'),
          subtotalPaise: r.read<int>('subtotal_paise'),
          discountPaise: r.read<int>('discount_paise'),
          totalPaise: r.read<int>('total_paise'),
          status: r.read<String>('status'),
          customerId: r.readNullable<int>('customer_id'),
          customerName: r.readNullable<String>('customer_name'),
          cashPaise: r.read<int>('cash_paise'),
          upiPaise: r.read<int>('upi_paise'),
          khataPaise: r.read<int>('khata_paise'),
        ),
    ];

    sw.stop();

    return KeysetPage<BillArchiveItem>(
      items: List<BillArchiveItem>.unmodifiable(items),
      hasMore: hasMore,
      nextCursorId: hasMore && items.isNotEmpty ? items.last.billId : null,
      queryDurationMicros: sw.elapsedMicroseconds,
    );
  }

  /// Fetches one keyset-paginated page of Khata ledger entries for [customerId]
  /// strictly below [beforeEntryId] (`WHERE customer_id = ? AND id < ?`).
  Future<KeysetPage<KhataArchiveItem>> fetchCustomerKhataPage({
    required int customerId,
    int? beforeEntryId,
    int pageSize = 40,
  }) async {
    if (customerId <= 0) {
      throw ValidationFailure('customerId must be > 0, got $customerId.');
    }
    if (pageSize <= 0 || pageSize > maxPageSize) {
      throw ValidationFailure(
        'pageSize must be between 1 and $maxPageSize, got $pageSize.',
      );
    }

    await ensureScaleIndexes();
    final sw = Stopwatch()..start();
    final whereClauses = <String>['k.customer_id = ?'];
    final variables = <Variable<Object>>[Variable<int>(customerId)];

    if (beforeEntryId != null) {
      whereClauses.add('k.id < ?');
      variables.add(Variable<int>(beforeEntryId));
    }
    variables.add(Variable<int>(pageSize + 1));

    final rows = await db
        .customSelect(
          'WITH page AS ('
          '  SELECT k.id, k.customer_id, k.bill_id, k.payment_id, '
          '         k.amount_paise, k.created_at, k.note '
          '  FROM khata_entries k '
          '  WHERE ${whereClauses.join(' AND ')} '
          '  ORDER BY k.id DESC '
          '  LIMIT ?'
          ') '
          'SELECT p.*, b.bill_no, pay.method AS payment_method '
          'FROM page p '
          'LEFT JOIN bills b ON b.id = p.bill_id '
          'LEFT JOIN payments pay ON pay.id = p.payment_id '
          'ORDER BY p.id DESC;',
          variables: variables,
          readsFrom: <TableInfo<Table, Object?>>{
            db.khataEntries,
            db.bills,
            db.payments,
          },
        )
        .get();

    final hasMore = rows.length > pageSize;
    final pageRows = hasMore ? rows.sublist(0, pageSize) : rows;
    final items = <KhataArchiveItem>[
      for (final r in pageRows)
        KhataArchiveItem(
          entryId: r.read<int>('id'),
          customerId: r.read<int>('customer_id'),
          amountPaise: r.read<int>('amount_paise'),
          createdAt: r.read<String>('created_at'),
          billId: r.readNullable<int>('bill_id'),
          billNo: r.readNullable<String>('bill_no'),
          paymentId: r.readNullable<int>('payment_id'),
          paymentMethod: r.readNullable<String>('payment_method'),
          note: r.readNullable<String>('note'),
        ),
    ];

    sw.stop();

    return KeysetPage<KhataArchiveItem>(
      items: List<KhataArchiveItem>.unmodifiable(items),
      hasMore: hasMore,
      nextCursorId: hasMore && items.isNotEmpty ? items.last.entryId : null,
      queryDurationMicros: sw.elapsedMicroseconds,
    );
  }
}

/// Shared Riverpod provider for keyset-paginated 100k-row bill & khata history (`Phase 143`).
final paginatedBillsRepositoryProvider =
    Provider<PaginatedBillsRepository>((Ref ref) {
  return PaginatedBillsRepository(db: ref.watch(appDatabaseProvider));
});
