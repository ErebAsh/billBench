// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';

/// Validates and normalizes optional 12-digit NPCI UPI UTR / PSP reference codes.
abstract final class UpiUtrValidator {
  static final RegExp _twelveDigitRegex = RegExp(r'^\d{12}$');
  static final RegExp _digitsOnlyRegex = RegExp(r'^\d+$');
  static final RegExp _extendedRefRegex = RegExp(r'^(?=.*\d)[A-Z0-9]{12,22}$');
  static final RegExp _isoDateRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Trims whitespace and `-` separators, uppercases, and returns `null` if blank.
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();
    return cleaned.isEmpty ? null : cleaned;
  }

  /// Validates an optional UTR / reference code.
  ///
  /// Returns `null` when empty, or the normalized uppercase reference string.
  /// Numeric references must be exactly 12 digits (`^\d{12}$`); alphanumeric
  /// bank references must be 12–22 characters containing at least one digit.
  static String? validateOptional(String? raw) {
    final normalized = normalize(raw);
    if (normalized == null) return null;

    if (_digitsOnlyRegex.hasMatch(normalized)) {
      if (!_twelveDigitRegex.hasMatch(normalized)) {
        throw const ValidationFailure(
          'Enter a valid 12-digit UPI UTR number (or leave blank).',
        );
      }
      return normalized;
    }

    if (!_extendedRefRegex.hasMatch(normalized)) {
      throw const ValidationFailure(
        'Enter a valid 12-digit UTR or 12–22 char bank reference (with digits).',
      );
    }
    return normalized;
  }

  /// Returns `true` when [raw] normalizes to an exact 12-digit NPCI UTR.
  static bool isStandard12DigitUtr(String? raw) {
    final normalized = normalize(raw);
    return normalized != null && _twelveDigitRegex.hasMatch(normalized);
  }

  /// Validates a strict `YYYY-MM-DD` settlement business date.
  static String validateSettlementDate(String raw) {
    final trimmed = raw.trim();
    if (!_isoDateRegex.hasMatch(trimmed)) {
      throw const ValidationFailure(
        'Settlement date must use YYYY-MM-DD format.',
      );
    }
    return trimmed;
  }
}

/// Single parsed bank/PSP settlement row produced by [UpiStatementParser].
class ParsedBankStatementEntry {
  const ParsedBankStatementEntry({
    required this.lineNumber,
    required this.settlementDate,
    required this.amountPaise,
    this.bankUtr,
    this.bankName,
    this.note,
  });

  final int lineNumber;
  final String settlementDate;
  final int amountPaise;
  final String? bankUtr;
  final String? bankName;
  final String? note;
}

/// Pure parser turning pasted bank/PSP UPI settlement lines into structured entries (`Phase 168`).
///
/// Supports comma, pipe (`|`), tab, or space-separated entries containing a rupee
/// amount, optional 12-digit UTR, optional date (`YYYY-MM-DD` or `DD/MM/YYYY`),
/// and optional bank/PSP label.
abstract final class UpiStatementParser {
  static final RegExp _isoDateToken = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b');
  static final RegExp _dmyDateToken = RegExp(r'\b(\d{2})[/-](\d{2})[/-](\d{4})\b');
  static final RegExp _utrToken = RegExp(r'\b(\d{12})\b');
  static final RegExp _rupeeAmountToken = RegExp(
    r'(?:₹|RS\.?\s*|INR\s*)([0-9][0-9,]*(?:\.\d{1,2})?)',
    caseSensitive: false,
  );
  static final RegExp _plainAmountToken = RegExp(
    r'\b(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)\b',
  );

  /// Parses [rawText] line-by-line, ignoring blank/header rows without amounts.
  static List<ParsedBankStatementEntry> parseLines({
    required String rawText,
    required String defaultDate,
    String? defaultBankName,
  }) {
    final normalizedDefaultDate =
        UpiUtrValidator.validateSettlementDate(defaultDate);
    final cleanDefaultBank = defaultBankName?.trim().isEmpty ?? true
        ? null
        : defaultBankName!.trim();

    final lines = rawText.split(RegExp(r'\r?\n'));
    final results = <ParsedBankStatementEntry>[];

    for (var i = 0; i < lines.length; i++) {
      final rawLine = lines[i].trim();
      if (rawLine.isEmpty) continue;

      var working = rawLine;
      var date = normalizedDefaultDate;
      final isoMatch = _isoDateToken.firstMatch(working);
      if (isoMatch != null) {
        date = isoMatch.group(1)!;
        working = working.replaceFirst(isoMatch.group(0)!, ' ');
      } else {
        final dmyMatch = _dmyDateToken.firstMatch(working);
        if (dmyMatch != null) {
          final dd = dmyMatch.group(1)!;
          final mm = dmyMatch.group(2)!;
          final yyyy = dmyMatch.group(3)!;
          date = '$yyyy-$mm-$dd';
          working = working.replaceFirst(dmyMatch.group(0)!, ' ');
        }
      }

      String? utr;
      final utrMatch = _utrToken.firstMatch(working);
      if (utrMatch != null) {
        utr = utrMatch.group(1)!;
        working = working.replaceFirst(utrMatch.group(0)!, ' ');
      }

      int? amountPaise;
      final prefixedMatch = _rupeeAmountToken.firstMatch(working);
      if (prefixedMatch != null) {
        final numeric = prefixedMatch.group(1)!.replaceAll(',', '');
        amountPaise = PaiseFormatter.parseInput(numeric);
        working = working.replaceFirst(prefixedMatch.group(0)!, ' ');
      } else {
        final matches = _plainAmountToken.allMatches(working).toList();
        for (final m in matches.reversed) {
          final candidate = m.group(1)!.replaceAll(',', '');
          final parsed = PaiseFormatter.parseInput(candidate);
          if (parsed != null && parsed > 0) {
            amountPaise = parsed;
            working =
                working.replaceRange(m.start, m.end, ' ');
            break;
          }
        }
      }

      if (amountPaise == null || amountPaise <= 0) {
        // Skip header or descriptive lines with no settlement amount.
        continue;
      }

      final leftoverTokens = working
          .split(RegExp(r'[,|\t]+'))
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList(growable: false);

      final bankName = leftoverTokens.isNotEmpty
          ? leftoverTokens.first
          : cleanDefaultBank;
      final note = leftoverTokens.length > 1
          ? leftoverTokens.sublist(1).join(' | ')
          : null;

      results.add(
        ParsedBankStatementEntry(
          lineNumber: i + 1,
          settlementDate: date,
          amountPaise: amountPaise,
          bankUtr: utr,
          bankName: bankName,
          note: note,
        ),
      );
    }

    return results;
  }
}
