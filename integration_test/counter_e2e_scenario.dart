// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/database_executor_factory.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/settings/backup_settings_screen.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection, QueryExecutor;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _TestFileExecutorFactory implements SqliteExecutorFactory {
  const _TestFileExecutorFactory(this.dbFile);

  final File dbFile;

  @override
  QueryExecutor openExecutor({String databaseName = defaultDatabaseName}) {
    return DatabaseConnection(
      NativeDatabase(dbFile),
      closeStreamsSynchronously: true,
    );
  }
}

class _InMemoryKeyValueStorage implements SecureKeyValueStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<bool> containsKey(String key) async => _store.containsKey(key);

  @override
  Future<void> delete(String key) async => _store.remove(key);

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;
}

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

class _StubSpeechEngine implements SpeechEngineDriver {
  @override
  String get engineLabel => 'Stub On-Device Speech';

  @override
  bool get isOnlineFallback => false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {}

  @override
  Future<String> stopListening() async => '';

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

Future<T> _runIo<T>(WidgetTester tester, Future<T> Function() action) async {
  final result = await tester.runAsync(action);
  return result as T;
}

Future<void> _settleIo(
  WidgetTester tester, {
  bool Function()? until,
  int maxAttempts = 60,
}) async {
  final attempts = until == null ? 6 : maxAttempts;
  for (var i = 0; i < attempts; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (until != null && until()) {
      break;
    }
  }
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _tapPinUnlock(WidgetTester tester, String pin) async {
  for (final digit in pin.split('')) {
    await tester.tap(find.byKey(ValueKey<String>('pin_key_$digit')));
  }
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('pin_unlock_btn')).evaluate().isEmpty,
  );
}

