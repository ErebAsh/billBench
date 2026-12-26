// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for singleton shop configuration & PIN management.
final shopRepositoryProvider = Provider<ShopRepository>((Ref ref) {
  return ShopRepository(
    db: ref.watch(appDatabaseProvider),
    pinHasher: ref.watch(pinHasherProvider),
  );
});

/// Reactive stream of the singleton shop profile (`null` before first setup).
final shopProfileProvider = StreamProvider<ShopProfile?>(
  (Ref ref) => ref.watch(shopRepositoryProvider).watchShop(),
);

/// Public shop configuration view omitting [ShopRow.pinHash] from UI layers.
class ShopProfile {
  const ShopProfile({
    required this.id,
    required this.name,
    required this.language,
    required this.hasPin,
    this.phone,
    this.address,
    this.upiId,
  });

  factory ShopProfile.fromRow(ShopRow row) => ShopProfile(
        id: row.id,
        name: row.name,
        phone: row.phone,
        address: row.address,
        upiId: row.upiId,
        language: row.language,
        hasPin: row.pinHash != null && row.pinHash!.isNotEmpty,
      );

  final int id;
  final String name;
  final String? phone;
  final String? address;
  final String? upiId;
  final String language;
  final bool hasPin;
}

/// Repository managing singleton `shop` (`id = 1`) setup, updates, and PIN checks.
class ShopRepository {
  ShopRepository({
    required this.db,
    PinHasher? pinHasher,
  }) : _pinHasher = pinHasher ?? PinHasher();

  static const int singletonShopId = 1;
  static const Set<String> supportedLanguages = <String>{'en', 'hi'};
  static final RegExp _upiRegex = RegExp(
    r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9.-]{2,}$',
  );

  final AppDatabase db;
  final PinHasher _pinHasher;

  /// Validates and trims [raw] shop name, throwing [ValidationFailure] if empty.
  static String validateShopName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Shop name is required.');
    }
    return trimmed;
  }

  /// Validates [raw] shop language (`en` or `hi`).
  static String validateLanguage(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (!supportedLanguages.contains(normalized)) {
      throw ValidationFailure('Unsupported language code "$raw".');
    }
    return normalized;
  }

  /// Normalizes optional text inputs, converting blank strings to `null`.
  static String? normalizeOptionalText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Validates optional NPCI UPI ID (`handle@provider`), allowing `null`/empty.
  static String? validateOptionalUpiId(String? raw) {
    final normalized = normalizeOptionalText(raw);
    if (normalized == null) return null;
    if (!_upiRegex.hasMatch(normalized)) {
      throw const ValidationFailure(
        'Enter a valid UPI ID (example: shopname@upi).',
      );
    }
    return normalized;
  }

  /// Watches the singleton `shop` row (`id = 1`).
  Stream<ShopProfile?> watchShop() {
    final query = db.select(db.shops)
      ..where(($ShopsTable t) => t.id.equals(singletonShopId));
    return query.watchSingleOrNull().map(
          (ShopRow? row) => row == null ? null : ShopProfile.fromRow(row),
        );
  }

  /// Fetches the current singleton `shop` profile, or `null` before Setup.
  Future<ShopProfile?> getShop() async {
    final row = await _getShopRow();
    return row == null ? null : ShopProfile.fromRow(row);
  }

  /// Returns `true` once first-run Setup has persisted `shop` (`id = 1`).
  Future<bool> isConfigured() async => (await _getShopRow()) != null;

  /// Validates profile inputs, hashes [pin], and persists initial `shop` (`id = 1`).
  Future<ShopProfile> saveInitialSetup({
    required String name,
    required String language,
    String? phone,
    String? address,
    String? upiId,
    required String pin,
  }) async {
    final cleanName = validateShopName(name);
    final cleanLanguage = validateLanguage(language);
    final cleanPhone = normalizeOptionalText(phone);
    final cleanAddress = normalizeOptionalText(address);
    final cleanUpiId = validateOptionalUpiId(upiId);
    final digest = await _pinHasher.hash(pin);

    return db.transaction<ShopProfile>(() async {
      final existing = await _getShopRow();
      if (existing != null) {
        throw const ValidationFailure('Shop profile has already been configured.');
      }

      await db.into(db.shops).insert(
            ShopsCompanion.insert(
              id: const Value<int>(singletonShopId),
              name: cleanName,
              phone: Value<String?>(cleanPhone),
              address: Value<String?>(cleanAddress),
              upiId: Value<String?>(cleanUpiId),
              language: Value<String>(cleanLanguage),
              pinHash: Value<String?>(digest),
            ),
          );

      return ShopProfile(
        id: singletonShopId,
        name: cleanName,
        phone: cleanPhone,
        address: cleanAddress,
        upiId: cleanUpiId,
        language: cleanLanguage,
        hasPin: true,
      );
    });
  }

  /// Updates shop metadata while preserving the existing salted PIN digest.
  Future<ShopProfile> updateShop({
    required String name,
    required String language,
    String? phone,
    String? address,
    String? upiId,
  }) async {
    final cleanName = validateShopName(name);
    final cleanLanguage = validateLanguage(language);
    final cleanPhone = normalizeOptionalText(phone);
    final cleanAddress = normalizeOptionalText(address);
    final cleanUpiId = validateOptionalUpiId(upiId);

    return db.transaction<ShopProfile>(() async {
      final existing = await _getShopRow();
      if (existing == null) {
        throw const StorageFailure('Shop profile has not been initialized.');
      }

      final update = db.update(db.shops)
        ..where(($ShopsTable t) => t.id.equals(singletonShopId));
      await update.write(
        ShopsCompanion(
          name: Value<String>(cleanName),
          phone: Value<String?>(cleanPhone),
          address: Value<String?>(cleanAddress),
          upiId: Value<String?>(cleanUpiId),
          language: Value<String>(cleanLanguage),
        ),
      );

      return ShopProfile(
        id: singletonShopId,
        name: cleanName,
        phone: cleanPhone,
        address: cleanAddress,
        upiId: cleanUpiId,
        language: cleanLanguage,
        hasPin: existing.pinHash != null && existing.pinHash!.isNotEmpty,
      );
    });
  }

  /// Verifies [pin] against the persisted salted PBKDF2 digest for `id = 1`.
  Future<bool> verifyPin(String pin) async {
    final row = await _getShopRow();
    final hash = row?.pinHash;
    if (hash == null || hash.isEmpty) return false;
    return _pinHasher.verify(pin, hash);
  }

  /// Verifies [currentPin] and replaces `pin_hash` with a fresh digest for [newPin].
  Future<void> changePin({
    required String currentPin,
    required String newPin,
  }) async {
    final row = await _getShopRow();
    final existingHash = row?.pinHash;
    if (existingHash == null || existingHash.isEmpty) {
      throw const StorageFailure('Shop profile has not been initialized.');
    }

    final currentMatches = await _pinHasher.verify(currentPin, existingHash);
    if (!currentMatches) {
      throw const AuthFailure('Current PIN is incorrect.');
    }

    final nextDigest = await _pinHasher.hash(newPin);
    final update = db.update(db.shops)
      ..where(($ShopsTable t) => t.id.equals(singletonShopId));
    await update.write(ShopsCompanion(pinHash: Value<String?>(nextDigest)));
  }

  Future<ShopRow?> _getShopRow() {
    final query = db.select(db.shops)
      ..where(($ShopsTable t) => t.id.equals(singletonShopId));
    return query.getSingleOrNull();
  }
}
