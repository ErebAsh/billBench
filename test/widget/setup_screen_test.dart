// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'SetupScreen validates fields, persists shop id = 1 with hashed PIN, and routes to Home',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pinHasherProvider.overrideWithValue(PinHasher(iterations: 1000)),
            pinVerifierProvider.overrideWith(
              (Ref ref) => (String pin) =>
                  ref.read(shopRepositoryProvider).verifyPin(pin),
            ),
          ],
          child: const BillBenchApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Ergonomic touch targets >= 48 dp on language selector & CTA.
      for (final keyId in <String>[
        'setup_lang_en',
        'setup_lang_hi',
        'setup_save_btn',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Empty submit displays validation feedback and keeps DB unconfigured.
      await tester.tap(find.byKey(const ValueKey<String>('setup_save_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Shop name is required.'), findsOneWidget);

      // Invalid UPI + mismatched PINs fail validation cleanly.
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_name_field')),
        'Sharma Kirana Store',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_upi_field')),
        'bad-upi',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_pin_field')),
        '2580',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_confirm_pin_field')),
        '1111',
      );
      await tester.tap(find.byKey(const ValueKey<String>('setup_save_btn')));
      await tester.pumpAndSettle();

      expect(
        find.text('Enter a valid UPI ID (example: shopname@upi).'),
        findsOneWidget,
      );
      expect(find.text('PINs do not match.'), findsOneWidget);
      expect(await db.select(db.shops).get(), isEmpty);

      // Fill valid profile, switch language to Hindi, and save.
      await tester.tap(find.byKey(const ValueKey<String>('setup_lang_hi')));
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_phone_field')),
        '9876543210',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_address_field')),
        'Main Market, Ward 4',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_upi_field')),
        'sharma.kirana@upi',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('setup_confirm_pin_field')),
        '2580',
      );
      await tester.tap(find.byKey(const ValueKey<String>('setup_save_btn')));
      await tester.pumpAndSettle();

      // Routes cleanly to Home without first-run guard redirecting back.
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('BillBench Setup'), findsNothing);

      // Verifies persisted singleton SQLite row + slow salted PIN digest.
      final savedRow = await db.select(db.shops).getSingle();
      expect(savedRow.id, 1);
      expect(savedRow.name, 'Sharma Kirana Store');
      expect(savedRow.language, 'hi');
      expect(savedRow.phone, '9876543210');
      expect(savedRow.address, 'Main Market, Ward 4');
      expect(savedRow.upiId, 'sharma.kirana@upi');
      expect(savedRow.pinHash, isNotNull);
      expect(savedRow.pinHash, isNot('2580'));

      final repo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      );
      expect(await repo.verifyPin('2580'), isTrue);
      expect(await repo.verifyPin('1111'), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );
}
