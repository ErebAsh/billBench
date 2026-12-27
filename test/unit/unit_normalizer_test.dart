// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/unit_normalizer.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 83 UnitNormalizer unit tests', () {
    test('normalizes dozen, darjan, and kori count shortcuts into exact integer pieces', () {
      expect(
        UnitNormalizer.resolve('ek dozen', targetUnit: ProductUnit.piece)?.baseQty,
        12,
      );
      expect(
        UnitNormalizer.resolve('dozen', targetUnit: ProductUnit.piece)?.baseQty,
        12,
      );
      expect(
        UnitNormalizer.resolve('aadha dozen', targetUnit: ProductUnit.piece)?.baseQty,
        6,
      );
      expect(
        UnitNormalizer.resolve('do darjan', targetUnit: ProductUnit.piece)?.baseQty,
        24,
      );
      expect(
        UnitNormalizer.resolve('dedh dozen', targetUnit: ProductUnit.piece)?.baseQty,
        18,
      );
      expect(
        UnitNormalizer.resolve('sava dozen', targetUnit: ProductUnit.piece)?.baseQty,
        15,
      );
      expect(
        UnitNormalizer.resolve('dhai दर्जन', targetUnit: ProductUnit.piece)?.baseQty,
        30,
      );
      expect(
        UnitNormalizer.resolve('ek kori', targetUnit: ProductUnit.piece)?.baseQty,
        20,
      );
      expect(
        UnitNormalizer.resolve('aadha kori', targetUnit: ProductUnit.piece)?.baseQty,
        10,
      );

      // Rejects count shortcuts when product expects kg/litre.
      expect(
        UnitNormalizer.resolve('2 dozen', targetUnit: ProductUnit.kg),
        isNull,
      );
    });

    test('normalizes pao, ser, sava, dedh, dhai, paune, and sadhe for kg and litre', () {
      expect(
        UnitNormalizer.resolve('pao', targetUnit: ProductUnit.kg)?.baseQty,
        250,
      );
      expect(
        UnitNormalizer.resolve('ek pao', targetUnit: ProductUnit.litre)?.baseQty,
        250,
      );
      expect(
        UnitNormalizer.resolve('aadha pao', targetUnit: ProductUnit.kg)?.baseQty,
        125,
      );
      expect(
        UnitNormalizer.resolve('teen pao', targetUnit: ProductUnit.litre)?.baseQty,
        750,
      );
      expect(
        UnitNormalizer.resolve('pao bhar', targetUnit: ProductUnit.kg)?.baseQty,
        250,
      );
      expect(
        UnitNormalizer.resolve('pav kilo', targetUnit: ProductUnit.kg)?.baseQty,
        250,
      );
      expect(
        UnitNormalizer.resolve('ser', targetUnit: ProductUnit.kg)?.baseQty,
        1000,
      );
      expect(
        UnitNormalizer.resolve('aadha ser', targetUnit: ProductUnit.kg)?.baseQty,
        500,
      );

      expect(
        UnitNormalizer.resolve('sava kilo', targetUnit: ProductUnit.kg)?.baseQty,
        1250,
      );
      expect(
        UnitNormalizer.resolve('sava do kilo', targetUnit: ProductUnit.kg)?.baseQty,
        2250,
      );
      expect(
        UnitNormalizer.resolve('dedh kilo', targetUnit: ProductUnit.kg)?.baseQty,
        1500,
      );
      expect(
        UnitNormalizer.resolve('dhai litre', targetUnit: ProductUnit.litre)?.baseQty,
        2500,
      );
      expect(
        UnitNormalizer.resolve('paune do litre', targetUnit: ProductUnit.litre)?.baseQty,
        1750,
      );
      expect(
        UnitNormalizer.resolve('sadhe teen kilo', targetUnit: ProductUnit.kg)?.baseQty,
        3500,
      );

      // Loose shortcuts must not apply to piece products.
      expect(
        UnitNormalizer.resolve('pao', targetUnit: ProductUnit.piece),
        isNull,
      );
    });

    test('scaleByMilliFactor and normalizePhrase maintain integer exactness', () {
      expect(
        UnitNormalizer.scaleByMilliFactor(basePerUnit: 12, milliFactor: 1250),
        15,
      );
      expect(
        UnitNormalizer.scaleByMilliFactor(basePerUnit: 1000, milliFactor: 2500),
        2500,
      );
      expect(
        () => UnitNormalizer.scaleByMilliFactor(basePerUnit: 10, milliFactor: 1250),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        UnitNormalizer.normalizePhrase('do darjan ande'),
        '24 pcs ande',
      );
      expect(
        UnitNormalizer.normalizePhrase('aadha pao jeera'),
        '125 g jeera',
      );
    });

    test('integrates cleanly with VoicePhraseParser for regional catalog phrases', () {
      final eggs = VoiceProductCandidate(
        product: const ProductRow(
          id: 1,
          name: 'Eggs',
          localName: 'Ande',
          unit: 'piece',
          pricePaise: 700,
          costPaise: null,
          barcode: null,
          stockQty: 200,
          lowStockQty: 20,
          imagePath: null,
          active: true,
        ),
      );
      final milk = VoiceProductCandidate(
        product: const ProductRow(
          id: 2,
          name: 'Fresh Milk',
          localName: 'Doodh',
          unit: 'litre',
          pricePaise: 6000,
          costPaise: null,
          barcode: null,
          stockQty: 10000,
          lowStockQty: 1000,
          imagePath: null,
          active: true,
        ),
      );
      final atta = VoiceProductCandidate(
        product: const ProductRow(
          id: 3,
          name: 'Atta',
          localName: 'Gehu Atta',
          unit: 'kg',
          pricePaise: 4200,
          costPaise: null,
          barcode: null,
          stockQty: 50000,
          lowStockQty: 5000,
          imagePath: null,
          active: true,
        ),
      );

      final candidates = <VoiceProductCandidate>[eggs, milk, atta];

      final eggSeg = VoicePhraseParser.parseSingle(
        'do darjan ande',
        candidates: candidates,
      );
      expect(eggSeg, isA<VoiceParsedSegment>());
      expect((eggSeg as VoiceParsedSegment).qty, 24);
      expect(eggSeg.unit, ProductUnit.piece);

      final milkSeg = VoicePhraseParser.parseSingle(
        'pao doodh',
        candidates: candidates,
      );
      expect(milkSeg, isA<VoiceParsedSegment>());
      expect((milkSeg as VoiceParsedSegment).qty, 250);
      expect(milkSeg.unit, ProductUnit.litre);

      final attaSeg = VoicePhraseParser.parseSingle(
        'sava do kilo atta',
        candidates: candidates,
      );
      expect(attaSeg, isA<VoiceParsedSegment>());
      expect((attaSeg as VoiceParsedSegment).qty, 2250);
      expect(attaSeg.unit, ProductUnit.kg);
    });
  });
}
