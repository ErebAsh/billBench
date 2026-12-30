// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Safety risk classification gating whether a voice macro switches workspace
/// state or touches destructive/monetary records (`Phase 156`).
enum MacroRiskLevel {
  navigationOnly('Navigation'),
  nonDestructiveState('Hold Bill'),
  stateSwitching('Switch Active Cart'),
  destructiveOrMonetary('Destructive / Monetary');

  const MacroRiskLevel(this.label);

  final String label;
}

/// Evaluation verdict emitted by [VoiceCartMacroEngine.evaluate] before any commit.
enum MacroDecisionKind {
  readyForConfirmation,
  needsDisambiguation,
  blockedAmbiguous,
  noOpEmptyTarget,
  notAMacroCommand,
}

/// Matched committed cart line previewed inside a confirmation prompt.
class MatchedCartLinePreview {
  const MatchedCartLinePreview({
    required this.lineId,
    required this.productId,
    required this.nameSnapshot,
    required this.qty,
    required this.unit,
    required this.lineTotalPaise,
    required this.matchScore,
  });

  final String lineId;
  final int productId;
  final String nameSnapshot;
  final int qty;
  final ProductUnit unit;
  final int lineTotalPaise;
  final int matchScore;
}

/// Matched held/parked cart candidate surfaced during recall evaluation.
class MatchedParkedCartPreview {
  const MatchedParkedCartPreview({
    required this.cart,
    required this.totalPaise,
    required this.itemCount,
    required this.matchScore,
  });

  final ParkedCart cart;
  final int totalPaise;
  final int itemCount;
  final int matchScore;
}

/// Structured navigation target opened after explicit return lookup confirmation.
class CreditReturnLookupRequest {
  const CreditReturnLookupRequest({
    this.billRefQuery,
    this.customerTerm,
    this.itemHint,
  });

  final String? billRefQuery;
  final String? customerTerm;
  final String? itemHint;
}

/// Visual confirmation proposal produced strictly without mutating cart state (`Phase 156`).
class VoiceMacroConfirmationPlan {
  const VoiceMacroConfirmationPlan({
    required this.planId,
    required this.command,
    required this.riskLevel,
    required this.decisionKind,
    required this.title,
    required this.summaryMessage,
    required this.snapshotFingerprint,
    required this.requiresExplicitConfirm,
    this.confidenceBps = 0,
    this.matchedLines = const <MatchedCartLinePreview>[],
    this.matchedParkedCarts = const <MatchedParkedCartPreview>[],
    this.willAutoHoldActiveCart = false,
    this.estimatedDeltaPaise = 0,
    this.returnLookupRequest,
  });

  final String planId;
  final VoiceCartMacroCommand? command;
  final MacroRiskLevel riskLevel;
  final MacroDecisionKind decisionKind;
  final String title;
  final String summaryMessage;

  /// Deterministic snapshot hash over active cart + parked carts blocking stale commits.
  final int snapshotFingerprint;
  final bool requiresExplicitConfirm;
  final int confidenceBps;
  final List<MatchedCartLinePreview> matchedLines;
  final List<MatchedParkedCartPreview> matchedParkedCarts;
  final bool willAutoHoldActiveCart;
  final int estimatedDeltaPaise;
  final CreditReturnLookupRequest? returnLookupRequest;

  bool get isActionable =>
      decisionKind == MacroDecisionKind.readyForConfirmation ||
      decisionKind == MacroDecisionKind.needsDisambiguation;
}

/// Final outcome returned when executing a visually confirmed [VoiceMacroConfirmationPlan].
class VoiceMacroCommitResult {
  const VoiceMacroCommitResult({
    required this.committed,
    required this.statusMessage,
    this.heldCart,
    this.resumedCartId,
    this.removedLineId,
    this.returnLookupRequest,
  });

  final bool committed;
  final String statusMessage;
  final ParkedCart? heldCart;
  final String? resumedCartId;
  final String? removedLineId;
  final CreditReturnLookupRequest? returnLookupRequest;
}

/// Pluggable execution delegates invoked ONLY after explicit visual confirmation.
class VoiceMacroExecutorCallbacks {
  const VoiceMacroExecutorCallbacks({
    this.onHoldCurrentCart,
    this.onResumeParkedCart,
    this.onRemoveCartLine,
    this.onOpenReturnLookup,
  });

