// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/voice_draft_sheet.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

VoiceProductCandidate _candidate(
  int id,
  String name, {
  String unit = 'kg',
  int pricePaise = 4400,
  String? localName,
  List<String> aliases = const <String>[],
}) {
  return VoiceProductCandidate(
    product: ProductRow(
      id: id,
      name: name,
      localName: localName,
      unit: unit,
      pricePaise: pricePaise,
      costPaise: null,
      barcode: null,
      stockQty: 10000,
      lowStockQty: 500,
      imagePath: null,
      active: true,
    ),
    aliases: aliases,
  );
}

void main() {
  group('Phase 82 VoiceCommandParser unit tests', () {
    final sugar = _candidate(
      1,
      'Sugar',
      unit: 'kg',
      pricePaise: 4400,
      localName: 'Cheeni',
      aliases: const <String>['chini', 'शक्कर'],
    );
    final rice = _candidate(
      2,
      'Basmati Rice',
      unit: 'kg',
      pricePaise: 9000,
      localName: 'Chawal',
    );
    final soap = _candidate(
      3,
      'Bath Soap',
      unit: 'piece',
      pricePaise: 3000,
      aliases: const <String>['sabun', 'soap'],
    );

    test('parses removal, undo, and clear-all utterances cleanly', () {
      expect(
        VoiceCommandParser.parse('cheeni hatao'),
        isA<VoiceRemoveItemCommand>()
            .having((c) => c.targetTerm, 'targetTerm', 'cheeni'),
      );
      expect(
        VoiceCommandParser.parse('remove rice'),
        isA<VoiceRemoveItemCommand>()
            .having((c) => c.targetTerm, 'targetTerm', 'rice'),
      );
      expect(
        VoiceCommandParser.parse('undo'),
        isA<VoiceRemoveItemCommand>()
            .having((c) => c.removeLastWhenNoTarget, 'removeLastWhenNoTarget', isTrue),
      );
      expect(
        VoiceCommandParser.parse('sab hatao'),
        isA<VoiceClearDraftCommand>(),
      );
      expect(
        VoiceCommandParser.parse('clear all'),
        isA<VoiceClearDraftCommand>(),
      );
      expect(VoiceCommandParser.parse('aadha kilo cheeni'), isNull);
    });

    test('applies removal and "do nahi ek kilo" replacement edits cleanly', () {
      final initial = <StagedVoiceDraftSnapshot>[
        StagedVoiceDraftSnapshot(candidate: sugar, qty: 2000),
        StagedVoiceDraftSnapshot(candidate: soap, qty: 2),
        StagedVoiceDraftSnapshot(candidate: rice, qty: 2000),
      ];

      // Replace quantity on last item ("do nahi ek kilo").
      final replaceCmd = VoiceCommandParser.parse('do nahi ek kilo');
      expect(replaceCmd, isA<VoiceReplaceQuantityCommand>());
      final afterReplace = VoiceCommandParser.applyCommand(
        replaceCmd!,
        currentDrafts: initial,
      );
      expect(afterReplace.applied, isTrue);
      expect(afterReplace.drafts[2].qty, 1000);

      // Explicit product edit ("change sugar to 500 g").
      final editSugar = VoiceCommandParser.parse('change sugar to 500 g');
      expect(editSugar, isA<VoiceReplaceQuantityCommand>());
      final afterSugarEdit = VoiceCommandParser.applyCommand(
        editSugar!,
        currentDrafts: afterReplace.drafts,
      );
      expect(afterSugarEdit.applied, isTrue);
      expect(afterSugarEdit.drafts[0].qty, 500);

      // Incremental decrease ("soap 1 packet kam karo").
      final reduceSoap = VoiceCommandParser.parse('soap 1 packet kam karo');
      expect(reduceSoap, isA<VoiceAdjustQuantityCommand>());
      final afterSoapReduce = VoiceCommandParser.applyCommand(
        reduceSoap!,
        currentDrafts: afterSugarEdit.drafts,
      );
      expect(afterSoapReduce.applied, isTrue);
      expect(afterSoapReduce.drafts[1].qty, 1);

      // Remove targeted item ("cheeni hatao").
      final removeSugar = VoiceCommandParser.parse('cheeni hatao');
      final afterRemove = VoiceCommandParser.applyCommand(
        removeSugar!,
        currentDrafts: afterSoapReduce.drafts,
      );
      expect(afterRemove.applied, isTrue);
      expect(
        afterRemove.drafts.map((d) => d.candidate.product.id).toList(),
        equals(<int>[3, 2]),
      );

      // Reducing soap again below zero removes it cleanly.
      final dropSoap = VoiceCommandParser.parse('soap kam karo');
      final afterDrop = VoiceCommandParser.applyCommand(
        dropSoap!,
        currentDrafts: afterRemove.drafts,
      );
      expect(afterDrop.applied, isTrue);
      expect(afterDrop.drafts.single.candidate.product.id, 2);
    });
  });

  group('Phase 82 VoiceDraftSheet undo & edit widget flow', () {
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

    testWidgets(
      'stages batch items then executes "sugar hatao" and "do nahi ek packet" inside VoiceDraftSheet before confirm',
      (WidgetTester tester) async {
        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            localName: 'Cheeni',
            unit: ProductUnit.kg,
            pricePaise: 4400,
          ),
        );
        final soap = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Soap',
            localName: 'Sabun',
            unit: ProductUnit.piece,
            pricePaise: 3000,
          ),
        );

        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: VoiceDraftSheet(
                  initialTranscript: '1 kg cheeni aur do packet sabun',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sugar'), findsOneWidget);
        expect(find.text('Soap'), findsOneWidget);

        // Execute undo command on staged drafts: remove Sugar.
        await tester.enterText(
          find.byKey(const ValueKey<String>('voice_transcript_input')),
          'cheeni hatao',
        );
        await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Sugar'), findsNothing);
        expect(find.text('Soap'), findsOneWidget);
        expect(find.text('Removed Sugar from draft.'), findsOneWidget);

        // Replace Soap quantity from 2 pcs -> 1 pc ("do nahi ek packet").
        await tester.enterText(
          find.byKey(const ValueKey<String>('voice_transcript_input')),
          'do nahi ek packet',
        );
        await tester.tap(find.byKey(const ValueKey<String>('voice_parse_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Updated Soap to 1 pc.'), findsOneWidget);

        // Verify CartNotifier stays empty until Confirm Item is tapped (`V2`).
        final container = ProviderScope.containerOf(
          tester.element(find.byType(VoiceDraftSheet)),
        );
        expect(container.read(cartProvider).lines, isEmpty);

        await tester.tap(
          find.byKey(const ValueKey<String>('voice_draft_confirm_btn')),
        );
        await tester.pumpAndSettle();

        final lines = container.read(cartProvider).lines;
        expect(lines, hasLength(1));
        expect(lines.single.productId, soap.id);
        expect(lines.single.qty, 1);
        expect(sugar.id, isPositive);
      },
    );
  });
}
