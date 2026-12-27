// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Display lifecycle mode rendered on the secondary customer tablet/phone (`Phase 113`).
enum CustomerDisplayStatus {
  idle,
  billing,
  checkout,
  paid,
}

/// Sanitized, zero-PII line item broadcast to the customer mirror (`Phase 113`).
class CustomerDisplayLine {
  const CustomerDisplayLine({
    required this.name,
    required this.qtyLabel,
    required this.unitPricePaise,
    required this.lineTotalPaise,
  });

  factory CustomerDisplayLine.fromJson(Map<String, Object?> json) {
    return CustomerDisplayLine(
      name: (json['name'] as String?) ?? '',
      qtyLabel: (json['qtyLabel'] as String?) ?? '',
      unitPricePaise: (json['unitPricePaise'] as int?) ?? 0,
      lineTotalPaise: (json['lineTotalPaise'] as int?) ?? 0,
    );
  }

  final String name;
  final String qtyLabel;
  final int unitPricePaise;
  final int lineTotalPaise;

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'qtyLabel': qtyLabel,
        'unitPricePaise': unitPricePaise,
        'lineTotalPaise': lineTotalPaise,
      };
}

/// Immutable cart/checkout snapshot pushed over local WebSocket (`Phase 113`).
/// Never includes customer phone numbers, khata balances, or cost prices.
class CustomerDisplaySnapshot {
  const CustomerDisplaySnapshot({
    required this.sequence,
    required this.shopName,
    required this.status,
    required this.items,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    required this.upiDuePaise,
    required this.updatedAtIso,
    this.upiQrUri,
  });

  factory CustomerDisplaySnapshot.fromJson(Map<String, Object?> json) {
    final statusRaw = json['status'] as String?;
    final status = CustomerDisplayStatus.values
        .where((CustomerDisplayStatus s) => s.name == statusRaw)
        .firstOrNull;
    if (status == null) {
      throw StorageFailure('Unknown customer display status "$statusRaw".');
    }

    final rawItems = json['items'];
    if (rawItems is! List<dynamic>) {
      throw const StorageFailure('Invalid customer display items payload.');
    }

    final snapshot = CustomerDisplaySnapshot(
      sequence: (json['sequence'] as int?) ?? 0,
      shopName: (json['shopName'] as String?) ?? 'BillBench',
      status: status,
      items: rawItems
          .map(
            (dynamic e) => CustomerDisplayLine.fromJson(
              Map<String, Object?>.from(e as Map<dynamic, dynamic>),
            ),
          )
          .toList(growable: false),
      subtotalPaise: (json['subtotalPaise'] as int?) ?? 0,
      discountPaise: (json['discountPaise'] as int?) ?? 0,
      totalPaise: (json['totalPaise'] as int?) ?? 0,
      upiDuePaise: (json['upiDuePaise'] as int?) ?? 0,
      upiQrUri: json['upiQrUri'] as String?,
      updatedAtIso: (json['updatedAtIso'] as String?) ?? '',
    );
    snapshot.validate();
    return snapshot;
  }

  final int sequence;
  final String shopName;
  final CustomerDisplayStatus status;
  final List<CustomerDisplayLine> items;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final int upiDuePaise;
  final String? upiQrUri;
  final String updatedAtIso;

