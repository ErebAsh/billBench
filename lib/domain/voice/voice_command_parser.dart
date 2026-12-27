// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Sealed command parsed from voice undo/edit utterances on a staged draft.
sealed class VoiceDraftCommand {
  const VoiceDraftCommand();
}

final class ClearDraftCommand extends VoiceDraftCommand {
  const ClearDraftCommand();
}

final class UndoLastDraftCommand extends VoiceDraftCommand {
  const UndoLastDraftCommand();
}

final class RemoveDraftItemCommand extends VoiceDraftCommand {
  const RemoveDraftItemCommand(this.targetQuery);
  final String targetQuery;
}

final class ReplaceDraftQtyCommand extends VoiceDraftCommand {
  const ReplaceDraftQtyCommand(this.replacementPhrase);
  final String replacementPhrase;
}

final class NoVoiceCommand extends VoiceDraftCommand {
  const NoVoiceCommand();
}

/// Parses and applies draft-level undo/edit commands (*"hatao"*, *"nikalo"*,
/// *"undo"*, *"do nahi ek kilo cheeni"*) before cart confirmation.
abstract final class VoiceCommandParser {
  static const Set<String> _clearPhrases = <String>{
    'sab hatao',
    'sab nikalo',
    'clear all',
    'cancel all',
    'reset draft',
    'सब हटाओ',
  };

  static const Set<String> _undoPhrases = <String>{
    'undo',
    'last hatao',
    'pichhla hatao',
    'pehle wala hatao',
    'remove last',
  };

  static const Set<String> _removeVerbs = <String>{
    'hatao',
    'nikalo',
    'remove',
    'delete',
    'cancel',
    'हटाओ',
    'निकालो',
  };

  static VoiceDraftCommand parse(String transcript) {
    final normalized = VoiceNumberLexicon.normalizeText(transcript)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return const NoVoiceCommand();

    if (_clearPhrases.contains(normalized)) {
      return const ClearDraftCommand();
    }
    if (_undoPhrases.contains(normalized)) {
      return const UndoLastDraftCommand();
    }

    // e.g. "do nahi ek kilo cheeni" -> replace with "ek kilo cheeni"
    final nahiMatch = RegExp(r'^.+\bnahi\s+(.+)$').firstMatch(normalized);
    if (nahiMatch != null) {
      final replacement = nahiMatch.group(1)!.trim();
      if (replacement.isNotEmpty) {
        return ReplaceDraftQtyCommand(replacement);
      }
    }

    final words = normalized.split(' ');
    if (words.length >= 2) {
      if (_removeVerbs.contains(words.last)) {
        final target = words.sublist(0, words.length - 1).join(' ').trim();
        if (target.isNotEmpty) return RemoveDraftItemCommand(target);
      }
      if (_removeVerbs.contains(words.first)) {
        final target = words.sublist(1).join(' ').trim();
        if (target.isNotEmpty) return RemoveDraftItemCommand(target);
      }
    }

    return const NoVoiceCommand();
  }

  /// Applies [transcript] to [draft] if it represents a draft command.
  /// Returns a re-indexed unmodifiable list without mutating [draft].
  static List<VoiceDraftItem> apply(
    List<VoiceDraftItem> draft,
    String transcript, {
    required List<VoiceProductCandidate> candidates,
  }) {
    final command = parse(transcript);
    switch (command) {
      case ClearDraftCommand():
        return const <VoiceDraftItem>[];
      case UndoLastDraftCommand():
        if (draft.isEmpty) return const <VoiceDraftItem>[];
        return _reindex(draft.sublist(0, draft.length - 1));
      case RemoveDraftItemCommand(:final targetQuery):
        final filtered = draft.where((item) {
          final seg = item.result;
          if (seg is VoiceParsedSegment) {
            final name = VoiceNumberLexicon.normalizeText(
              seg.candidate.product.name,
            );
            final spoken = VoiceNumberLexicon.normalizeText(
              seg.spokenProductTerm,
            );
            final aliases = seg.candidate.aliases
                .map(VoiceNumberLexicon.normalizeText);
            final matches = name.contains(targetQuery) ||
                spoken.contains(targetQuery) ||
                aliases.any((a) => a.contains(targetQuery));
            return !matches;
          }
          return !VoiceNumberLexicon.normalizeText(item.rawSegment)
              .contains(targetQuery);
        }).toList();
        return _reindex(filtered);
      case ReplaceDraftQtyCommand(:final replacementPhrase):
        final parsed = VoicePhraseParser.parseSingle(
          replacementPhrase,
          candidates: candidates,
        );
        if (parsed is! VoiceParsedSegment) return draft;
        final next = List<VoiceDraftItem>.of(draft);
        final idx = next.indexWhere((item) {
          final r = item.result;
          return r is VoiceParsedSegment &&
              r.candidate.product.id == parsed.candidate.product.id;
        });
        if (idx >= 0) {
          next[idx] = VoiceDraftItem(
            index: idx,
            rawSegment: replacementPhrase,
            result: parsed,
          );
        } else {
          next.add(
            VoiceDraftItem(
              index: next.length,
              rawSegment: replacementPhrase,
              result: parsed,
            ),
          );
        }
        return _reindex(next);
      case NoVoiceCommand():
        return draft;
    }
  }

  static List<VoiceDraftItem> _reindex(List<VoiceDraftItem> items) =>
      List<VoiceDraftItem>.unmodifiable([
        for (var i = 0; i < items.length; i++)
          VoiceDraftItem(
            index: i,
            rawSegment: items[i].rawSegment,
            result: items[i].result,
          ),
      ]);
}
