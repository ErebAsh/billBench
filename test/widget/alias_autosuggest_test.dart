// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/alias_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/widgets/voice_draft_sheet.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late AliasRepository aliasRepo;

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
    aliasRepo = AliasRepository(
      productRepository: productRepo,
      correctionStore: InMemoryAliasCorrectionStore(),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Phase 86 AliasRepository triggers once on 2nd correction and avoids re-prompting', () async {
    final sugar = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 4400,
      ),
    );

    final first = await aliasRepo.recordManualCorrection(
      spokenTerm: 'safed',
      product: sugar,
    );
    expect(first!.correctionCount, 1);
    expect(first.shouldPromptAutoSuggest, isFalse);

    final second = await aliasRepo.recordManualCorrection(
      spokenTerm: 'safed',
      product: sugar,
    );
    expect(second!.correctionCount, 2);
    expect(second.shouldPromptAutoSuggest, isTrue);

    await aliasRepo.dismissAutoSuggest(
      spokenTerm: 'safed',
      productId: sugar.id,
    );

    final third = await aliasRepo.recordManualCorrection(
      spokenTerm: 'safed',
      product: sugar,
    );
    expect(third!.shouldPromptAutoSuggest, isFalse);
  });

  testWidgets(
    'Phase 86: VoiceDraftSheet auto-suggest banner stays hidden on 1st correction, appears on 2nd correction, and saves to product_aliases',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );

      final correctionStore = InMemoryAliasCorrectionStore();

      tester.view.physicalSize = const Size(420, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            aliasCorrectionStoreProvider.overrideWithValue(correctionStore),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: VoiceDraftSheet(initialTranscript: '1 kg safed'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1st manual correction of 'safed' -> Sugar.
      await tester.tap(
        find.byKey(const ValueKey<String>('voice_card_change_item_btn_0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('search_result_product_${sugar.id}')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('voice_alias_autosuggest_banner')),
        findsNothing,
      );

      // Trigger 2nd correction of 'safed' -> Sugar without accepting inline U1 offer yet.
      await tester.enterText(
        find.byKey(const ValueKey<String>('voice_transcript_input')),
        '2 kg safed',
      );
      await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_card_change_item_btn_0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('search_result_product_${sugar.id}')),
      );
      await tester.pumpAndSettle();

      // 2nd correction triggers Phase 86 auto-suggest prompt!
      expect(
        find.byKey(const ValueKey<String>('voice_alias_autosuggest_banner')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('voice_alias_autosuggest_save_btn')),
      );
      await tester.pumpAndSettle();

      final aliases = await productRepo.listAliasesForProduct(sugar.id);
      expect(aliases, hasLength(1));
      expect(aliases.single.alias, 'safed');

      // Re-parsing "500 g safed" now auto-resolves straight to Sugar via saved alias!
      final parsed = VoicePhraseParser.parseSingle(
        '500 g safed',
        candidates: <VoiceProductCandidate>[
          VoiceProductCandidate(product: sugar, aliases: <String>['safed']),
        ],
      );
      expect(parsed, isA<VoiceParsedSegment>());
      expect((parsed as VoiceParsedSegment).candidate.product.id, sugar.id);
      expect(parsed.qty, 500);
    },
  );
}
