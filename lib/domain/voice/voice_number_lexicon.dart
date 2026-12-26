// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';

/// Unit class spoken inside a voice billing utterance (`V1`).
enum VoiceUnitKind {
  kilogram,
  gram,
  litre,
  millilitre,
  count,
}

/// Parsed quantity + unit tokens extracted from an utterance without floats.
class VoiceQuantityExpression {
  const VoiceQuantityExpression({
    required this.milliUnits,
    required this.unitKind,
    required this.consumedTokenIndices,
    required this.matchedPhrase,
  });

  /// Numeric magnitude scaled by `1000` (e.g. `dedh` -> `1500`, `2` -> `2000`).
  final int milliUnits;

  /// Explicit unit if spoken, or `null` when only a bare number/fraction appeared.
  final VoiceUnitKind? unitKind;

  /// Indices into the normalized token list belonging to the quantity phrase.
  final Set<int> consumedTokenIndices;

  /// Original normalized quantity phrase for confirmation/audit display.
  final String matchedPhrase;

  /// Resolves [milliUnits] + [unitKind] into integer base units (`pc`, `g`, `ml`)
  /// compatible with [productUnit], returning `null` if missing/incompatible (`V4`).
  int? resolveForProductUnit(ProductUnit productUnit) {
    if (milliUnits <= 0) return null;

    switch (productUnit) {
      case ProductUnit.kg:
        if (unitKind == VoiceUnitKind.kilogram) {
          return milliUnits;
        }
        if (unitKind == VoiceUnitKind.gram) {
          if (milliUnits % 1000 != 0) return null;
          return milliUnits ~/ 1000;
        }
        return null;

      case ProductUnit.litre:
        if (unitKind == VoiceUnitKind.litre) {
          return milliUnits;
        }
        if (unitKind == VoiceUnitKind.millilitre) {
          if (milliUnits % 1000 != 0) return null;
          return milliUnits ~/ 1000;
        }
        return null;

      case ProductUnit.piece:
        if (unitKind != null && unitKind != VoiceUnitKind.count) {
          return null;
        }
        if (milliUnits % 1000 != 0) return null;
        return milliUnits ~/ 1000;
    }
  }
}

/// Parsed rupee-budget expression extracted from an utterance (`V6`, `T15`).
class VoiceBudgetExpression {
  const VoiceBudgetExpression({
    required this.budgetPaise,
    required this.consumedTokenIndices,
    required this.matchedPhrase,
  });

  final int budgetPaise;
  final Set<int> consumedTokenIndices;
  final String matchedPhrase;
}

