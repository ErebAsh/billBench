// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:billbench/domain/voice/noise_floor_calibrator.dart';
import 'package:billbench/services/voice/audio_denoiser.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Configuration parameters for [VoiceActivityDetector] & [VadStreamController] (`Phase 136`).
class VadConfig {
  const VadConfig({
    this.sampleRate = 16000,
    this.frameDurationMs = 20,
    this.speechRmsThreshold = 0.025,
    this.noiseFloorAdaptationAlpha = 0.05,
    this.snrTriggerMultiplier = 2.4,
    this.minSpeechFrames = 4,
    this.silenceHangoverMs = 650,
    this.preRollMs = 160,
    this.maxSegmentDurationMs = 8000,
  })  : assert(sampleRate > 0),
        assert(frameDurationMs > 0),
        assert(minSpeechFrames >= 1),
        assert(silenceHangoverMs >= frameDurationMs),
        assert(maxSegmentDurationMs >= silenceHangoverMs);

  final int sampleRate;
  final int frameDurationMs;
  final double speechRmsThreshold;
  final double noiseFloorAdaptationAlpha;
  final double snrTriggerMultiplier;
  final int minSpeechFrames;
  final int silenceHangoverMs;
  final int preRollMs;
  final int maxSegmentDurationMs;

  int get samplesPerFrame => (sampleRate * frameDurationMs) ~/ 1000;

  int get hangoverFrameCount =>
      (silenceHangoverMs / frameDurationMs).ceil().clamp(1, 500);

  int get preRollFrameCount =>
      (preRollMs / frameDurationMs).ceil().clamp(0, 100);

  int get maxSegmentFrameCount =>
      (maxSegmentDurationMs / frameDurationMs).ceil().clamp(10, 5000);
}

/// Runtime phase of a hands-free continuous VAD billing session (`Phase 136`).
enum VadSessionPhase {
  idle('Ready'),
  initializing('Starting Mic...'),
  listening('Listening'),
  speech('Hearing Speech'),
  paused('Paused'),
  permissionDenied('Mic Denied'),
  unavailable('Unavailable'),
  error('Error');

  const VadSessionPhase(this.label);

  final String label;

  bool get isActive =>
      this == VadSessionPhase.listening ||
      this == VadSessionPhase.speech ||
      this == VadSessionPhase.paused;
}

/// Finalized spoken utterance burst produced on speech pause (`Phase 136`).
class VadSpeechSegment {
  const VadSpeechSegment({
    required this.segmentIndex,
    required this.startOffsetMs,
    required this.endOffsetMs,
    required this.sampleCount,
    required this.peakRms,
    required this.transcript,
    required this.zeroedInRam,
  });

  final int segmentIndex;
  final int startOffsetMs;
  final int endOffsetMs;
  final int sampleCount;
  final double peakRms;
  final String transcript;

  /// Always `true` once PCM frames have been scrubbed to `0.0` in RAM.
  final bool zeroedInRam;

  int get durationMs => endOffsetMs - startOffsetMs;
}

/// Result of evaluating a single fixed-length PCM frame in [VoiceActivityDetector].
class VadFrameResult {
  const VadFrameResult({
    required this.rms,
    required this.zeroCrossingRate,
    required this.noiseFloorRms,
    required this.isSpeechActive,
    this.startedBurst = false,
    this.completedSegmentFrames,
    this.segmentStartOffsetMs = 0,
    this.segmentEndOffsetMs = 0,
    this.segmentPeakRms = 0.0,
  });

  final double rms;
  final double zeroCrossingRate;
  final double noiseFloorRms;
  final bool isSpeechActive;
  final bool startedBurst;
  final List<Float32List>? completedSegmentFrames;
  final int segmentStartOffsetMs;
  final int segmentEndOffsetMs;
  final double segmentPeakRms;

  bool get hasCompletedSegment => completedSegmentFrames != null;
}

/// Pure in-RAM energy + ZCR Voice Activity Detector with pre-roll ring buffer,
/// impulse spike filtering, adaptive ambient noise floor, and hangover segmentation (`Phase 136`).
class VoiceActivityDetector {
  VoiceActivityDetector({this.config = const VadConfig()})
      : _noiseFloorRms = config.speechRmsThreshold * 0.35;

