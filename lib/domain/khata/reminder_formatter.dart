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

/// Escalation tone for polite recovery reminders (`Phase 166`).
enum ReminderTone {
  gentle,
  overdue,
  urgent,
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

/// Pure Khata payment reminder text and WhatsApp/SMS/UPI link builder (`Phase 76`, `Phase 166`).
abstract final class ReminderFormatter {
  static final RegExp _nonDigits = RegExp(r'[^0-9]');

  /// Resolves [ReminderTone] from [daysPastDue] when not specified explicitly.
  static ReminderTone inferTone(int? daysPastDue) {
    if (daysPastDue == null || daysPastDue <= 7) return ReminderTone.gentle;
    if (daysPastDue <= 30) return ReminderTone.overdue;
    return ReminderTone.urgent;
  }

  /// Formats a polite Hindi or English reminder containing exact `₹` balance,
  /// optional overdue days context (`Phase 166`), and an optional RFC-3986
  /// encoded `upi://pay` deep link.
  static ReminderPayload build({
    required String customerName,
    required String shopName,
    required int duePaise,
    required ReminderLanguage language,
    String? customerPhone,
    String? shopUpiId,
    int? daysPastDue,
    ReminderTone? tone,
  }) {
    if (duePaise <= 0) {
      throw const ValidationFailure(
        'Payment reminder requires a positive balance due.',
      );
    }

    final cleanCustomer = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final cleanShop = shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim();
    final dueFormatted = PaiseFormatter.format(duePaise);
    final effectiveDays = (daysPastDue != null && daysPastDue > 0) ? daysPastDue : null;
    final resolvedTone = tone ?? inferTone(effectiveDays);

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
      if (effectiveDays == null) {
        buffer.writeln(
          '$cleanShop पर आपका कुल बकाया खाता राशि $dueFormatted है।',
        );
      } else {
        final suffix = resolvedTone == ReminderTone.urgent
            ? 'कृपया शीघ्र भुगतान करने की कृपा करें।'
            : 'कृपया अपनी सुविधा अनुसार भुगतान करें।';
        buffer.writeln(
          '$cleanShop पर आपका $dueFormatted खाता बकाया पिछले $effectiveDays दिनों से लंबित है। $suffix',
        );
      }
      if (upiUri != null) {
        buffer.writeln('सीधे UPI से भुगतान करें: $upiUri');
      }
      buffer.write('धन्यवाद — $cleanShop');
    } else {
      buffer.writeln('Namaste $cleanCustomer,');
      if (effectiveDays == null) {
        buffer.writeln(
          'Gentle reminder from $cleanShop: your pending Khata balance is $dueFormatted.',
        );
      } else {
        final prefix = resolvedTone == ReminderTone.urgent
            ? 'Priority recovery reminder'
            : 'Friendly overdue reminder';
        buffer.writeln(
          '$prefix from $cleanShop: your Khata balance of $dueFormatted has been pending for $effectiveDays days. Kindly clear at your earliest convenience.',
        );
      }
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
