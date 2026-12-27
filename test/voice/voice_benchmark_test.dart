// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _catalogProduct({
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
    stockQty: 50000,
    lowStockQty: 500,
    active: true,
  );
}

void main() {
  final candidates = <VoiceProductCandidate>[
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 1,
        name: 'Sugar',
        localName: 'चीनी',
        unit: ProductUnit.kg,
        pricePaise: 4400,
      ),
      aliases: const <String>['cheeni', 'chini', 'shakkar'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 2,
        name: 'Fresh Milk',
        localName: 'दूध',
        unit: ProductUnit.litre,
        pricePaise: 6400,
      ),
      aliases: const <String>['doodh', 'milk', 'dudh'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 3,
        name: 'Mustard Oil',
        localName: 'सरसों तेल',
        unit: ProductUnit.litre,
        pricePaise: 16000,
      ),
      aliases: const <String>['tel', 'oil', 'sarson oil', 'sarso tel'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 4,
        name: 'Wheat Atta',
        localName: 'आटा',
        unit: ProductUnit.kg,
        pricePaise: 4000,
      ),
      aliases: const <String>['atta', 'aata', 'gehu atta'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 5,
        name: 'Loose Salt',
        localName: 'नमक',
        unit: ProductUnit.kg,
        pricePaise: 2000,
      ),
      aliases: const <String>['namak', 'salt'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 6,
        name: 'Salt Packet',
        localName: 'नमक पैकेट',
        unit: ProductUnit.piece,
        pricePaise: 2500,
      ),
      aliases: const <String>['namak packet'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 7,
        name: 'Bath Soap',
        localName: 'साबुन',
        unit: ProductUnit.piece,
        pricePaise: 3000,
      ),
      aliases: const <String>['soap', 'sabun'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 8,
        name: 'Cold Drink',
        localName: 'कोल्ड ड्रिंक',
        unit: ProductUnit.piece,
        pricePaise: 4000,
      ),
      aliases: const <String>['cold drink', 'coke'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 9,
        name: 'Farm Eggs',
        localName: 'अंडे',
        unit: ProductUnit.piece,
        pricePaise: 700,
      ),
      aliases: const <String>['ande', 'eggs'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 10,
        name: 'Masala Papad',
        localName: 'पापड़',
        unit: ProductUnit.piece,
        pricePaise: 1500,
      ),
      aliases: const <String>['papad'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 11,
        name: 'Jeera',
        localName: 'जीरा',
        unit: ProductUnit.kg,
        pricePaise: 40000,
      ),
      aliases: const <String>['jeera', 'cumin'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 12,
        name: 'Basmati Chawal',
        localName: 'चावल',
        unit: ProductUnit.kg,
        pricePaise: 11000,
      ),
      aliases: const <String>['chawal', 'rice'],
    ),
    VoiceProductCandidate(
      product: _catalogProduct(
        id: 13,
        name: 'Kolam Chawal',
        localName: 'कोलम चावल',
        unit: ProductUnit.kg,
        pricePaise: 7800,
      ),
      aliases: const <String>['chawal', 'rice'],
    ),
  ];

  test(
    'Phase 94: 100+ phrase noise-injected voice corpus achieves >= 95% exact accuracy across V1-V7, undo/edit, regional units, and price checks',
    () async {
      final fixtureFile = File('test/fixtures/voice_phrases_v2.json');
      expect(fixtureFile.existsSync(), isTrue);

      final decoded =
          jsonDecode(await fixtureFile.readAsString()) as Map<String, dynamic>;
      final phrases = (decoded['phrases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(phrases.length, greaterThanOrEqualTo(100));

      final failures = <String>[];
      var passedCount = 0;

      for (final entry in phrases) {
        final id = entry['id'];
        final utterance = entry['utterance'] as String;
        final expectedType = entry['expectedType'] as String;

        bool matched = false;
        switch (expectedType) {
          case 'add':
          case 'budget':
            final expected =
                (entry['items'] as List<dynamic>).single as Map<String, dynamic>;
            final parsed = VoicePhraseParser.parseSingle(
              utterance,
              candidates: candidates,
            );
            if (parsed is VoiceParsedSegment &&
                parsed.candidate.product.id == expected['productId'] &&
                parsed.qty == expected['qty']) {
              matched = expectedType == 'budget'
                  ? parsed.isBudgetLocked &&
                      parsed.lockedBudgetPaise == expected['budgetPaise']
                  : !parsed.isBudgetLocked;
            }
            break;

          case 'batch':
            final expectedItems = (entry['items'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            final segments = VoiceBatchSplitter.split(
              utterance,
              candidates: candidates,
            );
            if (segments.length == expectedItems.length) {
              matched = true;
              for (var i = 0; i < segments.length; i++) {
                final segResult = segments[i].result;
                final exp = expectedItems[i];
                if (segResult is! VoiceParsedSegment ||
                    segResult.candidate.product.id != exp['productId'] ||
                    segResult.qty != exp['qty']) {
                  matched = false;
                  break;
                }
              }
            }
            break;

          case 'command':
            final cmd = VoiceCommandParser.parse(utterance);
            final kind = entry['commandKind'] as String;
            if (cmd != null) {
              matched = switch (kind) {
                'remove' => cmd is VoiceRemoveItemCommand &&
                    cmd.targetTerm == (entry['targetTerm'] as String),
                'clear' => cmd is VoiceClearDraftCommand,
                'replace' => cmd is VoiceReplaceQuantityCommand &&
                    cmd.targetTerm == ((entry['targetTerm'] as String?) ?? ''),
                'adjust' => cmd is VoiceAdjustQuantityCommand &&
                    cmd.isDecrease == (entry['isDecrease'] as bool) &&
                    cmd.targetTerm == ((entry['targetTerm'] as String?) ?? ''),
                _ => false,
              };
            }
            break;

          case 'price_query':
            final res = PriceQueryParser.parse(
              utterance,
              candidates: candidates,
            );
            matched = res is PriceQueryMatch &&
                res.candidate.product.id == entry['expectedProductId'];
            break;

          case 'choice':
            final parsed = VoicePhraseParser.parseSingle(
              utterance,
              candidates: candidates,
            );
            matched = parsed is VoiceChoiceSegment &&
                parsed.matches.length >= 2;
            break;

          case 'ambiguous':
            final parsed = VoicePhraseParser.parseSingle(
              utterance,
              candidates: candidates,
            );
            matched = parsed is AmbiguousVoiceSegment &&
                parsed.reason.name == (entry['reason'] as String);
            break;
        }

        if (matched) {
          passedCount++;
        } else {
          failures.add('#$id "$utterance" ($expectedType)');
        }
      }

      final accuracy = passedCount / phrases.length;
      debugPrint(
        'Phase 94 Voice V2 Benchmark: $passedCount/${phrases.length} '
        '(${(accuracy * 100).toStringAsFixed(2)}%)',
      );
      expect(
        accuracy,
        greaterThanOrEqualTo(0.95),
        reason: 'Benchmark regressions: ${failures.join('; ')}',
      );
    },
  );
}
