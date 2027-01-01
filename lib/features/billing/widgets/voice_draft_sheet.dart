// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/alias_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/product_search_sheet.dart';
import 'package:billbench/features/billing/widgets/voice_choice_picker.dart';
import 'package:billbench/services/voice/barge_in_voice_coordinator.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens [VoiceDraftSheet] for push-to-talk + multi-item draft review (`V2`, `V7`).
///
/// Returns `true` only if the shopkeeper confirmed at least one draft item.
Future<bool> showVoiceDraftSheet(
  BuildContext context, {
  String? initialTranscript,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.spaceXl),
      ),
    ),
    builder: (BuildContext _) =>
        VoiceDraftSheet(initialTranscript: initialTranscript),
  );
  return confirmed ?? false;
}

class _StagedDraftEntry {
  _StagedDraftEntry({
    required this.rawSegment,
    this.resolvedProduct,
    this.qty,
    this.isBudgetLocked = false,
    this.lockedBudgetPaise,
    this.spokenProductTerm,
    this.quantityExpression,
    this.pendingChoice,
    this.ambiguous,
    this.pendingAliasOffer,
  });

  factory _StagedDraftEntry.fromDraftItem(VoiceDraftItem item) {
    final result = item.result;
    switch (result) {
      case VoiceParsedSegment():
        return _StagedDraftEntry(
          rawSegment: item.rawSegment,
          resolvedProduct: result.candidate.product,
          qty: result.qty,
          isBudgetLocked: result.isBudgetLocked,
          lockedBudgetPaise: result.lockedBudgetPaise,
          spokenProductTerm: result.spokenProductTerm,
        );
      case VoiceChoiceSegment():
        return _StagedDraftEntry(
          rawSegment: item.rawSegment,
          spokenProductTerm: result.spokenProductTerm,
          isBudgetLocked: result.isBudgetLocked,
          lockedBudgetPaise: result.lockedBudgetPaise,
          pendingChoice: result,
        );
      case AmbiguousVoiceSegment():
        return _StagedDraftEntry(
          rawSegment: item.rawSegment,
          spokenProductTerm: result.spokenProductTerm,
          quantityExpression: result.quantityExpression,
          isBudgetLocked: result.budgetExpression != null,
          lockedBudgetPaise: result.budgetExpression?.budgetPaise,
          ambiguous: result,
        );
    }
  }

  final String rawSegment;
  final ProductRow? resolvedProduct;
  final int? qty;
  final bool isBudgetLocked;
  final int? lockedBudgetPaise;
  final String? spokenProductTerm;
  final VoiceQuantityExpression? quantityExpression;
  final VoiceChoiceSegment? pendingChoice;
  final AmbiguousVoiceSegment? ambiguous;
  final ({String spokenTerm, ProductRow product, String language})?
      pendingAliasOffer;

  bool get isConfirmable =>
      resolvedProduct != null && qty != null && qty! > 0;

  _StagedDraftEntry copyWith({
    Object? resolvedProduct = _sentinel,
    Object? qty = _sentinel,
    bool? isBudgetLocked,
    Object? lockedBudgetPaise = _sentinel,
    Object? pendingChoice = _sentinel,
    Object? ambiguous = _sentinel,
    Object? pendingAliasOffer = _sentinel,
  }) {
    return _StagedDraftEntry(
      rawSegment: rawSegment,
      resolvedProduct: resolvedProduct == _sentinel
          ? this.resolvedProduct
          : resolvedProduct as ProductRow?,
      qty: qty == _sentinel ? this.qty : qty as int?,
      isBudgetLocked: isBudgetLocked ?? this.isBudgetLocked,
      lockedBudgetPaise: lockedBudgetPaise == _sentinel
          ? this.lockedBudgetPaise
          : lockedBudgetPaise as int?,
      spokenProductTerm: spokenProductTerm,
      quantityExpression: quantityExpression,
      pendingChoice: pendingChoice == _sentinel
          ? this.pendingChoice
          : pendingChoice as VoiceChoiceSegment?,
      ambiguous:
          ambiguous == _sentinel ? this.ambiguous : ambiguous as AmbiguousVoiceSegment?,
      pendingAliasOffer: pendingAliasOffer == _sentinel
          ? this.pendingAliasOffer
          : pendingAliasOffer
              as ({String spokenTerm, ProductRow product, String language})?,
    );
  }

  static const Object _sentinel = Object();
}

/// Editable voice billing staging sheet enforcing explicit confirmation (`V2`),
/// `V3` choice disambiguation, `U1` nickname opt-in, and `U2` quick product creation.
class VoiceDraftSheet extends ConsumerStatefulWidget {
  const VoiceDraftSheet({
    this.initialTranscript,
    super.key,
  });

  final String? initialTranscript;

  @override
  ConsumerState<VoiceDraftSheet> createState() => _VoiceDraftSheetState();
}

