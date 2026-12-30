// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:collection';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Half-duplex audio arbitration state between mic capture and TTS (`Phase 154`).
enum VoiceChannelPhase {
  idle('Ready'),
  speakingTts('Speaking Confirmation'),
  suppressedBySpeech('Mic Active (TTS Paused)'),
  holdingForMicStop('Holding Readouts'),
  coolingDown('Anti-Echo Guard'),
  disposed('Disposed');

  const VoiceChannelPhase(this.label);

  final String label;
}

/// Queue scheduling precedence ensuring confirmed totals speak ahead of hints.
enum ReadoutPriority {
  immediate(0),
  postConfirmation(1),
  guidedPrompt(2);

  const ReadoutPriority(this.rank);

  final int rank;
}

/// Configures whether continuous hands-free VAD blocks TTS only during active
/// speech bursts or across the entire non-idle VAD session.
enum BargeInSuppressionPolicy {
  /// Suppress TTS on push-to-talk capture and during active VAD speech onset + cooldown,
  /// allowing spoken confirmations between utterances in hands-free mode.
  speechOnsetAndPushToTalk,

  /// Suppress TTS whenever `VadStreamController.phase != idle` until stopped.
  anyOpenMicSession,
}

/// Queued TTS readout item awaiting half-duplex speaker release.
class QueuedTtsReadout {
  const QueuedTtsReadout({
    required this.sequenceId,
    required this.phrase,
    required this.language,
    required this.priority,
    required this.ignoreDisabled,
    required this.isConfirmation,
    required this.enqueuedAt,
    required this.expiresAt,
    this.coalesceKey,
    this.attemptCount = 0,
  });

  final int sequenceId;
  final String phrase;
  final String language;
  final ReadoutPriority priority;
  final bool ignoreDisabled;
  final bool isConfirmation;
  final DateTime enqueuedAt;
  final DateTime expiresAt;
  final String? coalesceKey;
  final int attemptCount;

  QueuedTtsReadout copyWith({int? attemptCount}) {
    return QueuedTtsReadout(
      sequenceId: sequenceId,
      phrase: phrase,
      language: language,
      priority: priority,
      ignoreDisabled: ignoreDisabled,
      isConfirmation: isConfirmation,
      enqueuedAt: enqueuedAt,
      expiresAt: expiresAt,
      coalesceKey: coalesceKey,
      attemptCount: attemptCount ?? this.attemptCount,
    );
  }
}

/// Trace entry capturing audio lock transitions for determinism & invariant checks.
class BargeInAudioTraceEvent {
  const BargeInAudioTraceEvent({
    required this.kind,
    required this.timestamp,
    required this.micBlocked,
    required this.ttsSpeaking,
    this.detail,
  });

  final String kind;
  final DateTime timestamp;
  final bool micBlocked;
  final bool ttsSpeaking;
  final String? detail;
}

/// Diagnostic counters proving half-duplex mutual exclusion across barge-in bursts.
class BargeInTelemetry {
  const BargeInTelemetry({
    this.bargeInPausesCount = 0,
    this.queuedCount = 0,
    this.flushedCount = 0,
    this.coalescedCount = 0,
    this.droppedExpiredCount = 0,
    this.requeuedOnInterruptCount = 0,
    this.maxConcurrentViolations = 0,
  });

  final int bargeInPausesCount;
  final int queuedCount;
  final int flushedCount;
  final int coalescedCount;
  final int droppedExpiredCount;
  final int requeuedOnInterruptCount;
  final int maxConcurrentViolations;

