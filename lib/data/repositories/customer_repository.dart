// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/khata/credit_limit_checker.dart';
import 'package:billbench/domain/loyalty/loyalty_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for customer accounts and integer-paise Khata dues.
final customerRepositoryProvider = Provider<CustomerRepository>((Ref ref) {
  return CustomerRepository(db: ref.watch(appDatabaseProvider));
});

/// Reactive list of customers paired with their derived Khata balance.
final customersWithBalanceProvider = StreamProvider<List<CustomerSummary>>(
  (Ref ref) => ref.watch(customerRepositoryProvider).watchCustomersWithBalance(),
);

/// Top-10 pinned & regular customers surfaced on Checkout for one-tap selection.
final topRegularCustomersProvider = StreamProvider<List<CustomerSummary>>(
  (Ref ref) =>
      ref.watch(customerRepositoryProvider).watchTopRegularCustomers(),
);

/// Customer record paired with derived Khata balance (`SUM(khata_entries.amount_paise)`).
class CustomerSummary {
  const CustomerSummary({
    required this.customer,
    required this.balancePaise,
    this.lastActivityAt,
  });

  final CustomerRow customer;
  final int balancePaise;
  final String? lastActivityAt;

  int get id => customer.id;
  String get name => customer.name;
  String? get phone => customer.phone;
  int? get creditLimitPaise => customer.creditLimitPaise;
  bool get isPinned => customer.isPinned;
  bool get isSettled => balancePaise == 0;

  String get displaySubtitle {
    final p = phone?.trim();
    if (p == null || p.isEmpty) return 'No phone saved';
    if (p.length <= 4) return p;
    return '${p.substring(0, 2)}${'X' * (p.length - 4)}${p.substring(p.length - 2)}';
  }

  /// Returns whether adding [additionalCreditPaise] would push balance over limit.
  bool wouldExceedCreditLimit(int additionalCreditPaise) {
    return CreditLimitChecker.evaluate(
      currentBalancePaise: balancePaise,
      additionalKhataPaise: additionalCreditPaise,
      creditLimitPaise: creditLimitPaise,
    ).isExceeded;
  }
}

/// Manages Khata customer records and integer-paise balance derivations (`F12`).
class CustomerRepository {
  CustomerRepository({required this.db});

  final AppDatabase db;

  /// Watches all customers with `balancePaise` derived strictly from `khata_entries`.
  Stream<List<CustomerSummary>> watchCustomersWithBalance({
    String searchQuery = '',
    bool sortByHighestDue = true,
  }) {
    final statement = _buildSummaryStatement(
      searchQuery: searchQuery,
      sortByHighestDue: sortByHighestDue,
    );
    return statement.watch().map((List<QueryRow> rows) => rows.map(_mapRow).toList());
  }

  /// Loads all customers once with derived `balancePaise`.
  Future<List<CustomerSummary>> listCustomersWithBalance({
    String searchQuery = '',
    bool sortByHighestDue = true,
  }) async {
    final statement = _buildSummaryStatement(
      searchQuery: searchQuery,
      sortByHighestDue: sortByHighestDue,
    );
    final rows = await statement.get();
    return rows.map(_mapRow).toList(growable: false);
  }

  /// Fetches a single [CustomerRow] by [customerId], or `null` if absent.
  Future<CustomerRow?> getById(int customerId) {
    final query = db.select(db.customers)
      ..where(($CustomersTable t) => t.id.equals(customerId));
    return query.getSingleOrNull();
  }

