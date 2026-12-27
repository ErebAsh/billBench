// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExpectedSlot {
  const _ExpectedSlot({
    required this.productName,
    this.qty,
    this.budgetPaise,
  });

  final String productName;
  final int? qty;
  final int? budgetPaise;

  factory _ExpectedSlot.fromJson(Map<String, dynamic> map) {
    return _ExpectedSlot(
      productName: map['productName'] as String,
      qty: map['qty'] as int?,
      budgetPaise: map['budgetPaise'] as int?,
    );
  }
}

class _BenchmarkCase {
  const _BenchmarkCase({
    required this.id,
    required this.language,
    required this.category,
    required this.utterance,
    required this.expectedIntent,
    this.expectedSlots = const <_ExpectedSlot>[],
    this.expectedProduct,
    this.expectedCustomer,
    this.expectedCommandType,
  });

  final String id;
  final String language;
  final String category;
  final String utterance;
  final String expectedIntent;
  final List<_ExpectedSlot> expectedSlots;
  final String? expectedProduct;
  final String? expectedCustomer;
  final String? expectedCommandType;

  factory _BenchmarkCase.fromJson(Map<String, dynamic> map) {
    final rawSlots = map['expectedSlots'];
    final slots = rawSlots is List
        ? rawSlots
            .cast<Map<String, dynamic>>()
            .map(_ExpectedSlot.fromJson)
            .toList(growable: false)
        : const <_ExpectedSlot>[];
    return _BenchmarkCase(
      id: map['id'] as String,
      language: map['language'] as String,
      category: map['category'] as String,
      utterance: map['utterance'] as String,
      expectedIntent: map['expectedIntent'] as String,
      expectedSlots: slots,
      expectedProduct: map['expectedProduct'] as String?,
      expectedCustomer: map['expectedCustomer'] as String?,
      expectedCommandType: map['expectedCommandType'] as String?,
    );
  }
}

List<VoiceProductCandidate> _buildBenchmarkCatalog() {
  return const <VoiceProductCandidate>[
    VoiceProductCandidate(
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
        'chini',
        'shakkar',
        'sakhar',
        'साखर',
        'sakkarai',
        'சர்க்கரை',
        'chakkara',
        'చక్కెర',
      ],
    ),
    VoiceProductCandidate(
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
        'rice',
        'tandul',
        'तांदूळ',
        'arisi',
        'அரிசி',
        'biyyam',
        'బియ్యం',
      ],
    ),
    VoiceProductCandidate(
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
        'sarso tel',
        'nallennai',
        'நல்லெண்ணெய்',
        'nune',
        'నూనె',
      ],
    ),
    VoiceProductCandidate(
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
    VoiceProductCandidate(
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
        'வாழைப்பழம்',
        'arati',
        'అరటి',
      ],
    ),
    VoiceProductCandidate(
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
        'tur dal',
        'dal',
        'daal',
        'तूर डाळ',
        'paruppu',
        'பருப்பு',
        'pappu',
        'పప్పు',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 7,
        name: 'Whole Wheat Flour',
        localName: 'आटा',
        unit: 'kg',
        pricePaise: 4200,
        stockQty: 35000,
        lowStockQty: 3000,
        active: true,
      ),
      aliases: <String>[
        'atta',
        'गेहूं आटा',
        'गव्हाचे पीठ',
        'कோதுமை மாவு',
        'கோதுமை மாவு',
        'గోధుమ పిండి',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 8,
        name: 'Moong Dal',
        localName: 'मूंग दाल',
        unit: 'kg',
        pricePaise: 13000,
        stockQty: 20000,
        lowStockQty: 2000,
        active: true,
      ),
      aliases: <String>[
        'moong',
        'mung dal',
        'मूग डाळ',
        'பாசிப்பருப்பு',
        'పెసరపప్పు',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 9,
        name: 'Tea Patti',
        localName: 'चाय पत्ती',
        unit: 'piece',
        pricePaise: 12000,
        stockQty: 80,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'chai patti',
        'tea',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 10,
        name: 'Dettol Soap',
        localName: 'साबुन',
        unit: 'piece',
        pricePaise: 3800,
        stockQty: 150,
        lowStockQty: 15,
        active: true,
      ),
      aliases: <String>[
        'sabun',
        'soap',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 11,
        name: 'Haldi Powder',
        localName: 'हल्दी',
        unit: 'piece',
        pricePaise: 3500,
        stockQty: 90,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'haldi',
        'turmeric',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 12,
        name: 'Parle-G',
        localName: 'बिस्कुट',
        unit: 'piece',
        pricePaise: 1000,
        stockQty: 300,
        lowStockQty: 30,
        active: true,
      ),
      aliases: <String>[
        'parle g',
        'biscuit',
        'बिस्कीट',
      ],
    ),
  ];
}

