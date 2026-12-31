// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';

/// Ranked candidate option surfaced for an ambiguous line in an intake order (`Phase 167`).
class PreorderCandidateOption {
  const PreorderCandidateOption({
    required this.productId,
    required this.name,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    required this.score,
    this.lockedBudgetPaise,
  });

  final int productId;
  final String name;
  final ProductUnit unit;
  final int unitPricePaise;
  final int qty;
  final int score;
  final int? lockedBudgetPaise;
}

/// Structured single line produced by [OrderListParser.parse] (`Phase 167`).
class ParsedOrderLine {
  const ParsedOrderLine({
    required this.lineOrder,
    required this.rawText,
    required this.status,
    required this.nameSnapshot,
    this.productId,
    this.unit,
    this.qty = 0,
    this.unitPricePaise = 0,
    this.lockedBudgetPaise,
    this.ambiguousOptions = const <PreorderCandidateOption>[],
    this.diagnosticMessage,
  });

  final int lineOrder;
  final String rawText;
  final PreorderLineStatus status;
  final String nameSnapshot;
  final int? productId;
  final ProductUnit? unit;
  final int qty;
  final int unitPricePaise;
  final int? lockedBudgetPaise;
  final List<PreorderCandidateOption> ambiguousOptions;
  final String? diagnosticMessage;

  int get estimatedLineTotalPaise {
    if (status != PreorderLineStatus.matched || productId == null || qty <= 0) {
      return 0;
    }
    if (lockedBudgetPaise != null) return lockedBudgetPaise!;
    if (unit == null) return 0;
    return lineTotalPaise(unitPricePaise, qty, unit!);
  }
}

/// Complete parse output across a pasted/voice household grocery list (`Phase 167`).
class OrderListParseResult {
  const OrderListParseResult({
    required this.lines,
    required this.matchedCount,
    required this.ambiguousCount,
    required this.unresolvedCount,
    required this.estimatedSubtotalPaise,
  });

  final List<ParsedOrderLine> lines;
  final int matchedCount;
  final int ambiguousCount;
  final int unresolvedCount;
  final int estimatedSubtotalPaise;

  bool get isEmpty => lines.isEmpty;
  bool get allMatched =>
      lines.isNotEmpty && ambiguousCount == 0 && unresolvedCount == 0;
}

/// Pure offline parser converting pasted WhatsApp/SMS/voice neighborhood grocery
/// lists into structured pre-order packing lines (`Phase 167`).
abstract final class OrderListParser {
  static final RegExp _leadingBulletRegex = RegExp(
    r'^\s*(?:[-*•●◦▪✓✔☑☐]+|\[\s*[xX✓ ]?\s*\]|\d+\s*[.)\]])\s*',
  );
  static final RegExp _separatorRegex = RegExp(r'\s*[:=—–]+\s*|\s+-\s+');
  static final RegExp _trailingPunctRegex = RegExp(r'[.!?]+$');
  static final RegExp _digitRegex = RegExp(r'\d');

  static const Set<String> _ignoredGreetingLines = <String>{
    'hi',
    'hello',
    'namaste',
    'namaskar',
    'good morning',
    'morning',
    'morning order',
    'grocery list',
    'list',
    'order',
    'please send',
    'send asap',
    'thanks',
    'thank you',
    'dhanyawad',
    'नमस्ते',
    'सुप्रभात',
    'धन्यवाद',
  };

  /// Splits raw multi-line or comma-separated grocery text into cleaned raw segments.
  static List<String> extractItemSegments(String rawText) {
    final normalizedNewlines = rawText.replaceAll('\r\n', '\n').trim();
    if (normalizedNewlines.isEmpty) return const <String>[];

    final out = <String>[];
    for (final rawLine in normalizedNewlines.split('\n')) {
      final cleanedLine = _cleanLine(rawLine);
      if (cleanedLine.isEmpty) continue;
      if (_isIgnoredGreetingLine(cleanedLine)) continue;

      final subSegments = VoiceBatchSplitter.splitSegments(cleanedLine);
      if (subSegments.isEmpty) {
        out.add(cleanedLine);
      } else {
        for (final seg in subSegments) {
          final cleanedSeg = _cleanLine(seg);
          if (cleanedSeg.isEmpty || _isIgnoredGreetingLine(cleanedSeg)) continue;
          out.add(cleanedSeg);
        }
      }
    }
    return List<String>.unmodifiable(out);
  }

