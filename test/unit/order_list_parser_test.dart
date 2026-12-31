// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/domain/voice/order_list_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 167: OrderListParser Morning Household Intake', () {
    final candidates = <VoiceProductCandidate>[
      const VoiceProductCandidate(
        product: ProductRow(
          id: 1,
          name: 'Sugar',
          localName: 'चीनी',
          unit: 'kg',
          pricePaise: 4600,
          stockQty: 20000,
          lowStockQty: 1000,
          active: true,
        ),
        aliases: <String>['chini', 'cheeni'],
      ),
      const VoiceProductCandidate(
        product: ProductRow(
          id: 2,
          name: 'Toor Dal',
          localName: 'तूर दाल',
          unit: 'kg',
          pricePaise: 14000,
          stockQty: 15000,
          lowStockQty: 1000,
          active: true,
        ),
        aliases: <String>['arhar dal'],
      ),
      const VoiceProductCandidate(
        product: ProductRow(
          id: 3,
          name: 'Moong Dal',
          localName: 'मूंग दाल',
          unit: 'kg',
          pricePaise: 12000,
          stockQty: 10000,
          lowStockQty: 1000,
          active: true,
        ),
      ),
      const VoiceProductCandidate(
        product: ProductRow(
          id: 4,
          name: 'Dettol Soap',
          unit: 'piece',
          pricePaise: 3800,
          stockQty: 30,
          lowStockQty: 5,
          active: true,
        ),
        aliases: <String>['dettol'],
      ),
      const VoiceProductCandidate(
        product: ProductRow(
          id: 5,
          name: 'Toned Milk',
          unit: 'litre',
          pricePaise: 6000,
          stockQty: 20000,
          lowStockQty: 2000,
          active: true,
        ),
        aliases: <String>['milk', 'doodh'],
      ),
    ];

    test('parses bulleted WhatsApp list across Hindi/Hinglish/English, fractions, item-first syntax, and ignores greetings', () {
      const pasted = '''
Namaste
Morning order:
1. 2 kg chini
2) Toor Dal - 500 g
- [ ] Milk: 1.5 litre
• 3 Dettol Soap
Please send
''';

      final parsed = OrderListParser.parse(pasted, candidates: candidates);
      expect(parsed.lines, hasLength(4));
      expect(parsed.matchedCount, 4);
      expect(parsed.ambiguousCount, 0);
      expect(parsed.unresolvedCount, 0);

      expect(parsed.lines[0].productId, 1);
      expect(parsed.lines[0].qty, 2000);
      expect(parsed.lines[0].estimatedLineTotalPaise, 9200);

      expect(parsed.lines[1].productId, 2);
      expect(parsed.lines[1].qty, 500);
      expect(parsed.lines[1].estimatedLineTotalPaise, 7000);

      expect(parsed.lines[2].productId, 5);
      expect(parsed.lines[2].qty, 1500);
      expect(parsed.lines[2].estimatedLineTotalPaise, 9000);

      expect(parsed.lines[3].productId, 4);
      expect(parsed.lines[3].qty, 3);
      expect(parsed.lines[3].estimatedLineTotalPaise, 11400);

      expect(parsed.estimatedSubtotalPaise, 36600);
    });

    test('preserves ambiguous and unresolved lines for manual mapping without dropping items', () {
      const pasted = '''
1 kg dal
2 pkt Mystery Biscuit
100 rs Sugar
''';

      final parsed = OrderListParser.parse(pasted, candidates: candidates);
      expect(parsed.lines, hasLength(3));
      expect(parsed.ambiguousCount, 1);
      expect(parsed.unresolvedCount, 1);
      expect(parsed.matchedCount, 1);

      expect(parsed.lines[0].status, PreorderLineStatus.ambiguous);
      expect(parsed.lines[0].ambiguousOptions.length, greaterThanOrEqualTo(2));

      expect(parsed.lines[1].status, PreorderLineStatus.unresolved);
      expect(parsed.lines[2].status, PreorderLineStatus.matched);
      expect(parsed.lines[2].lockedBudgetPaise, 10000);
      expect(parsed.lines[2].estimatedLineTotalPaise, 10000);
    });
  });
}
