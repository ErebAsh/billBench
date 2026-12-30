// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/voice/regional_lexicons.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';

/// Canonical base-unit result produced by [UnitNormalizer] (`Phase 83`).
class RegionalUnitResolution {
  const RegionalUnitResolution({
    required this.baseQty,
    required this.targetUnit,
    required this.consumedTokenIndices,
    required this.matchedRegionalPhrase,
    required this.canonicalLabel,
  });

  /// Exact integer quantity in `pc`, `g`, or `ml`.
  final int baseQty;
  final ProductUnit targetUnit;
  final Set<int> consumedTokenIndices;
  final String matchedRegionalPhrase;
  final String canonicalLabel;
}

/// Maps Hindi, Hinglish, English, and regional Indian unit shortcuts
/// (`dozen`/`darjan`, `pao`/`aadha pao`, `sava`, `dedh`, `dhai`, `pauna`, `kori`, `ser`)
/// into canonical integer `piece` / `g` / `ml` quantities (`Phase 83`).
abstract final class UnitNormalizer {
  static const Map<String, int> countGroupMultipliers = <String, int>{
    'dozen': 12,
    'dozens': 12,
    'darjan': 12,
    'darzan': 12,
    'dazan': 12,
    'dajan': 12,
    'dajanu': 12,
    'दर्जन': 12,
    'डझन': 12,
    'டஜன்': 12,
    'డజను': 12,
    'kori': 20,
    'kodi': 20,
    'score': 20,
    'कोड़ी': 20,
  };

  static const Set<String> paoWords = <String>{
    'pao',
    'pav',
    'paav',
    'pavsher',
    'paavsher',
    'पाव',
    'पावशेर',
  };

  static const Set<String> serWords = <String>{
    'ser',
    'seer',
    'padi',
    'सेर',
    'படி',
  };

  static const Set<String> _halfWords = <String>{
    'aadha',
    'adha',
    'half',
    'आधा',
  };

  static const Set<String> _quarterWords = <String>{
    'pao',
    'pav',
    'paav',
    'quarter',
    'पाव',
  };

  static const Map<String, int> _multiplierMilliMap = <String, int>{
    'pao': 250,
    'pav': 250,
    'paav': 250,
    'पाव': 250,
    'aadha': 500,
    'adha': 500,
    'half': 500,
    'आधा': 500,
    'paun': 750,
    'pauna': 750,
    'पौना': 750,
    'पौन': 750,
    'sava': 1250,
    'sawa': 1250,
    'सवा': 1250,
    'dedh': 1500,
    'ded': 1500,
    'डेढ़': 1500,
    'dhai': 2500,
    'dhaai': 2500,
    'ढाई': 2500,
  };

  /// Multiplies a whole-unit base size (e.g. `12` for dozen or `1000` for kg/L)
  /// by a scaled milli-factor (`1250` for `sava`, `2500` for `dhai`) strictly in integer math.
  static int scaleByMilliFactor({
    required int basePerUnit,
    required int milliFactor,
  }) {
    if (basePerUnit <= 0 || milliFactor <= 0) {
      throw const ValidationFailure(
        'basePerUnit and milliFactor must be strictly positive.',
      );
    }
    final scaled = basePerUnit * milliFactor;
    if (scaled % 1000 != 0) {
      throw ValidationFailure(
        'Regional multiplier $milliFactor/1000 does not produce a whole unit for $basePerUnit.',
      );
    }
    return scaled ~/ 1000;
  }

  /// Resolves a spoken regional phrase against an explicit [targetUnit]
  /// (`piece`, `kg`, or `litre`), returning `null` if incompatible or ambiguous.
  static RegionalUnitResolution? resolve(
    String rawPhrase, {
    required ProductUnit targetUnit,
  }) {
    final tokens = VoiceNumberLexicon.tokenize(rawPhrase);
    if (tokens.isEmpty) return null;

    // 1. Check count-group shortcuts (`dozen`, `darjan`, `kori`, `score`) first.
    final countMatch = _extractCountGroup(tokens);
    if (countMatch != null) {
      if (targetUnit != ProductUnit.piece) return null;
      return RegionalUnitResolution(
        baseQty: countMatch.pcs,
        targetUnit: ProductUnit.piece,
        consumedTokenIndices: countMatch.consumed,
        matchedRegionalPhrase: countMatch.phrase,
        canonicalLabel: QuantityFormatter.format(countMatch.pcs, ProductUnit.piece),
      );
    }

    // 2. Check regional weight/volume shortcuts (`pao`, `aadha pao`, `teen pao`, `ser`, `aadha ser`).
    final regionalBulk = _extractRegionalWeightOrVolume(tokens);
    if (regionalBulk != null) {
      if (targetUnit == ProductUnit.piece) return null;
      return RegionalUnitResolution(
        baseQty: regionalBulk.milliUnits,
        targetUnit: targetUnit,
        consumedTokenIndices: regionalBulk.consumed,
        matchedRegionalPhrase: regionalBulk.phrase,
        canonicalLabel: QuantityFormatter.format(regionalBulk.milliUnits, targetUnit),
      );
    }

    // 3. Fallback to VoiceNumberLexicon (`sava`, `dedh`, `dhai`, `paune`, `sadhe`, `500 g`, etc.).
    final qtyExpr = VoiceNumberLexicon.extractQuantity(tokens);
    if (qtyExpr == null) return null;
    final resolvedQty = qtyExpr.resolveForProductUnit(targetUnit);
    if (resolvedQty == null || resolvedQty <= 0) return null;

    return RegionalUnitResolution(
      baseQty: resolvedQty,
      targetUnit: targetUnit,
      consumedTokenIndices: qtyExpr.consumedTokenIndices,
      matchedRegionalPhrase: qtyExpr.matchedPhrase,
      canonicalLabel: QuantityFormatter.format(resolvedQty, targetUnit),
    );
  }

