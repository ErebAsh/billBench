// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/services/hardware/hardware_peripherals_config_store.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pure 2×20 character-grid formatter for VFD/LCD customer pole displays (`Phase 111`).
abstract final class PoleDisplayFormatter {
  static const int columns = 20;
  static const int rows = 2;

  /// Converts `₹` (`U+20B9`) to ASCII `Rs.` and strips control/non-ASCII bytes
  /// so hardware VFD character ROMs never render garbled symbols or escape codes.
  static String sanitizeAscii(String raw, {bool collapseWhitespace = true}) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      if (rune == 0x20B9) {
        buffer.write('Rs.');
      } else if (rune == 0x09 || rune == 0x0A || rune == 0x0D) {
        buffer.write(' ');
      } else if (rune >= 0x20 && rune <= 0x7E) {
        buffer.writeCharCode(rune);
      }
    }
    final result = buffer.toString();
    if (!collapseWhitespace) return result;
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Pads or truncates [raw] to exact [width] ASCII characters (default `20`),
  /// preserving intentional column-alignment spaces.
  static String fitLine(String raw, {int width = columns}) {
    final clean = sanitizeAscii(raw, collapseWhitespace: false);
    if (clean.length >= width) {
      return clean.substring(0, width);
    }
    return clean.padRight(width);
  }

  /// Formats a two-column line padded with spaces to exact [width] (`20` chars),
  /// preserving [right] intact whenever possible.
  static String formatTwoColumn(
    String left,
    String right, {
    int width = columns,
  }) {
    final cleanRight = sanitizeAscii(right);
    if (cleanRight.length >= width) {
      return cleanRight.substring(0, width);
    }
    final cleanLeft = sanitizeAscii(left);
    if (cleanLeft.isEmpty) {
      return cleanRight.padLeft(width);
    }
    final maxLeft = width - cleanRight.length - 1;
    if (maxLeft <= 0) {
      return cleanRight.padLeft(width);
    }
    final clippedLeft = cleanLeft.length > maxLeft
        ? cleanLeft.substring(0, maxLeft)
        : cleanLeft;
    final spaces = width - clippedLeft.length - cleanRight.length;
    return '$clippedLeft${' ' * spaces}$cleanRight';
  }

  /// Centers [raw] within [width] spaces (`20` chars).
  static String centerLine(String raw, {int width = columns}) {
    final clean = sanitizeAscii(raw);
    if (clean.length >= width) {
      return clean.substring(0, width);
    }
    final leftPad = (width - clean.length) ~/ 2;
    final rightPad = width - clean.length - leftPad;
    return '${' ' * leftPad}$clean${' ' * rightPad}';
  }

  /// Word-wraps [raw] across up to [maxLines] lines of [width] chars each,
  /// hard-splitting oversized tokens and padding unused lines to fixed width.
  static List<String> wrapLines(
    String raw, {
    int width = columns,
    int maxLines = rows,
  }) {
    final clean = sanitizeAscii(raw);
    if (clean.isEmpty) {
      return List<String>.filled(maxLines, ' ' * width);
    }

    final words = clean.split(' ');
    final lines = <String>[];
    var current = StringBuffer();

    for (final word in words) {
      if (lines.length >= maxLines) break;
      if (word.length > width) {
        if (current.isNotEmpty) {
          lines.add(current.toString().padRight(width));
          current = StringBuffer();
          if (lines.length >= maxLines) break;
        }
        var offset = 0;
        while (offset < word.length && lines.length < maxLines) {
          final end =
              (offset + width) > word.length ? word.length : offset + width;
          final chunk = word.substring(offset, end);
          if (end < word.length || lines.length == maxLines - 1) {
            lines.add(chunk.padRight(width));
          } else {
            current.write(chunk);
          }
          offset = end;
        }
        continue;
      }

      if (current.isEmpty) {
        current.write(word);
      } else if (current.length + 1 + word.length <= width) {
        current
          ..write(' ')
          ..write(word);
      } else {
        lines.add(current.toString().padRight(width));
        current = StringBuffer(word);
      }
    }

    if (current.isNotEmpty && lines.length < maxLines) {
      lines.add(current.toString().padRight(width));
    }
    while (lines.length < maxLines) {
      lines.add(' ' * width);
    }
    return List<String>.unmodifiable(lines.take(maxLines));
  }

  /// Formats a two-line cart item & running bill total frame.
  static (String line1, String line2) formatCartLine({
    required String itemName,
    required String qtyLabel,
    required int lineTotalPaise,
    required int billTotalPaise,
  }) {
    final cleanItem = sanitizeAscii(itemName);
    final cleanQty = sanitizeAscii(qtyLabel);
    final leftLabel = cleanQty.isEmpty ? cleanItem : '$cleanItem $cleanQty';
    final lineAmount =
        sanitizeAscii(PaiseFormatter.format(lineTotalPaise, useGrouping: false));
    final totalAmount =
        sanitizeAscii(PaiseFormatter.format(billTotalPaise, useGrouping: false));

    return (
      formatTwoColumn(leftLabel, lineAmount),
      formatTwoColumn('TOTAL', totalAmount),
    );
  }

  /// Formats finalized checkout totals (and cash tendered if positive).
  static (String line1, String line2) formatCheckoutSummary({
    required int totalPaise,
    int cashTenderedPaise = 0,
  }) {
    final totalText =
        sanitizeAscii(PaiseFormatter.format(totalPaise, useGrouping: false));
    final line1 = formatTwoColumn('BILL TOTAL', totalText);
    final line2 = cashTenderedPaise > 0
        ? formatTwoColumn(
            'CASH PAID',
            sanitizeAscii(
              PaiseFormatter.format(cashTenderedPaise, useGrouping: false),
            ),
          )
        : centerLine('THANK YOU');
    return (line1, line2);
  }

  /// Formats idle welcome banner with centered shop name and `READY`.
  static (String line1, String line2) formatWelcome(String shopName) {
    final clean = sanitizeAscii(shopName);
    if (clean.isEmpty) {
      return (centerLine('BILLBENCH POS'), centerLine('WELCOME'));
    }
    return (centerLine(clean), centerLine('WELCOME'));
  }
}

