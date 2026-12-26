// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors
// ignore_for_file: file_names

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _buildProduct({
  required int id,
  required String name,
  String? localName,
  required ProductUnit unit,
  required int pricePaise,
  bool active = true,
}) {
  return ProductRow(
    id: id,
    name: name,
    localName: localName,
    unit: unit.dbValue,
    pricePaise: pricePaise,
    stockQty: 50000,
    lowStockQty: 500,
    active: active,
  );
}

void main() {
  final sugar = VoiceProductCandidate(
    product: _buildProduct(
      id: 1,
      name: 'Sugar',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      pricePaise: 4400,
    ),
    aliases: const <String>['cheeni', 'chini', 'shakkar', 'sakkar'],
  );

  final milk = VoiceProductCandidate(
    product: _buildProduct(
      id: 2,
      name: 'Fresh Milk',
      localName: 'दूध',
      unit: ProductUnit.litre,
      pricePaise: 6400,
    ),
    aliases: const <String>['doodh', 'milk', 'dudh'],
  );

  final oil = VoiceProductCandidate(
    product: _buildProduct(
      id: 3,
      name: 'Mustard Oil',
      localName: 'सरसों तेल',
      unit: ProductUnit.litre,
      pricePaise: 16000,
    ),
    aliases: const <String>['tel', 'oil', 'sarson oil', 'sarso tel'],
  );

  final atta = VoiceProductCandidate(
    product: _buildProduct(
      id: 4,
      name: 'Wheat Atta',
      localName: 'आटा',
      unit: ProductUnit.kg,
      pricePaise: 4000,
    ),
    aliases: const <String>['atta', 'aata', 'gehu atta'],
  );

  final salt = VoiceProductCandidate(
    product: _buildProduct(
      id: 5,
      name: 'Tata Salt',
      localName: 'नमक',
      unit: ProductUnit.kg,
      pricePaise: 2800,
    ),
    aliases: const <String>['namak', 'salt', 'tata namak'],
  );

  final haldi = VoiceProductCandidate(
    product: _buildProduct(
      id: 6,
      name: 'Haldi Powder',
      localName: 'हल्दी',
      unit: ProductUnit.kg,
      pricePaise: 20000,
    ),
    aliases: const <String>['haldi', 'turmeric'],
  );

  final soap = VoiceProductCandidate(
    product: _buildProduct(
      id: 7,
      name: 'Dettol Soap',
      localName: 'साबुन',
      unit: ProductUnit.piece,
      pricePaise: 3500,
    ),
    aliases: const <String>['sabun', 'soap', 'dettol'],
  );

  final biscuit = VoiceProductCandidate(
    product: _buildProduct(
      id: 8,
      name: 'Parle-G',
      localName: 'बिस्कुट',
      unit: ProductUnit.piece,
      pricePaise: 1000,
    ),
    aliases: const <String>['biscuit', 'parle', 'parle g'],
  );

  final basmati = VoiceProductCandidate(
    product: _buildProduct(
      id: 9,
      name: 'Basmati Chawal',
      localName: 'बासमती चावल',
      unit: ProductUnit.kg,
      pricePaise: 11000,
    ),
    aliases: const <String>['basmati rice', 'chawal', 'rice'],
  );

  final kolam = VoiceProductCandidate(
    product: _buildProduct(
      id: 10,
      name: 'Kolam Chawal',
      localName: 'कोलम चावल',
      unit: ProductUnit.kg,
      pricePaise: 7800,
    ),
    aliases: const <String>['kolam rice', 'chawal', 'rice'],
  );

  final toorDal = VoiceProductCandidate(
    product: _buildProduct(
      id: 11,
      name: 'Toor Dal',
      localName: 'तूर दाल',
      unit: ProductUnit.kg,
      pricePaise: 15000,
    ),
    aliases: const <String>['arhar dal', 'dal', 'daal'],
  );

  final moongDal = VoiceProductCandidate(
    product: _buildProduct(
      id: 12,
      name: 'Moong Dal',
      localName: 'मूंग दाल',
      unit: ProductUnit.kg,
      pricePaise: 13000,
    ),
    aliases: const <String>['moong', 'dal', 'daal'],
  );

  final inactiveTea = VoiceProductCandidate(
    product: _buildProduct(
      id: 13,
      name: 'Green Tea',
      localName: 'चाय',
      unit: ProductUnit.kg,
      pricePaise: 40000,
      active: false,
    ),
    aliases: const <String>['chai', 'tea'],
  );

  final catalog = <VoiceProductCandidate>[
    sugar,
    milk,
    oil,
    atta,
    salt,
    haldi,
    soap,
    biscuit,
    basmati,
    kolam,
    toorDal,
    moongDal,
    inactiveTea,
  ];

  // Single-item unambiguous corpus covering V1 + V6 + T15 (37 utterances).
  final exactCorpus = <({
    String phrase,
    int productId,
    int qty,
    int? lockedBudgetPaise,
  })>[
    // Hindi / Hinglish weight fractions & metric weights
    (phrase: 'pav kilo cheeni', productId: 1, qty: 250, lockedBudgetPaise: null),
    (phrase: 'aadha kilo sugar', productId: 1, qty: 500, lockedBudgetPaise: null),
    (phrase: 'pauna kilo shakkar', productId: 1, qty: 750, lockedBudgetPaise: null),
    (phrase: 'sava kilo cheeni', productId: 1, qty: 1250, lockedBudgetPaise: null),
    (phrase: 'dedh kilo atta', productId: 4, qty: 1500, lockedBudgetPaise: null),
    (phrase: 'dhai kilo aata', productId: 4, qty: 2500, lockedBudgetPaise: null),
    (phrase: 'sava do kilo cheeni', productId: 1, qty: 2250, lockedBudgetPaise: null),
    (phrase: 'paune teen kilo atta', productId: 4, qty: 2750, lockedBudgetPaise: null),
    (phrase: 'sadhe teen kilo sugar', productId: 1, qty: 3500, lockedBudgetPaise: null),
    (phrase: 'ek kilo namak', productId: 5, qty: 1000, lockedBudgetPaise: null),
    (phrase: '250g haldi', productId: 6, qty: 250, lockedBudgetPaise: null),
    (phrase: '500 gm atta', productId: 4, qty: 500, lockedBudgetPaise: null),
    (phrase: '2kg cheeni do', productId: 1, qty: 2000, lockedBudgetPaise: null),
    (phrase: '2 and a half kg sugar', productId: 1, qty: 2500, lockedBudgetPaise: null),
    (phrase: 'ek kilo basmati chawal', productId: 9, qty: 1000, lockedBudgetPaise: null),
    // Volume phrases (ml / litre)
    (phrase: 'pav litre doodh', productId: 2, qty: 250, lockedBudgetPaise: null),
    (phrase: 'aadha litre doodh', productId: 2, qty: 500, lockedBudgetPaise: null),
    (phrase: 'dedh litre milk', productId: 2, qty: 1500, lockedBudgetPaise: null),
    (phrase: '250 ml tel', productId: 3, qty: 250, lockedBudgetPaise: null),
    (phrase: '1 litre sarson oil', productId: 3, qty: 1000, lockedBudgetPaise: null),
    (phrase: '500ml doodh', productId: 2, qty: 500, lockedBudgetPaise: null),
    // Piece / packed item counts
    (phrase: 'do packet parle', productId: 8, qty: 2, lockedBudgetPaise: null),
    (phrase: 'teen piece dettol soap', productId: 7, qty: 3, lockedBudgetPaise: null),
    (phrase: '5pcs soap', productId: 7, qty: 5, lockedBudgetPaise: null),
    (phrase: 'pachas biscuit', productId: 8, qty: 50, lockedBudgetPaise: null),
    (phrase: 'das sabun', productId: 7, qty: 10, lockedBudgetPaise: null),
    (phrase: 'twenty five packet parle g', productId: 8, qty: 25, lockedBudgetPaise: null),
    // Devanagari numerals and Hindi words
    (phrase: '२.५ किलो चीनी', productId: 1, qty: 2500, lockedBudgetPaise: null),
    (phrase: '५०० ग्राम हल्दी', productId: 6, qty: 500, lockedBudgetPaise: null),
    (phrase: '१.५ लीटर दूध', productId: 2, qty: 1500, lockedBudgetPaise: null),
    (phrase: 'दो किलो आटा', productId: 4, qty: 2000, lockedBudgetPaise: null),
    (phrase: 'आधा किलो नमक', productId: 5, qty: 500, lockedBudgetPaise: null),
    (phrase: 'चार पीस साबुन', productId: 7, qty: 4, lockedBudgetPaise: null),
    (phrase: 'तीन पैकेट बिस्कुट', productId: 8, qty: 3, lockedBudgetPaise: null),
    // Rupee-budget phrases (T15 / V6)
    (phrase: '20 rupaye ki cheeni', productId: 1, qty: 455, lockedBudgetPaise: 2000),
    (phrase: '₹20 sugar', productId: 1, qty: 455, lockedBudgetPaise: 2000),
    (phrase: 'rs. 20 shakkar', productId: 1, qty: 455, lockedBudgetPaise: 2000),
    (phrase: 'बीस रुपये की चीनी', productId: 1, qty: 455, lockedBudgetPaise: 2000),
    (phrase: '50 ka tel', productId: 3, qty: 313, lockedBudgetPaise: 5000),
    (phrase: '₹100 atta', productId: 4, qty: 2500, lockedBudgetPaise: 10000),
    (phrase: '₹12.50 doodh', productId: 2, qty: 195, lockedBudgetPaise: 1250),
    (phrase: '30 rupaye ki haldi', productId: 6, qty: 150, lockedBudgetPaise: 3000),
  ];

  // Ambiguous catalog stem corpus (V3 - 4 utterances).
  final ambiguousChoiceCorpus = <({
    String phrase,
    List<int> candidateIds,
    int qty,
    int? lockedBudgetPaise,
  })>[
    (
      phrase: '1 kilo chawal',
      candidateIds: <int>[9, 10],
      qty: 1000,
      lockedBudgetPaise: null,
    ),
    (
      phrase: 'aadha kilo rice',
      candidateIds: <int>[9, 10],
      qty: 500,
      lockedBudgetPaise: null,
    ),
    (
      phrase: '500g dal',
      candidateIds: <int>[12, 11],
      qty: 500,
      lockedBudgetPaise: null,
    ),
    (
      phrase: 'एक किलो चावल',
      candidateIds: <int>[9, 10],
      qty: 1000,
      lockedBudgetPaise: null,
    ),
  ];

  // Non-guessing rejection corpus (V4 - 8 utterances).
  final safetyRejectionCorpus = <({
    String phrase,
    VoiceAmbiguityReason reason,
  })>[
    (phrase: 'cheeni do', reason: VoiceAmbiguityReason.missingQuantity),
    (phrase: 'sugar', reason: VoiceAmbiguityReason.missingQuantity),
    (phrase: 'do cheeni', reason: VoiceAmbiguityReason.incompatibleUnitOrQuantity),
    (phrase: '500 ml cheeni', reason: VoiceAmbiguityReason.incompatibleUnitOrQuantity),
    (phrase: '₹20 sabun', reason: VoiceAmbiguityReason.incompatibleUnitOrQuantity),
    (phrase: 'dedh kilo', reason: VoiceAmbiguityReason.missingProduct),
    (phrase: '1 kilo chai', reason: VoiceAmbiguityReason.unknownProduct),
    (phrase: '   ', reason: VoiceAmbiguityReason.emptyUtterance),
  ];

  // Multi-item batch utterance corpus (V7, T16 - 5 multi-item batches = 13 item checks).
  final batchCorpus = <({
    String transcript,
    int expectedSegments,
    List<int> expectedResolvedIds,
    List<int> expectedResolvedQtys,
  })>[
    (
      transcript: 'aadha kilo cheeni aur do packet soap',
      expectedSegments: 2,
      expectedResolvedIds: <int>[1, 7],
      expectedResolvedQtys: <int>[500, 2],
    ),
    (
      transcript: '20 rupaye ki cheeni aur teen piece sabun phir 500 ml doodh',
      expectedSegments: 3,
      expectedResolvedIds: <int>[1, 7, 2],
      expectedResolvedQtys: <int>[455, 3, 500],
    ),
    (
      transcript: '2 and a half kg atta aur 1 kilo namak',
      expectedSegments: 2,
      expectedResolvedIds: <int>[4, 5],
      expectedResolvedQtys: <int>[2500, 1000],
    ),
    (
      transcript: '250g haldi और 1 litre tel, 5 biscuit',
      expectedSegments: 3,
      expectedResolvedIds: <int>[6, 3, 8],
      expectedResolvedQtys: <int>[250, 1000, 5],
    ),
    (
      transcript: 'एक किलो चीनी फिर दो पीस साबुन',
      expectedSegments: 2,
      expectedResolvedIds: <int>[1, 7],
      expectedResolvedQtys: <int>[1000, 2],
    ),
  ];

  group('TST §5 Deterministic 50+ Phrase Voice Corpus Benchmark', () {
    test('corpus contains >= 50 spoken phrases across V1-V7 scenarios', () {
      final totalPhrases = exactCorpus.length +
          ambiguousChoiceCorpus.length +
          safetyRejectionCorpus.length +
          batchCorpus.length;
      expect(totalPhrases, greaterThanOrEqualTo(55));
    });

    test('V1, V6 & T15: resolves 42 Hindi/Hinglish/Devanagari weight & budget phrases',
        () {
      for (final entry in exactCorpus) {
        final result = VoicePhraseParser.parseSingle(
          entry.phrase,
          candidates: catalog,
        );
        expect(
          result,
          isA<VoiceParsedSegment>(),
          reason: 'Expected resolved segment for "${entry.phrase}", got $result',
        );
        final parsed = result as VoiceParsedSegment;
        expect(
          parsed.candidate.product.id,
          entry.productId,
          reason: 'Unexpected product for "${entry.phrase}"',
        );
        expect(
          parsed.qty,
          entry.qty,
          reason: 'Unexpected qty for "${entry.phrase}"',
        );
        expect(
          parsed.lockedBudgetPaise,
          entry.lockedBudgetPaise,
          reason: 'Unexpected budget lock for "${entry.phrase}"',
        );
        expect(parsed.isBudgetLocked, entry.lockedBudgetPaise != null);

        if (entry.lockedBudgetPaise != null) {
          expect(
            qtyFromBudgetPaise(
              entry.lockedBudgetPaise!,
              parsed.candidate.product.pricePaise,
            ),
            parsed.qty,
          );
        }
      }
    });

    test('V3: ambiguous item stems present ranked options without auto-selecting',
        () {
      for (final entry in ambiguousChoiceCorpus) {
        final result = VoicePhraseParser.parseSingle(
          entry.phrase,
          candidates: catalog,
        );
        expect(
          result,
          isA<VoiceChoiceSegment>(),
          reason: 'Expected VoiceChoiceSegment for "${entry.phrase}"',
        );
        final choice = result as VoiceChoiceSegment;
        expect(
          choice.matches.map((VoiceProductMatch m) => m.candidate.product.id),
          entry.candidateIds,
        );
        expect(
          choice.matches.every((VoiceProductMatch m) => m.qty == entry.qty),
          isTrue,
        );
      }
    });

    test('V4: unclear quantities, unit mismatches, missing items, or inactive goods never guess',
        () {
      for (final entry in safetyRejectionCorpus) {
        final result = VoicePhraseParser.parseSingle(
          entry.phrase,
          candidates: catalog,
        );
        expect(
          result,
          isA<AmbiguousVoiceSegment>(),
          reason: 'Expected AmbiguousVoiceSegment for "${entry.phrase}"',
        );
        final rejected = result as AmbiguousVoiceSegment;
        expect(
          rejected.reason,
          entry.reason,
          reason: 'Unexpected reason for "${entry.phrase}"',
        );
      }
    });

    test('V7 & T16: multi-item Hindi/Hinglish batches split cleanly without breaking compound fractions',
        () {
      for (final batch in batchCorpus) {
        final items = VoiceBatchSplitter.split(
          batch.transcript,
          candidates: catalog,
        );
        expect(items.length, batch.expectedSegments);
        for (var i = 0; i < items.length; i++) {
          expect(items[i].isResolved, isTrue);
          final parsed = items[i].result as VoiceParsedSegment;
          expect(parsed.candidate.product.id, batch.expectedResolvedIds[i]);
          expect(parsed.qty, batch.expectedResolvedQtys[i]);
        }
      }

      // Mixed batch containing a resolved item, ambiguous choice, and unknown item (`V3` + `V4` + `V7`).
      final mixed = VoiceBatchSplitter.split(
        'aadha kilo cheeni aur 1 kilo chawal aur 1 kilo chai',
        candidates: catalog,
      );
      expect(mixed.length, 3);
      expect(mixed[0].result, isA<VoiceParsedSegment>());
      expect(mixed[1].result, isA<VoiceChoiceSegment>());
      expect(mixed[2].result, isA<AmbiguousVoiceSegment>());
    });

    test('U7: spoken TTS confirmation aligns with parsed weight and budget-locked segments',
        () {
      final parsedWeight = VoicePhraseParser.parseSingle(
        'pav kilo cheeni',
        candidates: catalog,
      ) as VoiceParsedSegment;
      final weightPaise = lineTotalPaise(
        parsedWeight.candidate.product.pricePaise,
        parsedWeight.qty,
        parsedWeight.unit,
      );
      expect(weightPaise, 1100);
      expect(
        CounterTtsFormatter.formatLineTally(
          CounterTtsLineItem(
            name: parsedWeight.candidate.product.name,
            qty: parsedWeight.qty,
            unit: parsedWeight.unit,
            totalPaise: weightPaise,
          ),
          language: 'en',
        ),
        'Sugar, 250 gram, 11 rupees',
      );

      final parsedBudget = VoicePhraseParser.parseSingle(
        '20 rupaye ki cheeni',
        candidates: catalog,
      ) as VoiceParsedSegment;
      expect(
        CounterTtsFormatter.formatConfirmedBatchSummary(
          lines: <CounterTtsLineItem>[
            CounterTtsLineItem(
              name: parsedBudget.candidate.product.name,
              qty: parsedBudget.qty,
              unit: parsedBudget.unit,
              totalPaise: parsedBudget.lockedBudgetPaise!,
            ),
          ],
          cartTotalPaise: 2000,
          language: 'hi',
        ),
        'Sugar, 455 ग्राम, 20 रुपये, कुल 20 रुपये',
      );
    });
  });
}
