// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/services/hardware/hardware_peripherals_config_store.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Outcome classification for RJ11 cash drawer kick attempts (`Phase 111`).
enum CashDrawerKickStatus {
  kicked,
  skippedNonCash,
  skippedDisabled,
  unconfigured,
  failed,
}

/// Result returned by [CashDrawerService] / [CashDrawerNotifier].
class CashDrawerKickResult {
  const CashDrawerKickResult({
    required this.status,
    required this.bytesSent,
    this.message,
  });

  final CashDrawerKickStatus status;
  final int bytesSent;
  final String? message;

  bool get didKick => status == CashDrawerKickStatus.kicked;
}

/// Transport seam sending raw `ESC p` bytes to the active thermal printer
/// (LAN TCP 9100 or Bluetooth SPP) (`Phase 111`).
abstract interface class CashDrawerTransport {
  bool get isConfigured;

  Future<void> sendBytes(Uint8List bytes);
}

/// Default transport routing RJ11 pulses to the active LAN or Bluetooth printer.
class PrinterBackedCashDrawerTransport implements CashDrawerTransport {
  const PrinterBackedCashDrawerTransport({
    required this.lanConfig,
    required this.bluetoothTransport,
  });

  final LanPrinterConfig lanConfig;
  final BluetoothThermalTransport bluetoothTransport;

  @override
  bool get isConfigured =>
      (lanConfig.enabled && lanConfig.isValid) ||
      bluetoothTransport.isConfigured;

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (lanConfig.enabled && lanConfig.isValid) {
      final lan = RawSocketPrinter(host: lanConfig.host, port: lanConfig.port);
      await lan.sendBytes(bytes);
      return;
    }
    if (bluetoothTransport.isConfigured) {
      await bluetoothTransport.sendBytes(bytes);
      return;
    }
    throw const PeripheralFailure(
      'No LAN or Bluetooth thermal printer configured for RJ11 drawer kick.',
    );
  }
}

/// Encodes standard ESC/POS RJ11 drawer kick pulses (`ESC p m t1 t2`) (`Phase 111`).
abstract final class EscPosCashDrawerEncoder {
  /// Encodes a single `ESC p` kick pulse (`[0x1B, 0x70, pin, t1, t2]`).
  ///
  /// `t1` and `t2` encode durations in units of `2 ms` (`1..255`, i.e. `2..510 ms`).
  static Uint8List encodeKickPulse({
    CashDrawerPin pin = CashDrawerPin.pin2,
    int onTimeMs = HardwarePeripheralsConfig.defaultPulseOnMs,
    int offTimeMs = HardwarePeripheralsConfig.defaultPulseOffMs,
  }) {
    if (onTimeMs < HardwarePeripheralsConfig.minPulseMs ||
        onTimeMs > HardwarePeripheralsConfig.maxPulseMs) {
      throw const ValidationFailure(
        'Cash drawer ON pulse must be between 2 ms and 510 ms.',
      );
    }
    if (offTimeMs < HardwarePeripheralsConfig.minPulseMs ||
        offTimeMs > HardwarePeripheralsConfig.maxPulseMs) {
      throw const ValidationFailure(
        'Cash drawer OFF pulse must be between 2 ms and 510 ms.',
      );
    }
    final t1 = (onTimeMs ~/ 2).clamp(1, 255);
    final t2 = (offTimeMs ~/ 2).clamp(1, 255);
    return Uint8List.fromList(<int>[0x1B, 0x70, pin.wireCode, t1, t2]);
  }

  /// Encodes consecutive `Pin 2` and `Pin 5` kick pulses for clone printers.
  static Uint8List encodeDualPinKick({
    int onTimeMs = HardwarePeripheralsConfig.defaultPulseOnMs,
    int offTimeMs = HardwarePeripheralsConfig.defaultPulseOffMs,
  }) {
    final p2 = encodeKickPulse(
      pin: CashDrawerPin.pin2,
      onTimeMs: onTimeMs,
      offTimeMs: offTimeMs,
    );
    final p5 = encodeKickPulse(
      pin: CashDrawerPin.pin5,
      onTimeMs: onTimeMs,
      offTimeMs: offTimeMs,
    );
    return Uint8List.fromList(<int>[...p2, ...p5]);
  }