  void validate() {
    if (subtotalPaise < 0 || discountPaise < 0 || totalPaise < 0) {
      throw const ValidationFailure('Display amounts cannot be negative.');
    }
    if (subtotalPaise - discountPaise != totalPaise) {
      throw const ValidationFailure(
        'Display subtotal minus discount must equal total.',
      );
    }
    if (upiDuePaise < 0 || upiDuePaise > totalPaise) {
      throw const ValidationFailure(
        'UPI due must stay between 0 and bill total.',
      );
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'sequence': sequence,
        'shopName': shopName,
        'status': status.name,
        'items': items.map((CustomerDisplayLine i) => i.toJson()).toList(),
        'subtotalPaise': subtotalPaise,
        'discountPaise': discountPaise,
        'totalPaise': totalPaise,
        'upiDuePaise': upiDuePaise,
        if (upiQrUri != null) 'upiQrUri': upiQrUri,
        'updatedAtIso': updatedAtIso,
      };
}

/// Pure helper building zero-PII [CustomerDisplaySnapshot] payloads (`Phase 113`).
abstract final class CustomerDisplaySnapshotBuilder {
  static CustomerDisplaySnapshot idle({
    required int sequence,
    required String shopName,
    required DateTime timestamp,
  }) {
    return CustomerDisplaySnapshot(
      sequence: sequence,
      shopName: shopName.trim().isEmpty ? 'BillBench' : shopName.trim(),
      status: CustomerDisplayStatus.idle,
      items: const <CustomerDisplayLine>[],
      subtotalPaise: 0,
      discountPaise: 0,
      totalPaise: 0,
      upiDuePaise: 0,
      updatedAtIso: timestamp.toUtc().toIso8601String(),
    );
  }

  static CustomerDisplaySnapshot fromCart({
    required int sequence,
    required String shopName,
    required CartState cart,
    required DateTime timestamp,
  }) {
    if (cart.isEmpty) {
      return idle(sequence: sequence, shopName: shopName, timestamp: timestamp);
    }
    return CustomerDisplaySnapshot(
      sequence: sequence,
      shopName: shopName.trim().isEmpty ? 'BillBench' : shopName.trim(),
      status: CustomerDisplayStatus.billing,
      items: _mapCartLines(cart),
      subtotalPaise: cart.subtotalPaise,
      discountPaise: cart.discountPaise,
      totalPaise: cart.totalPaise,
      upiDuePaise: 0,
      updatedAtIso: timestamp.toUtc().toIso8601String(),
    );
  }

  static CustomerDisplaySnapshot fromCheckout({
    required int sequence,
    required String shopName,
    required CartState cart,
    required int upiDuePaise,
    required DateTime timestamp,
    String? upiId,
    bool isPaid = false,
  }) {
    final cleanShop = shopName.trim().isEmpty ? 'BillBench' : shopName.trim();
    String? qrUri;
    if (!isPaid && upiDuePaise > 0 && upiId != null && upiId.trim().isNotEmpty) {
      try {
        qrUri = UpiUriBuilder.build(
          upiId: upiId,
          payeeName: cleanShop,
          amountPaise: upiDuePaise,
          transactionNote: 'Bill Payment',
        );
      } on ValidationFailure {
        qrUri = null;
      }
    }

    return CustomerDisplaySnapshot(
      sequence: sequence,
      shopName: cleanShop,
      status: isPaid
          ? CustomerDisplayStatus.paid
          : CustomerDisplayStatus.checkout,
      items: _mapCartLines(cart),
      subtotalPaise: cart.subtotalPaise,
      discountPaise: cart.discountPaise,
      totalPaise: cart.totalPaise,
      upiDuePaise: isPaid ? 0 : upiDuePaise.clamp(0, cart.totalPaise),
      upiQrUri: qrUri,
      updatedAtIso: timestamp.toUtc().toIso8601String(),
    );
  }

  static List<CustomerDisplayLine> _mapCartLines(CartState cart) {
    return cart.lines
        .map(
          (CartLineEntry line) => CustomerDisplayLine(
            name: line.nameSnapshot,
            qtyLabel: QuantityFormatter.format(line.qty, line.unit),
            unitPricePaise: line.unitPricePaise,
            lineTotalPaise: line.lineTotalPaise,
          ),
        )
        .toList(growable: false);
  }
}

/// Embedded local HTTP + WebSocket server mirroring live bills to a customer
/// phone or tablet on the same Wi-Fi LAN (`Phase 113`).
class CustomerDisplayServer {
  CustomerDisplayServer({this.onClientCountChanged});

