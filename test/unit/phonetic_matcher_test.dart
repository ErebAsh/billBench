// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _item({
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
  final kiranaCatalog = <VoiceProductCandidate>[
    VoiceProductCandidate(
      product: _item(
        id: 1,
        name: 'Sugar',
        localName: 'चीनी',
        unit: ProductUnit.kg,
        pricePaise: 4400,
      ),
      aliases: const <String>['cheeni', 'shakkar'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 2,
        name: 'Toor Dal',
        localName: 'तूर दाल',
        unit: ProductUnit.kg,
        pricePaise: 14500,
      ),
      aliases: const <String>['toor dal', 'arhar dal'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 3,
        name: 'Moong Dal',
        localName: 'मूंग दाल',
        unit: ProductUnit.kg,
        pricePaise: 12000,
      ),
      aliases: const <String>['moong dal', 'mung dal'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 4,
        name: 'Sarson Tel',
        localName: 'सरसों तेल',
        unit: ProductUnit.litre,
        pricePaise: 16500,
      ),
      aliases: const <String>['mustard oil', 'sarson tel'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 5,
        name: 'Dettol Soap',
        localName: 'डेटॉल साबुन',
        unit: ProductUnit.piece,
        pricePaise: 3500,
      ),
      aliases: const <String>['dettol soap', 'dettol sabun'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 6,
        name: 'Parle-G',
        localName: 'पारले जी',
        unit: ProductUnit.piece,
        pricePaise: 1000,
      ),
      aliases: const <String>['parle g biscuit', 'parle'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 7,
        name: 'Wheat Atta',
        localName: 'आटा',
        unit: ProductUnit.kg,
        pricePaise: 4200,
      ),
      aliases: const <String>['atta', 'gehu atta'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 8,
        name: 'Besan Flour',
        localName: 'बेसन',
        unit: ProductUnit.kg,
        pricePaise: 9600,
      ),
      aliases: const <String>['besan', 'gram flour'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 9,
        name: 'Fresh Doodh',
        localName: 'दूध',
        unit: ProductUnit.litre,
        pricePaise: 6400,
      ),
      aliases: const <String>['doodh', 'milk'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 10,
        name: 'Haldi Powder',
        localName: 'हल्दी',
        unit: ProductUnit.kg,
        pricePaise: 24000,
      ),
      aliases: const <String>['haldi', 'turmeric'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 11,
        name: 'Jeera Whole',
        localName: 'जीरा',
        unit: ProductUnit.kg,
        pricePaise: 48000,
      ),
      aliases: const <String>['jeera', 'cumin'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 12,
        name: 'Kishmish',
        localName: 'किशमिश',
        unit: ProductUnit.kg,
        pricePaise: 32000,
      ),
      aliases: const <String>['kishmish', 'raisins'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 13,
        name: 'Basmati Chawal',
        localName: 'बासमती चावल',
        unit: ProductUnit.kg,
        pricePaise: 11000,
      ),
      aliases: const <String>['basmati chawal', 'basmati rice'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 14,
        name: 'Tata Namak',
        localName: 'नमक',
        unit: ProductUnit.piece,
        pricePaise: 2800,
      ),
      aliases: const <String>['namak', 'salt'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 15,
        name: 'Maida',
        localName: 'मैदा',
        unit: ProductUnit.kg,
        pricePaise: 4800,
      ),
      aliases: const <String>['maida', 'fine flour'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 16,
        name: 'Desi Ghee',
        localName: 'घी',
        unit: ProductUnit.litre,
        pricePaise: 62000,
      ),
      aliases: const <String>['ghee', 'desi ghee'],
    ),
    VoiceProductCandidate(
      product: _item(
        id: 17,
        name: 'Green Tea',
        unit: ProductUnit.kg,
        pricePaise: 40000,
        active: false,
      ),
      aliases: const <String>['chai', 'tea'],
    ),
  ];

  group('Phase 138: Soundex, Metaphone, Indic Fold & Damerau-Levenshtein primitives',
      () {
    test('produces consistent Soundex & Metaphone codes across Indian spelling variants', () {
      expect(PhoneticMatcher.soundex('cheeni'), 'C500');
      expect(PhoneticMatcher.soundex('chini'), 'C500');
      expect(PhoneticMatcher.soundex('toor'), 'T600');
      expect(PhoneticMatcher.soundex('tur'), 'T600');
      expect(PhoneticMatcher.soundex('dal'), 'D400');
      expect(PhoneticMatcher.soundex('daal'), 'D400');

      expect(
        PhoneticMatcher.indicFold('cheeni'),
        equals(PhoneticMatcher.indicFold('chini')),
      );
      expect(
        PhoneticMatcher.indicFold('toor dhal'),
        equals(PhoneticMatcher.indicFold('tur daal')),
      );
      expect(
        PhoneticMatcher.indicFold('doodh'),
        equals(PhoneticMatcher.indicFold('dudh')),
      );
      expect(
        PhoneticMatcher.indicFold('kishmish'),
        equals(PhoneticMatcher.indicFold('kismis')),
      );
      expect(
        PhoneticMatcher.metaphone('dettol'),
        equals(PhoneticMatcher.metaphone('detol')),
      );
      expect(
        PhoneticMatcher.metaphone('cheeni'),
        equals(PhoneticMatcher.metaphone('chhini')),
      );

      // Adjacent transposition cost = 1 in Damerau-Levenshtein.
      expect(PhoneticMatcher.damerauLevenshtein('cheeni', 'chenei'), 1);
      expect(PhoneticMatcher.damerauLevenshtein('soap', 'sopa'), 1);
      expect(PhoneticMatcher.damerauLevenshtein('basmati', 'bsamati'), 1);
    });
  });

  group('Phase 138: 40+ Noisy STT Variant Top-1 Benchmark', () {
    test('resolves noisy Indian grocery STT spellings accurately to top-1 catalog product', () {
      const benchmarkCases = <({String noisyQuery, String expectedProduct})>[
        // Sugar ("cheeni" / "shakkar") variants
        (noisyQuery: 'chini', expectedProduct: 'Sugar'),
        (noisyQuery: 'chhini', expectedProduct: 'Sugar'),
        (noisyQuery: 'chieni', expectedProduct: 'Sugar'),
        (noisyQuery: 'cheeny', expectedProduct: 'Sugar'),
        (noisyQuery: 'shakar', expectedProduct: 'Sugar'),
        (noisyQuery: 'sakar', expectedProduct: 'Sugar'),
        // Toor Dal variants
        (noisyQuery: 'tur daal', expectedProduct: 'Toor Dal'),
        (noisyQuery: 'toor dhal', expectedProduct: 'Toor Dal'),
        (noisyQuery: 'tur dal', expectedProduct: 'Toor Dal'),
        (noisyQuery: 'arahar dal', expectedProduct: 'Toor Dal'),
        // Moong Dal variants
        (noisyQuery: 'mung daal', expectedProduct: 'Moong Dal'),
        (noisyQuery: 'moong dhal', expectedProduct: 'Moong Dal'),
        // Oil & Ghee variants
        (noisyQuery: 'sarso tail', expectedProduct: 'Sarson Tel'),
        (noisyQuery: 'sarson tail', expectedProduct: 'Sarson Tel'),
        (noisyQuery: 'mustrd oil', expectedProduct: 'Sarson Tel'),
        (noisyQuery: 'ghi', expectedProduct: 'Desi Ghee'),
        (noisyQuery: 'desy ghee', expectedProduct: 'Desi Ghee'),
        // Packaged items & soaps
        (noisyQuery: 'detol soap', expectedProduct: 'Dettol Soap'),
        (noisyQuery: 'detol sop', expectedProduct: 'Dettol Soap'),
        (noisyQuery: 'dettol sabun', expectedProduct: 'Dettol Soap'),
        (noisyQuery: 'parle ji', expectedProduct: 'Parle-G'),
        (noisyQuery: 'parle jee', expectedProduct: 'Parle-G'),
        // Flours & staples
        (noisyQuery: 'aata', expectedProduct: 'Wheat Atta'),
        (noisyQuery: 'atha', expectedProduct: 'Wheat Atta'),
        (noisyQuery: 'gehoo atta', expectedProduct: 'Wheat Atta'),
        (noisyQuery: 'baisan', expectedProduct: 'Besan Flour'),
        (noisyQuery: 'beshan', expectedProduct: 'Besan Flour'),
        (noisyQuery: 'meda', expectedProduct: 'Maida'),
        (noisyQuery: 'maeda', expectedProduct: 'Maida'),
        // Dairy & Spices
        (noisyQuery: 'dudh', expectedProduct: 'Fresh Doodh'),
        (noisyQuery: 'dood', expectedProduct: 'Fresh Doodh'),
        (noisyQuery: 'haldee', expectedProduct: 'Haldi Powder'),
        (noisyQuery: 'haldy', expectedProduct: 'Haldi Powder'),
        (noisyQuery: 'jira', expectedProduct: 'Jeera Whole'),
        (noisyQuery: 'jeeraa', expectedProduct: 'Jeera Whole'),
        (noisyQuery: 'kismis', expectedProduct: 'Kishmish'),
        (noisyQuery: 'keeshmeesh', expectedProduct: 'Kishmish'),
        // Grains & Salt
        (noisyQuery: 'basmti chawal', expectedProduct: 'Basmati Chawal'),
        (noisyQuery: 'basmati rce', expectedProduct: 'Basmati Chawal'),
        (noisyQuery: 'namak', expectedProduct: 'Tata Namak'),
        (noisyQuery: 'tata namk', expectedProduct: 'Tata Namak'),
      ];

      var top1Hits = 0;
      final misses = <String>[];
      for (final testCase in benchmarkCases) {
        final ranked = PhoneticMatcher.rankCatalog(
          query: testCase.noisyQuery,
          candidates: kiranaCatalog,
        );
        if (ranked.isNotEmpty &&
            ranked.first.candidate.product.name == testCase.expectedProduct) {
          top1Hits += 1;
        } else {
          final got = ranked.isEmpty
              ? '<none>'
              : '${ranked.first.candidate.product.name}(${ranked.first.score})';
          misses.add(
            '"${testCase.noisyQuery}" expected ${testCase.expectedProduct}, got $got',
          );
        }
      }

      expect(
        misses,
        isEmpty,
        reason: 'Missed phonetic matches: $misses',
      );
      expect(top1Hits, benchmarkCases.length);
    });
  });

  group('Phase 138: End-to-end VoicePhraseParser & MultilingualNlu phonetic integration',
      () {
    test('resolves spoken noisy phrases through VoicePhraseParser and MultilingualNlu', () {
      final res1 = VoicePhraseParser.parseSingle(
        'aadha kilo chini',
        candidates: kiranaCatalog,
      );
      expect(res1, isA<VoiceParsedSegment>());
      final p1 = res1 as VoiceParsedSegment;
      expect(p1.candidate.product.name, 'Sugar');
      expect(p1.qty, 500);

      final res2 = VoicePhraseParser.parseSingle(
        'ek kilo tur daal',
        candidates: kiranaCatalog,
      );
      expect(res2, isA<VoiceParsedSegment>());
      final p2 = res2 as VoiceParsedSegment;
      expect(p2.candidate.product.name, 'Toor Dal');
      expect(p2.qty, 1000);

      final res3 = VoicePhraseParser.parseSingle(
        'do packet parle ji',
        candidates: kiranaCatalog,
      );
      expect(res3, isA<VoiceParsedSegment>());
      final p3 = res3 as VoiceParsedSegment;
      expect(p3.candidate.product.name, 'Parle-G');
      expect(p3.qty, 2);

      // Multi-item batch through MultilingualNlu with noisy phonetic variants:
      final batch = MultilingualNlu.parse(
        'dedh kilo tur daal aur 2 packet detol sop plus 500 gram kismis',
        candidates: kiranaCatalog,
      );
      expect(batch.intentKind, VoiceNluIntentKind.addItems);
      expect(batch.slots, hasLength(3));
      expect(
        (batch.slots[0].draftResolution! as VoiceParsedSegment)
            .candidate
            .product
            .name,
        'Toor Dal',
      );
      expect(
        (batch.slots[1].draftResolution! as VoiceParsedSegment)
            .candidate
            .product
            .name,
        'Dettol Soap',
      );
      expect(
        (batch.slots[2].draftResolution! as VoiceParsedSegment)
            .candidate
            .product
            .name,
        'Kishmish',
      );
    });

    test('preserves V4 strictness by rejecting inactive or unrelated unknown words', () {
      // Inactive `"chai"` must NOT fuzzily hijack `"Basmati Chawal"`.
      final inactiveChai = VoicePhraseParser.parseSingle(
        '1 kilo chai',
        candidates: kiranaCatalog,
      );
      expect(inactiveChai, isA<AmbiguousVoiceSegment>());
      expect(
        (inactiveChai as AmbiguousVoiceSegment).reason,
        VoiceAmbiguityReason.unknownProduct,
      );

      for (final unrelated in const <String>[
        '1 kilo biryani',
        '2 packet noodles',
        '500 g shampoo',
        '1 kg xyzabc',
      ]) {
        final res = VoicePhraseParser.parseSingle(
          unrelated,
          candidates: kiranaCatalog,
        );
        expect(res, isA<AmbiguousVoiceSegment>());
        expect(
          (res as AmbiguousVoiceSegment).reason,
          VoiceAmbiguityReason.unknownProduct,
        );
      }
    });
  });
}