/// Offline Hindi, Hinglish, Devanagari, and English number + fraction lexicon (`V1`).
abstract final class VoiceNumberLexicon {
  /// Normalizes Devanagari digits (`०`..`९`), punctuation, and case.
  static String normalizeText(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 0x0966 && rune <= 0x096F) {
        buffer.writeCharCode(0x30 + (rune - 0x0966));
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'[,?!;|]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Splits normalized text into tokens, separating attached unit suffixes
  /// such as `500g`, `2kg`, `250ml`, `1l`, `2pcs` and currency tokens (`₹20`, `rs20`, `20rs`).
  static List<String> tokenize(String raw) {
    final normalized = normalizeText(raw);
    if (normalized.isEmpty) return const <String>[];

    final out = <String>[];
    for (final rawToken in normalized.split(' ')) {
      if (rawToken.isEmpty) continue;
      if (rawToken.startsWith('₹') && rawToken.length > 1) {
        out.add('₹');
        _emitSplitToken(out, rawToken.substring(1));
      } else {
        _emitSplitToken(out, rawToken);
      }
    }
    return out;
  }

  static void _emitSplitToken(List<String> out, String token) {
    if (token.isEmpty) return;

    final attachedPrefixRs = _attachedPrefixRsPattern.firstMatch(token);
    if (attachedPrefixRs != null) {
      out.add('rs');
      out.add(attachedPrefixRs.group(1)!);
      return;
    }

    final attachedSuffixRs = _attachedSuffixRsPattern.firstMatch(token);
    if (attachedSuffixRs != null) {
      out.add(attachedSuffixRs.group(1)!);
      out.add('rs');
      return;
    }

    final attachedUnit = _attachedUnitPattern.firstMatch(token);
    if (attachedUnit != null) {
      out.add(attachedUnit.group(1)!);
      out.add(attachedUnit.group(2)!);
      return;
    }

    out.add(token);
  }

  /// Extracts a rupee-budget expression (`"₹20"`, `"20 rupaye ki"`, `"50 ka"`)
  /// from [tokens], returning `null` if no currency/budget pattern matches (`V6`).
  static VoiceBudgetExpression? extractBudget(List<String> tokens) {
    if (tokens.isEmpty) return null;

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];

      // Pattern 1: Currency prefix (`₹20`, `rs 20`, `rupees 20`) + optional `ka/ki/ke`.
      if (_currencyTokens.contains(token) && i + 1 < tokens.length) {
        final amount = _tryParseBudgetAmount(tokens, i + 1);
        if (amount != null) {
          var totalTokens = 1 + amount.tokenCount;
          final afterAmountIdx = i + totalTokens;
          if (afterAmountIdx < tokens.length &&
              _budgetPostpositions.contains(tokens[afterAmountIdx])) {
            totalTokens += 1;
          }
          return VoiceBudgetExpression(
            budgetPaise: amount.paise,
            consumedTokenIndices: <int>{
              for (var k = i; k < i + totalTokens; k++) k,
            },
            matchedPhrase: tokens.sublist(i, i + totalTokens).join(' '),
          );
        }
      }

      // Pattern 2 & 3: Number + currency (`20 rupaye [ki]`) OR Number + budget postposition (`50 ka`).
      final amount = _tryParseBudgetAmount(tokens, i);
      if (amount == null) continue;

      final afterNumIdx = i + amount.tokenCount;
      if (afterNumIdx >= tokens.length) continue;
      final nextToken = tokens[afterNumIdx];

      if (_currencyTokens.contains(nextToken)) {
        var totalTokens = amount.tokenCount + 1;
        final postIdx = i + totalTokens;
        if (postIdx < tokens.length &&
            _budgetPostpositions.contains(tokens[postIdx])) {
          totalTokens += 1;
        }
        return VoiceBudgetExpression(
          budgetPaise: amount.paise,
          consumedTokenIndices: <int>{
            for (var k = i; k < i + totalTokens; k++) k,
          },
          matchedPhrase: tokens.sublist(i, i + totalTokens).join(' '),
        );
      }

      if (_budgetPostpositions.contains(nextToken)) {
        final totalTokens = amount.tokenCount + 1;
        return VoiceBudgetExpression(
          budgetPaise: amount.paise,
          consumedTokenIndices: <int>{
            for (var k = i; k < i + totalTokens; k++) k,
          },
          matchedPhrase: tokens.sublist(i, i + totalTokens).join(' '),
        );
      }
    }