  final VadConfig config;

  final Queue<Float32List> _preRoll = Queue<Float32List>();
  final List<Float32List> _activeFrames = <Float32List>[];
  final List<Float32List> _pendingSpeechFrames = <Float32List>[];

  bool _inSpeech = false;
  int _silenceFrames = 0;
  int _processedFrames = 0;
  int _burstStartFrame = 0;
  double _burstPeakRms = 0.0;
  double _noiseFloorRms;
  int _peakBufferedSamples = 0;

  bool get isInSpeech => _inSpeech;
  double get noiseFloorRms => _noiseFloorRms;
  int get peakBufferedSamples => _peakBufferedSamples;

  int get currentBufferedSamples {
    var count = 0;
    for (final f in _preRoll) {
      count += f.length;
    }
    for (final f in _pendingSpeechFrames) {
      count += f.length;
    }
    for (final f in _activeFrames) {
      count += f.length;
    }
    return count;
  }

  /// Processes one fixed-width PCM frame (`config.samplesPerFrame`) strictly in RAM.
  VadFrameResult processFrame(Float32List rawFrame) {
    final frameCopy = Float32List.fromList(rawFrame);
    final rms = computeRms(frameCopy);
    final zcr = computeZeroCrossingRate(frameCopy);
    final currentFrameIdx = _processedFrames;
    _processedFrames += 1;

    final effectiveThreshold = math.max(
      config.speechRmsThreshold,
      _noiseFloorRms * config.snrTriggerMultiplier,
    );
    // Reject pure DC rumble (`zcr == 0`) or supersonic static (`zcr > 0.45`)
    // when amplitude is borderline; strong voiced speech still triggers cleanly.
    final zcrPlausible = zcr >= 0.005 && zcr <= 0.45;
    final frameVoiceLike =
        rms >= effectiveThreshold && (zcrPlausible || rms >= effectiveThreshold * 1.5);

    var startedBurst = false;
    List<Float32List>? completed;
    var segStartMs = 0;
    var segEndMs = 0;
    var segPeakRms = 0.0;

    if (!_inSpeech) {
      if (frameVoiceLike) {
        _pendingSpeechFrames.add(frameCopy);
        if (_pendingSpeechFrames.length >= config.minSpeechFrames) {
          _inSpeech = true;
          startedBurst = true;
          final preRollFrames = _preRoll.toList(growable: false);
          _preRoll.clear();

          _burstStartFrame = math.max(
            0,
            currentFrameIdx + 1 - _pendingSpeechFrames.length - preRollFrames.length,
          );
          _burstPeakRms = 0.0;
          _activeFrames.addAll(preRollFrames);
          for (final pf in _pendingSpeechFrames) {
            _activeFrames.add(pf);
            final pRms = computeRms(pf);
            if (pRms > _burstPeakRms) _burstPeakRms = pRms;
          }
          _pendingSpeechFrames.clear();
          _silenceFrames = 0;
        }
      } else {
        // Not triggered: scrub rejected short impulse spikes if any and adapt floor.
        for (final spike in _pendingSpeechFrames) {
          _pushPreRoll(spike);
        }
        _pendingSpeechFrames.clear();
        _pushPreRoll(frameCopy);
        _noiseFloorRms = ((1.0 - config.noiseFloorAdaptationAlpha) * _noiseFloorRms) +
            (config.noiseFloorAdaptationAlpha * rms);
      }
    } else {
      _activeFrames.add(frameCopy);
      if (rms > _burstPeakRms) _burstPeakRms = rms;

      if (frameVoiceLike) {
        _silenceFrames = 0;
      } else {
        _silenceFrames += 1;
      }

      final hangoverReached = _silenceFrames >= config.hangoverFrameCount;
      final maxLenReached = _activeFrames.length >= config.maxSegmentFrameCount;
      if (hangoverReached || maxLenReached) {
        final trailingTrim = hangoverReached
            ? math.min(_silenceFrames - 1, _activeFrames.length - 1).clamp(0, _activeFrames.length)
            : 0;
        final keepCount = _activeFrames.length - trailingTrim;
        completed = <Float32List>[
          for (var i = 0; i < keepCount; i++) _activeFrames[i],
        ];
        // Scrub any trimmed trailing silence frames in RAM immediately.
        for (var i = keepCount; i < _activeFrames.length; i++) {
          scrubPcm( _activeFrames[i]);
        }
        _activeFrames.clear();

        segStartMs = _burstStartFrame * config.frameDurationMs;
        segEndMs = (currentFrameIdx + 1 - trailingTrim) * config.frameDurationMs;
        segPeakRms = _burstPeakRms;

        _inSpeech = false;
        _silenceFrames = 0;
        _burstPeakRms = 0.0;
      }
    }

    final buffered = currentBufferedSamples;
    if (buffered > _peakBufferedSamples) {
      _peakBufferedSamples = buffered;
    }

    return VadFrameResult(
      rms: rms,
      zeroCrossingRate: zcr,
      noiseFloorRms: _noiseFloorRms,
      isSpeechActive: _inSpeech,
      startedBurst: startedBurst,
      completedSegmentFrames: completed,
      segmentStartOffsetMs: segStartMs,
      segmentEndOffsetMs: segEndMs,
      segmentPeakRms: segPeakRms,
    );
  }