  final void Function(int count)? onClientCountChanged;

  HttpServer? _server;
  String? _token;
  final Set<WebSocket> _clients = <WebSocket>{};
  CustomerDisplaySnapshot? _latestSnapshot;
  String? _latestJson;

  bool get isRunning => _server != null;
  int? get boundPort => _server?.port;
  String? get token => _token;
  int get clientCount => _clients.length;
  CustomerDisplaySnapshot? get latestSnapshot => _latestSnapshot;

  Future<({int port, String token})> start({
    InternetAddress? bindAddress,
    int port = 0,
    String? tokenOverride,
    CustomerDisplaySnapshot? initialSnapshot,
  }) async {
    await stop();
    final server = await HttpServer.bind(
      bindAddress ?? InternetAddress.anyIPv4,
      port,
    );
    _server = server;
    _token = tokenOverride ?? _generateToken();
    if (initialSnapshot != null) {
      _latestSnapshot = initialSnapshot;
      _latestJson = jsonEncode(initialSnapshot.toJson());
    }

    server.listen(
      _handleRequest,
      onError: (Object _) {},
      cancelOnError: false,
    );

    return (port: server.port, token: _token!);
  }

  /// Serializes [snapshot] once and pushes immediately to all connected mirrors.
  void publishSnapshot(CustomerDisplaySnapshot snapshot) {
    snapshot.validate();
    _latestSnapshot = snapshot;
    final encoded = jsonEncode(snapshot.toJson());
    _latestJson = encoded;

    for (final client in List<WebSocket>.from(_clients)) {
      if (client.readyState == WebSocket.open) {
        try {
          client.add(encoded);
        } on Object {
          _removeClient(client);
        }
      } else {
        _removeClient(client);
      }
    }
  }

  Future<void> stop() async {
    for (final client in List<WebSocket>.from(_clients)) {
      try {
        await client.close().timeout(const Duration(milliseconds: 200));
      } on Object {
        // Ignore close handshake timeouts on teardown.
      }
    }
    _clients.clear();
    onClientCountChanged?.call(0);
    final server = _server;
    _server = null;
    _token = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final activeToken = _token;
    final suppliedToken = request.uri.queryParameters['token'] ?? '';
    if (activeToken == null ||
        !_constantTimeEquals(activeToken, suppliedToken)) {
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.contentType = ContentType.text
        ..write('Unauthorized: invalid mirror pairing token.');
      await request.response.close();
      return;
    }

    final path = request.uri.path;
    if (path == '/ws') {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..write('WebSocket upgrade required.');
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      _clients.add(socket);
      onClientCountChanged?.call(_clients.length);

      final snapshotJson = _latestJson;
      if (snapshotJson != null) {
        socket.add(snapshotJson);
      }

      socket.listen(
        (_) {},
        onDone: () => _removeClient(socket),
        onError: (Object _) => _removeClient(socket),
        cancelOnError: true,
      );
      return;
    }

    if (path == '/state.json') {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..headers.set('Cache-Control', 'no-store')
        ..write(_latestJson ?? '{}');
      await request.response.close();
      return;
    }

    if (path == '/' || path == '/index.html') {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..headers.set('Cache-Control', 'no-store')
        ..write(_buildStandaloneHtml(activeToken));
      await request.response.close();
      return;
    }

    request.response
      ..statusCode = HttpStatus.notFound
      ..write('Not found');
    await request.response.close();
  }

  void _removeClient(WebSocket client) {
    if (_clients.remove(client)) {
      onClientCountChanged?.call(_clients.length);
    }
  }

