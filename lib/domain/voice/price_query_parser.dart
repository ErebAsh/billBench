// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';

/// Parsed read-only price inquiry result (`Phase 85`).
sealed class PriceQueryResult {
  const PriceQueryResult({required this.rawUtterance});

  final String rawUtterance;
}

/// Unambiguous catalog price lookup formatted for bilingual TTS readout (`Phase 85`).
final class PriceQueryMatch extends PriceQueryResult {
  const PriceQueryMatch({
    required super.rawUtterance,
    required this.candidate,
    required this.matchedTerm,
  });

  final VoiceProductCandidate candidate;
  final String matchedTerm;

  /// Generates a concise spoken price phrase in [language] (`'en'` or `'hi'`)
  /// strictly from integer paise.
  String formatSpokenReply({String language = 'en'}) {
    final product = candidate.product;
    final unit = ProductUnit.fromDbValue(product.unit);
    final priceSpeech = CounterTtsFormatter.formatAmount(
      product.pricePaise,
      language: language,
    );
    final unitLabel = switch (unit) {
      ProductUnit.piece => language == 'hi' ? 'प्रति पीस' : 'per piece',
      ProductUnit.kg => language == 'hi' ? 'प्रति किलो' : 'per kilo',
      ProductUnit.litre => language == 'hi' ? 'प्रति लीटर' : 'per litre',
    };
    final name = language == 'hi' &&
            product.localName != null &&
            product.localName!.trim().isNotEmpty
        ? product.localName!.trim()
        : product.name.trim();
    return language == 'hi'
        ? '$name $priceSpeech $unitLabel है'
        : '$name is $priceSpeech $unitLabel';
  }
}

/// Ambiguous or unrecognized price inquiry requiring clarification without touching cart.
final class PriceQueryAmbiguous extends PriceQueryResult {
  const PriceQueryAmbiguous({
    required super.rawUtterance,
    required this.spokenProductTerm,
    required this.matches,
  });

  final String spokenProductTerm;
  final List<VoiceProductCandidate> matches;
}

/// Detects non-mutating Hindi/Hinglish/English spoken price inquiries
/// (`"cheeni ka bhav kya hai"`, `"sugar rate"`, `"how much is oil"`) (`Phase 85`).
abstract final class PriceQueryParser {
  static const Set<String> _strongPriceNouns = <String>{
    'bhav',
    'bhaav',
    'bhaw',
    'rate',
    'rates',
    'price',
    'prices',
    'kimat',
    'keemat',
    'dam',
    'daam',
    'cost',
    'mrp',
    'भाव',
    'दाम',
    'कीमत',
    'रेट',
  };

  static const Set<String> _questionWords = <String>{
    'kya',
    'kitna',
    'kitne',
    'kitni',
    'how',
    'much',
    'what',
    'क्या',
    'कितना',
    'कितने',
    'कितनी',
  };

  static const Set<String> _stopWords = <String>{
    ..._strongPriceNouns,
    ..._questionWords,
    'ka',
    'ki',
    'ke',
    'ko',
    'hai',
    'hain',
    'he',
    'is',
    'are',
    'of',
    'the',
    'for',
    'a',
    'one',
    'ek',
    'per',
    'rupaye',
    'rupee',
    'rupees',
    'rs',
    'kilo',
    'kg',
    'litre',
    'liter',
    'piece',
    'pc',
    'tell',
    'me',
    'batao',
    'bataye',
    'check',
    'please',
    'pls',
    'का',
    'की',
    'के',
    'है',
    'हैं',
    'बताओ',
    'किलो',
    'लीटर',
    'पीस',
    'रुपये',
  };