  /// Encodes kick bytes matching [config] (`single-pin` vs `dual-pin`).
  static Uint8List encodeForConfig(HardwarePeripheralsConfig config) {
    config.validate();
    if (config.dualPinPulse) {
      return encodeDualPinKick(
        onTimeMs: config.pulseOnMs,
        offTimeMs: config.pulseOffMs,
      );
    }
    return encodeKickPulse(
      pin: config.drawerPin,
      onTimeMs: config.pulseOnMs,
      offTimeMs: config.pulseOffMs,
    );
  }
}

/// Shared Riverpod transport provider for cash drawer kick commands.
final cashDrawerTransportProvider = Provider<CashDrawerTransport>((Ref ref) {
  final simEnabled = ref.watch(
    simulatorModeProvider.select((SimulatorModeState s) => s.enabled),
  );
  if (simEnabled) {
    return ref.watch(virtualPeripheralsProvider).cashDrawer;
  }
  final lanConfig = ref.watch(lanPrinterConfigProvider);
  final btTransport = ref.watch(bluetoothThermalTransportProvider);
  return PrinterBackedCashDrawerTransport(
    lanConfig: lanConfig,
    bluetoothTransport: btTransport,
  );
});

/// Reactive cash drawer controller exposing checkout auto-kick and PIN-gated
/// manual drawer open (`Phase 111`).
final cashDrawerProvider =
    NotifierProvider<CashDrawerNotifier, CashDrawerState>(
  CashDrawerNotifier.new,
);

/// Immutable UI/diagnostics snapshot for the cash drawer controller.
class CashDrawerState {
  const CashDrawerState({
    required this.config,
    this.isBusy = false,
    this.lastKickAt,
    this.lastResult,
    this.totalKicksThisSession = 0,
  });

  final HardwarePeripheralsConfig config;
  final bool isBusy;
  final DateTime? lastKickAt;
  final CashDrawerKickResult? lastResult;
  final int totalKicksThisSession;

  CashDrawerState copyWith({
    HardwarePeripheralsConfig? config,
    bool? isBusy,
    Object? lastKickAt = _sentinel,
    Object? lastResult = _sentinel,
    int? totalKicksThisSession,
  }) {
    return CashDrawerState(
      config: config ?? this.config,
      isBusy: isBusy ?? this.isBusy,
      lastKickAt: identical(lastKickAt, _sentinel)
          ? this.lastKickAt
          : lastKickAt as DateTime?,
      lastResult: identical(lastResult, _sentinel)
          ? this.lastResult
          : lastResult as CashDrawerKickResult?,
      totalKicksThisSession:
          totalKicksThisSession ?? this.totalKicksThisSession,
    );
  }
}

const Object _sentinel = Object();

class CashDrawerNotifier extends Notifier<CashDrawerState> {
  bool _mutatedLocally = false;

  @override
  CashDrawerState build() {
    _mutatedLocally = false;
    unawaited(Future<void>.microtask(_loadConfig));
    return CashDrawerState(
      config: HardwarePeripheralsConfig.defaults(
        updatedAt: ref.read(appClockProvider).now(),
      ),
    );
  }

  HardwarePeripheralsConfigStore get _store =>
      ref.read(hardwarePeripheralsConfigStoreProvider);
  CashDrawerTransport get _transport => ref.read(cashDrawerTransportProvider);
  AppLogger get _logger => ref.read(appLoggerProvider);

  Future<void> _loadConfig() async {
    final loaded = await _store.load();
    if (!ref.mounted || _mutatedLocally) return;
    state = state.copyWith(config: loaded);
  }