({bool passed, String detectedLang, String? failureReason}) _evaluateCase(
  _BenchmarkCase item,
  List<VoiceProductCandidate> catalog,
) {
  final result = MultilingualNlu.parse(item.utterance, candidates: catalog);
  final detectedLang = result.language.code;

  if (result.intentKind.name != item.expectedIntent) {
    return (
      passed: false,
      detectedLang: detectedLang,
      failureReason:
          'intent=${result.intentKind.name}, expected=${item.expectedIntent}',
    );
  }

  switch (item.expectedIntent) {
    case 'addItems':
      if (result.slots.length != item.expectedSlots.length) {
        return (
          passed: false,
          detectedLang: detectedLang,
          failureReason:
              'slots=${result.slots.length}, expected=${item.expectedSlots.length}',
        );
      }
      for (var i = 0; i < item.expectedSlots.length; i++) {
        final exp = item.expectedSlots[i];
        final got = result.slots[i];
        final draft = got.draftResolution;
        if (draft is! VoiceParsedSegment) {
          return (
            passed: false,
            detectedLang: detectedLang,
            failureReason: 'slot[$i] resolved to ${draft.runtimeType}',
          );
        }
        if (draft.candidate.product.name != exp.productName) {
          return (
            passed: false,
            detectedLang: detectedLang,
            failureReason:
                'slot[$i] product=${draft.candidate.product.name}, expected=${exp.productName}',
          );
        }
        if (exp.qty != null && draft.qty != exp.qty) {
          return (
            passed: false,
            detectedLang: detectedLang,
            failureReason: 'slot[$i] qty=${draft.qty}, expected=${exp.qty}',
          );
        }
        if (exp.budgetPaise != null &&
            (!draft.isBudgetLocked ||
                draft.lockedBudgetPaise != exp.budgetPaise ||
                draft.qty <= 0)) {
          return (
            passed: false,
            detectedLang: detectedLang,
            failureReason:
                'slot[$i] budget=${draft.lockedBudgetPaise}, expected=${exp.budgetPaise}',
          );
        }
      }
      return (
        passed: true,
        detectedLang: detectedLang,
        failureReason: null,
      );

    case 'priceQuery':
      final pq = result.priceQuery;
      if (pq is! PriceQueryMatch) {
        return (
          passed: false,
          detectedLang: detectedLang,
          failureReason: 'priceQuery=${pq.runtimeType}, expected=PriceQueryMatch',
        );
      }
      if (pq.candidate.product.name != item.expectedProduct) {
        return (
          passed: false,
          detectedLang: detectedLang,
          failureReason:
              'product=${pq.candidate.product.name}, expected=${item.expectedProduct}',
        );
      }
      return (
        passed: true,
        detectedLang: detectedLang,
        failureReason: null,
      );

    case 'khataLookup':
      if ((result.khataCustomerTerm ?? '').trim().toLowerCase() !=
          (item.expectedCustomer ?? '').trim().toLowerCase()) {
        return (
          passed: false,
          detectedLang: detectedLang,
          failureReason:
              'customer=${result.khataCustomerTerm}, expected=${item.expectedCustomer}',
        );
      }
      return (
        passed: true,
        detectedLang: detectedLang,
        failureReason: null,
      );

    case 'draftCommand':
      final cmd = result.command;
      final ok = switch (item.expectedCommandType) {
        'remove' => cmd is VoiceRemoveItemCommand,
        'clear' => cmd is VoiceClearDraftCommand,
        _ => false,
      };
      if (!ok) {
        return (
          passed: false,
          detectedLang: detectedLang,
          failureReason:
              'cmd=${cmd.runtimeType}, expected=${item.expectedCommandType}',
        );
      }
      return (
        passed: true,
        detectedLang: detectedLang,
        failureReason: null,
      );

    case 'ambiguous':
      return (
        passed: true,
        detectedLang: detectedLang,
        failureReason: null,
      );

    default:
      return (
        passed: false,
        detectedLang: detectedLang,
        failureReason: 'Unsupported expectedIntent=${item.expectedIntent}',
      );
  }
}

