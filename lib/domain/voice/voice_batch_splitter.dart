// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Ordered draft item parsed from a multi-item spoken utterance (`V7`, `T16`).
class VoiceDraftItem {
  const VoiceDraftItem({
    required this.index,
    required this.rawSegment,
    required this.result,
  });

  final int index;
  final String rawSegment;
  final VoiceSegmentResult result;

  bool get isResolved => result is VoiceParsedSegment;
}

/// Splits multi-item Hindi/Hinglish/English utterances on `"aur"`, `"and"`,
/// `"phir"`, and commas into ordered [VoiceDraftItem] entries (`V7`, `T16`).
abstract final class VoiceBatchSplitter {
  static const Set<String> _conjunctionWords = <String>{
    'aur',
    'and',
    'phir',
    'fir',
    'then',
    'also',
    'plus',
    'और',
    'फिर',
    'प्लस',
  };

  static const Set<String> _fractionHalfWords = <String>{
    'half',
    'aadha',
    'adha',
    'आधा',
  };

  /// Splits [transcript] into raw ordered item segments without breaking
  /// compound fractions such as `"2 and a half kg"` or `"2 aur aadha kilo"`.
  static List<String> splitSegments(String transcript) {
    final normalizedWhitespace = transcript
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalizedWhitespace.isEmpty) return const <String>[];

    // Split on commas (not inside 1,000 digit groups), semicolons, danda, newlines.
    final rawChunks = normalizedWhitespace
        .split(RegExp(r'(?<!\d),(?!\d{3}\b)|[,;\n।|]+(?=\s*\D|\s*$)'))
        .where((String part) => part.trim().isNotEmpty)
        .toList(growable: false);

    final segments = <String>[];
    for (final chunk in rawChunks) {
      final words = chunk
          .trim()
          .split(RegExp(r'\s+'))
          .where((String w) => w.isNotEmpty)
          .toList(growable: false);

      final current = <String>[];
      for (var i = 0; i < words.length; i++) {
        final rawWord = words[i];
        final lowerWord = VoiceNumberLexicon.normalizeText(rawWord);

        final isConjunction = _conjunctionWords.contains(lowerWord);
        if (isConjunction && !_isCompoundFractionConnector(words, i, lowerWord)) {
          if (current.isNotEmpty) {
            segments.add(current.join(' '));
            current.clear();
          }
          continue;
        }

        current.add(rawWord);
      }

      if (current.isNotEmpty) {
        segments.add(current.join(' '));
      }
    }

    return List<String>.unmodifiable(segments);
  }

  /// Splits [transcript] into ordered segments and parses each against [candidates] (`V7`).
  static List<VoiceDraftItem> split(
    String transcript, {
    required List<VoiceProductCandidate> candidates,
  }) {
    final segments = splitSegments(transcript);
    if (segments.isEmpty) {
      return <VoiceDraftItem>[
        VoiceDraftItem(
          index: 0,
          rawSegment: transcript.trim(),
          result: VoicePhraseParser.parseSingle(
            transcript,
            candidates: candidates,
          ),
        ),
      ];
    }

    return List<VoiceDraftItem>.unmodifiable(<VoiceDraftItem>[
      for (var i = 0; i < segments.length; i++)
        VoiceDraftItem(
          index: i,
          rawSegment: segments[i],
          result: VoicePhraseParser.parseSingle(
            segments[i],
            candidates: candidates,
          ),
        ),
    ]);
  }

  static bool _isCompoundFractionConnector(
    List<String> words,
    int index,
    String lowerWord,
  ) {
    if (lowerWord != 'and' && lowerWord != 'aur' && lowerWord != 'और') {
      return false;
    }
    if (index + 1 >= words.length) return false;

    final nextLower = VoiceNumberLexicon.normalizeText(words[index + 1]);
    if (_fractionHalfWords.contains(nextLower)) return true;

    if (nextLower == 'a' && index + 2 < words.length) {
      final thirdLower = VoiceNumberLexicon.normalizeText(words[index + 2]);
      if (_fractionHalfWords.contains(thirdLower)) return true;
    }

    return false;
  }
}