  /// Flushes any active in-progress burst on session stop/pause and zeroes residual state.
  VadFrameResult? flushActiveBurst() {
    if (!_inSpeech || _activeFrames.isEmpty) {
      resetBuffers();
      return null;
    }
    final flushed = List<Float32List>.of(_activeFrames);
    _activeFrames.clear();
    final segStartMs = _burstStartFrame * config.frameDurationMs;
    final segEndMs = _processedFrames * config.frameDurationMs;
    final peak = _burstPeakRms;
    _inSpeech = false;
    _silenceFrames = 0;
    _burstPeakRms = 0.0;
    resetBuffers();
    return VadFrameResult(
      rms: peak,
      zeroCrossingRate: 0.0,
      noiseFloorRms: _noiseFloorRms,
      isSpeechActive: false,
      completedSegmentFrames: flushed,
      segmentStartOffsetMs: segStartMs,
      segmentEndOffsetMs: segEndMs,
      segmentPeakRms: peak,
    );
  }

  /// Overwrites every buffered PCM sample in RAM with `0.0` and clears queues.
  void resetBuffers() {
    for (final f in _preRoll) {
      scrubPcm(f);
    }
    _preRoll.clear();
    for (final f in _pendingSpeechFrames) {
      scrubPcm(f);
    }
    _pendingSpeechFrames.clear();
    for (final f in _activeFrames) {
      scrubPcm(f);
    }
    _activeFrames.clear();
    _inSpeech = false;
    _silenceFrames = 0;
    _burstPeakRms = 0.0;
  }

  void _pushPreRoll(Float32List frame) {
    final maxPre = config.preRollFrameCount;
    if (maxPre <= 0) {
      scrubPcm(frame);
      return;
    }
    _preRoll.addLast(frame);
    while (_preRoll.length > maxPre) {
      final evicted = _preRoll.removeFirst();
      scrubPcm(evicted);
    }
  }

  /// Zeroes every sample inside [samples] in place.
  static void scrubPcm(Float32List samples) {
    samples.fillRange(0, samples.length, 0.0);
  }

  /// Computes root-mean-square signal energy of [samples].
  static double computeRms(Float32List samples) {
    if (samples.isEmpty) return 0.0;
    var sumSq = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i];
      sumSq += s * s;
    }
    return math.sqrt(sumSq / samples.length);
  }

  /// Computes fraction of consecutive sample sign flips (`0.0 .. 1.0`).
  static double computeZeroCrossingRate(Float32List samples) {
    if (samples.length < 2) return 0.0;
    var crossings = 0;
    for (var i = 1; i < samples.length; i++) {
      if ((samples[i - 1] >= 0.0 && samples[i] < 0.0) ||
          (samples[i - 1] < 0.0 && samples[i] >= 0.0)) {
        crossings += 1;
      }
    }
    return crossings / (samples.length - 1);
  }
}

