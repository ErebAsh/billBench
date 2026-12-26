// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Pure integer-paise formatting and parsing utilities.
/// Never uses `double` arithmetic to prevent IEEE-754 rounding drift.
abstract final class PaiseFormatter {
  /// Formats [paise] using Indian numbering grouping (`₹4,820.00`, `₹1,00,000.00`).
  static String format(
    int paise, {
    bool includeSymbol = true,
    bool useGrouping = true,
  }) {
    final isNegative = paise < 0;
    final absPaise = paise.abs();
    final rupees = absPaise ~/ 100;
    final remPaise = (absPaise % 100).toString().padLeft(2, '0');

    final rupeesStr =
        useGrouping ? _formatIndianGrouping(rupees.toString()) : '$rupees';
    final prefix = includeSymbol ? '₹' : '';
    final sign = isNegative ? '-' : '';
    return '$sign$prefix$rupeesStr.$remPaise';
  }

  /// Formats [paise] as an ungrouped decimal string (`300.00`) suitable for
  /// NPCI `upi://pay` `am=` parameters and editable numeric inputs.
  static String formatPlain(int paise) =>
      format(paise, includeSymbol: false, useGrouping: false);

  /// Parses a rupee string (e.g. `'33'`, `'33.5'`, `'₹1,250.05'`, `'.5'`) into
  /// whole integer paise. Returns `null` for empty, malformed, or >2-decimal inputs.
  static int? parseInput(String raw, {bool allowNegative = false}) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    var isNegative = false;
    if (trimmed.startsWith('-')) {
      if (!allowNegative) return null;
      isNegative = true;
      trimmed = trimmed.substring(1).trimLeft();
    } else if (trimmed.startsWith('+')) {
      trimmed = trimmed.substring(1).trimLeft();
    }

    trimmed = trimmed.replaceAll('₹', '').replaceAll(',', '').trim();
    if (trimmed.isEmpty) return null;

    final parts = trimmed.split('.');
    if (parts.length > 2) return null;

    final intPartStr = parts[0];
    final fracPartStr = parts.length == 2 ? parts[1] : '';

    if (intPartStr.isEmpty && fracPartStr.isEmpty) return null;
    if (intPartStr.isNotEmpty && !_digitsOnly.hasMatch(intPartStr)) return null;
    if (fracPartStr.isNotEmpty && !_digitsOnly.hasMatch(fracPartStr)) {
      return null;
    }
    if (fracPartStr.length > 2) return null;

    final rupees = intPartStr.isEmpty ? 0 : int.parse(intPartStr);
    final paddedFrac = fracPartStr.padRight(2, '0');
    final remPaise = int.parse(paddedFrac);
    final total = rupees * 100 + remPaise;

    return isNegative ? -total : total;
  }

  static final RegExp _digitsOnly = RegExp(r'^[0-9]+$');

  static String _formatIndianGrouping(String digits) {
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    final groups = <String>[];
    var cursor = digits.substring(0, digits.length - 3);
    while (cursor.length > 2) {
      groups.add(cursor.substring(cursor.length - 2));
      cursor = cursor.substring(0, cursor.length - 2);
    }
    if (cursor.isNotEmpty) {
      groups.add(cursor);
    }
    return '${groups.reversed.join(',')},$lastThree';
  }
}
