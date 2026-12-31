// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/voice_draft_sheet.dart';
import 'package:billbench/services/voice/barge_in_voice_coordinator.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _StagedVadItem {
  const _StagedVadItem({
    required this.id,
    required this.rawSegment,
    required this.result,
  });

  final int id;
  final String rawSegment;
  final VoiceSegmentResult result;

  bool get isConfirmable => result is VoiceParsedSegment;
}

/// Push-once hands-free continuous voice billing bar powered by
/// [VadStreamController] (`Phase 136`, `V2`).
///
/// Enforces explicit user confirmation before inserting any parsed draft lines
/// into [CartNotifier], keeping `0` audio files persisted to disk.
class ContinuousVoiceBar extends ConsumerStatefulWidget {
  const ContinuousVoiceBar({
    this.controller,
    this.onCloseRequested,
    super.key,
  });

  /// Optional test seam overriding [vadStreamControllerProvider].
  final VadStreamController? controller;
  final VoidCallback? onCloseRequested;

  @override
  ConsumerState<ContinuousVoiceBar> createState() =>
      _ContinuousVoiceBarState();
}

class _ContinuousVoiceBarState extends ConsumerState<ContinuousVoiceBar>
    with WidgetsBindingObserver {
  final List<_StagedVadItem> _stagedItems = <_StagedVadItem>[];
  List<VoiceProductCandidate> _candidates = const <VoiceProductCandidate>[];
  VadStreamController? _boundController;
  BargeInVoiceCoordinator? _bargeInCoordinator;
  StreamSubscription<VadSpeechSegment>? _segmentSub;
  int _nextDraftId = 1;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadCatalogCandidates());
  }

  void _bindController() {
    final VadStreamController target =
        widget.controller ?? ref.read(vadStreamControllerProvider);
    final coordinator = ref.read(bargeInVoiceCoordinatorProvider);
    if (!identical(_bargeInCoordinator, coordinator)) {
      _bargeInCoordinator?.attachVadController(null);
      _bargeInCoordinator = coordinator;
    }
    if (!identical(_boundController, target)) {
      _detachController();
      _boundController = target;
      _bargeInCoordinator = coordinator;
      target.addListener(_onControllerChanged);
      _segmentSub = target.segmentStream.listen(_onSpeechSegmentCompleted);
    }
    coordinator.attachVadController(target);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindController();
  }

  @override
  void didUpdateWidget(covariant ContinuousVoiceBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindController();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _boundController;
    if (controller != null) {
      unawaited(controller.handleLifecycleState(state));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detachController();
    super.dispose();
  }

  void _detachController() {
    _segmentSub?.cancel();
    _segmentSub = null;
    _bargeInCoordinator?.attachVadController(null);
    _boundController?.removeListener(_onControllerChanged);
    _boundController = null;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _loadCatalogCandidates() async {
    final repo = ref.read(productRepositoryProvider);
    final products = await repo.listActiveProducts();
    final aliases = await repo.listAllAliases();
    final aliasMap = <int, List<String>>{};
    for (final a in aliases) {
      aliasMap.putIfAbsent(a.productId, () => <String>[]).add(a.alias);
    }
    if (!mounted) return;
    setState(() {
      _candidates = <VoiceProductCandidate>[
        for (final p in products)
          VoiceProductCandidate(
            product: p,
            aliases: aliasMap[p.id] ?? const <String>[],
          ),
      ];
    });
  }

  Future<void> _onSpeechSegmentCompleted(VadSpeechSegment segment) async {
    final text = segment.transcript.trim();
    if (text.isEmpty || !mounted) return;
    if (_candidates.isEmpty) {
      await _loadCatalogCandidates();
      if (!mounted) return;
    }

    final parsedItems = VoiceBatchSplitter.split(
      text,
      candidates: _candidates,
    );
    setState(() {
      for (final draft in parsedItems) {
        _stagedItems.add(
          _StagedVadItem(
            id: _nextDraftId++,
            rawSegment: draft.rawSegment,
            result: draft.result,
          ),
        );
      }
      _statusMessage =
          'Heard burst #${segment.segmentIndex}: "${segment.transcript}"';
    });
  }

  Future<void> _toggleSession() async {
    final controller = _boundController;
    if (controller == null) return;
    if (controller.isSessionActive) {
      await controller.stopSession();
    } else {
      unawaited(_loadCatalogCandidates());
      final started = await controller.startSession();
      if (started && mounted) {
        unawaited(controller.refreshAudioTelemetry());
      }
    }
  }

  Future<void> _togglePause() async {
    final controller = _boundController;
    if (controller == null) return;
    if (controller.phase == VadSessionPhase.paused) {
      controller.resumeSession();
    } else {
      await controller.pauseSession();
    }
  }

  void _confirmSingle(_StagedVadItem item) {
    final res = item.result;
    if (res is! VoiceParsedSegment) return;
    final product = res.candidate.product;
    final unit = ProductUnit.fromDbValue(product.unit);
    final lockedPaise = res.isBudgetLocked ? res.lockedBudgetPaise : null;

    ref.read(cartProvider.notifier).addManualProduct(
          product,
          qty: res.qty,
          lockedBudgetPaise: lockedPaise,
        );

    final updatedTotalPaise = ref.read(cartProvider).totalPaise;
    unawaited(
      ref.read(bargeInVoiceCoordinatorProvider).enqueueConfirmedLines(
        lines: <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: product.name,
            qty: res.qty,
            unit: unit,
            totalPaise:
                lockedPaise ?? lineTotalPaise(product.pricePaise, res.qty, unit),
          ),
        ],
        cartTotalPaise: updatedTotalPaise,
      ),
    );

    setState(() {
      _stagedItems.removeWhere((e) => e.id == item.id);
      _statusMessage = 'Added ${product.name} to cart.';
    });
  }

  void _confirmAll() {
    final confirmable =
        _stagedItems.where((e) => e.isConfirmable).toList(growable: false);
    if (confirmable.isEmpty) return;

    final cartNotifier = ref.read(cartProvider.notifier);
    final spoken = <CounterTtsLineItem>[];
    for (final item in confirmable) {
      final res = item.result as VoiceParsedSegment;
      final product = res.candidate.product;
      final unit = ProductUnit.fromDbValue(product.unit);
      final lockedPaise = res.isBudgetLocked ? res.lockedBudgetPaise : null;
      cartNotifier.addManualProduct(
        product,
        qty: res.qty,
        lockedBudgetPaise: lockedPaise,
      );
      spoken.add(
        CounterTtsLineItem(
          name: product.name,
          qty: res.qty,
          unit: unit,
          totalPaise:
              lockedPaise ?? lineTotalPaise(product.pricePaise, res.qty, unit),
        ),
      );
    }

    final updatedTotalPaise = ref.read(cartProvider).totalPaise;
    unawaited(
      ref.read(bargeInVoiceCoordinatorProvider).enqueueConfirmedLines(
            lines: spoken,
            cartTotalPaise: updatedTotalPaise,
          ),
    );

    final confirmedIds = confirmable.map((e) => e.id).toSet();
    setState(() {
      _stagedItems.removeWhere((e) => confirmedIds.contains(e.id));
      _statusMessage = 'Added ${spoken.length} voice item(s) to cart.';
    });
  }

  Future<void> _reviewItem(_StagedVadItem item) async {
    final controller = _boundController;
    if (controller != null &&
        (controller.isSessionActive ||
            controller.phase == VadSessionPhase.initializing)) {
      await controller.stopSession();
    }
    if (!mounted) return;
    final confirmed = await showVoiceDraftSheet(
      context,
      initialTranscript: item.rawSegment,
    );
    if (!mounted || !confirmed) return;
    setState(() {
      _stagedItems.removeWhere((e) => e.id == item.id);
    });
  }

  Future<void> _openPushToTalkSheet() async {
    final controller = _boundController;
    if (controller != null &&
        (controller.isSessionActive ||
            controller.phase == VadSessionPhase.initializing)) {
      await controller.stopSession();
    }
    if (!mounted) return;
    await showVoiceDraftSheet(context);
  }

  void _dismissItem(int id) {
    setState(() {
      _stagedItems.removeWhere((e) => e.id == id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _boundController;
    final phase = controller?.phase ?? VadSessionPhase.idle;
    final isActive = phase.isActive;
    final rmsNormalized = ((controller?.currentRms ?? 0.0) / 0.25).clamp(0.0, 1.0);
    final confirmableCount =
        _stagedItems.where((e) => e.isConfirmable).length;

    return ConstrainedBox(
      key: const ValueKey<String>('continuous_voice_bar'),
      constraints: const BoxConstraints(maxHeight: 240),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          color: AppColors.surfaceMuted,
          border: Border(
            bottom: BorderSide(
              color: AppColors.border,
              width: AppTokens.borderWidth,
            ),
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    phase == VadSessionPhase.speech
                        ? Icons.graphic_eq
                        : Icons.mic_none_outlined,
                    color: phase == VadSessionPhase.speech
                        ? AppColors.primary
                        : AppColors.textSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: AppTokens.spaceXs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Hands-Free VAD • ${phase.label}',
                          key: const ValueKey<String>('vad_phase_label'),
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (controller != null &&
                            (controller.segments.isNotEmpty ||
                                controller.audioTelemetry != null))
                          Text(
                            _formatSubtitle(controller),
                            key: const ValueKey<String>('vad_telemetry_label'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.onCloseRequested != null)
                    IconButton(
                      key: const ValueKey<String>('continuous_voice_close_btn'),
                      tooltip: 'Hide hands-free bar',
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.minTouchTarget,
                        minHeight: AppTokens.minTouchTarget,
                      ),
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        unawaited(controller?.stopSession());
                        widget.onCloseRequested!();
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                child: LinearProgressIndicator(
                  key: const ValueKey<String>('vad_rms_meter'),
                  value: isActive ? rmsNormalized : 0.0,
                  minHeight: 6,
                  backgroundColor: AppColors.borderSubtle,
                  color: phase == VadSessionPhase.speech
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  CounterButton(
                    key: const ValueKey<String>('continuous_voice_toggle_btn'),
                    label: isActive ? 'Stop Session' : 'Start Hands-Free',
                    icon: isActive
                        ? Icons.stop_circle_outlined
                        : Icons.record_voice_over_outlined,
                    variant: isActive
                        ? CounterButtonVariant.danger
                        : CounterButtonVariant.primary,
                    isLoading: phase == VadSessionPhase.initializing,
                    onPressed: () => unawaited(_toggleSession()),
                  ),
                  if (isActive)
                    OutlinedButton.icon(
                      key:
                          const ValueKey<String>('continuous_voice_pause_btn'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, AppTokens.minTouchTarget),
                      ),
                      onPressed: () => unawaited(_togglePause()),
                      icon: Icon(
                        phase == VadSessionPhase.paused
                            ? Icons.play_arrow
                            : Icons.pause,
                      ),
                      label: Text(
                        phase == VadSessionPhase.paused ? 'Resume' : 'Pause',
                      ),
                    ),
                  if (confirmableCount > 0)
                    FilledButton.icon(
                      key: const ValueKey<String>('vad_confirm_all_btn'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, AppTokens.minTouchTarget),
                      ),
                      onPressed: _confirmAll,
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text('Confirm All ($confirmableCount)'),
                    ),
                ],
              ),
              if (controller?.errorMessage != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  controller!.errorMessage!,
                  key: const ValueKey<String>('vad_error_message'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    if (phase == VadSessionPhase.permissionDenied &&
                        controller.isPermissionPermanentlyDenied)
                      OutlinedButton.icon(
                        key: const ValueKey<String>('vad_open_settings_btn'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppTokens.minTouchTarget),
                        ),
                        onPressed: () =>
                            unawaited(controller.openMicSettings()),
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('Open Settings'),
                      )
                    else if (phase == VadSessionPhase.permissionDenied)
                      OutlinedButton.icon(
                        key: const ValueKey<String>('vad_retry_perm_btn'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppTokens.minTouchTarget),
                        ),
                        onPressed: () => unawaited(_toggleSession()),
                        icon: const Icon(Icons.mic_outlined),
                        label: const Text('Grant Mic'),
                      ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('vad_open_ptt_mic_btn'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, AppTokens.minTouchTarget),
                      ),
                      onPressed: () => unawaited(_openPushToTalkSheet()),
                      icon: const Icon(Icons.mic_none_outlined),
                      label: const Text('Use Push-to-Talk Mic'),
                    ),
                  ],
                ),
              ] else if (isActive && !(controller?.isDecoderPrepared ?? true)) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      'Live RAM mic active; offline Sherpa voice pack not installed yet (Phase 152).',
                      key: const ValueKey<String>('vad_decoder_missing_note'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('vad_open_ptt_mic_btn'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, AppTokens.minTouchTarget),
                      ),
                      onPressed: () => unawaited(_openPushToTalkSheet()),
                      icon: const Icon(Icons.mic_none_outlined),
                      label: const Text('Use Push-to-Talk Mic'),
                    ),
                  ],
                ),
              ] else if ((controller?.partialTranscript ?? '').isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  'Hearing: "${controller!.partialTranscript}"',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ] else if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: AppTokens.spaceXs),
                Text(
                  _statusMessage!,
                  key: const ValueKey<String>('vad_status_message'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              if (_stagedItems.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                for (var i = 0; i < _stagedItems.length; i++) ...<Widget>[
                  _VadDraftTile(
                    item: _stagedItems[i],
                    onConfirm: () => _confirmSingle(_stagedItems[i]),
                    onReview: () => unawaited(_reviewItem(_stagedItems[i])),
                    onDismiss: () => _dismissItem(_stagedItems[i].id),
                  ),
                  if (i + 1 < _stagedItems.length)
                    const SizedBox(height: AppTokens.spaceXs),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatSubtitle(VadStreamController controller) {
    final parts = <String>[];
    if (controller.segments.isNotEmpty) {
      parts.add('${controller.segments.length} burst(s) in RAM');
    }
    final t = controller.audioTelemetry;
    if (t != null) {
      final khz = (t.sampleRate / 1000).toStringAsFixed(0);
      parts.add('${khz}kHz • ${t.framesEmitted} frames');
      if (t.overrunCount > 0) {
        parts.add('${t.overrunCount} overruns');
      }
    }
    return parts.join(' • ');
  }
}

class _VadDraftTile extends StatelessWidget {
  const _VadDraftTile({
    required this.item,
    required this.onConfirm,
    required this.onReview,
    required this.onDismiss,
  });

  final _StagedVadItem item;
  final VoidCallback onConfirm;
  final VoidCallback onReview;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = item.result;

    String title;
    String subtitle;
    final bool isMatch = result is VoiceParsedSegment;
    if (result is VoiceParsedSegment) {
      final product = result.candidate.product;
      final unit = ProductUnit.fromDbValue(product.unit);
      final totalPaise = result.isBudgetLocked
          ? (result.lockedBudgetPaise ?? 0)
          : lineTotalPaise(product.pricePaise, result.qty, unit);
      title =
          '${product.name} • ${QuantityFormatter.format(result.qty, unit)}';
      subtitle =
          '${PaiseFormatter.format(totalPaise)} • "${item.rawSegment}"';
    } else if (result is VoiceChoiceSegment) {
      title = 'Multiple matches for "${result.spokenProductTerm}"';
      subtitle = 'Tap Review to pick the exact product';
    } else {
      final amb = result as AmbiguousVoiceSegment;
      title = 'Needs review: "${item.rawSegment}"';
      subtitle = amb.promptMessage;
    }

    return Container(
      key: ValueKey<String>('vad_staged_item_${item.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: isMatch ? AppColors.primaryBorder : AppColors.warningBorder,
        ),
      ),
      child: Wrap(
        spacing: AppTokens.spaceXs,
        runSpacing: AppTokens.spaceXs,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 160, maxWidth: 260),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (isMatch)
                FilledButton.tonal(
                  key: ValueKey<String>('vad_confirm_line_${item.id}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      AppTokens.minTouchTarget,
                      AppTokens.minTouchTarget,
                    ),
                  ),
                  onPressed: onConfirm,
                  child: const Text('Add'),
                )
              else
                OutlinedButton(
                  key: ValueKey<String>('vad_review_line_${item.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      AppTokens.minTouchTarget,
                      AppTokens.minTouchTarget,
                    ),
                  ),
                  onPressed: onReview,
                  child: const Text('Review'),
                ),
              IconButton(
                key: ValueKey<String>('vad_dismiss_line_${item.id}'),
                tooltip: 'Dismiss draft',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
