// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/regional_lexicons.dart';
import 'package:billbench/domain/voice/unit_normalizer.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Supported shopkeeper languages & code-switched dialects (`Phase 137`).
enum VoiceLanguageTag {
  hindi('hi', 'Hindi'),
  marathi('mr', 'Marathi'),
  tamil('ta', 'Tamil'),
  telugu('te', 'Telugu'),
  hinglish('hinglish', 'Hinglish'),
  english('en', 'English');

  const VoiceLanguageTag(this.code, this.displayName);

  final String code;
  final String displayName;
}

/// Top-level intent classified by [MultilingualNlu] (`Phase 137`).
enum VoiceNluIntentKind {
  addItems,
  draftCommand,
  priceQuery,
  khataLookup,
  ambiguous,
}

/// Structured slot representation extracted for a single spoken item clause (`Phase 137`).
class NluExtractedItemSlot {
  const NluExtractedItemSlot({
    required this.rawSegment,
    required this.canonicalSegment,
    this.itemQueryTerm,
    this.milliUnits,
    this.unitKind,
    this.budgetPaise,
    this.draftResolution,
  });

  final String rawSegment;
  final String canonicalSegment;
  final String? itemQueryTerm;

  /// Quantity scaled by `1000` (e.g. `1.5` kg = `1500`, `2` pcs = `2000`).
  final int? milliUnits;
  final VoiceUnitKind? unitKind;

  /// Rupee-budget amount in whole integer paise (`₹50` = `5000`).
  final int? budgetPaise;

  /// Optional catalog resolution populated when `candidates` were supplied.
  final VoiceSegmentResult? draftResolution;

  bool get hasQuantityOrBudget =>
      (milliUnits != null && milliUnits! > 0) ||
      (budgetPaise != null && budgetPaise! > 0);
}

/// Unified intent + multi-slot extraction result from [MultilingualNlu.parse] (`Phase 137`).
class VoiceNluResult {
  const VoiceNluResult({
    required this.rawUtterance,
    required this.canonicalTranscript,
    required this.language,
    required this.intentKind,
    required this.confidenceBps,
    this.slots = const <NluExtractedItemSlot>[],
    this.command,
    this.priceQuery,
    this.khataCustomerTerm,
    this.ambiguityReason,
  });

  final String rawUtterance;
  final String canonicalTranscript;
  final VoiceLanguageTag language;
  final VoiceNluIntentKind intentKind;

  /// Integer confidence in basis points (`0 .. 10000`, e.g. `9200` = `92.0%`).
  final int confidenceBps;

  final List<NluExtractedItemSlot> slots;
  final VoiceDraftCommand? command;
  final PriceQueryResult? priceQuery;
  final String? khataCustomerTerm;
  final String? ambiguityReason;
}

