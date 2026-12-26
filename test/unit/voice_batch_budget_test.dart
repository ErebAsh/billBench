// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _product({
  required int id,
  required String name,
  String? localName,
  required ProductUnit unit,
  required int pricePaise,
}) {
  return ProductRow(
    id: id,
    name: name,
    localName: localName,
    unit: unit.dbValue,
    pricePaise: pricePaise,
    stockQty: 10000,
    lowStockQty: 500,
    active: true,
  );
}

void main() {
  final sugar = VoiceProductCandidate(
    product: _product(
      id: 1,
      name: 'Sugar',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      pricePaise: 4400,
    ),
    aliases: const <String>['cheeni', 'chini', 'shakkar'],
  );

  final milk = VoiceProductCandidate(
    product: _product(
      id: 2,
      name: 'Fresh Milk',
      localName: 'दूध',
      unit: ProductUnit.litre,
      pricePaise: 6400,
    ),
    aliases: const <String>['doodh', 'milk'],
  );

  final oil = VoiceProductCandidate(
    product: _product(
      id: 3,
      name: 'Mustard Oil',
      localName: 'तेल',
      unit: ProductUnit.litre,
      pricePaise: 16000,
    ),
    aliases: const <String>['tel', 'oil'],
  );

  final biscuit = VoiceProductCandidate(
    product: _product(
      id: 4,
      name: 'Parle-G',
      localName: 'बिस्कुट',
      unit: ProductUnit.piece,
      pricePaise: 1000,
    ),
    aliases: const <String>['biscuit', 'parle'],
  );

  final catalog = <VoiceProductCandidate>[sugar, milk, oil, biscuit];

  test('T15 & V6: parses rupee-budget phrases into locked paise and rounded g/ml',
      () {
    // Canonical T15 spec example: "20 rupaye ki cheeni" at ₹44/kg -> 455 g @ ₹20.00.
    for (final phrase in const <String>[
      '20 rupaye ki cheeni',
      '₹20 sugar',
      'rs. 20 shakkar',
      'बीस रुपये की चीनी',
      '20 ki cheeni',
    ]) {
      final result = VoicePhraseParser.parseSingle(phrase, candidates: catalog);
      expect(
        result,
        isA<VoiceParsedSegment>(),
        reason: 'Expected budget segment for "$phrase", got $result',
      );
      final parsed = result as VoiceParsedSegment;
      expect(parsed.candidate.product.id, sugar.product.id);
      expect(parsed.qty, 455);
      expect(parsed.isBudgetLocked, isTrue);
      expect(parsed.lockedBudgetPaise, 2000);
    }

    // Litre item budget: ₹50 oil @ ₹160/L -> (5000*1000 + 8000) ~/ 16000 = 313 ml.
    final oilBudget = VoicePhraseParser.parseSingle(
      '50 ka tel',
      candidates: catalog,
    );
    expect(oilBudget, isA<VoiceParsedSegment>());
    final oilParsed = oilBudget as VoiceParsedSegment;
    expect(oilParsed.qty, 313);
    expect(oilParsed.isBudgetLocked, isTrue);
    expect(oilParsed.lockedBudgetPaise, 5000);

    // Decimal rupee budget: ₹12.50 milk @ ₹64/L -> 195 ml.
    final milkBudget = VoicePhraseParser.parseSingle(
      '₹12.50 doodh',
      candidates: catalog,
    );
    expect(milkBudget, isA<VoiceParsedSegment>());
    final milkParsed = milkBudget as VoiceParsedSegment;
    expect(milkParsed.qty, 195);
    expect(milkParsed.lockedBudgetPaise, 1250);

    // Piece items do not support fractional rupee-budget billing (`V4`).
    final pieceBudget = VoicePhraseParser.parseSingle(
      '20 rupaye ka parle',
      candidates: catalog,
    );
    expect(pieceBudget, isA<AmbiguousVoiceSegment>());
    expect(
      (pieceBudget as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.incompatibleUnitOrQuantity,
    );
  });

  test(
      'T16 & V7: VoiceBatchSplitter segments multi-item batches on aur/and/phir/commas while preserving compound fractions',
      () {
    // T16: 2-item batch with weight + budget lock.
    final twoItemBatch = VoiceBatchSplitter.split(
      '20 rupaye ki cheeni aur do packet parle',
      candidates: catalog,
    );
    expect(twoItemBatch.length, 2);
    expect(twoItemBatch[0].index, 0);
    expect(twoItemBatch[1].index, 1);

    final first = twoItemBatch[0].result as VoiceParsedSegment;
    expect(first.candidate.product.id, sugar.product.id);
    expect(first.qty, 455);
    expect(first.isBudgetLocked, isTrue);
    expect(first.lockedBudgetPaise, 2000);

    final second = twoItemBatch[1].result as VoiceParsedSegment;
    expect(second.candidate.product.id, biscuit.product.id);
    expect(second.qty, 2);
    expect(second.isBudgetLocked, isFalse);

    // Multi-conjunction batch with commas, `phir`, and compound fraction `"2 and a half"`.
    final complexBatch = VoiceBatchSplitter.split(
      '2 and a half kg sugar, 500 ml doodh phir ₹50 oil and cheeni',
      candidates: catalog,
    );
    expect(complexBatch.length, 4);

    final item0 = complexBatch[0].result as VoiceParsedSegment;
    expect(item0.candidate.product.id, sugar.product.id);
    expect(item0.qty, 2500);

    final item1 = complexBatch[1].result as VoiceParsedSegment;
    expect(item1.candidate.product.id, milk.product.id);
    expect(item1.qty, 500);

    final item2 = complexBatch[2].result as VoiceParsedSegment;
    expect(item2.candidate.product.id, oil.product.id);
    expect(item2.qty, 313);
    expect(item2.isBudgetLocked, isTrue);
    expect(item2.lockedBudgetPaise, 5000);

    // Missing quantity on last item stays cleanly isolated as AmbiguousVoiceSegment (`V4`).
    expect(complexBatch[3].result, isA<AmbiguousVoiceSegment>());
    expect(
      (complexBatch[3].result as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.missingQuantity,
    );
  });
}
