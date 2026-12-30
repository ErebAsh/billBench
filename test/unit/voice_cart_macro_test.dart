// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/voice/voice_cart_macro_engine.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:flutter_test/flutter_test.dart';

CartLineEntry _line({
  required String lineId,
  required int productId,
  required String name,
  ProductUnit unit = ProductUnit.kg,
  int pricePaise = 4400,
  int qty = 1000,
}) {
  return CartLineEntry(
    lineId: lineId,
    productId: productId,
    nameSnapshot: name,
    unit: unit,
    unitPricePaise: pricePaise,
    qty: qty,
  );
}

ParkedCart _parked({
  required String id,
  String? customerName,
  required List<ParkedCartItem> items,
  int discountPaise = 0,
}) {
  return ParkedCart(
    id: id,
    createdAt: '2026-12-30T10:00:00.000Z',
    customerNameSnapshot: customerName,
    discountPaise: discountPaise,
    items: items,
  );
}

void main() {
  final activeCart = CartState(
    lines: <CartLineEntry>[
      _line(lineId: 'l1', productId: 1, name: 'Sugar', pricePaise: 4400, qty: 2000),
      _line(lineId: 'l2', productId: 2, name: 'Toor Dal', pricePaise: 15000, qty: 1000),
      _line(lineId: 'l3', productId: 3, name: 'Moong Dal', pricePaise: 13000, qty: 500),
      _line(
        lineId: 'l4',
        productId: 4,
        name: 'Dettol Soap',
        unit: ProductUnit.piece,
        pricePaise: 3500,
        qty: 3,
      ),
    ],
  );

  final parkedList = <ParkedCart>[
    _parked(
      id: 'park_1',
      customerName: 'Ramesh Verma',
      items: const <ParkedCartItem>[
        ParkedCartItem(
          productId: 1,
          nameSnapshot: 'Sugar',
          unit: ProductUnit.kg,
          unitPricePaise: 4400,
          qty: 1000,
        ),
      ],
    ),
    _parked(
      id: 'park_2',
      customerName: 'Amit Sharma',
      items: const <ParkedCartItem>[
        ParkedCartItem(
          productId: 5,
          nameSnapshot: 'Basmati Rice',
          unit: ProductUnit.kg,
          unitPricePaise: 11000,
          qty: 2000,
        ),
      ],
    ),
    _parked(
      id: 'park_3',
      customerName: 'Vikas Sharma',
      items: const <ParkedCartItem>[
        ParkedCartItem(
          productId: 4,
          nameSnapshot: 'Dettol Soap',
          unit: ProductUnit.piece,
          unitPricePaise: 3500,
          qty: 4,
        ),
      ],
    ),
  ];

  group('Phase 156 VoiceCommandParser.parseCartMacro', () {
    test('parses Hindi/Hinglish/English hold, recall, line removal & return commands',
        () {
      expect(
        VoiceCommandParser.parseCartMacro('hold bill')?.command,
        isA<VoiceHoldCartCommand>(),
      );
      expect(
        VoiceCommandParser.parseCartMacro('bill side mein rakho')?.command,
        isA<VoiceHoldCartCommand>(),
      );
      expect(
        VoiceCommandParser.parseCartMacro('Ramesh ka parked bill nikalo')?.command,
        isA<VoiceRecallParkedCartCommand>()
            .having((c) => c.queryTerm, 'queryTerm', contains('ramesh')),
      );
      expect(
        VoiceCommandParser.parseCartMacro('resume held bill 2')?.command,
        isA<VoiceRecallParkedCartCommand>()
            .having((c) => c.ordinalHint, 'ordinalHint', 2),
      );
      expect(
        VoiceCommandParser.parseCartMacro('bill se sugar hatao')?.command,
        isA<VoiceRemoveCartLineCommand>()
            .having((c) => c.targetTerm, 'targetTerm', 'sugar'),
      );
      expect(
        VoiceCommandParser.parseCartMacro('bill 104 wapas lookup')?.command,
        isA<VoiceOpenCreditReturnCommand>()
            .having((c) => c.billRefQuery, 'billRefQuery', '104'),
      );
      expect(
        VoiceCommandParser.parseCartMacro('open sales return')?.command,
        isA<VoiceOpenCreditReturnCommand>(),
      );
      expect(
        VoiceCommandParser.parseCartMacro('Ramesh ka saman wapas karo')?.command,
        isA<VoiceOpenCreditReturnCommand>()
            .having((c) => c.customerTerm, 'customerTerm', 'ramesh'),
      );
    });

    test('returns null for normal shopping phrases & conversational hold/wait fillers',
        () {
      const nonMacroPhrases = <String>[
        '',
        '   ',
        '2 kilo cheeni',
        '50 rupaye ka aata',
        'hold on',
        'wait a minute',
        'ruko bhai',
        '1 darjan kela',
        'ek kilo basmati rice',
      ];

      for (final phrase in nonMacroPhrases) {
        expect(
          VoiceCommandParser.parseCartMacro(phrase),
          isNull,
          reason: 'Expected non-macro null for "$phrase"',
        );
      }
    });

    test('classifies ambiguous, uncertain, or conflicting phrases safely as VoiceAmbiguousMacroCommand',
        () {
      const ambiguousPhrases = <String>[
        'return',
        'wapsi',
        'cancel',
        'remove',
        'hatao',
        'hold',
        'nikalo',
        'hold bill and clear cart',
        'maybe hold bill',
        'shayad sugar hatao',
        'recall bill or return bill',
        'bill se hatao',
      ];

      for (final phrase in ambiguousPhrases) {
        final res = VoiceCommandParser.parseCartMacro(phrase);
        expect(
          res?.command,
          isA<VoiceAmbiguousMacroCommand>(),
          reason: 'Expected VoiceAmbiguousMacroCommand for "$phrase", got $res',
        );
      }
    });
  });

  group('VoiceCartMacroEngine visual confirmation & zero-mutation safety', () {
    test('zero false mutations occur across 20+ ambiguous or conversational utterances',
        () async {
      var holdCalls = 0;
      var resumeCalls = 0;
      var removeCalls = 0;
      var returnCalls = 0;

      final callbacks = VoiceMacroExecutorCallbacks(
        onHoldCurrentCart: () async {
          holdCalls += 1;
          return parkedList.first;
        },
        onResumeParkedCart: (_) async {
          resumeCalls += 1;
        },
        onRemoveCartLine: (_) {
          removeCalls += 1;
        },
        onOpenReturnLookup: (_) {
          returnCalls += 1;
        },
      );

      const phrases = <String>[
        'hold on',
        'ruko',
        'return',
        'wapsi',
        'remove',
        'nikalo',
        'cancel',
        'maybe cancel',
        'shayad bill hold karo',
        'hold bill and clear cart',
        '2 kilo cheeni',
        '50 rupaye ka doodh',
        'bill se dal hatao', // Ambiguous between Toor Dal & Moong Dal!
        'Sharma ji ka parked bill nikalo', // Ambiguous between Amit & Vikas Sharma!
        'bill se papad hatao', // Not in cart!
      ];

      for (final phrase in phrases) {
        final plan = VoiceCartMacroEngine.evaluate(
          rawUtterance: phrase,
          cartState: activeCart,
          parkedCarts: parkedList,
        );

        // Even if someone calls commit blindly without userConfirmed=true or without
        // selecting a disambiguated ID, zero mutations must fire!
        final rejected = await VoiceCartMacroEngine.commitConfirmedPlan(
          plan: plan,
          userConfirmed: false,
          currentCartState: activeCart,
          currentParkedCarts: parkedList,
          callbacks: callbacks,
        );
        expect(rejected.committed, isFalse);

        final rejectedUnselected = await VoiceCartMacroEngine.commitConfirmedPlan(
          plan: plan,
          userConfirmed: true,
          currentCartState: activeCart,
          currentParkedCarts: parkedList,
          callbacks: callbacks,
        );
        expect(rejectedUnselected.committed, isFalse);
      }

      expect(holdCalls, 0);
      expect(resumeCalls, 0);
      expect(removeCalls, 0);
      expect(returnCalls, 0);
    });

    test('executes hold, unique recall, single line removal & return ONLY after explicit confirm',
        () async {
      final heldIds = <String>[];
      final resumedIds = <String>[];
      final removedIds = <String>[];
      final returnQueries = <CreditReturnLookupRequest>[];

      final callbacks = VoiceMacroExecutorCallbacks(
        onHoldCurrentCart: () async {
          heldIds.add('held_new');
          return _parked(id: 'held_new', items: parkedList.first.items);
        },
        onResumeParkedCart: (String id) async {
          resumedIds.add(id);
        },
        onRemoveCartLine: (String lineId) {
          removedIds.add(lineId);
        },
        onOpenReturnLookup: (CreditReturnLookupRequest req) {
          returnQueries.add(req);
        },
      );

      // 1. Hold active bill.
      final holdPlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'hold bill',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      expect(holdPlan.decisionKind, MacroDecisionKind.readyForConfirmation);
      expect(holdPlan.requiresExplicitConfirm, isTrue);
      expect(holdPlan.estimatedDeltaPaise, activeCart.totalPaise);

      final holdCommit = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: holdPlan,
        userConfirmed: true,
        currentCartState: activeCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
      );
      expect(holdCommit.committed, isTrue);
      expect(heldIds, <String>['held_new']);

      // 2. Recall unique customer parked bill ("Ramesh") -> notes auto-hold!
      final recallPlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'Ramesh ka parked bill nikalo',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      expect(recallPlan.decisionKind, MacroDecisionKind.readyForConfirmation);
      expect(recallPlan.willAutoHoldActiveCart, isTrue);
      expect(recallPlan.matchedParkedCarts.single.cart.id, 'park_1');

      final recallCommit = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: recallPlan,
        userConfirmed: true,
        currentCartState: activeCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
      );
      expect(recallCommit.committed, isTrue);
      expect(resumedIds, <String>['park_1']);

      // 3. Remove specific line ("bill se soap hatao") -> computes exact -₹105 delta.
      final removePlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'bill se dettol soap hatao',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      expect(removePlan.riskLevel, MacroRiskLevel.destructiveOrMonetary);
      expect(removePlan.decisionKind, MacroDecisionKind.readyForConfirmation);
      expect(removePlan.estimatedDeltaPaise, -10500);

      final removeCommit = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: removePlan,
        userConfirmed: true,
        currentCartState: activeCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
      );
      expect(removeCommit.committed, isTrue);
      expect(removedIds, <String>['l4']);

      // 4. Open Credit Return Lookup ("bill 104 wapas lookup").
      final returnPlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'bill 104 wapas lookup',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      expect(returnPlan.riskLevel, MacroRiskLevel.destructiveOrMonetary);
      expect(returnPlan.returnLookupRequest?.billRefQuery, '104');

      final returnCommit = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: returnPlan,
        userConfirmed: true,
        currentCartState: activeCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
      );
      expect(returnCommit.committed, isTrue);
      expect(returnQueries.single.billRefQuery, '104');
    });

    test('disambiguates Sharma bills & dal lines and blocks stale-snapshot commits',
        () async {
      final resumedIds = <String>[];
      final removedIds = <String>[];

      final callbacks = VoiceMacroExecutorCallbacks(
        onResumeParkedCart: (String id) async => resumedIds.add(id),
        onRemoveCartLine: (String id) => removedIds.add(id),
      );

      // Disambiguate Sharma -> explicit choice required & works cleanly when picked.
      final sharmaPlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'Sharma ka parked bill nikalo',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      expect(sharmaPlan.decisionKind, MacroDecisionKind.needsDisambiguation);
      expect(sharmaPlan.matchedParkedCarts.length, 2);

      final sharmaPick = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: sharmaPlan,
        userConfirmed: true,
        currentCartState: activeCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
        selectedParkedCartId: 'park_3',
      );
      expect(sharmaPick.committed, isTrue);
      expect(resumedIds, <String>['park_3']);

      // Stale snapshot test: evaluate "bill se sugar hatao", then mutate cart before commit.
      final sugarPlan = VoiceCartMacroEngine.evaluate(
        rawUtterance: 'bill se sugar hatao',
        cartState: activeCart,
        parkedCarts: parkedList,
      );
      final mutatedCart = CartState(
        lines: activeCart.lines.sublist(1),
      );
      final staleRes = await VoiceCartMacroEngine.commitConfirmedPlan(
        plan: sugarPlan,
        userConfirmed: true,
        currentCartState: mutatedCart,
        currentParkedCarts: parkedList,
        callbacks: callbacks,
      );
      expect(staleRes.committed, isFalse);
      expect(removedIds, isEmpty);
    });
  });
}