  /// Returns `true` when [rawUtterance] asks for an item's price/rate rather
  /// than placing an order.
  static bool looksLikePriceQuery(String rawUtterance) {
    final tokens = VoiceNumberLexicon.tokenize(rawUtterance);
    if (tokens.isEmpty) return false;

    final hasPriceNoun = tokens.any(_strongPriceNouns.contains);
    if (hasPriceNoun) return true;

    // Recognize "how much is <item>" or "<item> kitne ka hai" / "<item> kitna hai".
    final hasHowMuch = tokens.contains('how') && tokens.contains('much');
    final hasKitna = tokens.any(
      (String t) =>
          t == 'kitna' ||
          t == 'kitne' ||
          t == 'kitni' ||
          t == 'कितना' ||
          t == 'कितने' ||
          t == 'कितनी',
    );
    final hasQuestionEnding =
        tokens.contains('hai') || tokens.contains('है') || tokens.contains('kya') || tokens.contains('क्या');
    if (hasHowMuch || (hasKitna && hasQuestionEnding)) {
      // Ensure it is not a ₹-budget add order ("20 ka cheeni hai").
      if (VoiceNumberLexicon.extractBudget(tokens) == null) {
        return true;
      }
    }
    return false;
  }

  /// Parses [rawUtterance] as a non-mutating price lookup against active [candidates],
  /// or returns `null` if [rawUtterance] is not a price inquiry.
  static PriceQueryResult? parse(
    String rawUtterance, {
    required List<VoiceProductCandidate> candidates,
  }) {
    if (!looksLikePriceQuery(rawUtterance)) return null;

    final tokens = VoiceNumberLexicon.tokenize(rawUtterance);
    final queryTokens = tokens
        .where((String t) => !_stopWords.contains(t))
        .toList(growable: false);
    final query = queryTokens.join(' ').trim();
    if (query.isEmpty) {
      return PriceQueryAmbiguous(
        rawUtterance: rawUtterance,
        spokenProductTerm: '',
        matches: const <VoiceProductCandidate>[],
      );
    }

    final scored = <({VoiceProductCandidate candidate, String term, int score})>[];
    for (final candidate in candidates.where((VoiceProductCandidate c) => c.product.active)) {
      final terms = <String>[
        candidate.product.name,
        if (candidate.product.localName != null &&
            candidate.product.localName!.trim().isNotEmpty)
          candidate.product.localName!,
        ...candidate.aliases,
      ];
      var bestScore = 0;
      var bestTerm = candidate.product.name;

      for (final raw in terms) {
        final norm = VoiceNumberLexicon.normalizeText(raw);
        if (norm.isEmpty) continue;
        final termTokens = norm
            .split(RegExp(r'[\s\-_/]+'))
            .where((String t) => t.isNotEmpty)
            .toList(growable: false);

        var score = 0;
        if (norm == query) {
          score = 100;
        } else if (norm.startsWith(query)) {
          score = 88;
        } else if (queryTokens.every(
          (String q) => termTokens.any(
            (String t) => t == q || (q.length >= 3 && t.startsWith(q)),
          ),
        )) {
          score = 80;
        } else if (norm.contains(query) && query.length >= 3) {
          score = 68;
        }
        if (score > bestScore) {
          bestScore = score;
          bestTerm = raw.trim();
        }
      }

      if (bestScore > 0) {
        scored.add((candidate: candidate, term: bestTerm, score: bestScore));
      }
    }

    if (scored.isEmpty) {
      return PriceQueryAmbiguous(
        rawUtterance: rawUtterance,
        spokenProductTerm: query,
        matches: const <VoiceProductCandidate>[],
      );
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.candidate.product.name.compareTo(b.candidate.product.name);
    });

    final top = scored.first;
    final strictWinner =
        scored.length == 1 || (top.score >= 95 && scored[1].score < 95);
    if (strictWinner) {
      return PriceQueryMatch(
        rawUtterance: rawUtterance,
        candidate: top.candidate,
        matchedTerm: top.term,
      );
    }

    return PriceQueryAmbiguous(
      rawUtterance: rawUtterance,
      spokenProductTerm: query,
      matches: scored.map((s) => s.candidate).toList(growable: false),
    );
  }
}
