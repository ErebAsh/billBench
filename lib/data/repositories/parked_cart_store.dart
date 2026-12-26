// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef ParkedCartDirectoryProvider = Future<Directory> Function();

/// Shared Riverpod provider for local persistent storage of held/parked carts.
final parkedCartStoreProvider = Provider<ParkedCartStore>(
  (Ref ref) => ParkedCartStore(),
);

/// Immutable serializable representation of a single line inside a parked cart.
class ParkedCartItem {
  const ParkedCartItem({
    required this.productId,
    required this.nameSnapshot,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    this.labelId,
    this.isBudgetLocked = false,
    this.lockedLineTotalPaise,
  });

  factory ParkedCartItem.fromCartLine(
    CartLine line, {
    bool? isBudgetLocked,
  }) {
    return ParkedCartItem(
      productId: line.productId,
      nameSnapshot: line.nameSnapshot,
      unit: line.unit,
      unitPricePaise: line.unitPricePaise,
      qty: line.qty,
      labelId: line.labelId,
      isBudgetLocked: isBudgetLocked ?? (line.lockedLineTotalPaise != null),
      lockedLineTotalPaise: line.lockedLineTotalPaise,
    );
  }

  factory ParkedCartItem.fromJson(Map<String, Object?> json) {
    final productId = _requireInt(json, 'productId');
    final nameSnapshot = _requireString(json, 'nameSnapshot');
    final unitRaw = _requireString(json, 'unit');
    final ProductUnit unit;
    try {
      unit = ProductUnit.fromDbValue(unitRaw);
    } on ArgumentError catch (error) {
      throw StorageFailure(
        'Unknown unit "$unitRaw" in parked cart item.',
        cause: error,
      );
    }

    final unitPricePaise = _requireInt(json, 'unitPricePaise');
    final qty = _requireInt(json, 'qty');
    final labelId = _optionalInt(json, 'labelId');
    final isBudgetLocked = _requireBool(json, 'isBudgetLocked');
    final lockedLineTotalPaise = _optionalInt(json, 'lockedLineTotalPaise');

    final item = ParkedCartItem(
      productId: productId,
      nameSnapshot: nameSnapshot,
      unit: unit,
      unitPricePaise: unitPricePaise,
      qty: qty,
      labelId: labelId,
      isBudgetLocked: isBudgetLocked,
      lockedLineTotalPaise: lockedLineTotalPaise,
    );
    item.validate();
    return item;
  }

  final int productId;
  final String nameSnapshot;
  final ProductUnit unit;
  final int unitPricePaise;
  final int qty;
  final int? labelId;
  final bool isBudgetLocked;
  final int? lockedLineTotalPaise;

  /// Verifies integer-paise and lock invariants before persistence or resume.
  void validate() {
    if (productId <= 0) {
      throw const ValidationFailure('Parked item productId must be positive.');
    }
    if (nameSnapshot.trim().isEmpty) {
      throw const ValidationFailure('Parked item name cannot be empty.');
    }
    if (unitPricePaise < 0) {
      throw const ValidationFailure('Parked item price cannot be negative.');
    }
    if (qty <= 0) {
      throw const ValidationFailure('Parked item quantity must be positive.');
    }
    if (labelId != null && labelId! <= 0) {
      throw const ValidationFailure('Parked item labelId must be positive.');
    }
    if (lockedLineTotalPaise != null && lockedLineTotalPaise! < 0) {
      throw const ValidationFailure(
        'Locked line total paise cannot be negative.',
      );
    }
    if (isBudgetLocked && lockedLineTotalPaise == null) {
      throw const ValidationFailure(
        'Budget-locked parked items require a lockedLineTotalPaise amount.',
      );
    }
  }

