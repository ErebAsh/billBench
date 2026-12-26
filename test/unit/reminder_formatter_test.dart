// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:billbench/features/khata/widgets/reminder_preview_sheet.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds Hindi & English reminders with RFC-3986 upi://pay link and normalized phone URIs', () {
    final en = ReminderFormatter.build(
      customerName: 'Asha Devi',
      shopName: 'Sharma Kirana',
      duePaise: 12550,
      language: ReminderLanguage.english,
      customerPhone: '+91 98765 43210',
      shopUpiId: 'sharma@upi',
    );

    expect(en.messageText, contains('Namaste Asha Devi'));
    expect(en.messageText, contains('₹125.50'));
    expect(en.upiUri, startsWith('upi://pay?'));
    expect(en.upiUri, contains('pa=sharma%40upi'));
    expect(en.upiUri, contains('am=125.50'));
    expect(en.whatsappUri.toString(), startsWith('https://wa.me/919876543210?text='));
    expect(en.smsUri.toString(), startsWith('sms:+919876543210?body='));

    final hi = ReminderFormatter.build(
      customerName: 'रमेश',
      shopName: 'शर्मा किराना',
      duePaise: 50000,
      language: ReminderLanguage.hindi,
      customerPhone: '9811122233',
    );
    expect(hi.messageText, contains('नमस्ते रमेश जी'));
    expect(hi.messageText, contains('₹500.00'));
    expect(hi.upiUri, isNull);
    expect(hi.whatsappUri.toString(), startsWith('https://wa.me/919811122233?text='));

    expect(
      () => ReminderFormatter.build(
        customerName: 'Zero',
        shopName: 'Shop',
        duePaise: 0,
        language: ReminderLanguage.english,
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  testWidgets('ReminderPreviewSheet toggles language and triggers WhatsApp intent only on explicit tap', (
    WidgetTester tester,
  ) async {
    Uri? launchedUri;
    ReminderChannel? launchedChannel;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          khataReminderIntentProvider.overrideWithValue((
            Uri uri,
            ReminderPayload _,
            ReminderChannel channel,
          ) async {
            launchedUri = uri;
            launchedChannel = channel;
          }),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReminderPreviewSheet(
              customerName: 'Ramesh',
              shopName: 'Gupta Kirana',
              duePaise: 24500,
              initialLanguage: ReminderLanguage.english,
              customerPhone: '9876501234',
              shopUpiId: 'gupta@upi',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(launchedUri, isNull);
    expect(find.textContaining('₹245.00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('reminder_lang_hi')));
    await tester.pumpAndSettle();
    expect(find.textContaining('नमस्ते Ramesh जी'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('reminder_send_whatsapp_btn')),
    );
    await tester.pumpAndSettle();

    expect(launchedChannel, ReminderChannel.whatsapp);
    expect(launchedUri.toString(), startsWith('https://wa.me/919876501234?text='));
  });
}