  /// Extracts a [VoiceQuantityExpression] covering both regional count shortcuts
  /// (`dozen`, `darjan`, `kori`) and loose shortcuts (`pao`, `aadha pao`, `teen pao`, `ser`),
  /// or returns `null` if standard lexicon parsing handles it directly.
  static VoiceQuantityExpression? extractRegionalExpression(List<String> tokens) {
    if (tokens.isEmpty) return null;

    final countMatch = _extractCountGroup(tokens);
    if (countMatch != null) {
      return VoiceQuantityExpression(
        milliUnits: countMatch.pcs * 1000,
        unitKind: VoiceUnitKind.count,
        consumedTokenIndices: countMatch.consumed,
        matchedPhrase: countMatch.phrase,
      );
    }

    final bulk = _extractRegionalWeightOrVolume(tokens);
    if (bulk != null) {
      return VoiceQuantityExpression(
        milliUnits: bulk.milliUnits,
        unitKind: bulk.unitKind,
        consumedTokenIndices: bulk.consumed,
        matchedPhrase: bulk.phrase,
      );
    }

    return null;
  }

  /// Expands regional shortcut phrases (`"2 darjan"` -> `"24 pcs"`, `"aadha pao"` -> `"125 g"`)
  /// into canonical tokens suitable for downstream voice parsers.
  static String normalizePhrase(
    String rawPhrase, {
    ProductUnit looseFallbackUnit = ProductUnit.kg,
  }) {
    final tokens = VoiceNumberLexicon.tokenize(rawPhrase);
    if (tokens.isEmpty) return '';

    final regional = extractRegionalExpression(tokens);
    if (regional == null) {
      return tokens.join(' ');
    }

    final unitSuffix = switch (regional.unitKind) {
      VoiceUnitKind.count => 'pcs',
      VoiceUnitKind.kilogram => 'g',
      VoiceUnitKind.gram => 'g',
      VoiceUnitKind.litre => 'ml',
      VoiceUnitKind.millilitre => 'ml',
      null => looseFallbackUnit == ProductUnit.litre ? 'ml' : 'g',
    };

    final value = regional.unitKind == VoiceUnitKind.count
        ? '${regional.milliUnits ~/ 1000}'
        : '${regional.milliUnits}';

    final out = <String>[];
    var inserted = false;
    for (var i = 0; i < tokens.length; i++) {
      if (regional.consumedTokenIndices.contains(i)) {
        if (!inserted) {
          out.add('$value $unitSuffix');
          inserted = true;
        }
        continue;
      }
      out.add(tokens[i]);
    }
    return out.join(' ').trim();
  }

  static ({int pcs, Set<int> consumed, String phrase})? _extractCountGroup(
    List<String> tokens,
  ) {
    for (var i = 0; i < tokens.length; i++) {
      final multiplier = countGroupMultipliers[tokens[i]];
      if (multiplier == null) continue;

      // Look immediately left for a fraction/integer multiplier (up to 3 tokens back).
      var bestStart = i;
      int? pcs;

      final prefixStart = i >= 3 ? i - 3 : 0;
      final prefix = tokens.sublist(prefixStart, i);
      if (prefix.isNotEmpty) {
        // Append sentinel 'pcs' so trailing Hindi "do" before "darjan" parses
        // as cardinal 2 rather than the imperative verb "give".
        final expr = VoiceNumberLexicon.extractQuantity(<String>[
          ...prefix,
          'pcs',
        ]);
        // Accept only if the numeric expression consumes directly into the trailing unit sentinel.
        if (expr != null &&
            expr.unitKind == VoiceUnitKind.count &&
            expr.consumedTokenIndices.contains(prefix.length) &&
            expr.consumedTokenIndices.contains(prefix.length - 1)) {
          final rawScaled = expr.milliUnits * multiplier;
          if (rawScaled % 1000 != 0) {
            return null;
          }
          pcs = rawScaled ~/ 1000;
          final localNumIndices = expr.consumedTokenIndices
              .where((int idx) => idx < prefix.length);
          final minLocalIdx = localNumIndices.reduce(
            (int a, int b) => a < b ? a : b,
          );
          bestStart = prefixStart + minLocalIdx;
        }
      }

      // Bare `"dozen kele"` / `"darjan ande"` defaults to 1 × multiplier.
      pcs ??= multiplier;
      if (pcs <= 0) return null;

      final consumed = <int>{for (var k = bestStart; k <= i; k++) k};
      return (
        pcs: pcs,
        consumed: consumed,
        phrase: tokens.sublist(bestStart, i + 1).join(' '),
      );
    }
    return null;
  }