  final Future<ParkedCart?> Function()? onHoldCurrentCart;
  final Future<void> Function(String parkedCartId)? onResumeParkedCart;
  final void Function(String lineId)? onRemoveCartLine;
  final void Function(CreditReturnLookupRequest request)? onOpenReturnLookup;
}

/// Pure-Dart voice workflow macro classifier, disambiguator, and confirmation gate (`Phase 156`).
///
/// Guarantees:
/// - Evaluating an utterance (`evaluate`) performs **0** mutations on active or held carts.
/// - Destructive/monetary commands (`VoiceRemoveCartLineCommand`, `VoiceOpenCreditReturnCommand`)
///   and state-switching holds/recalls require explicit confirmation (`userConfirmed: true`).
/// - Ambiguous commands (`VoiceAmbiguousMacroCommand`, multi-match removals, multi-match parked bills)
///   never guess silently; they surface candidate options or a safe no-op message.
abstract final class VoiceCartMacroEngine {
  static int _planCounter = 0;

  /// Computes a deterministic fingerprint across active cart lines and held carts.
  static int computeSnapshotFingerprint({
    required CartState cartState,
    required List<ParkedCart> parkedCarts,
  }) {
    var hash = 17;
    hash = _mix(hash, cartState.lines.length);
    hash = _mix(hash, cartState.discountPaise);
    hash = _mix(hash, cartState.selectedCustomerId ?? 0);
    for (final line in cartState.lines) {
      hash = _mix(hash, line.productId);
      hash = _mix(hash, line.qty);
      hash = _mix(hash, line.lineTotalPaise);
      hash = _mix(hash, line.lineId.hashCode);
    }
    hash = _mix(hash, parkedCarts.length);
    for (final parked in parkedCarts) {
      hash = _mix(hash, parked.id.hashCode);
      hash = _mix(hash, parked.items.length);
      hash = _mix(hash, parked.customerId ?? 0);
    }
    return hash;
  }

  static int _mix(int h, int val) => ((h * 31) ^ val) & 0x7FFFFFFF;

  /// Evaluates [rawUtterance] strictly read-only and produces a confirmation plan.
  static VoiceMacroConfirmationPlan evaluate({
    required String rawUtterance,
    required CartState cartState,
    required List<ParkedCart> parkedCarts,
  }) {
    final fingerprint = computeSnapshotFingerprint(
      cartState: cartState,
      parkedCarts: parkedCarts,
    );
    final planId = 'macro_${++_planCounter}_$fingerprint';

    final parsed = VoiceCommandParser.parseCartMacro(rawUtterance);
    if (parsed == null) {
      return VoiceMacroConfirmationPlan(
        planId: planId,
        command: null,
        riskLevel: MacroRiskLevel.navigationOnly,
        decisionKind: MacroDecisionKind.notAMacroCommand,
        title: 'No Cart Command',
        summaryMessage: 'Utterance does not match a cart workflow macro.',
        snapshotFingerprint: fingerprint,
        requiresExplicitConfirm: false,
      );
    }

    final cmd = parsed.command;
    switch (cmd) {
      case VoiceAmbiguousMacroCommand():
        return VoiceMacroConfirmationPlan(
          planId: planId,
          command: cmd,
          riskLevel: MacroRiskLevel.destructiveOrMonetary,
          decisionKind: MacroDecisionKind.blockedAmbiguous,
          title: 'Clarify Voice Command',
          summaryMessage: cmd.reason,
          snapshotFingerprint: fingerprint,
          requiresExplicitConfirm: true,
          confidenceBps: parsed.confidenceBps,
        );

      case VoiceHoldCartCommand():
        if (cartState.isEmpty) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.nonDestructiveState,
            decisionKind: MacroDecisionKind.noOpEmptyTarget,
            title: 'Cart Is Empty',
            summaryMessage: 'Cannot hold an empty cart.',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: false,
            confidenceBps: parsed.confidenceBps,
          );
        }
        return VoiceMacroConfirmationPlan(
          planId: planId,
          command: cmd,
          riskLevel: MacroRiskLevel.nonDestructiveState,
          decisionKind: MacroDecisionKind.readyForConfirmation,
          title: 'Hold Active Bill?',
          summaryMessage:
              'Park ${cartState.lines.length} item(s) totaling ${PaiseFormatter.format(cartState.totalPaise)} cleanly as a held bill.',
          snapshotFingerprint: fingerprint,
          requiresExplicitConfirm: true,
          confidenceBps: parsed.confidenceBps,
          estimatedDeltaPaise: cartState.totalPaise,
        );