  BargeInTelemetry copyWith({
    int? bargeInPausesCount,
    int? queuedCount,
    int? flushedCount,
    int? coalescedCount,
    int? droppedExpiredCount,
    int? requeuedOnInterruptCount,
    int? maxConcurrentViolations,
  }) {
    return BargeInTelemetry(
      bargeInPausesCount: bargeInPausesCount ?? this.bargeInPausesCount,
      queuedCount: queuedCount ?? this.queuedCount,
      flushedCount: flushedCount ?? this.flushedCount,
      coalescedCount: coalescedCount ?? this.coalescedCount,
      droppedExpiredCount: droppedExpiredCount ?? this.droppedExpiredCount,
      requeuedOnInterruptCount:
          requeuedOnInterruptCount ?? this.requeuedOnInterruptCount,
      maxConcurrentViolations:
          maxConcurrentViolations ?? this.maxConcurrentViolations,
    );
  }
}

/// Shared Riverpod barge-in & post-confirmation TTS coordinator (`Phase 154`).
final bargeInVoiceCoordinatorProvider = Provider<BargeInVoiceCoordinator>((
  Ref ref,
) {
  final ttsService = ref.watch(counterTtsServiceProvider);
  final coordinator = BargeInVoiceCoordinator(ttsService: ttsService);
  ref.onDispose(() {
    unawaited(coordinator.disposeCoordinator());
  });
  return coordinator;
});

