// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Staged draft snapshot evaluated by [VoiceCommandParser] before cart commit (`Phase 82`).
class StagedVoiceDraftSnapshot {
  const StagedVoiceDraftSnapshot({
    required this.candidate,
    required this.qty,
    this.isBudgetLocked = false,
    this.lockedBudgetPaise,
  });

  final VoiceProductCandidate candidate;
  final int qty;
  final bool isBudgetLocked;
  final int? lockedBudgetPaise;

  StagedVoiceDraftSnapshot copyWith({
    int? qty,
    bool? isBudgetLocked,
    int? lockedBudgetPaise,
  }) {
    return StagedVoiceDraftSnapshot(
      candidate: candidate,
      qty: qty ?? this.qty,
      isBudgetLocked: isBudgetLocked ?? this.isBudgetLocked,
      lockedBudgetPaise: lockedBudgetPaise ?? this.lockedBudgetPaise,
    );
  }
}

/// Sealed command parsed from Hindi/Hinglish/English voice undo & edit utterances (`Phase 82`).
sealed class VoiceDraftCommand {
  const VoiceDraftCommand({required this.rawUtterance});

  final String rawUtterance;
}

/// Removes either a matching staged draft item or the last staged item (`"cheeni hatao"`, `"undo"`).
final class VoiceRemoveItemCommand extends VoiceDraftCommand {
  const VoiceRemoveItemCommand({
    required super.rawUtterance,
    required this.targetTerm,
    this.removeLastWhenNoTarget = true,
  });

  final String targetTerm;
  final bool removeLastWhenNoTarget;
}

/// Clears all currently staged draft items (`"sab hatao"`, `"clear all"`).
final class VoiceClearDraftCommand extends VoiceDraftCommand {
  const VoiceClearDraftCommand({required super.rawUtterance});
}

/// Replaces the quantity or ₹-budget of a matching or latest staged item
/// (`"do nahi ek kilo"`, `"change sugar to 500 g"`).
final class VoiceReplaceQuantityCommand extends VoiceDraftCommand {
  const VoiceReplaceQuantityCommand({
    required super.rawUtterance,
    required this.targetTerm,
    this.quantityExpression,
    this.budgetExpression,
  });

  final String targetTerm;
  final VoiceQuantityExpression? quantityExpression;
  final VoiceBudgetExpression? budgetExpression;
}

/// Adjusts a staged draft item's quantity downward (`"kam karo"`) or upward (`"badhao"`).
final class VoiceAdjustQuantityCommand extends VoiceDraftCommand {
  const VoiceAdjustQuantityCommand({
    required super.rawUtterance,
    required this.targetTerm,
    required this.isDecrease,
    this.deltaQuantityExpression,
  });

  final String targetTerm;
  final bool isDecrease;
  final VoiceQuantityExpression? deltaQuantityExpression;
}

/// Sealed cart-workflow & billing macro commands parsed offline (`Phase 156`).
sealed class VoiceCartMacroCommand {
  const VoiceCartMacroCommand({required this.rawUtterance});

  final String rawUtterance;
}

/// Holds/parks the active counter bill (`"hold bill"`, `"bill side mein rakho"`).
final class VoiceHoldCartCommand extends VoiceCartMacroCommand {
  const VoiceHoldCartCommand({
    required super.rawUtterance,
    this.labelHint = '',
  });

  final String labelHint;
}

/// Recalls a held/parked customer cart by name, item, or ordinal (`"Ramesh bill nikalo"`).
final class VoiceRecallParkedCartCommand extends VoiceCartMacroCommand {
  const VoiceRecallParkedCartCommand({
    required super.rawUtterance,
    required this.queryTerm,
    this.ordinalHint,
  });

  final String queryTerm;
  final int? ordinalHint;
}

/// Removes a committed line from the active billing cart (`"bill se cheeni hatao"`).
final class VoiceRemoveCartLineCommand extends VoiceCartMacroCommand {
  const VoiceRemoveCartLineCommand({
    required super.rawUtterance,
    required this.targetTerm,
    this.removeLastWhenNoTarget = false,
  });

  final String targetTerm;
  final bool removeLastWhenNoTarget;
}

/// Opens Sales / Credit Return lookup (`"open return"`, `"bill 104 wapas"`).
final class VoiceOpenCreditReturnCommand extends VoiceCartMacroCommand {
  const VoiceOpenCreditReturnCommand({
    required super.rawUtterance,
    this.billRefQuery,
    this.customerTerm,
    this.itemHint,
  });

  final String? billRefQuery;
  final String? customerTerm;
  final String? itemHint;
}

