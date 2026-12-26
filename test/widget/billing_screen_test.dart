// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/widgets/scanner_viewport.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryParkedCartStore implements ParkedCartStore {
  final List<ParkedCart> _carts = <ParkedCart>[];

  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {
    cart.validate();
    _carts.removeWhere((ParkedCart item) => item.id == cart.id);
    _carts.insert(0, cart);
  }

  @override
  Future<List<ParkedCart>> listParkedCarts() async =>
      List<ParkedCart>.unmodifiable(_carts);

  @override
  Future<ParkedCart?> getParkedCart(String id) async {
    for (final cart in _carts) {
      if (cart.id == id) return cart;
    }
    return null;
  }

  @override
  Future<bool> removeParkedCart(String id) async {
    final before = _carts.length;
    _carts.removeWhere((ParkedCart item) => item.id == id);
    return _carts.length < before;
  }

  @override
  Future<void> clearParkedCarts() async {
    _carts.clear();
  }
}

class _FakeScannerHardware implements ScannerHardwareController {
  @override
  bool get isTorchEnabled => false;

  @override
  Future<void> start() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> toggleTorch() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late LabelRepository labelRepo;
  late _InMemoryParkedCartStore parkedStore;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    productRepo = ProductRepository(db: db);
    labelRepo = LabelRepository(db: db);
    parkedStore = _InMemoryParkedCartStore();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> openBilling(
    WidgetTester tester, {
    BarcodeScannerService? scannerService,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(
            FixedClock(DateTime.utc(2026, 12, 10, 12, 0)),
          ),
          shopConfiguredProvider.overrideWithValue(true),
          parkedCartStoreProvider.overrideWithValue(parkedStore),
        ],
        child: MaterialApp(
          navigatorKey: navKey,
          theme: AppTheme.light,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: BillingScreen(
            scannerService: scannerService,
            scannerPreviewBuilder: scannerService == null
                ? null
                : (BuildContext _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'F8: unlabelled loose item entry takes <= 3 taps and updates total immediately',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 5000,
        ),
      );

      await openBilling(tester);

      // Verify >= 48 dp touch targets on counter action strip and bottom CTA.
      for (final keyName in const <String>[
        'billing_hold_btn',
        'billing_scan_toggle_btn',
        'billing_mic_btn',
        'billing_search_btn',
        'billing_checkout_btn',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey<String>(keyName))).height,
          greaterThanOrEqualTo(AppTokens.minTouchTarget),
        );
      }

      // Tap 1: tap Sugar quick-item chip.
      await tester.tap(
        find.byKey(ValueKey<String>('quick_item_chip_${sugar.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('quick_item_sheet')),
        findsOneWidget,
      );

      // Tap 2: tap 500 g preset -> added immediately in 2 taps total (`<= 3`).
      await tester.tap(
        find.byKey(const ValueKey<String>('quick_preset_qty_500')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('quick_item_sheet')),
        findsNothing,
      );
      expect(find.text('500 g'), findsOneWidget);
      expect(find.text('TOTAL ₹22.00'), findsOneWidget);

      // Tap 1 + Tap 2: add ₹20 budget Sugar -> 455 g locked at ₹20.00 -> total ₹42.00.
      await tester.tap(
        find.byKey(ValueKey<String>('quick_item_chip_${sugar.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('quick_preset_budget_20')),
      );
      await tester.pumpAndSettle();

      expect(find.text('₹ Budget'), findsOneWidget);
      expect(find.text('TOTAL ₹42.00'), findsOneWidget);
    },
  );

  testWidgets(
    'BillingScreen supports ProductSearchSheet, stepper, Hold/Resume sheet, and collapsible scanner (T3/T4/T5)',
    (WidgetTester tester) async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          barcode: '8901396001001',
          stockQty: 1,
        ),
      );
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 5000,
        ),
      );
      final sl1 = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 500,
        pricePaise: 2200,
        copyCount: 1,
      ))
          .single;

      final scannerService = BarcodeScannerService(
        hardware: _FakeScannerHardware(),
      );
      addTearDown(scannerService.disposeService);

      await openBilling(tester, scannerService: scannerService);

      // Search modal -> select Dettol Soap -> 2 pc preset (3 taps total).
      await tester.tap(find.byKey(const ValueKey<String>('billing_search_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('billing_search_input')),
        'Dettol',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('search_result_product_${soap.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('quick_preset_qty_2')),
      );
      await tester.pumpAndSettle();

      expect(find.text('TOTAL ₹70.00'), findsOneWidget);
      expect(find.text('Low Stock'), findsOneWidget);

      // Inline increment stepper -> 3 pc (₹105.00), then Hold bill.
      await tester.tap(find.byKey(const ValueKey<String>('cart_line_inc_0')));
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹105.00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('billing_hold_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Bill cart is empty'), findsOneWidget);
      expect(find.text('Hold (1)'), findsOneWidget);

      // Expand scanner and test repeat packed scan (T3), duplicate SL rejection (T4), unknown barcode (T5).
      await tester.tap(
        find.byKey(const ValueKey<String>('billing_scan_toggle_btn')),
      );
      await tester.pumpAndSettle();
      final viewport =
          tester.widget<ScannerViewport>(find.byType(ScannerViewport));

      viewport.onBarcodeDetected('8901396001001');
      await tester.pumpAndSettle();
      viewport.onBarcodeDetected('8901396001001');
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹70.00'), findsOneWidget);

      viewport.onBarcodeDetected(sl1.code);
      await tester.pumpAndSettle();
      viewport.onBarcodeDetected(sl1.code);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('billing_error_banner')),
        findsOneWidget,
      );

      viewport.onBarcodeDetected('8909999999999');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('billing_unknown_add_product_btn')),
        findsOneWidget,
      );

      // Open Held bills sheet and resume the parked ₹105.00 bill (auto-parking current).
      await tester.tap(
        find.byKey(const ValueKey<String>('billing_held_list_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('parked_carts_sheet')),
        findsOneWidget,
      );
      await tester.tap(find.text('Resume Bill').first);
      await tester.pumpAndSettle();

      expect(find.text('TOTAL ₹105.00'), findsOneWidget);
    },
  );
}
