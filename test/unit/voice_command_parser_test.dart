// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ProductRow _prod(int id, String name, ProductUnit unit, int pricePaise) =>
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
  final candidates = [
    VoiceProductCandidate(
      product: _prod(1, 'Sugar', ProductUnit.kg, 4400),
      aliases: const ['cheeni'],
    ),
    VoiceProductCandidate(
      product: _prod(2, 'Salt', ProductUnit.piece, 2500),
      aliases: const ['namak'],
    ),
  ];

  group('VoiceCommandParser (Phase 82)', () {
    test('removes named item with hatao/remove and supports undo & clear all',
        () {
      final initial = VoiceBatchSplitter.split(
        'do kilo cheeni aur ek packet namak',
        candidates: candidates,
      );
      expect(initial, hasLength(2));

      final afterRemove = VoiceCommandParser.apply(
        initial,
        'cheeni hatao',
        candidates: candidates,
      );
      expect(afterRemove, hasLength(1));
      expect(
        (afterRemove.single.result as VoiceParsedSegment).candidate.product.name,
        'Salt',
      );

      final afterUndo = VoiceCommandParser.apply(
        initial,
        'undo',
        candidates: candidates,
      );
      expect(afterUndo, hasLength(1));
      expect(
        (afterUndo.single.result as VoiceParsedSegment).candidate.product.name,
        'Sugar',
      );

      final afterClear = VoiceCommandParser.apply(
        initial,
        'sab hatao',
        candidates: candidates,
      );
      expect(afterClear, isEmpty);
    });

    test('replaces quantity via "do nahi ek kilo cheeni"', () {
      final initial = VoiceBatchSplitter.split(
        'do kilo cheeni aur ek packet namak',
        candidates: candidates,
      );

      final updated = VoiceCommandParser.apply(
        initial,
        'do nahi ek kilo cheeni',
        candidates: candidates,
      );
      expect(updated, hasLength(2));
      final sugarSeg = updated.first.result as VoiceParsedSegment;
      expect(sugarSeg.candidate.product.name, 'Sugar');
      expect(sugarSeg.qty, 1000);
    });
  });
}