/// Emitted when an utterance carries conflicting, uncertain, or underspecified
/// macro verbs so NO silent cart/monetary mutation can occur (`Phase 156`).
final class VoiceAmbiguousMacroCommand extends VoiceCartMacroCommand {
  const VoiceAmbiguousMacroCommand({
    required super.rawUtterance,
    required this.reason,
    this.candidateHints = const <String>[],
  });

  final String reason;
  final List<String> candidateHints;
}

/// Parse result paired with integer confidence basis points (`0..10000`).
class VoiceMacroParseResult {
  const VoiceMacroParseResult({
    required this.command,
    required this.confidenceBps,
    required this.normalizedTokens,
  });

  final VoiceCartMacroCommand command;
  final int confidenceBps;
  final List<String> normalizedTokens;
}

/// Outcome of applying a [VoiceDraftCommand] to staged drafts (`Phase 82`).
class VoiceCommandApplyResult {
  const VoiceCommandApplyResult({
    required this.applied,
    required this.drafts,
    required this.statusMessage,
  });

  final bool applied;
  final List<StagedVoiceDraftSnapshot> drafts;
  final String statusMessage;
}

/// Parses and applies Hindi/Hinglish/English undo & edit commands against
/// staged voice drafts before checkout commit (`Phase 82`, `V2`).
abstract final class VoiceCommandParser {
  static const Set<String> _removeVerbs = <String>{
    'hatao',
    'hata',
    'hatado',
    'nikalo',
    'nikal',
    'remove',
    'delete',
    'drop',
    'cancel',
    'undo',
    'हटाओ',
    'हटा',
    'निकालो',
    'निकाल',
    'कैंसल',
  };

  static const Set<String> _clearAllWords = <String>{
    'sab',
    'saara',
    'sara',
    'all',
    'everything',
    'clear',
    'empty',
    'सब',
    'सारा',
  };

  static const Set<String> _undoLastMarkers = <String>{
    'undo',
    'last',
    'pichhla',
    'pichla',
    'previous',
    'पिछला',
  };

  static const Set<String> _negationPivotWords = <String>{
    'nahi',
    'nhi',
    'nai',
    'not',
    'instead',
    'to',
    'karo',
    'kardo',
    'kijiye',
    'make',
    'set',
    'update',
    'change',
    'edit',
    'नहीं',
    'करो',
  };

  static const Set<String> _decreaseWords = <String>{
    'kam',
    'ghatao',
    'ghata',
    'minus',
    'reduce',
    'less',
    'decrease',
    'कम',
    'घटाओ',
    'घटा',
  };

  static const Set<String> _increaseWords = <String>{
    'badhao',
    'badha',
    'jodo',
    'plus',
    'add',
    'increase',
    'more',
    'बढ़ाओ',
    'बढ़ा',
    'जोड़ो',
  };

  static const Set<String> _commandFillerWords = <String>{
    'do',
    'kar',
    'de',
    'dena',
    'please',
    'pls',
    'ko',
    'ka',
    'ki',
    'ke',
    'se',
    'by',
    'from',
    'item',
    'it',
    'thoda',
    'zara',
    'jara',
    'कर',
    'दो',
    'दे',
    'को',
    'का',
    'की',
    'से',
    'थोड़ा',
  };

