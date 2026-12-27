// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/cart_recovery_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/round_off_calculator.dart';
import 'package:billbench/features/billing/checkout_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryParkedCartStore implements ParkedCartStore {
  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async {}

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async => const <ParkedCart>[];

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {}
}

class _InMemoryTtsConfigStore extends TtsConfigStore {
  TtsConfig _config = TtsConfig.defaults();

  @override
  Future<TtsConfig> load() async => _config;

  @override
  Future<void> save(TtsConfig config) async {
    config.validate();
    _config = config;
  }
}

class _NoopTtsDriver implements CounterTtsDriver {
  @override
  Future<void> setLanguage(String localeTag) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {}

  @override
  Future<void> stop() async {}
}

void main() {
  group('RoundOffCalculator exact integer conservation', () {
    test('verifies subtotal - discount + round_off == total across all 0..99 paise residues', () {
      for (var rem = 0; rem < 100; rem++) {
        final subtotal = 4400 + rem; // ₹44.00 .. ₹44.99
        final q = RoundOffCalculator.compute(
          subtotalPaise: subtotal,
          discountPaise: 100,
          mode: RoundOffMode.nearestRupee,
        );

        expect(q.subtotalPaise - q.discountPaise + q.roundOffPaise, q.totalPaise);
        expect(q.isBalanced, isTrue);
        expect(q.totalPaise % 100, 0);

        if (rem >= 50) {
          expect(q.roundOffPaise, 100 - rem);
          expect(q.totalPaise, 4400);
        } else {
          expect(q.roundOffPaise, -rem);
          expect(q.totalPaise, 4300);
        }
      }
    });

    test('supports none, floorRupee, ceilRupee, zero net edge case & carry-bag misc charges', () {
      // Exact ₹0.00 net -> zero round-off under every mode
      for (final mode in RoundOffMode.values) {
        final zero = RoundOffCalculator.compute(
          subtotalPaise: 500,
          discountPaise: 500,
          mode: mode,
        );
        expect(zero.roundOffPaise, 0);
        expect(zero.totalPaise, 0);
      }

      // ₹44.49 - ₹1.00 + ₹5.00 carry bag = ₹48.49
      final nearest = RoundOffCalculator.compute(
        subtotalPaise: 4449,
        discountPaise: 100,
        miscChargesPaise: 500,
        miscChargeLabel: 'Large Bag ₹5',
        mode: RoundOffMode.nearestRupee,
      );
      expect(nearest.netBeforeRoundOffPaise, 4849);
      expect(nearest.roundOffPaise, -49);
      expect(nearest.totalPaise, 4800);
      expect(RoundOffCalculator.formatSignedPaise(nearest.roundOffPaise), '-₹0.49');

      final floored = RoundOffCalculator.compute(
        subtotalPaise: 4499,
        mode: RoundOffMode.floorRupee,
      );
      expect(floored.roundOffPaise, -99);
      expect(floored.totalPaise, 4400);

      final ceiled = RoundOffCalculator.compute(
        subtotalPaise: 4401,
        mode: RoundOffMode.ceilRupee,
      );
      expect(ceiled.roundOffPaise, 99);
      expect(ceiled.totalPaise, 4500);
      expect(RoundOffCalculator.formatSignedPaise(ceiled.roundOffPaise), '+₹0.99');

      final exactNone = RoundOffCalculator.compute(
        subtotalPaise: 4437,
        discountPaise: 37,
        miscChargesPaise: 200,
        mode: RoundOffMode.none,
      );
      expect(exactNone.roundOffPaise, 0);
      expect(exactNone.totalPaise, 4600);
    });

    test('summarizeLedger reconciles positive/negative coin drift and misc charges excluding cancelled bills', () {
      final summary = RoundOffCalculator.summarizeLedger(
        const <RoundOffLedgerEntry>[
          RoundOffLedgerEntry(
            billId: 1,
            subtotalPaise: 4450,
            discountPaise: 0,
            miscChargesPaise: 200,
            roundOffPaise: 50,
            totalPaise: 4700,
          ),
          RoundOffLedgerEntry(
            billId: 2,
            subtotalPaise: 3325,
            discountPaise: 100,
            miscChargesPaise: 500,
            roundOffPaise: -25,
            totalPaise: 3700,
          ),
          RoundOffLedgerEntry(
            billId: 3,
            subtotalPaise: 1040,
            discountPaise: 0,
            miscChargesPaise: 0,
            roundOffPaise: -40,
            totalPaise: 1000,
            isCancelled: true,
          ),
        ],
      );

      expect(summary.finalizedBillCount, 2);
      expect(summary.roundedBillCount, 2);
      expect(summary.positiveRoundOffPaise, 50);
      expect(summary.negativeRoundOffPaise, 25);
      expect(summary.totalRoundOffPaise, 25);
      expect(summary.totalMiscChargesPaise, 700);
    });

    test('rejects negative misc charge, out-of-range round-off & broken ledger conservation', () {
      expect(
        () => RoundOffCalculator.compute(
          subtotalPaise: 1000,
          miscChargesPaise: -10,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => computeBillTotals(
          const <CartLine>[
            CartLine(
              productId: 1,
              nameSnapshot: 'Sugar',
              unit: ProductUnit.piece,
              unitPricePaise: 1000,
              qty: 1,
            ),
          ],
          0,
          roundOffPaise: 150,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => RoundOffCalculator.summarizeLedger(
          const <RoundOffLedgerEntry>[
            RoundOffLedgerEntry(
              billId: 99,
              subtotalPaise: 1000,
              discountPaise: 0,
              miscChargesPaise: 0,
              roundOffPaise: 50,
              totalPaise: 999,
            ),
          ],
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 118 Drift persistence & CheckoutScreen E2E flow', () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;
    late BillRepository billRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      );
      await shopRepo.saveInitialSetup(
        name: 'Sharma Kirana Store',
        upiId: 'sharma@upi',
        language: 'en',
        pin: '1234',
      );
      productRepo = ProductRepository(db: db, clock: clock);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    test('BillRepository persists roundOffPaise, miscChargesPaise & reconciles ledger summary', () async {
      final tea = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Assam Tea',
          unit: ProductUnit.kg,
          pricePaise: 4435,
          stockQty: 10000,
        ),
      );
      // 1000 g @ ₹44.35 -> subtotal 4435 + ₹5 bag (500) = 4935 -> round -35 -> total 4900
      final q = RoundOffCalculator.compute(
        subtotalPaise: 4435,
        miscChargesPaise: 500,
        miscChargeLabel: 'Large Bag ₹5',
        mode: RoundOffMode.nearestRupee,
      );
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: tea.id,
              nameSnapshot: tea.name,
              unit: ProductUnit.kg,
              unitPricePaise: 4435,
              qty: 1000,
            ),
          ],
          discountPaise: q.discountPaise,
          miscChargesPaise: q.miscChargesPaise,
          miscChargeLabel: q.miscChargeLabel,
          roundOffPaise: q.roundOffPaise,
          cashPaise: q.totalPaise,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      expect(saved.bill.subtotalPaise, 4435);
      expect(saved.bill.miscChargesPaise, 500);
      expect(saved.bill.miscChargeLabel, 'Large Bag ₹5');
      expect(saved.bill.roundOffPaise, -35);
      expect(saved.bill.totalPaise, 4900);

      final summary = await billRepo.loadRoundOffSummary();
      expect(summary.finalizedBillCount, 1);
      expect(summary.totalRoundOffPaise, -35);
      expect(summary.totalMiscChargesPaise, 500);

      // Save a second bill with +50 round-off + ₹2 Small Bag, then cancel first bill
      final bill2 = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: tea.id,
              nameSnapshot: tea.name,
              unit: ProductUnit.piece,
              unitPricePaise: 1050,
              qty: 1,
            ),
          ],
          discountPaise: 0,
          miscChargesPaise: 200,
          miscChargeLabel: 'Small Bag ₹2',
          roundOffPaise: 50,
          cashPaise: 1300,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      expect(bill2.bill.roundOffPaise, 50);

      await billRepo.cancelBill(billId: saved.bill.id, pin: '1234');
      final afterCancel = await billRepo.loadRoundOffSummary();
      expect(afterCancel.finalizedBillCount, 1);
      expect(afterCancel.totalRoundOffPaise, 50);
      expect(afterCancel.totalMiscChargesPaise, 200);
    });

    test('rejects broken split tender when round-off or carry-bag mismatch tender sum', () async {
      final tea = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Green Tea',
          unit: ProductUnit.piece,
          pricePaise: 1040,
          stockQty: 10,
        ),
      );

      // Subtotal 1040 + bag 200 - roundOff 40 = 1200 total, but cash is only 1040
      await expectLater(
        () => billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: tea.id,
                nameSnapshot: tea.name,
                unit: ProductUnit.piece,
                unitPricePaise: 1040,
                qty: 1,
              ),
            ],
            discountPaise: 0,
            miscChargesPaise: 200,
            roundOffPaise: -40,
            cashPaise: 1040,
            upiPaise: 0,
            khataPaise: 0,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    testWidgets('CheckoutScreen applies carry-bag preset + nearest-rupee round-off cleanly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final item = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Refined Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4460,
          stockQty: 20000,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopConfiguredProvider.overrideWithValue(true),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
            cartRecoveryRepositoryProvider.overrideWithValue(
              CartRecoveryRepository(db: db, clock: clock),
            ),
            ttsConfigStoreProvider.overrideWithValue(_InMemoryTtsConfigStore()),
            counterTtsServiceProvider.overrideWithValue(
              CounterTtsService(driver: _NoopTtsDriver(), isEnabled: () => false),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const CheckoutScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CheckoutScreen)),
      );
      container.read(cartProvider.notifier).addManualProduct(item, qty: 1000);
      await tester.pumpAndSettle();

      // Add Large Bag ₹5 -> subtotal 4460 + 500 = 4960
      final bagPreset = find.byKey(
        const ValueKey<String>('checkout_bag_preset_bag_large'),
      );
      await tester.ensureVisible(bagPreset);
      await tester.pumpAndSettle();
      await tester.tap(bagPreset);
      await tester.pumpAndSettle();
      expect(find.text('₹49.60'), findsWidgets);

      // Enable Nearest-₹ Round-Off -> 4960 + 40 = ₹50.00
      final roundOffSwitch = find.byKey(
        const ValueKey<String>('checkout_round_off_switch'),
      );
      await tester.ensureVisible(roundOffSwitch);
      await tester.pumpAndSettle();
      await tester.tap(roundOffSwitch);
      await tester.pumpAndSettle();
      expect(find.text('Delta: +₹0.40'), findsOneWidget);
      expect(find.text('₹50.00'), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_complete_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BillDetailScreen), findsOneWidget);
      expect(find.text('Large Bag ₹5'), findsOneWidget);
      expect(find.text('+₹0.40'), findsOneWidget);

      final bill = await db.select(db.bills).getSingle();
      expect(bill.subtotalPaise, 4460);
      expect(bill.miscChargesPaise, 500);
      expect(bill.roundOffPaise, 40);
      expect(bill.totalPaise, 5000);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
