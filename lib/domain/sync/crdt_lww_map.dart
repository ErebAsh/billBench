// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';

/// Deterministic total-order comparison between two [HlcTimestamp] stamps,
/// returning `> 0` when [candidate] wins over [incumbent].
int compareHlcWinner(HlcTimestamp candidate, HlcTimestamp incumbent) =>
    candidate.compareTo(incumbent);

HlcTimestamp _maxHlc(HlcTimestamp left, HlcTimestamp right) =>
    left.compareTo(right) >= 0 ? left : right;

bool _scalarEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_scalarEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_scalarEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

/// Immutable Last-Write-Wins Register ordered strictly by [HlcTimestamp] (`Phase 102`).
class LwwRegister<T> {
  const LwwRegister({
    required this.value,
    required this.timestamp,
  });

  final T value;
  final HlcTimestamp timestamp;

  /// Returns whichever register carries the higher [HlcTimestamp].
  ///
  /// When both carry the exact same HLC from the same node, both must represent
  /// the identical state mutation; preserving deterministic selection keeps merge
  /// commutative, associative, and idempotent.
  LwwRegister<T> merge(LwwRegister<T> other) {
    final cmp = compareHlcWinner(other.timestamp, timestamp);
    if (cmp > 0) return other;
    if (cmp < 0) return this;
    return this;
  }

  Map<String, dynamic> toJson([Object? Function(T value)? encodeValue]) =>
      <String, dynamic>{
        'value': encodeValue != null ? encodeValue(value) : value,
        'timestamp': timestamp.toJson(),
      };

  static LwwRegister<T> fromJson<T>(
    Map<String, dynamic> json,
    T Function(Object? raw) decodeValue,
  ) {
    final rawTs = json['timestamp'];
    if (rawTs is! Map<String, dynamic>) {
      throw const ValidationFailure('LwwRegister JSON missing timestamp.');
    }
    return LwwRegister<T>(
      value: decodeValue(json['value']),
      timestamp: HlcTimestamp.fromJson(rawTs),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LwwRegister<T> &&
        other.timestamp == timestamp &&
        _scalarEquals(other.value, value);
  }

  @override
  int get hashCode => Object.hash(value, timestamp);

  @override
  String toString() => 'LwwRegister(value: $value, hlc: $timestamp)';
}

/// Tie-breaking rule when an add and remove share the exact same [HlcTimestamp].
enum LwwSetBias {
  addWins,
  removeWins,
}

/// State-based Last-Write-Wins Element Set (`LWW-Element-Set`) supporting
/// idempotent additions, deletions, re-additions, and safe tombstone compaction
/// (`Phase 102`).
class LwwElementSet<T> {
  factory LwwElementSet({
    Map<T, HlcTimestamp> addSet = const <Never, HlcTimestamp>{},
    Map<T, HlcTimestamp> removeSet = const <Never, HlcTimestamp>{},
    LwwSetBias bias = LwwSetBias.addWins,
  }) {
    if (addSet.isEmpty && removeSet.isEmpty && bias == LwwSetBias.addWins) {
      return LwwElementSet<T>._empty();
    }
    return LwwElementSet<T>._(
      Map<T, HlcTimestamp>.unmodifiable(addSet),
      Map<T, HlcTimestamp>.unmodifiable(removeSet),
      bias: bias,
    );
  }

  const LwwElementSet._(
    this._addSet,
    this._removeSet, {
    required this.bias,
  });

  const LwwElementSet._empty({this.bias = LwwSetBias.addWins})
      : _addSet = const <Never, HlcTimestamp>{},
        _removeSet = const <Never, HlcTimestamp>{};

  final Map<T, HlcTimestamp> _addSet;
  final Map<T, HlcTimestamp> _removeSet;
  final LwwSetBias bias;

  Map<T, HlcTimestamp> get addTimestamps => _addSet;
  Map<T, HlcTimestamp> get removeTimestamps => _removeSet;

  bool get isEmptyState => _addSet.isEmpty && _removeSet.isEmpty;

  /// Active elements whose latest add timestamp dominates their latest remove.
  Set<T> get elements {
    final active = <T>{};
    for (final element in _addSet.keys) {
      if (contains(element)) {
        active.add(element);
      }
    }
    return Set<T>.unmodifiable(active);
  }