  /// Creates a new Khata customer with validated non-empty [name] and non-negative limit.
  Future<CustomerRow> createCustomer({
    required String name,
    String? phone,
    int? creditLimitPaise,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Customer name is required.');
    }
    if (creditLimitPaise != null && creditLimitPaise < 0) {
      throw const ValidationFailure('Credit limit cannot be negative.');
    }
    final cleanPhone = phone?.trim();

    return db.transaction<CustomerRow>(() async {
      final insertedId = await db.into(db.customers).insert(
            CustomersCompanion.insert(
              name: cleanName,
              phone: Value<String?>(
                cleanPhone == null || cleanPhone.isEmpty ? null : cleanPhone,
              ),
              creditLimitPaise: Value<int?>(creditLimitPaise),
            ),
          );
      return (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(insertedId)))
          .getSingle();
    });
  }

  /// Updates an existing customer's name, phone, and optional credit limit.
  Future<CustomerRow> updateCustomer({
    required int customerId,
    required String name,
    String? phone,
    int? creditLimitPaise,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Customer name is required.');
    }
    if (creditLimitPaise != null && creditLimitPaise < 0) {
      throw const ValidationFailure('Credit limit cannot be negative.');
    }
    final cleanPhone = phone?.trim();

    return db.transaction<CustomerRow>(() async {
      final existing = await getById(customerId);
      if (existing == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      await (db.update(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .write(
        CustomersCompanion(
          name: Value<String>(cleanName),
          phone: Value<String?>(
            cleanPhone == null || cleanPhone.isEmpty ? null : cleanPhone,
          ),
          creditLimitPaise: Value<int?>(creditLimitPaise),
        ),
      );
      return (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingle();
    });
  }

  /// Removes personal identifying fields once balance is strictly ₹0.00 (`F12`),
  /// preserving historical ledger & accounting rows cleanly.
  Future<CustomerRow> eraseSettledCustomerDetails(int customerId) async {
    return db.transaction<CustomerRow>(() async {
      final existing = await getById(customerId);
      if (existing == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      final row = await db.customSelect(
        'SELECT CAST(COALESCE(SUM(amount_paise), 0) AS INTEGER) AS net_balance '
        'FROM khata_entries WHERE customer_id = ?',
        variables: <Variable<Object>>[Variable.withInt(customerId)],
      ).getSingle();
      final balance = row.read<int>('net_balance');
      if (balance != 0) {
        throw const ValidationFailure(
          'Customer balance must be ₹0.00 before erasing personal details.',
        );
      }

      await (db.update(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .write(
        CustomersCompanion(
          name: Value<String>('Settled Customer #$customerId'),
          phone: const Value<String?>(null),
          creditLimitPaise: const Value<int?>(null),
          isPinned: const Value<bool>(false),
        ),
      );

      // Erase any personal context notes from ledger rows while keeping every
      // financial amount, bill/payment foreign key, and timestamp intact (DPDP).
      await (db.update(db.khataEntries)
            ..where(($KhataEntriesTable t) => t.customerId.equals(customerId)))
          .write(
        const KhataEntriesCompanion(
          note: Value<String?>(null),
        ),
      );

      return (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingle();
    });
  }

  /// Looks up mobile-number loyalty points earned from finalized bills (`Phase 81`).
  Future<LoyaltyBalanceSummary> getLoyaltySummaryByPhone(
    String phone, {
    LoyaltyConfig config = const LoyaltyConfig(),
  }) async {
    final normalized = LoyaltyCalculator.normalizeMobile(phone);
    if (normalized == null) {
      throw const ValidationFailure('Enter a valid 10-digit mobile number.');
    }

    final customers = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.phone.isNotNull()))
        .get();
    final matchingIds = <int>[
      for (final c in customers)
        if (LoyaltyCalculator.normalizeMobile(c.phone) == normalized) c.id,
    ];

    if (matchingIds.isEmpty) {
      return LoyaltyBalanceSummary(
        normalizedPhone: normalized,
        finalizedBillCount: 0,
        finalizedSpendPaise: 0,
        earnedPoints: 0,
        redeemedPoints: 0,
        pointValuePaise: config.pointValuePaise,
      );
    }

    final finalizedBills = await (db.select(db.bills)
          ..where(
            ($BillsTable t) =>
                t.customerId.isIn(matchingIds) & t.status.equals('final'),
          ))
        .get();

    final spendPaise = finalizedBills.fold<int>(
      0,
      (int sum, BillRow bill) => sum + bill.totalPaise,
    );
    final earnedPoints = LoyaltyCalculator.earnPointsFromBillTotals(
      finalizedBills.map((BillRow b) => b.totalPaise),
      config: config,
    );

    return LoyaltyBalanceSummary(
      normalizedPhone: normalized,
      finalizedBillCount: finalizedBills.length,
      finalizedSpendPaise: spendPaise,
      earnedPoints: earnedPoints,
      redeemedPoints: 0,
      pointValuePaise: config.pointValuePaise,
    );
  }

  /// Computes mobile-linked loyalty points for [customerId], returning zero
  /// points if no mobile number is stored (including after DPDP erasure).
  Future<LoyaltyBalanceSummary?> getLoyaltySummaryForCustomer(
    int customerId, {
    LoyaltyConfig config = const LoyaltyConfig(),
  }) async {
    final customer = await getById(customerId);
    if (customer == null) return null;

    final normalized = LoyaltyCalculator.normalizeMobile(customer.phone);
    if (normalized == null) {
      return LoyaltyBalanceSummary(
        normalizedPhone: null,
        finalizedBillCount: 0,
        finalizedSpendPaise: 0,
        earnedPoints: 0,
        redeemedPoints: 0,
        pointValuePaise: config.pointValuePaise,
      );
    }

    return getLoyaltySummaryByPhone(normalized, config: config);
  }

  /// Pins or unpins [customerId] so regular buyers appear first on Checkout (`Phase 77`).
  Future<CustomerRow> setPinned(
    int customerId, {
    required bool isPinned,
  }) async {
    return db.transaction<CustomerRow>(() async {
      final existing = await getById(customerId);
      if (existing == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }
      await (db.update(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .write(CustomersCompanion(isPinned: Value<bool>(isPinned)));
      return (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingle();
    });
  }

  /// Watches top [limit] regular customers ordered by `is_pinned` first,
  /// then recent activity frequency (`Phase 77`).
  Stream<List<CustomerSummary>> watchTopRegularCustomers({int limit = 10}) {
    final statement = db.customSelect(
      '''
      SELECT
        c.id,
        c.name,
        c.phone,
        c.credit_limit_paise,
        c.is_pinned,
        CAST(COALESCE(SUM(ke.amount_paise), 0) AS INTEGER) AS balance_paise,
        MAX(ke.created_at) AS last_activity_at
      FROM customers c
      LEFT JOIN khata_entries ke ON ke.customer_id = c.id
      GROUP BY c.id
      ORDER BY c.is_pinned DESC, COUNT(ke.id) DESC, COALESCE(MAX(ke.created_at), '') DESC, LOWER(c.name) ASC
      LIMIT ?
      ''',
      variables: <Variable<Object>>[Variable.withInt(limit)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.khataEntries,
      },
    );
    return statement.watch().map((List<QueryRow> rows) => rows.map(_mapRow).toList());
  }

  Selectable<QueryRow> _buildSummaryStatement({
    required String searchQuery,
    required bool sortByHighestDue,
  }) {
    final trimmed = searchQuery.trim().toLowerCase();
    final hasFilter = trimmed.isNotEmpty;
    final pattern = '%$trimmed%';
    final orderClause = sortByHighestDue
        ? 'ORDER BY c.is_pinned DESC, balance_paise DESC, LOWER(c.name) ASC'
        : 'ORDER BY c.is_pinned DESC, COALESCE(last_activity_at, \'\') DESC, LOWER(c.name) ASC';

    return db.customSelect(
      '''
      SELECT
        c.id,
        c.name,
        c.phone,
        c.credit_limit_paise,
        c.is_pinned,
        CAST(COALESCE(SUM(ke.amount_paise), 0) AS INTEGER) AS balance_paise,
        MAX(ke.created_at) AS last_activity_at
      FROM customers c
      LEFT JOIN khata_entries ke ON ke.customer_id = c.id
      ${hasFilter ? 'WHERE LOWER(c.name) LIKE ? OR LOWER(COALESCE(c.phone, \'\')) LIKE ?' : ''}
      GROUP BY c.id
      $orderClause
      ''',
      variables: hasFilter
          ? <Variable<Object>>[
              Variable.withString(pattern),
              Variable.withString(pattern),
            ]
          : const <Variable<Object>>[],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.khataEntries,
      },
    );
  }

  CustomerSummary _mapRow(QueryRow row) {
    final customer = CustomerRow(
      id: row.read<int>('id'),
      name: row.read<String>('name'),
      phone: row.readNullable<String>('phone'),
      creditLimitPaise: row.readNullable<int>('credit_limit_paise'),
      isPinned: row.read<bool>('is_pinned'),
    );
    return CustomerSummary(
      customer: customer,
      balancePaise: row.read<int>('balance_paise'),
      lastActivityAt: row.readNullable<String>('last_activity_at'),
    );
  }
}
