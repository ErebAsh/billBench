// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = <VoiceProductCandidate>[
    const VoiceProductCandidate(
      product: ProductRow(
        id: 1,
        name: 'Sugar',
        localName: 'चीनी',
        unit: 'kg',
        pricePaise: 4400,
        stockQty: 50000,
        lowStockQty: 5000,
        active: true,
      ),
      aliases: <String>[
        'cheeni',
        'sakhar',
        'साखर',
        'sakkarai',
        'சர்க்கரை',
        'chakkara',
        'చక్కెర',
      ],
    ),
    const VoiceProductCandidate(
      product: ProductRow(
        id: 2,
        name: 'Basmati Rice',
        localName: 'चावल',
        unit: 'kg',
        pricePaise: 8000,
        stockQty: 40000,
        lowStockQty: 5000,
        active: true,
      ),
      aliases: <String>[
        'chawal',
        'tandul',
        'तांदूळ',
        'arisi',
        'அரிசி',
        'biyyam',
        'బియ్యం',
      ],
    ),
    const VoiceProductCandidate(
      product: ProductRow(
        id: 3,
        name: 'Mustard Oil',
        localName: 'सरसों तेल',
        unit: 'litre',
        pricePaise: 18000,
        stockQty: 25000,
        lowStockQty: 3000,
        active: true,
      ),
      aliases: <String>[
        'tel',
        'तेल',
        'oil',
        'nallennai',
        'நல்லெண்ணெய்',
        'nune',
        'నూనె',
      ],
    ),
    const VoiceProductCandidate(
      product: ProductRow(
        id: 4,
        name: 'Tata Salt',
        localName: 'नमक',
        unit: 'piece',
        pricePaise: 2800,
        stockQty: 120,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'namak',
        'salt',
        'meeth',
        'मीठ',
        'uppu',
        'உப்பு',
        'ఉప్పు',
      ],
    ),
    const VoiceProductCandidate(
      product: ProductRow(
        id: 5,
        name: 'Banana',
        localName: 'केला',
        unit: 'piece',
        pricePaise: 500,
        stockQty: 240,
        lowStockQty: 24,
        active: true,
      ),
      aliases: <String>[
        'kela',
        'keli',
        'केळी',
        'vazhaipazham',
        'arati',
      ],
    ),
    const VoiceProductCandidate(
      product: ProductRow(
        id: 6,
        name: 'Toor Dal',
        localName: 'तूर दाल',
        unit: 'kg',
        pricePaise: 14000,
        stockQty: 30000,
        lowStockQty: 2000,
        active: true,
      ),
      aliases: <String>[
        'dal',
        'daal',
        'pappu',
        'పప్పు',
        'paruppu',
      ],
    ),
  ];

  group('Phase 137: Hindi (hi) script & transliterated NLU patterns', () {
    test('extracts Devanagari items, fractions, budgets, and intents accurately', () {
      final res = MultilingualNlu.parse(
        'डेढ़ किलो चीनी और दो पैकेट नमक देना',
        candidates: catalog,
      );
      expect(res.language, VoiceLanguageTag.hindi);
      expect(res.intentKind, VoiceNluIntentKind.addItems);
      expect(res.slots, hasLength(2));

      expect(res.slots[0].milliUnits, 1500);
      expect(res.slots[0].unitKind, VoiceUnitKind.kilogram);
      final sugarParsed = res.slots[0].draftResolution! as VoiceParsedSegment;
      expect(sugarParsed.candidate.product.name, 'Sugar');
      expect(sugarParsed.qty, 1500);

      expect(res.slots[1].milliUnits, 2000);
      expect(res.slots[1].unitKind, VoiceUnitKind.count);
      final saltParsed = res.slots[1].draftResolution! as VoiceParsedSegment;
      expect(saltParsed.candidate.product.name, 'Tata Salt');
      expect(saltParsed.qty, 2);

      // Devanagari digits budget: ₹२० की चीनी -> budgetPaise 2000, qty 455 g.
      final budgetRes = MultilingualNlu.parse(
        '₹२० की चीनी',
        candidates: catalog,
      );
      expect(budgetRes.intentKind, VoiceNluIntentKind.addItems);
      expect(budgetRes.slots.single.budgetPaise, 2000);
      final bParsed =
          budgetRes.slots.single.draftResolution! as VoiceParsedSegment;
      expect(bParsed.isBudgetLocked, isTrue);
      expect(bParsed.lockedBudgetPaise, 2000);
      expect(bParsed.qty, 455);

      // Price query & Khata lookup in Hindi.
      final priceRes = MultilingualNlu.parse(
        'चीनी का भाव क्या है',
        candidates: catalog,
      );
      expect(priceRes.intentKind, VoiceNluIntentKind.priceQuery);
      expect(priceRes.priceQuery, isA<PriceQueryMatch>());
      expect(
        (priceRes.priceQuery! as PriceQueryMatch).candidate.product.name,
        'Sugar',
      );

      final khataRes = MultilingualNlu.parse('रमेश का हिसाब कितना है');
      expect(khataRes.intentKind, VoiceNluIntentKind.khataLookup);
      expect(khataRes.khataCustomerTerm, 'रमेश');
    });
  });

  group('Phase 137: Marathi (mr) script & Romanized NLU patterns', () {
    test('parses Marathi fractions (ardha, diid, pav, paoon, darjan), ani conjunction, budgets & commands', () {
      // Native Devanagari Marathi batch: अर्धा किलो साखर आणि दोन डझन केळी द्या
      final res = MultilingualNlu.parse(
        'अर्धा किलो साखर आणि दोन डझन केळी द्या',
        candidates: catalog,
      );
      expect(res.language, VoiceLanguageTag.marathi);
      expect(res.intentKind, VoiceNluIntentKind.addItems);
      expect(res.slots, hasLength(2));

      final sugar = res.slots[0].draftResolution! as VoiceParsedSegment;
      expect(sugar.candidate.product.name, 'Sugar');
      expect(sugar.qty, 500);

      final banana = res.slots[1].draftResolution! as VoiceParsedSegment;
      expect(banana.candidate.product.name, 'Banana');
      expect(banana.qty, 24);

      // Romanized Marathi fractions & budget:
      final romanFractions = MultilingualNlu.parse(
        'diid kilo tandul ani paoon litre tel ani pav kilo sakhar dya',
        candidates: catalog,
      );
      expect(romanFractions.language, VoiceLanguageTag.marathi);
      expect(romanFractions.slots, hasLength(3));
      expect(
        (romanFractions.slots[0].draftResolution! as VoiceParsedSegment).qty,
        1500,
      );
      expect(
        (romanFractions.slots[1].draftResolution! as VoiceParsedSegment).qty,
        750,
      );
      expect(
        (romanFractions.slots[2].draftResolution! as VoiceParsedSegment).qty,
        250,
      );

      // Budget in Marathi: pannaas rupayacha tel -> ₹50.00 (5000p)
      final mrBudget = MultilingualNlu.parse(
        'pannaas rupayacha tel',
        candidates: catalog,
      );
      expect(mrBudget.language, VoiceLanguageTag.marathi);
      expect(mrBudget.slots.single.budgetPaise, 5000);
      final mrOil = mrBudget.slots.single.draftResolution! as VoiceParsedSegment;
      expect(mrOil.candidate.product.name, 'Mustard Oil');
      expect(mrOil.lockedBudgetPaise, 5000);

      // Marathi remove command, price query & khata lookup.
      final rmCmd = MultilingualNlu.parse('sakhar kadha');
      expect(rmCmd.language, VoiceLanguageTag.marathi);
      expect(rmCmd.intentKind, VoiceNluIntentKind.draftCommand);
      expect(rmCmd.command, isA<VoiceRemoveItemCommand>());
      expect((rmCmd.command! as VoiceRemoveItemCommand).targetTerm, 'sakhar');

      final priceMr = MultilingualNlu.parse(
        'sakhar dar kiti',
        candidates: catalog,
      );
      expect(priceMr.language, VoiceLanguageTag.marathi);
      expect(priceMr.intentKind, VoiceNluIntentKind.priceQuery);
      expect(priceMr.priceQuery, isA<PriceQueryMatch>());

      final khataMr = MultilingualNlu.parse('Ramesh chi baki kiti aahe');
      expect(khataMr.language, VoiceLanguageTag.marathi);
      expect(khataMr.intentKind, VoiceNluIntentKind.khataLookup);
      expect(khataMr.khataCustomerTerm, 'ramesh');
    });
  });

  group('Phase 137: Tamil (ta) script & Romanized NLU patterns', () {
    test('parses Tamil Unicode & Romanized numbers, fractions (arai, ondrai, kaal), agglutinative -yum, budgets & commands', () {
      // Native Tamil script batch + Tamil digits:
      final nativeTa = MultilingualNlu.parse(
        'அரை கிலோ சர்க்கரை மற்றும் ௨ பாக்கெட் உப்பு கொடுங்க',
        candidates: catalog,
      );
      expect(nativeTa.language, VoiceLanguageTag.tamil);
      expect(nativeTa.intentKind, VoiceNluIntentKind.addItems);
      expect(nativeTa.slots, hasLength(2));

      final taSugar = nativeTa.slots[0].draftResolution! as VoiceParsedSegment;
      expect(taSugar.candidate.product.name, 'Sugar');
      expect(taSugar.qty, 500);

      final taSalt = nativeTa.slots[1].draftResolution! as VoiceParsedSegment;
      expect(taSalt.candidate.product.name, 'Tata Salt');
      expect(taSalt.qty, 2);

      // Tamil agglutinative `-yum` conjunction + fractions (`ondrai`, `kaal`):
      final romanTa = MultilingualNlu.parse(
        'ondrai kilo arisiyum kaal litre nallennai kudunga',
        candidates: catalog,
      );
      expect(romanTa.language, VoiceLanguageTag.tamil);
      expect(romanTa.slots, hasLength(2));
      expect(
        (romanTa.slots[0].draftResolution! as VoiceParsedSegment).qty,
        1500,
      );
      expect(
        (romanTa.slots[1].draftResolution! as VoiceParsedSegment).qty,
        250,
      );

      // Tamil rupee budget: aimbathu roopai nallennai -> 5000p
      final taBudget = MultilingualNlu.parse(
        'aimbathu roopai nallennai kudunga',
        candidates: catalog,
      );
      expect(taBudget.language, VoiceLanguageTag.tamil);
      expect(taBudget.slots.single.budgetPaise, 5000);
      final taOil = taBudget.slots.single.draftResolution! as VoiceParsedSegment;
      expect(taOil.candidate.product.name, 'Mustard Oil');
      expect(taOil.lockedBudgetPaise, 5000);

      // Tamil clear/remove, price inquiry & khata query.
      final clearTa = MultilingualNlu.parse('ellam edunga');
      expect(clearTa.language, VoiceLanguageTag.tamil);
      expect(clearTa.intentKind, VoiceNluIntentKind.draftCommand);
      expect(clearTa.command, isA<VoiceClearDraftCommand>());

      final priceTa = MultilingualNlu.parse(
        'sakkarai enna vilai',
        candidates: catalog,
      );
      expect(priceTa.language, VoiceLanguageTag.tamil);
      expect(priceTa.intentKind, VoiceNluIntentKind.priceQuery);
      expect(priceTa.priceQuery, isA<PriceQueryMatch>());

      final khataTa = MultilingualNlu.parse('Ramesh kanakku evvalavu');
      expect(khataTa.language, VoiceLanguageTag.tamil);
      expect(khataTa.intentKind, VoiceNluIntentKind.khataLookup);
      expect(khataTa.khataCustomerTerm, 'ramesh');
    });
  });

  group('Phase 137: Telugu (te) script & Romanized NLU patterns', () {
    test('parses Telugu Unicode & Romanized numbers, fractions (ara, okatinara, paavu), budgets & intents', () {
      // Native Telugu script batch + Telugu digits:
      final nativeTe = MultilingualNlu.parse(
        'అర కిలో చక్కెర మరియు ౨ ప్యాకెట్ ఉప్పు ఇవ్వండి',
        candidates: catalog,
      );
      expect(nativeTe.language, VoiceLanguageTag.telugu);
      expect(nativeTe.intentKind, VoiceNluIntentKind.addItems);
      expect(nativeTe.slots, hasLength(2));

      final teSugar = nativeTe.slots[0].draftResolution! as VoiceParsedSegment;
      expect(teSugar.candidate.product.name, 'Sugar');
      expect(teSugar.qty, 500);

      final teSalt = nativeTe.slots[1].draftResolution! as VoiceParsedSegment;
      expect(teSalt.candidate.product.name, 'Tata Salt');
      expect(teSalt.qty, 2);

      // Romanized Telugu fractions (`okatinara`, `paavu`) + `mariyu`:
      final romanTe = MultilingualNlu.parse(
        'okatinara kilo biyyam mariyu paavu litre nune ivvandi',
        candidates: catalog,
      );
      expect(romanTe.language, VoiceLanguageTag.telugu);
      expect(romanTe.slots, hasLength(2));
      expect(
        (romanTe.slots[0].draftResolution! as VoiceParsedSegment).qty,
        1500,
      );
      expect(
        (romanTe.slots[1].draftResolution! as VoiceParsedSegment).qty,
        250,
      );

      // Telugu ₹ budget: yabhai rupayala nune -> 5000p
      final teBudget = MultilingualNlu.parse(
        'yabhai rupayala nune',
        candidates: catalog,
      );
      expect(teBudget.language, VoiceLanguageTag.telugu);
      expect(teBudget.slots.single.budgetPaise, 5000);
      final teOil = teBudget.slots.single.draftResolution! as VoiceParsedSegment;
      expect(teOil.candidate.product.name, 'Mustard Oil');

      // Telugu remove command, price inquiry & khata query.
      final rmTe = MultilingualNlu.parse('chakkara teeyandi');
      expect(rmTe.language, VoiceLanguageTag.telugu);
      expect(rmTe.intentKind, VoiceNluIntentKind.draftCommand);
      expect(rmTe.command, isA<VoiceRemoveItemCommand>());

      final priceTe = MultilingualNlu.parse(
        'chakkara dhara entha',
        candidates: catalog,
      );
      expect(priceTe.language, VoiceLanguageTag.telugu);
      expect(priceTe.intentKind, VoiceNluIntentKind.priceQuery);
      expect(priceTe.priceQuery, isA<PriceQueryMatch>());

      final khataTe = MultilingualNlu.parse('Ramesh gaari khata entha undi');
      expect(khataTe.language, VoiceLanguageTag.telugu);
      expect(khataTe.intentKind, VoiceNluIntentKind.khataLookup);
      expect(khataTe.khataCustomerTerm, 'ramesh');
    });
  });

  group('Phase 137: Code-switched Hinglish & V4 ambiguity guards', () {
    test('parses code-switched Hinglish multi-item utterances with mixed units & budgets', () {
      final mixed = MultilingualNlu.parse(
        'half kg sugar aur 2 packet salt please and ₹35 ka oil plus pauna kilo toor dal',
        candidates: catalog,
      );
      expect(mixed.language, VoiceLanguageTag.hinglish);
      expect(mixed.intentKind, VoiceNluIntentKind.addItems);
      expect(mixed.slots, hasLength(4));
      expect(mixed.confidenceBps, greaterThanOrEqualTo(9000));

      expect(
        (mixed.slots[0].draftResolution! as VoiceParsedSegment).qty,
        500,
      );
      expect(
        (mixed.slots[1].draftResolution! as VoiceParsedSegment).qty,
        2,
      );
      final oil = mixed.slots[2].draftResolution! as VoiceParsedSegment;
      expect(oil.isBudgetLocked, isTrue);
      expect(oil.lockedBudgetPaise, 3500);
      expect(
        (mixed.slots[3].draftResolution! as VoiceParsedSegment).qty,
        750,
      );
    });

    test('never guesses missing quantities or empty speech (V4 safety)', () {
      final emptyRes = MultilingualNlu.parse('   ');
      expect(emptyRes.intentKind, VoiceNluIntentKind.ambiguous);
      expect(emptyRes.confidenceBps, 0);

      final missingQtyTa = MultilingualNlu.parse(
        'சர்க்கரை கொடுங்க',
        candidates: catalog,
      );
      expect(missingQtyTa.language, VoiceLanguageTag.tamil);
      expect(missingQtyTa.intentKind, VoiceNluIntentKind.ambiguous);
      expect(
        missingQtyTa.slots.single.draftResolution,
        isA<AmbiguousVoiceSegment>(),
      );
    });
  });
}