  /// Sends an automatic RJ11 kick pulse when a finalized bill includes cash
  /// (`cashPaise > 0`). Never throws so checkout completion is never blocked.
  Future<CashDrawerKickResult> kickOnCashCheckout({
    required int cashPaise,
  }) async {
    if (cashPaise <= 0) {
      const result = CashDrawerKickResult(
        status: CashDrawerKickStatus.skippedNonCash,
        bytesSent: 0,
        message: 'Skipped drawer kick (no cash tender).',
      );
      if (ref.mounted) state = state.copyWith(lastResult: result);
      return result;
    }

    if (!state.config.autoKickOnCashSale) {
      const result = CashDrawerKickResult(
        status: CashDrawerKickStatus.skippedDisabled,
        bytesSent: 0,
        message: 'Auto-kick on cash sale is disabled.',
      );
      if (ref.mounted) state = state.copyWith(lastResult: result);
      return result;
    }

    return _dispatchKick(reason: 'cash_checkout');
  }

  /// Verifies the shopkeeper [pin] via [PinSessionNotifier] (enforcing lockout
  /// cooldowns) before sending an RJ11 kick pulse (`Phase 111`).
  Future<CashDrawerKickResult> openManuallyWithPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Shopkeeper PIN is required.');
    }

    final attempt =
        await ref.read(pinSessionProvider.notifier).verifyAndUnlock(trimmed);
    switch (attempt) {
      case PinAttemptLockedOut(:final remainingSeconds):
        throw AuthFailure(
          'PIN locked out. Try again in ${remainingSeconds}s.',
        );
      case PinAttemptWrongPin(:final cooldownSeconds):
        if (cooldownSeconds > 0) {
          throw AuthFailure(
            'Incorrect PIN. Cooldown active (${cooldownSeconds}s).',
          );
        }
        throw const AuthFailure('Incorrect shopkeeper PIN.');
      case PinAttemptSuccess():
        break;
    }

    final result = await _dispatchKick(reason: 'manual_pin_open');
    unawaited(
      _logger.info(
        'cash_drawer',
        'Manual cash drawer open status=${result.status.name}',
      ),
    );
    return result;
  }

  Future<void> updateSettings({
    bool? autoKickOnCashSale,
    CashDrawerPin? drawerPin,
    bool? dualPinPulse,
    int? pulseOnMs,
    int? pulseOffMs,
  }) async {
    _mutatedLocally = true;
    final next = state.config.copyWith(
      autoKickOnCashSale: autoKickOnCashSale,
      drawerPin: drawerPin,
      dualPinPulse: dualPinPulse,
      pulseOnMs: pulseOnMs,
      pulseOffMs: pulseOffMs,
      updatedAt: ref.read(appClockProvider).now(),
    );
    await _store.save(next);
    if (!ref.mounted) return;
    state = state.copyWith(config: next);
  }

  Future<CashDrawerKickResult> _dispatchKick({required String reason}) async {
    if (!_transport.isConfigured) {
      const result = CashDrawerKickResult(
        status: CashDrawerKickStatus.unconfigured,
        bytesSent: 0,
        message: 'No thermal printer paired for cash drawer kick.',
      );
      if (ref.mounted) state = state.copyWith(lastResult: result);
      return result;
    }

    if (ref.mounted) state = state.copyWith(isBusy: true);

    try {
      final bytes = EscPosCashDrawerEncoder.encodeForConfig(state.config);
      await _transport.sendBytes(bytes);
      final now = ref.read(appClockProvider).now();
      final result = CashDrawerKickResult(
        status: CashDrawerKickStatus.kicked,
        bytesSent: bytes.length,
        message: 'Cash drawer kicked ($reason).',
      );
      if (ref.mounted) {
        state = state.copyWith(
          isBusy: false,
          lastKickAt: now,
          lastResult: result,
          totalKicksThisSession: state.totalKicksThisSession + 1,
        );
      }
      return result;
    } on Object catch (error) {
      unawaited(
        _logger.warning(
          'cash_drawer',
          'Cash drawer kick failed ($reason)',
          error: error,
        ),
      );
      final result = CashDrawerKickResult(
        status: CashDrawerKickStatus.failed,
        bytesSent: 0,
        message: error is AppFailure ? error.message : 'Cash drawer kick failed.',
      );
      if (ref.mounted) {
        state = state.copyWith(isBusy: false, lastResult: result);
      }
      return result;
    }
  }
}
