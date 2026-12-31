// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/preorder_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/preorder_queue_screen.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'PreorderQueueScreen parses morning list, packs lines with zero stock deduction, resolves unmapped items, and deducts stock only upon finalized checkout',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 31, 8, 30));

      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      ).saveInitialSetup(name: 'Morning Mart', language: 'en', pin: '1234');

      final productRepo = ProductRepository(db: db, clock: clock);
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4800, // ₹48/kg
          stockQty: 10000, // 10 kg
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500, // ₹35/pc
          stockQty: 20,
        ),
      );

      final customer = await CustomerRepository(db: db).createCustomer(
        name: 'Sharma Flat 204',
        phone: '9876543210',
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
            shopConfiguredProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const PreorderQueueScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open intake sheet & paste morning WhatsApp list with 1 matched + 1 unresolved item.
      await tester.tap(
        find.byKey(const ValueKey<String>('preorder_new_intake_btn')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('preorder_customer_name_input')),
        customer.name,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('preorder_delivery_note_input')),
        'Gate 2 before 9 AM',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('preorder_raw_list_input')),
        '1. 2 kg Sugar\n2. 2 pkt Masala',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('preorder_parse_preview_text')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('preorder_save_intake_btn')),
      );
      await tester.pumpAndSettle();

      final preorderRepo = PreorderRepository(db: db, clock: clock);
      final orders = await preorderRepo.listPreorders();
      expect(orders, hasLength(1));
      final order = orders.single;
      expect(order.header.orderNo, 'PO-1001');
      expect(order.lines, hasLength(2));
      expect(order.matchedCount, 1);
      expect(order.unresolvedCount, 1);

      // Invariant: zero stock deduction or bill creation during intake.
      expect((await productRepo.getById(sugar.id))!.stockQty, 10000);
      expect((await productRepo.getById(soap.id))!.stockQty, 20);
      expect(await db.select(db.bills).get(), isEmpty);

      // 2. Pack first line, then resolve second line to Dettol Soap (qty 2) and pack it.
      final firstLine = order.lines[0];
      final secondLine = order.lines[1];

      await tester.tap(
        find.byKey(ValueKey<String>('preorder_line_pack_${firstLine.id}')),
      );
      await tester.pumpAndSettle();

      var detail = (await preorderRepo.getPreorderDetail(order.header.id))!;
      expect(detail.status, PreorderStatus.packing);
      expect(detail.packedCount, 1);

      // Resolve unmapped line via UI dialog.
      final resolveBtn = find.byKey(
        ValueKey<String>('preorder_line_resolve_${secondLine.id}'),
      );
      await tester.ensureVisible(resolveBtn);
      await tester.pumpAndSettle();
      await tester.tap(resolveBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          const ValueKey<String>('preorder_resolve_product_dropdown'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Dettol Soap').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('preorder_resolve_qty_input')),
        '2',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('preorder_resolve_save_btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(ValueKey<String>('preorder_line_pack_${secondLine.id}')),
      );
      await tester.pumpAndSettle();

      detail = (await preorderRepo.getPreorderDetail(order.header.id))!;
      expect(detail.status, PreorderStatus.ready);
      expect(detail.packedCount, 2);

      // Stock MUST still be untouched before finalized checkout!
      expect((await productRepo.getById(sugar.id))!.stockQty, 10000);
      expect((await productRepo.getById(soap.id))!.stockQty, 20);
      expect(await db.select(db.bills).get(), isEmpty);

      // 3. Convert to CheckoutScreen and finalize bill -> stock deducts atomically!
      await tester.tap(
        find.byKey(ValueKey<String>('preorder_convert_btn_${order.header.id}')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
        findsOneWidget,
      );
      // Total = 2kg * ₹48 + 2 * ₹35 = ₹96 + ₹70 = ₹166 (16600 paise)
      expect(find.textContaining('₹166.00'), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.pumpAndSettle();

      final bills = await db.select(db.bills).get();
      expect(bills, hasLength(1));
      expect(bills.single.totalPaise, 16600);

      // Stock deducted cleanly only after checkout finalized.
      expect((await productRepo.getById(sugar.id))!.stockQty, 8000);
      expect((await productRepo.getById(soap.id))!.stockQty, 18);

      final conservation =
          await BatchRepository(db: db, clock: clock).verifyAllInventoryConservation();
      expect(conservation.isConserved, isTrue);

      final converted = (await preorderRepo.getPreorderDetail(order.header.id))!;
      expect(converted.status, PreorderStatus.converted);
      expect(converted.header.convertedBillId, bills.single.id);
    },
  );
}