/// Shared end-to-end counter scenario executed by both `integration_test/`
/// (on-device/emulator) and headless widget CI (`test/widget/counter_e2e_flow_test.dart`).
Future<void> runCounterE2eScenario(WidgetTester tester) async {
  final tempRoot =
      await _runIo(tester, () => Directory.systemTemp.createTemp('billbench_e2e_'));
  final dbFile = File(p.join(tempRoot.path, 'billbench.sqlite'));
  final backupDir = Directory(p.join(tempRoot.path, 'backups'));
  final fixedClock = FixedClock(DateTime(2026, 12, 14, 16, 0));
  final kvStorage = _InMemoryKeyValueStorage();
  final metadataStore = BackupMetadataStore(storage: kvStorage);
  final parkedStore = _InMemoryParkedCartStore();
  final ttsService = CounterTtsService(
    driver: _NoopTtsDriver(),
    isEnabled: () => false,
  );
  final speechService = SpeechRecognizerService(
    primaryEngine: _StubSpeechEngine(),
    fallbackEngine: _StubSpeechEngine(),
  );

  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1.0;

  late ProviderContainer container;
  container = ProviderContainer(
    overrides: [
      sqliteExecutorFactoryProvider.overrideWithValue(
        _TestFileExecutorFactory(dbFile),
      ),
      appClockProvider.overrideWithValue(fixedClock),
      pinHasherProvider.overrideWithValue(PinHasher(iterations: 1000)),
      pinVerifierProvider.overrideWith(
        (Ref ref) => (String pin) =>
            ref.read(shopRepositoryProvider).verifyPin(pin),
      ),
      shopConfiguredProvider.overrideWith((Ref ref) {
        final sessionConfigured = ref.watch(shopConfiguredSessionProvider);
        if (sessionConfigured != null) return sessionConfigured;
        return ref.watch(shopProfileProvider).value != null;
      }),
      appLocaleProvider.overrideWith((Ref ref) {
        final override = ref.watch(appLocaleOverrideProvider);
        if (override != null) return override;
        final lang = ref.watch(shopProfileProvider).value?.language;
        return Locale(lang == 'hi' ? 'hi' : 'en');
      }),
      parkedCartStoreProvider.overrideWithValue(parkedStore),
      counterTtsServiceProvider.overrideWithValue(ttsService),
      speechRecognizerServiceProvider.overrideWithValue(speechService),
      backupMetadataStoreProvider.overrideWithValue(metadataStore),
      backupFileShareProvider.overrideWithValue((File _) async {}),
      encryptedBackupServiceProvider.overrideWith((Ref ref) {
        final db = ref.read(appDatabaseProvider);
        return EncryptedBackupService(
          db: db,
          clock: fixedClock,
          pbkdf2Iterations: 1000,
          metadataStore: metadataStore,
          backupDirectoryProvider: () async => backupDir,
          liveDbFileOverride: dbFile,
          onCloseLiveDatabase: () async {
            await db.executor.close();
          },
          onRecordedBackupAt: (DateTime ts) {
            ref.read(lastBackupSessionProvider.notifier).setLastBackupAt(ts);
          },
          onAfterDatabaseReplaced: () async {
            ref.invalidate(appDatabaseProvider);
            final restoredDb = ref.read(appDatabaseProvider);
            final rows = await restoredDb
                .customSelect('SELECT COUNT(*) AS c FROM shop WHERE id = 1;')
                .get();
            final configured =
                rows.isNotEmpty && rows.first.read<int>('c') > 0;
            ref
                .read(shopConfiguredSessionProvider.notifier)
                .setConfigured(configured);
          },
        );
      }),
    ],
  );

  addTearDown(() async {
    container.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    if (tempRoot.existsSync()) {
      try {
        await tempRoot.delete(recursive: true);
      } on FileSystemException {
        // Ignore transient Windows SQLite lock release on test exit.
      }
    }
  });

  final navKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: BillBenchApp(navigatorKey: navKey),
    ),
  );
  await _settleIo(
    tester,
    until: () => find.text('BillBench Setup').evaluate().isNotEmpty,
  );

  // 1. First-run Shop Setup (`F1`).
  await tester.enterText(
    find.byKey(const ValueKey<String>('setup_name_field')),
    'Sharma Kirana Store',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('setup_upi_field')),
    'sharma@upi',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('setup_pin_field')),
    '1234',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('setup_confirm_pin_field')),
    '1234',
  );
  await tester.tap(find.byKey(const ValueKey<String>('setup_save_btn')));
  await _settleIo(
    tester,
    until: () => find.text('Home').evaluate().isNotEmpty,
  );
  expect(find.text('Sharma Kirana Store'), findsWidgets);

  // 2. Create Sugar (kg) & Dettol Soap (piece) in Catalog (`F2`).
  await tester.tap(find.byKey(const ValueKey<String>('home_products_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('products_empty_add_btn')).evaluate().isNotEmpty,
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('products_empty_add_btn')),
  );
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('product_name_field')).evaluate().isNotEmpty,
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_name_field')),
    'Sugar',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_local_name_field')),
    'चीनी',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_price_field')),
    '44',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_stock_field')),
    '50',
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('product_form_save_btn')),
  );
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('product_form_save_btn')).evaluate().isEmpty,
  );

  final productRepo = container.read(productRepositoryProvider);
  final sugarRow = (await _runIo(tester, productRepo.listActiveProducts)).single;
  await _runIo(
    tester,
    () => productRepo.addAlias(
      productId: sugarRow.id,
      alias: 'cheeni',
      language: 'hi',
    ),
  );

  await tester.tap(find.byKey(const ValueKey<String>('products_add_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('product_unit_piece')).evaluate().isNotEmpty,
  );
  await tester.tap(find.byKey(const ValueKey<String>('product_unit_piece')));
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_name_field')),
    'Dettol Soap',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_price_field')),
    '35',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_stock_field')),
    '20',
  );
  await _runIo(
    tester,
    () => productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Dettol Soap Seeded',
        unit: ProductUnit.piece,
        pricePaise: 3500,
        barcode: '8901396001001',
        stockQty: 20,
      ),
    ),
  );
  // Save form cleanly back to ProductsScreen, then navigate back to Home.
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_name_field')),
    'Parle-G',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('product_price_field')),
    '10',
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('product_form_save_btn')),
  );
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('product_form_save_btn')).evaluate().isEmpty,
  );
  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('products_add_btn')).evaluate().isEmpty &&
        find.byKey(const ValueKey<String>('home_labels_btn')).evaluate().isNotEmpty,
  );

  // 3. Create weighed SL label (750g Sugar = ₹33.00, `T1`, `F4`).
  await tester.tap(find.byKey(const ValueKey<String>('home_labels_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('label_product_dropdown')).evaluate().isNotEmpty,
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('label_product_dropdown')),
  );
  await _settleIo(
    tester,
    until: () => find.textContaining('Sugar (').evaluate().isNotEmpty,
  );
  await tester.tap(find.textContaining('Sugar (').last);
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('label_qty_preset_0.75')).evaluate().isNotEmpty,
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('label_qty_preset_0.75')),
  );
  await _settleIo(tester);
  await tester.tap(find.byKey(const ValueKey<String>('label_generate_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('label_generated_batch_banner')).evaluate().isNotEmpty,
  );
  final labels = await _runIo(
    tester,
    () => container
        .read(appDatabaseProvider)
        .select(container.read(appDatabaseProvider).labels)
        .get(),
  );
  expect(labels.length, 1);
  final slCode = labels.single.code;

  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('home_new_bill_btn')).evaluate().isNotEmpty,
  );

  // 4. Billing flow: SL scan + duplicate reject (`T4`), repeat packed (`T3`),
  //    Hold & serve Customer B (`T17`), Resume Cart A, Voice Draft `T15`/`T16`.
  await tester.tap(find.byKey(const ValueKey<String>('home_new_bill_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('billing_hold_btn')).evaluate().isNotEmpty,
  );

  final cart = container.read(cartProvider.notifier);
  expect(
    await tester.runAsync(() => cart.handleScannedBarcode(slCode)),
    isA<CartScanAdded>(),
  );
  await _settleIo(tester);
  final dupOutcome =
      await tester.runAsync(() => cart.handleScannedBarcode(slCode));
  expect(dupOutcome, isA<CartScanRejected>());
  expect((dupOutcome! as CartScanRejected).failure, isA<DuplicateLabelFailure>());

  expect(
    await tester.runAsync(() => cart.handleScannedBarcode('8901396001001')),
    isA<CartScanAdded>(),
  );
  expect(
    await tester.runAsync(() => cart.handleScannedBarcode('8901396001001')),
    isA<CartScanAdded>(),
  );
  await _settleIo(
    tester,
    until: () => find.text('TOTAL ₹103.00').evaluate().isNotEmpty,
  );
  expect(find.text('TOTAL ₹103.00'), findsOneWidget);

  // Hold Cart A (`T17`)
  await tester.tap(find.byKey(const ValueKey<String>('billing_hold_btn')));
  await _settleIo(
    tester,
    until: () => find.text('TOTAL ₹0.00').evaluate().isNotEmpty,
  );
  expect(find.text('TOTAL ₹0.00'), findsOneWidget);

  // Customer B blocked from scanning held SL1, buys 1 Soap Cash (₹35.00 -> BB-1001).
  final heldBlocked =
      await tester.runAsync(() => cart.handleScannedBarcode(slCode));
  expect(heldBlocked, isA<CartScanRejected>());
  expect(
    (heldBlocked! as CartScanRejected).failure,
    isA<DuplicateLabelFailure>(),
  );

  expect(
    await tester.runAsync(() => cart.handleScannedBarcode('8901396001001')),
    isA<CartScanAdded>(),
  );
  await _settleIo(
    tester,
    until: () => find.text('TOTAL ₹35.00').evaluate().isNotEmpty,
  );
  expect(find.text('TOTAL ₹35.00'), findsOneWidget);

  await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('checkout_complete_btn')).evaluate().isNotEmpty,
  );
  await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
  await _settleIo(
    tester,
    until: () => find.text('Bill #BB-1001').evaluate().isNotEmpty,
  );
  expect(find.text('FINAL'), findsOneWidget);

  // Pop BillDetailScreen -> returns directly to BillingScreen -> Resume Cart A (`T17`) -> Add ₹20 cheeni (`T15`).
  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('billing_held_list_btn')).evaluate().isNotEmpty,
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('billing_hold_btn')),
  );
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('parked_carts_sheet')).evaluate().isNotEmpty,
  );
  await tester.tap(find.text('Resume Bill').first);
  await _settleIo(tester);
  expect(find.text('TOTAL ₹103.00'), findsOneWidget);

  await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('voice_mode_type_btn')).evaluate().isNotEmpty,
  );
  await tester.tap(find.byKey(const ValueKey<String>('voice_mode_type_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('voice_transcript_input')).evaluate().isNotEmpty,
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('voice_transcript_input')),
    '20 rupaye ki cheeni',
  );
  await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
  await _settleIo(tester);
  await tester.tap(
    find.byKey(const ValueKey<String>('voice_draft_confirm_btn')),
  );
  await _settleIo(tester);
  expect(find.text('TOTAL ₹123.00'), findsOneWidget);

  // 5. Split Checkout Cash ₹50 + UPI ₹23 + Khata ₹50 (`T6`) -> Bill #BB-1002 -> Cancel (`T10`).
  await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
  await _settleIo(tester);
  await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_split')));
  await _settleIo(tester);
  await tester.enterText(
    find.byKey(const ValueKey<String>('checkout_cash_input')),
    '50',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('checkout_upi_input')),
    '23',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('checkout_khata_input')),
    '50',
  );
  await _settleIo(tester);

  final newCustomerBtn =
      find.byKey(const ValueKey<String>('checkout_new_customer_btn'));
  await tester.ensureVisible(newCustomerBtn);
  await tester.tap(newCustomerBtn);
  await _settleIo(tester);
  await tester.enterText(
    find.byKey(const ValueKey<String>('new_customer_name_input')),
    'Ramesh Verma',
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('new_customer_save_btn')),
  );
  await _settleIo(tester);

  await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('upi_qr_dialog')).evaluate().isNotEmpty,
  );
  await tester.tap(find.byKey(const ValueKey<String>('upi_qr_confirm_btn')));
  await _settleIo(
    tester,
    until: () => find.text('Bill #BB-1002').evaluate().isNotEmpty,
  );
  expect(find.text('FINAL'), findsOneWidget);

  // PIN-gated Bill Cancel (`T10`).
  await tester.tap(find.byKey(const ValueKey<String>('bill_cancel_btn')));
  await _settleIo(tester);
  await tester.enterText(
    find.byKey(const ValueKey<String>('bill_cancel_pin_input')),
    '0000',
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('bill_cancel_confirm_btn')),
  );
  await _settleIo(tester);
  expect(find.text('Incorrect shopkeeper PIN.'), findsOneWidget);

  await tester.enterText(
    find.byKey(const ValueKey<String>('bill_cancel_pin_input')),
    '1234',
  );
  await tester.tap(
    find.byKey(const ValueKey<String>('bill_cancel_confirm_btn')),
  );
  await _settleIo(tester);
  await tester.tap(find.byKey(const ValueKey<String>('bill_cancel_done_btn')));
  await _settleIo(tester);
  expect(find.text('CANCELLED'), findsOneWidget);

  // Return to Home (BillDetailScreen -> BillingScreen -> HomeScreen).
  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('billing_checkout_btn')).evaluate().isNotEmpty,
  );
  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('home_reports_btn')).evaluate().isNotEmpty,
  );

  // 6. Reports & Daily Cash Closing (`U3`: Opening ₹500 + Cash Sale ₹35 - Cash Out ₹100 = ₹435.00).
  await tester.tap(find.byKey(const ValueKey<String>('home_reports_btn')));
  await _settleIo(tester);
  await _tapPinUnlock(tester, '1234');
  await tester.tap(
    find.byKey(const ValueKey<String>('reports_daily_closing_btn')),
  );
  await _settleIo(tester);
  await tester.enterText(
    find.byKey(const ValueKey<String>('closing_opening_cash_input')),
    '500',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('closing_cash_out_input')),
    '100',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('closing_counted_cash_input')),
    '435',
  );
  await _settleIo(tester);
  expect(find.text('₹435.00'), findsOneWidget);
  await tester.ensureVisible(
    find.byKey(const ValueKey<String>('closing_save_btn')),
  );
  await tester.tap(find.byKey(const ValueKey<String>('closing_save_btn')));
  await _settleIo(tester);

  await tester.pageBack();
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('home_settings_btn')).evaluate().isNotEmpty,
  );

  // 7. Encrypted Backup Export & Restore (`F17`, `T13`).
  await tester.tap(find.byKey(const ValueKey<String>('home_settings_btn')));
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('settings_backup_tile')).evaluate().isNotEmpty,
  );
  final backupTile = find.byKey(const ValueKey<String>('settings_backup_tile'));
  await tester.scrollUntilVisible(
    backupTile,
    150,
    maxScrolls: 15,
    scrollable: find.byType(Scrollable).first,
  );
  await _settleIo(tester);
  await tester.tap(backupTile);
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('pin_key_1')).evaluate().isNotEmpty ||
        find
            .byKey(const ValueKey<String>('backup_export_password_input'))
            .evaluate()
            .isNotEmpty,
  );
  if (find.byKey(const ValueKey<String>('pin_key_1')).evaluate().isNotEmpty) {
    await _tapPinUnlock(tester, '1234');
  }
  await _settleIo(
    tester,
    until: () =>
        find
            .byKey(const ValueKey<String>('backup_export_password_input'))
            .evaluate()
            .isNotEmpty,
  );

  await tester.enterText(
    find.byKey(const ValueKey<String>('backup_export_password_input')),
    'kirana2026',
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('backup_confirm_password_input')),
    'kirana2026',
  );
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey<String>('backup_export_btn')),
    150,
    maxScrolls: 15,
    scrollable: find.byType(Scrollable).first,
  );
  await _settleIo(tester);
  await tester.tap(find.byKey(const ValueKey<String>('backup_export_btn')));
  await _settleIo(
    tester,
    until: () => find.text('Saved Local Backups').evaluate().isNotEmpty,
  );

  // Mutate live DB after backup so restore must prove rollback to pre-mutation snapshot.
  await _runIo(
    tester,
    () => container.read(productRepositoryProvider).upsertProduct(
          const ProductUpsertInput(
            name: 'Temp Post Backup Item',
            unit: ProductUnit.piece,
            pricePaise: 9900,
          ),
        ),
  );
  await _settleIo(tester);

  await tester.scrollUntilVisible(
    find.text('Restore'),
    150,
    maxScrolls: 15,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text('Restore').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Restore').first);
  await _settleIo(
    tester,
    until: () =>
        find.byKey(const ValueKey<String>('restore_password_input')).evaluate().isNotEmpty,
  );
  await tester.enterText(
    find.byKey(const ValueKey<String>('restore_password_input')),
    'kirana2026',
  );
  await tester.tap(find.byKey(const ValueKey<String>('restore_confirm_btn')));
  await _settleIo(
    tester,
    maxAttempts: 250,
    until: () =>
        find
            .textContaining('Restored Sharma Kirana Store backup cleanly.')
            .evaluate()
            .isNotEmpty ||
        find.textContaining('Restore failed').evaluate().isNotEmpty,
  );
  expect(
    find.text('Restored Sharma Kirana Store backup cleanly.'),
    findsOneWidget,
  );

  // Verify database state restored cleanly (`T13`, `U3`, `T10`).
  final restoredProducts = await _runIo(
    tester,
    () => container.read(productRepositoryProvider).listActiveProducts(),
  );
  expect(
    restoredProducts.any((ProductRow p) => p.name == 'Temp Post Backup Item'),
    isFalse,
  );
  final restoredSugar =
      restoredProducts.firstWhere((ProductRow p) => p.name == 'Sugar');
  expect(restoredSugar.stockQty, 50000);
  final restoredSoap = restoredProducts
      .firstWhere((ProductRow p) => p.name == 'Dettol Soap Seeded');
  expect(restoredSoap.stockQty, 19);

  final restoredBillRepo = container.read(billRepositoryProvider);
  expect(
    (await _runIo(tester, () => restoredBillRepo.getBillDetail(1)))?.isCancelled,
    isFalse,
  );
  expect(
    (await _runIo(tester, () => restoredBillRepo.getBillDetail(2)))?.isCancelled,
    isTrue,
  );

  final restoredClosing = await _runIo(
    tester,
    () => container.read(closingRepositoryProvider).getPreview('2026-12-14'),
  );
  expect(restoredClosing.existingClosing?.expectedCashPaise, 43500);
  expect(
    (await _runIo(
      tester,
      () => container.read(customerRepositoryProvider).listCustomersWithBalance(),
    ))
        .single
        .balancePaise,
    0,
  );

  await tester.pumpWidget(const SizedBox.shrink());
  await _settleIo(tester, maxAttempts: 4);
}