  /// Parses [rawUtterance] as a draft undo/edit command, or returns `null` when
  /// the utterance looks like a normal item-addition phrase.
  static VoiceDraftCommand? parse(String rawUtterance) {
    final tokens = VoiceNumberLexicon.tokenize(rawUtterance);
    if (tokens.isEmpty) return null;

    // 1. Check "clear all" / "sab hatao".
    final hasClearKeyword = tokens.any(_clearAllWords.contains);
    final hasRemoveKeyword = tokens.any(_removeVerbs.contains);
    if ((tokens.contains('clear') && tokens.contains('all')) ||
        (hasClearKeyword && hasRemoveKeyword) ||
        (tokens.length == 1 && tokens.first == 'clear')) {
      return VoiceClearDraftCommand(rawUtterance: rawUtterance);
    }

    // 2. Check removal / undo commands ("cheeni hatao", "remove rice", "undo", "pichhla hatao").
    if (hasRemoveKeyword) {
      final hasUndoLastMarker = tokens.any(_undoLastMarkers.contains);
      final target = _extractCleanTerm(
        tokens,
        excludedTokens: <String>{
          ..._removeVerbs,
          ..._undoLastMarkers,
          ..._commandFillerWords,
        },
      );
      return VoiceRemoveItemCommand(
        rawUtterance: rawUtterance,
        targetTerm: hasUndoLastMarker && target.isEmpty ? '' : target,
        removeLastWhenNoTarget: target.isEmpty,
      );
    }

    // 3. Check relative decrease/increase ("cheeni kam karo", "500 gram kam karo", "reduce rice by 1 kg").
    final hasDecrease = tokens.any(_decreaseWords.contains);
    final hasIncrease = tokens.any(_increaseWords.contains);
    if (hasDecrease || hasIncrease) {
      // Split at decrease/increase verb if present to extract optional delta qty cleanly.
      final qtyExpr = VoiceNumberLexicon.extractQuantity(tokens);
      final excludedIndices = qtyExpr?.consumedTokenIndices ?? const <int>{};
      final target = _extractCleanTerm(
        tokens,
        excludedIndices: excludedIndices,
        excludedTokens: <String>{
          ..._decreaseWords,
          ..._increaseWords,
          ..._commandFillerWords,
        },
      );
      return VoiceAdjustQuantityCommand(
        rawUtterance: rawUtterance,
        targetTerm: target,
        isDecrease: hasDecrease,
        deltaQuantityExpression: qtyExpr,
      );
    }

    // 4. Check explicit replacement edits ("do nahi ek kilo", "change sugar to 500 g", "make rice 2 kg").
    final negationIndex = _findReplacementPivotIndex(tokens);
    if (negationIndex != null) {
      final hasExplicitEditVerb = tokens.any(
        (String token) => const <String>{
          'nahi',
          'nhi',
          'nai',
          'not',
          'instead',
          'change',
          'make',
          'set',
          'update',
          'edit',
          'karo',
          'kardo',
          'kijiye',
          'नहीं',
          'करो',
        }.contains(token),
      );

      if (hasExplicitEditVerb) {
        final afterPivot = tokens.sublist(negationIndex + 1);
        final beforePivot = tokens.sublist(0, negationIndex);

        // Prefer quantity/budget stated AFTER "nahi"/"to"/"change", otherwise scan before pivot.
        var rhsBudget = VoiceNumberLexicon.extractBudget(afterPivot);
        var rhsQty = rhsBudget == null
            ? VoiceNumberLexicon.extractQuantity(afterPivot)
            : null;
        var targetTokens = <String>[
          ...beforePivot,
        ];

        if (rhsBudget == null && rhsQty == null && afterPivot.isEmpty) {
          // Handle suffix verb style like "cheeni 500 gram karo" or "rice 2 kg kar do".
          rhsBudget = VoiceNumberLexicon.extractBudget(beforePivot);
          rhsQty = rhsBudget == null
              ? VoiceNumberLexicon.extractQuantity(beforePivot)
              : null;
          final consumed = rhsBudget?.consumedTokenIndices ??
              rhsQty?.consumedTokenIndices ??
              const <int>{};
          targetTokens = <String>[
            for (var i = 0; i < beforePivot.length; i++)
              if (!consumed.contains(i)) beforePivot[i],
          ];
        } else {
          // Also inspect any remaining non-quantity tokens on RHS (e.g. "do nahi ek kilo cheeni")
          // while removing any discarded old quantity from LHS (e.g. "do" in "do nahi ek kilo").
          final oldLhsQty = VoiceNumberLexicon.extractQuantity(beforePivot);
          final oldLhsBudget = oldLhsQty == null
              ? VoiceNumberLexicon.extractBudget(beforePivot)
              : null;
          final lhsConsumed = oldLhsQty?.consumedTokenIndices ??
              oldLhsBudget?.consumedTokenIndices ??
              const <int>{};

          final cleanedBefore = <String>[
            for (var i = 0; i < beforePivot.length; i++)
              if (!lhsConsumed.contains(i)) beforePivot[i],
          ];
          final rhsConsumed = rhsBudget?.consumedTokenIndices ??
              rhsQty?.consumedTokenIndices ??
              const <int>{};
          final cleanedAfter = <String>[
            for (var i = 0; i < afterPivot.length; i++)
              if (!rhsConsumed.contains(i)) afterPivot[i],
          ];
          targetTokens = <String>[...cleanedBefore, ...cleanedAfter];
        }

        if (rhsQty != null || rhsBudget != null) {
          final target = _extractCleanTerm(
            targetTokens,
            excludedTokens: <String>{
              ..._negationPivotWords,
              ..._commandFillerWords,
            },
          );
          return VoiceReplaceQuantityCommand(
            rawUtterance: rawUtterance,
            targetTerm: target,
            quantityExpression: rhsQty,
            budgetExpression: rhsBudget,
          );
        }
      }
    }

    return null;
  }

