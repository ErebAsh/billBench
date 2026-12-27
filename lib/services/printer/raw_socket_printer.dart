// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:typed_data';

/// Transport abstraction for sending ESC/POS bytes to Bluetooth or LAN thermal printers.
abstract interface class EscPosTransport {
  Future<void> sendBytes(Uint8List bytes);
}

/// Raw TCP socket ESC/POS transport (default port 9100) for LAN/Wi-Fi thermal printers.
class RawSocketPrinter implements EscPosTransport {
  const RawSocketPrinter({
    required this.host,
    this.port = 9100,
    this.timeout = const Duration(seconds: 3),
  });

  final String host;
  final int port;
  final Duration timeout;

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    try {
      socket.add(bytes);
      await socket.flush();
    } finally {
      await socket.close();
    }
  }
}
