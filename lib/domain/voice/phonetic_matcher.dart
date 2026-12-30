// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/domain/voice/regional_lexicons.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Tier at which [PhoneticMatcher] aligned a spoken query to a catalog term (`Phase 138`).
enum PhoneticMatchKind {
  exactTerm,
  indicFoldExact,
  metaphoneAndSoundex,
  fuzzyEditDistance,
}

/// Ranked catalog match produced by [PhoneticMatcher] strictly with integer scores (`Phase 138`).
class PhoneticMatchResult {
  const PhoneticMatchResult({
    required this.candidate,
    required this.matchedTerm,
    required this.score,
    required this.kind,
    required this.queryFolded,
    required this.termFolded,
  });

  final VoiceProductCandidate candidate;
  final String matchedTerm;

  /// Integer confidence score in `0 .. 105`.
  final int score;
  final PhoneticMatchKind kind;
  final String queryFolded;
  final String termFolded;
}

/// Pure-Dart Indic-aware phonetic & fuzzy matcher combining Hinglish vowel/aspiration
/// folding, American Soundex, Metaphone skeleton encoding, and bounded
/// Damerau-Levenshtein edit distance (`Phase 138`).
abstract final class PhoneticMatcher {
  static const int defaultMinimumScore = 76;

  static const Map<String, String> _spokenLetterPronunciations =
      <String, String>{
    'ji': 'g',
    'jee': 'g',
    'g': 'g',
    'bee': 'b',
    'b': 'b',
    'cee': 'c',
    'see': 'c',
    'c': 'c',
    'dee': 'd',
    'd': 'd',
    'kay': 'k',
    'k': 'k',
    'pee': 'p',
    'p': 'p',
    'tee': 't',
    't': 't',
    'vee': 'v',
    'v': 'v',
  };

  /// Folds Hinglish & Indian Romanized spelling variations into a compact phonetic skeleton.
  ///
  /// Collapses long/short vowels (`cheeni`/`chini` -> `chini`, `daal`/`dal` -> `dal`),
  /// aspirated consonants (`toor dhal`/`tur dal` -> `tur dal`), and doubled consonants
  /// (`dettol`/`detol` -> `detol`, `kismis`/`kishmish` -> `kismis`).
  static String indicFold(String raw) {
    final lower = VoiceNumberLexicon.normalizeText(raw);
    if (lower.isEmpty) return '';

    final asciiWords = lower
        .split(RegExp(r'[\s\-_/]+'))
        .where((w) => w.isNotEmpty)
        .map(_foldSingleWord)
        .where((w) => w.isNotEmpty)
        .toList(growable: false);

    return asciiWords.join(' ');
  }

  /// Pure integer frequency tie-break tier in `0..3` derived from historical store hits.
  ///
  /// Bounded tightly so store popularity breaks phonetic ties/near-ties deterministically
  /// without ever allowing a poor match to override a true exact SKU match (`Phase 153`).
  static int frequencyTierBoost(int storeFrequency) {
    if (storeFrequency <= 0) return 0;
    if (storeFrequency >= 50) return 3;
    if (storeFrequency >= 10) return 2;
    return 1;
  }

  /// Resolves historical store frequency count for [productId], defaulting to `0`.
  static int frequencyOf(
    int productId,
    Map<int, int> storeFrequencies,
  ) {
    final value = storeFrequencies[productId];
    return (value == null || value < 0) ? 0 : value;
  }

