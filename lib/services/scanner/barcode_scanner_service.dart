// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/time/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Lifecycle and permission states of [BarcodeScannerService].
enum ScannerStatus {
  idle,
  starting,
  running,
  paused,
  permissionDenied,
  error,
  disposed,
}

/// Typed marker exception thrown by hardware adapters when camera permission
/// is denied or revoked.
class ScannerPermissionDeniedException implements Exception {
  const ScannerPermissionDeniedException([
    this.message = 'Camera permission is required to scan barcodes.',
  ]);

  final String message;
}

/// Hardware seam decoupling [BarcodeScannerService] from platform camera views
/// so debounce, torch, and lifecycle rules can be unit-tested deterministically.
abstract interface class ScannerHardwareController {
  bool get isTorchEnabled;

  Future<void> start();

  Future<void> pause();

  Future<void> stop();

  Future<void> toggleTorch();

  Future<void> dispose();
}

/// Production [ScannerHardwareController] backed by [MobileScannerController].
class MobileScannerHardwareAdapter implements ScannerHardwareController {
  MobileScannerHardwareAdapter({MobileScannerController? controller})
      : controller = controller ??
            MobileScannerController(
              autoStart: false,
              facing: CameraFacing.back,
              detectionSpeed: DetectionSpeed.normal,
              formats: BarcodeScannerService.supportedFormats,
            );

  final MobileScannerController controller;

  @override
  bool get isTorchEnabled => controller.value.torchState == TorchState.on;

  @override
  Future<void> start() async {
    try {
      await controller.start();
    } on MobileScannerException catch (error) {
      if (error.errorCode == MobileScannerErrorCode.permissionDenied) {
        throw ScannerPermissionDeniedException(
          error.errorDetails?.message ??
              'Camera permission was denied. Enable camera access to scan.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> stop() => controller.stop();

  @override
  Future<void> toggleTorch() => controller.toggleTorch();

  @override
  Future<void> dispose() => controller.dispose();
}

/// Coordinates rear-camera lifecycle, torch control, permission recovery, and
/// ~1200 ms duplicate-frame debounce (`F7`).
class BarcodeScannerService extends ChangeNotifier {
  BarcodeScannerService({
    ScannerHardwareController? hardware,
    this.clock = const SystemClock(),
    this.debounceWindow = defaultDebounceWindow,
  }) : hardware = hardware ?? MobileScannerHardwareAdapter();

  static const Duration defaultDebounceWindow = Duration(milliseconds: 1200);

  static const List<BarcodeFormat> supportedFormats = <BarcodeFormat>[
    BarcodeFormat.code128,
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
  ];

  final ScannerHardwareController hardware;
  final AppClock clock;
  final Duration debounceWindow;

  ScannerStatus _status = ScannerStatus.idle;
  String? _errorMessage;
  String? _lastAcceptedCode;
  DateTime? _lastAcceptedAt;
  bool _isDisposed = false;

  ScannerStatus get status => _status;
  String? get errorMessage => _errorMessage;
  bool get torchEnabled => !_isDisposed && hardware.isTorchEnabled;
  String? get lastAcceptedCode => _lastAcceptedCode;

  /// Starts camera hardware if idle, paused, or recovering from an error.
  Future<void> start() async {
    if (_isDisposed ||
        _status == ScannerStatus.running ||
        _status == ScannerStatus.starting) {
      return;
    }

    _status = ScannerStatus.starting;
    _errorMessage = null;
    notifyListeners();

    try {
      await hardware.start();
      if (_isDisposed) return;
      _status = ScannerStatus.running;
      _errorMessage = null;
      notifyListeners();
    } on ScannerPermissionDeniedException catch (error) {
      if (_isDisposed) return;
      _status = ScannerStatus.permissionDenied;
      _errorMessage = error.message;
      notifyListeners();
    } on MobileScannerException catch (error) {
      if (_isDisposed) return;
      if (error.errorCode == MobileScannerErrorCode.permissionDenied) {
        _status = ScannerStatus.permissionDenied;
        _errorMessage =
            error.errorDetails?.message ?? 'Camera permission was denied.';
      } else {
        _status = ScannerStatus.error;
        _errorMessage =
            error.errorDetails?.message ?? 'Unable to start rear camera.';
      }
      notifyListeners();
    } catch (_) {
      if (_isDisposed) return;
      _status = ScannerStatus.error;
      _errorMessage = 'Unable to start rear camera.';
      notifyListeners();
    }
  }

  /// Pauses camera frames cleanly without tearing down widget state.
  Future<void> pause() async {
    if (_isDisposed || _status != ScannerStatus.running) {
      return;
    }

    try {
      await hardware.pause();
    } catch (_) {
      // Ignore transient platform pause errors while backgrounding.
    }
    if (_isDisposed) return;
    _status = ScannerStatus.paused;
    notifyListeners();
  }

  /// Resumes camera capture when returning to foreground or expanding viewport.
  Future<void> resume() {
    if (_isDisposed || _status == ScannerStatus.running) {
      return Future<void>.value();
    }
    return start();
  }

  /// Toggles rear camera flash while running.
  Future<void> toggleTorch() async {
    if (_isDisposed || _status != ScannerStatus.running) {
      return;
    }
    try {
      await hardware.toggleTorch();
      if (!_isDisposed) {
        notifyListeners();
      }
    } catch (_) {
      // Torch may be unavailable on some devices; keep scanner running.
    }
  }

  /// Evaluates a raw scanned [code] against the ~1200 ms duplicate-frame window.
  ///
  /// Returns the trimmed code when accepted, or `null` when suppressed.
  String? handleDetectedCode(String? raw) {
    if (_isDisposed || _status == ScannerStatus.paused) {
      return null;
    }

    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    final now = clock.now();
    if (_lastAcceptedCode == trimmed && _lastAcceptedAt != null) {
      final elapsed = now.difference(_lastAcceptedAt!);
      if (elapsed < debounceWindow) {
        return null;
      }
    }

    _lastAcceptedCode = trimmed;
    _lastAcceptedAt = now;
    return trimmed;
  }

  /// Extracts the first non-empty code from a [BarcodeCapture] frame.
  String? handleCapture(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final accepted = handleDetectedCode(barcode.rawValue);
      if (accepted != null) {
        return accepted;
      }
    }
    return null;
  }

  /// Clears duplicate-frame memory so the next scan is accepted immediately.
  void resetDebounce() {
    _lastAcceptedCode = null;
    _lastAcceptedAt = null;
  }

  /// Idempotently releases camera hardware resources.
  Future<void> disposeService() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _status = ScannerStatus.disposed;
    try {
      await hardware.dispose();
    } catch (_) {
      // Ignore platform dispose races during route teardown.
    }
    super.dispose();
  }

  @override
  void dispose() {
    if (!_isDisposed) {
      _isDisposed = true;
      _status = ScannerStatus.disposed;
      unawaited(
        hardware.dispose().catchError((Object _) {
          // Ignore platform dispose races during route teardown.
        }),
      );
    }
    super.dispose();
  }
}
