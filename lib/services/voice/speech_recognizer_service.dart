// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/os_stt_fallback_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef SpeechPartialCallback = void Function(String partialTranscript);

/// Lifecycle and availability states of [SpeechRecognizerService] (`T12`, `ADR-008`).
enum SpeechEngineState {
  idle,
  initializing,
  listening,
  processing,
  permissionDenied,
  unavailable,
  error,
  disposed,
}

/// Typed exception thrown by speech engines when `RECORD_AUDIO` permission is denied.
class SpeechPermissionDeniedException implements Exception {
  const SpeechPermissionDeniedException([
    this.message =
        'Microphone permission is required for voice billing. You can keep using Search & Quick Items.',
    this.isPermanent = false,
  ]);

  final String message;
  final bool isPermanent;
}

/// Completed push-to-talk speech recognition result (`ADR-008`, `SECURITY.md §3.2`).
class SpeechRecognitionOutcome {
  const SpeechRecognitionOutcome({
    required this.transcript,
    required this.usedOnlineFallback,
    required this.engineLabel,
    this.privacyNotice,
  });

  final String transcript;
  final bool usedOnlineFallback;
  final String engineLabel;
  final String? privacyNotice;
}

/// Pluggable STT engine seam implemented by offline [OnDeviceSttEngine] and
/// OS [OsSttFallbackEngine].
abstract interface class SpeechEngineDriver {
  String get engineLabel;

  /// True when audio may be routed to OS/cloud recognition services (`SECURITY.md §3.2`).
  bool get isOnlineFallback;

  Future<bool> isAvailable();

  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  });

  Future<String> stopListening();

  Future<void> cancel();

  Future<void> dispose();
}

/// Shared Riverpod provider for offline-first push-to-talk voice recognition (`ADR-008`, `Phase 152`).
///
/// Kept non-autoDispose so bottom sheets, permission prompts, and `ref.read()`
/// callers (e.g. `KhataVoiceSheet`, `VoiceVocabularyScreen`) never receive a
/// prematurely disposed engine instance. Mic capture remains strictly push-to-talk
/// and cancels immediately on stop or app backgrounding.
final speechRecognizerServiceProvider =
    Provider<SpeechRecognizerService>((Ref ref) {
  final initialPaths = ref.read(activeSherpaModelPathsProvider);
  final initialPref = ref.read(voiceEnginePreferenceProvider);
  final probe = ref.watch(nativeAudioProbeProvider);
  final service = SpeechRecognizerService(
    primaryEngine: OnDeviceSttEngine(modelPaths: initialPaths),
    fallbackEngine: OsSttFallbackEngine(audioProbe: probe),
    audioProbe: probe,
    allowOsFallback: initialPref != VoiceEnginePreference.forceOfflineOnly,
    preferOsFallback: initialPref == VoiceEnginePreference.forceOsFallback,
  );

  ref.listen<SherpaModelPaths?>(
    activeSherpaModelPathsProvider,
    (SherpaModelPaths? _, SherpaModelPaths? nextPaths) {
      service.updateBackendConfiguration(
        modelPaths: nextPaths,
        preference: ref.read(voiceEnginePreferenceProvider),
      );
    },
  );
  ref.listen<VoiceEnginePreference>(
    voiceEnginePreferenceProvider,
    (VoiceEnginePreference? _, VoiceEnginePreference nextPref) {
      service.updateBackendConfiguration(
        modelPaths: ref.read(activeSherpaModelPathsProvider),
        preference: nextPref,
      );
    },
  );

  ref.onDispose(() {
    unawaited(service.disposeService());
  });
  return service;
});

/// Push-to-talk offline-first speech recognition orchestrator (`T12`, `ADR-008`).
///
/// Guarantees:
/// - Prioritizes [primaryEngine] (`OnDeviceSttEngine`) so voice stays on-device.
/// - Supports zero-downtime switching between verified Sherpa packs and OS fallback (`Phase 152`).
/// - Surfaces explicit privacy disclosure whenever [fallbackEngine] (`speech_to_text`)
///   is active (`SECURITY.md §3.2`).
/// - Strictly push-to-talk in RAM (`0` audio files persisted to disk) and auto-cancels
///   on app backgrounding.
class SpeechRecognizerService extends ChangeNotifier {
  SpeechRecognizerService({
    SpeechEngineDriver? primaryEngine,
    required this.fallbackEngine,
    this.audioProbe,
    bool? allowOsFallback,
    bool? preferOsFallback,
  })  : _primaryEngine = primaryEngine ?? OnDeviceSttEngine(),
        _allowOsFallback = allowOsFallback ?? true,
        _preferOsFallback = preferOsFallback ?? false;

  static const String defaultOnlineFallbackNotice =
      'Using Android OS speech service because offline voice model is unavailable. Audio may be processed online by your device provider.';

