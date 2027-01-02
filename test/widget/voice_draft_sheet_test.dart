// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnavailableEngine implements SpeechEngineDriver {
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
  _FakeSpeechDriver({
    this.nextTranscript = '',
    this.isOnlineFallback = false,
  });

  String nextTranscript;
  @override
  final bool isOnlineFallback;

  @override
  String get engineLabel => 'Fake Speech';

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    onPartialResult(nextTranscript);
  }

  @override
  Future<String> stopListening() async => nextTranscript;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _FakeAudioProbe extends NativeAudioProbe {
  _FakeAudioProbe({
    required this.state,
    this.nextState,
  });

  AudioPermissionState state;
  AudioPermissionState? nextState;
  int requestCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<AudioPermissionState> checkPermission() async => state;

  @override
  Future<AudioPermissionState> requestPermission() async {
    requestCalls += 1;
    final next = nextState;
    if (next != null) {
      state = next;
    }
    return state;
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls += 1;
    return true;
  }
}

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;

  setUp(() async {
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
      language: 'hi',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProviderContainer> openBillingWithSpeech(
    WidgetTester tester, {
    required SpeechRecognizerService speechService,
  }) async {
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
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: const BillingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(BillingScreen)),
    );
  }

  testWidgets(
    'V2 & T16: VoiceDraftSheet stages multi-item draft, keeps cart untouched on Cancel, and commits budget + pack lines on Confirm All',
    (WidgetTester tester) async {
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final sugarRow = (await productRepo.listActiveProducts()).single;
      await productRepo.addAlias(
        productId: sugarRow.id,
        alias: 'cheeni',
        language: 'hi',
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G',
          unit: ProductUnit.piece,
          pricePaise: 1000,
        ),
      );
      final parleRow = (await productRepo.listActiveProducts())
          .firstWhere((ProductRow p) => p.name == 'Parle-G');
      await productRepo.addAlias(
        productId: parleRow.id,
        alias: 'parle',
        language: 'hi',
      );

      final fakeFallback = _FakeSpeechDriver(
        nextTranscript: '20 rupaye ki cheeni aur do packet parle',
        isOnlineFallback: true,
      );
      final speechService = SpeechRecognizerService(
        primaryEngine: _UnavailableEngine(),
        fallbackEngine: fakeFallback,
      );

      final container = await openBillingWithSpeech(
        tester,
        speechService: speechService,
      );

      // Tap Mic on BillingScreen -> opens VoiceDraftSheet.
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('voice_draft_sheet')),
        findsOneWidget,
      );

      // Speak & Stop -> privacy disclosure appears and 2 draft cards stage.
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('voice_online_privacy_banner')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('voice_draft_card_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('voice_draft_card_1')),
        findsOneWidget,
      );

      // Cart remains untouched until explicit confirmation (`V2`).
      expect(container.read(cartProvider).isEmpty, isTrue);

      // Tapping Cancel leaves cart empty.
      await tester.tap(
        find.byKey(const ValueKey<String>('voice_draft_cancel_btn')),
      );
      await tester.pumpAndSettle();
      expect(container.read(cartProvider).isEmpty, isTrue);
      expect(find.text('TOTAL ₹0.00'), findsOneWidget);

      // Re-open, switch to Type / Edit, parse transcript, and Confirm All (`T16`).
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('voice_mode_type_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('voice_transcript_input')),
        '20 rupaye ki cheeni aur do packet parle',
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_draft_confirm_btn')),
      );
      await tester.pumpAndSettle();

      final cart = container.read(cartProvider);
      expect(cart.lines.length, 2);
      expect(cart.lines[0].qty, 455);
      expect(cart.lines[0].isBudgetLocked, isTrue);
      expect(cart.lines[0].lineTotalPaise, 2000);
      expect(cart.lines[1].qty, 2);
      expect(cart.lines[1].lineTotalPaise, 2000);
      expect(find.text('TOTAL ₹40.00'), findsOneWidget);
    },
  );

  testWidgets(
    'V3, U1 & U2: supports VoiceChoicePicker, explicit U1 alias learning, and U2 prefilled Create Product',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final basmati = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Chawal',
          unit: ProductUnit.kg,
          pricePaise: 11000,
        ),
      );
      await productRepo.addAlias(
        productId: basmati.id,
        alias: 'chawal',
        language: 'hi',
      );
      final kolam = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Kolam Chawal',
          unit: ProductUnit.kg,
          pricePaise: 7800,
        ),
      );
      await productRepo.addAlias(
        productId: kolam.id,
        alias: 'chawal',
        language: 'hi',
      );

      final speechService = SpeechRecognizerService(
        primaryEngine: _FakeSpeechDriver(),
        fallbackEngine: _UnavailableEngine(),
      );

      await openBillingWithSpeech(tester, speechService: speechService);

      // 1. V3 multi-match choice picker (`"1 kilo chawal"`).
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('voice_mode_type_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('voice_transcript_input')),
        '1 kilo chawal',
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_card_choose_btn_0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('voice_choice_picker')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(ValueKey<String>('voice_choice_option_${kolam.id}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kolam Chawal'), findsOneWidget);

      // 2. U1 alias learning & U2 unknown quick setup (`"1 kilo safed"` -> map to Sugar + save nickname).
      await tester.enterText(
        find.byKey(const ValueKey<String>('voice_transcript_input')),
        '1 kilo safed',
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
      await tester.pumpAndSettle();

      // Unknown item shows Create Product CTA (U2).
      expect(
        find.byKey(const ValueKey<String>('voice_card_create_product_btn_0')),
        findsOneWidget,
      );

      // Correct manually via Change Item -> pick Sugar -> prompts U1 Save Nickname without auto-inserting.
      await tester.tap(
        find.byKey(const ValueKey<String>('voice_card_change_item_btn_0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('search_result_product_${sugar.id}')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('voice_u1_alias_offer_0')),
        findsOneWidget,
      );
      expect(await productRepo.listAliasesForProduct(sugar.id), isEmpty);

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_u1_save_alias_btn_0')),
      );
      await tester.pumpAndSettle();

      final savedAliases = await productRepo.listAliasesForProduct(sugar.id);
      expect(savedAliases.length, 1);
      expect(savedAliases.single.alias, 'safed');

      // 3. U2 Create Product routes to ProductFormScreen prefilled with spoken term ("gud").
      await tester.enterText(
        find.byKey(const ValueKey<String>('voice_transcript_input')),
        '1 kilo gud',
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_card_create_product_btn_0')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add Product'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('product_name_field')),
        findsOneWidget,
      );
      final nameField = tester.widget<TextFormField>(
        find.byKey(const ValueKey<String>('product_name_field')),
      );
      expect(nameField.controller?.text, 'gud');
    },
  );

  testWidgets(
    'prompts for mic permission on Speak, retries after denial, and opens settings when permanently denied',
    (WidgetTester tester) async {
      final probe = _FakeAudioProbe(
        state: AudioPermissionState.denied,
        nextState: AudioPermissionState.denied,
      );
      final speechService = SpeechRecognizerService(
        primaryEngine: _FakeSpeechDriver(nextTranscript: '1 kilo cheeni'),
        fallbackEngine: _UnavailableEngine(),
        audioProbe: probe,
      );
      addTearDown(speechService.disposeService);

      await openBillingWithSpeech(tester, speechService: speechService);
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();

      // First Speak tap asks Android for RECORD_AUDIO and shows the denial
      // banner with a retry action instead of a misleading unavailable state.
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();
      expect(probe.requestCalls, 1);
      expect(speechService.status, SpeechEngineState.permissionDenied);
      expect(
        find.byKey(const ValueKey<String>('voice_status_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('voice_retry_perm_btn')),
        findsOneWidget,
      );

      // Granting on retry starts listening and clears the stale error banner.
      probe.nextState = AudioPermissionState.granted;
      await tester.tap(find.byKey(const ValueKey<String>('voice_retry_perm_btn')));
      await tester.pumpAndSettle();
      expect(probe.requestCalls, 2);
      expect(speechService.status, SpeechEngineState.listening);
      expect(
        find.byKey(const ValueKey<String>('voice_status_banner')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('voice_draft_close_btn')),
      );
      await tester.pumpAndSettle();

      // Permanently denied permission offers Open Mic Settings instead of retry.
      final permanentProbe = _FakeAudioProbe(
        state: AudioPermissionState.permanentlyDenied,
      );
      final permanentService = SpeechRecognizerService(
        primaryEngine: _FakeSpeechDriver(),
        fallbackEngine: _UnavailableEngine(),
        audioProbe: permanentProbe,
      );
      addTearDown(permanentService.disposeService);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopConfiguredProvider.overrideWithValue(true),
            speechRecognizerServiceProvider.overrideWithValue(permanentService),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const BillingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
      await tester.pumpAndSettle();

      expect(permanentService.isPermissionPermanentlyDenied, isTrue);
      expect(
        find.byKey(const ValueKey<String>('voice_retry_perm_btn')),
        findsNothing,
      );
      final settingsBtn = find.byKey(
        const ValueKey<String>('voice_open_settings_btn'),
      );
      expect(settingsBtn, findsOneWidget);
      await tester.tap(settingsBtn);
      await tester.pumpAndSettle();
      expect(permanentProbe.openSettingsCalls, 1);
    },
  );
}