      case VoiceRecallParkedCartCommand():
        if (parkedCarts.isEmpty) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.stateSwitching,
            decisionKind: MacroDecisionKind.noOpEmptyTarget,
            title: 'No Held Bills',
            summaryMessage: 'There are no held customer carts to resume.',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: false,
            confidenceBps: parsed.confidenceBps,
          );
        }

        final matchedCarts = _matchParkedCarts(
          queryTerm: cmd.queryTerm,
          ordinalHint: cmd.ordinalHint,
          parkedCarts: parkedCarts,
        );

        if (matchedCarts.isEmpty) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.stateSwitching,
            decisionKind: MacroDecisionKind.noOpEmptyTarget,
            title: 'Held Bill Not Found',
            summaryMessage:
                'No held cart matched "${cmd.queryTerm.isNotEmpty ? cmd.queryTerm : cmd.ordinalHint?.toString() ?? rawUtterance}".',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: false,
            confidenceBps: parsed.confidenceBps,
          );
        }

        final top = matchedCarts.first;
        final isAmbiguousMultiMatch = matchedCarts.length > 1 &&
            (top.matchScore - matchedCarts[1].matchScore).abs() <= 5;

        if (isAmbiguousMultiMatch) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.stateSwitching,
            decisionKind: MacroDecisionKind.needsDisambiguation,
            title: 'Choose Held Bill to Resume',
            summaryMessage:
                'Multiple held bills match "${cmd.queryTerm}". Tap the exact bill to resume.',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: true,
            confidenceBps: parsed.confidenceBps,
            matchedParkedCarts: matchedCarts,
            willAutoHoldActiveCart: !cartState.isEmpty,
          );
        }

        final label = top.cart.customerNameSnapshot?.trim().isNotEmpty == true
            ? top.cart.customerNameSnapshot!
            : '${top.itemCount} item(s)';
        final holdSuffix = !cartState.isEmpty
            ? ' Active cart (${PaiseFormatter.format(cartState.totalPaise)}) will be held automatically.'
            : '';

        return VoiceMacroConfirmationPlan(
          planId: planId,
          command: cmd,
          riskLevel: MacroRiskLevel.stateSwitching,
          decisionKind: MacroDecisionKind.readyForConfirmation,
          title: 'Resume Held Bill?',
          summaryMessage:
              'Resume "$label" (${PaiseFormatter.format(top.totalPaise)}).$holdSuffix',
          snapshotFingerprint: fingerprint,
          requiresExplicitConfirm: true,
          confidenceBps: parsed.confidenceBps,
          matchedParkedCarts: <MatchedParkedCartPreview>[top],
          willAutoHoldActiveCart: !cartState.isEmpty,
          estimatedDeltaPaise: top.totalPaise,
        );

      case VoiceRemoveCartLineCommand():
        if (cartState.isEmpty) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.destructiveOrMonetary,
            decisionKind: MacroDecisionKind.noOpEmptyTarget,
            title: 'Cart Is Empty',
            summaryMessage: 'No cart lines available to remove.',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: false,
            confidenceBps: parsed.confidenceBps,
          );
        }

        final matchedLines = _matchCartLines(
          targetTerm: cmd.targetTerm,
          removeLastWhenNoTarget: cmd.removeLastWhenNoTarget,
          lines: cartState.lines,
        );

        if (matchedLines.isEmpty) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.destructiveOrMonetary,
            decisionKind: MacroDecisionKind.noOpEmptyTarget,
            title: 'Item Not in Cart',
            summaryMessage:
                'No active bill line matched "${cmd.targetTerm}".',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: false,
            confidenceBps: parsed.confidenceBps,
          );
        }

        final top = matchedLines.first;
        final isAmbiguous = matchedLines.length > 1 &&
            (top.matchScore - matchedLines[1].matchScore).abs() <= 5;
        if (isAmbiguous) {
          return VoiceMacroConfirmationPlan(
            planId: planId,
            command: cmd,
            riskLevel: MacroRiskLevel.destructiveOrMonetary,
            decisionKind: MacroDecisionKind.needsDisambiguation,
            title: 'Confirm Which Line to Remove',
            summaryMessage:
                '${matchedLines.length} lines match "${cmd.targetTerm}". Choose the exact item.',
            snapshotFingerprint: fingerprint,
            requiresExplicitConfirm: true,
            confidenceBps: parsed.confidenceBps,
            matchedLines: matchedLines,
          );
        }

        return VoiceMacroConfirmationPlan(
          planId: planId,
          command: cmd,
          riskLevel: MacroRiskLevel.destructiveOrMonetary,
          decisionKind: MacroDecisionKind.readyForConfirmation,
          title: 'Remove ${top.nameSnapshot}?',
          summaryMessage:
              'Remove ${QuantityFormatter.format(top.qty, top.unit)} ${top.nameSnapshot} (${PaiseFormatter.format(top.lineTotalPaise)}) from bill?',
          snapshotFingerprint: fingerprint,
          requiresExplicitConfirm: true,
          confidenceBps: parsed.confidenceBps,
          matchedLines: <MatchedCartLinePreview>[top],
          estimatedDeltaPaise: -top.lineTotalPaise,
        );

      case VoiceOpenCreditReturnCommand():
        final req = CreditReturnLookupRequest(
          billRefQuery: cmd.billRefQuery,
          customerTerm: cmd.customerTerm,
          itemHint: cmd.itemHint,
        );
        final detail = cmd.billRefQuery != null
            ? 'Bill #${cmd.billRefQuery}'
            : (cmd.customerTerm ?? 'Sales Return Lookup');
        return VoiceMacroConfirmationPlan(
          planId: planId,
          command: cmd,
          riskLevel: MacroRiskLevel.destructiveOrMonetary,
          decisionKind: MacroDecisionKind.readyForConfirmation,
          title: 'Open Credit Return Lookup?',
          summaryMessage:
              'Open Return screen ($detail) to review original bill before issuing any refund.',
          snapshotFingerprint: fingerprint,
          requiresExplicitConfirm: true,
          confidenceBps: parsed.confidenceBps,
          returnLookupRequest: req,
        );
    }
  }

  /// Executes [plan] strictly after verifying explicit visual confirmation and
  /// current cart/parked-cart snapshot integrity (`snapshotFingerprint`).
  static Future<VoiceMacroCommitResult> commitConfirmedPlan({
    required VoiceMacroConfirmationPlan plan,
    required bool userConfirmed,
    required CartState currentCartState,
    required List<ParkedCart> currentParkedCarts,
    required VoiceMacroExecutorCallbacks callbacks,
    String? selectedLineId,
    String? selectedParkedCartId,
  }) async {
    if (!userConfirmed) {
      return const VoiceMacroCommitResult(
        committed: false,
        statusMessage:
            'Action blocked: explicit visual confirmation is required.',
      );
    }

    if (!plan.isActionable) {
      return VoiceMacroCommitResult(
        committed: false,
        statusMessage: plan.summaryMessage,
      );
    }

    final liveFingerprint = computeSnapshotFingerprint(
      cartState: currentCartState,
      parkedCarts: currentParkedCarts,
    );
    if (liveFingerprint != plan.snapshotFingerprint) {
      return const VoiceMacroCommitResult(
        committed: false,
        statusMessage:
            'Cart changed since voice command was spoken. Please re-issue or use manual tap.',
      );
    }

    final cmd = plan.command;
    switch (cmd) {
      case VoiceHoldCartCommand():
        if (callbacks.onHoldCurrentCart == null) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Hold cart handler unavailable.',
          );
        }
        final held = await callbacks.onHoldCurrentCart!();
        return VoiceMacroCommitResult(
          committed: held != null,
          statusMessage: held != null
              ? 'Bill held cleanly.'
              : 'Could not hold current bill.',
          heldCart: held,
        );

      case VoiceRecallParkedCartCommand():
        final chosenId = selectedParkedCartId ??
            (plan.decisionKind == MacroDecisionKind.readyForConfirmation &&
                    plan.matchedParkedCarts.length == 1
                ? plan.matchedParkedCarts.first.cart.id
                : null);
        if (chosenId == null) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Select a specific held bill before resuming.',
          );
        }
        final allowedIds = plan.matchedParkedCarts.map((m) => m.cart.id).toSet();
        if (!allowedIds.contains(chosenId)) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Selected held cart did not match pending confirmation.',
          );
        }
        if (callbacks.onResumeParkedCart == null) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Resume held cart handler unavailable.',
          );
        }
        await callbacks.onResumeParkedCart!(chosenId);
        return VoiceMacroCommitResult(
          committed: true,
          statusMessage: 'Resumed held bill.',
          resumedCartId: chosenId,
        );

      case VoiceRemoveCartLineCommand():
        final chosenLineId = selectedLineId ??
            (plan.decisionKind == MacroDecisionKind.readyForConfirmation &&
                    plan.matchedLines.length == 1
                ? plan.matchedLines.first.lineId
                : null);
        if (chosenLineId == null) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Select a specific cart item before removing.',
          );
        }
        final allowedLines = plan.matchedLines.map((m) => m.lineId).toSet();
        if (!allowedLines.contains(chosenLineId)) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Selected cart line did not match pending confirmation.',
          );
        }
        if (callbacks.onRemoveCartLine == null) {
          return const VoiceMacroCommitResult(
            committed: false,
            statusMessage: 'Remove cart line handler unavailable.',
          );
        }
        callbacks.onRemoveCartLine!(chosenLineId);
        return VoiceMacroCommitResult(
          committed: true,
          statusMessage: 'Removed line from bill.',
          removedLineId: chosenLineId,
        );

      case VoiceOpenCreditReturnCommand():
        final req = plan.returnLookupRequest ?? const CreditReturnLookupRequest();
        callbacks.onOpenReturnLookup?.call(req);
        return VoiceMacroCommitResult(
          committed: true,
          statusMessage: 'Opening Sales Return lookup.',
          returnLookupRequest: req,
        );

      case VoiceAmbiguousMacroCommand():
      case null:
        return VoiceMacroCommitResult(
          committed: false,
          statusMessage: plan.summaryMessage,
        );
    }
  }

  static List<MatchedParkedCartPreview> _matchParkedCarts({
    required String queryTerm,
    required int? ordinalHint,
    required List<ParkedCart> parkedCarts,
  }) {
    final normQuery = VoiceNumberLexicon.normalizeText(queryTerm);

    if (normQuery.isEmpty && ordinalHint != null) {
      if (ordinalHint >= 1 && ordinalHint <= parkedCarts.length) {
        final target = parkedCarts[ordinalHint - 1];
        return <MatchedParkedCartPreview>[
          _toParkedPreview(target, matchScore: 98),
        ];
      }
      return const <MatchedParkedCartPreview>[];
    }

    if (normQuery.isEmpty && parkedCarts.length == 1) {
      return <MatchedParkedCartPreview>[
        _toParkedPreview(parkedCarts.first, matchScore: 95),
      ];
    }

    if (normQuery.isEmpty) {
      // Multiple held bills & no specific query -> return all for explicit picker.
      return <MatchedParkedCartPreview>[
        for (final cart in parkedCarts) _toParkedPreview(cart, matchScore: 80),
      ];
    }

    final results = <MatchedParkedCartPreview>[];
    for (final cart in parkedCarts) {
      var best = 0;
      final customer = cart.customerNameSnapshot ?? '';
      if (customer.trim().isNotEmpty) {
        best = _scoreTextMatch(normQuery, customer);
      }
      for (final item in cart.items) {
        final itemScore = _scoreTextMatch(normQuery, item.nameSnapshot);
        if (itemScore > best) best = itemScore;
      }
      if (best >= 75) {
        results.add(_toParkedPreview(cart, matchScore: best));
      }
    }

    results.sort((MatchedParkedCartPreview a, MatchedParkedCartPreview b) {
      final byScore = b.matchScore.compareTo(a.matchScore);
      if (byScore != 0) return byScore;
      return a.cart.id.compareTo(b.cart.id);
    });
    return results;
  }

  static MatchedParkedCartPreview _toParkedPreview(
    ParkedCart cart, {
    required int matchScore,
  }) {
    final totals = computeBillTotals(
      <CartLine>[for (final i in cart.items) i.toCartLine()],
      cart.discountPaise,
    );
    return MatchedParkedCartPreview(
      cart: cart,
      totalPaise: totals.totalPaise,
      itemCount: cart.items.length,
      matchScore: matchScore,
    );
  }

  static List<MatchedCartLinePreview> _matchCartLines({
    required String targetTerm,
    required bool removeLastWhenNoTarget,
    required List<CartLineEntry> lines,
  }) {
    final normQuery = VoiceNumberLexicon.normalizeText(targetTerm);
    if (normQuery.isEmpty) {
      if (!removeLastWhenNoTarget || lines.isEmpty) {
        return const <MatchedCartLinePreview>[];
      }
      final last = lines.last;
      return <MatchedCartLinePreview>[
        MatchedCartLinePreview(
          lineId: last.lineId,
          productId: last.productId,
          nameSnapshot: last.nameSnapshot,
          qty: last.qty,
          unit: last.unit,
          lineTotalPaise: last.lineTotalPaise,
          matchScore: 95,
        ),
      ];
    }

    final matched = <MatchedCartLinePreview>[];
    for (final line in lines) {
      final score = _scoreTextMatch(normQuery, line.nameSnapshot);
      if (score >= 76) {
        matched.add(
          MatchedCartLinePreview(
            lineId: line.lineId,
            productId: line.productId,
            nameSnapshot: line.nameSnapshot,
            qty: line.qty,
            unit: line.unit,
            lineTotalPaise: line.lineTotalPaise,
            matchScore: score,
          ),
        );
      }
    }
    matched.sort((MatchedCartLinePreview a, MatchedCartLinePreview b) {
      final byScore = b.matchScore.compareTo(a.matchScore);
      if (byScore != 0) return byScore;
      return a.lineId.compareTo(b.lineId);
    });
    return matched;
  }

  static int _scoreTextMatch(String query, String targetRaw) {
    final targetNorm = VoiceNumberLexicon.normalizeText(targetRaw);
    if (query.isEmpty || targetNorm.isEmpty) return 0;
    if (query == targetNorm) return 100;
    if (targetNorm.startsWith(query)) return 92;
    final targetWords = targetNorm
        .split(RegExp(r'[\s\-_/]+'))
        .where((String w) => w.isNotEmpty)
        .toList(growable: false);
    if (targetWords.contains(query)) return 88;
    if (targetNorm.contains(query) && query.length >= 3) return 80;
    final phonetic = PhoneticMatcher.scoreTerm(
      query: query,
      rawTerm: targetRaw,
      minimumThreshold: 76,
    );
    return phonetic?.score ?? 0;
  }
}