/// Pluggable segment decoder transforming a speech burst's PCM frames into text (`Phase 136`).
abstract interface class VadSegmentDecoder {
  Future<bool> prepare();
  void startSegment();
  String acceptFrames(Float32List samples, {required int sampleRate});
  Future<String> finishSegment();
  Future<void> dispose();
}

/// Default on-device Sherpa-ONNX segment decoder wrapping [SherpaRecognizerBackend].
class SherpaVadSegmentDecoder implements VadSegmentDecoder {
  SherpaVadSegmentDecoder({
    required this.modelPaths,
    SherpaRecognizerBackend? backend,
  }) : _backend = backend ?? NativeSherpaRecognizerBackend();

  final SherpaModelPaths? modelPaths;
  final SherpaRecognizerBackend _backend;
  bool _prepared = false;

  @override
  Future<bool> prepare() async {
    final paths = modelPaths;
    if (paths == null || !paths.allFilesExist) return false;
    if (_prepared) return true;
    _prepared = await _backend.initialize(paths);
    return _prepared;
  }

  @override
  void startSegment() {
    if (!_prepared) return;
    _backend.beginUtterance();
  }

  @override
  String acceptFrames(Float32List samples, {required int sampleRate}) {
    if (!_prepared) return '';
    return _backend.acceptAndDecode(samples, sampleRate: sampleRate);
  }

  @override
  Future<String> finishSegment() async {
    if (!_prepared) return '';
    return _backend.finishUtterance().trim();
  }

  @override
  Future<void> dispose() async {
    _backend.dispose();
  }
}

/// Shared Riverpod provider for push-once continuous VAD billing sessions (`Phase 136`, `Phase 152`, `Phase 155`).
final vadStreamControllerProvider =
    Provider.autoDispose<VadStreamController>((Ref ref) {
  final probe = ref.watch(nativeAudioProbeProvider);
  final calibratedConfig = ref.watch(calibratedVadConfigProvider);
  final initialPaths = ref.read(activeSherpaModelPathsProvider);
  final controller = VadStreamController(
    config: calibratedConfig,
    audioProbe: probe,
    decoder: SherpaVadSegmentDecoder(modelPaths: initialPaths),
  );
  ref.listen<SherpaModelPaths?>(
    activeSherpaModelPathsProvider,
    (SherpaModelPaths? _, SherpaModelPaths? nextPaths) {
      unawaited(controller.updateDecoderPaths(nextPaths));
    },
  );
  ref.onDispose(() {
    unawaited(controller.disposeController());
  });
  return controller;
});

/// Push-once streaming VAD session orchestrator (`Phase 136`, `SECURITY.md §3.2`).
///
/// Captures transient microphone PCM exclusively in RAM via [InMemoryAudioCapture],
/// segments speech pauses with [VoiceActivityDetector], decodes each burst through
/// [VadSegmentDecoder], emits [VadSpeechSegment] events, and zeroes every frame
/// immediately after decode without saving any audio file to storage.
class VadStreamController extends ChangeNotifier {
  VadStreamController({
    VadConfig config = const VadConfig(),
    InMemoryAudioCapture? audioCapture,
    VadSegmentDecoder? decoder,
    this.audioProbe,
    this.denoiser,
  })  : _config = config,
        _detector = VoiceActivityDetector(config: config),
        _audioCapture = audioCapture ??
            MethodChannelAudioCapture(
              const MethodChannel('billbench/audio_pcm'),
              const EventChannel('billbench/audio_pcm_stream'),
              config.samplesPerFrame,
            ),
        _decoder = decoder ?? SherpaVadSegmentDecoder(modelPaths: null);

  final VadConfig _config;
  final VoiceActivityDetector _detector;
  final InMemoryAudioCapture _audioCapture;
  VadSegmentDecoder _decoder;
  final NativeAudioProbe? audioProbe;
  final AudioDenoiser? denoiser;
  SherpaModelPaths? _pendingDecoderPaths;
  bool _hasPendingDecoderSwap = false;

