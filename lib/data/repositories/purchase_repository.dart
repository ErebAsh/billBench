// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic stock-in purchases and supplier records.
final purchaseRepositoryProvider = Provider<PurchaseRepository>((Ref ref) {
  return PurchaseRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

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
    this.updateProductCost = true,
  });

  final int productId;
  final int? supplierId;
  final int qty;
  final int costPaise;

  /// Optional ISO-8601 calendar date (`YYYY-MM-DD`).
  final String? expiryDate;

  /// When `true`, also updates `products.cost_paise` to [costPaise].
  final bool updateProductCost;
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
    // normalizedExpiry already validated if non-null.
    if (normalizedExpiry != null && normalizedExpiry.length != 10) {
      throw const ValidationFailure(
        'Expiry date must follow YYYY-MM-DD format.',
      );
    }
  }
}
