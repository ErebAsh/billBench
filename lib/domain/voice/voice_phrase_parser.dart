// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/unit_normalizer.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';

/// Product catalog record paired with its spoken `product_aliases` (`V3`, `U1`).
class VoiceProductCandidate {
  const VoiceProductCandidate({
    required this.product,
    this.aliases = const <String>[],
  });

  final ProductRow product;
  final List<String> aliases;
}

/// Ranked candidate option surfaced when multiple items share a spoken term (`V3`).
class VoiceProductMatch {
  const VoiceProductMatch({
    required this.candidate,
    required this.qty,
    required this.unit,
    required this.matchedTerm,
    required this.score,
    this.isBudgetLocked = false,
    this.lockedBudgetPaise,
  });

  final VoiceProductCandidate candidate;
  final int qty;
  final ProductUnit unit;
  final String matchedTerm;
  final int score;
  final bool isBudgetLocked;
  final int? lockedBudgetPaise;
}

/// Explicit cause for rejecting or re-prompting a voice segment (`V4`).
enum VoiceAmbiguityReason {
  emptyUtterance,
  missingQuantity,
  missingProduct,
  incompatibleUnitOrQuantity,
  unknownProduct,
}

/// Sealed result of parsing a single spoken voice segment (`V1`, `V3`, `V4`).
sealed class VoiceSegmentResult {
  const VoiceSegmentResult({required this.rawUtterance});

  final String rawUtterance;
}

/// Single unambiguous item match with validated integer base quantity (`V1`, `V6`).
final class VoiceParsedSegment extends VoiceSegmentResult {
  const VoiceParsedSegment({
    required super.rawUtterance,
    required this.candidate,
    required this.qty,
    required this.unit,
    required this.matchedTerm,
    required this.spokenProductTerm,
    required this.quantityPhrase,
    required this.score,
    this.isBudgetLocked = false,
    this.lockedBudgetPaise,
  });

  final VoiceProductCandidate candidate;
  final int qty;
  final ProductUnit unit;
  final String matchedTerm;
  final String spokenProductTerm;
  final String quantityPhrase;
  final int score;
  final bool isBudgetLocked;
  final int? lockedBudgetPaise;
}

/// Disambiguation prompt when multiple catalog products match a spoken query (`V3`).
final class VoiceChoiceSegment extends VoiceSegmentResult {
  VoiceChoiceSegment({
    required super.rawUtterance,
    required List<VoiceProductMatch> matches,
    required this.spokenProductTerm,
    required this.quantityPhrase,
    this.isBudgetLocked = false,
    this.lockedBudgetPaise,
  }) : matches = List<VoiceProductMatch>.unmodifiable(matches);

  final List<VoiceProductMatch> matches;
  final String spokenProductTerm;
  final String quantityPhrase;
  final bool isBudgetLocked;
  final int? lockedBudgetPaise;
}

/// Non-guessing fallback prompt surfaced when quantity, unit, or item is unclear (`V4`).
final class AmbiguousVoiceSegment extends VoiceSegmentResult {
  const AmbiguousVoiceSegment({
    required super.rawUtterance,
    required this.reason,
    required this.promptMessage,
    this.spokenProductTerm,
    this.quantityExpression,
    this.budgetExpression,
  });

  final VoiceAmbiguityReason reason;
  final String promptMessage;
  final String? spokenProductTerm;
  final VoiceQuantityExpression? quantityExpression;
  final VoiceBudgetExpression? budgetExpression;
}

/// Parses single Hindi/Hinglish/English utterances into structured draft segments
/// without ever guessing missing quantities (`V1`, `V3`, `V4`).
abstract final class VoicePhraseParser {
  static const Set<String> _fillerWords = <String>{
    'ki',
    'ka',
    'ke',
    'ko',
    'se',
    'of',
    'please',
    'pls',
    'give',
    'me',
    'dena',
    'de',
    'chahiye',
    'bhai',
    'bhaiya',
    'wali',
    'wala',
    'wale',
    'की',
    'का',
    'के',
    'को',
    'से',
    'देना',
    'दीजिए',
    'चाहिए',
  };

