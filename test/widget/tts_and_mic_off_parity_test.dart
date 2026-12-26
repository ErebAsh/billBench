// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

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
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/widgets/scanner_viewport.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingTtsDriver implements CounterTtsDriver {
  final List<String> spoken = <String>[];
  final List<String> locales = <String>[];
  int stopCalls = 0;

  @override
  Future<void> setLanguage(String localeTag) async {
    locales.add(localeTag);
  }

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }
}

class _UnavailableSpeechEngine implements SpeechEngineDriver {
  @override
  String get engineLabel => 'Unavailable';

  @override
  bool get isOnlineFallback => false;

  @override
  Future<bool> isAvailable() async => false;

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

class _FakeSpeechDriver implements SpeechEngineDriver {
  _FakeSpeechDriver(this.transcript);

  final String transcript;

  @override
  String get engineLabel => 'Fake Speech';

  @override
  bool get isOnlineFallback => false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    onPartialResult(transcript);
  }

  @override
  Future<String> stopListening() async => transcript;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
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
  late Directory tempTtsDir;

  setUp(() async {
    tempTtsDir = Directory.systemTemp.createTempSync('billbench_tts_widget_');
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db);
    labelRepo = LabelRepository(db: db);
  });

  tearDown(() async {
    await db.close();
    if (tempTtsDir.existsSync()) {
      tempTtsDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
    'U7: CounterTtsService speaks confirmed voice lines & bill total only when Tally is ON',
    (WidgetTester tester) async {
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final sugar = (await productRepo.listActiveProducts()).single;
      await productRepo.addAlias(
        productId: sugar.id,
        alias: 'cheeni',
        language: 'hi',
      );

      final ttsDriver = _RecordingTtsDriver();
      final speechService = SpeechRecognizerService(
        primaryEngine: _FakeSpeechDriver('500 g cheeni'),
        fallbackEngine: _UnavailableSpeechEngine(),
      );

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopConfiguredProvider.overrideWithValue(true),
            speechRecognizerServiceProvider.overrideWithValue(speechService),
            ttsConfigStoreProvider.overrideWithValue(
              TtsConfigStore(directoryProvider: () async => tempTtsDir),
            ),
            counterTtsServiceProvider.overrideWith((Ref ref) {
              final service = CounterTtsService(
                driver: ttsDriver,
                isEnabled: () => ref.read(ttsSettingsProvider).enabled,
                resolveSpeechRate: () =>
                    ref.read(ttsSettingsProvider).speechRate,
                resolveLanguage: () =>
                    ref.read(shopProfileProvider).asData?.value?.language ??
                    'en',
              );
              ref.listen<TtsConfig>(
                ttsSettingsProvider,
                (TtsConfig? prev, TtsConfig next) {
                  if ((prev?.enabled ?? false) && !next.enabled) {
                    service.stop();
                  }
                },
              );
              ref.onDispose(service.disposeService);
              return service;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const BillingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default Tally is OFF (`enabled == false`), Read Total button stays hidden.
      final tallyBtn = find.byKey(const ValueKey<String>('billing_tts_toggle_btn'));
      expect(tallyBtn, findsOneWidget);
      expect(
        tester.getSize(tallyBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      expect(find.text('Tally'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('billing_tts_read_total_btn')),
        findsNothing,
      );

      // Toggle Tally ON.
      await tester.tap(tallyBtn);
      await tester.pumpAndSettle();
      expect(find.text('Tally: ON'), findsOneWidget);

      // Speak & confirm "500 g cheeni" via VoiceDraftSheet -> announces line + bill total.
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_draft_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(ttsDriver.locales, contains('en-IN'));
      expect(
        ttsDriver.spoken,
        contains('Sugar, 500 gram, 22 rupees, bill total 22 rupees'),
      );

      // Bottom bar now exposes >=48 dp Read Total speaker icon button without overflow.
      final readTotalBtn =
          find.byKey(const ValueKey<String>('billing_tts_read_total_btn'));
      expect(readTotalBtn, findsOneWidget);
      expect(
        tester.getSize(readTotalBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      await tester.tap(readTotalBtn);
      await tester.pumpAndSettle();
      expect(ttsDriver.spoken.last, '1 item, total 22 rupees');

      // Toggling Tally OFF stops active speech and hides Read Total button.
      final stopsBeforeToggleOff = ttsDriver.stopCalls;
      await tester.tap(tallyBtn);
      await tester.pumpAndSettle();
      expect(find.text('Tally'), findsOneWidget);
      expect(readTotalBtn, findsNothing);
      expect(ttsDriver.stopCalls, greaterThan(stopsBeforeToggleOff));
    },
  );

  testWidgets(
    'V5: complete counter billing flow (Quick budget, Search, SL scan, Hold/Resume) works 100% with mic off',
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
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Lux Soap',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          stockQty: 20,
        ),
      );
      final weighedPack = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 750,
        pricePaise: 3300,
        copyCount: 1,
      ))
          .single;

      final parkedStore = _InMemoryParkedCartStore();
      final scannerService = BarcodeScannerService(
        hardware: _FakeScannerHardware(),
      );
      addTearDown(scannerService.disposeService);

      // Microphone completely unavailable on device.
      final unavailableSpeech = SpeechRecognizerService(
        primaryEngine: _UnavailableSpeechEngine(),
        fallbackEngine: _UnavailableSpeechEngine(),
      );

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(
              FixedClock(DateTime.utc(2026, 12, 10, 12, 0)),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            parkedCartStoreProvider.overrideWithValue(parkedStore),
            speechRecognizerServiceProvider
                .overrideWithValue(unavailableSpeech),
            ttsConfigStoreProvider.overrideWithValue(
              TtsConfigStore(directoryProvider: () async => tempTtsDir),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: BillingScreen(
              scannerService: scannerService,
              scannerPreviewBuilder: (BuildContext _) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Add ₹20 budget Sugar via Quick Item Strip (`<= 3` taps, no mic).
      final sugarChip =
          find.byKey(ValueKey<String>('quick_item_chip_${sugar.id}'));
      await tester.ensureVisible(sugarChip);
      await tester.pumpAndSettle();
      await tester.tap(sugarChip);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('quick_preset_budget_20')),
      );
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹20.00'), findsOneWidget);

      // 2. Add 2 Lux Soap via Product Search Sheet (no mic).
      await tester.tap(find.byKey(const ValueKey<String>('billing_search_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('billing_search_input')),
        'Lux',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('search_result_product_${soap.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('quick_preset_qty_2')));
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹80.00'), findsOneWidget);

      // 3. Expand camera scanner & scan weighed SL pack -> locks ₹33.00 -> total ₹113.00.
      await tester.tap(
        find.byKey(const ValueKey<String>('billing_scan_toggle_btn')),
      );
      await tester.pumpAndSettle();
      final viewport =
          tester.widget<ScannerViewport>(find.byType(ScannerViewport));
      viewport.onBarcodeDetected(weighedPack.code);
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹113.00'), findsOneWidget);

      // 4. Hold cart, serve clean empty state, resume held cart & verify SL lock intact (`T17`).
      await tester.tap(find.byKey(const ValueKey<String>('billing_hold_btn')));
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹0.00'), findsOneWidget);
      expect(find.text('Hold (1)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('billing_hold_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume Bill').first);
      await tester.pumpAndSettle();

      expect(find.text('TOTAL ₹113.00'), findsOneWidget);
      viewport.onBarcodeDetected(weighedPack.code);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('billing_error_banner')),
        findsOneWidget,
      );
      expect(find.text('TOTAL ₹113.00'), findsOneWidget);
    },
  );
}
