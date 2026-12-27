// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/hardware_peripherals_config_store.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCashDrawerTransport implements CashDrawerTransport {
  bool configured = true;
  bool throwOnSend = false;
  final List<Uint8List> sentFrames = <Uint8List>[];

  @override
  bool get isConfigured => configured;

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (throwOnSend) {
      throw const PeripheralFailure('Printer offline');
    }
    sentFrames.add(bytes);
  }
}

class _FakePoleDisplayTransport implements PoleDisplayTransport {
  bool connected = false;
  bool throwOnWrite = false;
  String? openedDeviceId;
  int? openedBaudRate;
  final List<Uint8List> sentFrames = <Uint8List>[];

  @override
  bool get isConnected => connected;

  @override
  Future<void> connect(String deviceId, {int baudRate = 9600}) async {
    openedDeviceId = deviceId;
    openedBaudRate = baudRate;
    connected = true;
  }

  @override
  Future<void> disconnect() async {
    connected = false;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (throwOnWrite) {
      throw const PeripheralFailure('Serial write timeout');
    }
    sentFrames.add(bytes);
  }
}

void main() {
  group('HardwarePeripheralsConfig & store', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_periph_cfg_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists round-trip config and recovers from corrupt JSON', () async {
      final store =
          FileHardwarePeripheralsConfigStore(directoryProvider: () async => tempDir);
      final defaults = await store.load();
      expect(defaults.autoKickOnCashSale, isTrue);
      expect(defaults.drawerPin, CashDrawerPin.pin2);

      final custom = HardwarePeripheralsConfig(
        autoKickOnCashSale: false,
        drawerPin: CashDrawerPin.pin5,
        dualPinPulse: true,
        pulseOnMs: 120,
        pulseOffMs: 240,
        poleDisplayEnabled: true,
        poleProtocol: PoleDisplayProtocol.cd5220,
        poleDeviceId: '/dev/bus/usb/001/004',
        poleDeviceName: 'VFD 2x20',
        poleBaudRate: 19200,
        poleBrightness: 4,
        updatedAt: DateTime.utc(2026, 12, 27, 9, 0),
      );
      await store.save(custom);

      final reloaded = await store.load();
      expect(reloaded.autoKickOnCashSale, isFalse);
      expect(reloaded.drawerPin, CashDrawerPin.pin5);
      expect(reloaded.dualPinPulse, isTrue);
      expect(reloaded.poleProtocol, PoleDisplayProtocol.cd5220);
      expect(reloaded.poleBaudRate, 19200);
      expect(reloaded.poleBrightness, 4);

      final file = File(
        '${tempDir.path}${Platform.pathSeparator}${FileHardwarePeripheralsConfigStore.fileName}',
      );
      await file.writeAsString('{not-json');
      final fallback = await store.load();
      expect(fallback.drawerPin, CashDrawerPin.pin2);
    });

    test('rejects invalid pulse durations, baud rate, and brightness', () {
      final base = HardwarePeripheralsConfig.defaults();
      expect(
        () => base.copyWith(pulseOnMs: 1).validate(),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => base.copyWith(pulseOffMs: 600).validate(),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => base.copyWith(poleBaudRate: 1111).validate(),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => base.copyWith(poleBrightness: 5).validate(),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('EscPosCashDrawerEncoder', () {
    test('encodes exact ESC p kick pulses for pin 2, pin 5, and dual-pin', () {
      expect(
        EscPosCashDrawerEncoder.encodeKickPulse(
          pin: CashDrawerPin.pin2,
          onTimeMs: 100,
          offTimeMs: 200,
        ),
        Uint8List.fromList(<int>[0x1B, 0x70, 0x00, 50, 100]),
      );

      expect(
        EscPosCashDrawerEncoder.encodeKickPulse(
          pin: CashDrawerPin.pin5,
          onTimeMs: 50,
          offTimeMs: 300,
        ),
        Uint8List.fromList(<int>[0x1B, 0x70, 0x01, 25, 150]),
      );

      expect(
        EscPosCashDrawerEncoder.encodeDualPinKick(onTimeMs: 80, offTimeMs: 160),
        Uint8List.fromList(<int>[
          0x1B, 0x70, 0x00, 40, 80,
          0x1B, 0x70, 0x01, 40, 80,
        ]),
      );
    });

    test('rejects out-of-range kick pulse timings', () {
      expect(
        () => EscPosCashDrawerEncoder.encodeKickPulse(onTimeMs: 0),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => EscPosCashDrawerEncoder.encodeKickPulse(offTimeMs: 520),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('CashDrawerNotifier', () {
    test('auto-kicks only on cash sales, degrades gracefully, and gates manual open behind PIN', () async {
      final transport = _FakeCashDrawerTransport();
      final store = InMemoryHardwarePeripheralsConfigStore();
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 9, 0));
      final tempDir = await Directory.systemTemp.createTemp('bb_drawer_log_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appClockProvider.overrideWithValue(clock),
          appLoggerProvider.overrideWithValue(
            AppLogger(directoryProvider: () async => tempDir, clock: clock),
          ),
          hardwarePeripheralsConfigStoreProvider.overrideWithValue(store),
          cashDrawerTransportProvider.overrideWithValue(transport),
          pinVerifierProvider.overrideWithValue(
            (String pin) async => pin == '4321',
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(cashDrawerProvider.notifier);

      // Non-cash (UPI/Khata) skips kick
      final skipped = await notifier.kickOnCashCheckout(cashPaise: 0);
      expect(skipped.status, CashDrawerKickStatus.skippedNonCash);
      expect(transport.sentFrames, isEmpty);

      // Cash tender sends ESC p
      final kicked = await notifier.kickOnCashCheckout(cashPaise: 5000);
      expect(kicked.didKick, isTrue);
      expect(transport.sentFrames, hasLength(1));
      expect(
        transport.sentFrames.single,
        Uint8List.fromList(<int>[0x1B, 0x70, 0x00, 50, 100]),
      );

      // Transport failure does not throw during checkout
      transport.throwOnSend = true;
      final failed = await notifier.kickOnCashCheckout(cashPaise: 2500);
      expect(failed.status, CashDrawerKickStatus.failed);
      transport.throwOnSend = false;

      // Manual open rejects wrong PIN without kicking
      await expectLater(
        () => notifier.openManuallyWithPin('9999'),
        throwsA(isA<AuthFailure>()),
      );
      expect(transport.sentFrames, hasLength(1));

      // Manual open succeeds with valid PIN
      final manual = await notifier.openManuallyWithPin('4321');
      expect(manual.didKick, isTrue);
      expect(transport.sentFrames, hasLength(2));
    });
  });

  group('PoleDisplayFormatter & PoleDisplayEncoder', () {
    test('sanitizes rupee symbol and wraps/aligns strictly to 20-char width', () {
      expect(
        PoleDisplayFormatter.sanitizeAscii('Sugar ₹33.00\n\x1B'),
        'Sugar Rs.33.00',
      );

      final (l1, l2) = PoleDisplayFormatter.formatCartLine(
        itemName: 'Basmati Super Premium Rice',
        qtyLabel: '750 g',
        lineTotalPaise: 3300,
        billTotalPaise: 11300,
      );
      expect(l1.length, 20);
      expect(l2.length, 20);
      expect(l1, endsWith('Rs.33.00'));
      expect(l2, 'TOTAL      Rs.113.00');

      final wrapped = PoleDisplayFormatter.wrapLines(
        'Sharma Kirana General Store',
      );
      expect(wrapped, hasLength(2));
      expect(wrapped[0], 'Sharma Kirana       ');
      expect(wrapped[1], 'General Store       ');

      final hardSplit = PoleDisplayFormatter.wrapLines(
        'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
      );
      expect(hardSplit[0], 'ABCDEFGHIJKLMNOPQRST');
      expect(hardSplit[1], 'UVWXYZ              ');
    });

    test('encodes ESC/POS VFD, CD5220, and AEDEX protocols cleanly', () {
      final vfd = PoleDisplayEncoder.encodeFrame(
        line1: 'Sugar 750g  Rs.33.00',
        line2: 'TOTAL      Rs.113.00',
        protocol: PoleDisplayProtocol.escPosVfd,
        brightness: 4,
      );
      expect(vfd.sublist(0, 6), <int>[0x1B, 0x40, 0x0C, 0x1F, 0x58, 0x04]);
      expect(vfd.sublist(6, 10), <int>[0x1F, 0x24, 0x01, 0x01]);
      expect(ascii.decode(vfd.sublist(10, 30)), 'Sugar 750g  Rs.33.00');
      expect(vfd.sublist(30, 34), <int>[0x1F, 0x24, 0x01, 0x02]);
      expect(ascii.decode(vfd.sublist(34, 54)), 'TOTAL      Rs.113.00');

      final cd5220 = PoleDisplayEncoder.encodeFrame(
        line1: 'WELCOME',
        line2: 'READY',
        protocol: PoleDisplayProtocol.cd5220,
      );
      expect(cd5220.sublist(0, 4), <int>[0x0C, 0x1B, 0x51, 0x41]);
      expect(cd5220[24], 0x0D);
      expect(cd5220.sublist(25, 28), <int>[0x1B, 0x51, 0x42]);
      expect(cd5220.last, 0x0D);

      final aedex = ascii.decode(
        PoleDisplayEncoder.encodeFrame(
          line1: 'LINE ONE',
          line2: 'LINE TWO',
          protocol: PoleDisplayProtocol.aedex,
        ),
      );
      expect(aedex, '!#1LINE ONE            \r!#2LINE TWO            \r');
    });
  });

  group('PoleDisplayNotifier', () {
    test('connects and streams 2x20 cart & checkout updates without blocking on errors', () async {
      final transport = _FakePoleDisplayTransport();
      final store = InMemoryHardwarePeripheralsConfigStore();
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 9, 0));
      final tempDir = await Directory.systemTemp.createTemp('bb_pole_log_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final container = ProviderContainer(
        overrides: [
          appClockProvider.overrideWithValue(clock),
          appLoggerProvider.overrideWithValue(
            AppLogger(directoryProvider: () async => tempDir, clock: clock),
          ),
          hardwarePeripheralsConfigStoreProvider.overrideWithValue(store),
          poleDisplayTransportProvider.overrideWithValue(transport),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(poleDisplayProvider.notifier);
      await notifier.connect(
        '/dev/bus/usb/001/005',
        baudRate: 19200,
        protocol: PoleDisplayProtocol.cd5220,
      );
      expect(container.read(poleDisplayProvider).isConnected, isTrue);
      expect(transport.openedBaudRate, 19200);

      await notifier.showCartLine(
        itemName: 'Sugar',
        qtyLabel: '750 g',
        lineTotalPaise: 3300,
        billTotalPaise: 3300,
      );
      expect(container.read(poleDisplayProvider).line1, 'Sugar 750 g Rs.33.00');
      expect(container.read(poleDisplayProvider).line2, 'TOTAL       Rs.33.00');
      expect(transport.sentFrames, hasLength(1));

      await notifier.showCheckoutTotal(totalPaise: 3300, cashTenderedPaise: 5000);
      expect(container.read(poleDisplayProvider).line1, 'BILL TOTAL  Rs.33.00');
      expect(container.read(poleDisplayProvider).line2, 'CASH PAID   Rs.50.00');
      expect(transport.sentFrames, hasLength(2));

      transport.throwOnWrite = true;
      await notifier.clear();
      expect(container.read(poleDisplayProvider).line1.trim(), isEmpty);
    });
  });
}