  /// Parses a single item utterance [rawUtterance] against active [candidates],
  /// optionally using [storeFrequencies] for deterministic tie-breaking (`Phase 153`).
  static VoiceSegmentResult parseSingle(
    String rawUtterance, {
    required List<VoiceProductCandidate> candidates,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final tokens = VoiceNumberLexicon.tokenize(rawUtterance);
    if (tokens.isEmpty) {
      return AmbiguousVoiceSegment(
        rawUtterance: rawUtterance,
        reason: VoiceAmbiguityReason.emptyUtterance,
        promptMessage: 'Did not hear an item or quantity. Please speak again.',
      );
    }

    final budget = VoiceNumberLexicon.extractBudget(tokens);
    final regionalQuantity = budget == null
        ? UnitNormalizer.extractRegionalExpression(tokens)
        : null;
    final quantity = budget == null
        ? (regionalQuantity ?? VoiceNumberLexicon.extractQuantity(tokens))
        : null;
    final allowRegionalLooseForBothMassAndVolume = regionalQuantity != null &&
        tokens.any(
          (String t) =>
              UnitNormalizer.paoWords.contains(t) ||
              UnitNormalizer.serWords.contains(t),
        ) &&
        !tokens.any(
          (String t) =>
              VoiceNumberLexicon.unitMap[t] == VoiceUnitKind.kilogram ||
              VoiceNumberLexicon.unitMap[t] == VoiceUnitKind.litre,
        );

    if (budget == null && quantity == null) {
      final productTerm = _extractProductTerm(tokens, const <int>{});
      return AmbiguousVoiceSegment(
        rawUtterance: rawUtterance,
        reason: VoiceAmbiguityReason.missingQuantity,
        spokenProductTerm: productTerm.isEmpty ? null : productTerm,
        promptMessage: productTerm.isEmpty
            ? 'Please mention item name and quantity (e.g. "aadha kilo cheeni").'
            : 'How much "$productTerm"? Please say exact weight, volume, or count.',
      );
    }

    final consumedIndices =
        budget?.consumedTokenIndices ?? quantity!.consumedTokenIndices;
    final matchedPhrase = budget?.matchedPhrase ?? quantity!.matchedPhrase;

    final productTerm = _extractProductTerm(tokens, consumedIndices);
    if (productTerm.isEmpty) {
      return AmbiguousVoiceSegment(
        rawUtterance: rawUtterance,
        reason: VoiceAmbiguityReason.missingProduct,
        quantityExpression: quantity,
        budgetExpression: budget,
        promptMessage:
            'Heard "$matchedPhrase", but which item do you want?',
      );
    }

    final activeCandidates = candidates
        .where((VoiceProductCandidate c) => c.product.active)
        .toList(growable: false);
    final queryTokens =
        productTerm.split(' ').where((String t) => t.isNotEmpty).toList();

    final ranked = <VoiceProductMatch>[];
    var hadNameMatchWithIncompatibleUnit = false;

    for (final candidate in activeCandidates) {
      final scored = _scoreCandidate(
        normalizedQuery: productTerm,
        queryTokens: queryTokens,
        candidate: candidate,
        storeFrequencies: storeFrequencies,
      );
      if (scored == null) continue;

      final productUnit = ProductUnit.fromDbValue(candidate.product.unit);
      if (budget != null) {
        if (productUnit == ProductUnit.piece ||
            candidate.product.pricePaise <= 0) {
          hadNameMatchWithIncompatibleUnit = true;
          continue;
        }
        final budgetLine = computeBudgetLine(
          budgetPaise: budget.budgetPaise,
          pricePaise: candidate.product.pricePaise,
          unit: productUnit,
        );
        ranked.add(
          VoiceProductMatch(
            candidate: candidate,
            qty: budgetLine.qty,
            unit: productUnit,
            matchedTerm: scored.term,
            score: scored.score,
            isBudgetLocked: true,
            lockedBudgetPaise: budgetLine.lineTotalPaise,
          ),
        );
        continue;
      }

      final resolvedQty = allowRegionalLooseForBothMassAndVolume
          ? (productUnit == ProductUnit.piece ? null : quantity!.milliUnits)
          : quantity!.resolveForProductUnit(productUnit);
      if (resolvedQty == null || resolvedQty <= 0) {
        hadNameMatchWithIncompatibleUnit = true;
        continue;
      }

      ranked.add(
        VoiceProductMatch(
          candidate: candidate,
          qty: resolvedQty,
          unit: productUnit,
          matchedTerm: scored.term,
          score: scored.score,
        ),
      );
    }

    if (ranked.isEmpty) {
      if (hadNameMatchWithIncompatibleUnit) {
        return AmbiguousVoiceSegment(
          rawUtterance: rawUtterance,
          reason: VoiceAmbiguityReason.incompatibleUnitOrQuantity,
          spokenProductTerm: productTerm,
          quantityExpression: quantity,
          budgetExpression: budget,
          promptMessage:
              '"$matchedPhrase" does not match the unit of "$productTerm". Please clarify.',
        );
      }

      return AmbiguousVoiceSegment(
        rawUtterance: rawUtterance,
        reason: VoiceAmbiguityReason.unknownProduct,
        spokenProductTerm: productTerm,
        quantityExpression: quantity,
        budgetExpression: budget,
        promptMessage: 'No item matches "$productTerm". Search or create it?',
      );
    }

    ranked.sort((VoiceProductMatch a, VoiceProductMatch b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byFreq = PhoneticMatcher.frequencyOf(
        b.candidate.product.id,
        storeFrequencies,
      ).compareTo(
        PhoneticMatcher.frequencyOf(a.candidate.product.id, storeFrequencies),
      );
      if (byFreq != 0) return byFreq;
      final byName = a.candidate.product.name.toLowerCase().compareTo(
            b.candidate.product.name.toLowerCase(),
          );
      if (byName != 0) return byName;
      return a.candidate.product.id.compareTo(b.candidate.product.id);
    });

    final top = ranked.first;
    final hasStrictWinner =
        ranked.length == 1 || (top.score >= 95 && ranked[1].score < 95);

    if (hasStrictWinner) {
      return VoiceParsedSegment(
        rawUtterance: rawUtterance,
        candidate: top.candidate,
        qty: top.qty,
        unit: top.unit,
        matchedTerm: top.matchedTerm,
        spokenProductTerm: productTerm,
        quantityPhrase: matchedPhrase,
        score: top.score,
        isBudgetLocked: top.isBudgetLocked,
        lockedBudgetPaise: top.lockedBudgetPaise,
      );
    }

    return VoiceChoiceSegment(
      rawUtterance: rawUtterance,
      matches: ranked,
      spokenProductTerm: productTerm,
      quantityPhrase: matchedPhrase,
      isBudgetLocked: budget != null,
      lockedBudgetPaise: budget?.budgetPaise,
    );
  }

  static String _extractProductTerm(
    List<String> tokens,
    Set<int> quantityIndices,
  ) {
    final kept = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      if (quantityIndices.contains(i)) continue;
      final token = tokens[i];
      if (_fillerWords.contains(token)) continue;
      // Strip trailing standalone `"do"` / `"दो"` verb ("give").
      if (i == tokens.length - 1 && (token == 'do' || token == 'दो')) {
        continue;
      }
      kept.add(token);
    }
    return kept.join(' ').trim();
  }