  static String _generateToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(4, (_) => rng.nextInt(256));
    return bytes
        .map((int b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _buildStandaloneHtml(String token) {
    final escapedToken = jsonEncode(token);
    return '''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>BillBench Customer Display</title>
<style>
  body { font-family: system-ui, sans-serif; margin: 0; background: #F8FAFC; color: #0F172A; }
  header { background: #047857; color: #fff; padding: 16px 20px; display: flex; justify-content: space-between; align-items: center; }
  main { max-width: 720px; margin: 0 auto; padding: 16px; }
  .card { background: #fff; border: 1px solid #CBD5E1; border-radius: 12px; padding: 16px; margin-bottom: 12px; }
  .row { display: flex; justify-content: space-between; padding: 8px 0; border-bottom: 1px solid #E2E8F0; font-size: 18px; }
  .total { font-size: 32px; font-weight: 800; color: #047857; text-align: right; }
</style>
</head>
<body>
<header><strong id="shop">BillBench</strong><span id="status">Connecting...</span></header>
<main>
  <div class="card" id="items">Waiting for items...</div>
  <div class="card total" id="total">₹0.00</div>
</main>
<script>
const token = $escapedToken;
const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
function fmt(p) { return '₹' + (p / 100).toFixed(2); }
function render(s) {
  document.getElementById('shop').textContent = s.shopName || 'BillBench';
  document.getElementById('status').textContent = (s.status || 'idle').toUpperCase();
  const box = document.getElementById('items');
  box.textContent = '';
  if (!s.items || s.items.length === 0) {
    box.textContent = 'Welcome! Ready for your bill.';
  } else {
    s.items.forEach(it => {
      const row = document.createElement('div');
      row.className = 'row';
      const l = document.createElement('span');
      l.textContent = it.name + ' (' + it.qtyLabel + ')';
      const r = document.createElement('strong');
      r.textContent = fmt(it.lineTotalPaise);
      row.appendChild(l);
      row.appendChild(r);
      box.appendChild(row);
    });
  }
  document.getElementById('total').textContent = 'TOTAL ' + fmt(s.totalPaise || 0);
}
function connect() {
  const ws = new WebSocket(proto + '//' + location.host + '/ws?token=' + encodeURIComponent(token));
  ws.onmessage = (e) => render(JSON.parse(e.data));
  ws.onclose = () => setTimeout(connect, 1500);
}
connect();
</script>
</body>
</html>''';
  }
}

/// Immutable host state surfaced to [CustomerDisplayHostSheet] & billing hooks.
class CustomerDisplayHostState {
  const CustomerDisplayHostState({
    this.isRunning = false,
    this.pairingUri,
    this.wsUri,
    this.connectedClientCount = 0,
    this.latestSnapshot,
    this.errorMessage,
  });

  final bool isRunning;
  final Uri? pairingUri;
  final Uri? wsUri;
  final int connectedClientCount;
  final CustomerDisplaySnapshot? latestSnapshot;
  final String? errorMessage;

  CustomerDisplayHostState copyWith({
    bool? isRunning,
    Object? pairingUri = _sentinel,
    Object? wsUri = _sentinel,
    int? connectedClientCount,
    Object? latestSnapshot = _sentinel,
    Object? errorMessage = _sentinel,
  }) {
    return CustomerDisplayHostState(
      isRunning: isRunning ?? this.isRunning,
      pairingUri: identical(pairingUri, _sentinel)
          ? this.pairingUri
          : pairingUri as Uri?,
      wsUri: identical(wsUri, _sentinel) ? this.wsUri : wsUri as Uri?,
      connectedClientCount: connectedClientCount ?? this.connectedClientCount,
      latestSnapshot: identical(latestSnapshot, _sentinel)
          ? this.latestSnapshot
          : latestSnapshot as CustomerDisplaySnapshot?,
      errorMessage: identical(errorMessage, _sentinel)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const Object _sentinel = Object();

/// Shared Riverpod provider hosting the local customer mirror server (`Phase 113`).
final customerDisplayServerProvider =
    NotifierProvider<CustomerDisplayServerNotifier, CustomerDisplayHostState>(
  CustomerDisplayServerNotifier.new,
);

class CustomerDisplayServerNotifier extends Notifier<CustomerDisplayHostState> {
  CustomerDisplayServer? _server;
  int _sequence = 0;

  @override
  CustomerDisplayHostState build() {
    ref.onDispose(() {
      unawaited(_server?.stop());
    });
    return const CustomerDisplayHostState();
  }

  Future<void> startServer({
    required String shopName,
    InternetAddress? bindAddress,
    int port = 0,
    String? tokenOverride,
  }) async {
    try {
      final server = CustomerDisplayServer(
        onClientCountChanged: (int count) {
          if (ref.mounted) {
            state = state.copyWith(connectedClientCount: count);
          }
        },
      );
      final initial = CustomerDisplaySnapshotBuilder.idle(
        sequence: ++_sequence,
        shopName: shopName,
        timestamp: ref.read(appClockProvider).now(),
      );
      final info = await server.start(
        bindAddress: bindAddress,
        port: port,
        tokenOverride: tokenOverride,
        initialSnapshot: initial,
      );
      _server = server;

      final hostIp = bindAddress?.address ?? await _resolveLanIpAddress();
      final pairingUri = Uri(
        scheme: 'http',
        host: hostIp,
        port: info.port,
        path: '/',
        queryParameters: <String, String>{'token': info.token},
      );
      final wsUri = Uri(
        scheme: 'ws',
        host: hostIp,
        port: info.port,
        path: '/ws',
        queryParameters: <String, String>{'token': info.token},
      );

      if (!ref.mounted) {
        await server.stop();
        return;
      }
      state = CustomerDisplayHostState(
        isRunning: true,
        pairingUri: pairingUri,
        wsUri: wsUri,
        connectedClientCount: 0,
        latestSnapshot: initial,
      );
    } on Object catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isRunning: false,
        errorMessage: 'Unable to start customer display server: $error',
      );
    }
  }

  Future<void> stopServer() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.stop();
    }
    if (!ref.mounted) return;
    state = const CustomerDisplayHostState();
  }

  void publishCart({
    required String shopName,
    required CartState cart,
  }) {
    final server = _server;
    if (server == null || !server.isRunning) return;
    final snapshot = CustomerDisplaySnapshotBuilder.fromCart(
      sequence: ++_sequence,
      shopName: shopName,
      cart: cart,
      timestamp: ref.read(appClockProvider).now(),
    );
    server.publishSnapshot(snapshot);
    if (ref.mounted) {
      state = state.copyWith(latestSnapshot: snapshot);
    }
  }

  void publishCheckout({
    required String shopName,
    required CartState cart,
    required int upiDuePaise,
    String? upiId,
    bool isPaid = false,
  }) {
    final server = _server;
    if (server == null || !server.isRunning) return;
    final snapshot = CustomerDisplaySnapshotBuilder.fromCheckout(
      sequence: ++_sequence,
      shopName: shopName,
      cart: cart,
      upiDuePaise: upiDuePaise,
      upiId: upiId,
      isPaid: isPaid,
      timestamp: ref.read(appClockProvider).now(),
    );
    server.publishSnapshot(snapshot);
    if (ref.mounted) {
      state = state.copyWith(latestSnapshot: snapshot);
    }
  }

  void publishIdle({required String shopName}) {
    final server = _server;
    if (server == null || !server.isRunning) return;
    final snapshot = CustomerDisplaySnapshotBuilder.idle(
      sequence: ++_sequence,
      shopName: shopName,
      timestamp: ref.read(appClockProvider).now(),
    );
    server.publishSnapshot(snapshot);
    if (ref.mounted) {
      state = state.copyWith(latestSnapshot: snapshot);
    }
  }

  static Future<String> _resolveLanIpAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } on Object {
      // Fallback to loopback when network interfaces are restricted.
    }
    return InternetAddress.loopbackIPv4.address;
  }
}