/// Half-duplex barge-in TTS controller guaranteeing `micActive` and `ttsSpeaking`
/// never overlap across rapid VAD speech bursts or push-to-talk captures (`Phase 154`).
class BargeInVoiceCoordinator extends ChangeNotifier {
  BargeInVoiceCoordinator({
    required this.ttsService,
    this.suppressionPolicy = BargeInSuppressionPolicy.speechOnsetAndPushToTalk,
    this.echoTailDelay = const Duration(milliseconds: 150),
    this.defaultReadoutTtl = const Duration(seconds: 45),
    this.maxQueueSize = 8,
    this.requeueInterruptedConfirmations = true,
    this.recordTrace = false,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    ttsService.setBargeInGate(_handleDirectTtsGate);
  }

  final CounterTtsService ttsService;
  final BargeInSuppressionPolicy suppressionPolicy;
  final Duration echoTailDelay;
  final Duration defaultReadoutTtl;
  final int maxQueueSize;
  final bool requeueInterruptedConfirmations;
  final bool recordTrace;
  final DateTime Function() _clock;

  final List<QueuedTtsReadout> _queue = <QueuedTtsReadout>[];
  final List<BargeInAudioTraceEvent> _trace = <BargeInAudioTraceEvent>[];

  VadStreamController? _vadController;
  SpeechRecognizerService? _speechService;
  Timer? _cooldownTimer;
  Completer<void>? _drainCompleter;

  VoiceChannelPhase _phase = VoiceChannelPhase.idle;
  BargeInTelemetry _telemetry = const BargeInTelemetry();
  QueuedTtsReadout? _activeReadout;
  bool _vadSpeechActive = false;
  bool _vadSessionOpen = false;
  bool _pushToTalkActive = false;
  bool _manualMicCapture = false;
  bool _coolingDown = false;
  bool _draining = false;
  bool _disposed = false;
  int _nextSeq = 1;
  int _burstEpoch = 0;

  VoiceChannelPhase get phase => _phase;
  BargeInTelemetry get telemetry => _telemetry;
  int get pendingQueueLength => _queue.length;
  List<QueuedTtsReadout> get queuedReadouts =>
      List<QueuedTtsReadout>.unmodifiable(_queue);
  List<BargeInAudioTraceEvent> get traceEvents =>
      UnmodifiableListView<BargeInAudioTraceEvent>(_trace);

  /// True whenever speech onset, push-to-talk capture, or policy blocks TTS playback.
  bool get isMicBlockingTts {
    if (_manualMicCapture || _pushToTalkActive || _vadSpeechActive) {
      return true;
    }
    if (suppressionPolicy == BargeInSuppressionPolicy.anyOpenMicSession &&
        _vadSessionOpen) {
      return true;
    }
    return false;
  }

  /// Binds a live [VadStreamController] so VAD speech onset triggers immediate barge-in.
  void attachVadController(VadStreamController? controller) {
    if (identical(_vadController, controller)) return;
    _vadController?.removeListener(_onVadControllerChanged);
    _vadController = controller;
    if (controller != null && !_disposed) {
      controller.addListener(_onVadControllerChanged);
      _onVadControllerChanged();
    } else {
      _vadSpeechActive = false;
      _vadSessionOpen = false;
      _evaluateReleaseOrCooldown();
    }
  }

  /// Binds a live [SpeechRecognizerService] so push-to-talk holds/resumes readouts cleanly.
  void attachSpeechService(SpeechRecognizerService? service) {
    if (identical(_speechService, service)) return;
    _speechService?.removeListener(_onSpeechServiceChanged);
    _speechService = service;
    if (service != null && !_disposed) {
      service.addListener(_onSpeechServiceChanged);
      _onSpeechServiceChanged();
    } else {
      _pushToTalkActive = false;
      _evaluateReleaseOrCooldown();
    }
  }

  /// Notifies the coordinator that microphone recording or speech onset began.
  Future<void> onMicCaptureStarted({bool speechOnset = false}) async {
    if (_disposed) return;
    if (speechOnset) {
      _vadSpeechActive = true;
      _vadSessionOpen = true;
    } else {
      _manualMicCapture = true;
    }
    await _preemptForMic(
      reasonPhase: speechOnset
          ? VoiceChannelPhase.suppressedBySpeech
          : VoiceChannelPhase.holdingForMicStop,
      traceKind: speechOnset ? 'vad_speech_onset' : 'mic_capture_start',
    );
  }

  /// Notifies the coordinator that active microphone capture or speech stopped.
  Future<void> onMicCaptureStopped({bool keepVadSessionOpen = false}) async {
    if (_disposed) return;
    _manualMicCapture = false;
    _vadSpeechActive = false;
    if (!keepVadSessionOpen) {
      _vadSessionOpen = false;
    }
    _recordTrace(
      keepVadSessionOpen ? 'vad_speech_silence' : 'mic_capture_stop',
      detail: 'pending=${_queue.length}',
    );
    await _evaluateReleaseOrCooldown();
  }

  /// Speaks an on-device quantity confirmation immediately, or queues if mic is active.
  Future<bool> enqueueConfirmedQuantity({
    required String itemName,
    required int qty,
    required ProductUnit unit,
    required int lineTotalPaise,
    String? language,
    bool ignoreDisabled = false,
  }) {
    final effectiveLang = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatQuantityConfirmation(
      itemName: itemName,
      qty: qty,
      unit: unit,
      lineTotalPaise: lineTotalPaise,
      language: effectiveLang,
    );
    return enqueuePhrase(
      phrase: phrase,
      language: effectiveLang,
      priority: ReadoutPriority.postConfirmation,
      ignoreDisabled: ignoreDisabled,
      coalesceKey: 'qty_confirmation',
      isConfirmation: true,
    );
  }

  /// Speaks confirmed cart items & total immediately, or queues cleanly until mic settles.
  Future<bool> enqueueConfirmedLines({
    required List<CounterTtsLineItem> lines,
    required int cartTotalPaise,
    String? language,
    bool ignoreDisabled = false,
  }) {
    final effectiveLang = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatConfirmedBatchSummary(
      lines: lines,
      cartTotalPaise: cartTotalPaise,
      language: effectiveLang,
    );
    return enqueuePhrase(
      phrase: phrase,
      language: effectiveLang,
      priority: ReadoutPriority.postConfirmation,
      ignoreDisabled: ignoreDisabled,
      coalesceKey: 'cart_confirmation',
      isConfirmation: true,
    );
  }

  /// Speaks current bill line count & total, coalescing stale queued bill-total prompts.
  Future<bool> enqueueBillTotal({
    required int lineCount,
    required int totalPaise,
    String? language,
    bool ignoreDisabled = false,
  }) {
    final effectiveLang = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatBillTotal(
      lineCount: lineCount,
      totalPaise: totalPaise,
      language: effectiveLang,
    );
    return enqueuePhrase(
      phrase: phrase,
      language: effectiveLang,
      priority: ReadoutPriority.immediate,
      ignoreDisabled: ignoreDisabled,
      coalesceKey: 'bill_total',
    );
  }

  /// Speaks or queues a [phrase] under strict half-duplex audio arbitration.
  ///
  /// Returns `true` if spoken immediately, or `false` if suppressed/queued
  /// (for later playback once mic capture stops).
  Future<bool> enqueuePhrase({
    required String phrase,
    String? language,
    ReadoutPriority priority = ReadoutPriority.postConfirmation,
    bool ignoreDisabled = false,
    String? coalesceKey,
    bool isConfirmation = false,
  }) async {
    final clean = phrase.trim();
    if (_disposed ||
        clean.isEmpty ||
        (!ignoreDisabled && !ttsService.isTtsEnabled)) {
      return false;
    }

    final now = _clock();
    final item = QueuedTtsReadout(
      sequenceId: _nextSeq++,
      phrase: clean,
      language: _normalizedLanguage(language),
      priority: priority,
      ignoreDisabled: ignoreDisabled,
      isConfirmation: isConfirmation,
      enqueuedAt: now,
      expiresAt: now.add(defaultReadoutTtl),
      coalesceKey: coalesceKey,
    );

    if (isMicBlockingTts || _coolingDown || _draining || ttsService.isSpeaking) {
      _insertIntoQueue(item);
      _recordTrace('tts_queued', detail: clean);
      notifyListeners();
      return false;
    }

    return _speakSingleNow(item);
  }

  /// Clears any unplayed queued readouts cleanly (e.g. cart cleared / session reset).
  void clearQueue() {
    if (_queue.isEmpty) return;
    _queue.clear();
    notifyListeners();
  }

  /// Waits for any currently running flush cycle to settle (test/diagnostics helper).
  Future<void> waitForPendingFlush() async {
    final active = _drainCompleter;
    if (active != null && !active.isCompleted) {
      await active.future;
    }
  }

  void _onVadControllerChanged() {
    if (_disposed) return;
    final vad = _vadController;
    if (vad == null) return;

    final phase = vad.phase;
    final speechNow = phase == VadSessionPhase.speech;
    final sessionOpenNow = phase.isActive || phase == VadSessionPhase.initializing;

    final prevSpeech = _vadSpeechActive;
    final prevSession = _vadSessionOpen;
    _vadSpeechActive = speechNow;
    _vadSessionOpen = sessionOpenNow;

    if (isMicBlockingTts && (!prevSpeech || !prevSession)) {
      unawaited(
        _preemptForMic(
          reasonPhase: speechNow
              ? VoiceChannelPhase.suppressedBySpeech
              : VoiceChannelPhase.holdingForMicStop,
          traceKind: speechNow ? 'vad_speech_onset' : 'vad_session_active',
        ),
      );
      return;
    }

    if (!isMicBlockingTts && (prevSpeech || prevSession)) {
      _recordTrace('vad_speech_silence', detail: 'phase=${phase.name}');
      unawaited(_evaluateReleaseOrCooldown());
    }
  }

  void _onSpeechServiceChanged() {
    if (_disposed) return;
    final service = _speechService;
    if (service == null) return;

    final st = service.status;
    final pttNow = st == SpeechEngineState.initializing ||
        st == SpeechEngineState.listening ||
        st == SpeechEngineState.processing;

    final wasActive = _pushToTalkActive;
    _pushToTalkActive = pttNow;

    if (pttNow && !wasActive) {
      unawaited(
        _preemptForMic(
          reasonPhase: VoiceChannelPhase.holdingForMicStop,
          traceKind: 'ptt_start',
        ),
      );
    } else if (!pttNow && wasActive) {
      _recordTrace('ptt_stop', detail: 'status=${st.name}');
      unawaited(_evaluateReleaseOrCooldown());
    }
  }

  Future<void> _preemptForMic({
    required VoiceChannelPhase reasonPhase,
    required String traceKind,
  }) async {
    if (_disposed) return;
    _burstEpoch += 1;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _coolingDown = false;

    final interrupted = _activeReadout;
    final hadActiveTts = ttsService.isSpeaking || interrupted != null;

    if (hadActiveTts) {
      _telemetry = _telemetry.copyWith(
        bargeInPausesCount: _telemetry.bargeInPausesCount + 1,
      );
    }

    _phase = reasonPhase;

    if (hadActiveTts) {
      await ttsService.pauseForBargeIn();
      if (requeueInterruptedConfirmations &&
          interrupted != null &&
          interrupted.isConfirmation &&
          interrupted.attemptCount < 1) {
        _insertIntoQueue(
          interrupted.copyWith(attemptCount: interrupted.attemptCount + 1),
          countInTelemetry: false,
        );
        _telemetry = _telemetry.copyWith(
          requeuedOnInterruptCount: _telemetry.requeuedOnInterruptCount + 1,
        );
      }
      _activeReadout = null;
    }

    _recordTrace(traceKind, detail: hadActiveTts ? 'preempted_tts' : 'idle');

    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _evaluateReleaseOrCooldown() async {
    if (_disposed || isMicBlockingTts) return;

    if (_queue.isEmpty) {
      _coolingDown = false;
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
      if (!ttsService.isSpeaking) {
        _phase = VoiceChannelPhase.idle;
        notifyListeners();
      }
      return;
    }

    if (echoTailDelay <= Duration.zero) {
      _coolingDown = false;
      await _drainQueue();
      return;
    }

    final scheduledEpoch = _burstEpoch;
    _coolingDown = true;
    _phase = VoiceChannelPhase.coolingDown;
    notifyListeners();

    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(echoTailDelay, () {
      if (_disposed || scheduledEpoch != _burstEpoch || isMicBlockingTts) {
        return;
      }
      _coolingDown = false;
      unawaited(_drainQueue());
    });
  }

  Future<void> _drainQueue() async {
    if (_disposed || _draining || isMicBlockingTts || _coolingDown) return;

    _draining = true;
    _drainCompleter = Completer<void>();
    try {
      while (!_disposed && !isMicBlockingTts && !_coolingDown && _queue.isNotEmpty) {
        _pruneExpired();
        if (_queue.isEmpty) break;
        final next = _queue.removeAt(0);
        final spoke = await _speakSingleNow(next);
        if (isMicBlockingTts) {
          break;
        }
        if (spoke) {
          _telemetry = _telemetry.copyWith(
            flushedCount: _telemetry.flushedCount + 1,
          );
        }
      }
    } finally {
      _draining = false;
      if (!_disposed && !isMicBlockingTts && !ttsService.isSpeaking && !_coolingDown) {
        _phase = VoiceChannelPhase.idle;
      }
      if (!(_drainCompleter?.isCompleted ?? true)) {
        _drainCompleter?.complete();
      }
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<bool> _speakSingleNow(QueuedTtsReadout item) async {
    if (_disposed || isMicBlockingTts) {
      _insertIntoQueue(item);
      return false;
    }

    final startEpoch = _burstEpoch;
    _activeReadout = item;
    _phase = VoiceChannelPhase.speakingTts;
    _recordTrace('tts_start', detail: item.phrase);
    notifyListeners();

    final ok = await ttsService.speakPhrase(
      item.phrase,
      language: item.language,
      ignoreDisabled: item.ignoreDisabled,
      coalesceKey: item.coalesceKey,
      isConfirmation: item.isConfirmation,
      bypassBargeInGate: true,
    );

    if (identical(_activeReadout, item) && startEpoch == _burstEpoch) {
      _activeReadout = null;
      _recordTrace('tts_complete', detail: item.phrase);
      if (!_disposed && !isMicBlockingTts && !_coolingDown && !_draining) {
        _phase = VoiceChannelPhase.idle;
        notifyListeners();
      }
    }
    return ok;
  }

  Future<bool> _handleDirectTtsGate({
    required String phrase,
    required String language,
    required bool ignoreDisabled,
    String? coalesceKey,
    bool isConfirmation = false,
  }) {
    return enqueuePhrase(
      phrase: phrase,
      language: language,
      priority: isConfirmation
          ? ReadoutPriority.postConfirmation
          : ReadoutPriority.guidedPrompt,
      ignoreDisabled: ignoreDisabled,
      coalesceKey: coalesceKey,
      isConfirmation: isConfirmation,
    );
  }

  void _insertIntoQueue(
    QueuedTtsReadout item, {
    bool countInTelemetry = true,
  }) {
    _pruneExpired();

    if (item.coalesceKey != null) {
      final before = _queue.length;
      _queue.removeWhere(
        (QueuedTtsReadout existing) => existing.coalesceKey == item.coalesceKey,
      );
      final removed = before - _queue.length;
      if (removed > 0) {
        _telemetry = _telemetry.copyWith(
          coalescedCount: _telemetry.coalescedCount + removed,
        );
      }
    }

    _queue.add(item);
    _queue.sort((QueuedTtsReadout a, QueuedTtsReadout b) {
      final byPriority = a.priority.rank.compareTo(b.priority.rank);
      if (byPriority != 0) return byPriority;
      return a.sequenceId.compareTo(b.sequenceId);
    });

    while (_queue.length > maxQueueSize) {
      _queue.removeLast();
    }

    if (countInTelemetry) {
      _telemetry = _telemetry.copyWith(queuedCount: _telemetry.queuedCount + 1);
    }
  }

  void _pruneExpired() {
    final now = _clock();
    final before = _queue.length;
    _queue.removeWhere((QueuedTtsReadout item) => now.isAfter(item.expiresAt));
    final removed = before - _queue.length;
    if (removed > 0) {
      _telemetry = _telemetry.copyWith(
        droppedExpiredCount: _telemetry.droppedExpiredCount + removed,
      );
    }
  }

  void _recordTrace(String kind, {String? detail}) {
    final micNow = isMicBlockingTts;
    final ttsNow = ttsService.isSpeaking;
    if (micNow && ttsNow) {
      _telemetry = _telemetry.copyWith(
        maxConcurrentViolations: _telemetry.maxConcurrentViolations + 1,
      );
    }
    if (!recordTrace) return;
    _trace.add(
      BargeInAudioTraceEvent(
        kind: kind,
        timestamp: _clock(),
        micBlocked: micNow,
        ttsSpeaking: ttsNow,
        detail: detail,
      ),
    );
  }

  String _normalizedLanguage(String? explicit) {
    final raw = (explicit ?? 'en').trim().toLowerCase();
    return raw == 'hi' ? 'hi' : 'en';
  }

  /// Releases timers, listeners, and queued readouts cleanly.
  Future<void> disposeCoordinator() async {
    if (_disposed) return;
    _disposed = true;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _queue.clear();
    _vadController?.removeListener(_onVadControllerChanged);
    _speechService?.removeListener(_onSpeechServiceChanged);
    _vadController = null;
    _speechService = null;
    ttsService.setBargeInGate(null);
    _phase = VoiceChannelPhase.disposed;
    if (!(_drainCompleter?.isCompleted ?? true)) {
      _drainCompleter?.complete();
    }
    super.dispose();
  }

  @override
  void dispose() {
    if (!_disposed) {
      unawaited(disposeCoordinator());
      return;
    }
    super.dispose();
  }
}
