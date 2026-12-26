// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';

/// Builds and validates NPCI UPI Linking Specification 1.6 payment payloads (`F11`).
abstract final class UpiUriBuilder {
  static final RegExp _upiIdRegex = RegExp(
    r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9.-]{2,}$',
  );

  /// Generates an NPCI `upi://pay` URI with exact integer-paise amount and
  /// RFC 3986 percent-encoded query parameters (`%20` for spaces).
  ///
  /// Throws [ValidationFailure] if [upiId], [payeeName], or [amountPaise] is invalid.
  static String build({
    required String upiId,
    required String payeeName,
    required int amountPaise,
    String? transactionNote,
    String? transactionRef,
  }) {
    final cleanUpiId = upiId.trim();
    if (cleanUpiId.isEmpty || !_upiIdRegex.hasMatch(cleanUpiId)) {
      throw const ValidationFailure(
        'Enter a valid UPI ID (example: shopname@upi).',
      );
    }

    final cleanPayeeName = payeeName.trim();
    if (cleanPayeeName.isEmpty) {
      throw const ValidationFailure('Shop name is required for UPI payment.');
    }

    if (amountPaise <= 0) {
      throw const ValidationFailure(
        'UPI payment amount must be greater than zero.',
      );
    }

    final formattedAmount = PaiseFormatter.formatPlain(amountPaise);
    final rawNote = transactionNote?.trim() ?? '';
    final cleanNote = rawNote.isEmpty ? 'BillBench Payment' : rawNote;

    final params = <MapEntry<String, String>>[
      MapEntry<String, String>('pa', cleanUpiId),
      MapEntry<String, String>('pn', cleanPayeeName),
      MapEntry<String, String>('am', formattedAmount),
      const MapEntry<String, String>('cu', 'INR'),
      MapEntry<String, String>('tn', cleanNote),
    ];

    final cleanRef = transactionRef?.trim();
    if (cleanRef != null && cleanRef.isNotEmpty) {
      params.add(MapEntry<String, String>('tr', cleanRef));
    }

    final query = params
        .map(
          (MapEntry<String, String> entry) =>
              '${entry.key}=${Uri.encodeComponent(entry.value)}',
        )
        .join('&');

    return 'upi://pay?$query';
  }
}