    return null;
  }

  /// Extracts a quantity + unit expression from [tokens], or returns `null`
  /// if no unambiguous quantity expression exists (`V4`).
  static VoiceQuantityExpression? extractQuantity(List<String> tokens) {
    if (tokens.isEmpty) return null;

    // 1. Scan left-to-right for fraction modifiers (`dedh`, `sava do`, `paune teen`, `sadhe teen`)
    //    or numeric expressions (`ek`, `2.5`, `twenty five`, `500`).
    for (var i = 0; i < tokens.length; i++) {
      // In Hindi, trailing `do`/`दो` at the end of a phrase (`"cheeni do"`) is the
      // verb "give", not the cardinal number 2 (unless followed by a unit).
      if (i == tokens.length - 1 &&
          (tokens[i] == 'do' || tokens[i] == 'दो')) {
        continue;
      }

      final parsedNumber = _tryParseNumberExpression(tokens, i);
      if (parsedNumber == null) continue;

      final afterNumIdx = i + parsedNumber.tokenCount;
      VoiceUnitKind? unitKind;
      var totalTokens = parsedNumber.tokenCount;

      if (afterNumIdx < tokens.length) {
        unitKind = unitMap[tokens[afterNumIdx]];
        if (unitKind != null) {
          totalTokens += 1;
        }
      }

      // Disallow stray unit-incompatible half modifiers without unit on piece items later;
      // here we preserve exact token indices and matched phrase.
      final consumed = <int>{
        for (var k = i; k < i + totalTokens; k++) k,
      };
      final phrase = tokens.sublist(i, i + totalTokens).join(' ');
      return VoiceQuantityExpression(
        milliUnits: parsedNumber.milliUnits,
        unitKind: unitKind,
        consumedTokenIndices: consumed,
        matchedPhrase: phrase,
      );
    }

    return null;
  }

  static _NumberMatch? _tryParseNumberExpression(List<String> tokens, int idx) {
    final token = tokens[idx];

    // Check fixed standalone fractions (`dedh`, `dhai`).
    final fixedFraction = _fixedFractions[token];
    if (fixedFraction != null) {
      return _NumberMatch(milliUnits: fixedFraction, tokenCount: 1);
    }

    // Check `saade / sadhe <N>` (N + 0.5). Requires an integer after it.
    if (_sadheWords.contains(token)) {
      final nextInt = _tryParseCardinalInteger(tokens, idx + 1);
      if (nextInt == null || nextInt.value <= 0) return null;
      return _NumberMatch(
        milliUnits: nextInt.value * 1000 + 500,
        tokenCount: 1 + nextInt.tokenCount,
      );
    }

    // Check `sava <N>` (N + 0.25) or standalone `sava` (1.25).
    if (_savaWords.contains(token)) {
      final nextInt = _tryParseCardinalInteger(tokens, idx + 1);
      if (nextInt != null && nextInt.value > 0) {
        return _NumberMatch(
          milliUnits: nextInt.value * 1000 + 250,
          tokenCount: 1 + nextInt.tokenCount,
        );
      }
      return const _NumberMatch(milliUnits: 1250, tokenCount: 1);
    }

    // Check `paune <N>` (N - 0.25) or standalone `pauna` / `paun` (0.75).
    if (_paunaWords.contains(token)) {
      if (token == 'paune' || token == 'पौने') {
        final nextInt = _tryParseCardinalInteger(tokens, idx + 1);
        if (nextInt != null && nextInt.value >= 2) {
          return _NumberMatch(
            milliUnits: nextInt.value * 1000 - 250,
            tokenCount: 1 + nextInt.tokenCount,
          );
        }
        return null;
      }
      return const _NumberMatch(milliUnits: 750, tokenCount: 1);
    }

    // Check standalone fractional words (`pav` -> 0.25, `aadha` -> 0.50).
    final simpleFraction = _standaloneFractions[token];
    if (simpleFraction != null) {
      return _NumberMatch(milliUnits: simpleFraction, tokenCount: 1);
    }

    // Check integer + trailing `"and half"`, `"and a half"`, `"aur aadha"`.
    final cardinal = _tryParseCardinalInteger(tokens, idx);
    if (cardinal != null) {
      final nextIdx = idx + cardinal.tokenCount;
      if (nextIdx + 1 < tokens.length &&
          (tokens[nextIdx] == 'and' ||
              tokens[nextIdx] == 'aur' ||
              tokens[nextIdx] == 'और')) {
        if (_halfOnlyWords.contains(tokens[nextIdx + 1])) {
          return _NumberMatch(
            milliUnits: cardinal.value * 1000 + 500,
            tokenCount: cardinal.tokenCount + 2,
          );
        }
        if (nextIdx + 2 < tokens.length &&
            tokens[nextIdx + 1] == 'a' &&
            _halfOnlyWords.contains(tokens[nextIdx + 2])) {
          return _NumberMatch(
            milliUnits: cardinal.value * 1000 + 500,
            tokenCount: cardinal.tokenCount + 3,
          );
        }
      }
      return _NumberMatch(
        milliUnits: cardinal.value * 1000,
        tokenCount: cardinal.tokenCount,
      );
    }

    // Check decimal numeric strings (`2.5`, `0.5`, `1.250`) in pure integer math.
    final decimalMilli = parseDecimalToMilliUnits(token);
    if (decimalMilli != null) {
      return _NumberMatch(milliUnits: decimalMilli, tokenCount: 1);
    }

    return null;
  }

  /// Parses English (`twenty five`, `one`..`hundred`), Hindi/Hinglish (`ek`..`sau`),
  /// or integer digits into an exact positive integer.
  static _IntMatch? _tryParseCardinalInteger(List<String> tokens, int idx) {
    if (idx >= tokens.length) return null;
    final first = tokens[idx];

    if (_digitsOnly.hasMatch(first)) {
      final parsed = int.tryParse(first);
      if (parsed != null && parsed > 0) {
        return _IntMatch(value: parsed, tokenCount: 1);
      }
      return null;
    }

    final exactWord = numberWords[first];
    if (exactWord == null || exactWord <= 0) return null;

    // Combine compound English tens + units (`twenty five` -> 25).
    if (exactWord >= 20 &&
        exactWord <= 90 &&
        exactWord % 10 == 0 &&
        idx + 1 < tokens.length) {
      final ones = _englishUnitWords[tokens[idx + 1]];
      if (ones != null && ones >= 1 && ones <= 9) {
        return _IntMatch(value: exactWord + ones, tokenCount: 2);
      }
    }

    return _IntMatch(value: exactWord, tokenCount: 1);
  }

  /// Converts a positive decimal or integer string (`2.5`, `0.75`) to `milliUnits`.
  static int? parseDecimalToMilliUnits(String raw) {
    final trimmed = raw.trim();
    if (!_decimalPattern.hasMatch(trimmed)) return null;

    final dotIdx = trimmed.indexOf('.');
    if (dotIdx == -1) {
      final whole = int.tryParse(trimmed);
      return whole != null && whole > 0 ? whole * 1000 : null;
    }

    final intStr = trimmed.substring(0, dotIdx);
    final fracStr = trimmed.substring(dotIdx + 1);
    if (fracStr.length > 3) return null;

    final intPart = intStr.isEmpty ? 0 : int.parse(intStr);
    final fracPart = int.parse(fracStr.padRight(3, '0'));
    final total = intPart * 1000 + fracPart;
    return total > 0 ? total : null;
  }

  static ({int paise, int tokenCount})? _tryParseBudgetAmount(
    List<String> tokens,
    int idx,
  ) {
    if (idx >= tokens.length) return null;
    final token = tokens[idx];

    final numericPaise = PaiseFormatter.parseInput(token);
    if (numericPaise != null && numericPaise > 0) {
      return (paise: numericPaise, tokenCount: 1);
    }

    final cardinal = _tryParseCardinalInteger(tokens, idx);
    if (cardinal != null && cardinal.value > 0) {
      return (paise: cardinal.value * 100, tokenCount: cardinal.tokenCount);
    }

    return null;
  }

  static final RegExp _digitsOnly = RegExp(r'^[0-9]+$');
  static final RegExp _decimalPattern = RegExp(
    r'^(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$',
  );
  static final RegExp _attachedPrefixRsPattern = RegExp(
    r'^rs\.?([0-9]+(?:\.[0-9]+)?)$',
  );
  static final RegExp _attachedSuffixRsPattern = RegExp(
    r'^([0-9]+(?:\.[0-9]+)?)(?:rs|₹)$',
  );
  static final RegExp _attachedUnitPattern = RegExp(
    r'^([0-9]+(?:\.[0-9]+)?)(kg|kgs|g|gm|gms|gram|grams|l|ltr|litre|litres|liter|liters|ml|pc|pcs|piece|pieces|pkt|pkts|packet|packets)$',
  );

  static const Set<String> _currencyTokens = <String>{
    '₹',
    'rs',
    'rs.',
    'inr',
    'rupaye',
    'rupay',
    'rupee',
    'rupees',
    'रुपये',
    'रुपए',
    'रुपया',
  };

  static const Set<String> _budgetPostpositions = <String>{
    'ka',
    'ki',
    'ke',
    'wala',
    'wale',
    'wali',
    'का',
    'की',
    'के',
  };

  static const Set<String> _sadheWords = <String>{
    'sadhe',
    'saade',
    'sadha',
    'साढ़े',
    'साढे',
  };

  static const Set<String> _savaWords = <String>{
    'sava',
    'sawa',
    'सवा',
  };

  static const Set<String> _paunaWords = <String>{
    'pauna',
    'paun',
    'paune',
    'पौना',
    'पौन',
    'पौने',
  };

  static const Set<String> _halfOnlyWords = <String>{
    'half',
    'aadha',
    'adha',
    'आधा',
  };

  static const Map<String, int> _fixedFractions = <String, int>{
    'dedh': 1500,
    'derh': 1500,
    'डेढ़': 1500,
    'डेढ': 1500,
    'dhai': 2500,
    'dhaai': 2500,
    'ढाई': 2500,
  };

  static const Map<String, int> _standaloneFractions = <String, int>{
    'pav': 250,
    'paav': 250,
    'quarter': 250,
    'पाव': 250,
    'aadha': 500,
    'adha': 500,
    'aadhi': 500,
    'adhi': 500,
    'half': 500,
    'आधा': 500,
    'आधी': 500,
    'pauna': 750,
    'paun': 750,
    'पौना': 750,
    'पौन': 750,
  };

  static const Map<String, int> _englishUnitWords = <String, int>{
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
  };

  /// Spoken Hindi, Hinglish, Devanagari, and English number lexicon (`1`..`100`).
  static const Map<String, int> numberWords = <String, int>{
    'ek': 1,
    'one': 1,
    'एक': 1,
    'do': 2,
    'two': 2,
    'दो': 2,
    'teen': 3,
    'three': 3,
    'तीन': 3,
    'char': 4,
    'chaar': 4,
    'four': 4,
    'चार': 4,
    'panch': 5,
    'paanch': 5,
    'five': 5,
    'पांच': 5,
    'पाँच': 5,
    'chhe': 6,
    'che': 6,
    'chhah': 6,
    'six': 6,
    'छह': 6,
    'छः': 6,
    'saat': 7,
    'sat': 7,
    'seven': 7,
    'सात': 7,
    'aath': 8,
    'ath': 8,
    'eight': 8,
    'आठ': 8,
    'nau': 9,
    'nine': 9,
    'नौ': 9,
    'das': 10,
    'dus': 10,
    'ten': 10,
    'दस': 10,
    'gyarah': 11,
    'eleven': 11,
    'ग्यारह': 11,
    'barah': 12,
    'twelve': 12,
    'बारह': 12,
    'terah': 13,
    'thirteen': 13,
    'तेरह': 13,
    'chaudah': 14,
    'fourteen': 14,
    'चौदह': 14,
    'pandrah': 15,
    'fifteen': 15,
    'पंद्रह': 15,
    'solah': 16,
    'sixteen': 16,
    'सोलह': 16,
    'satrah': 17,
    'seventeen': 17,
    'सत्रह': 17,
    'atharah': 18,
    'eighteen': 18,
    'अठारह': 18,
    'unnis': 19,
    'nineteen': 19,
    'उन्नीस': 19,
    'bees': 20,
    'twenty': 20,
    'बीस': 20,
    'pachis': 25,
    'pachchis': 25,
    'पच्चीस': 25,
    'tees': 30,
    'thirty': 30,
    'तीस': 30,
    'chalis': 40,
    'chaalis': 40,
    'forty': 40,
    'चालीस': 40,
    'pachas': 50,
    'pachaas': 50,
    'fifty': 50,
    'पचास': 50,
    'saath': 60,
    'sixty': 60,
    'साठ': 60,
    'sattar': 70,
    'seventy': 70,
    'सत्तर': 70,
    'pachhattar': 75,
    'पचहत्तर': 75,
    'assi': 80,
    'eighty': 80,
    'अस्सी': 80,
    'nabbe': 90,
    'ninety': 90,
    'नब्बे': 90,
    'sau': 100,
    'so': 100,
    'hundred': 100,
    'सौ': 100,
  };

  /// Spoken unit words and abbreviations mapped to [VoiceUnitKind].
  static const Map<String, VoiceUnitKind> unitMap = <String, VoiceUnitKind>{
    'kg': VoiceUnitKind.kilogram,
    'kgs': VoiceUnitKind.kilogram,
    'kilo': VoiceUnitKind.kilogram,
    'kilos': VoiceUnitKind.kilogram,
    'kilogram': VoiceUnitKind.kilogram,
    'kilograms': VoiceUnitKind.kilogram,
    'किलो': VoiceUnitKind.kilogram,
    'किलोग्राम': VoiceUnitKind.kilogram,
    'g': VoiceUnitKind.gram,
    'gm': VoiceUnitKind.gram,
    'gms': VoiceUnitKind.gram,
    'gram': VoiceUnitKind.gram,
    'grams': VoiceUnitKind.gram,
    'ग्राम': VoiceUnitKind.gram,
    'l': VoiceUnitKind.litre,
    'ltr': VoiceUnitKind.litre,
    'litre': VoiceUnitKind.litre,
    'litres': VoiceUnitKind.litre,
    'liter': VoiceUnitKind.litre,
    'liters': VoiceUnitKind.litre,
    'लीटर': VoiceUnitKind.litre,
    'ml': VoiceUnitKind.millilitre,
    'millilitre': VoiceUnitKind.millilitre,
    'millilitres': VoiceUnitKind.millilitre,
    'milliliter': VoiceUnitKind.millilitre,
    'एमएल': VoiceUnitKind.millilitre,
    'pc': VoiceUnitKind.count,
    'pcs': VoiceUnitKind.count,
    'piece': VoiceUnitKind.count,
    'pieces': VoiceUnitKind.count,
    'packet': VoiceUnitKind.count,
    'packets': VoiceUnitKind.count,
    'pack': VoiceUnitKind.count,
    'packs': VoiceUnitKind.count,
    'pkt': VoiceUnitKind.count,
    'pkts': VoiceUnitKind.count,
    'dabba': VoiceUnitKind.count,
    'bottle': VoiceUnitKind.count,
    'bottles': VoiceUnitKind.count,
    'pouch': VoiceUnitKind.count,
    'पीस': VoiceUnitKind.count,
    'पैकेट': VoiceUnitKind.count,
    'पैक': VoiceUnitKind.count,
    'बोतल': VoiceUnitKind.count,
  };
}

class _NumberMatch {
  const _NumberMatch({
    required this.milliUnits,
    required this.tokenCount,
  });

  final int milliUnits;
  final int tokenCount;
}

class _IntMatch {
  const _IntMatch({
    required this.value,
    required this.tokenCount,
  });

  final int value;
  final int tokenCount;
}