void main() {
  test(
    'Phase 142: 500-phrase multi-lingual Voice V3 benchmark passes >= 96% intent & slot accuracy across 5 languages',
    () {
      final fixtureFile = File('test/fixtures/voice_phrases_v3.json');
      expect(
        fixtureFile.existsSync(),
        isTrue,
        reason: 'Missing corpus fixture at test/fixtures/voice_phrases_v3.json',
      );

      final decoded =
          jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
      final rawCases =
          (decoded['cases'] as List<dynamic>).cast<Map<String, dynamic>>();
      final cases =
          rawCases.map(_BenchmarkCase.fromJson).toList(growable: false);

      expect(
        cases.length,
        greaterThanOrEqualTo(500),
        reason: 'Corpus must include at least 500 phrases across 5 languages',
      );

      final catalog = _buildBenchmarkCatalog();
      final totalByLang = <String, int>{};
      final passedByLang = <String, int>{};
      final langMatchByLang = <String, int>{};
      final failures = <String>[];

      final sw = Stopwatch()..start();
      var totalPassed = 0;

      for (final item in cases) {
        totalByLang[item.language] = (totalByLang[item.language] ?? 0) + 1;
        final eval = _evaluateCase(item, catalog);
        if (eval.detectedLang == item.language) {
          langMatchByLang[item.language] =
              (langMatchByLang[item.language] ?? 0) + 1;
        }

        if (eval.passed) {
          totalPassed += 1;
          passedByLang[item.language] =
              (passedByLang[item.language] ?? 0) + 1;
        } else {
          failures.add(
            '${item.id} [${item.language}/${item.category}] "${item.utterance}" -> ${eval.failureReason}',
          );
        }
      }
      sw.stop();

      final overallBps = (totalPassed * 10000) ~/ cases.length;
      final overallPct = overallBps / 100.0;

      // Require all 5 languages to meet strong per-language baselines & overall >= 96.0%.
      expect(
        totalByLang.keys,
        containsAll(<String>['hi', 'mr', 'ta', 'te', 'hinglish']),
      );
      for (final lang in const <String>['hi', 'mr', 'ta', 'te', 'hinglish']) {
        final langTotal = totalByLang[lang] ?? 0;
        final langPass = passedByLang[lang] ?? 0;
        expect(langTotal, greaterThanOrEqualTo(100));
        final langBps = (langPass * 10000) ~/ langTotal;
        expect(
          langBps,
          greaterThanOrEqualTo(9500),
          reason:
              'Language "$lang" accuracy $langPass/$langTotal (${(langBps / 100).toStringAsFixed(2)}%) < 95.0%. Failures:\n${failures.where((f) => f.contains("[$lang/")).take(10).join("\n")}',
        );
      }

      expect(
        overallBps,
        greaterThanOrEqualTo(9600),
        reason:
            'Overall accuracy $totalPassed/${cases.length} (${overallPct.toStringAsFixed(2)}%) < 96.0%. Sample failures:\n${failures.take(15).join("\n")}',
      );
      expect(
        sw.elapsedMilliseconds,
        lessThan(15000),
        reason: '500-phrase benchmark exceeded 15s latency budget (${sw.elapsedMilliseconds}ms)',
      );
    },
  );
}
