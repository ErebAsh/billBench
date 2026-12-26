// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Redacts customer PII, UPI identifiers, phone numbers, and secrets before
/// diagnostic logs are written to device storage (SECURITY.md §4.4).
abstract final class PiiScrubber {
  static final RegExp _upiQueryParamPattern = RegExp(
    r'([?&](?:pa|pn|tn|tr)=)([^&\s]+)',
    caseSensitive: false,
  );
  static final RegExp _vpaOrEmailPattern = RegExp(
    r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+',
  );
  static final RegExp _indianPhonePattern = RegExp(
    r'(?:\+91[\s-]?)?\b[6-9]\d{9}\b',
  );
  static final RegExp _longDigitsPattern = RegExp(r'\b\d{10,13}\b');
  static final RegExp _secretPairPattern = RegExp(
    r'\b(pin|pin_hash|password|passphrase|secret)\s*([:=])\s*\S+',
    caseSensitive: false,
  );

  /// Scrubs [message] and returns a safe diagnostic string.
  static String scrub(
    String message, {
    Iterable<String> knownSensitiveValues = const <String>[],
  }) {
    var result = message;

    // Replace longest known values first so partial names don't fragment full names.
    final sorted = knownSensitiveValues
        .map((String v) => v.trim())
        .where((String v) => v.length >= 3)
        .toSet()
        .toList()
      ..sort((String a, String b) => b.length.compareTo(a.length));

    for (final value in sorted) {
      result = result.replaceAll(
        RegExp(RegExp.escape(value), caseSensitive: false),
        '[REDACTED]',
      );
    }

    result = result.replaceAllMapped(
      _upiQueryParamPattern,
      (Match m) => '${m.group(1)}[REDACTED]',
    );
    result = result.replaceAll(_vpaOrEmailPattern, '[VPA]');
    result = result.replaceAll(_indianPhonePattern, '[PHONE]');
    result = result.replaceAll(_longDigitsPattern, '[PHONE]');
    result = result.replaceAllMapped(
      _secretPairPattern,
      (Match m) => '${m.group(1)}${m.group(2)}[SECRET]',
    );

    return result;
  }
}