  /// Applies [command] immutably to [currentDrafts] and returns updated drafts
  /// plus a clear counter status message.
  static VoiceCommandApplyResult applyCommand(
    VoiceDraftCommand command, {
    required List<StagedVoiceDraftSnapshot> currentDrafts,
  }) {
    if (currentDrafts.isEmpty) {
      return const VoiceCommandApplyResult(
        applied: false,
        drafts: <StagedVoiceDraftSnapshot>[],
        statusMessage: 'No staged draft items to edit.',
      );
    }

    switch (command) {
      case VoiceClearDraftCommand():
        return VoiceCommandApplyResult(
          applied: true,
          drafts: const <StagedVoiceDraftSnapshot>[],
          statusMessage:
              'Cleared all ${currentDrafts.length} staged draft item(s).',
        );

      case VoiceRemoveItemCommand():
        final index = _findTargetDraftIndex(
          targetTerm: command.targetTerm,
          drafts: currentDrafts,
          fallbackToLast: command.removeLastWhenNoTarget,
        );
        if (index == null) {
          return VoiceCommandApplyResult(
            applied: false,
            drafts: currentDrafts,
            statusMessage:
                'No staged item matched "${command.targetTerm}".',
          );
        }
        final removed = currentDrafts[index];
        final updated = List<StagedVoiceDraftSnapshot>.from(currentDrafts)
          ..removeAt(index);
        return VoiceCommandApplyResult(
          applied: true,
          drafts: List<StagedVoiceDraftSnapshot>.unmodifiable(updated),
          statusMessage: 'Removed ${removed.candidate.product.name} from draft.',
        );

      case VoiceReplaceQuantityCommand():
        final index = _findTargetDraftIndex(
          targetTerm: command.targetTerm,
          drafts: currentDrafts,
          fallbackToLast: command.targetTerm.isEmpty,
        );
        if (index == null) {
          return VoiceCommandApplyResult(
            applied: false,
            drafts: currentDrafts,
            statusMessage:
                'No staged item matched "${command.targetTerm}".',
          );
        }

        final target = currentDrafts[index];
        final product = target.candidate.product;
        final productUnit = ProductUnit.fromDbValue(product.unit);

        final int? nextQty;
        final bool nextBudgetLocked;
        final int? nextBudgetPaise;

        if (command.budgetExpression != null) {
          if (productUnit == ProductUnit.piece || product.pricePaise <= 0) {
            return VoiceCommandApplyResult(
              applied: false,
              drafts: currentDrafts,
              statusMessage:
                  '₹-budget edit is only supported for loose kg/litre products.',
            );
          }
          final budgetPaise = command.budgetExpression!.budgetPaise;
          final computed = computeBudgetLine(
            budgetPaise: budgetPaise,
            pricePaise: product.pricePaise,
            unit: productUnit,
          );
          if (computed.qty <= 0) {
            return VoiceCommandApplyResult(
              applied: false,
              drafts: currentDrafts,
              statusMessage: '₹ amount too small for ${product.name}.',
            );
          }
          nextQty = computed.qty;
          nextBudgetLocked = true;
          nextBudgetPaise = budgetPaise;
        } else {
          final resolved =
              command.quantityExpression?.resolveForProductUnit(productUnit);
          if (resolved == null || resolved <= 0) {
            return VoiceCommandApplyResult(
              applied: false,
              drafts: currentDrafts,
              statusMessage:
                  'Quantity unit does not match ${product.name} (${productUnit.shortLabel}).',
            );
          }
          nextQty = resolved;
          nextBudgetLocked = false;
          nextBudgetPaise = null;
        }

        final resolvedQty = nextQty;
        final updated = List<StagedVoiceDraftSnapshot>.from(currentDrafts);
        updated[index] = StagedVoiceDraftSnapshot(
          candidate: target.candidate,
          qty: resolvedQty,
          isBudgetLocked: nextBudgetLocked,
          lockedBudgetPaise: nextBudgetPaise,
        );
        return VoiceCommandApplyResult(
          applied: true,
          drafts: List<StagedVoiceDraftSnapshot>.unmodifiable(updated),
          statusMessage:
              'Updated ${product.name} to ${QuantityFormatter.format(resolvedQty, productUnit)}.',
        );

      case VoiceAdjustQuantityCommand():
        final index = _findTargetDraftIndex(
          targetTerm: command.targetTerm,
          drafts: currentDrafts,
          fallbackToLast: command.targetTerm.isEmpty,
        );
        if (index == null) {
          return VoiceCommandApplyResult(
            applied: false,
            drafts: currentDrafts,
            statusMessage:
                'No staged item matched "${command.targetTerm}".',
          );
        }

        final target = currentDrafts[index];
        final product = target.candidate.product;
        final productUnit = ProductUnit.fromDbValue(product.unit);

        final int delta;
        if (command.deltaQuantityExpression != null) {
          final resolved = command.deltaQuantityExpression!
              .resolveForProductUnit(productUnit);
          if (resolved == null || resolved <= 0) {
            return VoiceCommandApplyResult(
              applied: false,
              drafts: currentDrafts,
              statusMessage:
                  'Adjustment unit does not match ${product.name} (${productUnit.shortLabel}).',
            );
          }
          delta = resolved;
        } else {
          delta = _defaultStepFor(target.qty, productUnit, command.isDecrease);
        }

        final nextQty = command.isDecrease
            ? target.qty - delta
            : target.qty + delta;
        final updated = List<StagedVoiceDraftSnapshot>.from(currentDrafts);

        if (nextQty <= 0) {
          updated.removeAt(index);
          return VoiceCommandApplyResult(
            applied: true,
            drafts: List<StagedVoiceDraftSnapshot>.unmodifiable(updated),
            statusMessage: 'Removed ${product.name} from draft.',
          );
        }

        updated[index] = StagedVoiceDraftSnapshot(
          candidate: target.candidate,
          qty: nextQty,
        );
        return VoiceCommandApplyResult(
          applied: true,
          drafts: List<StagedVoiceDraftSnapshot>.unmodifiable(updated),
          statusMessage:
              'Adjusted ${product.name} to ${QuantityFormatter.format(nextQty, productUnit)}.',
        );
    }
  }