/// Encodes 2×20 line pairs into ESC/POS VFD, CD5220, or AEDEX wire frames (`Phase 111`).
abstract final class PoleDisplayEncoder {
  static Uint8List encodeFrame({
    required String line1,
    required String line2,
    PoleDisplayProtocol protocol = PoleDisplayProtocol.escPosVfd,
    int brightness = HardwarePeripheralsConfig.defaultPoleBrightness,
  }) {
    final fitted1 = PoleDisplayFormatter.fitLine(line1);
    final fitted2 = PoleDisplayFormatter.fitLine(line2);
    final clampedBrightness = brightness.clamp(1, 4);

    switch (protocol) {
      case PoleDisplayProtocol.escPosVfd:
        final bytes = BytesBuilder()
          ..add(const <int>[0x1B, 0x40]) // ESC @ initialize
          ..add(const <int>[0x0C]) // CLR clear display
          ..add(<int>[0x1F, 0x58, clampedBrightness]) // US X n brightness
          ..add(const <int>[0x1F, 0x24, 0x01, 0x01]) // Cursor row 1 col 1
          ..add(ascii.encode(fitted1))
          ..add(const <int>[0x1F, 0x24, 0x01, 0x02]) // Cursor row 2 col 1
          ..add(ascii.encode(fitted2));
        return bytes.toBytes();

      case PoleDisplayProtocol.cd5220:
        final bytes = BytesBuilder()
          ..add(const <int>[0x0C]) // CLR
          ..add(const <int>[0x1B, 0x51, 0x41]) // ESC Q A <line1> CR
          ..add(ascii.encode(fitted1))
          ..add(const <int>[0x0D])
          ..add(const <int>[0x1B, 0x51, 0x42]) // ESC Q B <line2> CR
          ..add(ascii.encode(fitted2))
          ..add(const <int>[0x0D]);
        return bytes.toBytes();

      case PoleDisplayProtocol.aedex:
        return Uint8List.fromList(
          ascii.encode('!#1$fitted1\r!#2$fitted2\r'),
        );
    }
  }