  static String _foldSingleWord(String rawWord) {
    // Preserve non-ASCII Unicode words verbatim except whitespace trimming.
    final isAscii = RegExp(r'^[a-z0-9]+$').hasMatch(rawWord);
    if (!isAscii) return rawWord;

    var s = RegionalLexicons.normalizeAccentSuffix(rawWord);
    // Common Indian Hinglish, Marathi, Tamil & Telugu phonetic digraphs (ordered longest-first).
    s = s
        .replaceAll('chh', 'ch')
        .replaceAll('bh', 'b')
        .replaceAll('dh', 'd')
        .replaceAll('gh', 'g')
        .replaceAll('jh', 'j')
        .replaceAll('kh', 'k')
        .replaceAll('ph', 'p')
        .replaceAll('sh', 's')
        .replaceAll('th', 't')
        .replaceAll('zh', 'l')
        .replaceAll('f', 'p')
        .replaceAll('w', 'v')
        .replaceAll('z', 's')
        .replaceAll('q', 'k');

    // Soft `c` before e/i/y -> s; remaining `c` (not in `ch`) -> k.
    s = s.replaceAllMapped(
      RegExp(r'c([eiy])'),
      (Match m) => 's${m.group(1)}',
    );
    final sbC = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == 'c' && !(i + 1 < s.length && s[i + 1] == 'h')) {
        sbC.write('k');
      } else {
        sbC.write(ch);
      }
    }
    s = sbC.toString();

    // Long Hinglish vowel normalizations.
    s = s
        .replaceAll('ee', 'i')
        .replaceAll('ii', 'i')
        .replaceAll('ie', 'i')
        .replaceAll('ei', 'e')
        .replaceAll('ai', 'e')
        .replaceAll('oo', 'u')
        .replaceAll('uu', 'u')
        .replaceAll('ou', 'o')
        .replaceAll('au', 'o')
        .replaceAll('aa', 'a');

    // Normalize trailing `y` to `i` (`haldy`/`haldee`/`haldi` -> `haldi`, `cheeny`/`chini`).
    if (s.length >= 3 && s.endsWith('y')) {
      s = '${s.substring(0, s.length - 1)}i';
    }

    // Collapse adjacent identical characters (`dettol` -> `detol`, `atta` -> `ata`).
    final dedup = StringBuffer();
    String? prev;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch != prev) {
        dedup.write(ch);
        prev = ch;
      }
    }
    var collapsed = dedup.toString();

    // Drop medial `h` after vowels when followed by end (`doodh` -> already `dud`, `desh` -> `des`, `telh` -> `tel`).
    if (collapsed.length >= 4 &&
        collapsed.endsWith('h') &&
        !collapsed.endsWith('ch')) {
      collapsed = collapsed.substring(0, collapsed.length - 1);
    }

    // Optional soft final `'a'` normalization only on >4 char stems (`shakkar` vs `shakkara` left to Soundex/edit).
    return collapsed;
  }

  /// Computes standard 4-character American Soundex code (`[A-Z][0-9]{3}`) for ASCII tokens.
  ///
  /// Returns `""` if [raw] contains no ASCII letters.
  static String soundex(String raw) {
    final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (cleaned.isEmpty) return '';

    final firstLetter = cleaned[0];
    final out = StringBuffer()..write(firstLetter);
    var prevCode = _soundexDigit(firstLetter);

    for (var i = 1; i < cleaned.length && out.length < 4; i++) {
      final ch = cleaned[i];
      if (ch == 'H' || ch == 'W') {
        continue;
      }
      final code = _soundexDigit(ch);
      if (code == '0') {
        prevCode = '0';
        continue;
      }
      if (code != prevCode) {
        out.write(code);
        prevCode = code;
      }
    }

    while (out.length < 4) {
      out.write('0');
    }
    return out.toString();
  }

  static String _soundexDigit(String ch) {
    switch (ch) {
      case 'B':
      case 'F':
      case 'P':
      case 'V':
        return '1';
      case 'C':
      case 'G':
      case 'J':
      case 'K':
      case 'Q':
      case 'S':
      case 'X':
      case 'Z':
        return '2';
      case 'D':
      case 'T':
        return '3';
      case 'L':
        return '4';
      case 'M':
      case 'N':
        return '5';
      case 'R':
        return '6';
      default:
        return '0';
    }
  }

  /// Computes a consonant-heavy Metaphone phonetic skeleton for fuzzy alignment.
  static String metaphone(String raw) {
    final folded = _foldSingleWord(raw.toLowerCase().trim());
    var s = folded.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (s.isEmpty) return '';

    // Drop silent initial pairs (`KN`, `GN`, `PN`, `WR`).
    if (s.length >= 2) {
      final head2 = s.substring(0, 2);
      if (head2 == 'KN' || head2 == 'GN' || head2 == 'PN' || head2 == 'WR') {
        s = s.substring(1);
      }
    }
    if (s.startsWith('X')) {
      s = 'S${s.substring(1)}';
    }

    final out = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final ch = s[i];
      final next = i + 1 < s.length ? s[i + 1] : '';
      final prev = i > 0 ? s[i - 1] : '';

      if (i == 0 && _isAsciiVowel(ch)) {
        out.write(ch);
        i++;
        continue;
      }

      if (i > 0 && ch == prev) {
        i++;
        continue;
      }

      switch (ch) {
        case 'A':
        case 'E':
        case 'I':
        case 'O':
        case 'U':
          break;
        case 'B':
          if (!(prev == 'M' && i == s.length - 1)) {
            out.write('B');
          }
        case 'C':
          if (next == 'H') {
            out.write('X');
            i++;
          } else if (next == 'I' || next == 'E' || next == 'Y') {
            out.write('S');
          } else {
            out.write('K');
          }
        case 'D':
          if (next == 'G' &&
              i + 2 < s.length &&
              (s[i + 2] == 'E' || s[i + 2] == 'I' || s[i + 2] == 'Y')) {
            out.write('J');
            i++;
          } else {
            out.write('T');
          }
        case 'F':
          out.write('P');
        case 'G':
          if (next == 'H') {
            out.write('K');
            i++;
          } else if (next == 'N' && i == s.length - 2) {
            // Silent trailing GN.
          } else if (next == 'E' || next == 'I' || next == 'Y') {
            out.write('J');
          } else {
            out.write('K');
          }
        case 'H':
          if (_isAsciiVowel(next) && !_isAsciiVowel(prev)) {
            out.write('H');
          }
        case 'J':
          out.write('J');
        case 'K':
          if (prev != 'C') {
            out.write('K');
          }
        case 'L':
          out.write('L');
        case 'M':
          out.write('M');
        case 'N':
          out.write('N');
        case 'P':
          if (next == 'H') {
            out.write('F');
            i++;
          } else {
            out.write('P');
          }
        case 'Q':
          out.write('K');
        case 'R':
          out.write('R');
        case 'S':
          if (next == 'H') {
            out.write('X');
            i++;
          } else {
            out.write('S');
          }
        case 'T':
          if (next == 'H') {
            out.write('0');
            i++;
          } else {
            out.write('T');
          }
        case 'V':
        case 'W':
          out.write('V');
        case 'X':
          out.write('KS');
        case 'Y':
          if (_isAsciiVowel(next)) {
            out.write('Y');
          }
        case 'Z':
          out.write('S');
      }
      i++;
    }
    return out.toString();
  }

  static bool _isAsciiVowel(String ch) =>
      ch == 'A' || ch == 'E' || ch == 'I' || ch == 'O' || ch == 'U';

  /// Optimal string alignment (restricted Damerau-Levenshtein) distance between [a] and [b].
  static int damerauLevenshtein(String a, String b) {
    if (a == b) return 0;
    final lenA = a.length;
    final lenB = b.length;
    if (lenA == 0) return lenB;
    if (lenB == 0) return lenA;

    final dp = List<List<int>>.generate(
      lenA + 1,
      (_) => List<int>.filled(lenB + 1, 0),
    );
    for (var i = 0; i <= lenA; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= lenB; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= lenA; i++) {
      for (var j = 1; j <= lenB; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var val = math.min(
          math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1),
          dp[i - 1][j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          val = math.min(val, dp[i - 2][j - 2] + cost);
        }
        dp[i][j] = val;
      }
    }
    return dp[lenA][lenB];
  }

  /// Scores a normalized [query] against [rawTerm] returning match tier and integer score,
  /// or `null` if below [minimumThreshold].
  static ({int score, PhoneticMatchKind kind, String queryFolded, String termFolded})?
      scoreTerm({
    required String query,
    required String rawTerm,
    int exactBonus = 0,
    int minimumThreshold = defaultMinimumScore,
  }) {
    final normalizedQuery = VoiceNumberLexicon.normalizeText(query);
    final normalizedTerm = VoiceNumberLexicon.normalizeText(rawTerm);
    if (normalizedQuery.isEmpty || normalizedTerm.isEmpty) return null;

    final queryFolded = indicFold(normalizedQuery);
    final termFolded = indicFold(normalizedTerm);
    if (queryFolded.isEmpty || termFolded.isEmpty) return null;

    // Guard short unrelated words (`"chai"` vs `"chawal"`).
    if (normalizedQuery.length <= 2) return null;

    if (normalizedQuery == normalizedTerm) {
      return (
        score: 100 + exactBonus,
        kind: PhoneticMatchKind.exactTerm,
        queryFolded: queryFolded,
        termFolded: termFolded,
      );
    }

    // Whole-phrase Indic phonetic fold exactness (e.g. `"chini"` == `"cheeni"`, `"tur dal"` == `"toor dal"`).
    if (queryFolded == termFolded) {
      return (
        score: 95 + math.min(exactBonus, 3),
        kind: PhoneticMatchKind.indicFoldExact,
        queryFolded: queryFolded,
        termFolded: termFolded,
      );
    }

    // Cross-dialect kirana staple cluster equivalence (`Phase 153`), e.g.
    // `"sakkarai"` <-> `"Sugar"` or `"biyyam"` <-> `"Basmati Rice"`.
    // Full-phrase cluster match scores 95..96 (still below exact 100+);
    // sub-word partial fallback scores 91 (<95) so variety qualifiers don't tie.
    final regionalScore = RegionalLexicons.stapleEquivalenceScore(
      normalizedQuery,
      normalizedTerm,
    );
    if (regionalScore > 0) {
      final cappedBonus =
          regionalScore >= 95 ? (exactBonus < 0 ? 0 : (exactBonus > 2 ? 2 : exactBonus)) : 0;
      return (
        score: regionalScore + cappedBonus,
        kind: PhoneticMatchKind.indicFoldExact,
        queryFolded: queryFolded,
        termFolded: termFolded,
      );
    }

    final qTokens = queryFolded
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    final tTokens = termFolded
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    if (qTokens.isEmpty || tTokens.isEmpty) return null;

    // Align every query token against the best matching candidate token.
    var totalTokenScore = 0;
    var bestKind = PhoneticMatchKind.indicFoldExact;
    var usedTargetIndices = <int>{};

    for (final qt in qTokens) {
      var bestTokScore = 0;
      var bestTokKind = PhoneticMatchKind.fuzzyEditDistance;
      var bestIdx = -1;

      for (var j = 0; j < tTokens.length; j++) {
        if (usedTargetIndices.contains(j)) continue;
        final tt = tTokens[j];
        final tokRes = _scoreSingleTokenPair(qt, tt);
        if (tokRes != null && tokRes.score > bestTokScore) {
          bestTokScore = tokRes.score;
          bestTokKind = tokRes.kind;
          bestIdx = j;
        }
      }

      if (bestIdx == -1 || bestTokScore < 70) {
        return null;
      }
      usedTargetIndices.add(bestIdx);
      totalTokenScore += bestTokScore;
      if (bestTokKind.index > bestKind.index) {
        bestKind = bestTokKind;
      }
    }

    final avgScore = totalTokenScore ~/ qTokens.length;
    // Slight bonus when all tokens of target are covered (e.g. 2/2 beats 2/4),
    // penalty if target has extra unmatched words (`"Basmati Rice"` when query had 1 word).
    final unmatchedTargetPenalty =
        ((tTokens.length - qTokens.length).clamp(0, 3)) * 3;
    final adjusted = (avgScore - unmatchedTargetPenalty).clamp(0, 99);

    if (adjusted < minimumThreshold) return null;
    return (
      score: adjusted,
      kind: bestKind,
      queryFolded: queryFolded,
      termFolded: termFolded,
    );
  }

  static ({int score, PhoneticMatchKind kind})? _scoreSingleTokenPair(
    String qt,
    String tt,
  ) {
    if (qt == tt) {
      return (score: 96, kind: PhoneticMatchKind.indicFoldExact);
    }

    // Spoken single-letter equivalence (`"ji"` <-> `"g"` in `"Parle-G"`).
    final qLetter = _spokenLetterPronunciations[qt];
    final tLetter = _spokenLetterPronunciations[tt];
    if (qLetter != null && tLetter != null && qLetter == tLetter) {
      return (score: 93, kind: PhoneticMatchKind.indicFoldExact);
    }

    final minLen = math.min(qt.length, tt.length);
    final maxLen = math.max(qt.length, tt.length);
    if (minLen < 3) return null;

    // Require minimum length symmetry (`"chai"` len 4 vs `"chawal"` len 6 fails stricter gate below).
    if (minLen * 2 < maxLen) return null;

    final sxQ = soundex(qt);
    final sxT = soundex(tt);
    final mpQ = metaphone(qt);
    final mpT = metaphone(tt);
    final edit = damerauLevenshtein(qt, tt);

    if (mpQ.isNotEmpty && mpQ == mpT && sxQ == sxT && edit <= 2) {
      return (score: 92, kind: PhoneticMatchKind.metaphoneAndSoundex);
    }
    if (mpQ.isNotEmpty && mpQ == mpT && edit <= 3 && minLen >= 4) {
      return (score: 88, kind: PhoneticMatchKind.metaphoneAndSoundex);
    }
    if (sxQ.isNotEmpty && sxQ == sxT && edit <= 2 && qt[0] == tt[0] && minLen >= 4) {
      return (score: 84, kind: PhoneticMatchKind.metaphoneAndSoundex);
    }

    // Bounded Damerau-Levenshtein fallback (handles silent deletions/transpositions:
    // `"basmti"` vs `"basmati"`, `"sarso"` vs `"sarson"`, `"biskut"` vs `"biscuit"`).
    final allowedEdits = maxLen >= 7 ? 2 : 1;
    if (edit <= allowedEdits && maxLen >= 4) {
      // Ensure shared first consonant or strong overlap so `"rice"` vs `"nice"` doesn't match blindly.
      if (qt[0] == tt[0] || (mpQ.isNotEmpty && mpT.isNotEmpty && mpQ[0] == mpT[0])) {
        final similarityBps = ((maxLen - edit) * 100) ~/ maxLen;
        final fuzzyScore = (65 + (similarityBps ~/ 4)).clamp(74, 86);
        return (score: fuzzyScore, kind: PhoneticMatchKind.fuzzyEditDistance);
      }
    }

    return null;
  }

  /// Evaluates a single [VoiceProductCandidate] across `name`, `localName`, and `aliases`,
  /// optionally incorporating deterministic integer [storeFrequencies] tie-breaking (`Phase 153`).
  static PhoneticMatchResult? scoreCandidate({
    required String query,
    required VoiceProductCandidate candidate,
    int minimumThreshold = defaultMinimumScore,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final searchTerms = <({String raw, int bonus})>[
      (raw: candidate.product.name, bonus: 4),
      if (candidate.product.localName != null &&
          candidate.product.localName!.trim().isNotEmpty)
        (raw: candidate.product.localName!, bonus: 2),
      for (final alias in candidate.aliases)
        if (alias.trim().isNotEmpty) (raw: alias, bonus: 0),
    ];

    final freqBoost = frequencyTierBoost(
      frequencyOf(candidate.product.id, storeFrequencies),
    );

    PhoneticMatchResult? best;
    for (final entry in searchTerms) {
      final res = scoreTerm(
        query: query,
        rawTerm: entry.raw,
        exactBonus: entry.bonus,
        minimumThreshold: minimumThreshold,
      );
      if (res == null) continue;
      // Apply bounded frequency tie-break boost strictly within non-exact or tie bands
      // so a true exact name match (100+) is never beaten by an unrelated frequent SKU.
      final weightedScore = res.kind == PhoneticMatchKind.exactTerm
          ? res.score
          : (res.score + freqBoost).clamp(0, 99);
      if (best == null || weightedScore > best.score) {
        best = PhoneticMatchResult(
          candidate: candidate,
          matchedTerm: entry.raw.trim(),
          score: weightedScore,
          kind: res.kind,
          queryFolded: res.queryFolded,
          termFolded: res.termFolded,
        );
      }
    }
    return best;
  }

  /// Ranks active catalog candidates against noisy STT [query] highest-score first,
  /// breaking ties deterministically via [storeFrequencies], product name, and ID.
  static List<PhoneticMatchResult> rankCatalog({
    required String query,
    required List<VoiceProductCandidate> candidates,
    int minimumThreshold = defaultMinimumScore,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final matches = <PhoneticMatchResult>[];
    for (final c in candidates) {
      if (!c.product.active) continue;
      final res = scoreCandidate(
        query: query,
        candidate: c,
        minimumThreshold: minimumThreshold,
        storeFrequencies: storeFrequencies,
      );
      if (res != null) {
        matches.add(res);
      }
    }
    matches.sort((PhoneticMatchResult a, PhoneticMatchResult b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byFreq = frequencyOf(b.candidate.product.id, storeFrequencies)
          .compareTo(frequencyOf(a.candidate.product.id, storeFrequencies));
      if (byFreq != 0) return byFreq;
      final byName = a.candidate.product.name.toLowerCase().compareTo(
            b.candidate.product.name.toLowerCase(),
          );
      if (byName != 0) return byName;
      return a.candidate.product.id.compareTo(b.candidate.product.id);
    });
    return List<PhoneticMatchResult>.unmodifiable(matches);
  }
}
