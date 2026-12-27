// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _prod({
  required int id,
  required String name,
  required ProductUnit unit,
  required int pricePaise,
}) =>
    ProductRow(
      id: id,
      name: name,
      unit: unit.dbValue,
      pricePaise: pricePaise,
      stockQty: 50000,
      lowStockQty: 500,
      active: true,
    );

void main() {
  test('Phase 94: 100-phrase voice regression benchmark achieves >= 95% accuracy',
      () async {
    final candidates = [
      VoiceProductCandidate(
        product: _prod(id: 1, name: 'Sugar', unit: ProductUnit.kg, pricePaise: 4400),
        aliases: const ['cheeni', 'chini'],
      ),
      VoiceProductCandidate(
        product: _prod(id: 2, name: 'Toor Dal', unit: ProductUnit.kg, pricePaise: 15000),
        aliases: const ['dal', 'toor dal'],
      ),
      VoiceProductCandidate(
        product: _prod(id: 3, name: 'Atta', unit: ProductUnit.kg, pricePaise: 4000),
        aliases: const ['atta'],
      ),
      VoiceProductCandidate(
        product: _prod(id: 4, name: 'Salt', unit: ProductUnit.piece, pricePaise: 2500),
        aliases: const ['namak'],
      ),
      VoiceProductCandidate(
        product: _prod(id: 5, name: 'Cooking Oil', unit: ProductUnit.litre, pricePaise: 14000),
        aliases: const ['tel', 'oil'],
      ),
    ];

    final raw = await File('test/fixtures/voice_phrases_v2.json').readAsString();
    final cases = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
    expect(cases.length, 100);

    var passed = 0;
    for (final c in cases) {
      final phrase = c['phrase'] as String;
      final expectedItems = c['items'] as int;
      final expectedProduct = c['firstProduct'] as String;
      final expectedQty = c['firstQty'] as int;

      final items = VoiceBatchSplitter.split(phrase, candidates: candidates);
      if (items.length != expectedItems) continue;

      final parsed = items.first.result;
      if (parsed is VoiceParsedSegment &&
          parsed.candidate.product.name == expectedProduct &&
          parsed.qty == expectedQty) {
        passed++;
      }
    }

    final accuracy = passed / cases.length;
    expect(
      accuracy,
      greaterThanOrEqualTo(0.95),
      reason: 'Voice benchmark accuracy ${(accuracy * 100).toStringAsFixed(1)}% < 95%',
    );
  });
}
