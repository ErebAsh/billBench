// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Supported catalog measurement units matching SQLite `CHECK (unit IN (...))`.
enum ProductUnit {
  piece('piece', 'pc', '/pc'),
  kg('kg', 'kg', '/kg'),
  litre('litre', 'L', '/L');

  const ProductUnit(this.dbValue, this.shortLabel, this.rateSuffix);

  final String dbValue;
  final String shortLabel;
  final String rateSuffix;

  /// Resolves a SQLite `products.unit` column value into [ProductUnit].
  static ProductUnit fromDbValue(String value) => switch (value) {
        'piece' => ProductUnit.piece,
        'kg' => ProductUnit.kg,
        'litre' => ProductUnit.litre,
        _ => throw ArgumentError.value(value, 'value', 'Unknown product unit'),
      };
}

/// Formats and parses whole-number base quantities (`pieces`, `g`, `ml`)
/// without floating-point conversions.
abstract final class QuantityFormatter {
  /// Formats base-unit [qty] (`pieces`, `grams`, or `millilitres`).
  static String format(int qty, ProductUnit unit) {
    return switch (unit) {
      ProductUnit.piece => '$qty pc',
      ProductUnit.kg => _formatScaled(qty, subUnit: 'g', majorUnit: 'kg'),
      ProductUnit.litre => _formatScaled(qty, subUnit: 'ml', majorUnit: 'L'),
    };
  }

  /// Parses user quantity text into base integer units (`pieces`, `g`, or `ml`).
  /// When [asSubUnit] is `true` for `kg`/`litre`, [raw] is treated directly as
  /// whole grams/millilitres; otherwise decimals up to 3 places (`1.250`) scale
  /// by `1000`. Returns `null` for invalid or negative inputs.
  static int? parseToBaseUnit(
    String raw, {
    required ProductUnit unit,
    bool asSubUnit = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.startsWith('-')) return null;

    if (unit == ProductUnit.piece || asSubUnit) {
      if (!_digitsOnly.hasMatch(trimmed)) return null;
      return int.parse(trimmed);
    }

    final parts = trimmed.split('.');
    if (parts.length > 2) return null;

    final intPartStr = parts[0];
    final fracPartStr = parts.length == 2 ? parts[1] : '';

    if (intPartStr.isEmpty && fracPartStr.isEmpty) return null;
    if (intPartStr.isNotEmpty && !_digitsOnly.hasMatch(intPartStr)) return null;
    if (fracPartStr.isNotEmpty && !_digitsOnly.hasMatch(fracPartStr)) {
      return null;
    }
    if (fracPartStr.length > 3) return null;

    final major = intPartStr.isEmpty ? 0 : int.parse(intPartStr);
    final minor = int.parse(fracPartStr.padRight(3, '0'));
    return major * 1000 + minor;
  }

  static final RegExp _digitsOnly = RegExp(r'^[0-9]+$');

  static String _formatScaled(
    int qty, {
    required String subUnit,
    required String majorUnit,
  }) {
    final absQty = qty.abs();
    if (absQty < 1000) {
      return '$qty $subUnit';
    }
    final sign = qty < 0 ? '-' : '';
    final major = absQty ~/ 1000;
    final rem = absQty % 1000;
    if (rem == 0) {
      return '$sign$major $majorUnit';
    }
    final frac = rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '$sign$major.$frac $majorUnit';
  }
}