/// Unified Multi-Lingual NLU supporting Hindi, Marathi, Tamil, Telugu, and
/// code-switched Hinglish utterances in both native Unicode scripts and
/// Romanized phonetic spelling (`Phase 137`).
abstract final class MultilingualNlu {
  /// Inspects script blocks and regional lexemes to classify the primary [VoiceLanguageTag].
  static VoiceLanguageTag detectLanguage(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return VoiceLanguageTag.english;

    var hasTamilScript = false;
    var hasTeluguScript = false;
    var hasDevanagariScript = false;
    var hasLatinScript = false;

    for (final rune in trimmed.runes) {
      if (rune >= 0x0B80 && rune <= 0x0BFF) {
        hasTamilScript = true;
      } else if (rune >= 0x0C00 && rune <= 0x0C7F) {
        hasTeluguScript = true;
      } else if (rune >= 0x0900 && rune <= 0x097F) {
        hasDevanagariScript = true;
      } else if ((rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        hasLatinScript = true;
      }
    }

    if (hasTamilScript) return VoiceLanguageTag.tamil;
    if (hasTeluguScript) return VoiceLanguageTag.telugu;

    final lower = normalizeDigitsAndPunctuation(trimmed);
    final tokens = lower.split(' ').where((t) => t.isNotEmpty).toSet();

    if (hasDevanagariScript) {
      for (final t in tokens) {
        if (_marathiSignatureTokens.contains(t)) {
          return VoiceLanguageTag.marathi;
        }
      }
      return VoiceLanguageTag.hindi;
    }

    // Check transliterated Marathi, Tamil, Telugu markers before Hinglish/English.
    var marathiHits = 0;
    var tamilHits = 0;
    var teluguHits = 0;
    var hindiHits = 0;
    var englishHits = 0;

    for (final t in tokens) {
      if (_marathiRomanMarkers.contains(t)) marathiHits += 1;
      if (_tamilRomanMarkers.contains(t)) tamilHits += 1;
      if (_teluguRomanMarkers.contains(t)) teluguHits += 1;
      if (_hindiRomanMarkers.contains(t)) hindiHits += 1;
      if (_englishMarkers.contains(t)) englishHits += 1;
    }

    if (marathiHits > 0 && marathiHits >= tamilHits && marathiHits >= teluguHits) {
      return VoiceLanguageTag.marathi;
    }
    if (tamilHits > 0 && tamilHits >= teluguHits) {
      return VoiceLanguageTag.tamil;
    }
    if (teluguHits > 0) {
      return VoiceLanguageTag.telugu;
    }
    if (hindiHits > 0 || (hasLatinScript && _hasCurrencyOrHindiUnit(tokens))) {
      if (englishHits > 0 || tokens.any(VoiceNumberLexicon.unitMap.containsKey)) {
        return VoiceLanguageTag.hinglish;
      }
      return VoiceLanguageTag.hindi;
    }

    return hasLatinScript ? VoiceLanguageTag.hinglish : VoiceLanguageTag.english;
  }

  static bool _hasCurrencyOrHindiUnit(Set<String> tokens) =>
      tokens.contains('aur') ||
      tokens.contains('ka') ||
      tokens.contains('ki') ||
      tokens.contains('ke') ||
      tokens.contains('rupaye');

  /// Normalizes Devanagari (`०..९`), Tamil (`௦..௯`), and Telugu (`౦..౯`) digits
  /// and collapses regional punctuation (`।`, `,`, `;`, `?`, `!`).
  static String normalizeDigitsAndPunctuation(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 0x0966 && rune <= 0x096F) {
        buf.writeCharCode(0x30 + (rune - 0x0966));
      } else if (rune >= 0x0BE6 && rune <= 0x0BEF) {
        buf.writeCharCode(0x30 + (rune - 0x0BE6));
      } else if (rune >= 0x0C66 && rune <= 0x0C6F) {
        buf.writeCharCode(0x30 + (rune - 0x0C66));
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf
        .toString()
        .toLowerCase()
        .replaceAll('।', ' , ')
        .replaceAll(RegExp(r'[,;|?!]+'), ' , ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Rewrites Marathi, Tamil, Telugu, Hindi, and Hinglish lexical forms into
  /// canonical BillBench token sequences consumable by [VoiceNumberLexicon],
  /// [UnitNormalizer], [VoiceBatchSplitter], and [VoicePhraseParser].
  static String canonicalizeTranscript(String raw) {
    final normalized = normalizeDigitsAndPunctuation(raw);
    if (normalized.isEmpty) return '';

    final rawWords =
        normalized.split(' ').where((w) => w.isNotEmpty).toList(growable: false);
    final out = <String>[];

    for (var i = 0; i < rawWords.length; i++) {
      final token = rawWords[i];
      if (token == ',') {
        out.add(',');
        continue;
      }

      // 1. Compound regional connectors (`sakkaraiyum` in Tamil or suffix `-um`).
      final tamilYum = _splitTamilConjunctiveSuffix(token);
      if (tamilYum != null) {
        out.add(_rewriteWord(tamilYum.stem));
        out.add('and');
        continue;
      }

      // 2. Check compound multi-token idioms like Marathi/Tamil/Telugu currency phrases.
      final mapped = _rewriteWord(token);
      if (mapped.isEmpty) continue;
      out.add(mapped);
    }

    return out
        .join(' ')
        .replaceAll(' , ', ', ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Parses [rawUtterance] into a structured [VoiceNluResult] supporting all 5
  /// languages/dialects, optionally resolving item slots against [candidates]
  /// and deterministic [storeFrequencies] tie-breaking (`Phase 153`).
  static VoiceNluResult parse(
    String rawUtterance, {
    List<VoiceProductCandidate> candidates = const <VoiceProductCandidate>[],
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final trimmed = rawUtterance.trim();
    final language = detectLanguage(trimmed);
    if (trimmed.isEmpty) {
      return VoiceNluResult(
        rawUtterance: rawUtterance,
        canonicalTranscript: '',
        language: language,
        intentKind: VoiceNluIntentKind.ambiguous,
        confidenceBps: 0,
        ambiguityReason: 'Empty utterance.',
      );
    }

    final canonical = canonicalizeTranscript(trimmed);
    final canonicalTokens = VoiceNumberLexicon.tokenize(canonical);

    // 1. Khata balance query detection (`hisab`, `baki`, `kanakku`, `khata`).
    if (_looksLikeKhataQuery(canonicalTokens, trimmed)) {
      final customer = _extractKhataCustomerTerm(canonicalTokens);
      if (customer.isEmpty) {
        return VoiceNluResult(
          rawUtterance: rawUtterance,
          canonicalTranscript: canonical,
          language: language,
          intentKind: VoiceNluIntentKind.ambiguous,
          confidenceBps: 4500,
          ambiguityReason: 'Customer name missing for khata lookup.',
        );
      }
      return VoiceNluResult(
        rawUtterance: rawUtterance,
        canonicalTranscript: canonical,
        language: language,
        intentKind: VoiceNluIntentKind.khataLookup,
        confidenceBps: 9300,
        khataCustomerTerm: customer,
      );
    }

    // 2. Price / Rate inquiry detection (`bhav`, `dar`, `vilai`, `dhara`).
    if (_looksLikePriceQuery(canonicalTokens)) {
      final priceRes = PriceQueryParser.parse(
        canonical,
        candidates: candidates,
      );
      if (priceRes != null) {
        return VoiceNluResult(
          rawUtterance: rawUtterance,
          canonicalTranscript: canonical,
          language: language,
          intentKind: VoiceNluIntentKind.priceQuery,
          confidenceBps: priceRes is PriceQueryMatch ? 9500 : 8000,
          priceQuery: priceRes,
        );
      }
      final queryTerm = _stripMarkers(canonicalTokens, _priceQueryMarkers);
      return VoiceNluResult(
        rawUtterance: rawUtterance,
        canonicalTranscript: canonical,
        language: language,
        intentKind: VoiceNluIntentKind.priceQuery,
        confidenceBps: 8500,
        priceQuery: PriceQueryAmbiguous(
          rawUtterance: rawUtterance,
          spokenProductTerm: queryTerm,
          matches: const <VoiceProductCandidate>[],
        ),
      );
    }

    // 3. Draft edit / remove command detection (`hatao`, `kadha`, `edunga`, `teeyandi`).
    final directCmd = VoiceCommandParser.parse(canonical);
    if (directCmd != null) {
      return VoiceNluResult(
        rawUtterance: rawUtterance,
        canonicalTranscript: canonical,
        language: language,
        intentKind: VoiceNluIntentKind.draftCommand,
        confidenceBps: 9400,
        command: directCmd,
      );
    }

    // 4. Multi-item transaction extraction across conjunction boundaries.
    final segments = VoiceBatchSplitter.splitSegments(canonical);
    final rawSegments = segments.isEmpty ? <String>[canonical] : segments;
    final extractedSlots = <NluExtractedItemSlot>[];
    var resolvedSlots = 0;

    for (final seg in rawSegments) {
      final slot = _extractItemSlot(
        rawSegment: seg,
        canonicalSegment: seg,
        candidates: candidates,
        storeFrequencies: storeFrequencies,
      );
      if (slot.hasQuantityOrBudget && (slot.itemQueryTerm ?? '').isNotEmpty) {
        resolvedSlots += 1;
      }
      extractedSlots.add(slot);
    }

    if (resolvedSlots == 0) {
      return VoiceNluResult(
        rawUtterance: rawUtterance,
        canonicalTranscript: canonical,
        language: language,
        intentKind: VoiceNluIntentKind.ambiguous,
        confidenceBps: 3500,
        slots: List<NluExtractedItemSlot>.unmodifiable(extractedSlots),
        ambiguityReason:
            'Could not extract both quantity/budget and item name cleanly.',
      );
    }

    final confidenceBps = (resolvedSlots == extractedSlots.length)
        ? 9600
        : (9600 * resolvedSlots) ~/ extractedSlots.length;

    return VoiceNluResult(
      rawUtterance: rawUtterance,
      canonicalTranscript: canonical,
      language: language,
      intentKind: VoiceNluIntentKind.addItems,
      confidenceBps: confidenceBps,
      slots: List<NluExtractedItemSlot>.unmodifiable(extractedSlots),
    );
  }

  static NluExtractedItemSlot _extractItemSlot({
    required String rawSegment,
    required String canonicalSegment,
    required List<VoiceProductCandidate> candidates,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final tokens = VoiceNumberLexicon.tokenize(canonicalSegment);
    final budget = VoiceNumberLexicon.extractBudget(tokens);
    final regionalQty = budget == null
        ? UnitNormalizer.extractRegionalExpression(tokens)
        : null;
    final qty = budget == null
        ? (regionalQty ?? VoiceNumberLexicon.extractQuantity(tokens))
        : null;

    final consumed =
        budget?.consumedTokenIndices ?? qty?.consumedTokenIndices ?? const <int>{};
    final itemTokens = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      if (consumed.contains(i)) continue;
      final t = tokens[i];
      if (_connectorAndStopWords.contains(t)) continue;
      itemTokens.add(t);
    }
    final itemQuery = itemTokens.join(' ').trim();

    VoiceSegmentResult? catalogRes;
    if (candidates.isNotEmpty) {
      catalogRes = VoicePhraseParser.parseSingle(
        canonicalSegment,
        candidates: candidates,
        storeFrequencies: storeFrequencies,
      );
    }

    return NluExtractedItemSlot(
      rawSegment: rawSegment,
      canonicalSegment: canonicalSegment,
      itemQueryTerm: itemQuery.isEmpty ? null : itemQuery,
      milliUnits: qty?.milliUnits,
      unitKind: qty?.unitKind,
      budgetPaise: budget?.budgetPaise,
      draftResolution: catalogRes,
    );
  }

  static bool _looksLikeKhataQuery(List<String> tokens, String raw) {
    final lowerRaw = normalizeDigitsAndPunctuation(raw);
    for (final t in tokens) {
      if (_khataKeywords.contains(t)) return true;
    }
    for (final w in lowerRaw.split(' ')) {
      if (_khataKeywords.contains(w)) return true;
    }
    return false;
  }

  static String _extractKhataCustomerTerm(List<String> tokens) {
    final kept = <String>[];
    for (final t in tokens) {
      if (_khataKeywords.contains(t) ||
          _khataStopWords.contains(t) ||
          _connectorAndStopWords.contains(t) ||
          _priceQueryMarkers.contains(t)) {
        continue;
      }
      kept.add(t);
    }
    return kept.join(' ').trim();
  }

  static bool _looksLikePriceQuery(List<String> tokens) {
    var hasPriceMarker = false;
    var hasQuantityOnly = false;
    for (final t in tokens) {
      if (_priceQueryMarkers.contains(t)) hasPriceMarker = true;
      if (t == 'rupaye' || t == '₹' || t == 'rs') hasQuantityOnly = true;
    }
    // Distinguish `"cheeni kitne ka hai"` (`priceQuery`) vs `"₹20 ki cheeni"` (`addItems`).
    return hasPriceMarker && !hasQuantityOnly;
  }

  static String _stripMarkers(List<String> tokens, Set<String> markers) {
    return tokens
        .where((t) => !markers.contains(t) && !_connectorAndStopWords.contains(t))
        .join(' ')
        .trim();
  }

  static ({String stem})? _splitTamilConjunctiveSuffix(String token) {
    // Handles `"சர்க்கரையும்"` or `"sakkaraiyum"` (when stem length >= 4).
    if (token.endsWith('யும்') && token.length > 5) {
      return (stem: token.substring(0, token.length - 3));
    }
    if (token.endsWith('yum') && token.length > 6) {
      return (stem: token.substring(0, token.length - 3));
    }
    return null;
  }

  static String _rewriteWord(String token) {
    final noPunct = token.replaceAll(RegExp(r'^[\-]+|[\-]+$'), '');
    if (noPunct.isEmpty) return '';

    if (_regionalPoliteVerbsAndFillers.contains(noPunct)) return '';

    final conj = _regionalConjunctions[noPunct];
    if (conj != null) return conj;

    final removeCmd = _regionalRemoveVerbs[noPunct];
    if (removeCmd != null) return removeCmd;

    final priceMarker = _regionalPriceWords[noPunct];
    if (priceMarker != null) return priceMarker;

    final frac = _regionalFractions[noPunct];
    if (frac != null) return frac;

    final numWord = _regionalNumberWords[noPunct];
    if (numWord != null) return numWord.toString();

    final unit = _regionalUnits[noPunct] ??
        RegionalLexicons.unitAndFractionRewrites[noPunct];
    if (unit != null) return unit;

    final currency = _regionalCurrencyWords[noPunct];
    if (currency != null) return currency;

    // Handle attached regional unit suffixes like `500gm`, `2kg`, `50rs`.
    final attachedKg = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(?:किलो|கிலோ|కిలో)$')
        .firstMatch(noPunct);
    if (attachedKg != null) {
      return '${attachedKg.group(1)} kg';
    }
    final attachedGm = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(?:ग्राम|கிராம்|గ్రాము)$')
        .firstMatch(noPunct);
    if (attachedGm != null) {
      return '${attachedGm.group(1)} gram';
    }

    return noPunct;
  }

  // ---------------------------------------------------------------------------
  // Multi-Lingual Lexicons (Hindi, Marathi, Tamil, Telugu, Hinglish)
  // ---------------------------------------------------------------------------

  static const Set<String> _marathiSignatureTokens = <String>{
    'अर्धा',
    'अर्धी',
    'दीड',
    'सव्वा',
    'पाऊण',
    'साडे',
    'आणि',
    'द्या',
    'घ्या',
    'किती',
    'काढा',
    'सगळं',
    'खाते',
    'बाकी',
    'रुपयांचा',
    'रुपयाचे',
    'डझन',
    'नग',
  };

  static const Set<String> _marathiRomanMarkers = <String>{
    'ardha',
    'ardhi',
    'diid',
    'did',
    'savva',
    'paoon',
    'sade',
    'ani',
    'aani',
    'dya',
    'ghya',
    'kiti',
    'kadha',
    'kaadha',
    'sagla',
    'pannaas',
    'rupayacha',
    'rupayache',
    'baki',
    'chi',
    'cha',
    'don',
    'paach',
    'saha',
    'daha',
    'vees',
    'shambhar',
    'sakhar',
    'tandul',
  };

  static const Set<String> _tamilRomanMarkers = <String>{
    'arai',
    'ondrai',
    'rendarai',
    'kaal',
    'mukkaal',
    'kudunga',
    'kodunga',
    'thanga',
    'venum',
    'vendam',
    'matrum',
    'apram',
    'apparam',
    'kooda',
    'onnu',
    'oru',
    'rendu',
    'irandu',
    'moonu',
    'naalu',
    'anju',
    'ainthu',
    'aaru',
    'ezhu',
    'ettu',
    'ombadhu',
    'paththu',
    'iruvadhu',
    'aimbathu',
    'nooru',
    'roopai',
    'rubai',
    'vilai',
    'enna',
    'evvalavu',
    'edunga',
    'neekku',
    'ellam',
    'kanakku',
    'baaki',
    'sakkarai',
    'arisi',
    'nallennai',
    'uppu',
  };

  static const Set<String> _teluguRomanMarkers = <String>{
    'ara',
    'okatinara',
    'okatinarra',
    'rendunnara',
    'paavu',
    'muppaavu',
    'ivvandi',
    'ivvu',
    'kavali',
    'kaavali',
    'mariyu',
    'inka',
    'tharvatha',
    'okati',
    'oka',
    'moodu',
    'nalugu',
    'naalugu',
    'aidu',
    'aaru',
    'edu',
    'enimidi',
    'tommidi',
    'padi',
    'iravai',
    'yabhai',
    'yaabhai',
    'vanda',
    'nuru',
    'rupayala',
    'rupaayi',
    'dhara',
    'entha',
    'teeyandi',
    'teeseyi',
    'anni',
    'lekka',
    'chakkara',
    'biyyam',
    'nune',
    'pappu',
  };

  static const Set<String> _hindiRomanMarkers = <String>{
    'aadha',
    'adha',
    'dedh',
    'dhai',
    'sava',
    'pauna',
    'paune',
    'sadhe',
    'ek',
    'do',
    'teen',
    'char',
    'chaar',
    'panch',
    'paanch',
    'darjan',
    'aur',
    'phir',
    'dena',
    'chahiye',
    'rupaye',
    'bhav',
    'hisab',
    'hatao',
    'nikalo',
    'cheeni',
  };

  static const Set<String> _englishMarkers = <String>{
    'half',
    'quarter',
    'one',
    'two',
    'three',
    'four',
    'five',
    'dozen',
    'packet',
    'packets',
    'bottle',
    'sugar',
    'rice',
    'oil',
    'please',
    'give',
    'and',
    'plus',
    'price',
    'rate',
    'remove',
    'clear',
    'kg',
    'gram',
    'litre',
  };

  static const Map<String, String> _regionalConjunctions = <String, String>{
    // Hindi / Hinglish
    'aur': 'and',
    'और': 'and',
    'phir': 'and',
    'फिर': 'and',
    'also': 'and',
    'plus': 'and',
    // Marathi
    'आणि': 'and',
    'ani': 'and',
    'aani': 'and',
    'व': 'and',
    // Tamil
    'மற்றும்': 'and',
    'மேலும்': 'and',
    'அப்புறம்': 'and',
    'matrum': 'and',
    'apram': 'and',
    'apparam': 'and',
    'kooda': 'and',
    // Telugu
    'మరియు': 'and',
    'ఇంకా': 'and',
    'తర్వాత': 'and',
    'mariyu': 'and',
    'inka': 'and',
    'tharvatha': 'and',
  };

  static const Map<String, int> _regionalNumberWords = <String, int>{
    // Marathi (Devanagari & Roman)
    'दोन': 2,
    'don': 2,
    'पाच': 5,
    'paach': 5,
    'सहा': 6,
    'saha': 6,
    'दहा': 10,
    'daha': 10,
    'पंधरा': 15,
    'pandhra': 15,
    'वीस': 20,
    'vees': 20,
    'पंचवीस': 25,
    'pachvis': 25,
    'तीस': 30,
    'चाळीस': 40,
    'पन्नास': 50,
    'pannaas': 50,
    'पन्नासा': 50,
    'साठ': 60,
    'सत्तर': 70,
    'ऐंशी': 80,
    'नव्वद': 90,
    'शंभर': 100,
    'shambhar': 100,
    // Tamil (Script & Roman)
    'ஒன்று': 1,
    'ஒரு': 1,
    'ஒண்ணு': 1,
    'onnu': 1,
    'onru': 1,
    'oru': 1,
    'இரண்டு': 2,
    'ரெண்டு': 2,
    'irandu': 2,
    'rendu': 2,
    'மூன்று': 3,
    'மூணு': 3,
    'moonru': 3,
    'moonu': 3,
    'நான்கு': 4,
    'நாலு': 4,
    'naanku': 4,
    'naalu': 4,
    'ஐந்து': 5,
    'அஞ்சு': 5,
    'ainthu': 5,
    'anju': 5,
    'ஆறு': 6,
    'aaru': 6,
    'ஏழு': 7,
    'ezhu': 7,
    'எட்டு': 8,
    'ettu': 8,
    'ஒன்பது': 9,
    'ombadhu': 9,
    'பத்து': 10,
    'paththu': 10,
    'இருபது': 20,
    'iruvadhu': 20,
    'முப்பது': 30,
    'muppathu': 30,
    'நாற்பது': 40,
    'naatpathu': 40,
    'ஐம்பது': 50,
    'அம்பது': 50,
    'aimbathu': 50,
    'ambathu': 50,
    'நூறு': 100,
    'nooru': 100,
    // Telugu (Script & Roman)
    'ఒకటి': 1,
    'ఒక': 1,
    'okati': 1,
    'oka': 1,
    'రెండు': 2,
    'మూడు': 3,
    'moodu': 3,
    'నాలుగు': 4,
    'nalugu': 4,
    'naalugu': 4,
    'ఐదు': 5,
    'aidu': 5,
    'ఆరు': 6,
    'ఏడు': 7,
    'edu': 7,
    'ఎనిమిది': 8,
    'enimidi': 8,
    'తొమ్మిది': 9,
    'tommidi': 9,
    'పది': 10,
    'padi': 10,
    'పదిహేను': 15,
    'padihenu': 15,
    'ఇరవై': 20,
    'iravai': 20,
    'ముప్పై': 30,
    'muppai': 30,
    'నలభై': 40,
    'nalabhai': 40,
    'యాభై': 50,
    'yabhai': 50,
    'yaabhai': 50,
    'వంద': 100,
    'నూరు': 100,
    'vanda': 100,
    'nuru': 100,
  };

  static const Map<String, String> _regionalFractions = <String, String>{
    // Marathi
    'अर्धा': 'aadha',
    'अर्धी': 'aadha',
    'ardha': 'aadha',
    'ardhi': 'aadha',
    'दीड': 'dedh',
    'diid': 'dedh',
    'did': 'dedh',
    'अडीच': 'dhai',
    'adich': 'dhai',
    'पाव': 'pav',
    'पाऊण': 'pauna',
    'paoon': 'pauna',
    'paun': 'pauna',
    'सव्वा': 'sava',
    'savva': 'sava',
    'साडे': 'sadhe',
    'sade': 'sadhe',
    // Tamil
    'கால்': 'pav',
    'kaal': 'pav',
    'அரை': 'aadha',
    'arai': 'aadha',
    'முக்கால்': 'pauna',
    'mukkaal': 'pauna',
    'ஒன்றரை': 'dedh',
    'ondrai': 'dedh',
    'ரெண்டரை': 'dhai',
    'rendarai': 'dhai',
    // Telugu
    'పావు': 'pav',
    'paavu': 'pav',
    'అర': 'aadha',
    'ara': 'aadha',
    'ముప్పావు': 'pauna',
    'muppaavu': 'pauna',
    'ఒకటిన్నర': 'dedh',
    'okatinara': 'dedh',
    'okatinarra': 'dedh',
    'రెండున్నర': 'dhai',
    'rendunnara': 'dhai',
  };

  static const Map<String, String> _regionalUnits = <String, String>{
    // Marathi / Devanagari
    'किलो': 'kg',
    'ग्राम': 'gram',
    'लिटर': 'litre',
    'लीटर': 'litre',
    'मिली': 'ml',
    'पॅकेट': 'packet',
    'नग': 'piece',
    'nag': 'piece',
    'डझन': 'darjan',
    'dazan': 'darjan',
    'बाटली': 'bottle',
    // Tamil (Script & Roman)
    'கிலோ': 'kg',
    'கிராம்': 'gram',
    'லிட்டர்': 'litre',
    'மில்லி': 'ml',
    'பாக்கெட்': 'packet',
    'பீஸ்': 'piece',
    'பாட்டில்': 'bottle',
    'டஜன்': 'darjan',
    'dajan': 'darjan',
    // Telugu (Script & Roman)
    'కిలో': 'kg',
    'కిలోలు': 'kg',
    'గ్రాము': 'gram',
    'గ్రాములు': 'gram',
    'లీటరు': 'litre',
    'లీటర్': 'litre',
    'లీటర్లు': 'litre',
    'మిల్లీ': 'ml',
    'ప్యాకెట్': 'packet',
    'ప్యాకెట్లు': 'packet',
    'packetla': 'packet',
    'పీస్': 'piece',
    'సీసా': 'bottle',
    'డజను': 'darjan',
    'dajanu': 'darjan',
  };

  static const Map<String, String> _regionalCurrencyWords = <String, String>{
    // Marathi
    'रुपये': 'rupaye ka',
    'रुपयांचा': 'rupaye ka',
    'रुपयाचे': 'rupaye ka',
    'रुपयांची': 'rupaye ka',
    'rupayacha': 'rupaye ka',
    'rupayache': 'rupaye ka',
    // Tamil
    'ரூபாய்': 'rupaye ka',
    'ரூபா': 'rupaye ka',
    'ரூபாய்க்கு': 'rupaye ka',
    'roopai': 'rupaye ka',
    'rooba': 'rupaye ka',
    'rubai': 'rupaye ka',
    // Telugu
    'రూపాయల': 'rupaye ka',
    'రూపాయలు': 'rupaye ka',
    'రూపాయి': 'rupaye ka',
    'rupayala': 'rupaye ka',
    'rupaayi': 'rupaye ka',
    'rupayalu': 'rupaye ka',
  };

  static const Map<String, String> _regionalRemoveVerbs = <String, String>{
    // Marathi
    'काढा': 'remove',
    'काढ': 'remove',
    'kadha': 'remove',
    'kaadha': 'remove',
    'सगळं': 'all',
    'sagla': 'all',
    // Tamil
    'நீக்கு': 'remove',
    'எடுங்க': 'remove',
    'வேண்டாம்': 'remove',
    'edunga': 'remove',
    'neekku': 'remove',
    'vendam': 'remove',
    'எல்லாம்': 'all',
    'ellam': 'all',
    // Telugu
    'తీసేయ్': 'remove',
    'తీయండి': 'remove',
    'వద్దు': 'remove',
    'teeyandi': 'remove',
    'teeseyi': 'remove',
    'vaddu': 'remove',
    'అన్నీ': 'all',
    'anni': 'all',
  };

  static const Map<String, String> _regionalPriceWords = <String, String>{
    // Marathi
    'दर': 'rate',
    'किती': 'price',
    'kiti': 'price',
    'dar': 'rate',
    // Tamil
    'விலை': 'price',
    'என்ன': 'what',
    'எவ்வளவு': 'price',
    'vilai': 'price',
    'enna': 'what',
    'evvalavu': 'price',
    // Telugu
    'ధర': 'price',
    'ఎంత': 'price',
    'dhara': 'price',
    'entha': 'price',
  };

  static const Set<String> _regionalPoliteVerbsAndFillers = <String>{
    // Hindi/Hinglish extra polite tails
    'chahiye',
    'चाहिए',
    'dena',
    'देना',
    'dijiye',
    'दीजिए',
    'bhai',
    'bhaiya',
    'please',
    'pls',
    'give',
    'me',
    // Marathi
    'द्या',
    'घ्या',
    'देवा',
    'पाहिजे',
    'dya',
    'ghya',
    'pahije',
    // Tamil
    'கொடுங்க',
    'கொடுங்கள்',
    'தாங்க',
    'போடுங்க',
    'வேண்டும்',
    'வேணும்',
    'இதை',
    'kudunga',
    'kodunga',
    'thanga',
    'podunga',
    'venum',
    'idha',
    // Telugu
    'ఇవ్వండి',
    'ఇవ్వు',
    'పెట్టు',
    'కావాలి',
    'ivvandi',
    'ivvu',
    'pettu',
    'kavali',
    'kaavali',
    'idi',
  };

  static const Set<String> _khataKeywords = <String>{
    'hisab',
    'hisaab',
    'khata',
    'khate',
    'udhaar',
    'udhar',
    'udhari',
    'baki',
    'baaki',
    'bakaya',
    'kanakku',
    'kadan',
    'lekka',
    'appu',
    'हिसाब',
    'खाता',
    'खाते',
    'उधार',
    'उधारी',
    'बाकी',
    'बकाया',
    'हिशोब',
    'கணக்கு',
    'பாக்கி',
    'கடன்',
    'ఖాతా',
    'బాకీ',
    'లెక్క',
    'అప్పు',
  };

  static const Set<String> _khataStopWords = <String>{
    'ka',
    'ki',
    'ke',
    'ko',
    'cha',
    'chi',
    'che',
    'ude',
    'udaiya',
    'gaari',
    'gari',
    'yokka',
    'kitna',
    'kiti',
    'entha',
    'evvalavu',
    'what',
    'hai',
    'aahe',
    'undi',
    'balance',
    'is',
    'ji',
    'bhai',
    'bhaiya',
    'sahab',
    'जी',
    'भाई',
    'साहब',
    'का',
    'की',
    'के',
    'चा',
    'ची',
    'चे',
    'कितना',
    'है',
  };

  static const Set<String> _connectorAndStopWords = <String>{
    'and',
    'ka',
    'ki',
    'ke',
    'cha',
    'chi',
    'che',
    'the',
    'a',
    'of',
    'rupaye',
    '₹',
    'rs',
  };

  static const Set<String> _priceQueryMarkers = <String>{
    'bhav',
    'bhaav',
    'bhaw',
    'rate',
    'price',
    'what',
    'kitne',
    'how',
    'much',
    'cost',
    'भाव',
    'दाम',
    'रेट',
  };
}