  bool contains(T element) {
    final addedAt = _addSet[element];
    if (addedAt == null) return false;
    final removedAt = _removeSet[element];
    if (removedAt == null) return true;
    final cmp = addedAt.compareTo(removedAt);
    if (cmp > 0) return true;
    if (cmp < 0) return false;
    return bias == LwwSetBias.addWins;
  }

  LwwElementSet<T> add(T element, HlcTimestamp timestamp) {
    final existing = _addSet[element];
    if (existing != null && existing.compareTo(timestamp) >= 0) {
      return this;
    }
    final nextAdd = Map<T, HlcTimestamp>.from(_addSet);
    nextAdd[element] = timestamp;
    return LwwElementSet<T>._(
      Map<T, HlcTimestamp>.unmodifiable(nextAdd),
      _removeSet,
      bias: bias,
    );
  }

  LwwElementSet<T> remove(T element, HlcTimestamp timestamp) {
    final existing = _removeSet[element];
    if (existing != null && existing.compareTo(timestamp) >= 0) {
      return this;
    }
    final nextRemove = Map<T, HlcTimestamp>.from(_removeSet);
    nextRemove[element] = timestamp;
    return LwwElementSet<T>._(
      _addSet,
      Map<T, HlcTimestamp>.unmodifiable(nextRemove),
      bias: bias,
    );
  }

  /// Joins both `addSet` and `removeSet` via element-wise HLC maximum.
  LwwElementSet<T> merge(LwwElementSet<T> other) {
    if (bias != other.bias) {
      throw const ValidationFailure(
        'Cannot merge LwwElementSets with different tie-break biases.',
      );
    }
    if (other.isEmptyState) return this;
    if (isEmptyState) return other;

    final mergedAdd = Map<T, HlcTimestamp>.from(_addSet);
    for (final entry in other._addSet.entries) {
      final current = mergedAdd[entry.key];
      mergedAdd[entry.key] =
          current == null ? entry.value : _maxHlc(current, entry.value);
    }

    final mergedRemove = Map<T, HlcTimestamp>.from(_removeSet);
    for (final entry in other._removeSet.entries) {
      final current = mergedRemove[entry.key];
      mergedRemove[entry.key] =
          current == null ? entry.value : _maxHlc(current, entry.value);
    }

    return LwwElementSet<T>._(
      Map<T, HlcTimestamp>.unmodifiable(mergedAdd),
      Map<T, HlcTimestamp>.unmodifiable(mergedRemove),
      bias: bias,
    );
  }

  /// Extracts entries strictly newer than [baseline] for efficient delta sync.
  LwwElementSet<T> deltaSince(LwwElementSet<T> baseline) {
    final diffAdd = <T, HlcTimestamp>{};
    for (final entry in _addSet.entries) {
      final baseTs = baseline._addSet[entry.key];
      if (baseTs == null || entry.value.compareTo(baseTs) > 0) {
        diffAdd[entry.key] = entry.value;
      }
    }
    final diffRemove = <T, HlcTimestamp>{};
    for (final entry in _removeSet.entries) {
      final baseTs = baseline._removeSet[entry.key];
      if (baseTs == null || entry.value.compareTo(baseTs) > 0) {
        diffRemove[entry.key] = entry.value;
      }
    }
    return LwwElementSet<T>._(
      Map<T, HlcTimestamp>.unmodifiable(diffAdd),
      Map<T, HlcTimestamp>.unmodifiable(diffRemove),
      bias: bias,
    );
  }

  /// Purges tombstones where both add and remove timestamps are strictly older
  /// than [safeGlobalWatermark] and the element is currently removed.
  LwwElementSet<T> compactTombstones(HlcTimestamp safeGlobalWatermark) {
    final nextAdd = Map<T, HlcTimestamp>.from(_addSet);
    final nextRemove = Map<T, HlcTimestamp>.from(_removeSet);
    final removedKeys = nextRemove.keys.toList();
    for (final key in removedKeys) {
      final remTs = nextRemove[key]!;
      final addTs = nextAdd[key];
      final safeToPurge = remTs.compareTo(safeGlobalWatermark) < 0 &&
          (addTs == null || addTs.compareTo(remTs) < 0);
      if (safeToPurge) {
        nextRemove.remove(key);
        nextAdd.remove(key);
      }
    }
    return LwwElementSet<T>._(
      Map<T, HlcTimestamp>.unmodifiable(nextAdd),
      Map<T, HlcTimestamp>.unmodifiable(nextRemove),
      bias: bias,
    );
  }