  SpeechEngineDriver _primaryEngine;
  final SpeechEngineDriver fallbackEngine;
  final NativeAudioProbe? audioProbe;
  bool _allowOsFallback;
  bool _preferOsFallback;
  ({SherpaModelPaths? modelPaths, VoiceEnginePreference preference})?
      _pendingBackendUpdate;

  SpeechEngineState _status = SpeechEngineState.idle;
  SpeechEngineDriver? _activeEngine;
  String _partialTranscript = '';
  String? _errorMessage;
  bool _isPermissionPermanentlyDenied = false;
  bool _isDisposed = false;

  SpeechRecognitionOutcome? _lastCompletedOutcome;

  SpeechEngineDriver get primaryEngine => _primaryEngine;
  bool get allowOsFallback => _allowOsFallback;
  bool get preferOsFallback => _preferOsFallback;
  SpeechEngineState get status => _status;
  String get partialTranscript => _partialTranscript;
  String? get errorMessage => _errorMessage;
  bool get isPermissionPermanentlyDenied => _isPermissionPermanentlyDenied;
  bool get isListening => _status == SpeechEngineState.listening;
  bool get isOnlineFallbackActive =>
      (_activeEngine?.isOnlineFallback ?? false) || _preferOsFallback;
  String? get activePrivacyNotice =>
      isOnlineFallbackActive ? defaultOnlineFallbackNotice : null;

  /// Opens Android App Settings when `RECORD_AUDIO` was permanently denied.
  Future<bool> openMicSettings() async {
    final probe = audioProbe;
    if (probe == null) return false;
    return probe.openAppSettings();
  }

  /// Prompts for `RECORD_AUDIO` (or verifies an existing grant) before any
  /// engine starts, so the Android permission dialog appears even when the
  /// offline model path is selected.
  Future<void> _ensureMicPermission() async {
    final probe = audioProbe;
    if (probe == null) return;
    var permission = await probe.checkPermission();
    if (permission == AudioPermissionState.denied) {
      permission = await probe.requestPermission();
    }
    if (permission == AudioPermissionState.permanentlyDenied) {
      throw const SpeechPermissionDeniedException(
        'Microphone permission is disabled in Android Settings. Open Settings to allow microphone access.',
        true,
      );
    }
    if (permission == AudioPermissionState.denied) {
      throw const SpeechPermissionDeniedException();
    }
  }