  /// Convenience adapter applying [transcript] directly to parsed [VoiceDraftItem]
  /// lists, returning an unmodifiable re-indexed list (`Phase 82`).
  static List<VoiceDraftItem> apply(
    List<VoiceDraftItem> draft,
    String transcript, {
    required List<VoiceProductCandidate> candidates,
  }) {
    final cmd = parse(transcript);
    if (cmd == null) return draft;
    if (cmd is VoiceClearDraftCommand) return const <VoiceDraftItem>[];

    final snapshots = <StagedVoiceDraftSnapshot>[];
    for (final item in draft) {
      final r = item.result;
      if (r is VoiceParsedSegment) {
        snapshots.add(
          StagedVoiceDraftSnapshot(
            candidate: r.candidate,
            qty: r.qty,
            isBudgetLocked: r.isBudgetLocked,
            lockedBudgetPaise: r.lockedBudgetPaise,
          ),
        );
      }
    }

    final result = applyCommand(cmd, currentDrafts: snapshots);
    if (!result.applied) return draft;

    final out = <VoiceDraftItem>[];
    for (var i = 0; i < result.drafts.length; i++) {
      final snap = result.drafts[i];
      final productUnit = ProductUnit.fromDbValue(snap.candidate.product.unit);
      out.add(
        VoiceDraftItem(
          index: i,
          rawSegment: snap.candidate.product.name,
          result: VoiceParsedSegment(
            rawUtterance: transcript,
            candidate: snap.candidate,
            qty: snap.qty,
            unit: productUnit,
            matchedTerm: snap.candidate.product.name,
            spokenProductTerm: snap.candidate.product.name,
            quantityPhrase: QuantityFormatter.format(snap.qty, productUnit),
            score: 100,
            isBudgetLocked: snap.isBudgetLocked,
            lockedBudgetPaise: snap.lockedBudgetPaise,
          ),
        ),
      );
    }
    return List<VoiceDraftItem>.unmodifiable(out);
  }

  static int _defaultStepFor(
    int currentQty,
    ProductUnit unit,
    bool isDecrease,
  ) {
    if (unit == ProductUnit.piece) return 1;
    if (isDecrease && currentQty <= 250) {
      return currentQty; // Removing last <=250 g/ml clears item cleanly.
    }
    return 250;
  }

