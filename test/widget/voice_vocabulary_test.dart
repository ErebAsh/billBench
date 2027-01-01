// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/features/settings/voice_vocabulary_screen.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeOfflineSttDriver implements SpeechEngineDriver {
  _FakeOfflineSttDriver({required this.spokenPhrase});

  final String spokenPhrase;
  bool cancelled = false;

  @override
  String get engineLabel => 'Sherpa-ONNX (Test)';

  @override
  bool get isOnlineFallback => false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    onPartialResult(spokenPhrase);
  }

  @override
  Future<String> stopListening() async => spokenPhrase;

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> dispose() async {}
}

class _NoopSttDriver implements SpeechEngineDriver {
  @override
  String get engineLabel => 'Noop';

  @override
  bool get isOnlineFallback => true;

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

Future<void> _seedStoreCatalog(ProductRepository repo) async {
  final seeds = <({String name, String? local, ProductUnit unit, int paise, bool active})>[
    (name: 'Sugar', local: 'Cheeni', unit: ProductUnit.kg, paise: 4600, active: true),
    (name: 'Toor Dal', local: 'Arhar Dal', unit: ProductUnit.kg, paise: 15500, active: true),
    (name: 'Basmati Rice', local: 'Chawal', unit: ProductUnit.kg, paise: 11000, active: true),
    (name: 'Mustard Oil', local: 'Sarso Tel', unit: ProductUnit.litre, paise: 16500, active: true),
    (name: 'Whole Wheat Flour', local: 'Atta', unit: ProductUnit.kg, paise: 4200, active: true),
    (name: 'Milk Pouch', local: 'Doodh', unit: ProductUnit.litre, paise: 6200, active: true),
    (name: 'Tata Salt', local: 'Namak', unit: ProductUnit.piece, paise: 2800, active: true),
    (name: 'Parle-G', local: 'Biscuit', unit: ProductUnit.piece, paise: 1000, active: true),
    (name: 'Haldi Powder', local: 'Haldi', unit: ProductUnit.piece, paise: 3500, active: true),
    (name: 'Dettol Soap', local: 'Sabun', unit: ProductUnit.piece, paise: 3800, active: true),
    (name: 'Tea Patti', local: 'Chai Patti', unit: ProductUnit.piece, paise: 12000, active: true),
    (name: 'Moong Dal', local: 'Mung', unit: ProductUnit.kg, paise: 13000, active: true),
    (name: 'Chana Besan', local: 'Besan', unit: ProductUnit.kg, paise: 9600, active: true),
    (name: 'Poha', local: 'Chiwda', unit: ProductUnit.kg, paise: 5800, active: true),
    (name: 'Jeera', local: 'Cumin', unit: ProductUnit.piece, paise: 4500, active: true),
    (name: 'Kismis', local: 'Raisins', unit: ProductUnit.piece, paise: 8500, active: true),
    (name: 'Cooking Ghee', local: 'Ghee', unit: ProductUnit.litre, paise: 58000, active: true),
    (name: 'Surf Detergent', local: null, unit: ProductUnit.piece, paise: 14000, active: true),
    (name: 'Colgate Toothpaste', local: null, unit: ProductUnit.piece, paise: 6500, active: true),
    (name: 'Maggie Noodles', local: null, unit: ProductUnit.piece, paise: 1400, active: true),
    (name: 'Sunflower Oil', local: null, unit: ProductUnit.litre, paise: 14500, active: true),
    (name: 'Red Chilli Powder', local: null, unit: ProductUnit.piece, paise: 5000, active: true),
    (name: 'Discontinued Old Candy', local: null, unit: ProductUnit.piece, paise: 500, active: false),
  ];

  for (final s in seeds) {
    await repo.upsertProduct(
      ProductUpsertInput(
        name: s.name,
        localName: s.local,
        unit: s.unit,
        pricePaise: s.paise,
        stockQty: 10000,
        active: s.active,
      ),
    );
  }
}

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    productRepo = ProductRepository(db: db);
    await shopRepo.saveInitialSetup(
      name: 'Gupta Kirana Store',
      language: 'en',
      pin: '1234',
    );
    await _seedStoreCatalog(productRepo);
  });

  tearDown(() async {
    await db.close();
  });

  test('Phase 141 pure analyzer evaluates top-20 cap, multilingual confidence, and nickname batches', () async {
    final sugar = (await productRepo.listActiveProducts())
        .firstWhere((ProductRow p) => p.name == 'Sugar');
    await productRepo.addAlias(
      productId: sugar.id,
      alias: 'saakhar',
      language: 'hi',
    );

    final products = await productRepo.watchAllProducts().first;
    final aliases = await productRepo.listAllAliases();
    final candidates = VoiceVocabularyAnalyzer.buildCandidates(
      products: products,
      aliases: aliases,
    );
    final top20 = VoiceVocabularyAnalyzer.buildTopVocabularyEntries(
      products: products,
      aliases: aliases,
    );

    expect(top20.length, 20);
    expect(
      top20.any((StoreVocabularyEntry e) => e.product.name == 'Discontinued Old Candy'),
      isFalse,
    );

    final marathiPreview = VoiceVocabularyAnalyzer.evaluatePhrase(
      rawPhrase: '2 kilo saakhar dya',
      candidates: candidates,
    );
    expect(marathiPreview.detectedLanguage, VoiceLanguageTag.marathi);
    expect(marathiPreview.topMatch?.candidate.product.name, 'Sugar');
    expect(marathiPreview.confidencePercent, greaterThanOrEqualTo(90));
    expect(marathiPreview.tier, VocabularyConfidenceTier.strong);

    final batch = VoiceVocabularyAnalyzer.parseNicknameBatch(
      'chini, cheeni, CHINI, sakkar\nmithas',
    );
    expect(batch, <String>['chini', 'cheeni', 'sakkar', 'mithas']);
  });

  testWidgets(
    'Phase 141: navigates from Settings, adds local nicknames to SQLite, and refreshes live confidence preview',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeSpeech = SpeechRecognizerService(
        primaryEngine: _FakeOfflineSttDriver(spokenPhrase: 'ek pao tur dal'),
        fallbackEngine: _NoopSttDriver(),
      );
      addTearDown(fakeSpeech.disposeService);

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            productRepositoryProvider.overrideWithValue(productRepo),
            shopConfiguredProvider.overrideWithValue(true),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            speechRecognizerServiceProvider.overrideWithValue(fakeSpeech),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Settings -> Voice & Recognition -> Voice Training & Store Vocabulary tile
      unawaited(AppRouter.goToSettings(navKey.currentContext!));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_cat_voice')),
      );
      await tester.pumpAndSettle();

      final settingsTile = find.byKey(
        const ValueKey<String>('settings_voice_vocabulary_tile'),
      );
      await tester.scrollUntilVisible(settingsTile, 250);
      await tester.ensureVisible(settingsTile);
      await tester.pumpAndSettle();
      await tester.tap(settingsTile);
      await tester.pumpAndSettle();

      expect(find.text('Voice Training & Vocabulary'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('vocab_summary_card')),
        findsOneWidget,
      );

      // Verify 48 dp touch target on primary Top-20 self-check button.
      final selfCheckBox = tester.getSize(
        find.byKey(const ValueKey<String>('vocab_batch_selfcheck_btn')),
      );
      expect(selfCheckBox.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));

      // Scroll down slightly to confirm Top-20 catalog header is capped at 20 / 20.
      final catalogFilter = find.byKey(
        const ValueKey<String>('vocab_catalog_filter_input'),
      );
      await tester.scrollUntilVisible(
        catalogFilter,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(catalogFilter);
      await tester.pumpAndSettle();
      expect(find.text('Showing 20 / 20'), findsOneWidget);

      // 2. Test an unknown regional nickname first -> low confidence & teach prompt.
      final phraseInput = find.byKey(
        const ValueKey<String>('vocab_live_phrase_input'),
      );
      await tester.scrollUntilVisible(
        phraseInput,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(phraseInput);
      await tester.pumpAndSettle();
      await tester.enterText(phraseInput, '2 kilo madhur mithas');
      await tester.pumpAndSettle();

      expect(find.textContaining('Needs Nickname'), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('vocab_teach_unmatched_btn')),
        findsOneWidget,
      );

      // 3. Add spoken nicknames (`madhur mithas, safed dana`) on Sugar product card.
      final sugar = (await productRepo.listActiveProducts())
          .firstWhere((ProductRow p) => p.name == 'Sugar');

      final addAliasBtn = find.byKey(
        ValueKey<String>('vocab_add_alias_btn_${sugar.id}'),
      );
      await tester.scrollUntilVisible(
        addAliasBtn,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(addAliasBtn);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(addAliasBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      await tester.tap(addAliasBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('vocab_alias_input')),
        'madhur mithas, safed dana',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Phonetic key: madur mitas'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('vocab_alias_save_btn')),
      );
      await tester.pumpAndSettle();

      // Verify SQLite persistence and immediate live confidence boost!
      final savedAliases = await productRepo.listAliasesForProduct(sugar.id);
      expect(
        savedAliases.map((ProductAliasRow r) => r.alias),
        containsAll(<String>['madhur mithas', 'safed dana']),
      );

      // Scroll cleanly back to the top so summary + live tester cards sit fully onscreen.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('vocab_summary_card')),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('vocab_summary_card')),
      );
      await tester.pumpAndSettle();

      // Verify Live Confidence Preview jumped to Strong Match!
      await tester.ensureVisible(phraseInput);
      await tester.pumpAndSettle();

      expect(find.textContaining('Strong Match'), findsOneWidget);
      expect(
        find.textContaining('Sugar via "madhur mithas"'),
        findsOneWidget,
      );

      // 4. Test Mic Test button with fake offline engine -> phonetic "tur dal" matches Toor Dal.
      final micBtn = find.byKey(const ValueKey<String>('vocab_mic_test_btn'));
      await tester.scrollUntilVisible(
        micBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(micBtn);
      await tester.pumpAndSettle();
      await tester.tap(micBtn);
      await tester.pumpAndSettle();
      await tester.tap(micBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Toor Dal via'), findsOneWidget);

      // 5. Run Top-20 self-check sweep and inspect scorecard.
      final selfCheckBtn = find.byKey(
        const ValueKey<String>('vocab_batch_selfcheck_btn'),
      );
      await tester.scrollUntilVisible(
        selfCheckBtn,
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(selfCheckBtn);
      await tester.pumpAndSettle();
      await tester.tap(selfCheckBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('vocab_batch_report_card')),
        findsOneWidget,
      );
      expect(find.textContaining('/20 matched'), findsOneWidget);

      // 6. Delete one added alias chip cleanly via delete icon and verify SQLite removal.
      final chipKey = ValueKey<String>(
        'vocab_alias_chip_${savedAliases.first.id}',
      );
      await tester.scrollUntilVisible(
        find.byKey(chipKey),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final chipDeleteKey = ValueKey<String>(
        'vocab_alias_delete_${savedAliases.first.id}',
      );
      await tester.ensureVisible(find.byKey(chipDeleteKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chipDeleteKey));
      await tester.pumpAndSettle();

      final remainingAliases = await productRepo.listAliasesForProduct(sugar.id);
      expect(remainingAliases.length, 1);
    },
  );
}
