// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/quick_items_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/voice_draft_sheet.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTtsDriver implements CounterTtsDriver {
  final List<String> spokenPhrases = <String>[];

  @override
  Future<void> setLanguage(String localeTag) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    spokenPhrases.add(text);
  }

  @override
  Future<void> stop() async {}
}

void main() {
  group('Phase 85 PriceQueryParser unit tests', () {
    final sugar = VoiceProductCandidate(
      product: const ProductRow(
        id: 1,
        name: 'Sugar',
        localName: 'Cheeni',
        unit: 'kg',
        pricePaise: 4400,
        costPaise: null,
        barcode: null,
        stockQty: 5000,
        lowStockQty: 500,
        imagePath: null,
        active: true,
      ),
    );
    final oil = VoiceProductCandidate(
      product: const ProductRow(
        id: 2,
        name: 'Mustard Oil',
        localName: 'Sarson Tel',
        unit: 'litre',
        pricePaise: 17500,
        costPaise: null,
        barcode: null,
        stockQty: 5000,
        lowStockQty: 500,
        imagePath: null,
        active: true,
      ),
    );
    final candidates = <VoiceProductCandidate>[sugar, oil];

    test('detects Hindi/Hinglish/English price inquiries without misclassifying orders', () {
      final res1 = PriceQueryParser.parse(
        'cheeni ka bhav kya hai',
        candidates: candidates,
      );
      expect(res1, isA<PriceQueryMatch>());
      expect((res1 as PriceQueryMatch).candidate.product.id, 1);
      expect(res1.formatSpokenReply(language: 'en'), contains('44 rupees per kilo'));
      expect(res1.formatSpokenReply(language: 'hi'), contains('44 रुपये प्रति किलो'));

      final res2 = PriceQueryParser.parse(
        'how much is mustard oil',
        candidates: candidates,
      );
      expect(res2, isA<PriceQueryMatch>());
      expect((res2 as PriceQueryMatch).candidate.product.id, 2);

      // Normal order utterances must NOT trigger price inquiry.
      expect(
        PriceQueryParser.parse('20 rupaye ki cheeni', candidates: candidates),
        isNull,
      );
      expect(
        PriceQueryParser.parse('1 kg sugar', candidates: candidates),
        isNull,
      );
    });
  });

  group('Phase 85 QuickItemsBar & Spoken Price-Check widget tests', () {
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
        language: 'en',
        pin: '1234',
      );
      productRepo = ProductRepository(db: db);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'pins up to 12 items in custom order on QuickItemsBar and speaks price queries without mutating cart',
      (WidgetTester tester) async {
        final created = <ProductRow>[];
        for (var i = 1; i <= 14; i++) {
          created.add(
            await productRepo.upsertProduct(
              ProductUpsertInput(
                name: i == 14 ? 'Sugar' : 'Item ${i.toString().padLeft(2, '0')}',
                localName: i == 14 ? 'Cheeni' : null,
                unit: ProductUnit.kg,
                pricePaise: 4400,
              ),
            ),
          );
        }

        final ttsDriver = _FakeTtsDriver();
        final ttsService = CounterTtsService(
          driver: ttsDriver,
          isEnabled: () => false, // Muted counter tally still permits explicit price-check!
          resolveSpeechRate: () => 0.45,
          resolveLanguage: () => 'en',
        );

        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        ProductRow? tappedProduct;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              quickItemsStoreProvider.overrideWithValue(
                InMemoryQuickItemsStore(),
              ),
              counterTtsServiceProvider.overrideWithValue(ttsService),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: Column(
                  children: [
                    QuickItemsBar(
                      products: created,
                      onProductTap: (ProductRow p) => tappedProduct = p,
                      onAddProduct: () {},
                    ),
                    const Expanded(
                      child: VoiceDraftSheet(
                        initialTranscript: 'cheeni ka bhav kya hai',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Price inquiry spoke back rate without touching cart!
        expect(ttsDriver.spokenPhrases, hasLength(1));
        expect(ttsDriver.spokenPhrases.single, contains('Sugar is 44 rupees per kilo'));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(QuickItemsBar)),
        );
        expect(container.read(cartProvider).lines, isEmpty);

        // Customize pins: pin Sugar (#14) and Item 13 (#13), move Item 13 above Sugar -> Item 13 renders first.
        final quickNotifier = container.read(pinnedQuickItemsProvider.notifier);
        final sugar = created.last;
        final item13 = created[12];
        await quickNotifier.togglePin(sugar.id);
        await quickNotifier.togglePin(item13.id);
        await quickNotifier.moveUp(item13.id);

        // Pinning beyond 12 items is capped at kMaxPinnedQuickItems (12).
        for (var i = 0; i < 12; i++) {
          await quickNotifier.togglePin(created[i].id);
        }
        expect(container.read(pinnedQuickItemsProvider), hasLength(kMaxPinnedQuickItems));
        expect(await quickNotifier.togglePin(created[11].id), isFalse);

        await tester.pumpAndSettle();

        // Verify Item 13 chip is leftmost (smallest X coordinate) ahead of Sugar.
        final item13X = tester
            .getTopLeft(find.byKey(ValueKey<String>('quick_item_chip_${item13.id}')))
            .dx;
        final sugarX = tester
            .getTopLeft(find.byKey(ValueKey<String>('quick_item_chip_${sugar.id}')))
            .dx;
        expect(item13X, lessThan(sugarX));

        final sugarChip =
            find.byKey(ValueKey<String>('quick_item_chip_${sugar.id}'));
        await tester.ensureVisible(sugarChip);
        await tester.pumpAndSettle();
        await tester.tap(sugarChip);
        expect(tappedProduct?.id, sugar.id);
        expect(container.read(cartProvider).lines, isEmpty);
      },
    );
  });
}