  static int? _findReplacementPivotIndex(List<String> tokens) {
    // Prefer explicit correction pivots like "nahi" / "instead" / "to" first.
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == 'nahi' ||
          token == 'nhi' ||
          token == 'nai' ||
          token == 'नहीं' ||
          token == 'instead' ||
          token == 'to') {
        return i;
      }
    }
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == 'change' ||
          token == 'make' ||
          token == 'set' ||
          token == 'update' ||
          token == 'karo' ||
          token == 'kardo' ||
          token == 'kijiye' ||
          token == 'करो') {
        return i;
      }
    }
    return null;
  }

  static String _extractCleanTerm(
    List<String> tokens, {
    Set<int> excludedIndices = const <int>{},
    required Set<String> excludedTokens,
  }) {
    final kept = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      if (excludedIndices.contains(i)) continue;
      final token = tokens[i];
      if (excludedTokens.contains(token)) continue;
      kept.add(token);
    }
    return kept.join(' ').trim();
  }

  static int? _findTargetDraftIndex({
    required String targetTerm,
    required List<StagedVoiceDraftSnapshot> drafts,
    required bool fallbackToLast,
  }) {
    final normalizedQuery = VoiceNumberLexicon.normalizeText(targetTerm);
    if (normalizedQuery.isEmpty) {
      return fallbackToLast ? drafts.length - 1 : null;
    }

    final queryTokens = normalizedQuery
        .split(RegExp(r'[\s\-_/]+'))
        .where((String t) => t.isNotEmpty)
        .toList(growable: false);

    int? bestIndex;
    var bestScore = 0;

    for (var i = drafts.length - 1; i >= 0; i--) {
      final candidate = drafts[i].candidate;
      final searchTerms = <String>[
        candidate.product.name,
        if (candidate.product.localName != null &&
            candidate.product.localName!.trim().isNotEmpty)
          candidate.product.localName!,
        ...candidate.aliases,
      ];

      for (final raw in searchTerms) {
        final normalizedTerm = VoiceNumberLexicon.normalizeText(raw);
        if (normalizedTerm.isEmpty) continue;

        final termTokens = normalizedTerm
            .split(RegExp(r'[\s\-_/]+'))
            .where((String t) => t.isNotEmpty)
            .toList(growable: false);

        var score = 0;
        if (normalizedTerm == normalizedQuery) {
          score = 100;
        } else if (normalizedTerm.startsWith(normalizedQuery) ||
            normalizedQuery.startsWith(normalizedTerm)) {
          score = 88;
        } else if (queryTokens.every(
          (String q) => termTokens.any(
            (String t) => t == q || (q.length >= 3 && t.startsWith(q)),
          ),
        )) {
          score = 78;
        } else if (normalizedTerm.contains(normalizedQuery) &&
            normalizedQuery.length >= 3) {
          score = 65;
        }

        if (score > bestScore) {
          bestScore = score;
          bestIndex = i;
        }
      }
    }

    return bestIndex;
  }

  // ---------------------------------------------------------------------------
  // Phase 156: Cart-Workflow Macro Classifier (Hold, Recall, Remove, Return)
  // ---------------------------------------------------------------------------

  static const Set<String> _uncertaintyTokens = <String>{
    'maybe',
    'perhaps',
    'shayad',
    'sayad',
    'confused',
    'check',
    'kya',
    'or',
    'ya',
    'नहीं तो',
    'शायद',
  };

  static const Set<String> _cartContextNouns = <String>{
    'bill',
    'cart',
    'basket',
    'order',
    'parchi',
    'token',
    'बिल',
    'कार्ट',
    'पर्ची',
  };

  static const Set<String> _holdVerbs = <String>{
    'hold',
    'park',
    'pause',
    'rakh',
    'rakho',
    'rakhdo',
    'roko',
    'thaamb',
    'thaambva',
    'aapu',
    'होल्ड',
    'पार्क',
    'रखो',
    'रोको',
  };

  static const Set<String> _recallVerbs = <String>{
    'recall',
    'resume',
    'restore',
    'reopen',
    'unhold',
    'kholo',
    'khol',
    'lao',
    'laao',
    'nikalo',
    'nikal',
    'chalu',
    'खोलो',
    'लाओ',
    'निकालो',
    'रिज्यूम',
  };

  static const Set<String> _parkedContextTokens = <String>{
    'parked',
    'held',
    'hold',
    'saved',
    'pending',
    'pichla',
    'pichhla',
    'purana',
    'ramesh',
    'sharma',
    'park',
    'होल्ड',
    'पार्क',
    'पिछला',
    'पुराना',
  };

  static const Set<String> _returnKeywords = <String>{
    'return',
    'returns',
    'refund',
    'credit',
    'wapsi',
    'wapasi',
    'wapas',
    'waapas',
    'exchange',
    'रिटर्न',
    'वापसी',
    'वापस',
    'क्रेडिट',
  };

  static const Set<String> _returnLaunchHelpers = <String>{
    'open',
    'show',
    'lookup',
    'search',
    'find',
    'bill',
    'invoice',
    'sales',
    'sale',
    'credit',
    'note',
    'saman',
    'saaman',
    'item',
    'kholo',
    'dikhao',
    'banao',
    'karo',
    'करो',
    'खोलो',
    'दिखाओ',
    'सामान',
    'बिल',
  };

  static final Set<String> _macroStopWords = <String>{
    ..._cartContextNouns,
    ..._holdVerbs,
    ..._recallVerbs,
    ..._removeVerbs,
    ..._returnKeywords,
    ..._commandFillerWords,
    'parked',
    'held',
    'saved',
    'pending',
    'side',
    'mein',
    'me',
    'bazu',
    'wala',
    'wali',
    'ji',
    'open',
    'show',
    'lookup',
    'search',
    'current',
    'abhi',
    'sales',
    'note',
    'invoice',
    'number',
    'no',
    'line',
    'items',
    'the',
    'a',
    'my',
    'this',
  };

  static const Map<String, int> _ordinalTokenValues = <String, int>{
    '1': 1,
    '1st': 1,
    'first': 1,
    'pehla': 1,
    'pahla': 1,
    'ek': 1,
    '2': 2,
    '2nd': 2,
    'second': 2,
    'doosra': 2,
    'dusra': 2,
    'do': 2,
    '3': 3,
    '3rd': 3,
    'third': 3,
    'teesra': 3,
    'tisra': 3,
    'teen': 3,
    '4': 4,
    '4th': 4,
    'fourth': 4,
    'chautha': 4,
    'char': 4,
    '5': 5,
    '5th': 5,
    'fifth': 5,
    'paanchva': 5,
  };

  /// Parses billing workflow macros (`hold`, `recall`, `remove line`, `return`)
  /// offline with ambiguity rejection so conversational speech never triggers mutations.
  static VoiceMacroParseResult? parseCartMacro(String rawUtterance) {
    final trimmed = rawUtterance.trim();
    if (trimmed.isEmpty) return null;

    final tokens = VoiceNumberLexicon.tokenize(trimmed);
    if (tokens.isEmpty) return null;

    final tokenSet = tokens.toSet();
    final hasCartNoun = tokens.any(_cartContextNouns.contains);
    final hasHoldVerb = tokens.any(_holdVerbs.contains);
    final hasRecallVerb = tokens.any(_recallVerbs.contains);
    final hasRemoveVerb = tokens.any(_removeVerbs.contains);
    final hasClearWord = tokens.any(_clearAllWords.contains);
    final hasReturnWord = tokens.any(_returnKeywords.contains);
    final hasUncertainty = tokens.any(_uncertaintyTokens.contains);

    // 1. Conversational filler guard: "hold on", "wait", "ruko", "ek minute".
    if ((tokens.contains('hold') && tokens.contains('on')) ||
        tokenSet.contains('wait') ||
        tokenSet.contains('minute') ||
        (tokenSet.contains('ruko') && !hasCartNoun)) {
      return null;
    }

    // 2. Normal product quantity/budget phrases without explicit macro verbs
    //    must pass through untouched to item NLU.
    final qtyExpr = VoiceNumberLexicon.extractQuantity(tokens);
    final budgetExpr = VoiceNumberLexicon.extractBudget(tokens);
    if ((qtyExpr != null || budgetExpr != null) &&
        !hasHoldVerb &&
        !hasRecallVerb &&
        !hasRemoveVerb &&
        !hasReturnWord) {
      return null;
    }

    final isHoldCandidate = hasHoldVerb &&
        (hasCartNoun ||
            tokens.contains('side') ||
            tokens.contains('bazu'));
    final isRecallCandidate = !hasReturnWord &&
        hasRecallVerb &&
        hasCartNoun &&
        (tokens.any(_parkedContextTokens.contains) ||
            tokens.any(_ordinalTokenValues.containsKey) ||
            _hasNamedEntityToken(tokens));
    final isReturnCandidate = hasReturnWord &&
        (tokens.any(_returnLaunchHelpers.contains) ||
            tokens.any((String t) => RegExp(r'^(?:#|bb\-?)?\d+$').hasMatch(t)));
    final isCartLineRemove =
        hasRemoveVerb && (hasCartNoun || !hasClearWord) && !hasHoldVerb && !hasRecallVerb && !hasReturnWord;

    final signals = <String>[
      if (isHoldCandidate) 'hold_bill',
      if (isRecallCandidate) 'recall_parked_cart',
      if (isReturnCandidate) 'credit_return_lookup',
      if (isCartLineRemove) 'remove_cart_line',
    ];

    // Reject tentative uncertainty words ("maybe cancel", "hold and clear bill").
    if (hasUncertainty &&
        (signals.isNotEmpty || hasRemoveVerb || hasReturnWord || hasHoldVerb)) {
      return VoiceMacroParseResult(
        command: VoiceAmbiguousMacroCommand(
          rawUtterance: rawUtterance,
          reason:
              'Spoken command sounded uncertain or combined conflicting actions.',
          candidateHints: signals,
        ),
        confidenceBps: 3500,
        normalizedTokens: tokens,
      );
    }

    // Conflicting macro signals (`"hold and clear bill"`, `"recall and return"`).
    if (signals.length > 1 || (isHoldCandidate && hasClearWord)) {
      return VoiceMacroParseResult(
        command: VoiceAmbiguousMacroCommand(
          rawUtterance: rawUtterance,
          reason:
              'Multiple conflicting cart commands detected in one utterance.',
          candidateHints: signals,
        ),
        confidenceBps: 3000,
        normalizedTokens: tokens,
      );
    }

    // Bare underspecified macro verbs ("return", "wapsi", "remove", "cancel", "hold", "nikalo").
    if (signals.isEmpty) {
      if (hasReturnWord || hasRemoveVerb || hasClearWord || hasHoldVerb || hasRecallVerb) {
        return VoiceMacroParseResult(
          command: VoiceAmbiguousMacroCommand(
            rawUtterance: rawUtterance,
            reason:
                'Command needs more detail (e.g. "hold bill", "open sales return", or "bill se cheeni hatao").',
          ),
          confidenceBps: 4000,
          normalizedTokens: tokens,
        );
      }
      return null;
    }

    if (isHoldCandidate) {
      final labelHint = _extractCleanTerm(
        tokens,
        excludedTokens: _macroStopWords,
      );
      return VoiceMacroParseResult(
        command: VoiceHoldCartCommand(
          rawUtterance: rawUtterance,
          labelHint: labelHint,
        ),
        confidenceBps: 9400,
        normalizedTokens: tokens,
      );
    }

    if (isRecallCandidate) {
      int? ordinalHint;
      final ordinalIndices = <int>{};
      for (var i = 0; i < tokens.length; i++) {
        final ord = _ordinalTokenValues[tokens[i]];
        if (ord != null) {
          ordinalHint = ord;
          ordinalIndices.add(i);
          break;
        }
      }
      final queryTerm = _extractCleanTerm(
        tokens,
        excludedIndices: ordinalIndices,
        excludedTokens: _macroStopWords,
      );
      return VoiceMacroParseResult(
        command: VoiceRecallParkedCartCommand(
          rawUtterance: rawUtterance,
          queryTerm: queryTerm,
          ordinalHint: ordinalHint,
        ),
        confidenceBps: (queryTerm.isNotEmpty || ordinalHint != null) ? 9200 : 8400,
        normalizedTokens: tokens,
      );
    }

    if (isReturnCandidate) {
      String? billRefQuery;
      final refIndices = <int>{};
      for (var i = 0; i < tokens.length; i++) {
        final cleaned = tokens[i].replaceFirst('#', '');
        if (RegExp(r'^(?:bb\-?)?\d{1,8}$').hasMatch(cleaned)) {
          billRefQuery = cleaned;
          refIndices.add(i);
          break;
        }
      }
      final termHint = _extractCleanTerm(
        tokens,
        excludedIndices: refIndices,
        excludedTokens: <String>{
          ..._macroStopWords,
          ..._returnLaunchHelpers,
        },
      );
      return VoiceMacroParseResult(
        command: VoiceOpenCreditReturnCommand(
          rawUtterance: rawUtterance,
          billRefQuery: billRefQuery,
          customerTerm: termHint.isEmpty ? null : termHint,
          itemHint: termHint.isEmpty ? null : termHint,
        ),
        confidenceBps: 9300,
        normalizedTokens: tokens,
      );
    }

    // Cart-line removal: require an explicit target term unless user said `"bill se last item hatao"`.
    final target = _extractCleanTerm(
      tokens,
      excludedTokens: <String>{
        ..._macroStopWords,
        ..._undoLastMarkers,
        'last',
      },
    );
    final explicitLastMarker = tokens.any(_undoLastMarkers.contains) && hasCartNoun;
    if (target.isEmpty && !explicitLastMarker) {
      return VoiceMacroParseResult(
        command: VoiceAmbiguousMacroCommand(
          rawUtterance: rawUtterance,
          reason: 'Please name which item to remove from the bill.',
          candidateHints: const <String>['remove_cart_line'],
        ),
        confidenceBps: 4200,
        normalizedTokens: tokens,
      );
    }

    return VoiceMacroParseResult(
      command: VoiceRemoveCartLineCommand(
        rawUtterance: rawUtterance,
        targetTerm: target,
        removeLastWhenNoTarget: target.isEmpty && explicitLastMarker,
      ),
      confidenceBps: target.isNotEmpty ? 9300 : 8600,
      normalizedTokens: tokens,
    );
  }

  static bool _hasNamedEntityToken(List<String> tokens) {
    for (final t in tokens) {
      if (t.length >= 3 &&
          !_macroStopWords.contains(t) &&
          !_recallVerbs.contains(t) &&
          !_cartContextNouns.contains(t) &&
          !_parkedContextTokens.contains(t)) {
        return true;
      }
    }
    return false;
  }
}