  /// Parses [rawText] against active [candidates] and optional [storeFrequencies].
  static OrderListParseResult parse(
    String rawText, {
    required List<VoiceProductCandidate> candidates,
    Map<int, int> storeFrequencies = const <int, int>{},
  }) {
    final segments = extractItemSegments(rawText);
    if (segments.isEmpty) {
      return const OrderListParseResult(
        lines: <ParsedOrderLine>[],
        matchedCount: 0,
        ambiguousCount: 0,
        unresolvedCount: 0,
        estimatedSubtotalPaise: 0,
      );
    }

    final parsedLines = <ParsedOrderLine>[];
    var matchedCount = 0;
    var ambiguousCount = 0;
    var unresolvedCount = 0;
    var subtotal = 0;

    for (var i = 0; i < segments.length; i++) {
      final rawSeg = segments[i];
      final normalizedSeg =
          rawSeg.replaceAll(_separatorRegex, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final result = VoicePhraseParser.parseSingle(
        normalizedSeg,
        candidates: candidates,
        storeFrequencies: storeFrequencies,
      );

      switch (result) {
        case VoiceParsedSegment(
            :final candidate,
            :final qty,
            :final unit,
            :final isBudgetLocked,
            :final lockedBudgetPaise,
          ):
          final line = ParsedOrderLine(
            lineOrder: i,
            rawText: rawSeg,
            status: PreorderLineStatus.matched,
            nameSnapshot: candidate.product.name,
            productId: candidate.product.id,
            unit: unit,
            qty: qty,
            unitPricePaise: candidate.product.pricePaise,
            lockedBudgetPaise: isBudgetLocked ? lockedBudgetPaise : null,
          );
          parsedLines.add(line);
          matchedCount += 1;
          subtotal += line.estimatedLineTotalPaise;

        case VoiceChoiceSegment(
            :final matches,
            :final spokenProductTerm,
            :final isBudgetLocked,
            :final lockedBudgetPaise,
          ):
          final options = <PreorderCandidateOption>[
            for (final m in matches)
              PreorderCandidateOption(
                productId: m.candidate.product.id,
                name: m.candidate.product.name,
                unit: m.unit,
                unitPricePaise: m.candidate.product.pricePaise,
                qty: m.qty,
                score: m.score,
                lockedBudgetPaise: isBudgetLocked ? lockedBudgetPaise : null,
              ),
          ];
          final first = options.isNotEmpty ? options.first : null;
          parsedLines.add(
            ParsedOrderLine(
              lineOrder: i,
              rawText: rawSeg,
              status: PreorderLineStatus.ambiguous,
              nameSnapshot: spokenProductTerm.isEmpty
                  ? rawSeg
                  : spokenProductTerm,
              unit: first?.unit,
              qty: first?.qty ?? 0,
              lockedBudgetPaise: first?.lockedBudgetPaise,
              ambiguousOptions: List<PreorderCandidateOption>.unmodifiable(
                options,
              ),
              diagnosticMessage:
                  'Multiple catalog items match "$spokenProductTerm".',
            ),
          );
          ambiguousCount += 1;

        case AmbiguousVoiceSegment(
            :final promptMessage,
            :final spokenProductTerm,
          ):
          final fallbackLabel =
              (spokenProductTerm != null && spokenProductTerm.trim().isNotEmpty)
                  ? spokenProductTerm.trim()
                  : rawSeg;
          parsedLines.add(
            ParsedOrderLine(
              lineOrder: i,
              rawText: rawSeg,
              status: PreorderLineStatus.unresolved,
              nameSnapshot: fallbackLabel,
              diagnosticMessage: promptMessage,
            ),
          );
          unresolvedCount += 1;
      }
    }

    return OrderListParseResult(
      lines: List<ParsedOrderLine>.unmodifiable(parsedLines),
      matchedCount: matchedCount,
      ambiguousCount: ambiguousCount,
      unresolvedCount: unresolvedCount,
      estimatedSubtotalPaise: subtotal,
    );
  }

  static String _cleanLine(String raw) {
    var s = raw.trim();
    while (true) {
      final stripped = s.replaceFirst(_leadingBulletRegex, '').trim();
      if (stripped == s) break;
      s = stripped;
    }
    return s.replaceAll(_trailingPunctRegex, '').trim();
  }

  static bool _isIgnoredGreetingLine(String cleaned) {
    if (_digitRegex.hasMatch(cleaned)) return false;
    final lower = cleaned.toLowerCase().replaceAll(RegExp(r'[:!\s]+$'), '').trim();
    return _ignoredGreetingLines.contains(lower);
  }
}