/// Riverpod coordinator evaluating and safely committing confirmed cart macros (`Phase 156`).
final voiceCartMacroControllerProvider = Provider<VoiceCartMacroController>(
  (Ref ref) => VoiceCartMacroController(ref),
);

/// Bridges [VoiceCartMacroEngine] cleanly with `cartProvider` and `parkedCartsProvider`.
class VoiceCartMacroController {
  VoiceCartMacroController(this._ref);

  final Ref _ref;

  VoiceMacroConfirmationPlan evaluateUtterance(String rawUtterance) {
    final cartState = _ref.read(cartProvider);
    final parkedCarts = _ref.read(parkedCartsProvider).carts;
    return VoiceCartMacroEngine.evaluate(
      rawUtterance: rawUtterance,
      cartState: cartState,
      parkedCarts: parkedCarts,
    );
  }

  Future<VoiceMacroCommitResult> confirmAndExecute({
    required VoiceMacroConfirmationPlan plan,
    required bool userConfirmed,
    String? selectedLineId,
    String? selectedParkedCartId,
    void Function(CreditReturnLookupRequest request)? onOpenReturnLookup,
    int? explicitReturnBillId,
    BuildContext? navigationContext,
  }) async {
    final cartState = _ref.read(cartProvider);
    final parkedState = _ref.read(parkedCartsProvider);

    return VoiceCartMacroEngine.commitConfirmedPlan(
      plan: plan,
      userConfirmed: userConfirmed,
      currentCartState: cartState,
      currentParkedCarts: parkedState.carts,
      selectedLineId: selectedLineId,
      selectedParkedCartId: selectedParkedCartId,
      callbacks: VoiceMacroExecutorCallbacks(
        onHoldCurrentCart: () =>
            _ref.read(parkedCartsProvider.notifier).holdCurrentCart(),
        onResumeParkedCart: (String cartId) =>
            _ref.read(parkedCartsProvider.notifier).resumeParkedCart(cartId),
        onRemoveCartLine: (String lineId) =>
            _ref.read(cartProvider.notifier).removeLine(lineId),
        onOpenReturnLookup: (CreditReturnLookupRequest req) {
          onOpenReturnLookup?.call(req);
          if (navigationContext != null && explicitReturnBillId != null) {
            unawaited(
              AppRouter.goToSalesReturn(
                navigationContext,
                args: SalesReturnArgs(billId: explicitReturnBillId),
              ),
            );
          }
        },
      ),
    );
  }
}