  CartLine toCartLine() {
    validate();
    return CartLine(
      productId: productId,
      nameSnapshot: nameSnapshot,
      unit: unit,
      unitPricePaise: unitPricePaise,
      qty: qty,
      labelId: labelId,
      lockedLineTotalPaise: lockedLineTotalPaise,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'productId': productId,
        'nameSnapshot': nameSnapshot,
        'unit': unit.dbValue,
        'unitPricePaise': unitPricePaise,
        'qty': qty,
        'labelId': labelId,
        'isBudgetLocked': isBudgetLocked,
        'lockedLineTotalPaise': lockedLineTotalPaise,
      };
}

/// Immutable locally held customer cart surviving app restarts (`REQ-U5`).
class ParkedCart {
  ParkedCart({
    required this.id,
    required this.createdAt,
    this.customerId,
    this.customerNameSnapshot,
    this.discountPaise = 0,
    required List<ParkedCartItem> items,
  }) : items = List<ParkedCartItem>.unmodifiable(items);

  factory ParkedCart.fromJson(Map<String, Object?> json) {
    final id = _requireString(json, 'id');
    final createdAt = _requireString(json, 'createdAt');
    final customerId = _optionalInt(json, 'customerId');
    final customerNameSnapshot = _optionalString(json, 'customerNameSnapshot');
    final discountPaise = _requireInt(json, 'discountPaise');
    final rawItems = json['items'];
    if (rawItems is! List<Object?>) {
      throw const StorageFailure('Invalid items list in parked cart store.');
    }

    final items = <ParkedCartItem>[];
    for (final entry in rawItems) {
      if (entry is! Map<Object?, Object?>) {
        throw const StorageFailure('Malformed item object in parked cart.');
      }
      items.add(ParkedCartItem.fromJson(Map<String, Object?>.from(entry)));
    }

    final cart = ParkedCart(
      id: id,
      createdAt: createdAt,
      customerId: customerId,
      customerNameSnapshot: customerNameSnapshot,
      discountPaise: discountPaise,
      items: items,
    );
    cart.validate();
    return cart;
  }

  final String id;
  final String createdAt;
  final int? customerId;
  final String? customerNameSnapshot;
  final int discountPaise;
  final List<ParkedCartItem> items;

  /// Active weighed `SL` label IDs held inside this cart for duplicate-scan locks.
  Set<int> get activeLabelIds => <int>{
        for (final item in items)
          if (item.labelId != null) item.labelId!,
      };