  final List<VadSpeechSegment> _segments = <VadSpeechSegment>[];
  final StreamController<VadSpeechSegment> _segmentStreamController =
      StreamController<VadSpeechSegment>.broadcast();
  final List<double> _residualSamples = <double>[];

  StreamSubscription<Float32List>? _pcmSub;
  VadSessionPhase _phase = VadSessionPhase.idle;
  double _currentRms = 0.0;
  String _partialTranscript = '';
  String? _errorMessage;
  bool _isPermissionPermanentlyDenied = false;
  AudioCaptureTelemetry? _audioTelemetry;
  bool _decoderPrepared = false;
  bool _segmentStartedInDecoder = false;
  bool _disposed = false;
  int _nextSegmentIndex = 1;

  VadConfig get config => _config;
  VadSessionPhase get phase => _phase;
  bool get isSessionActive => _phase.isActive;
  double get currentRms => _currentRms;
  double get noiseFloorRms => _detector.noiseFloorRms;
  String get partialTranscript => _partialTranscript;
  String? get errorMessage => _errorMessage;
  bool get isPermissionPermanentlyDenied => _isPermissionPermanentlyDenied;
  AudioCaptureTelemetry? get audioTelemetry => _audioTelemetry;
  bool get isDecoderPrepared => _decoderPrepared;
  List<VadSpeechSegment> get segments =>
      List<VadSpeechSegment>.unmodifiable(_segments);
  Stream<VadSpeechSegment> get segmentStream => _segmentStreamController.stream;

  /// Zero-downtime decoder swap; defers automatically if VAD session is active.
  Future<void> updateDecoderPaths(SherpaModelPaths? nextPaths) async {
    if (_disposed) return;
    if (_phase.isActive || _phase == VadSessionPhase.initializing) {
      _pendingDecoderPaths = nextPaths;
      _hasPendingDecoderSwap = true;
      return;
    }
    await _swapDecoder(nextPaths);
  }

