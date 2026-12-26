// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';

/// Output language for customer Khata payment reminders (`Phase 76`).
enum ReminderLanguage {
  english,
  hindi,
}

/// Target delivery action explicitly tapped by the shopkeeper.
enum ReminderChannel {
  whatsapp,
  sms,
  shareSheet,
}

/// Immutable reminder message + deep links built strictly from integer paise.
class ReminderPayload {
  const ReminderPayload({
    required this.messageText,
    this.upiUri,
    this.whatsappUri,
    this.smsUri,
  });

  final String messageText;
  final String? upiUri;
  final Uri? whatsappUri;
  final Uri? smsUri;
}

/// Pure Khata payment reminder text and WhatsApp/SMS/UPI link builder (`Phase 76`).
abstract final class ReminderFormatter {
  static final RegExp _nonDigits = RegExp(r'[^0-9]');

  /// Formats a polite Hindi or English reminder containing exact `₹` balance and
  /// an optional RFC-3986 encoded `upi://pay` deep link.
  static ReminderPayload build({
    required String customerName,
    required String shopName,
    required int duePaise,
    required ReminderLanguage language,
    String? customerPhone,
    String? shopUpiId,
  }) {
    if (duePaise <= 0) {
      throw const ValidationFailure(
        'Payment reminder requires a positive balance due.',
      );
    }

    final cleanCustomer = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final cleanShop = shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim();
    final dueFormatted = PaiseFormatter.format(duePaise);

    String? upiUri;
    final cleanUpi = shopUpiId?.trim();
    if (cleanUpi != null && cleanUpi.isNotEmpty) {
      upiUri = UpiUriBuilder.build(
        upiId: cleanUpi,
        payeeName: cleanShop,
        amountPaise: duePaise,
        transactionNote: 'Khata payment - $cleanShop',
      );
    }

    final buffer = StringBuffer();
    if (language == ReminderLanguage.hindi) {
      buffer.writeln('नमस्ते $cleanCustomer जी,');
      buffer.writeln(
        '$cleanShop पर आपका कुल बकाया खाता राशि $dueFormatted है।',
      );
      if (upiUri != null) {
        buffer.writeln('सीधे UPI से भुगतान करें: $upiUri');
      }
      buffer.write('धन्यवाद — $cleanShop');
    } else {
      buffer.writeln('Namaste $cleanCustomer,');
      buffer.writeln(
        'Gentle reminder from $cleanShop: your pending Khata balance is $dueFormatted.',
      );
      if (upiUri != null) {
        buffer.writeln('Pay directly via UPI: $upiUri');
      }
      buffer.write('Thank you — $cleanShop');
    }

    final messageText = buffer.toString();
    final normalizedPhone = normalizePhoneForIntent(customerPhone);
    final encodedBody = Uri.encodeComponent(messageText);

    final whatsappUri = normalizedPhone == null
        ? Uri.parse('https://wa.me/?text=$encodedBody')
        : Uri.parse('https://wa.me/$normalizedPhone?text=$encodedBody');

    final smsUri = normalizedPhone == null
        ? Uri.parse('sms:?body=$encodedBody')
        : Uri.parse('sms:+$normalizedPhone?body=$encodedBody');

    return ReminderPayload(
      messageText: messageText,
      upiUri: upiUri,
      whatsappUri: whatsappUri,
      smsUri: smsUri,
    );
  }

  /// Normalizes a phone string into E.164 digits (`91XXXXXXXXXX`) when valid.
  static String? normalizePhoneForIntent(String? rawPhone) {
    final trimmed = rawPhone?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final digits = trimmed.replaceAll(_nonDigits, '');
    if (digits.length == 10) {
      return '91$digits';
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      return digits;
    }
    if (digits.length >= 11 && digits.length <= 15) {
      return digits;
    }
    return null;
  }
}