  static ({String term, int score})? _scoreCandidate({
    required String normalizedQuery,
    required List<String> queryTokens,
    required VoiceProductCandidate candidate,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final searchTerms = <({String raw, int exactBonus})>[
      (raw: candidate.product.name, exactBonus: 5),
      if (candidate.product.localName != null &&
          candidate.product.localName!.trim().isNotEmpty)
        (raw: candidate.product.localName!, exactBonus: 3),
      for (final alias in candidate.aliases)
        if (alias.trim().isNotEmpty) (raw: alias, exactBonus: 0),
    ];

    final freqBoost = PhoneticMatcher.frequencyTierBoost(
      PhoneticMatcher.frequencyOf(candidate.product.id, storeFrequencies),
    );

    ({String term, int score})? best;

    for (final entry in searchTerms) {
      final normalizedTerm = VoiceNumberLexicon.normalizeText(entry.raw);
      if (normalizedTerm.isEmpty) continue;

      final termTokens = normalizedTerm
          .split(RegExp(r'[\s\-_/]+'))
          .where((String t) => t.isNotEmpty)
          .toList(growable: false);

      var score = 0;
      if (normalizedTerm == normalizedQuery) {
        score = 100 + entry.exactBonus;
      } else if (normalizedTerm.startsWith(normalizedQuery)) {
        score = 88 + freqBoost;
      } else if (_containsAllTokens(termTokens, queryTokens)) {
        score = 80 + freqBoost;
      } else if (normalizedTerm.contains(normalizedQuery) &&
          normalizedQuery.length >= 3) {
        score = 68 + freqBoost;
      } else {
        final overlap = _countTokenOverlap(termTokens, queryTokens);
        if (overlap > 0) {
          score = 50 + (overlap * 10).clamp(0, 15) + freqBoost;
        }
      }

      if (score > 0 && (best == null || score > best.score)) {
        best = (term: entry.raw.trim(), score: score);
      }
    }

    if (best == null || best.score < 95) {
      final phonetic = PhoneticMatcher.scoreCandidate(
        query: normalizedQuery,
        candidate: candidate,
        minimumThreshold: 78,
        storeFrequencies: storeFrequencies,
      );
      if (phonetic != null && (best == null || phonetic.score > best.score)) {
        return (term: phonetic.matchedTerm, score: phonetic.score);
      }
    }

    return best;
  }

  static bool _containsAllTokens(
    List<String> haystackTokens,
    List<String> needleTokens,
  ) {
    if (needleTokens.isEmpty) return false;
    for (final needle in needleTokens) {
      final matched = haystackTokens.any(
        (String token) =>
            token == needle || (needle.length >= 3 && token.startsWith(needle)),
      );
      if (!matched) return false;
    }
    return true;
  }

  static int _countTokenOverlap(
    List<String> haystackTokens,
    List<String> needleTokens,
  ) {
    var count = 0;
    for (final needle in needleTokens) {
      if (needle.length < 2) continue;
      if (haystackTokens.contains(needle)) {
        count += 1;
      }
    }
    return count;
  }
}