  /// Verifies item validity, unique `labelId` locks, and discount bounds.
  void validate() {
    if (id.trim().isEmpty) {
      throw const ValidationFailure('Parked cart ID cannot be empty.');
    }
    if (createdAt.trim().isEmpty) {
      throw const ValidationFailure('Parked cart timestamp cannot be empty.');
    }
    if (customerId != null && customerId! <= 0) {
      throw const ValidationFailure('Customer ID must be positive.');
    }
    if (items.isEmpty) {
      throw const ValidationFailure('Cannot park an empty cart.');
    }

    final seenLabels = <int>{};
    final cartLines = <CartLine>[];
    for (final item in items) {
      item.validate();
      if (item.labelId != null && !seenLabels.add(item.labelId!)) {
        throw ValidationFailure(
          'Duplicate weighed label ID ${item.labelId} inside parked cart.',
        );
      }
      cartLines.add(item.toCartLine());
    }

    // Reuses core domain pricing validation (0 <= discountPaise <= subtotalPaise).
    computeBillTotals(cartLines, discountPaise);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'createdAt': createdAt,
        'customerId': customerId,
        'customerNameSnapshot': customerNameSnapshot,
        'discountPaise': discountPaise,
        'items': <Map<String, Object?>>[
          for (final item in items) item.toJson(),
        ],
      };
}

/// Atomic file-backed repository for parked carts (`REQ-U5`, `T17`).
class ParkedCartStore {
  ParkedCartStore({
    ParkedCartDirectoryProvider? directoryProvider,
    this.clock = const SystemClock(),
    this.fileName = defaultFileName,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationSupportDirectory;

  static const String defaultFileName = 'parked_carts.json';
  static const int _formatVersion = 1;

  final ParkedCartDirectoryProvider _directoryProvider;
  final AppClock clock;
  final String fileName;

  Future<void> _ioQueue = Future<void>.value();

  /// Validates and persists [cart], replacing any existing parked cart with the same ID.
  Future<void> saveParkedCart(ParkedCart cart) {
    return _enqueue<void>(() async {
      cart.validate();
      final existing = await _readCartsUnsafe();
      final updated = <ParkedCart>[
        cart,
        for (final entry in existing)
          if (entry.id != cart.id) entry,
      ];
      updated.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _writeCartsUnsafe(updated);
    });
  }

  /// Returns all locally parked carts ordered newest-first.
  Future<List<ParkedCart>> listParkedCarts() {
    return _enqueue<List<ParkedCart>>(_readCartsUnsafe);
  }

  /// Looks up a single parked cart by [id], or returns `null` if absent.
  Future<ParkedCart?> getParkedCart(String id) {
    return _enqueue<ParkedCart?>(() async {
      final carts = await _readCartsUnsafe();
      for (final cart in carts) {
        if (cart.id == id) return cart;
      }
      return null;
    });
  }

  /// Removes a parked cart by [id] and returns `true` if a matching cart existed.
  Future<bool> removeParkedCart(String id) {
    return _enqueue<bool>(() async {
      final existing = await _readCartsUnsafe();
      final remaining = <ParkedCart>[
        for (final cart in existing)
          if (cart.id != id) cart,
      ];
      if (remaining.length == existing.length) {
        return false;
      }
      await _writeCartsUnsafe(remaining);
      return true;
    });
  }

  /// Deletes all locally parked carts from disk.
  Future<void> clearParkedCarts() {
    return _enqueue<void>(() async {
      final file = await _resolveStoreFile();
      if (file.existsSync()) {
        await file.delete();
      }
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _ioQueue = _ioQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<File> _resolveStoreFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  Future<List<ParkedCart>> _readCartsUnsafe() async {
    final file = await _resolveStoreFile();
    if (!file.existsSync()) {
      return const <ParkedCart>[];
    }

    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return const <ParkedCart>[];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) {
        throw const StorageFailure('Parked carts file has invalid root format.');
      }
      final version = decoded['version'];
      if (version != _formatVersion) {
        throw StorageFailure('Unsupported parked carts store version: $version.');
      }
      final rawCarts = decoded['carts'];
      if (rawCarts is! List<Object?>) {
        throw const StorageFailure('Parked carts payload must contain a list.');
      }

      final carts = <ParkedCart>[];
      for (final entry in rawCarts) {
        if (entry is! Map<Object?, Object?>) {
          throw const StorageFailure('Malformed parked cart entry.');
        }
        carts.add(ParkedCart.fromJson(Map<String, Object?>.from(entry)));
      }
      return List<ParkedCart>.unmodifiable(carts);
    } on StorageFailure {
      rethrow;
    } on ValidationFailure catch (error) {
      throw StorageFailure(
        'Parked carts store failed validation: ${error.message}',
        cause: error,
      );
    } catch (error) {
      throw StorageFailure(
        'Failed to read parked carts store.',
        cause: error,
      );
    }
  }

  Future<void> _writeCartsUnsafe(List<ParkedCart> carts) async {
    final file = await _resolveStoreFile();
    final tmpFile = File('${file.path}.tmp');
    final payload = jsonEncode(<String, Object?>{
      'version': _formatVersion,
      'carts': <Map<String, Object?>>[
        for (final cart in carts) cart.toJson(),
      ],
    });
    try {
      await tmpFile.writeAsString(payload, flush: true);
      await tmpFile.rename(file.path);
    } catch (error) {
      if (tmpFile.existsSync()) {
        await tmpFile.delete();
      }
      throw StorageFailure(
        'Failed to persist parked carts store.',
        cause: error,
      );
    }
  }
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw StorageFailure('Expected integer for "$key" in parked cart store.');
}

int? _optionalInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is int) return value;
  throw StorageFailure(
    'Expected nullable integer for "$key" in parked cart store.',
  );
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw StorageFailure('Expected string for "$key" in parked cart store.');
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw StorageFailure(
    'Expected nullable string for "$key" in parked cart store.',
  );
}

bool _requireBool(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is bool) return value;
  throw StorageFailure('Expected boolean for "$key" in parked cart store.');
}