  Future<void> _swapDecoder(SherpaModelPaths? nextPaths) async {
    _hasPendingDecoderSwap = false;
    _pendingDecoderPaths = null;
    final previous = _decoder;
    _decoder = SherpaVadSegmentDecoder(modelPaths: nextPaths);
    _decoderPrepared = false;
    try {
      await previous.dispose();
    } catch (_) {}
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Queries live native audio status telemetry (`billbench/audio_pcm`).
  Future<AudioCaptureTelemetry?> refreshAudioTelemetry() async {
    final probe = audioProbe;
    if (probe == null || _disposed) return null;
    final status = await probe.getAudioStatus();
    if (_disposed) return null;
    _audioTelemetry = status;
    notifyListeners();
    return status;
  }

  /// Opens OS App Settings when `RECORD_AUDIO` was permanently denied.
  Future<bool> openMicSettings() async {
    final probe = audioProbe;
    if (probe == null) return false;
    return probe.openAppSettings();
  }

  /// Exposed for unit verification that transient PCM RAM buffers drop to zero.
  int get currentBufferedSamples =>
      _detector.currentBufferedSamples + _residualSamples.length;

  int get peakBufferedSamples => _detector.peakBufferedSamples;

  /// Starts a push-once continuous listening session without disk persistence.
  Future<bool> startSession() async {
    if (_disposed || _phase.isActive || _phase == VadSessionPhase.initializing) {
      return false;
    }

    _phase = VadSessionPhase.initializing;
    _errorMessage = null;
    _isPermissionPermanentlyDenied = false;
    _partialTranscript = '';
    _currentRms = 0.0;
    notifyListeners();

    try {
      final probe = audioProbe;
      if (probe != null) {
        var perm = await probe.checkPermission();
        if (perm == AudioPermissionState.denied) {
          perm = await probe.requestPermission();
        }
        if (_disposed) return false;
        if (perm == AudioPermissionState.permanentlyDenied) {
          _phase = VadSessionPhase.permissionDenied;
          _isPermissionPermanentlyDenied = true;
          _errorMessage =
              'Microphone permission is disabled in Android Settings. Open Settings to allow microphone access.';
          notifyListeners();
          return false;
        }
        if (perm == AudioPermissionState.denied) {
          _phase = VadSessionPhase.permissionDenied;
          _isPermissionPermanentlyDenied = false;
          _errorMessage =
              'Microphone permission is required for hands-free voice billing.';
          notifyListeners();
          return false;
        }
      }

      _decoderPrepared = await _decoder.prepare();
      final stream = _audioCapture.startPcmStream(
        sampleRate: _config.sampleRate,
      );
      _pcmSub = stream.listen(
        (Float32List chunk) {
          unawaited(_handleIncomingChunk(chunk));
        },
        onError: (Object err) {
          if (_disposed) return;
          if (err is SpeechPermissionDeniedException) {
            _phase = VadSessionPhase.permissionDenied;
            _isPermissionPermanentlyDenied = err.isPermanent;
            _errorMessage = err.message;
          } else if (err is SpeechCaptureException) {
            if (err.reason == SpeechCaptureFailureReason.permanentlyDenied ||
                err.reason == SpeechCaptureFailureReason.permissionDenied) {
              _phase = VadSessionPhase.permissionDenied;
              _isPermissionPermanentlyDenied =
                  err.reason == SpeechCaptureFailureReason.permanentlyDenied;
              _errorMessage = err.message;
            } else {
              _phase = VadSessionPhase.unavailable;
              _errorMessage = err.message;
            }
          } else {
            _phase = VadSessionPhase.unavailable;
            _errorMessage =
                'Microphone stream unavailable. Use Search, Mic push-to-talk, or Quick Items.';
          }
          _zeroAllVolatileBuffers();
          notifyListeners();
        },
        cancelOnError: false,
      );
      if (_disposed || _phase != VadSessionPhase.initializing) return false;
      _phase = VadSessionPhase.listening;
      notifyListeners();
      return true;
    } on SpeechPermissionDeniedException catch (err) {
      _phase = VadSessionPhase.permissionDenied;
      _errorMessage = err.message;
      notifyListeners();
      return false;
    } catch (_) {
      _phase = VadSessionPhase.error;
      _errorMessage = 'Failed to start hands-free VAD session.';
      _zeroAllVolatileBuffers();
      notifyListeners();
      return false;
    }
  }

  /// Pauses continuous capture, flushing any finished burst and zeroing RAM buffers.
  Future<void> pauseSession() async {
    if (_disposed ||
        (_phase != VadSessionPhase.listening &&
            _phase != VadSessionPhase.speech)) {
      return;
    }
    final flushed = _detector.flushActiveBurst();
    if (flushed != null && flushed.hasCompletedSegment) {
      await _finalizeSegment(flushed);
    }
    _residualSamples.clear();
    _currentRms = 0.0;
    _partialTranscript = '';
    _phase = VadSessionPhase.paused;
    notifyListeners();
  }

  /// Resumes continuous speech detection after [pauseSession].
  void resumeSession() {
    if (_disposed || _phase != VadSessionPhase.paused) return;
    _phase = VadSessionPhase.listening;
    notifyListeners();
  }

  /// Ends the continuous session, emits any trailing spoken burst, stops mic
  /// capture, and scrubs every PCM sample in RAM.
  Future<void> stopSession() async {
    if (_disposed || _phase == VadSessionPhase.idle) return;
    final flushed = _detector.flushActiveBurst();
    if (flushed != null && flushed.hasCompletedSegment) {
      await _finalizeSegment(flushed);
    }
    final sub = _pcmSub;
    _pcmSub = null;
    _zeroAllVolatileBuffers();
    if (_disposed) return;
    _phase = VadSessionPhase.idle;
    _currentRms = 0.0;
    _partialTranscript = '';
    if (_hasPendingDecoderSwap) {
      await _swapDecoder(_pendingDecoderPaths);
    } else {
      notifyListeners();
    }

    await sub?.cancel();
    try {
      await _audioCapture.stopPcmStream();
    } catch (_) {}
  }

  /// Aborts active microphone capture cleanly when app moves to background.
  Future<void> handleLifecycleState(AppLifecycleState state) async {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        // Ignore `inactive` and `initializing` so Android permission dialogs or
        // foreground voice overlays do not abort startup before capture begins.
        if (_phase.isActive) {
          await stopSession();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        break;
    }
  }

  /// Feeds an arbitrary-length PCM chunk synchronously/asynchronously into the VAD pipeline.
  Future<void> ingestPcmChunk(Float32List chunk) => _handleIncomingChunk(chunk);

  Future<void> _handleIncomingChunk(Float32List chunk) async {
    if (_disposed ||
        (_phase != VadSessionPhase.listening &&
            _phase != VadSessionPhase.speech)) {
      return;
    }

    final cleaned = denoiser != null ? denoiser!.processChunk(chunk) : chunk;
    if (cleaned.isEmpty) return;

    for (var i = 0; i < cleaned.length; i++) {
      _residualSamples.add(cleaned[i]);
    }

    final frameLen = _config.samplesPerFrame;
    while (_residualSamples.length >= frameLen) {
      final frame = Float32List(frameLen);
      for (var i = 0; i < frameLen; i++) {
        frame[i] = _residualSamples[i];
      }
      _residualSamples.removeRange(0, frameLen);

      final res = _detector.processFrame(frame);
      _currentRms = res.rms;

      if (res.startedBurst && _decoderPrepared) {
        _segmentStartedInDecoder = true;
        _decoder.startSegment();
      }
      if (res.isSpeechActive && _decoderPrepared) {
        if (!_segmentStartedInDecoder) {
          _segmentStartedInDecoder = true;
          _decoder.startSegment();
        }
        final partial = _decoder.acceptFrames(
          frame,
          sampleRate: _config.sampleRate,
        );
        if (partial.isNotEmpty) {
          _partialTranscript = partial;
        }
      }

      if (res.isSpeechActive && _phase != VadSessionPhase.speech) {
        _phase = VadSessionPhase.speech;
      } else if (!res.isSpeechActive && _phase == VadSessionPhase.speech) {
        _phase = VadSessionPhase.listening;
      }

      if (res.hasCompletedSegment) {
        await _finalizeSegment(res);
      }

      VoiceActivityDetector.scrubPcm(frame);
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _finalizeSegment(VadFrameResult res) async {
    final frames = res.completedSegmentFrames;
    if (frames == null || frames.isEmpty) return;

    var totalSamples = 0;
    if (_decoderPrepared && !_segmentStartedInDecoder) {
      _decoder.startSegment();
      for (final f in frames) {
        _decoder.acceptFrames(f, sampleRate: _config.sampleRate);
      }
    }
    _segmentStartedInDecoder = false;

    for (final f in frames) {
      totalSamples += f.length;
      VoiceActivityDetector.scrubPcm(f);
    }

    final decoded = _decoderPrepared
        ? (await _decoder.finishSegment()).trim()
        : '';
    _partialTranscript = '';

    final segment = VadSpeechSegment(
      segmentIndex: _nextSegmentIndex++,
      startOffsetMs: res.segmentStartOffsetMs,
      endOffsetMs: res.segmentEndOffsetMs,
      sampleCount: totalSamples,
      peakRms: res.segmentPeakRms,
      transcript: decoded,
      zeroedInRam: true,
    );
    _segments.add(segment);
    if (!_segmentStreamController.isClosed) {
      _segmentStreamController.add(segment);
    }
  }

  void _zeroAllVolatileBuffers() {
    _detector.resetBuffers();
    _residualSamples.clear();
    _segmentStartedInDecoder = false;
    denoiser?.reset();
  }

  void clearSegments() {
    _segments.clear();
    notifyListeners();
  }

  /// Idempotently closes audio capture, decoder resources, and stream controllers.
  Future<void> disposeController() async {
    if (_disposed) return;
    _disposed = true;
    await _pcmSub?.cancel();
    _pcmSub = null;
    try {
      await _audioCapture.stopPcmStream();
    } catch (_) {}
    _zeroAllVolatileBuffers();
    try {
      await _decoder.dispose();
    } catch (_) {}
    await _segmentStreamController.close();
    super.dispose();
  }

  @override
  void dispose() {
    if (!_disposed) {
      unawaited(disposeController());
      return;
    }
    super.dispose();
  }
}
