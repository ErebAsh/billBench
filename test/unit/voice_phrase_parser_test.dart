// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _product({
  required int id,
  required String name,
  String? localName,
  required ProductUnit unit,
  int pricePaise = 5000,
  bool active = true,
}) {
  return ProductRow(
    id: id,
    name: name,
    localName: localName,
    unit: unit.dbValue,
    pricePaise: pricePaise,
    stockQty: 10000,
    lowStockQty: 500,
    active: active,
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
    aliases: const <String>['cheeni', 'chini', 'shakkar', 'sakkar'],
  );

  final milk = VoiceProductCandidate(
    product: _product(
      id: 2,
      name: 'Fresh Milk',
      localName: 'दूध',
      unit: ProductUnit.litre,
      pricePaise: 6400,
    ),
    aliases: const <String>['doodh', 'milk', 'dudh'],
  );

  final oil = VoiceProductCandidate(
    product: _product(
      id: 3,
      name: 'Mustard Oil',
      localName: 'सरसों तेल',
      unit: ProductUnit.litre,
      pricePaise: 14500,
    ),
    aliases: const <String>['tel', 'sarson oil', 'sarso tel'],
  );

  final soap = VoiceProductCandidate(
    product: _product(
      id: 4,
      name: 'Dettol Soap',
      localName: 'साबुन',
      unit: ProductUnit.piece,
      pricePaise: 3500,
    ),
    aliases: const <String>['sabun', 'soap', 'dettol'],
  );

  final biscuit = VoiceProductCandidate(
    product: _product(
      id: 5,
      name: 'Parle-G',
      localName: 'बिस्कुट',
      unit: ProductUnit.piece,
      pricePaise: 1000,
    ),
    aliases: const <String>['biscuit', 'parle', 'parle g'],
  );

  final basmati = VoiceProductCandidate(
    product: _product(
      id: 6,
      name: 'Basmati Chawal',
      localName: 'बासमती चावल',
      unit: ProductUnit.kg,
      pricePaise: 11000,
    ),
    aliases: const <String>['basmati rice', 'chawal', 'rice'],
  );

  final kolam = VoiceProductCandidate(
    product: _product(
      id: 7,
      name: 'Kolam Chawal',
      localName: 'कोलम चावल',
      unit: ProductUnit.kg,
      pricePaise: 7800,
    ),
    aliases: const <String>['kolam rice', 'chawal', 'rice'],
  );

  final inactiveTea = VoiceProductCandidate(
    product: _product(
      id: 8,
      name: 'Green Tea',
      unit: ProductUnit.kg,
      pricePaise: 40000,
      active: false,
    ),
    aliases: const <String>['chai'],
  );

  final catalog = <VoiceProductCandidate>[
    sugar,
    milk,
    oil,
    soap,
    biscuit,
    basmati,
    kolam,
    inactiveTea,
  ];

  test(
      'V1: parses 25+ Hindi, Hinglish, Devanagari, fraction, and English quantity phrases accurately',
      () {
    final cases =
        <({String phrase, int expectedProductId, int expectedQty})>[
      (phrase: 'pav kilo cheeni', expectedProductId: 1, expectedQty: 250),
      (phrase: 'aadha kilo sugar', expectedProductId: 1, expectedQty: 500),
      (phrase: 'pauna kilo shakkar', expectedProductId: 1, expectedQty: 750),
      (phrase: 'sava kilo cheeni', expectedProductId: 1, expectedQty: 1250),
      (phrase: 'dedh kilo cheeni', expectedProductId: 1, expectedQty: 1500),
      (phrase: 'dhai kilo sugar', expectedProductId: 1, expectedQty: 2500),
      (phrase: 'sava do kilo cheeni', expectedProductId: 1, expectedQty: 2250),
      (phrase: 'paune teen kilo sugar', expectedProductId: 1, expectedQty: 2750),
      (phrase: 'sadhe teen kilo chini', expectedProductId: 1, expectedQty: 3500),
      (phrase: '२.५ किलो चीनी', expectedProductId: 1, expectedQty: 2500),
      (phrase: '५०० ग्राम चीनी', expectedProductId: 1, expectedQty: 500),
      (phrase: '500g sugar', expectedProductId: 1, expectedQty: 500),
      (phrase: '2kg cheeni do', expectedProductId: 1, expectedQty: 2000),
      (phrase: '2 and a half kg sugar', expectedProductId: 1, expectedQty: 2500),
      (phrase: 'ek kilo basmati chawal', expectedProductId: 6, expectedQty: 1000),
      (phrase: 'dedh litre doodh', expectedProductId: 2, expectedQty: 1500),
      (phrase: 'aadha litre milk', expectedProductId: 2, expectedQty: 500),
      (phrase: '250 ml doodh', expectedProductId: 2, expectedQty: 250),
      (phrase: '250ml tel', expectedProductId: 3, expectedQty: 250),
      (phrase: '1 litre sarson oil', expectedProductId: 3, expectedQty: 1000),
      (phrase: 'do packet biscuit', expectedProductId: 5, expectedQty: 2),
      (phrase: 'teen piece dettol soap', expectedProductId: 4, expectedQty: 3),
      (phrase: 'चार पीस साबुन', expectedProductId: 4, expectedQty: 4),
      (phrase: 'twenty five packet parle', expectedProductId: 5, expectedQty: 25),
      (phrase: '5pcs soap', expectedProductId: 4, expectedQty: 5),
      (phrase: 'pachas biscuit', expectedProductId: 5, expectedQty: 50),
    ];

    expect(cases.length, greaterThanOrEqualTo(25));

    for (final testCase in cases) {
      final result = VoicePhraseParser.parseSingle(
        testCase.phrase,
        candidates: catalog,
      );
      expect(
        result,
        isA<VoiceParsedSegment>(),
        reason: 'Expected parsed segment for "${testCase.phrase}", got $result',
      );
      final parsed = result as VoiceParsedSegment;
      expect(
        parsed.candidate.product.id,
        testCase.expectedProductId,
        reason: 'Wrong product for "${testCase.phrase}"',
      );
      expect(
        parsed.qty,
        testCase.expectedQty,
        reason: 'Wrong quantity for "${testCase.phrase}"',
      );
    }
  });

  test('V3: ambiguous product query ranks and returns multiple matching items',
      () {
    final result = VoicePhraseParser.parseSingle(
      '1 kilo chawal',
      candidates: catalog,
    );

    expect(result, isA<VoiceChoiceSegment>());
    final choice = result as VoiceChoiceSegment;
    expect(choice.matches.length, 2);
    expect(choice.matches.map((m) => m.candidate.product.id), <int>[6, 7]);
    expect(choice.matches.every((m) => m.qty == 1000), isTrue);
  });

  test(
      'V4: never guesses missing quantities, unit mismatches, or unknown items',
      () {
    final missingQty = VoicePhraseParser.parseSingle(
      'cheeni do',
      candidates: catalog,
    );
    expect(missingQty, isA<AmbiguousVoiceSegment>());
    expect(
      (missingQty as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.missingQuantity,
    );
    expect(missingQty.spokenProductTerm, 'cheeni');

    final bareSugar = VoicePhraseParser.parseSingle(
      'sugar',
      candidates: catalog,
    );
    expect(bareSugar, isA<AmbiguousVoiceSegment>());
    expect(
      (bareSugar as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.missingQuantity,
    );

    final bareUnitlessLoose = VoicePhraseParser.parseSingle(
      'do cheeni',
      candidates: catalog,
    );
    expect(bareUnitlessLoose, isA<AmbiguousVoiceSegment>());
    expect(
      (bareUnitlessLoose as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.incompatibleUnitOrQuantity,
    );

    final unitConflict = VoicePhraseParser.parseSingle(
      '500 ml cheeni',
      candidates: catalog,
    );
    expect(unitConflict, isA<AmbiguousVoiceSegment>());
    expect(
      (unitConflict as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.incompatibleUnitOrQuantity,
    );

    final missingItem = VoicePhraseParser.parseSingle(
      'dedh kilo',
      candidates: catalog,
    );
    expect(missingItem, isA<AmbiguousVoiceSegment>());
    expect(
      (missingItem as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.missingProduct,
    );

    // Inactive product ("chai") is ignored and treated as unknown for quick setup (`U2`).
    final unknownOrInactive = VoicePhraseParser.parseSingle(
      '1 kilo chai',
      candidates: catalog,
    );
    expect(unknownOrInactive, isA<AmbiguousVoiceSegment>());
    expect(
      (unknownOrInactive as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.unknownProduct,
    );
    expect(unknownOrInactive.spokenProductTerm, 'chai');

    final empty = VoicePhraseParser.parseSingle('   ', candidates: catalog);
    expect(empty, isA<AmbiguousVoiceSegment>());
    expect(
      (empty as AmbiguousVoiceSegment).reason,
      VoiceAmbiguityReason.emptyUtterance,
    );

    expect(
      VoiceNumberLexicon.parseDecimalToMilliUnits('2.5'),
      2500,
    );
  });
}