  static ({
    int milliUnits,
    VoiceUnitKind? unitKind,
    Set<int> consumed,
    String phrase,
  })? _extractRegionalWeightOrVolume(List<String> tokens) {
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];

      // Case 0: Expanded traditional loose measures (`adhpao`, `adpav`, `chhatank`, `achher`).
      final canonical = RegionalLexicons.rewriteRegionalUnitToken(token);
      final looseSpec = RegionalLexicons.looseMeasures[canonical];
      if (looseSpec != null) {
        return (
          milliUnits: looseSpec.milliUnits,
          unitKind: looseSpec.unitKind,
          consumed: <int>{i},
          phrase: token,
        );
      }

      // Case A: "ser" / "seer" / "padi" (1000 g) optionally preceded by aadha/sava/dedh/dhai/int.
      if (serWords.contains(token)) {
        var bestStart = i;
        var milli = 1000;
        if (i > 0) {
          final prevFactor = _multiplierMilliMap[tokens[i - 1]];
          if (prevFactor != null) {
            milli = prevFactor;
            bestStart = i - 1;
          } else {
            final expr = VoiceNumberLexicon.extractQuantity(
              <String>[tokens[i - 1]],
            );
            if (expr != null && expr.unitKind == null) {
              milli = expr.milliUnits;
              bestStart = i - 1;
            }
          }
        }
        return (
          milliUnits: milli,
          unitKind: VoiceUnitKind.kilogram,
          consumed: <int>{for (var k = bestStart; k <= i; k++) k},
          phrase: tokens.sublist(bestStart, i + 1).join(' '),
        );
      }

      // Case B: "pao" / "pav" / "paav" / "पाव".
      if (!paoWords.contains(token)) continue;

      // If immediately followed by kilo/kg/litre/L (`"pav kilo cheeni"`),
      // defer cleanly to VoiceNumberLexicon so `250 g` + kg unit kind works identically.
      final nextUnit =
          i + 1 < tokens.length ? VoiceNumberLexicon.unitMap[tokens[i + 1]] : null;
      if (nextUnit == VoiceUnitKind.kilogram || nextUnit == VoiceUnitKind.litre) {
        return (
          milliUnits: 250,
          unitKind: nextUnit,
          consumed: <int>{i, i + 1},
          phrase: '${tokens[i]} ${tokens[i + 1]}',
        );
      }

      // Look left for `"aadha pao"` (125), `"teen pao"` (750), `"dedh pao"` (375), `"ek pao"` (250).
      var bestStart = i;
      var paoCountMilli = 1000; // default = 1 pao = 250 base units.
      if (i > 0) {
        final prev = tokens[i - 1];
        if (_halfWords.contains(prev)) {
          paoCountMilli = 500;
          bestStart = i - 1;
        } else if (prev == 'ek' || prev == 'one' || prev == '1' || prev == 'एक') {
          paoCountMilli = 1000;
          bestStart = i - 1;
        } else if (prev == 'teen' || prev == 'tin' || prev == 'three' || prev == '3' || prev == 'तीन') {
          paoCountMilli = 3000;
          bestStart = i - 1;
        } else if (prev == 'do' || prev == 'two' || prev == '2' || prev == 'दो') {
          paoCountMilli = 2000;
          bestStart = i - 1;
        } else if (_quarterWords.contains(prev)) {
          // Duplicate pao tokens shouldn't multiply recursively.
        } else {
          final prevFactor = _multiplierMilliMap[prev];
          if (prevFactor != null) {
            paoCountMilli = prevFactor;
            bestStart = i - 1;
          }
        }
      }

      final baseAmount = (250 * paoCountMilli) ~/ 1000;
      if (baseAmount <= 0) continue;

      // Consume optional filler "bhar" right after "pao" ("pao bhar jeera").
      var endIdx = i;
      if (i + 1 < tokens.length &&
          (tokens[i + 1] == 'bhar' || tokens[i + 1] == 'भर')) {
        endIdx = i + 1;
      }

      return (
        milliUnits: baseAmount,
        unitKind: VoiceUnitKind.kilogram,
        consumed: <int>{for (var k = bestStart; k <= endIdx; k++) k},
        phrase: tokens.sublist(bestStart, endIdx + 1).join(' '),
      );
    }
    return null;
  }
}