  /// Launches Android's native foreground speech dialog (`RecognizerIntent`)
  /// when headless `SpeechRecognizer` is blocked on OEM/MIUI ROMs.
  Future<String?> recognizeViaAndroidSpeechSheet({
    String localeId = 'hi_IN',
    String? prompt,
  }) async {
    if (_isDisposed) return null;
    try {
      final result = await const MethodChannel('billbench/speech_intent')
          .invokeMethod<String>(
        'recognizeSpeech',
        <String, Object?>{
          'localeId': localeId,
          if (prompt != null && prompt.isNotEmpty) 'prompt': prompt,
        },
      );
      return result?.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException catch (err) {
      if (!_isDisposed) {
        _status = SpeechEngineState.error;
        _errorMessage = err.message ?? 'Android voice input is unavailable.';
        notifyListeners();
      }
      return null;
    }
  }

  /// Applies verified model pack or OS-fallback preference without dropping live UI state.
  void updateBackendConfiguration({
    required SherpaModelPaths? modelPaths,
    required VoiceEnginePreference preference,
  }) {
    if (_isDisposed) return;
    if (_status == SpeechEngineState.listening ||
        _status == SpeechEngineState.initializing ||
        _status == SpeechEngineState.processing) {
      _pendingBackendUpdate = (
        modelPaths: modelPaths,
        preference: preference,
      );
      return;
    }
    _applyBackendConfiguration(
      modelPaths: modelPaths,
      preference: preference,
    );
  }

  void _applyBackendConfiguration({
    required SherpaModelPaths? modelPaths,
    required VoiceEnginePreference preference,
  }) {
    _pendingBackendUpdate = null;
    final previousPrimary = _primaryEngine;
    _allowOsFallback = preference != VoiceEnginePreference.forceOfflineOnly;
    _preferOsFallback = preference == VoiceEnginePreference.forceOsFallback;

    final currentPaths =
        previousPrimary is OnDeviceSttEngine ? previousPrimary.modelPaths : null;
    final pathsChanged = !_sameModelPaths(currentPaths, modelPaths);
    if (pathsChanged) {
      _primaryEngine = OnDeviceSttEngine(modelPaths: modelPaths);
      if (!identical(previousPrimary, _activeEngine)) {
        unawaited(previousPrimary.dispose());
      }
    }
    notifyListeners();
  }

  void _flushPendingBackendUpdateIfIdle() {
    final pending = _pendingBackendUpdate;
    if (pending == null || _isDisposed) return;
    if (_status != SpeechEngineState.idle &&
        _status != SpeechEngineState.unavailable &&
        _status != SpeechEngineState.error) {
      return;
    }
    _applyBackendConfiguration(
      modelPaths: pending.modelPaths,
      preference: pending.preference,
    );
  }

  static bool _sameModelPaths(SherpaModelPaths? a, SherpaModelPaths? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return a.encoderPath == b.encoderPath &&
        a.decoderPath == b.decoderPath &&
        a.joinerPath == b.joinerPath &&
        a.tokensPath == b.tokensPath &&
        a.sampleRate == b.sampleRate &&
        a.modelType == b.modelType;
  }

  /// Consumes the outcome captured when OS speech ended automatically on pause.
  SpeechRecognitionOutcome? takeLastCompletedOutcome() {
    final out = _lastCompletedOutcome;
    _lastCompletedOutcome = null;
    return out;
  }

  /// Begins a single push-to-talk recognition session (`localeId`: e.g. `hi_IN` / `en_IN`).
  Future<bool> startListening({String localeId = 'hi_IN'}) async {
    if (_isDisposed ||
        _status == SpeechEngineState.listening ||
        _status == SpeechEngineState.initializing ||
        _status == SpeechEngineState.processing) {
      return false;
    }

    _status = SpeechEngineState.initializing;
    _partialTranscript = '';
    _errorMessage = null;
    _isPermissionPermanentlyDenied = false;
    _lastCompletedOutcome = null;
    notifyListeners();

    final fb = fallbackEngine;
    if (fb is OsSttFallbackEngine) {
      fb.onPlatformSessionEnded = _handleOsSessionEnded;
    }

    SpeechEngineDriver? selected;
    String? availabilityError;
    try {
      await _ensureMicPermission();
      if (_isDisposed) return false;
      if (_preferOsFallback) {
        if (await fallbackEngine.isAvailable()) {
          selected = fallbackEngine;
        }
      } else {
        var primaryReady = false;
        try {
          primaryReady = await _primaryEngine.isAvailable();
        } on SpeechPermissionDeniedException {
          rethrow;
        } catch (err) {
          if (err is SpeechCaptureException) {
            availabilityError = err.message;
          }
          primaryReady = false;
        }
        if (primaryReady) {
          selected = _primaryEngine;
        } else if (_allowOsFallback && await fallbackEngine.isAvailable()) {
          selected = fallbackEngine;
        }
      }
    } on SpeechPermissionDeniedException catch (error) {
      return _failPermission(
        error.message,
        isPermanent: error.isPermanent,
      );
    } on SpeechCaptureException catch (error) {
      availabilityError = error.message;
      selected = null;
    } catch (error) {
      availabilityError = error.toString();
      selected = null;
    }

    if (_isDisposed) return false;
    if (selected == null) {
      _activeEngine = null;
      _status = SpeechEngineState.unavailable;
      _errorMessage = availabilityError ??
          (!_allowOsFallback
              ? 'Offline Sherpa-ONNX model is missing or unverified. Import a voice pack in Settings > Offline Voice Models.'
              : 'Android Speech Recognition is unavailable (${fallbackEngine is OsSttFallbackEngine ? (fallbackEngine as OsSttFallbackEngine).lastErrorCode ?? 'no_service' : 'no_service'}). Tap Use Google Voice Sheet or check App Permissions.');
      notifyListeners();
      return false;
    }

    try {
      _activeEngine = selected;
      await selected.startListening(
        localeId: localeId,
        onPartialResult: (String partial) {
          if (_isDisposed || _status != SpeechEngineState.listening) return;
          _partialTranscript = partial;
          notifyListeners();
        },
      );
      if (_isDisposed) {
        await selected.cancel();
        return false;
      }
      _status = SpeechEngineState.listening;
      notifyListeners();
      return true;
    } on SpeechPermissionDeniedException catch (error) {
      return _failPermission(
        error.message,
        isPermanent: error.isPermanent,
      );
    } on SpeechCaptureException catch (error) {
      if (_isDisposed) return false;
      _activeEngine = null;
      _status = SpeechEngineState.error;
      _errorMessage = error.message;
      notifyListeners();
      return false;
    } catch (_) {
      if (_isDisposed) return false;
      _activeEngine = null;
      _status = SpeechEngineState.error;
      _errorMessage =
          'Unable to start microphone listening. Use Search or Quick Items.';
      notifyListeners();
      return false;
    }
  }

  /// Finishes push-to-talk capture, clears buffers, and returns final transcript + privacy state.
  Future<SpeechRecognitionOutcome?> stopListening() async {
    if (_isDisposed ||
        _status != SpeechEngineState.listening ||
        _activeEngine == null) {
      return null;
    }

    final engine = _activeEngine!;
    _status = SpeechEngineState.processing;
    notifyListeners();

    try {
      final rawTranscript = (await engine.stopListening()).trim();
      final transcript =
          rawTranscript.isNotEmpty ? rawTranscript : _partialTranscript.trim();
      if (_isDisposed) return null;

      _partialTranscript = '';
      _status = SpeechEngineState.idle;
      notifyListeners();
      _flushPendingBackendUpdateIfIdle();

      return SpeechRecognitionOutcome(
        transcript: transcript,
        usedOnlineFallback: engine.isOnlineFallback,
        engineLabel: engine.engineLabel,
        privacyNotice:
            engine.isOnlineFallback ? defaultOnlineFallbackNotice : null,
      );
    } on SpeechPermissionDeniedException catch (error) {
      _failPermission(error.message);
      return null;
    } catch (_) {
      if (_isDisposed) return null;
      _partialTranscript = '';
      _status = SpeechEngineState.error;
      _errorMessage = 'Could not process voice input. Please try again.';
      notifyListeners();
      return null;
    }
  }

  /// Aborts active listening immediately and zeroes all transient transcript buffers.
  Future<void> cancelListening() async {
    if (_isDisposed) return;
    final engine = _activeEngine;
    _partialTranscript = '';
    if (engine != null) {
      try {
        await engine.cancel();
      } catch (_) {
        // Ignore platform stop/cancel races during cleanup.
      }
    }
    if (_isDisposed) return;
    _status = SpeechEngineState.idle;
    notifyListeners();
    _flushPendingBackendUpdateIfIdle();
  }

  /// Immediately stops mic capture and releases RAM audio state when app backgrounds.
  Future<void> handleLifecycleState(AppLifecycleState lifecycleState) async {
    switch (lifecycleState) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        // Ignore `inactive` and `initializing` so Android permission prompts or
        // system speech sheets do not cancel mic startup mid-flight.
        if (_status == SpeechEngineState.listening) {
          await cancelListening();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        break;
    }
  }

  /// Idempotently releases primary and fallback STT drivers.
  Future<void> disposeService() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _status = SpeechEngineState.disposed;
    _partialTranscript = '';
    try {
      await _primaryEngine.dispose();
    } catch (_) {}
    try {
      await fallbackEngine.dispose();
    } catch (_) {}
    super.dispose();
  }