  Map<String, dynamic> toJson(String Function(T element) encodeKey) {
    final addEntries = _addSet.entries
        .map((MapEntry<T, HlcTimestamp> e) =>
            MapEntry<String, Map<String, dynamic>>(
                encodeKey(e.key), e.value.toJson()))
        .toList()
      ..sort((MapEntry<String, Map<String, dynamic>> a,
              MapEntry<String, Map<String, dynamic>> b) =>
          a.key.compareTo(b.key));
    final removeEntries = _removeSet.entries
        .map((MapEntry<T, HlcTimestamp> e) =>
            MapEntry<String, Map<String, dynamic>>(
                encodeKey(e.key), e.value.toJson()))
        .toList()
      ..sort((MapEntry<String, Map<String, dynamic>> a,
              MapEntry<String, Map<String, dynamic>> b) =>
          a.key.compareTo(b.key));
    return <String, dynamic>{
      'bias': bias.name,
      'add': Map<String, dynamic>.fromEntries(addEntries),
      'remove': Map<String, dynamic>.fromEntries(removeEntries),
    };
  }

  static LwwElementSet<T> fromJson<T>(
    Map<String, dynamic> json,
    T Function(String key) decodeKey,
  ) {
    final biasName = json['bias'] as String? ?? LwwSetBias.addWins.name;
    final bias = LwwSetBias.values.firstWhere(
      (LwwSetBias b) => b.name == biasName,
      orElse: () => throw ValidationFailure('Unknown LwwSetBias: $biasName'),
    );
    final rawAdd = json['add'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawRemove =
        json['remove'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final addSet = <T, HlcTimestamp>{
      for (final entry in rawAdd.entries)
        decodeKey(entry.key):
            HlcTimestamp.fromJson(entry.value as Map<String, dynamic>),
    };
    final removeSet = <T, HlcTimestamp>{
      for (final entry in rawRemove.entries)
        decodeKey(entry.key):
            HlcTimestamp.fromJson(entry.value as Map<String, dynamic>),
    };
    return LwwElementSet<T>(
      addSet: addSet,
      removeSet: removeSet,
      bias: bias,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LwwElementSet<T>) return false;
    if (other.bias != bias ||
        other._addSet.length != _addSet.length ||
        other._removeSet.length != _removeSet.length) {
      return false;
    }
    for (final entry in _addSet.entries) {
      if (other._addSet[entry.key] != entry.value) return false;
    }
    for (final entry in _removeSet.entries) {
      if (other._removeSet[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        bias,
        Object.hashAllUnordered(
          _addSet.entries.map((MapEntry<T, HlcTimestamp> e) =>
              Object.hash(e.key, e.value)),
        ),
        Object.hashAllUnordered(
          _removeSet.entries.map((MapEntry<T, HlcTimestamp> e) =>
              Object.hash(e.key, e.value)),
        ),
      );
}

/// Entry stored inside [LwwMap] preserving field timestamp and deletion state.
class LwwMapEntry<V> {
  const LwwMapEntry({
    required this.value,
    required this.deleted,
    required this.timestamp,
  });

  final V? value;
  final bool deleted;
  final HlcTimestamp timestamp;

  LwwMapEntry<V> merge(LwwMapEntry<V> other) {
    final cmp = compareHlcWinner(other.timestamp, timestamp);
    if (cmp > 0) return other;
    if (cmp < 0) return this;
    // Exact identical HLC tie: tombstone wins deterministically so commutative.
    if (other.deleted && !deleted) return other;
    return this;
  }

  Map<String, dynamic> toJson([Object? Function(V value)? encodeValue]) =>
      <String, dynamic>{
        'value': deleted
            ? null
            : (encodeValue != null && value != null
                ? encodeValue(value as V)
                : value),
        'deleted': deleted,
        'timestamp': timestamp.toJson(),
      };

  static LwwMapEntry<V> fromJson<V>(
    Map<String, dynamic> json,
    V Function(Object? raw) decodeValue,
  ) {
    final deleted = json['deleted'] as bool? ?? false;
    final rawTs = json['timestamp'];
    if (rawTs is! Map<String, dynamic>) {
      throw const ValidationFailure('LwwMapEntry JSON missing timestamp.');
    }
    return LwwMapEntry<V>(
      value: deleted ? null : decodeValue(json['value']),
      deleted: deleted,
      timestamp: HlcTimestamp.fromJson(rawTs),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LwwMapEntry<V> &&
        other.deleted == deleted &&
        other.timestamp == timestamp &&
        _scalarEquals(other.value, value);
  }

  @override
  int get hashCode => Object.hash(deleted, timestamp, value);
}

/// State-based String-keyed Last-Write-Wins Map (`LWW-Map`) supporting partial
/// per-field concurrent edits and tombstones (`Phase 102`).
class LwwMap<V> {
  factory LwwMap([Map<String, LwwMapEntry<V>>? entries]) {
    if (entries == null || entries.isEmpty) {
      return LwwMap<V>._empty();
    }
    return LwwMap<V>._(Map<String, LwwMapEntry<V>>.unmodifiable(entries));
  }

  const LwwMap._(this._entries);

  const LwwMap._empty() : _entries = const <String, LwwMapEntry<Never>>{};

  final Map<String, LwwMapEntry<V>> _entries;

  Map<String, LwwMapEntry<V>> get entries => _entries;

  bool get isEmptyState => _entries.isEmpty;

  HlcTimestamp? get maxTimestamp {
    HlcTimestamp? maxTs;
    for (final entry in _entries.values) {
      maxTs = maxTs == null ? entry.timestamp : _maxHlc(maxTs, entry.timestamp);
    }
    return maxTs;
  }

  bool containsKey(String key) {
    final entry = _entries[key];
    return entry != null && !entry.deleted;
  }

  V? get(String key) {
    final entry = _entries[key];
    if (entry == null || entry.deleted) return null;
    return entry.value;
  }

  LwwMapEntry<V>? entryFor(String key) => _entries[key];

  Map<String, V> toActiveMap() {
    final out = <String, V>{};
    for (final entry in _entries.entries) {
      if (!entry.value.deleted && entry.value.value != null) {
        out[entry.key] = entry.value.value as V;
      }
    }
    return Map<String, V>.unmodifiable(out);
  }

  LwwMap<V> put(String key, V value, HlcTimestamp timestamp) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) {
      throw const ValidationFailure('LwwMap key cannot be empty.');
    }
    final nextEntry = LwwMapEntry<V>(
      value: value,
      deleted: false,
      timestamp: timestamp,
    );
    final existing = _entries[cleanKey];
    if (existing != null && existing.merge(nextEntry) == existing) {
      return this;
    }
    final next = Map<String, LwwMapEntry<V>>.from(_entries);
    next[cleanKey] = existing == null ? nextEntry : existing.merge(nextEntry);
    return LwwMap<V>._(Map<String, LwwMapEntry<V>>.unmodifiable(next));
  }

  LwwMap<V> remove(String key, HlcTimestamp timestamp) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) {
      throw const ValidationFailure('LwwMap key cannot be empty.');
    }
    final nextEntry = LwwMapEntry<V>(
      value: null,
      deleted: true,
      timestamp: timestamp,
    );
    final existing = _entries[cleanKey];
    if (existing != null && existing.merge(nextEntry) == existing) {
      return this;
    }
    final next = Map<String, LwwMapEntry<V>>.from(_entries);
    next[cleanKey] = existing == null ? nextEntry : existing.merge(nextEntry);
    return LwwMap<V>._(Map<String, LwwMapEntry<V>>.unmodifiable(next));
  }

  /// Merges per-key entries deterministically via [HlcTimestamp].
  LwwMap<V> merge(LwwMap<V> other) {
    if (other.isEmptyState) return this;
    if (isEmptyState) return other;
    final merged = Map<String, LwwMapEntry<V>>.from(_entries);
    for (final entry in other._entries.entries) {
      final current = merged[entry.key];
      merged[entry.key] =
          current == null ? entry.value : current.merge(entry.value);
    }
    return LwwMap<V>._(Map<String, LwwMapEntry<V>>.unmodifiable(merged));
  }

  /// Returns entries strictly newer than [baseline] per key for delta sync.
  LwwMap<V> deltaSince(LwwMap<V> baseline) {
    if (isEmptyState) return LwwMap<V>._empty();
    final diff = <String, LwwMapEntry<V>>{};
    for (final entry in _entries.entries) {
      final base = baseline._entries[entry.key];
      if (base == null ||
          compareHlcWinner(entry.value.timestamp, base.timestamp) > 0) {
        diff[entry.key] = entry.value;
      }
    }
    if (diff.isEmpty) return LwwMap<V>._empty();
    return LwwMap<V>._(Map<String, LwwMapEntry<V>>.unmodifiable(diff));
  }

  Map<String, dynamic> toJson([Object? Function(V value)? encodeValue]) {
    final sortedKeys = _entries.keys.toList()..sort();
    return <String, dynamic>{
      'entries': <String, dynamic>{
        for (final key in sortedKeys)
          key: _entries[key]!.toJson(encodeValue),
      },
    };
  }

  static LwwMap<V> fromJson<V>(
    Map<String, dynamic> json,
    V Function(Object? raw) decodeValue,
  ) {
    final rawEntries =
        json['entries'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final parsed = <String, LwwMapEntry<V>>{
      for (final entry in rawEntries.entries)
        entry.key: LwwMapEntry.fromJson<V>(
          entry.value as Map<String, dynamic>,
          decodeValue,
        ),
    };
    return LwwMap<V>(parsed);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LwwMap<V> || _entries.length != other._entries.length) {
      return false;
    }
    for (final entry in _entries.entries) {
      if (other._entries[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode {
    final sortedKeys = _entries.keys.toList()..sort();
    return Object.hashAll(
      sortedKeys.map((String k) => Object.hash(k, _entries[k])),
    );
  }
}

/// Typed LWW CRDT aggregate for a catalog product's mutable metadata and
/// voice/nickname aliases (`Phase 102`).
///
/// Editing `pricePaise` on Counter A and `localName` or `aliases` on Counter B
/// preserves both updates simultaneously upon merge.
class ProductCatalogCrdtRecord {
  factory ProductCatalogCrdtRecord({
    required int productId,
    LwwMap<Object?>? fields,
    LwwElementSet<String>? aliases,
  }) {
    if (productId <= 0) {
      throw ValidationFailure('productId must be > 0, got $productId.');
    }
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: fields ?? LwwMap<Object?>(),
      aliases: aliases ?? LwwElementSet<String>(),
    );
  }

  const ProductCatalogCrdtRecord._({
    required this.productId,
    required this.fields,
    required this.aliases,
  });

  factory ProductCatalogCrdtRecord.fromJson(Map<String, dynamic> json) {
    return ProductCatalogCrdtRecord(
      productId: json['productId'] as int,
      fields: LwwMap.fromJson<Object?>(
        json['fields'] as Map<String, dynamic>,
        (Object? raw) => raw,
      ),
      aliases: LwwElementSet.fromJson<String>(
        json['aliases'] as Map<String, dynamic>,
        (String key) => key,
      ),
    );
  }

  static const String fieldName = 'name';
  static const String fieldLocalName = 'localName';
  static const String fieldUnit = 'unit';
  static const String fieldPricePaise = 'pricePaise';
  static const String fieldCostPaise = 'costPaise';
  static const String fieldBarcode = 'barcode';
  static const String fieldLowStockQty = 'lowStockQty';
  static const String fieldImagePath = 'imagePath';
  static const String fieldActive = 'active';

  static const List<String> priceSensitiveFields = <String>[
    fieldPricePaise,
    fieldCostPaise,
    fieldBarcode,
    fieldActive,
  ];

  final int productId;
  final LwwMap<Object?> fields;
  final LwwElementSet<String> aliases;

  String? get name => fields.get(fieldName) as String?;
  String? get localName => fields.get(fieldLocalName) as String?;
  String? get unit => fields.get(fieldUnit) as String?;
  int? get pricePaise => fields.get(fieldPricePaise) as int?;
  int? get costPaise => fields.get(fieldCostPaise) as int?;
  String? get barcode => fields.get(fieldBarcode) as String?;
  int? get lowStockQty => fields.get(fieldLowStockQty) as int?;
  String? get imagePath => fields.get(fieldImagePath) as String?;
  bool get active => (fields.get(fieldActive) as bool?) ?? true;
  Set<String> get activeAliases => aliases.elements;

  ProductCatalogCrdtRecord copyWithUpdates({
    required HlcTimestamp timestamp,
    String? name,
    String? localName,
    bool clearLocalName = false,
    String? unit,
    int? pricePaise,
    int? costPaise,
    bool clearCostPaise = false,
    String? barcode,
    bool clearBarcode = false,
    int? lowStockQty,
    String? imagePath,
    bool clearImagePath = false,
    bool? active,
  }) {
    var next = fields;
    if (name != null) {
      final clean = name.trim();
      if (clean.isEmpty) {
        throw const ValidationFailure('Product name cannot be empty.');
      }
      next = next.put(fieldName, clean, timestamp);
    }
    if (clearLocalName) {
      next = next.remove(fieldLocalName, timestamp);
    } else if (localName != null) {
      next = next.put(fieldLocalName, localName.trim(), timestamp);
    }
    if (unit != null) {
      if (unit != 'piece' && unit != 'kg' && unit != 'litre') {
        throw ValidationFailure('Unsupported product unit "$unit".');
      }
      next = next.put(fieldUnit, unit, timestamp);
    }
    if (pricePaise != null) {
      if (pricePaise < 0) {
        throw ValidationFailure(
          'Product pricePaise must be >= 0, got $pricePaise.',
        );
      }
      next = next.put(fieldPricePaise, pricePaise, timestamp);
    }
    if (clearCostPaise) {
      next = next.remove(fieldCostPaise, timestamp);
    } else if (costPaise != null) {
      if (costPaise < 0) {
        throw ValidationFailure(
          'Product costPaise must be >= 0, got $costPaise.',
        );
      }
      next = next.put(fieldCostPaise, costPaise, timestamp);
    }
    if (clearBarcode) {
      next = next.remove(fieldBarcode, timestamp);
    } else if (barcode != null) {
      next = next.put(fieldBarcode, barcode.trim(), timestamp);
    }
    if (lowStockQty != null) {
      if (lowStockQty < 0) {
        throw ValidationFailure(
          'Product lowStockQty must be >= 0, got $lowStockQty.',
        );
      }
      next = next.put(fieldLowStockQty, lowStockQty, timestamp);
    }
    if (clearImagePath) {
      next = next.remove(fieldImagePath, timestamp);
    } else if (imagePath != null) {
      next = next.put(fieldImagePath, imagePath.trim(), timestamp);
    }
    if (active != null) {
      next = next.put(fieldActive, active, timestamp);
    }
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: next,
      aliases: aliases,
    );
  }

  ProductCatalogCrdtRecord addAlias(String alias, HlcTimestamp timestamp) {
    final clean = alias.trim().toLowerCase();
    if (clean.isEmpty) {
      throw const ValidationFailure('Product alias cannot be empty.');
    }
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: fields,
      aliases: aliases.add(clean, timestamp),
    );
  }

  ProductCatalogCrdtRecord removeAlias(String alias, HlcTimestamp timestamp) {
    final clean = alias.trim().toLowerCase();
    if (clean.isEmpty) {
      throw const ValidationFailure('Product alias cannot be empty.');
    }
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: fields,
      aliases: aliases.remove(clean, timestamp),
    );
  }

  ProductCatalogCrdtRecord merge(ProductCatalogCrdtRecord other) {
    if (other.productId != productId) {
      throw ValidationFailure(
        'Cannot merge ProductCatalogCrdtRecord #$productId with #${other.productId}.',
      );
    }
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: fields.merge(other.fields),
      aliases: aliases.merge(other.aliases),
    );
  }

  ProductCatalogCrdtRecord? deltaSince(ProductCatalogCrdtRecord? baseline) {
    if (baseline == null) return this;
    final fieldDiff = fields.deltaSince(baseline.fields);
    final aliasDiff = aliases.deltaSince(baseline.aliases);
    if (fieldDiff.isEmptyState && aliasDiff.isEmptyState) return null;
    return ProductCatalogCrdtRecord._(
      productId: productId,
      fields: fieldDiff,
      aliases: aliasDiff,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'productId': productId,
        'fields': fields.toJson(),
        'aliases': aliases.toJson((String s) => s),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ProductCatalogCrdtRecord &&
        other.productId == productId &&
        other.fields == fields &&
        other.aliases == aliases;
  }

  @override
  int get hashCode => Object.hash(productId, fields, aliases);
}

/// Typed LWW CRDT aggregate for Khata customer metadata (`name`, `phone`,
/// `creditLimitPaise`, `isPinned`, and DPDP erasure tombstone) (`Phase 102`).
class CustomerMetadataCrdtRecord {
  factory CustomerMetadataCrdtRecord({
    required int customerId,
    LwwMap<Object?>? fields,
  }) {
    if (customerId <= 0) {
      throw ValidationFailure('customerId must be > 0, got $customerId.');
    }
    return CustomerMetadataCrdtRecord._(
      customerId: customerId,
      fields: fields ?? LwwMap<Object?>(),
    );
  }

  const CustomerMetadataCrdtRecord._({
    required this.customerId,
    required this.fields,
  });

  factory CustomerMetadataCrdtRecord.fromJson(Map<String, dynamic> json) {
    return CustomerMetadataCrdtRecord(
      customerId: json['customerId'] as int,
      fields: LwwMap.fromJson<Object?>(
        json['fields'] as Map<String, dynamic>,
        (Object? raw) => raw,
      ),
    );
  }

  static const String fieldName = 'name';
  static const String fieldPhone = 'phone';
  static const String fieldCreditLimitPaise = 'creditLimitPaise';
  static const String fieldIsPinned = 'isPinned';
  static const String fieldErased = 'erased';

  final int customerId;
  final LwwMap<Object?> fields;

  String? get name => fields.get(fieldName) as String?;
  String? get phone => fields.get(fieldPhone) as String?;
  int? get creditLimitPaise => fields.get(fieldCreditLimitPaise) as int?;
  bool get isPinned => (fields.get(fieldIsPinned) as bool?) ?? false;
  bool get isErased => (fields.get(fieldErased) as bool?) ?? false;

  CustomerMetadataCrdtRecord copyWithUpdates({
    required HlcTimestamp timestamp,
    String? name,
    String? phone,
    bool clearPhone = false,
    int? creditLimitPaise,
    bool clearCreditLimit = false,
    bool? isPinned,
    bool? erased,
  }) {
    var next = fields;
    if (name != null) {
      final clean = name.trim();
      if (clean.isEmpty) {
        throw const ValidationFailure('Customer name cannot be empty.');
      }
      next = next.put(fieldName, clean, timestamp);
    }
    if (clearPhone) {
      next = next.remove(fieldPhone, timestamp);
    } else if (phone != null) {
      next = next.put(fieldPhone, phone.trim(), timestamp);
    }
    if (clearCreditLimit) {
      next = next.remove(fieldCreditLimitPaise, timestamp);
    } else if (creditLimitPaise != null) {
      if (creditLimitPaise < 0) {
        throw ValidationFailure(
          'Customer creditLimitPaise must be >= 0, got $creditLimitPaise.',
        );
      }
      next = next.put(fieldCreditLimitPaise, creditLimitPaise, timestamp);
    }
    if (isPinned != null) {
      next = next.put(fieldIsPinned, isPinned, timestamp);
    }
    if (erased != null) {
      next = next.put(fieldErased, erased, timestamp);
    }
    return CustomerMetadataCrdtRecord._(
      customerId: customerId,
      fields: next,
    );
  }

  CustomerMetadataCrdtRecord merge(CustomerMetadataCrdtRecord other) {
    if (other.customerId != customerId) {
      throw ValidationFailure(
        'Cannot merge CustomerMetadataCrdtRecord #$customerId with #${other.customerId}.',
      );
    }
    return CustomerMetadataCrdtRecord._(
      customerId: customerId,
      fields: fields.merge(other.fields),
    );
  }

  CustomerMetadataCrdtRecord? deltaSince(CustomerMetadataCrdtRecord? baseline) {
    if (baseline == null) return this;
    final diff = fields.deltaSince(baseline.fields);
    if (diff.isEmptyState) return null;
    return CustomerMetadataCrdtRecord._(
      customerId: customerId,
      fields: diff,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'customerId': customerId,
        'fields': fields.toJson(),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CustomerMetadataCrdtRecord &&
        other.customerId == customerId &&
        other.fields == fields;
  }

  @override
  int get hashCode => Object.hash(customerId, fields);
}