class _VoiceDraftSheetState extends ConsumerState<VoiceDraftSheet>
    with WidgetsBindingObserver {
  final TextEditingController _transcriptController = TextEditingController();

  List<VoiceProductCandidate> _candidates = const <VoiceProductCandidate>[];
  List<_StagedDraftEntry> _drafts = const <_StagedDraftEntry>[];
  bool _isLoadingCatalog = true;
  bool _isTypingMode = false;
  String? _privacyNotice;
  String? _statusMessage;
  bool _wasListening = false;
  ({String spokenTerm, ProductRow product, String language})?
      _autoSuggestPrompt;
  SpeechRecognizerService? _speechService;
  BargeInVoiceCoordinator? _bargeInCoordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initial = widget.initialTranscript?.trim() ?? '';
    if (initial.isNotEmpty) {
      _transcriptController.text = initial;
      _isTypingMode = true;
    }
    unawaited(_loadCandidatesAndParse());
  }

  void _bindSpeechService(SpeechRecognizerService nextService) {
    final coordinator = ref.read(bargeInVoiceCoordinatorProvider);
    final coordinatorChanged = !identical(_bargeInCoordinator, coordinator);
    final serviceChanged = !identical(_speechService, nextService);
    if (!coordinatorChanged && !serviceChanged) return;

    if (coordinatorChanged) {
      _bargeInCoordinator?.attachSpeechService(null);
      _bargeInCoordinator = coordinator;
    }
    if (serviceChanged) {
      _speechService?.removeListener(_onSpeechChanged);
      _speechService = nextService;
      nextService.addListener(_onSpeechChanged);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_bargeInCoordinator, coordinator)) return;
      coordinator.attachSpeechService(_speechService);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final service = _speechService;
    if (service != null) {
      unawaited(service.handleLifecycleState(state));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final service = _speechService;
    if (service != null && service.isListening) {
      unawaited(service.cancelListening());
    }
    _bargeInCoordinator?.attachSpeechService(null);
    service?.removeListener(_onSpeechChanged);
    _transcriptController.dispose();
    super.dispose();
  }

  void _onSpeechChanged() {
    if (!mounted) return;
    final service = _speechService;
    if (service != null) {
      final listeningNow = service.isListening;
      if (listeningNow) {
        _wasListening = true;
        final partial = service.partialTranscript.trim();
        if (partial.isNotEmpty && _transcriptController.text != partial) {
          _transcriptController.text = partial;
        }
        if (service.activePrivacyNotice != null) {
          _privacyNotice = service.activePrivacyNotice;
        }
      } else if (_wasListening) {
        _wasListening = false;
        final autoOutcome = service.takeLastCompletedOutcome();
        if (autoOutcome != null) {
          _privacyNotice = autoOutcome.privacyNotice;
          if (autoOutcome.transcript.isNotEmpty) {
            _transcriptController.text = autoOutcome.transcript;
            _parseTranscript(autoOutcome.transcript);
            return;
          }
          _statusMessage =
              'No speech detected. Tap Speak clearly or type your order below.';
        } else if (service.errorMessage != null) {
          _statusMessage = service.errorMessage;
        }
      }
    }
    setState(() {});
  }

  Future<void> _loadCandidatesAndParse() async {
    final repo = ref.read(productRepositoryProvider);
    final products = await repo.listActiveProducts();
    final aliases = await repo.listAllAliases();
    final aliasMap = <int, List<String>>{};
    for (final alias in aliases) {
      aliasMap.putIfAbsent(alias.productId, () => <String>[]).add(alias.alias);
    }

    final candidates = <VoiceProductCandidate>[
      for (final product in products)
        VoiceProductCandidate(
          product: product,
          aliases: aliasMap[product.id] ?? const <String>[],
        ),
    ];

    if (!mounted) return;
    setState(() {
      _candidates = candidates;
      _isLoadingCatalog = false;
    });

    final currentText = _transcriptController.text.trim();
    if (currentText.isNotEmpty) {
      _parseTranscript(currentText);
    }
  }

  void _parseTranscript(String transcript) {
    final clean = transcript.trim();
    if (clean.isEmpty) {
      setState(() {
        _drafts = const <_StagedDraftEntry>[];
        _statusMessage = null;
      });
      return;
    }

    final directCommand = VoiceCommandParser.parse(clean);
    if (directCommand != null) {
      _applyCommandToCurrentDrafts(directCommand);
      return;
    }

    final priceQuery = PriceQueryParser.parse(
      clean,
      candidates: _candidates,
    );
    if (priceQuery != null) {
      final shopLang =
          ref.read(shopProfileProvider).asData?.value?.language ?? 'en';
      switch (priceQuery) {
        case PriceQueryMatch():
          final reply = priceQuery.formatSpokenReply(language: shopLang);
          unawaited(
            ref.read(bargeInVoiceCoordinatorProvider).enqueuePhrase(
                  phrase: reply,
                  language: shopLang,
                  priority: ReadoutPriority.immediate,
                  ignoreDisabled: true,
                ),
          );
          setState(() {
            _statusMessage = reply;
          });
        case PriceQueryAmbiguous():
          final names = priceQuery.matches
              .take(3)
              .map((VoiceProductCandidate c) => c.product.name)
              .join(', ');
          setState(() {
            _statusMessage = priceQuery.matches.isEmpty
                ? 'Could not find "${priceQuery.spokenProductTerm}" for price check.'
                : 'Multiple items matched "${priceQuery.spokenProductTerm}": $names';
          });
      }
      return;
    }

    final segments = VoiceBatchSplitter.splitSegments(clean);
    final staged = <_StagedDraftEntry>[];
    String? commandStatus;

    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final cmd = VoiceCommandParser.parse(seg);
      if (cmd != null) {
        final result = _executeCommandOnEntries(cmd, staged);
        staged
          ..clear()
          ..addAll(result.entries);
        commandStatus = result.statusMessage;
      } else {
        final parsed = VoiceBatchSplitter.split(seg, candidates: _candidates);
        staged.addAll(parsed.map(_StagedDraftEntry.fromDraftItem));
      }
    }

    setState(() {
      _drafts = List<_StagedDraftEntry>.unmodifiable(staged);
      _statusMessage = commandStatus;
    });
  }

  void _applyCommandToCurrentDrafts(VoiceDraftCommand command) {
    final result = _executeCommandOnEntries(command, _drafts);
    setState(() {
      _drafts = List<_StagedDraftEntry>.unmodifiable(result.entries);
      _statusMessage = result.statusMessage;
    });
  }

  ({List<_StagedDraftEntry> entries, String statusMessage})
      _executeCommandOnEntries(
    VoiceDraftCommand command,
    List<_StagedDraftEntry> currentEntries,
  ) {
    if (command is VoiceClearDraftCommand) {
      return (
        entries: const <_StagedDraftEntry>[],
        statusMessage: currentEntries.isEmpty
            ? 'No staged draft items to clear.'
            : 'Cleared all ${currentEntries.length} staged draft item(s).',
      );
    }

    // Track confirmable entries alongside their original positions so unresolved
    // choice/ambiguous entries stay preserved if not cleared.
    final mapped = <({int index, StagedVoiceDraftSnapshot snapshot})>[];
    final candidateById = <int, VoiceProductCandidate>{
      for (final c in _candidates) c.product.id: c,
    };

    for (var i = 0; i < currentEntries.length; i++) {
      final entry = currentEntries[i];
      final product = entry.resolvedProduct;
      final qty = entry.qty;
      if (product != null && qty != null && qty > 0) {
        mapped.add(
          (
            index: i,
            snapshot: StagedVoiceDraftSnapshot(
              candidate: candidateById[product.id] ??
                  VoiceProductCandidate(product: product),
              qty: qty,
              isBudgetLocked: entry.isBudgetLocked,
              lockedBudgetPaise: entry.lockedBudgetPaise,
            ),
          ),
        );
      }
    }

    if (mapped.isEmpty) {
      return (
        entries: currentEntries,
        statusMessage: 'No resolved draft items to edit.',
      );
    }

    final applyResult = VoiceCommandParser.applyCommand(
      command,
      currentDrafts: mapped
          .map((({int index, StagedVoiceDraftSnapshot snapshot}) m) =>
              m.snapshot)
          .toList(growable: false),
    );
    if (!applyResult.applied) {
      return (
        entries: currentEntries,
        statusMessage: applyResult.statusMessage,
      );
    }

    final nextEntries = <_StagedDraftEntry>[];
    var snapshotIdx = 0;
    for (var i = 0; i < currentEntries.length; i++) {
      final entry = currentEntries[i];
      final wasMapped = entry.resolvedProduct != null &&
          entry.qty != null &&
          entry.qty! > 0;
      if (!wasMapped) {
        nextEntries.add(entry);
        continue;
      }

      if (snapshotIdx < applyResult.drafts.length) {
        final nextSnap = applyResult.drafts[snapshotIdx];
        if (nextSnap.candidate.product.id == entry.resolvedProduct!.id) {
          nextEntries.add(
            entry.copyWith(
              qty: nextSnap.qty,
              isBudgetLocked: nextSnap.isBudgetLocked,
              lockedBudgetPaise: nextSnap.lockedBudgetPaise,
            ),
          );
          snapshotIdx++;
        }
        // Else: this confirmable item was removed by the undo/remove command.
      }
    }

    return (
      entries: nextEntries,
      statusMessage: applyResult.statusMessage,
    );
  }

  Future<void> _toggleMic({String? localeOverride}) async {
    final service = _speechService;
    if (service == null) return;

    if (service.isListening) {
      _wasListening = false;
      final outcome = await service.stopListening();
      if (!mounted || outcome == null) return;
      _privacyNotice = outcome.privacyNotice;
      _transcriptController.text = outcome.transcript;
      if (outcome.transcript.isEmpty) {
        setState(() {
          _drafts = const <_StagedDraftEntry>[];
          _statusMessage =
              'No speech detected. Tap Speak clearly or type your order below.';
        });
        return;
      }
      _parseTranscript(outcome.transcript);
      return;
    }

    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final localeId = localeOverride ?? (shopLang == 'hi' ? 'hi_IN' : 'en_IN');
    setState(() {
      _statusMessage = null;
    });
    final started = await service.startListening(localeId: localeId);
    if (!mounted) return;
    if (!started) {
      if (service.status == SpeechEngineState.error ||
          service.status == SpeechEngineState.unavailable) {
        final intentText = await service.recognizeViaAndroidSpeechSheet(
          localeId: localeId,
        );
        if (!mounted) return;
        if (intentText != null && intentText.isNotEmpty) {
          _privacyNotice = SpeechRecognizerService.defaultOnlineFallbackNotice;
          _transcriptController.text = intentText;
          _parseTranscript(intentText);
          return;
        }
      }
      setState(() {
        _statusMessage = service.errorMessage ??
            'Voice recognition unavailable (${service.status.name}).';
      });
    } else if (service.activePrivacyNotice != null) {
      setState(() {
        _privacyNotice = service.activePrivacyNotice;
      });
    }
  }

  Future<void> _useAndroidVoiceSheet() async {
    final service = _speechService;
    if (service == null) return;
    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final localeId = shopLang == 'hi' ? 'hi_IN' : 'en_IN';
    final intentText = await service.recognizeViaAndroidSpeechSheet(
      localeId: localeId,
    );
    if (!mounted) return;
    if (intentText != null && intentText.isNotEmpty) {
      _privacyNotice = SpeechRecognizerService.defaultOnlineFallbackNotice;
      _transcriptController.text = intentText;
      _parseTranscript(intentText);
    } else if (service.errorMessage != null) {
      setState(() {
        _statusMessage = service.errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final service = ref.watch(speechRecognizerServiceProvider);
    _bindSpeechService(service);
    final isListening = service.isListening;
    final isBusy = service.status == SpeechEngineState.initializing ||
        service.status == SpeechEngineState.processing;
    final confirmable =
        _drafts.where((_StagedDraftEntry d) => d.isConfirmable).toList();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final partialTranscript = service.partialTranscript.trim();

    return SafeArea(
      key: const ValueKey<String>('voice_draft_sheet'),
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceSm + 2,
            AppTokens.screenMargin,
            AppTokens.screenMargin + bottomInset,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle pill.
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd + 2),
              // Header with waveform badge, title/subtitle, and circular close.
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          Color(0xFF5A8F4A),
                          Color(0xFF335733),
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      color: AppColors.textOnAccent,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Voice Draft Review',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                            color: AppColors.primary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Speak items to create a bill instantly.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceXs),
                  SizedBox(
                    width: AppTokens.minTouchTarget,
                    height: AppTokens.minTouchTarget,
                    child: IconButton(
                      key: const ValueKey<String>('voice_draft_close_btn'),
                      onPressed: () => Navigator.of(context).pop(false),
                      padding: EdgeInsets.zero,
                      tooltip: 'Close',
                      icon: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.surface,
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),
              // Segmented pill toggle: Speak | Type / Edit.
              _VoiceModeToggle(
                isTypingMode: _isTypingMode,
                onSelectSpeak: () => setState(() => _isTypingMode = false),
                onSelectType: () => setState(() => _isTypingMode = true),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              // Scrollable middle area prevents overflow on 360dp phones & keyboards.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_privacyNotice != null) ...[
                        _buildPrivacyBanner(textTheme),
                        const SizedBox(height: AppTokens.spaceSm),
                      ],
                      if (_statusMessage != null) ...[
                        _buildStatusBanner(textTheme, service),
                        const SizedBox(height: AppTokens.spaceSm),
                      ],
                      if (_autoSuggestPrompt != null) ...[
                        _buildAutoSuggestBanner(textTheme),
                        const SizedBox(height: AppTokens.spaceSm),
                      ],
                      if (_isTypingMode) ...[
                        _buildTypeInputRow(
                          isListening: isListening,
                          isBusy: isBusy,
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                      ] else if (_drafts.isEmpty && !_isLoadingCatalog) ...[
                        _buildSpeakHero(
                          textTheme: textTheme,
                          isListening: isListening,
                          isBusy: isBusy,
                          partialTranscript: partialTranscript,
                        ),
                        const SizedBox(height: AppTokens.spaceLg),
                        const _VoiceHintCardsRow(),
                        const SizedBox(height: AppTokens.spaceMd),
                      ] else ...[
                        _buildCompactSpeakStrip(
                          textTheme: textTheme,
                          isListening: isListening,
                          isBusy: isBusy,
                          partialTranscript: partialTranscript,
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                      ],
                      if (_isLoadingCatalog)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppTokens.spaceXl,
                          ),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      else if (_drafts.isEmpty)
                        _buildEmptyDraftPreviewCard(textTheme)
                      else
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: List<Widget>.generate(
                            _drafts.length,
                            (int index) => Padding(
                              padding: EdgeInsets.only(
                                bottom: index == _drafts.length - 1
                                    ? 0
                                    : AppTokens.spaceSm,
                              ),
                              child: _DraftCardTile(
                                index: index,
                                entry: _drafts[index],
                                onChooseChoice: () =>
                                    unawaited(_resolveChoice(index)),
                                onChangeItem: () =>
                                    unawaited(_changeItem(index)),
                                onEditQty: () => unawaited(_editQty(index)),
                                onCreateProduct: () =>
                                    unawaited(_createUnknownProduct(index)),
                                onRemove: () => _removeDraft(index),
                                onSaveAlias: () =>
                                    unawaited(_confirmSaveAlias(index)),
                                onSkipAlias: () => _skipAlias(index),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),
              // Bottom action bar: Cancel + Confirm.
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: _SheetActionButton(
                      key: const ValueKey<String>('voice_draft_cancel_btn'),
                      label: 'Cancel',
                      isPrimary: false,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    flex: 6,
                    child: _SheetActionButton(
                      key: const ValueKey<String>('voice_draft_confirm_btn'),
                      label: confirmable.length > 1
                          ? 'Confirm All (${confirmable.length})'
                          : confirmable.length == 1
                              ? 'Confirm Item'
                              : 'Confirm',
                      icon: Icons.check_rounded,
                      isPrimary: true,
                      onPressed: (confirmable.isEmpty || isListening)
                          ? null
                          : _confirmAllToCart,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrivacyBanner(TextTheme textTheme) {
    return Container(
      key: const ValueKey<String>('voice_online_privacy_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Text(
        _privacyNotice!,
        style: textTheme.bodySmall?.copyWith(color: AppColors.warning),
      ),
    );
  }

  Widget _buildStatusBanner(
    TextTheme textTheme,
    SpeechRecognizerService? service,
  ) {
    return Container(
      key: const ValueKey<String>('voice_status_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _statusMessage!,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.bodyText,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (service?.status == SpeechEngineState.permissionDenied) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: [
                if (!(service?.isPermissionPermanentlyDenied ?? false))
                  OutlinedButton.icon(
                    key: const ValueKey<String>('voice_retry_perm_btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.minTouchTarget),
                    ),
                    onPressed: () => unawaited(_toggleMic()),
                    icon: const Icon(Icons.mic_outlined, size: 18),
                    label: const Text('Allow Mic'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('voice_open_settings_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, AppTokens.minTouchTarget),
                  ),
                  onPressed: () => unawaited(service!.openMicSettings()),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Open Mic Settings'),
                ),
              ],
            ),
          ] else if (_statusMessage!.contains('language pack') ||
              _statusMessage!.contains('offline voice pack')) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey<String>('voice_retry_en_mic_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, AppTokens.minTouchTarget),
                  ),
                  onPressed: () =>
                      unawaited(_toggleMic(localeOverride: 'en_IN')),
                  icon: const Icon(Icons.mic_outlined, size: 18),
                  label: const Text('Try English Mic (en-IN)'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('voice_android_sheet_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, AppTokens.minTouchTarget),
                  ),
                  onPressed: () => unawaited(_useAndroidVoiceSheet()),
                  icon: const Icon(Icons.record_voice_over_outlined, size: 18),
                  label: const Text('Google Voice Input'),
                ),
              ],
            ),
          ] else if (service?.status == SpeechEngineState.error ||
              service?.status == SpeechEngineState.unavailable) ...[
            const SizedBox(height: AppTokens.spaceXs),
            OutlinedButton.icon(
              key: const ValueKey<String>('voice_android_sheet_btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, AppTokens.minTouchTarget),
              ),
              onPressed: () => unawaited(_useAndroidVoiceSheet()),
              icon: const Icon(Icons.record_voice_over_outlined, size: 18),
              label: const Text('Use Google Voice Sheet'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAutoSuggestBanner(TextTheme textTheme) {
    return Container(
      key: const ValueKey<String>('voice_alias_autosuggest_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You mapped "${_autoSuggestPrompt!.spokenTerm}" to '
            '${_autoSuggestPrompt!.product.name} twice. '
            'Save as permanent voice nickname?',
            style: textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Row(
            children: [
              TextButton(
                key: const ValueKey<String>(
                  'voice_alias_autosuggest_dismiss_btn',
                ),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => unawaited(_dismissAutoSuggest()),
                child: const Text('Not now'),
              ),
              const Spacer(),
              CounterButton(
                key: const ValueKey<String>(
                  'voice_alias_autosuggest_save_btn',
                ),
                label: 'Save Nickname',
                variant: CounterButtonVariant.primary,
                onPressed: () => unawaited(_acceptAutoSuggest()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSpeakHero({
    required TextTheme textTheme,
    required bool isListening,
    required bool isBusy,
    required String partialTranscript,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceSm),
      child: Column(
        children: [
          GestureDetector(
            key: const ValueKey<String>('voice_mic_btn'),
            onTap: isBusy ? null : () => unawaited(_toggleMic()),
            child: Semantics(
              button: true,
              label: isListening ? 'Stop listening' : 'Tap to speak',
              child: AnimatedScale(
                scale: isListening ? 1.05 : 1.0,
                duration: AppTokens.motionMedium,
                curve: Curves.easeOutCubic,
                child: SizedBox(
                  width: 164,
                  height: 164,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedContainer(
                        duration: AppTokens.motionMedium,
                        width: isListening ? 164 : 156,
                        height: isListening ? 164 : 156,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isListening
                              ? AppColors.dangerSoft
                              : const Color(0xFFF1F6EB),
                        ),
                      ),
                      AnimatedContainer(
                        duration: AppTokens.motionMedium,
                        width: isListening ? 132 : 126,
                        height: isListening ? 132 : 126,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isListening
                              ? const Color(0xFFFECACA)
                              : const Color(0xFFDCE9CE),
                        ),
                      ),
                      AnimatedContainer(
                        duration: AppTokens.motionMedium,
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: isListening
                                ? const <Color>[
                                    Color(0xFFB91C1C),
                                    Color(0xFF991B1B),
                                  ]
                                : const <Color>[
                                    Color(0xFF4C7740),
                                    Color(0xFF2E5132),
                                  ],
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: (isListening
                                      ? AppColors.danger
                                      : AppColors.primary)
                                  .withValues(alpha: 0.22),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Center(
                          child: isBusy
                              ? const SizedBox(
                                  width: 30,
                                  height: 30,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: AppColors.textOnAccent,
                                  ),
                                )
                              : Icon(
                                  isListening
                                      ? Icons.stop_rounded
                                      : Icons.mic_none_rounded,
                                  size: 46,
                                  color: AppColors.textOnAccent,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            isListening
                ? 'Listening…'
                : isBusy
                    ? 'Preparing mic…'
                    : 'Tap to Speak',
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 21,
              color: isListening ? AppColors.danger : AppColors.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isListening && partialTranscript.isNotEmpty
                ? '"$partialTranscript"'
                : 'Say items like "2 rice, 1 oil, 5 sugar"',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 13.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactSpeakStrip({
    required TextTheme textTheme,
    required bool isListening,
    required bool isBusy,
    required String partialTranscript,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm + 2,
      ),
      decoration: BoxDecoration(
        color: isListening ? AppColors.dangerSoft : AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(
          color: isListening ? AppColors.dangerBorder : AppColors.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          GestureDetector(
            key: const ValueKey<String>('voice_mic_btn'),
            onTap: isBusy ? null : () => unawaited(_toggleMic()),
            child: Container(
              width: AppTokens.minTouchTarget,
              height: AppTokens.minTouchTarget,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isListening ? AppColors.danger : AppColors.primary,
              ),
              child: isBusy
                  ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.textOnAccent,
                        ),
                      ),
                    )
                  : Icon(
                      isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                      color: AppColors.textOnAccent,
                      size: 24,
                    ),
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isListening ? 'Listening… Tap to stop' : 'Tap mic to speak again',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isListening ? AppColors.danger : AppColors.primary,
                  ),
                ),
                Text(
                  partialTranscript.isNotEmpty
                      ? '"$partialTranscript"'
                      : _transcriptController.text.trim().isNotEmpty
                          ? '"${_transcriptController.text.trim()}"'
                          : 'Switch to Type / Edit to refine text',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeInputRow({
    required bool isListening,
    required bool isBusy,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey<String>('voice_transcript_input'),
            controller: _transcriptController,
            maxLines: 3,
            minLines: 2,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.surface,
              hintText: 'Type or edit phrase (e.g. "20 rupaye ki cheeni")',
              contentPadding: const EdgeInsets.all(AppTokens.spaceMd),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                borderSide: const BorderSide(color: AppColors.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                borderSide: const BorderSide(
                  color: AppColors.secondary,
                  width: 1.8,
                ),
              ),
            ),
            onSubmitted: _parseTranscript,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              CounterButton(
                key: const ValueKey<String>('voice_mic_btn'),
                label: isListening ? 'Stop' : 'Speak',
                icon: isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                variant: isListening
                    ? CounterButtonVariant.danger
                    : CounterButtonVariant.secondary,
                isLoading: isBusy,
                onPressed: () => unawaited(_toggleMic()),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('voice_parse_btn'),
                  label: 'Parse Items',
                  icon: Icons.auto_awesome_outlined,
                  variant: CounterButtonVariant.primary,
                  onPressed: () => _parseTranscript(_transcriptController.text),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDraftPreviewCard(TextTheme textTheme) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFE5EDD9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.receipt_long_outlined,
              size: 24,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Draft Preview',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Your spoken items will appear here before adding to the bill.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _resolveChoice(int index) async {
    final entry = _drafts[index];
    final choice = entry.pendingChoice;
    if (choice == null) return;

    final selected = await showVoiceChoicePicker(context, choice);
    if (!mounted || selected == null) return;

    final updated = List<_StagedDraftEntry>.from(_drafts);
    updated[index] = entry.copyWith(
      resolvedProduct: selected.candidate.product,
      qty: selected.qty,
      isBudgetLocked: selected.isBudgetLocked,
      lockedBudgetPaise: selected.lockedBudgetPaise,
      pendingChoice: null,
      ambiguous: null,
    );
    setState(() {
      _drafts = updated;
    });
  }

  Future<void> _changeItem(int index) async {
    final entry = _drafts[index];
    final selected = await showProductSearchSheet(context);
    if (!mounted || selected == null) return;

    final productUnit = ProductUnit.fromDbValue(selected.unit);
    var resolvedQty = entry.qty;
    var nextBudgetLocked = entry.isBudgetLocked;
    var nextBudgetPaise = entry.lockedBudgetPaise;

    if (nextBudgetLocked &&
        nextBudgetPaise != null &&
        nextBudgetPaise > 0 &&
        productUnit != ProductUnit.piece &&
        selected.pricePaise > 0) {
      resolvedQty = computeBudgetLine(
        budgetPaise: nextBudgetPaise,
        pricePaise: selected.pricePaise,
        unit: productUnit,
      ).qty;
    } else if (entry.quantityExpression != null) {
      resolvedQty = entry.quantityExpression!.resolveForProductUnit(productUnit);
      nextBudgetLocked = false;
      nextBudgetPaise = null;
    } else if (resolvedQty == null || resolvedQty <= 0) {
      resolvedQty = CartNotifier.defaultScanQtyForUnit(productUnit);
      nextBudgetLocked = false;
      nextBudgetPaise = null;
    }

    final spoken = entry.spokenProductTerm?.trim() ?? '';
    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final shouldOfferAlias = spoken.isNotEmpty &&
        spoken.toLowerCase() != selected.name.trim().toLowerCase();

    final updated = List<_StagedDraftEntry>.from(_drafts);
    updated[index] = entry.copyWith(
      resolvedProduct: selected,
      qty: resolvedQty,
      isBudgetLocked: nextBudgetLocked,
      lockedBudgetPaise: nextBudgetPaise,
      pendingChoice: null,
      ambiguous: null,
      pendingAliasOffer: shouldOfferAlias
          ? (spokenTerm: spoken, product: selected, language: shopLang)
          : null,
    );
    setState(() {
      _drafts = updated;
    });

    if (shouldOfferAlias) {
      final outcome =
          await ref.read(aliasRepositoryProvider).recordManualCorrection(
                spokenTerm: spoken,
                product: selected,
                language: shopLang,
              );
      if (mounted && outcome != null && outcome.shouldPromptAutoSuggest) {
        setState(() {
          _autoSuggestPrompt = (
            spokenTerm: spoken,
            product: selected,
            language: shopLang,
          );
        });
      }
    }
  }

  Future<void> _acceptAutoSuggest() async {
    final prompt = _autoSuggestPrompt;
    if (prompt == null) return;
    await ref.read(aliasRepositoryProvider).saveAutoSuggestedAlias(
          spokenTerm: prompt.spokenTerm,
          productId: prompt.product.id,
          language: prompt.language,
        );
    if (!mounted) return;
    setState(() {
      _autoSuggestPrompt = null;
      _statusMessage =
          'Saved "${prompt.spokenTerm}" as nickname for ${prompt.product.name}.';
    });
    await _loadCandidatesAndParse();
  }

  Future<void> _dismissAutoSuggest() async {
    final prompt = _autoSuggestPrompt;
    if (prompt == null) return;
    await ref.read(aliasRepositoryProvider).dismissAutoSuggest(
          spokenTerm: prompt.spokenTerm,
          productId: prompt.product.id,
        );
    if (!mounted) return;
    setState(() {
      _autoSuggestPrompt = null;
    });
  }

  Future<void> _editQty(int index) async {
    final entry = _drafts[index];
    final product = entry.resolvedProduct;
    if (product == null) return;

    final unit = ProductUnit.fromDbValue(product.unit);
    final controller = TextEditingController(
      text: entry.qty == null
          ? ''
          : (unit == ProductUnit.piece
              ? '${entry.qty}'
              : (entry.qty! / 1000).toString()),
    );

    final nextQty = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) {
        String? dialogError;
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setDialogState) {
            return AlertDialog(
              title: Text('Edit Quantity — ${product.name}'),
              content: TextField(
                key: const ValueKey<String>('voice_edit_qty_input'),
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText:
                      unit == ProductUnit.piece ? 'Pieces' : 'Quantity (${unit.shortLabel})',
                  errorText: dialogError,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  key: const ValueKey<String>('voice_edit_qty_save_btn'),
                  onPressed: () {
                    final parsed = QuantityFormatter.parseToBaseUnit(
                      controller.text,
                      unit: unit,
                    );
                    if (parsed == null || parsed <= 0) {
                      setDialogState(() {
                        dialogError = 'Enter a valid quantity above 0.';
                      });
                      return;
                    }
                    Navigator.of(dialogContext).pop(parsed);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();

    if (!mounted || nextQty == null) return;
    final updated = List<_StagedDraftEntry>.from(_drafts);
    updated[index] = entry.copyWith(
      qty: nextQty,
      isBudgetLocked: false,
      lockedBudgetPaise: null,
      ambiguous: null,
    );
    setState(() {
      _drafts = updated;
    });
  }

  Future<void> _createUnknownProduct(int index) async {
    final entry = _drafts[index];
    final spoken = entry.spokenProductTerm?.trim() ?? entry.rawSegment;
    await AppRouter.goToProductForm(
      context,
      args: ProductFormArgs(prefilledName: spoken),
    );
    if (!mounted) return;
    await _loadCandidatesAndParse();
  }

  Future<void> _confirmSaveAlias(int index) async {
    final offer = _drafts[index].pendingAliasOffer;
    if (offer == null) return;

    try {
      await ref.read(productRepositoryProvider).addAlias(
            productId: offer.product.id,
            alias: offer.spokenTerm,
            language: offer.language,
          );
      if (!mounted) return;
      final updated = List<_StagedDraftEntry>.from(_drafts);
      updated[index] = updated[index].copyWith(pendingAliasOffer: null);
      setState(() {
        _drafts = updated;
        _statusMessage =
            'Saved "${offer.spokenTerm}" as nickname for ${offer.product.name}.';
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = error.message;
      });
    }
  }

  void _skipAlias(int index) {
    final updated = List<_StagedDraftEntry>.from(_drafts);
    updated[index] = updated[index].copyWith(pendingAliasOffer: null);
    setState(() {
      _drafts = updated;
    });
  }

  void _removeDraft(int index) {
    final updated = List<_StagedDraftEntry>.from(_drafts)..removeAt(index);
    setState(() {
      _drafts = updated;
    });
  }

  void _confirmAllToCart() {
    final cartNotifier = ref.read(cartProvider.notifier);
    final spokenLines = <CounterTtsLineItem>[];
    for (final entry in _drafts) {
      if (!entry.isConfirmable) continue;
      final product = entry.resolvedProduct!;
      final qty = entry.qty!;
      final unit = ProductUnit.fromDbValue(product.unit);
      final lockedPaise =
          entry.isBudgetLocked ? entry.lockedBudgetPaise : null;
      cartNotifier.addManualProduct(
        product,
        qty: qty,
        lockedBudgetPaise: lockedPaise,
      );
      spokenLines.add(
        CounterTtsLineItem(
          name: product.name,
          qty: qty,
          unit: unit,
          totalPaise: lockedPaise ?? lineTotalPaise(product.pricePaise, qty, unit),
        ),
      );
    }
    if (spokenLines.isNotEmpty) {
      final updatedTotalPaise = ref.read(cartProvider).totalPaise;
      unawaited(
        ref.read(bargeInVoiceCoordinatorProvider).enqueueConfirmedLines(
              lines: spokenLines,
              cartTotalPaise: updatedTotalPaise,
            ),
      );
    }
    Navigator.of(context).pop(spokenLines.isNotEmpty);
  }
}

class _DraftCardTile extends StatelessWidget {
  const _DraftCardTile({
    required this.index,
    required this.entry,
    required this.onChooseChoice,
    required this.onChangeItem,
    required this.onEditQty,
    required this.onCreateProduct,
    required this.onRemove,
    required this.onSaveAlias,
    required this.onSkipAlias,
  });

  final int index;
  final _StagedDraftEntry entry;
  final VoidCallback onChooseChoice;
  final VoidCallback onChangeItem;
  final VoidCallback onEditQty;
  final VoidCallback onCreateProduct;
  final VoidCallback onRemove;
  final VoidCallback onSaveAlias;
  final VoidCallback onSkipAlias;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final product = entry.resolvedProduct;
    final unit =
        product == null ? null : ProductUnit.fromDbValue(product.unit);

    int? totalPaise;
    if (product != null && unit != null && entry.qty != null) {
      totalPaise = entry.isBudgetLocked && entry.lockedBudgetPaise != null
          ? entry.lockedBudgetPaise!
          : lineTotalPaise(product.pricePaise, entry.qty!, unit);
    }

    final isAmbiguous = entry.ambiguous != null;
    final isChoice = entry.pendingChoice != null;

    return Container(
      key: ValueKey<String>('voice_draft_card_$index'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: (isAmbiguous || isChoice)
            ? AppColors.warningSoft
            : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: (isAmbiguous || isChoice)
              ? AppColors.warningBorder
              : AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product?.name ?? '"${entry.rawSegment}"',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    if (product != null && unit != null && entry.qty != null)
                      Text(
                        '${QuantityFormatter.format(entry.qty!, unit)}'
                        '${entry.isBudgetLocked ? ' • ₹ Budget Lock' : ''}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      )
                    else if (isChoice)
                      Text(
                        '${entry.pendingChoice!.matches.length} items match "${entry.pendingChoice!.spokenProductTerm}".',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      )
                    else if (isAmbiguous)
                      Text(
                        entry.ambiguous!.promptMessage,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                  ],
                ),
              ),
              if (totalPaise != null) ...[
                const SizedBox(width: AppTokens.spaceSm),
                Text(
                  PaiseFormatter.format(totalPaise),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ],
              IconButton(
                key: ValueKey<String>('voice_card_remove_btn_$index'),
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                tooltip: 'Remove draft line',
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: [
              if (isChoice)
                CounterButton(
                  key: ValueKey<String>('voice_card_choose_btn_$index'),
                  label: 'Choose Product',
                  variant: CounterButtonVariant.warning,
                  onPressed: onChooseChoice,
                ),
              if (isAmbiguous &&
                  entry.ambiguous!.reason ==
                      VoiceAmbiguityReason.unknownProduct)
                CounterButton(
                  key: ValueKey<String>('voice_card_create_product_btn_$index'),
                  label: 'Create Product',
                  icon: Icons.add_box_outlined,
                  variant: CounterButtonVariant.warning,
                  onPressed: onCreateProduct,
                ),
              CounterButton(
                key: ValueKey<String>('voice_card_change_item_btn_$index'),
                label: 'Change Item',
                variant: CounterButtonVariant.secondary,
                onPressed: onChangeItem,
              ),
              if (product != null)
                CounterButton(
                  key: ValueKey<String>('voice_card_edit_qty_btn_$index'),
                  label: 'Edit Qty',
                  variant: CounterButtonVariant.secondary,
                  onPressed: onEditQty,
                ),
            ],
          ),
          if (entry.pendingAliasOffer != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              key: ValueKey<String>('voice_u1_alias_offer_$index'),
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Save "${entry.pendingAliasOffer!.spokenTerm}" as nickname for ${entry.pendingAliasOffer!.product.name}?',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  Wrap(
                    spacing: AppTokens.spaceSm,
                    runSpacing: AppTokens.spaceXs,
                    children: [
                      CounterButton(
                        key: ValueKey<String>('voice_u1_save_alias_btn_$index'),
                        label: 'Save Nickname',
                        variant: CounterButtonVariant.primary,
                        onPressed: onSaveAlias,
                      ),
                      CounterButton(
                        key: ValueKey<String>('voice_u1_skip_alias_btn_$index'),
                        label: 'Skip',
                        variant: CounterButtonVariant.secondary,
                        onPressed: onSkipAlias,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VoiceModeToggle extends StatelessWidget {
  const _VoiceModeToggle({
    required this.isTypingMode,
    required this.onSelectSpeak,
    required this.onSelectType,
  });

  final bool isTypingMode;
  final VoidCallback onSelectSpeak;
  final VoidCallback onSelectType;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppTokens.minTouchTarget,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModePillSegment(
              key: const ValueKey<String>('voice_mode_speak_btn'),
              icon: Icons.mic_none_rounded,
              label: 'Speak',
              selected: !isTypingMode,
              onTap: onSelectSpeak,
            ),
          ),
          Expanded(
            child: _ModePillSegment(
              key: const ValueKey<String>('voice_mode_type_btn'),
              icon: Icons.edit_outlined,
              label: 'Type / Edit',
              selected: isTypingMode,
              onTap: onSelectType,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModePillSegment extends StatelessWidget {
  const _ModePillSegment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: AnimatedContainer(
          duration: AppTokens.motionFast,
          curve: Curves.easeOut,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? AppColors.textOnAccent : AppColors.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                        color: selected
                            ? AppColors.textOnAccent
                            : AppColors.primary,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceHintCardsRow extends StatelessWidget {
  const _VoiceHintCardsRow();

  @override
  Widget build(BuildContext context) {
    return const IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _HintCard(
              icon: Icon(
                Icons.shopping_cart_outlined,
                size: 22,
                color: AppColors.primary,
              ),
              title: 'List items',
              subtitle: 'e.g. 2 rice, 1 oil',
            ),
          ),
          SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: _HintCard(
              icon: Icon(
                Icons.qr_code_scanner_rounded,
                size: 22,
                color: AppColors.primary,
              ),
              title: 'Use names',
              subtitle: 'e.g. basmati rice',
            ),
          ),
          SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: _HintCard(
              icon: Text(
                'अA',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: AppColors.primary,
                ),
              ),
              title: 'Speak in Hindi\nor English',
            ),
          ),
        ],
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  const _HintCard({
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final Widget icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceMd,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          icon,
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: AppColors.primary,
              height: 1.2,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SheetActionButton extends StatelessWidget {
  const _SheetActionButton({
    required this.label,
    required this.isPrimary,
    required this.onPressed,
    this.icon,
    super.key,
  });

  final String label;
  final bool isPrimary;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    if (!isPrimary) {
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
    }

    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 50),
        elevation: 0,
        backgroundColor: AppColors.primary,
        disabledBackgroundColor: const Color(0xFFA7B1A4),
        foregroundColor: AppColors.textOnAccent,
        disabledForegroundColor: AppColors.textOnAccent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 19,
              color: enabled
                  ? AppColors.textOnAccent
                  : AppColors.textOnAccent.withValues(alpha: 0.92),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