  static Uint8List encodeClear({
    PoleDisplayProtocol protocol = PoleDisplayProtocol.escPosVfd,
  }) {
    return switch (protocol) {
      PoleDisplayProtocol.escPosVfd ||
      PoleDisplayProtocol.cd5220 =>
        Uint8List.fromList(const <int>[0x0C]),
      PoleDisplayProtocol.aedex => Uint8List.fromList(
          ascii.encode('!#1${' ' * 20}\r!#2${' ' * 20}\r'),
        ),
    };
  }
}

/// Hardware I/O seam for 2×20 serial pole displays (`Phase 111`).
abstract interface class PoleDisplayTransport {
  bool get isConnected;

  Future<void> connect(String deviceId, {int baudRate = 9600});

  Future<void> writeBytes(Uint8List bytes);

  Future<void> disconnect();
}

/// Serial-over-OTG [PoleDisplayTransport] delegating to [UsbScaleAdapter].
class UsbSerialPoleDisplayTransport implements PoleDisplayTransport {
  UsbSerialPoleDisplayTransport(this._usbAdapter);

  final UsbScaleAdapter _usbAdapter;
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(String deviceId, {int baudRate = 9600}) async {
    final permitted = await _usbAdapter.hasPermission(deviceId) ||
        await _usbAdapter.requestPermission(deviceId);
    if (!permitted) {
      throw const PeripheralFailure(
        'USB OTG permission denied for pole display.',
      );
    }
    await _usbAdapter.open(deviceId, baudRate: baudRate);
    _connected = true;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (!_connected) {
      throw const PeripheralFailure('Pole display is not connected.');
    }
    await _usbAdapter.writeBytes(bytes);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _usbAdapter.close();
  }
}

/// Shared Riverpod transport provider for customer pole display hardware.
final poleDisplayTransportProvider = Provider<PoleDisplayTransport>((Ref ref) {
  final simEnabled = ref.watch(
    simulatorModeProvider.select((SimulatorModeState s) => s.enabled),
  );
  if (simEnabled) {
    return ref.watch(virtualPeripheralsProvider).poleDisplay;
  }
  return UsbSerialPoleDisplayTransport(ref.watch(usbScaleAdapterProvider));
});

/// Reactive customer pole display controller (`Phase 111`).
final poleDisplayProvider =
    NotifierProvider<PoleDisplayNotifier, PoleDisplayState>(
  PoleDisplayNotifier.new,
);

/// Immutable 2×20 display mirror & connection state.
class PoleDisplayState {
  const PoleDisplayState({
    required this.config,
    this.line1 = '                    ',
    this.line2 = '                    ',
    this.isConnected = false,
    this.lastUpdatedAt,
    this.errorMessage,
  });

  final HardwarePeripheralsConfig config;
  final String line1;
  final String line2;
  final bool isConnected;
  final DateTime? lastUpdatedAt;
  final String? errorMessage;

