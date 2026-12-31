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
        top: Radius.circular(AppTokens.radiusLg),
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
    }
    unawaited(_loadCandidatesAndParse());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextService = ref.watch(speechRecognizerServiceProvider);
    final coordinator = ref.read(bargeInVoiceCoordinatorProvider);
    if (!identical(_bargeInCoordinator, coordinator)) {
      _bargeInCoordinator?.attachSpeechService(null);
      _bargeInCoordinator = coordinator;
    }
    if (!identical(_speechService, nextService)) {
      _speechService?.removeListener(_onSpeechChanged);
      _speechService = nextService;
      _speechService?.addListener(_onSpeechChanged);
    }
    coordinator.attachSpeechService(nextService);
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
    _bargeInCoordinator?.attachSpeechService(null);
    _speechService?.removeListener(_onSpeechChanged);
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
    final service = _speechService;
    final isListening = service?.isListening ?? false;
    final confirmable =
        _drafts.where((_StagedDraftEntry d) => d.isConfirmable).toList();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      key: const ValueKey<String>('voice_draft_sheet'),
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.screenMargin,
            AppTokens.screenMargin,
            AppTokens.screenMargin + bottomInset,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Voice Draft Review',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('voice_draft_close_btn'),
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              if (_privacyNotice != null) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Container(
                  key: const ValueKey<String>('voice_online_privacy_banner'),
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Text(
                    _privacyNotice!,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Container(
                  key: const ValueKey<String>('voice_status_banner'),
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
                        _statusMessage!,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (service?.status ==
                          SpeechEngineState.permissionDenied) ...[
                        const SizedBox(height: AppTokens.spaceXs),
                        Wrap(
                          spacing: AppTokens.spaceSm,
                          runSpacing: AppTokens.spaceXs,
                          children: [
                            if (!(service?.isPermissionPermanentlyDenied ??
                                false))
                              OutlinedButton.icon(
                                key: const ValueKey<String>(
                                    'voice_retry_perm_btn'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize:
                                      const Size(0, AppTokens.minTouchTarget),
                                ),
                                onPressed: () => unawaited(_toggleMic()),
                                icon: const Icon(Icons.mic_outlined, size: 18),
                                label: const Text('Allow Mic'),
                              ),
                            OutlinedButton.icon(
                              key: const ValueKey<String>(
                                  'voice_open_settings_btn'),
                              style: OutlinedButton.styleFrom(
                                minimumSize:
                                    const Size(0, AppTokens.minTouchTarget),
                              ),
                              onPressed: () =>
                                  unawaited(service!.openMicSettings()),
                              icon: const Icon(Icons.settings_outlined,
                                  size: 18),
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
                              key: const ValueKey<String>(
                                  'voice_retry_en_mic_btn'),
                              style: OutlinedButton.styleFrom(
                                minimumSize:
                                    const Size(0, AppTokens.minTouchTarget),
                              ),
                              onPressed: () => unawaited(
                                _toggleMic(localeOverride: 'en_IN'),
                              ),
                              icon: const Icon(Icons.mic_outlined, size: 18),
                              label: const Text('Try English Mic (en-IN)'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey<String>(
                                  'voice_android_sheet_btn'),
                              style: OutlinedButton.styleFrom(
                                minimumSize:
                                    const Size(0, AppTokens.minTouchTarget),
                              ),
                              onPressed: () =>
                                  unawaited(_useAndroidVoiceSheet()),
                              icon: const Icon(Icons.record_voice_over_outlined,
                                  size: 18),
                              label: const Text('Google Voice Input'),
                            ),
                          ],
                        ),
                      ] else if (service?.status == SpeechEngineState.error ||
                          service?.status ==
                              SpeechEngineState.unavailable) ...[
                        const SizedBox(height: AppTokens.spaceXs),
                        OutlinedButton.icon(
                          key: const ValueKey<String>(
                              'voice_android_sheet_btn'),
                          style: OutlinedButton.styleFrom(
                            minimumSize:
                                const Size(0, AppTokens.minTouchTarget),
                          ),
                          onPressed: () => unawaited(_useAndroidVoiceSheet()),
                          icon: const Icon(Icons.record_voice_over_outlined,
                              size: 18),
                          label: const Text('Use Google Voice Sheet'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (_autoSuggestPrompt != null) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Container(
                  key: const ValueKey<String>('voice_alias_autosuggest_banner'),
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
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
                ),
              ],
              const SizedBox(height: AppTokens.spaceSm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('voice_transcript_input'),
                      controller: _transcriptController,
                      maxLines: 2,
                      minLines: 1,
                      decoration: const InputDecoration(
                        hintText: 'Speak or edit phrase (e.g. "20 rupaye ki cheeni")',
                      ),
                      onSubmitted: _parseTranscript,
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  CounterButton(
                    key: const ValueKey<String>('voice_mic_btn'),
                    label: isListening ? 'Stop' : 'Speak',
                    icon: isListening ? Icons.stop : Icons.mic_none_outlined,
                    variant: isListening
                        ? CounterButtonVariant.danger
                        : CounterButtonVariant.primary,
                    isLoading: service?.status ==
                            SpeechEngineState.initializing ||
                        service?.status == SpeechEngineState.processing,
                    onPressed: () => unawaited(_toggleMic()),
                  ),
                  const SizedBox(width: AppTokens.spaceXs),
                  CounterButton(
                    key: const ValueKey<String>('voice_parse_btn'),
                    label: 'Parse',
                    variant: CounterButtonVariant.secondary,
                    onPressed: () => _parseTranscript(_transcriptController.text),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),
              if (_isLoadingCatalog)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppTokens.spaceXl),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_drafts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppTokens.spaceLg,
                  ),
                  child: Center(
                    child: Text(
                      'Tap Speak or enter items to preview draft cards before adding to bill.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _drafts.length,
                    separatorBuilder: (BuildContext _, int _) =>
                        const SizedBox(height: AppTokens.spaceSm),
                    itemBuilder: (BuildContext context, int index) {
                      return _DraftCardTile(
                        index: index,
                        entry: _drafts[index],
                        onChooseChoice: () =>
                            unawaited(_resolveChoice(index)),
                        onChangeItem: () => unawaited(_changeItem(index)),
                        onEditQty: () => unawaited(_editQty(index)),
                        onCreateProduct: () =>
                            unawaited(_createUnknownProduct(index)),
                        onRemove: () => _removeDraft(index),
                        onSaveAlias: () => unawaited(_confirmSaveAlias(index)),
                        onSkipAlias: () => _skipAlias(index),
                      );
                    },
                  ),
                ),
              const SizedBox(height: AppTokens.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: CounterButton(
                      key: const ValueKey<String>('voice_draft_cancel_btn'),
                      label: 'Cancel',
                      variant: CounterButtonVariant.secondary,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    flex: 2,
                    child: CounterButton(
                      key: const ValueKey<String>('voice_draft_confirm_btn'),
                      label: confirmable.length > 1
                          ? 'Confirm All (${confirmable.length})'
                          : confirmable.length == 1
                              ? 'Confirm Item'
                              : 'Confirm',
                      icon: Icons.check,
                      variant: CounterButtonVariant.primary,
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
