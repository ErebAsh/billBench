// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/billing/widgets/upi_qr_dialog.dart';
import 'package:billbench/features/reports/upi_reconciliation_screen.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'UpiQrDialog captures optional 12-digit UTR and UpiReconciliationScreen matches bank entry to 0 variance',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 31, 14, 0));

      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      ).saveInitialSetup(
        name: 'Ganesh Store',
        language: 'en',
        pin: '1234',
        upiId: 'ganesh@upi',
      );

      final product = await ProductRepository(db: db, clock: clock).upsertProduct(
        const ProductUpsertInput(
          name: 'Tea Pack',
          unit: ProductUnit.piece,
          pricePaise: 12000, // ₹120.00
          stockQty: 15,
        ),
      );

      // 1) Verify showUpiQrCaptureDialog validates & returns entered 12-digit UTR.
      UpiQrConfirmationResult? capturedResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) {
                return ElevatedButton(
                  onPressed: () async {
                    capturedResult = await showUpiQrCaptureDialog(
                      ctx,
                      upiId: 'ganesh@upi',
                      shopName: 'Ganesh Store',
                      upiPaise: 12000,
                      transactionNote: 'Tea Bill',
                    );
                  },
                  child: const Text('Open UPI'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open UPI'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('upi_qr_utr_input')),
        '445566778899',
      );
      await tester.tap(find.byKey(const ValueKey<String>('upi_qr_confirm_btn')));
      await tester.pumpAndSettle();

      expect(capturedResult?.confirmed, isTrue);
      expect(capturedResult?.utrCode, '445566778899');

      // 2) Persist a finalized UPI bill without UTR and reconcile via UI.
      await BillRepository(db: db, clock: clock).saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: product.id,
              nameSnapshot: product.name,
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: product.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 12000,
          khataPaise: 0,
        ),
      );

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UpiReconciliationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('upi_summary_card')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('upi_receipt_card_1')),
          matching: find.text('Missing UTR'),
        ),
        findsOneWidget,
      );

      // Add missing 12-digit UTR to receipt #1 via dialog.
      final editUtrBtn = find.byKey(const ValueKey<String>('edit_utr_btn_1'));
      await tester.ensureVisible(editUtrBtn);
      await tester.pumpAndSettle();
      await tester.tap(editUtrBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('edit_utr_code_input')),
        '778899001122',
      );
      await tester.tap(find.byKey(const ValueKey<String>('save_utr_btn')));
      await tester.pumpAndSettle();

      expect(find.text('UTR 778899001122'), findsOneWidget);

      // Add matching bank settlement entry -> auto-matches exact UTR!
      final addBankBtn = find.byKey(
        const ValueKey<String>('upi_add_bank_entry_btn'),
      );
      await tester.ensureVisible(addBankBtn);
      await tester.pumpAndSettle();
      await tester.tap(addBankBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('bank_settlement_amount_input')),
        '120.00',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('bank_settlement_utr_input')),
        '778899001122',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('save_bank_settlement_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('UPI Book 100% Settled'), findsOneWidget);

      final summary =
          await UpiReconciliationRepository(db: db, clock: clock)
              .loadReconciliation(
        ReportDateRange(
          startDate: DateTime.utc(2026, 12, 31),
          endDateInclusive: DateTime.utc(2026, 12, 31),
        ),
      );
      expect(summary.isBalanced, isTrue);
      expect(summary.conservationVariancePaise, 0);
    },
  );
}
