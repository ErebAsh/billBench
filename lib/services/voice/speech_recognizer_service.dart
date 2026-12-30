// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/os_stt_fallback_engine.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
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

/// Shared Riverpod provider for offline-first push-to-talk voice recognition (`ADR-008`).
final speechRecognizerServiceProvider =
    Provider.autoDispose<SpeechRecognizerService>((Ref ref) {
  final service = SpeechRecognizerService(
    primaryEngine: OnDeviceSttEngine(),
    fallbackEngine: OsSttFallbackEngine(),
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
/// - Surfaces explicit privacy disclosure whenever [fallbackEngine] (`speech_to_text`)
///   is active (`SECURITY.md §3.2`).
/// - Strictly push-to-talk in RAM (`0` audio files persisted to disk) and auto-cancels
///   on app backgrounding.
class SpeechRecognizerService extends ChangeNotifier {
  SpeechRecognizerService({
    required this.primaryEngine,
    required this.fallbackEngine,
  });

  static const String defaultOnlineFallbackNotice =
      'Using Android OS speech service because offline voice model is unavailable. Audio may be processed online by your device provider.';

  final SpeechEngineDriver primaryEngine;
  final SpeechEngineDriver fallbackEngine;

  SpeechEngineState _status = SpeechEngineState.idle;
  SpeechEngineDriver? _activeEngine;
  String _partialTranscript = '';
  String? _errorMessage;
  bool _isDisposed = false;

  SpeechRecognitionOutcome? _lastCompletedOutcome;

  SpeechEngineState get status => _status;
  String get partialTranscript => _partialTranscript;
  String? get errorMessage => _errorMessage;
  bool get isListening => _status == SpeechEngineState.listening;
  bool get isOnlineFallbackActive => _activeEngine?.isOnlineFallback ?? false;
  String? get activePrivacyNotice =>
      isOnlineFallbackActive ? defaultOnlineFallbackNotice : null;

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
    _lastCompletedOutcome = null;
    notifyListeners();

    final fb = fallbackEngine;
    if (fb is OsSttFallbackEngine) {
      fb.onPlatformSessionEnded = _handleOsSessionEnded;
    }

    SpeechEngineDriver? selected;
    try {
      if (await primaryEngine.isAvailable()) {
        selected = primaryEngine;
      } else if (await fallbackEngine.isAvailable()) {
        selected = fallbackEngine;
      }
    } on SpeechPermissionDeniedException catch (error) {
      return _failPermission(error.message);
    } catch (_) {
      selected = null;
    }

    if (_isDisposed) return false;
    if (selected == null) {
      _activeEngine = null;
      _status = SpeechEngineState.unavailable;
      _errorMessage =
          'Voice recognition is unavailable on this device. Use Search or Quick Items.';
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
      return _failPermission(error.message);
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
  }

  /// Immediately stops mic capture and releases RAM audio state when app backgrounds.
  Future<void> handleLifecycleState(AppLifecycleState lifecycleState) async {
    switch (lifecycleState) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (_status == SpeechEngineState.listening ||
            _status == SpeechEngineState.initializing) {
          await cancelListening();
        }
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
      await primaryEngine.dispose();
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

  bool _failPermission(String message) {
    if (_isDisposed) return false;
    _activeEngine = null;
    _partialTranscript = '';
    _lastCompletedOutcome = null;
    _status = SpeechEngineState.permissionDenied;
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
  }
}