  @override
  void dispose() {
    if (!_isDisposed) {
      unawaited(disposeService());
      return;
    }
    super.dispose();
  }

  bool _failPermission(String message, {bool isPermanent = false}) {
    if (_isDisposed) return false;
    _activeEngine = null;
    _partialTranscript = '';
    _lastCompletedOutcome = null;
    _status = SpeechEngineState.permissionDenied;
    _isPermissionPermanentlyDenied = isPermanent;
    _errorMessage = message;
    notifyListeners();
    return false;
  }

  void _handleOsSessionEnded(String? errorCode) {
    if (_isDisposed || _status != SpeechEngineState.listening) return;
    final engine = _activeEngine;
    if (engine is! OsSttFallbackEngine) return;

    final transcript = engine.latestTranscript.isNotEmpty
        ? engine.latestTranscript
        : _partialTranscript.trim();

    if (errorCode == 'error_permission' && transcript.isEmpty) {
      _failPermission(
        'Microphone permission is required for voice billing. You can keep using Search & Quick Items.',
      );
      return;
    }

    _partialTranscript = '';
    if (transcript.isEmpty && errorCode != null && errorCode.isNotEmpty) {
      _status = SpeechEngineState.error;
      _errorMessage = switch (errorCode) {
        'error_network' || 'error_network_timeout' =>
          'OS speech service needs internet or an offline voice pack on this device. You can type or search items below.',
        'error_no_match' || 'error_speech_timeout' =>
          'Didn\'t catch any speech. Tap Speak and talk clearly near the mic.',
        'error_language_unavailable' || 'error_language_not_supported' =>
          'Selected voice language pack is missing on this phone. Switch shop language or install it in Android Speech Settings.',
        _ =>
          'Voice recognition error ($errorCode). Tap Speak to retry or type below.',
      };
      notifyListeners();
      return;
    }

    _lastCompletedOutcome = SpeechRecognitionOutcome(
      transcript: transcript,
      usedOnlineFallback: engine.isOnlineFallback,
      engineLabel: engine.engineLabel,
      privacyNotice:
          engine.isOnlineFallback ? defaultOnlineFallbackNotice : null,
    );
    _status = SpeechEngineState.idle;
    notifyListeners();
    _flushPendingBackendUpdateIfIdle();
  }
}