  PoleDisplayState copyWith({
    HardwarePeripheralsConfig? config,
    String? line1,
    String? line2,
    bool? isConnected,
    Object? lastUpdatedAt = _sentinel,
    Object? errorMessage = _sentinel,
  }) {
    return PoleDisplayState(
      config: config ?? this.config,
      line1: line1 ?? this.line1,
      line2: line2 ?? this.line2,
      isConnected: isConnected ?? this.isConnected,
      lastUpdatedAt: identical(lastUpdatedAt, _sentinel)
          ? this.lastUpdatedAt
          : lastUpdatedAt as DateTime?,
      errorMessage: identical(errorMessage, _sentinel)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const Object _sentinel = Object();

class PoleDisplayNotifier extends Notifier<PoleDisplayState> {
  bool _mutatedLocally = false;

  @override
  PoleDisplayState build() {
    _mutatedLocally = false;
    unawaited(Future<void>.microtask(_loadConfig));
    return PoleDisplayState(
      config: HardwarePeripheralsConfig.defaults(
        updatedAt: ref.read(appClockProvider).now(),
      ),
    );
  }

  HardwarePeripheralsConfigStore get _store =>
      ref.read(hardwarePeripheralsConfigStoreProvider);
  PoleDisplayTransport get _transport => ref.read(poleDisplayTransportProvider);
  AppLogger get _logger => ref.read(appLoggerProvider);

  Future<void> _loadConfig() async {
    final loaded = await _store.load();
    if (!ref.mounted || _mutatedLocally) return;
    state = state.copyWith(config: loaded);
  }

  Future<void> connect(
    String deviceId, {
    String? deviceName,
    int? baudRate,
    PoleDisplayProtocol? protocol,
  }) async {
    _mutatedLocally = true;
    final nextConfig = state.config.copyWith(
      poleDisplayEnabled: true,
      poleDeviceId: deviceId,
      poleDeviceName: deviceName,
      poleBaudRate: baudRate,
      poleProtocol: protocol,
      updatedAt: ref.read(appClockProvider).now(),
    );
    await _store.save(nextConfig);
    try {
      await _transport.connect(deviceId, baudRate: nextConfig.poleBaudRate);
      if (!ref.mounted) return;
      state = state.copyWith(
        config: nextConfig,
        isConnected: true,
        errorMessage: null,
      );
    } on AppFailure catch (failure) {
      if (!ref.mounted) return;
      state = state.copyWith(
        config: nextConfig,
        isConnected: false,
        errorMessage: failure.message,
      );
    }
  }

  Future<void> disconnect() async {
    await _transport.disconnect();
    if (!ref.mounted) return;
    state = state.copyWith(isConnected: false);
  }

  Future<void> showWelcome(String shopName) {
    final (l1, l2) = PoleDisplayFormatter.formatWelcome(shopName);
    return showLines(l1, l2);
  }

  Future<void> showCartLine({
    required String itemName,
    required String qtyLabel,
    required int lineTotalPaise,
    required int billTotalPaise,
  }) {
    final (l1, l2) = PoleDisplayFormatter.formatCartLine(
      itemName: itemName,
      qtyLabel: qtyLabel,
      lineTotalPaise: lineTotalPaise,
      billTotalPaise: billTotalPaise,
    );
    return showLines(l1, l2);
  }

  Future<void> showCheckoutTotal({
    required int totalPaise,
    int cashTenderedPaise = 0,
  }) {
    final (l1, l2) = PoleDisplayFormatter.formatCheckoutSummary(
      totalPaise: totalPaise,
      cashTenderedPaise: cashTenderedPaise,
    );
    return showLines(l1, l2);
  }

  Future<void> showWrappedMessage(String message) {
    final wrapped = PoleDisplayFormatter.wrapLines(message);
    return showLines(wrapped[0], wrapped[1]);
  }

  Future<void> showLines(String line1, String line2) async {
    final fitted1 = PoleDisplayFormatter.fitLine(line1);
    final fitted2 = PoleDisplayFormatter.fitLine(line2);
    final now = ref.read(appClockProvider).now();

    if (ref.mounted) {
      state = state.copyWith(
        line1: fitted1,
        line2: fitted2,
        lastUpdatedAt: now,
        errorMessage: null,
      );
    }

    if (!state.config.poleDisplayEnabled || !_transport.isConnected) {
      return;
    }

    try {
      final bytes = PoleDisplayEncoder.encodeFrame(
        line1: fitted1,
        line2: fitted2,
        protocol: state.config.poleProtocol,
        brightness: state.config.poleBrightness,
      );
      await _transport.writeBytes(bytes);
    } on Object catch (error) {
      unawaited(
        _logger.warning('pole_display', 'Pole display write failed', error: error),
      );
      if (ref.mounted) {
        state = state.copyWith(
          errorMessage: error is AppFailure
              ? error.message
              : 'Pole display write failed.',
        );
      }
    }
  }

  Future<void> clear() async {
    final now = ref.read(appClockProvider).now();
    if (ref.mounted) {
      state = state.copyWith(
        line1: ' ' * PoleDisplayFormatter.columns,
        line2: ' ' * PoleDisplayFormatter.columns,
        lastUpdatedAt: now,
      );
    }
    if (!state.config.poleDisplayEnabled || !_transport.isConnected) {
      return;
    }
    try {
      await _transport.writeBytes(
        PoleDisplayEncoder.encodeClear(protocol: state.config.poleProtocol),
      );
    } on Object catch (_) {
      // Non-blocking hardware clear.
    }
  }
}
